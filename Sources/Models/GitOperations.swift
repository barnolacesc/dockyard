// ABOUTME: Git operations for project and workstream management.
// ABOUTME: Handles repo detection, init, worktree create/remove, and repo info.

import Darwin
import Foundation
import os
import OSLog

private let logger = Logger(subsystem: "dockyard", category: "git")

struct GitRepoInfo {
    let isRepo: Bool
    let branch: String?
    let remoteURL: String?
    let commitCount: Int?
    let isDirty: Bool
    var uncommittedCount: Int = 0
    var untrackedCount: Int = 0
    var modifiedCount: Int = 0
}

struct UncommittedFileChange: Identifiable, Equatable {
    let path: String
    let status: FileGitStatus
    var id: String {
        path
    }
}

struct WorktreeInfo: Identifiable {
    let path: String
    let branch: String?
    let isDirty: Bool
    let isMain: Bool
    let hasUnpushedCommits: Bool
    let hasBranchCommits: Bool
    var headRevision: String?
    var isLocked = false
    var statusUnavailable = false
    var isMergedIntoBase: Bool = false
    var uncommittedCount: Int = 0
    var untrackedCount: Int = 0
    var modifiedCount: Int = 0

    var id: String {
        path
    }
}

struct GitPushProcessResult {
    let output: Data
    let terminationStatus: Int32
}

final class GitPushOutputCollector: @unchecked Sendable {
    private let lock = NSLock()
    private let maximumOutputBytes: Int
    private var output = Data()

    init(maximumOutputBytes: Int) {
        self.maximumOutputBytes = max(0, maximumOutputBytes)
    }

    /// Retains a bounded prefix while allowing the process pipe to be drained to EOF.
    func ingest(_ chunk: Data) {
        lock.withLock {
            guard output.count < maximumOutputBytes else { return }
            output.append(chunk.prefix(maximumOutputBytes - output.count))
        }
    }

    var snapshot: Data {
        lock.withLock { output }
    }
}

protocol GitPushProcess: AnyObject, Sendable {
    func run() throws -> GitPushProcessResult
}

typealias GitPushProcessFactory = @Sendable (
    _ executableURL: URL,
    _ arguments: [String],
    _ maximumOutputBytes: Int
) throws -> any GitPushProcess

final class FoundationGitPushProcess: GitPushProcess, @unchecked Sendable {
    private let process = Process()
    private let outputPipe = Pipe()
    private let collector: GitPushOutputCollector
    private let readerFinished = DispatchGroup()

    init(
        executableURL: URL,
        arguments: [String],
        maximumOutputBytes: Int
    ) {
        collector = GitPushOutputCollector(maximumOutputBytes: maximumOutputBytes)
        process.executableURL = executableURL
        process.arguments = arguments
        process.standardOutput = outputPipe
        process.standardError = outputPipe
    }

    func run() throws -> GitPushProcessResult {
        startOutputReader()
        do {
            try process.run()
        } catch {
            outputPipe.fileHandleForWriting.closeFile()
            readerFinished.wait()
            throw error
        }

        // The child owns duplicated descriptors after launch. Closing the parent's
        // writer lets the reader observe EOF as soon as the process exits.
        outputPipe.fileHandleForWriting.closeFile()
        process.waitUntilExit()
        readerFinished.wait()

        return GitPushProcessResult(
            output: collector.snapshot,
            terminationStatus: process.terminationStatus
        )
    }

    private func startOutputReader() {
        readerFinished.enter()
        DispatchQueue.global(qos: .utility).async { [self] in
            defer { readerFinished.leave() }
            let handle = outputPipe.fileHandleForReading
            while let chunk = try? handle.read(upToCount: 16 * 1024), !chunk.isEmpty {
                collector.ingest(chunk)
            }
        }
    }
}

let defaultGitPushProcessFactory: GitPushProcessFactory = {
    executableURL,
    arguments,
    maximumOutputBytes in
    FoundationGitPushProcess(
        executableURL: executableURL,
        arguments: arguments,
        maximumOutputBytes: maximumOutputBytes
    )
}

enum GitOperations {
    static let maximumExcludeFileBytes = 64 * 1024
    static let maximumPushOutputBytes = 64 * 1024

    private static var gitPath: String? {
        CommandLineTools.path(for: "git")
    }

    /// Check if a directory is a git repository.
    static func isGitRepo(at path: String) -> Bool {
        let gitDir = URL(fileURLWithPath: path).appendingPathComponent(".git")
        return FileManager.default.fileExists(atPath: gitDir.path)
    }

    /// Initialize a git repo at the given path with an empty initial commit.
    static func initRepo(at path: String) -> Bool {
        guard run(args: ["init"], in: path) != nil else { return false }
        // Create an empty commit so the repo has a HEAD ref, which is
        // required for worktree creation.
        return run(args: ["commit", "--allow-empty", "-m", "Initial commit"], in: path) != nil
    }

    /// Get repo information for display.
    static func repoInfo(at path: String) -> GitRepoInfo {
        guard isGitRepo(at: path) else {
            return GitRepoInfo(isRepo: false, branch: nil, remoteURL: nil, commitCount: nil, isDirty: false)
        }

        let rawBranch = run(args: ["rev-parse", "--abbrev-ref", "HEAD"], in: path)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        // rev-parse returns literal "HEAD" when in detached state
        let branch = (rawBranch == "HEAD") ? nil : rawBranch

        let remote = run(args: ["remote", "get-url", "origin"], in: path)?
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let countStr = run(args: ["rev-list", "--count", "HEAD"], in: path)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let commitCount = countStr.flatMap(Int.init)

        var untracked = 0
        var modified = 0
        if let rawStatus = run(args: ["status", "--porcelain", "--ignore-submodules=dirty"], in: path) {
            for line in rawStatus.components(separatedBy: .newlines) {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                guard !trimmed.isEmpty else { continue }
                if line.hasPrefix("??") {
                    untracked += 1
                } else {
                    modified += 1
                }
            }
        }
        let isDirty = (untracked + modified) > 0

        return GitRepoInfo(
            isRepo: true,
            branch: branch,
            remoteURL: remote,
            commitCount: commitCount,
            isDirty: isDirty,
            uncommittedCount: untracked + modified,
            untrackedCount: untracked,
            modifiedCount: modified
        )
    }

    /// Detect the default branch (origin/main, origin/master, main, master).
    static func defaultBranch(at path: String) -> String {
        // Try remote HEAD first
        if let ref = run(args: ["symbolic-ref", "refs/remotes/origin/HEAD", "--short"], in: path) {
            return ref.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        // Check if origin/main or origin/master exist
        for branch in ["origin/main", "origin/master"] {
            if run(args: ["rev-parse", "--verify", branch], in: path) != nil {
                return branch
            }
        }
        // Fallback to local main/master
        for branch in ["main", "master"] {
            if run(args: ["rev-parse", "--verify", branch], in: path) != nil {
                return branch
            }
        }
        return "HEAD"
    }

    /// Create a git worktree for a workstream, branching off the default branch
    /// or an explicitly selected local branch.
    /// Returns the worktree path on success, nil on failure.
    static func createWorktree(
        projectPath: String,
        projectName: String,
        workstreamName: String,
        branchPrefix: String = "dy",
        symlinkEnv: Bool = true,
        baseBranch: String? = nil,
        worktreesRoot: URL = AppConstants.worktreesDirectory
    ) -> String? {
        let worktreeDir = worktreesRoot
            .appendingPathComponent(sanitize(projectName))
            .appendingPathComponent(sanitize(workstreamName))

        let branchName = branchPrefix.isEmpty
            ? workstreamName
            : "\(branchPrefix)/\(workstreamName)"

        let baseRef: String
        if let baseBranch {
            guard let validatedCommit = validatedLocalBranchCommit(
                baseBranch,
                projectPath: projectPath
            ) else { return nil }
            baseRef = validatedCommit
        } else {
            // Preserve the one-click path: fetch and branch from the latest default ref.
            fetchDefaultBranch(at: projectPath)
            baseRef = defaultBranch(at: projectPath)
        }

        // Create parent directories
        try? FileManager.default.createDirectory(
            at: worktreeDir.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        let result = run(
            args: ["worktree", "add", "-b", branchName, worktreeDir.path, baseRef],
            in: projectPath
        )

        if result == nil {
            guard baseBranch == nil else { return nil }
            // Branch might already exist, try without -b
            let fallback = run(args: ["worktree", "add", worktreeDir.path, branchName], in: projectPath)
            guard fallback != nil else { return nil }
        }

        if symlinkEnv {
            symlinkEnvFiles(from: projectPath, to: worktreeDir.path)
        }

        addExcludeEntry(at: projectPath, pattern: ".dockyard-state/")
        AgentHooks.ensureAgyWorkspaceTrusted(workingDirectory: worktreeDir.path)

        return worktreeDir.path
    }

    /// Resolve an exact local branch name to a commit before it reaches the
    /// worktree command. Full refs avoid option parsing and remote ambiguity.
    private static func validatedLocalBranchCommit(
        _ branch: String,
        projectPath: String
    ) -> String? {
        guard !branch.isEmpty, !branch.hasPrefix("-") else { return nil }
        let fullRef = "refs/heads/\(branch)"
        guard run(args: ["check-ref-format", fullRef], in: projectPath) != nil
        else { return nil }

        guard let commit = run(
            args: ["rev-parse", "--verify", "--quiet", "\(fullRef)^{commit}"],
            in: projectPath
        )?.trimmingCharacters(in: .whitespacesAndNewlines),
            commit.range(of: "^[0-9a-fA-F]{40,64}$", options: .regularExpression) != nil
        else { return nil }

        return commit
    }

    /// Symlink .env and .env.local from main repo to worktree if they exist.
    private static func symlinkEnvFiles(from projectPath: String, to worktreePath: String) {
        let envFiles = [".env", ".env.local"]
        let fm = FileManager.default
        for file in envFiles {
            let source = URL(fileURLWithPath: projectPath).appendingPathComponent(file)
            let destination = URL(fileURLWithPath: worktreePath).appendingPathComponent(file)
            guard fm.fileExists(atPath: source.path) else { continue }
            // Skip sources that are themselves symlinks to prevent exposing arbitrary files
            if let attrs = try? fm.attributesOfItem(atPath: source.path),
               let fileType = attrs[.type] as? FileAttributeType,
               fileType != .typeRegular
            {
                continue
            }
            guard !fm.fileExists(atPath: destination.path) else { continue }
            try? fm.createSymbolicLink(at: destination, withDestinationURL: source)
        }
    }

    /// Append a pattern to .git/info/exclude if not already present.
    /// Returns false without modifying existing bytes when the candidate cannot
    /// be read safely within the fixed resource ceiling.
    @discardableResult
    static func addExcludeEntry(at repoPath: String, pattern: String) -> Bool {
        let excludeURL = URL(fileURLWithPath: repoPath).appendingPathComponent(".git/info/exclude")
        let fm = FileManager.default

        // Ensure the info directory exists
        let infoDir = excludeURL.deletingLastPathComponent()
        do {
            try fm.createDirectory(at: infoDir, withIntermediateDirectories: true)
        } catch {
            return false
        }

        let descriptor = open(
            excludeURL.path,
            O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK,
            mode_t(0o644)
        )
        guard descriptor >= 0 else { return false }
        defer { close(descriptor) }

        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0,
              (metadata.st_mode & S_IFMT) == S_IFREG,
              metadata.st_size >= 0,
              metadata.st_size <= off_t(maximumExcludeFileBytes)
        else {
            return false
        }

        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: false)
        var data = Data()
        data.reserveCapacity(Int(metadata.st_size))
        do {
            while data.count <= maximumExcludeFileBytes {
                let remaining = maximumExcludeFileBytes + 1 - data.count
                let chunkSize = min(64 * 1024, remaining)
                guard chunkSize > 0 else { break }
                guard let chunk = try handle.read(upToCount: chunkSize), !chunk.isEmpty else { break }
                data.append(chunk)
            }
        } catch {
            return false
        }

        guard data.count <= maximumExcludeFileBytes,
              let existing = String(data: data, encoding: .utf8)
        else {
            return false
        }
        let lines = existing.components(separatedBy: .newlines)
        if lines.contains(pattern) { return true }

        let entry = existing.hasSuffix("\n") || existing.isEmpty ? pattern + "\n" : "\n" + pattern + "\n"
        guard let entryData = entry.data(using: .utf8),
              lseek(descriptor, 0, SEEK_END) >= 0
        else { return false }
        return writeAll(entryData, to: descriptor)
    }

    private static func writeAll(_ data: Data, to descriptor: Int32) -> Bool {
        data.withUnsafeBytes { bytes in
            guard let baseAddress = bytes.baseAddress else { return true }
            var written = 0
            while written < data.count {
                let count = Darwin.write(
                    descriptor,
                    baseAddress.advanced(by: written),
                    data.count - written
                )
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { return false }
                written += count
            }
            return true
        }
    }

    /// Resolve a candidate to a removable, registered non-main worktree owned by the project.
    /// Persisted paths are untrusted because stale or malformed state must never turn
    /// purge into a recursive deletion of an unrelated directory.
    static func registeredWorktreePath(projectPath: String, candidatePath: String) -> String? {
        guard let entries = readWorktreeInventory(using: { run(args: $0, in: projectPath) }),
              let main = entries.first else { return nil }
        let candidate = URL(fileURLWithPath: candidatePath).standardizedFileURL.resolvingSymlinksInPath().path
        guard candidate != URL(fileURLWithPath: main.path).standardizedFileURL.resolvingSymlinksInPath().path else { return nil }
        for entry in entries.dropFirst() where !entry.locked && !entry.prunable {
            let path = URL(fileURLWithPath: entry.path).standardizedFileURL.resolvingSymlinksInPath().path
            if path == candidate { return path }
        }
        return nil
    }

    /// Remove a registered non-main git worktree.
    /// Returns false without deleting files when Git does not recognize or refuses the target.
    @discardableResult
    static func removeWorktree(projectPath: String, worktreePath: String) -> Bool {
        guard let registeredPath = registeredWorktreePath(
            projectPath: projectPath,
            candidatePath: worktreePath
        ) else {
            logger.warning("[Dockyard] Refusing to remove unregistered worktree path")
            return false
        }

        return removeRegisteredWorktree(at: registeredPath, in: projectPath, force: true)
    }

    private static func removeRegisteredWorktree(at registeredPath: String, in projectPath: String, force: Bool) -> Bool {
        let flags = force ? ["--force"] : []
        guard run(args: ["worktree", "remove"] + flags + ["--", registeredPath], in: projectPath) != nil else {
            return false
        }

        // Git owns removal of the worktree itself. Only tidy an empty Dockyard-created
        // project container, never an arbitrary parent directory.
        let parentDir = URL(fileURLWithPath: registeredPath).deletingLastPathComponent()
        let rootURL = AppConstants.worktreesDirectory
            .standardizedFileURL
            .resolvingSymlinksInPath()
        let parentURL = parentDir.standardizedFileURL.resolvingSymlinksInPath()
        let rootComponents = rootURL.pathComponents
        let parentComponents = parentURL.pathComponents
        let isDockyardContainer = parentComponents.count > rootComponents.count
            && Array(parentComponents.prefix(rootComponents.count)) == rootComponents
        if isDockyardContainer,
           let contents = try? FileManager.default.contentsOfDirectory(atPath: parentURL.path),
           contents.isEmpty
        {
            try? FileManager.default.removeItem(at: parentURL)
        }
        return true
    }

    /// Check if a worktree has uncommitted changes (staged, unstaged, or untracked files).
    static func hasUncommittedChanges(at path: String) -> Bool {
        guard let status = run(args: ["status", "--porcelain", "--ignore-submodules=dirty"], in: path) else { return false }
        return !status.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Check if the current branch has commits not yet pushed to its upstream.
    static func hasUnpushedCommits(at path: String) -> Bool {
        guard let output = run(args: ["log", "@{upstream}..HEAD", "-1", "--oneline"], in: path) else {
            // No upstream set means everything is unpushed (if there are commits)
            guard let commits = run(args: ["log", "--oneline", "-1"], in: path) else { return false }
            return !commits.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        return !output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Check if the current branch has commits ahead of the default branch.
    static func hasBranchCommits(at path: String, projectPath: String) -> Bool {
        hasBranchCommits(at: path, base: defaultBranch(at: projectPath))
    }

    /// Check if the current branch has commits ahead of the given base ref.
    static func hasBranchCommits(at path: String, base: String) -> Bool {
        guard let output = run(args: ["log", "\(base)..HEAD", "-1", "--oneline"], in: path) else { return false }
        return !output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Check if a remote exists for this repository.
    struct RecentCommit: Equatable {
        let shortHash: String
        let subject: String
        let authoredAt: Date?
    }

    /// Get the count of commits ahead of the default branch.
    static func commitsAhead(at path: String, projectPath: String) -> Int {
        let base = defaultBranch(at: projectPath)
        guard let output = run(args: ["rev-list", "--count", "\(base)..HEAD"], in: path) else { return 0 }
        return Int(output.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
    }

    /// Return up to `limit` (clamped 1...10) commits on HEAD ahead of `baseBranch`.
    static func recentBranchCommits(at path: String, baseBranch: String, limit: Int = 5) -> [RecentCommit] {
        let trimmedBase = baseBranch.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedBase.isEmpty, !trimmedBase.hasPrefix("-") else { return [] }
        let bounded = max(1, min(limit, 10))
        guard let output = run(
            args: ["log", "-n", "\(bounded)", "--format=%h%x1f%s%x1f%ct", "\(trimmedBase)..HEAD"],
            in: path
        ) else {
            return []
        }

        var commits: [RecentCommit] = []
        for line in output.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let fields = trimmed.components(separatedBy: "\u{001F}")
            guard fields.count >= 2 else { continue }
            let hash = fields[0].trimmingCharacters(in: .whitespaces)
            let subject = fields[1].trimmingCharacters(in: .whitespaces)
            guard !hash.isEmpty, !subject.isEmpty else { continue }
            let authoredAt: Date? = fields.count >= 3 ? TimeInterval(fields[2]).map(Date.init(timeIntervalSince1970:)) : nil
            commits.append(RecentCommit(shortHash: hash, subject: subject, authoredAt: authoredAt))
        }
        return commits
    }

    /// Get the count of uncommitted (modified/untracked) files.
    static func uncommittedCount(at path: String) -> Int {
        guard let status = run(args: ["status", "--porcelain", "--ignore-submodules=dirty"], in: path) else { return 0 }
        let lines = status.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return lines.count
    }

    /// Get the branch creation date (approximated as the oldest commit in base..HEAD).
    static func branchCreatedDate(at path: String, projectPath: String) -> Date? {
        let base = defaultBranch(at: projectPath)
        guard let output = run(args: ["log", "--format=%ct", "\(base)..HEAD"], in: path) else { return nil }
        let lines = output.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard let lastLine = lines.last, let timestamp = TimeInterval(lastLine) else { return nil }
        return Date(timeIntervalSince1970: timestamp)
    }

    /// Check if a remote exists for this repository.
    static func hasRemote(at path: String) -> Bool {
        guard let output = run(args: ["remote"], in: path) else { return false }
        return !output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Push the current branch to origin, setting upstream if needed.
    static func pushCurrentBranch(at path: String) -> (success: Bool, output: String) {
        guard let gitPath else { return (false, "git not found") }
        return pushCurrentBranch(
            at: path,
            gitExecutableURL: URL(fileURLWithPath: gitPath),
            processFactory: defaultGitPushProcessFactory
        )
    }

    static func pushCurrentBranch(
        at path: String,
        gitExecutableURL: URL,
        processFactory: GitPushProcessFactory
    ) -> (success: Bool, output: String) {
        do {
            let process = try processFactory(
                gitExecutableURL,
                ["-C", path, "push", "-u", "origin", "HEAD"],
                maximumPushOutputBytes
            )
            let result = try process.run()
            return (
                result.terminationStatus == 0,
                String(data: result.output, encoding: .utf8) ?? ""
            )
        } catch {
            return (false, error.localizedDescription)
        }
    }

    /// Registered paths and branches are sufficient to establish tmux ownership.
    /// No status, remote or merge inspection is needed for this inventory.
    static func listWorktreeEntries(at projectPath: String) -> [(path: String, branch: String?)] {
        let entries = readWorktreeInventory { run(args: $0, in: projectPath) }
        return entries?.map { ($0.path, $0.branch) } ?? []
    }

    struct WorktreeEntry {
        let path: String
        let branch: String?
        let head: String?
        let locked: Bool
        let prunable: Bool
    }

    /// NUL-delimited records preserve spaces, Unicode and newlines in registered paths.
    static func readWorktreeInventory(
        using git: ([String]) throws -> String?
    ) rethrows -> [WorktreeEntry]? {
        guard let output = try git(["worktree", "list", "--porcelain", "-z"]),
              output.hasSuffix("\0\0")
        else { return nil }
        var entries: [WorktreeEntry] = []
        for record in output.components(separatedBy: "\0\0").dropLast() {
            let fields = record.split(separator: "\0")
            guard let first = fields.first, first.hasPrefix("worktree /") else { return nil }
            let branch = fields.first { $0.hasPrefix("branch refs/heads/") }
            let head = fields.first { $0.hasPrefix("HEAD ") }
            guard head != nil || fields.contains("bare") else { return nil }
            entries.append(WorktreeEntry(
                path: String(first.dropFirst("worktree ".count)),
                branch: branch.map { String($0.dropFirst("branch refs/heads/".count)) },
                head: head.map { String($0.dropFirst("HEAD ".count)) },
                locked: fields.contains { $0 == "locked" || $0.hasPrefix("locked ") },
                prunable: fields.contains { $0 == "prunable" || $0.hasPrefix("prunable ") }
            ))
        }
        return entries
    }

    /// List existing worktrees for a project with branch and dirty status.
    static func listWorktreesWithInfo(at projectPath: String) -> [WorktreeInfo] {
        guard let entries = readWorktreeInventory(using: { run(args: $0, in: projectPath) }),
              !entries.isEmpty else { return [] }
        let mainPath = URL(fileURLWithPath: projectPath).standardizedFileURL.path

        // Resolve the base ref once; the per-worktree status checks spawn several
        // git processes each, so run them concurrently to keep large repos fast.
        let base = defaultBranch(at: projectPath)
        let results = OSAllocatedUnfairLock(initialState: [WorktreeInfo?](repeating: nil, count: entries.count))
        DispatchQueue.concurrentPerform(iterations: entries.count) { index in
            let entry = entries[index]
            let isMain = index == 0 || URL(fileURLWithPath: entry.path).standardizedFileURL.path == mainPath
            var unavailable = entry.prunable
            var dirty = false
            var untracked = 0
            var modified = 0
            if !isMain {
                if let status = run(args: ["status", "--porcelain", "--ignore-submodules=none"], in: entry.path) {
                    for line in status.components(separatedBy: .newlines) {
                        let trimmed = line.trimmingCharacters(in: .whitespaces)
                        guard !trimmed.isEmpty else { continue }
                        if line.hasPrefix("??") {
                            untracked += 1
                        } else {
                            modified += 1
                        }
                    }
                } else {
                    unavailable = true
                }
                dirty = (untracked + modified) > 0
            }
            let unpushed = !isMain && hasUnpushedCommits(at: entry.path)
            let branchCommits = !isMain && hasBranchCommits(at: entry.path, base: base)
            let isMerged = !isMain && entry.head.map { head in
                run(args: ["merge-base", "--is-ancestor", head, base], in: projectPath) != nil
            } == true
            let info = WorktreeInfo(
                path: entry.path,
                branch: entry.branch,
                isDirty: dirty,
                isMain: isMain,
                hasUnpushedCommits: unpushed,
                hasBranchCommits: branchCommits,
                headRevision: entry.head,
                isLocked: entry.locked,
                statusUnavailable: unavailable,
                isMergedIntoBase: isMerged,
                uncommittedCount: untracked + modified,
                untrackedCount: untracked,
                modifiedCount: modified
            )
            results.withLock { $0[index] = info }
        }

        return results.withLock { $0.compactMap(\.self) }
    }

    /// Get the detailed list of uncommitted changes (modified, added, deleted, untracked).
    static func uncommittedFileChanges(at path: String) -> [UncommittedFileChange] {
        guard let output = run(args: ["status", "--porcelain", "--ignore-submodules=dirty"], in: path) else {
            return []
        }
        var changes: [UncommittedFileChange] = []
        for line in output.components(separatedBy: .newlines) {
            guard line.count >= 4 else { continue }
            let xy = String(line.prefix(2))
            var filePath = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
            if let arrowRange = filePath.range(of: " -> ") {
                filePath = String(filePath[arrowRange.upperBound...]).trimmingCharacters(in: .whitespaces)
            }
            if xy == "??" {
                changes.append(UncommittedFileChange(path: filePath, status: .untracked))
            } else {
                changes.append(UncommittedFileChange(path: filePath, status: .modified))
            }
        }
        return changes
    }

    /// Discards all uncommitted changes (staged, unstaged, and untracked).
    @discardableResult
    static func discardAllChanges(at path: String) -> Bool {
        _ = run(args: ["reset", "HEAD", "."], in: path)
        _ = run(args: ["checkout", "--", "."], in: path)
        _ = run(args: ["clean", "-fd"], in: path)
        return !hasUncommittedChanges(at: path)
    }

    /// Cleans untracked files and directories only.
    @discardableResult
    static func cleanUntrackedFiles(at path: String) -> Bool {
        _ = run(args: ["clean", "-fd"], in: path)
        return true
    }

    /// Removes an orphaned or past worktree and its local branch.
    @discardableResult
    static func deleteWorktreeAndBranch(projectPath: String, worktreePath: String, branchName: String?) -> Bool {
        guard removeWorktree(projectPath: projectPath, worktreePath: worktreePath) else {
            return false
        }
        if let branchName {
            deleteLocalBranch(at: projectPath, branchName: branchName)
        }
        _ = run(args: ["worktree", "prune"], in: projectPath)
        return true
    }

    /// Recheck each confirmed checkout immediately before touching it. The CLI and
    /// the user can create workstreams or change HEAD while a batch is running.
    static func pruneWorktree(_ target: WorktreePruneTarget, at projectPath: String) -> WorktreePruneOutcome {
        guard let entries = readWorktreeInventory(using: { run(args: $0, in: projectPath) }) else { return .unverified }
        guard let entry = entries.dropFirst().first(where: { $0.path == target.path }),
              entry.path != entries.first?.path, entry.path != projectPath,
              !entry.prunable, entry.head == target.revision, entry.branch == target.branch else { return .changed }
        guard !entry.locked else { return .locked }
        // A squash merge may not be an ancestor. In that case the confirmed PR
        // must have merged exactly this commit, even if its branch name was reused.
        if !target.matchesMergedPR {
            let base = defaultBranch(at: projectPath)
            guard run(args: ["merge-base", "--is-ancestor", target.revision, base], in: projectPath) != nil else {
                return .changed
            }
        }
        guard let status = run(
            args: ["status", "--porcelain", "--untracked-files=normal", "--ignore-submodules=none"], in: entry.path
        ) else { return .unverified }
        guard status.isEmpty else { return .dirty }
        guard let current = readWorktreeInventory(using: { run(args: $0, in: projectPath) })?
            .dropFirst().first(where: { $0.path == entry.path }),
            current.head == target.revision, current.branch == target.branch,
            !current.prunable else { return .changed }
        guard !current.locked else { return .locked }
        // Ordinary checkouts retain Git's final dirty check. Populated submodules
        // require --force even when clean, so inspect their changes above too.
        let hasSubmodules = FileManager.default.fileExists(atPath: entry.path + "/.gitmodules")
        guard removeRegisteredWorktree(at: entry.path, in: projectPath, force: hasSubmodules) else { return .failed }
        if let branch = entry.branch {
            let branchHead = run(args: ["rev-parse", "--verify", "refs/heads/\(branch)"], in: projectPath)
            guard branchHead?.trimmingCharacters(in: .whitespacesAndNewlines) == target.revision,
                  run(args: ["branch", "-D", "--", branch], in: projectPath) != nil else { return .branchRetained }
        }
        return .removed
    }

    @discardableResult
    static func pruneCleanWorktrees(at projectPath: String, onlyPaths: Set<String>? = nil) -> Int {
        let paths = onlyPaths.map { Set($0.map { URL(fileURLWithPath: $0).standardizedFileURL.path }) }
        var removed = 0
        for worktree in listWorktreesWithInfo(at: projectPath) where !worktree.hasBranchCommits {
            guard paths?.contains(URL(fileURLWithPath: worktree.path).standardizedFileURL.path) != false,
                  let target = WorktreePruneTarget(worktree: worktree, pullRequest: nil) else { continue }
            if pruneWorktree(target, at: projectPath).removedWorktree { removed += 1 }
        }
        return removed
    }

    /// If the given path is a git worktree (not the main repository), return the main
    /// repository path. Returns nil for non-git directories or main repositories.
    static func mainRepositoryPath(for path: String) -> String? {
        let gitEntry = URL(fileURLWithPath: path).appendingPathComponent(".git")
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: gitEntry.path, isDirectory: &isDir) else {
            return nil
        }
        // .git is a directory in main repos, a file in worktrees
        guard !isDir.boolValue else {
            return nil
        }

        guard let commonDir = run(args: ["rev-parse", "--git-common-dir"], in: path)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        else {
            return nil
        }

        let commonURL: URL
        if commonDir.hasPrefix("/") {
            commonURL = URL(fileURLWithPath: commonDir)
        } else {
            commonURL = URL(fileURLWithPath: path).appendingPathComponent(commonDir).standardized
        }

        return commonURL.deletingLastPathComponent().standardizedFileURL.path
    }

    /// Return the current branch name, or nil if detached or not a repo.
    static func currentBranch(at path: String) -> String? {
        run(args: ["rev-parse", "--abbrev-ref", "HEAD"], in: path)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Return the HEAD commit hash, or nil if not a repo.
    static func headRevision(at path: String) -> String? {
        run(args: ["rev-parse", "HEAD"], in: path)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Rename the current branch.
    static func renameBranch(at path: String, to newName: String) -> Bool {
        run(args: ["branch", "-m", newName], in: path) != nil
    }

    /// Delete a local branch by name.
    static func deleteLocalBranch(at path: String, branchName: String) {
        _ = run(args: ["branch", "-D", branchName], in: path)
    }

    /// Fetch the default branch from origin, then fast-forward the local ref and
    /// working tree only when the checkout is clean. Fails silently when there is
    /// no remote, the network is unreachable, or the working tree has local changes.
    static func updateDefaultBranch(at path: String) {
        guard run(args: ["remote", "get-url", "origin"], in: path) != nil else { return }

        let branch: String
        if let ref = run(args: ["symbolic-ref", "refs/remotes/origin/HEAD", "--short"], in: path) {
            branch = ref.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "origin/", with: "")
        } else if run(args: ["rev-parse", "--verify", "refs/heads/main"], in: path) != nil {
            branch = "main"
        } else if run(args: ["rev-parse", "--verify", "refs/heads/master"], in: path) != nil {
            branch = "master"
        } else {
            return
        }

        // Fetch with timeout so we don't block the UI
        guard runWithTimeout(args: ["fetch", "origin", branch, "--no-tags"], in: path, timeout: 5) != nil else {
            return
        }

        // Moving a checked-out ref before checking status can strand staged,
        // unstaged, or untracked work against a different HEAD. Fail closed if
        // status cannot prove that the checkout is clean.
        guard let status = run(args: ["status", "--porcelain", "--ignore-submodules=dirty"], in: path),
              status.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            logger.info(
                "[Dockyard] Fetched latest \(branch, privacy: .public), but left the dirty checkout unchanged"
            )
            return
        }

        // Move the local ref to match origin
        guard run(args: ["update-ref", "refs/heads/\(branch)", "refs/remotes/origin/\(branch)"], in: path) != nil else {
            return
        }

        _ = run(args: ["reset", "--hard", "--quiet"], in: path)
        logger.info("[Dockyard] Updated \(branch, privacy: .public) to latest")
    }

    /// Per-file git status for the file tree (modified, untracked, ignored).
    /// Returns an empty dictionary on failure so the tree degrades gracefully.
    static func fileStatuses(at path: String) -> [String: FileGitStatus] {
        guard let output = runWithTimeout(
            args: ["status", "--porcelain", "--ignored", "--ignore-submodules=dirty"],
            in: path,
            timeout: 3
        ) else {
            return [:]
        }

        var result: [String: FileGitStatus] = [:]
        for line in output.components(separatedBy: "\n") {
            guard line.count >= 4 else { continue }
            let xy = String(line.prefix(2))
            var filePath = String(line.dropFirst(3))

            if xy == "!!" {
                // Ignored — strip trailing slash for directories
                if filePath.hasSuffix("/") { filePath = String(filePath.dropLast()) }
                result[filePath] = .ignored
            } else if xy == "??" {
                result[filePath] = .untracked
            } else {
                // Handle renames/copies: "R  old -> new" or "C  old -> new"
                if let arrowRange = filePath.range(of: " -> ") {
                    let newPath = String(filePath[arrowRange.upperBound...]).trimmingCharacters(in: .whitespaces)
                    result[newPath] = .modified
                } else {
                    result[filePath] = .modified
                }
            }
        }
        return result
    }

    // MARK: - Private

    /// Fetch the default branch from origin. Fails silently when there is no
    /// remote or the network is unreachable.
    static func fetchDefaultBranch(at path: String) {
        // Check if origin remote exists first (fast, no network)
        guard run(args: ["remote", "get-url", "origin"], in: path) != nil else { return }

        // Determine which branch to fetch
        let branch: String
        if let ref = run(args: ["symbolic-ref", "refs/remotes/origin/HEAD", "--short"], in: path) {
            // e.g. "origin/main" -> "main"
            branch = ref.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "origin/", with: "")
        } else {
            branch = "main"
        }

        // Fetch with timeout — don't block worktree creation
        runWithTimeout(args: ["fetch", "origin", branch, "--no-tags"], in: path, timeout: 5)
    }

    @discardableResult
    private static func runWithTimeout(args: [String], in directory: String, timeout: TimeInterval) -> String? {
        guard let gitPath else { return nil }
        let process = Process()
        let pipe = Pipe()
        let errPipe = Pipe()
        process.executableURL = URL(fileURLWithPath: gitPath)
        process.arguments = args
        process.currentDirectoryURL = URL(fileURLWithPath: directory)
        process.standardOutput = pipe
        process.standardError = errPipe
        do {
            try process.run()
        } catch {
            return nil
        }

        let deadline = DispatchTime.now() + timeout
        let group = DispatchGroup()
        group.enter()
        process.terminationHandler = { _ in group.leave() }

        if group.wait(timeout: deadline) == .timedOut {
            process.terminate()
            logger.info("[Dockyard] git \(args.joined(separator: " "), privacy: .public) timed out after \(timeout, privacy: .public)s")
            return nil
        }

        guard process.terminationStatus == 0 else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return String(data: data, encoding: .utf8)
    }

    private static func sanitize(_ name: String) -> String {
        var result = name.replacingOccurrences(of: "/", with: "--")
            .replacingOccurrences(of: " ", with: "-")
        // Prevent names from being interpreted as git flags
        while result.hasPrefix("-") {
            result = String(result.dropFirst())
        }
        return result.isEmpty ? "unnamed" : result
    }

    private static func run(args: [String], in directory: String) -> String? {
        guard let gitPath else {
            logger.warning("[Dockyard] git run: gitPath is nil")
            return nil
        }
        let process = Process()
        let pipe = Pipe()
        let errPipe = Pipe()
        process.executableURL = URL(fileURLWithPath: gitPath)
        process.arguments = args
        process.currentDirectoryURL = URL(fileURLWithPath: directory)
        process.standardOutput = pipe
        process.standardError = errPipe
        do {
            try process.run()
            // Large worktree inventories or status output can fill either pipe
            // and block Git forever if the parent waits before draining them.
            let errors = GitPushOutputCollector(maximumOutputBytes: maximumPushOutputBytes)
            let reader = DispatchGroup()
            reader.enter()
            DispatchQueue.global(qos: .utility).async {
                defer { reader.leave() }
                let handle = errPipe.fileHandleForReading
                while let chunk = try? handle.read(upToCount: 16384), !chunk.isEmpty {
                    errors.ingest(chunk)
                }
            }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            reader.wait()
            let errStr = String(data: errors.snapshot, encoding: .utf8) ?? ""
            guard process.terminationStatus == 0 else {
                logger.warning("[Dockyard] git \(args.joined(separator: " "), privacy: .public) failed (exit \(process.terminationStatus, privacy: .public)): \(errStr, privacy: .public)")
                return nil
            }
            return String(data: data, encoding: .utf8)
        } catch {
            logger.warning("[Dockyard] git \(args.joined(separator: " "), privacy: .public) threw: \(error, privacy: .public)")
            return nil
        }
    }
}
