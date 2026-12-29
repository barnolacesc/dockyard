// ABOUTME: Local, read-only Git inspector for the Dockyard CLI.
// ABOUTME: Never invokes git fetch or network operations; separates ahead-of-main from unpushed commits.

import Darwin
import Foundation

enum GeneratedFileClassifier {
    /// High-confidence generated/profiler/OS files that should produce a warning
    /// rather than being hidden or deleted. Never hides arbitrary extensions.
    private static let confidentGeneratedBasenames: Set<String> = [
        "default.profraw",
        ".DS_Store",
    ]

    static func isConfidentGeneratedArtifact(path: String) -> Bool {
        let base = URL(fileURLWithPath: path).lastPathComponent
        return confidentGeneratedBasenames.contains(base)
    }

    static func isUnsavedEditorFile(path: String) -> Bool {
        let base = URL(fileURLWithPath: path).lastPathComponent
        if base.hasPrefix(".") && (base.hasSuffix(".swp") || base.hasSuffix(".swo") || base.hasSuffix(".swn")) {
            return true
        }
        if base.hasPrefix("#") && base.hasSuffix("#") && base.count >= 3 {
            return true
        }
        if base.hasPrefix(".#") && base.count >= 3 {
            return true
        }
        return false
    }
}

enum GitInspector {
    static let defaultTimeoutSeconds: TimeInterval = 4.0
    static let maximumOutputBytes = 512 * 1024

    static func inspect(
        directory: String,
        projectDirectory: String,
        gitPath: String? = CommandLineTools.path(for: "git"),
        timeoutSeconds: TimeInterval = defaultTimeoutSeconds,
        now: Date = Date()
    ) -> CLIGitStatus {
        guard let gitPath,
              FileManager.default.fileExists(atPath: directory)
        else {
            return unavailableStatus(now: now)
        }

        // Verify this is a git worktree/repository without mutating anything.
        guard let head = runGit(gitPath: gitPath, args: ["rev-parse", "--verify", "HEAD"], in: directory, timeout: timeoutSeconds)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !head.isEmpty
        else {
            return unavailableStatus(now: now)
        }

        let shortHead = String(head.prefix(7))
        let branch = runGit(gitPath: gitPath, args: ["symbolic-ref", "--short", "-q", "HEAD"], in: directory, timeout: timeoutSeconds)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedBranch = (branch?.isEmpty == false) ? branch : nil

        let upstream = runGit(
            gitPath: gitPath,
            args: ["rev-parse", "--abbrev-ref", "--symbolic-full-name", "@{upstream}"],
            in: directory,
            timeout: timeoutSeconds
        )?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedUpstream = (upstream?.isEmpty == false) ? upstream : nil

        let defaultBranch = resolveDefaultBranch(gitPath: gitPath, directory: projectDirectory, fallbackDirectory: directory, timeout: timeoutSeconds)

        var commitsAheadOfDefault: Int?
        if let defaultBranch,
           let countStr = runGit(gitPath: gitPath, args: ["rev-list", "--count", "\(defaultBranch)..HEAD"], in: directory, timeout: timeoutSeconds)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        {
            commitsAheadOfDefault = Int(countStr)
        }

        // Find all remote-tracking refs that already contain HEAD (even when remote branch name differs from local branch name!).
        let publishedRemoteRefs: [String]
        if let refsOutput = runGit(
            gitPath: gitPath,
            args: ["for-each-ref", "--format=%(refname:short)", "--contains", "HEAD", "refs/remotes/"],
            in: directory,
            timeout: timeoutSeconds
        ) {
            publishedRemoteRefs = refsOutput
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty && !$0.hasSuffix("/HEAD") }
                .sorted()
        } else {
            publishedRemoteRefs = []
        }

        let unpushedCommits = computeUnpushedCommits(
            gitPath: gitPath,
            directory: directory,
            upstream: normalizedUpstream,
            publishedRemoteRefs: publishedRemoteRefs,
            timeout: timeoutSeconds
        )

        let parsedStatus = parsePorcelainStatus(
            gitPath: gitPath,
            directory: directory,
            timeout: timeoutSeconds
        )

        let related = inspectRelatedWorkspaces(
            worktreeDirectory: directory,
            gitPath: gitPath,
            timeout: timeoutSeconds
        )

        return CLIGitStatus(
            available: true,
            head: head,
            shortHead: shortHead,
            branch: normalizedBranch,
            upstream: normalizedUpstream,
            publishedRemoteRefs: publishedRemoteRefs,
            defaultBranch: defaultBranch,
            commitsAheadOfDefault: commitsAheadOfDefault,
            unpushedCommits: unpushedCommits,
            stagedFiles: parsedStatus.staged,
            modifiedFiles: parsedStatus.modified,
            untrackedFiles: parsedStatus.untracked,
            generatedUntrackedFiles: parsedStatus.generatedUntracked,
            unsavedEditorFiles: parsedStatus.unsavedEditor,
            relatedWorkspaces: related.isEmpty ? nil : related,
            inspectedAt: now
        )
    }

    private static func computeUnpushedCommits(
        gitPath: String,
        directory: String,
        upstream: String?,
        publishedRemoteRefs: [String],
        timeout: TimeInterval
    ) -> Int? {
        // If HEAD is already reachable from ANY remote-tracking ref (including a remote branch with a different name),
        // there are 0 unpushed commits.
        if !publishedRemoteRefs.isEmpty {
            return 0
        }

        if let upstream,
           let countStr = runGit(gitPath: gitPath, args: ["rev-list", "--count", "\(upstream)..HEAD"], in: directory, timeout: timeout)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           let count = Int(countStr)
        {
            return count
        }

        // Check if any remote-tracking refs exist at all; if so, count commits not reachable from any remote ref.
        if let anyRemote = runGit(gitPath: gitPath, args: ["for-each-ref", "--count=1", "--format=%(refname)", "refs/remotes/"], in: directory, timeout: timeout)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !anyRemote.isEmpty,
            let notOnRemotes = runGit(gitPath: gitPath, args: ["rev-list", "--count", "HEAD", "--not", "--remotes"], in: directory, timeout: timeout)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            let count = Int(notOnRemotes)
        {
            return count
        }

        // No remote refs at all: count commits on HEAD (all local).
        if let totalStr = runGit(gitPath: gitPath, args: ["rev-list", "--count", "HEAD"], in: directory, timeout: timeout)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            let total = Int(totalStr)
        {
            return total
        }

        return nil
    }

    private struct ParsedStatus {
        var staged: [String] = []
        var modified: [String] = []
        var untracked: [String] = []
        var generatedUntracked: [String] = []
        var unsavedEditor: [String] = []
    }

    private static func parsePorcelainStatus(
        gitPath: String,
        directory: String,
        timeout: TimeInterval
    ) -> ParsedStatus {
        guard let data = runGitData(
            gitPath: gitPath,
            args: ["status", "--porcelain=v1", "-z", "--untracked-files=all", "--ignore-submodules=dirty"],
            in: directory,
            timeout: timeout
        ) else {
            return ParsedStatus()
        }

        var result = ParsedStatus()
        let records = data.split(separator: 0, omittingEmptySubsequences: true)
        var idx = 0
        while idx < records.count {
            guard let record = String(data: Data(records[idx]), encoding: .utf8),
                  record.count >= 4
            else {
                idx += 1
                continue
            }
            let x = record[record.startIndex]
            let y = record[record.index(after: record.startIndex)]
            let pathStart = record.index(record.startIndex, offsetBy: 3)
            let path = String(record[pathStart...])

            // For rename/copy records in -z mode, the next NUL-delimited record is the original path.
            if x == "R" || x == "C" || y == "R" || y == "C" {
                idx += 2
            } else {
                idx += 1
            }

            if x == "?" && y == "?" {
                if GeneratedFileClassifier.isUnsavedEditorFile(path: path) {
                    result.unsavedEditor.append(path)
                } else if GeneratedFileClassifier.isConfidentGeneratedArtifact(path: path) {
                    result.generatedUntracked.append(path)
                } else {
                    result.untracked.append(path)
                }
            } else {
                if x != " " && x != "?" {
                    result.staged.append(path)
                }
                if y != " " && y != "?" {
                    result.modified.append(path)
                }
            }
        }

        result.staged.sort()
        result.modified.sort()
        result.untracked.sort()
        result.generatedUntracked.sort()
        result.unsavedEditor.sort()
        return result
    }

    private static func resolveDefaultBranch(
        gitPath: String,
        directory: String,
        fallbackDirectory: String,
        timeout: TimeInterval
    ) -> String? {
        let dir = FileManager.default.fileExists(atPath: directory) ? directory : fallbackDirectory
        if let ref = runGit(gitPath: gitPath, args: ["symbolic-ref", "refs/remotes/origin/HEAD", "--short"], in: dir, timeout: timeout)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !ref.isEmpty
        {
            return ref
        }
        for candidate in ["origin/main", "origin/master", "main", "master"] {
            if runGit(gitPath: gitPath, args: ["rev-parse", "--verify", "--quiet", candidate], in: dir, timeout: timeout) != nil {
                return candidate
            }
        }
        return nil
    }

    private static func inspectRelatedWorkspaces(
        worktreeDirectory: String,
        gitPath: String,
        timeout: TimeInterval
    ) -> [CLIRelatedWorkspaceCheck] {
        let manifestURL = URL(fileURLWithPath: worktreeDirectory)
            .appendingPathComponent(".dockyard-state/related-workspaces.json")
        guard let data = AgentStateFiles.readBoundedSnapshotData(from: manifestURL),
              let paths = try? JSONDecoder().decode([String].self, from: data)
        else {
            return []
        }

        var checks: [CLIRelatedWorkspaceCheck] = []
        for rawPath in paths.prefix(8) {
            let expanded = NSString(string: rawPath).expandingTildeInPath
            let exists = FileManager.default.fileExists(atPath: expanded)
            guard exists else {
                checks.append(CLIRelatedWorkspaceCheck(
                    path: expanded,
                    exists: false,
                    branch: nil,
                    dirtyCount: nil,
                    note: "related_directory_missing"
                ))
                continue
            }
            let branch = runGit(gitPath: gitPath, args: ["symbolic-ref", "--short", "-q", "HEAD"], in: expanded, timeout: timeout)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let parsed = parsePorcelainStatus(gitPath: gitPath, directory: expanded, timeout: timeout)
            let dirtyCount = parsed.staged.count + parsed.modified.count + parsed.untracked.count + parsed.unsavedEditor.count
            checks.append(CLIRelatedWorkspaceCheck(
                path: expanded,
                exists: true,
                branch: (branch?.isEmpty == false) ? branch : nil,
                dirtyCount: dirtyCount,
                note: dirtyCount > 0 ? "related_workspace_dirty" : "related_workspace_clean"
            ))
        }
        return checks
    }

    private static func unavailableStatus(now: Date) -> CLIGitStatus {
        CLIGitStatus(
            available: false,
            head: nil,
            shortHead: nil,
            branch: nil,
            upstream: nil,
            publishedRemoteRefs: [],
            defaultBranch: nil,
            commitsAheadOfDefault: nil,
            unpushedCommits: nil,
            stagedFiles: [],
            modifiedFiles: [],
            untrackedFiles: [],
            generatedUntrackedFiles: [],
            unsavedEditorFiles: [],
            relatedWorkspaces: nil,
            inspectedAt: now
        )
    }

    static func runGit(
        gitPath: String,
        args: [String],
        in directory: String,
        timeout: TimeInterval = defaultTimeoutSeconds,
        environment: [String: String]? = nil
    ) -> String? {
        guard let data = runGitData(
            gitPath: gitPath, args: args, in: directory, timeout: timeout, environment: environment
        ) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    private static func runGitData(
        gitPath: String,
        args: [String],
        in directory: String,
        timeout: TimeInterval,
        environment: [String: String]? = nil
    ) -> Data? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: gitPath)
        process.arguments = ["-C", directory] + args
        var env = environment ?? ProcessInfo.processInfo.environment
        env["GIT_TERMINAL_PROMPT"] = "0"
        env["GIT_OPTIONAL_LOCKS"] = "0"
        process.environment = env

        let outPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = FileHandle.nullDevice

        let exitDone = DispatchSemaphore(value: 0)

        process.terminationHandler = { _ in
            exitDone.signal()
        }

        do {
            try process.run()
        } catch {
            return nil
        }

        let deadline = DispatchTime.now() + timeout
        guard let collected = collectOutput(from: outPipe.fileHandleForReading, until: deadline),
              exitDone.wait(timeout: deadline) == .success
        else {
            if process.isRunning {
                process.terminate()
                _ = exitDone.wait(timeout: .now() + 0.3)
                if process.isRunning {
                    Darwin.kill(process.processIdentifier, SIGKILL)
                }
            }
            return nil
        }

        guard process.terminationStatus == 0 else { return nil }
        return collected
    }

    /// Drain on the inspector's worker. A queued reader can be starved by other
    /// synchronous inspections even after Git exits with bytes still in its pipe.
    private static func collectOutput(from handle: FileHandle, until deadline: DispatchTime) -> Data? {
        var source = pollfd(fd: handle.fileDescriptor, events: Int16(POLLIN), revents: 0)
        var chunk = [UInt8](repeating: 0, count: 16 * 1024)
        var buffer = Data()
        while true {
            let now = DispatchTime.now().uptimeNanoseconds
            guard now < deadline.uptimeNanoseconds else { return nil }
            let milliseconds = Int32(clamping: (deadline.uptimeNanoseconds - now) / 1_000_000 + 1)
            let ready = Darwin.poll(&source, 1, milliseconds)
            if ready < 0, errno == EINTR { continue }
            guard ready > 0, source.revents & Int16(POLLIN | POLLHUP) != 0 else { return nil }

            // A hangup can still have unread bytes. Keep draining past the
            // retention limit so Git can finish writing and exit normally.
            let n = Darwin.read(handle.fileDescriptor, &chunk, chunk.count)
            if n < 0, errno == EINTR { continue }
            guard n >= 0 else { return nil }
            if n == 0 { return buffer }
            if buffer.count < maximumOutputBytes {
                buffer.append(contentsOf: chunk.prefix(min(n, maximumOutputBytes - buffer.count)))
            }
        }
    }
}
