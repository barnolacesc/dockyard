// ABOUTME: Read-only Git inventory and path sets for comparing workstreams off the main actor.

import Darwin
import Foundation

struct OverlapGit: OverlapReading {
    struct Inventory: Equatable {
        let baseName: String
        let baseOID: String
        let heads: [String: String]
        var commonDirectory: String?
    }

    static let maximumPaths = 4096

    private enum Failure: Error {
        case unavailable, invalid, stale, overflow
    }

    private let gitPath: String

    private let environment: [String: String]

    init(gitPath: String = "/usr/bin/git", environment: [String: String] = ProcessInfo.processInfo.environment) {
        self.gitPath = gitPath
        // The parent process may have been launched by a hook in an unrelated repository.
        self.environment = environment.filter { !$0.key.hasPrefix("GIT_") }
    }

    /// FSEvents delivers physical paths, including /private/var and /private/tmp.
    /// Foundation can shorten those to /var or /tmp, breaking event attribution.
    /// Resolve existing roots on the scanner, never individual (possibly deleted) event paths.
    static func physicalPath(_ path: String) -> String {
        guard let resolved = realpath(path, nil) else { return path }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    func inventory(at directory: String) throws -> Inventory {
        guard let entries = try GitOperations.readWorktreeInventory(using: { try git($0, in: directory) })
        else { throw Failure.invalid }
        var heads: [String: String] = [:]
        for entry in entries {
            guard let head = entry.head else { continue } // Bare repository.
            guard validOID(head),
                  heads.updateValue(head, forKey: Self.physicalPath(entry.path)) == nil
            else { throw Failure.invalid }
        }
        guard let head = heads[Self.physicalPath(directory)] else { throw Failure.stale }
        let common = try commonDirectory(at: directory, head: head)
        let base = try defaultBase(at: directory)
        return Inventory(baseName: base.name, baseOID: base.oid, heads: heads, commonDirectory: common)
    }

    func changedPaths(
        at directory: String,
        head: String,
        baseOID: String,
        includeCommits: Bool = true,
        commonDirectory expected: String? = nil
    ) throws -> Set<String> {
        guard validOID(head), validOID(baseOID) else { throw Failure.invalid }
        let common = try commonDirectory(at: directory, head: head)
        guard expected == nil || common == expected else { throw Failure.stale }

        // Disabling rename detection represents a move as a delete and an add.
        // Both names survive without comparing the contents for similarity.
        var paths = Set<String>()
        if includeCommits, head != baseOID {
            let committed = try git([
                "diff", "--name-only", "-z", "--no-renames", "--no-ext-diff",
                "--no-textconv", "--merge-base", baseOID, head, "--",
            ], in: directory)
            try collect(committed, porcelain: false, into: &paths)
        }
        let dirty = try git([
            "status", "--porcelain=v1", "-z", "--no-renames", "--untracked-files=all", "--ignored=no",
            "--ignore-submodules=dirty",
        ], in: directory)
        try collect(dirty, porcelain: true, into: &paths)
        guard try commonDirectory(at: directory, head: head) == common else { throw Failure.stale }
        return paths
    }

    /// Resolve the same candidates as GitOperations in one read. HEAD alone
    /// would give each worktree a different base when no default branch exists.
    private func defaultBase(at directory: String) throws -> (name: String, oid: String) {
        let refs = [
            "refs/remotes/origin/HEAD", "refs/remotes/origin/main", "refs/remotes/origin/master",
            "refs/heads/main", "refs/heads/master",
        ]
        let output = try git(["for-each-ref", "--format=%(refname)%00%(objectname)%00%(symref:short)"] + refs, in: directory)
        let rows = output.split(separator: "\n").map { $0.split(separator: "\0", omittingEmptySubsequences: false) }
        for ref in refs {
            guard let row = rows.first(where: { $0.first == Substring(ref) }) else { continue }
            guard row.count == 3, validOID(String(row[1])) else { throw Failure.invalid }
            let name = row[2].isEmpty ? ref.split(separator: "/").dropFirst(2).joined(separator: "/") : String(row[2])
            return (name, String(row[1]))
        }
        throw Failure.unavailable
    }

    /// A blank prefix confirms this is still the worktree root. A replacement
    /// clone can have the same HEAD but a different common Git directory.
    private func commonDirectory(at directory: String, head: String) throws -> String {
        let output = try git([
            "rev-parse", "--path-format=absolute", "--git-common-dir", "--show-prefix", "--verify", "HEAD",
        ], in: directory)
        let suffix = "\n\n\(head)\n"
        guard output.hasPrefix("/"), output.hasSuffix(suffix) else { throw Failure.stale }
        return Self.physicalPath(String(output.dropLast(suffix.count)))
    }

    private func validOID(_ oid: String) -> Bool {
        [40, 64].contains(oid.utf8.count) && oid.allSatisfy(\.isHexDigit)
    }

    private func collect(_ output: String, porcelain: Bool, into paths: inout Set<String>) throws {
        guard !output.isEmpty else { return }
        guard output.hasSuffix("\0") else { throw Failure.invalid }
        for record in output.dropLast().split(separator: "\0", omittingEmptySubsequences: false) {
            let path: String
            if porcelain {
                let bytes = record.utf8
                let status = String(decoding: bytes.prefix(2), as: UTF8.self)
                guard bytes.dropFirst(2).first == 32,
                      status != "  ", status == "??" || status.allSatisfy({ " MTADU".contains($0) })
                else { throw Failure.invalid }
                path = String(decoding: bytes.dropFirst(3), as: UTF8.self)
            } else {
                path = String(record)
            }
            guard !path.isEmpty, !path.hasPrefix("/"),
                  !path.split(separator: "/").contains(where: { $0 == "." || $0 == ".." })
            else { throw Failure.invalid }
            paths.insert(path)
            guard paths.count <= Self.maximumPaths else { throw Failure.overflow }
        }
    }

    private func git(_ arguments: [String], in directory: String) throws -> String {
        try Task.checkCancellation()
        guard let output = GitInspector.runGit(
            gitPath: gitPath, args: ["--no-lazy-fetch", "-c", "core.fsmonitor=false"] + arguments,
            in: directory, environment: environment
        ) else { throw Failure.unavailable }
        // The inspector retains a bounded prefix. A full buffer may be truncated
        // even when the last retained byte happens to be a record delimiter.
        guard output.utf8.count < GitInspector.maximumOutputBytes else { throw Failure.overflow }
        return output
    }
}
