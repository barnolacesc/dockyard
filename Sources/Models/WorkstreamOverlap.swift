// ABOUTME: Compares active worktrees of one project using paths only.
// ABOUTME: A shared path is a coordination hint. It says nothing about conflicting lines.

import Combine
import Foundation

struct OverlapProject: Hashable {
    struct Item: Identifiable, Hashable {
        let id: UUID
        let name: String
        let directory: String
    }

    let id: UUID
    let directory: String
    let items: [Item]
}

struct OverlapPair: Identifiable {
    struct ID: Hashable {
        let first: UUID
        let second: UUID
    }

    let id: ID
    let first: OverlapProject.Item
    let second: OverlapProject.Item
    let paths: [String]
    let count: Int
    let maintenanceOnly: Bool
    let signature: Int

    private static let maintenancePaths: Set<String> = [
        "Sources/Tour/WhatsNewCatalog.swift", "CHANGELOG.md",
        "Localization/en.lproj/Localizable.strings", "Localization/ca.lproj/Localizable.strings",
    ]

    init(_ first: OverlapProject.Item, _ second: OverlapProject.Item, paths: Set<String>, base: String) {
        id = first.id.uuidString < second.id.uuidString
            ? ID(first: first.id, second: second.id) : ID(first: second.id, second: first.id)
        self.first = first
        self.second = second
        count = paths.count
        let primary = paths.subtracting(Self.maintenancePaths)
        maintenanceOnly = primary.isEmpty
        self.paths = Array((primary.sorted() + paths.intersection(Self.maintenancePaths).sorted()).prefix(40))
        // In-memory only. Include hidden paths so a change beyond the display limit unmutes the pair.
        var hasher = Hasher()
        hasher.combine(base)
        hasher.combine(paths)
        signature = hasher.finalize()
    }
}

/// Keep only pair IDs and process-local signatures while switching between tasks.
@MainActor
final class OverlapMutes: ObservableObject {
    @Published private var muted: [UUID: [OverlapPair.ID: Int]] = [:]

    func contains(_ pair: OverlapPair, in project: UUID) -> Bool {
        muted[project]?[pair.id] == pair.signature
    }

    func toggle(_ pair: OverlapPair, in project: UUID) {
        let value = contains(pair, in: project) ? nil : pair.signature
        muted[project, default: [:]][pair.id] = value
    }

    func reconcile(_ result: OverlapReport) {
        let id = result.project.id
        guard let current = muted[id] else { return }
        let live = current.filter { key, signature in
            result.pairs.contains { $0.id == key && $0.signature == signature }
        }
        if live != current { muted[id] = live.isEmpty ? nil : live }
    }
}

struct OverlapReport {
    struct Input {
        let directory: String
        let head: String
        let paths: Set<String>
    }

    let project: OverlapProject
    let baseName: String
    let baseOID: String
    let inputs: [UUID: Input]
    let unavailable: [OverlapProject.Item]
    let pairs: [OverlapPair]
    let checkedAt: Date
    let commonDirectory: String?
    let gitDirectories: [UUID: String]
}

protocol OverlapReading: Sendable {
    func inventory(at directory: String) throws -> OverlapGit.Inventory
    func changedPaths(
        at directory: String, head: String, baseOID: String, includeCommits: Bool, commonDirectory: String?
    ) throws -> Set<String>
}

/// Serialize scans for this disclosure. No Git work runs on the main actor.
actor OverlapScanner {
    enum Failure: Error { case changed, tooMany, noBase }

    static let maxWorkstreams = 24
    private let reader: (any OverlapReading)?

    init(reader: (any OverlapReading)? = nil) {
        self.reader = reader
    }

    func scan(
        _ project: OverlapProject,
        reusing previous: OverlapReport? = nil,
        invalidated: Set<UUID> = []
    ) throws -> OverlapReport {
        try Task.checkCancellation()
        guard project.items.count <= Self.maxWorkstreams else { throw Failure.tooMany }
        let git = reader ?? OverlapGit(gitPath: CommandLineTools.path(for: "git") ?? "/usr/bin/git")
        guard let inventory = try? git.inventory(at: project.directory) else { throw Failure.noBase }
        let baseMatches = previous?.project == project && previous?.baseOID == inventory.baseOID
            && previous?.baseName == inventory.baseName && previous?.commonDirectory == inventory.commonDirectory
        let directories = project.items.map { TmuxInspector.canonicalPath($0.directory) }
        let counts = Dictionary(grouping: directories, by: { $0 }).mapValues(\.count)
        var inputs: [UUID: OverlapReport.Input] = [:]
        var unavailable: [OverlapProject.Item] = []
        var gitDirectories: [UUID: String] = [:]
        for (item, path) in zip(project.items, directories) {
            try Task.checkCancellation()
            // Two tasks sharing one checkout have no independently attributable edits.
            guard counts[path] == 1, let head = inventory.heads[path] else {
                unavailable.append(item)
                continue
            }
            let gitDir = WorktreeHeadWatcher.headDirectory(forWorktree: path).map(TmuxInspector.canonicalPath)
            if let common = inventory.commonDirectory,
               gitDir != common, gitDir?.hasPrefix(common + "/worktrees/") != true
            {
                unavailable.append(item)
                continue
            }
            if baseMatches, !invalidated.contains(item.id),
               previous?.gitDirectories[item.id] == gitDir,
               let cached = previous?.inputs[item.id], cached.directory == path, cached.head == head
            {
                gitDirectories[item.id] = gitDir
                inputs[item.id] = cached
                continue
            }
            guard let paths = try? git.changedPaths(
                at: path, head: head, baseOID: inventory.baseOID,
                includeCommits: true, commonDirectory: inventory.commonDirectory
            ) else {
                unavailable.append(item)
                continue
            }
            gitDirectories[item.id] = gitDir
            inputs[item.id] = OverlapReport.Input(directory: path, head: head, paths: paths)
        }

        try Task.checkCancellation()
        // Check the compared refs again. Unrelated, inactive worktrees cannot invalidate this pass.
        guard let latest = try? git.inventory(at: project.directory),
              inventory.baseName == latest.baseName, inventory.baseOID == latest.baseOID,
              inventory.commonDirectory == latest.commonDirectory,
              directories.allSatisfy({ inventory.heads[$0] == latest.heads[$0] })
        else { throw Failure.changed }

        var pairs: [OverlapPair] = []
        for (offset, item) in project.items.enumerated() {
            try Task.checkCancellation()
            guard let left = inputs[item.id], !left.paths.isEmpty else { continue }
            for other in project.items.dropFirst(offset + 1) {
                guard let right = inputs[other.id] else { continue }
                let shared = left.paths.intersection(right.paths)
                if !shared.isEmpty {
                    let ref = inventory.baseName + "@" + inventory.baseOID
                    pairs.append(OverlapPair(item, other, paths: shared, base: ref))
                }
            }
        }
        return OverlapReport(
            project: project, baseName: inventory.baseName, baseOID: inventory.baseOID,
            inputs: inputs, unavailable: unavailable, pairs: pairs, checkedAt: Date(),
            commonDirectory: inventory.commonDirectory, gitDirectories: gitDirectories
        )
    }
}
