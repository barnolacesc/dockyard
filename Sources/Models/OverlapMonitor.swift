// ABOUTME: Watch only while a person has expanded the comparison in Project Overview.
// ABOUTME: Invalidate affected inputs immediately, coalesce bursts and discard late results.

import Combine
import Darwin
import Foundation

extension OverlapReport {
    var watchRoots: [String] {
        var roots = Set(inputs.values.map(\.directory))
        roots.formUnion(gitDirectories.values)
        if let commonDirectory { roots.insert(commonDirectory) }
        return roots.sorted()
    }

    /// nil means no relevant changes. An empty set rechecks the base and heads only.
    func affected(by paths: [String]?) -> Set<UUID>? {
        let all = Set(project.items.map(\.id))
        guard let paths else { return all }
        var changed: Set<UUID> = []
        var refs = false
        for path in paths {
            if let common = commonDirectory, path == common || path.hasPrefix(common + "/") {
                if path == common || path == common + "/config" || path == common + "/info/exclude" {
                    return all
                }
                if path == common + "/packed-refs" || path.hasPrefix(common + "/refs/") {
                    refs = true
                }
            }
            for (id, dir) in gitDirectories {
                if path == dir || path == dir + "/index" || path == dir + "/HEAD" {
                    changed.insert(id)
                }
            }
            // Ignore unrelated Git object, log and lock traffic inside a primary checkout.
            if let common = commonDirectory, path.hasPrefix(common + "/") { continue }
            for (id, input) in inputs where path == input.directory || path.hasPrefix(input.directory + "/") {
                changed.insert(id)
            }
        }
        return refs || !changed.isEmpty ? changed : nil
    }
}

@MainActor
final class OverlapMonitor: ObservableObject {
    enum Phase {
        case collapsed, checking, stale, unavailable, tooMany
        case ready(OverlapReport)
    }

    @Published private(set) var phase: Phase = .collapsed
    private let scanner: OverlapScanner
    private var current: OverlapProject?
    private var cached: OverlapReport?
    private var invalidated: Set<UUID> = []
    private var refreshTask: Task<Void, Never>?
    private var watcher: DirectoryWatcher?
    private var generation = 0

    var isMonitoring: Bool {
        watcher != nil
    }

    init(scanner: OverlapScanner = OverlapScanner()) {
        self.scanner = scanner
    }

    func open(_ project: OverlapProject) {
        close()
        current = project
        refresh()
    }

    func close() {
        generation += 1
        refreshTask?.cancel()
        refreshTask = nil
        watcher?.stop()
        watcher = nil
        invalidated.removeAll()
        current = nil
        cached = nil
        phase = .collapsed
    }

    func filesChanged(_ paths: [String]?) {
        guard let changed = cached?.affected(by: paths) else { return }
        invalidated.formUnion(changed)
        refresh(debounce: true)
    }

    func refresh(debounce: Bool = false) {
        guard let project = current else { return }
        refreshTask?.cancel()
        generation += 1
        let ticket = generation
        // A manual refresh must also detect edits before a coalesced event arrives.
        let previous = debounce && watcher != nil ? cached : nil
        let dirty = invalidated
        phase = .checking
        refreshTask = Task { [weak self, scanner] in
            do {
                if debounce { try await Task.sleep(for: .milliseconds(500)) }
                try Task.checkCancellation()
                let since = FSEventsGetCurrentEventId()
                let report = try await scanner.scan(project, reusing: previous, invalidated: dirty)
                guard let self, generation == ticket, current == project else { return }
                accept(report, since: since)
            } catch {
                guard let self, generation == ticket, current == project else { return }
                cached = nil
                watcher?.stop()
                watcher = nil
                switch error {
                case OverlapScanner.Failure.tooMany: phase = .tooMany
                case OverlapScanner.Failure.changed: phase = .stale
                default: phase = .unavailable
                }
            }
        }
    }

    private func accept(_ report: OverlapReport, since: FSEventStreamEventId) {
        // Replay events since the start of the first scan, including edits made during Git reads.
        if cached?.watchRoots != report.watchRoots || watcher == nil {
            watcher?.stop()
            watcher = DirectoryWatcher(paths: report.watchRoots, since: since) { [weak self] paths in
                self?.filesChanged(paths)
            }
        }
        cached = report
        invalidated.removeAll()
        phase = .ready(report)
    }
}
