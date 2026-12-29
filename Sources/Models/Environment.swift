// ABOUTME: Detects installed tools, apps, and git repo status.
// ABOUTME: Shared across the app as an environment object with async background updates.

import Darwin
import OSLog
import SwiftUI

private let logger = Logger(subsystem: "dockyard", category: "environment")

/// A GitHub PR plus the project/workstream it belongs to, for the global Open PRs list.
struct OpenPRItem: Identifiable, Equatable {
    let pr: GitHubPR
    let projectName: String
    let projectDirectory: String
    let workstreamID: UUID?
    var id: String {
        "\(projectDirectory)#\(pr.number)"
    }
}

struct WorktreeState {
    var hasUncommittedChanges: Bool = false
    var hasUnpushedCommits: Bool = false
    var hasBranchCommits: Bool = false
    var hasRemote: Bool = false
    var commitsAhead: Int = 0
    var uncommittedCount: Int = 0
    var branchCreatedDate: Date? = nil
    var worktreeCreatedDate: Date? = nil
    var baseBranch: String = "main"
}

enum TaskDescriptionReader {
    static let maximumDescriptionBytes = 64 * 1024

    static func read(for worktreePath: String) -> String? {
        let descriptionURL = URL(fileURLWithPath: worktreePath)
            .appendingPathComponent(".dockyard-state/description")
        return read(from: descriptionURL)
    }

    static func read(from descriptionURL: URL) -> String? {
        let descriptor = open(
            descriptionURL.path,
            O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK
        )
        guard descriptor >= 0 else { return nil }
        defer { close(descriptor) }

        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0,
              (metadata.st_mode & S_IFMT) == S_IFREG,
              metadata.st_size >= 0,
              metadata.st_size <= off_t(maximumDescriptionBytes)
        else {
            return nil
        }

        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: false)
        var data = Data()
        data.reserveCapacity(Int(metadata.st_size))

        do {
            while data.count <= maximumDescriptionBytes {
                let remaining = maximumDescriptionBytes + 1 - data.count
                let chunkSize = min(64 * 1024, remaining)
                guard chunkSize > 0 else { break }
                guard let chunk = try handle.read(upToCount: chunkSize), !chunk.isEmpty else { break }
                data.append(chunk)
            }
        } catch {
            return nil
        }

        guard data.count <= maximumDescriptionBytes,
              let text = String(data: data, encoding: .utf8)
        else {
            return nil
        }

        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

@MainActor
final class AppEnvironment: ObservableObject {
    // Published backing values are mutated through `commitChanges` so a batch of
    // cache updates produces a single `objectWillChange` notification.
    let overlapMutes = OverlapMutes()
    var toolStatus = ToolStatus()
    var installedTerminals: [AppInfo] = []
    var installedBrowsers: [AppInfo] = []
    var isDetecting = false

    // Cached repo info per directory, refreshed asynchronously
    private var repoInfoCache: [String: GitRepoInfo] = [:]
    private var repoInfoTimestamps: [String: Date] = [:]

    /// Worktree path validity cache
    private var pathValidityCache: [String: Bool] = [:]

    /// Branch name cache per worktree path
    private var branchNameCache: [String: String] = [:]

    /// Git repo detection cache per project directory
    private var gitRepoCache: [String: Bool] = [:]

    /// Working tree state cache per worktree path
    private var worktreeStateCache: [String: WorktreeState] = [:]

    /// Active port cache per workstream ID
    private var activePortCache: Set<UUID> = []

    /// Task description cache per worktree path
    private var taskDescriptionCache: [String: String] = [:]

    /// GitHub remote detection cache per project directory (lightweight git check)
    private var githubRemoteCache: [String: Bool] = [:]

    // GitHub info cache
    private var githubRepoCache: [String: GitHubRepoInfo] = [:]
    private var githubPRCache: [String: [GitHubPR]] = [:]
    private var githubBranchPRCache: [String: GitHubPR] = [:] // key: "dir|branch"
    private var githubBranchPRLookupCompleted: Set<String> = [] // key: "dir|branch"
    private var branchPRRefreshInFlight: Set<String> = []
    private var checkRefreshInFlight: Set<String> = []
    private var requiredChecksCache: [String: (checks: [GitHubCheck]?, date: Date)] = [:]

    func requiredChecks(for pr: GitHubPR) -> [GitHubCheck]? {
        guard let cached = requiredChecksCache[pr.checksIdentity],
              Date().timeIntervalSince(cached.date) < 90 else { return nil }
        return cached.checks
    }

    func checksRefreshing(for pr: GitHubPR) -> Bool {
        checkRefreshInFlight.contains(pr.url)
    }

    func refreshPRChecks(_ pr: GitHubPR, directory: String, force: Bool = false) {
        guard pr.state == "OPEN", let ghPath = toolStatus.gh.path,
              !checkRefreshInFlight.contains(pr.url) else { return }
        if !force, let cached = requiredChecksCache[pr.checksIdentity],
           Date().timeIntervalSince(cached.date) < 30 { return }
        commitChanges { checkRefreshInFlight.insert(pr.url) }
        Task {
            let result = await Task.detached {
                let required = GitHubOperations.requiredChecks(ghPath: ghPath, at: directory, number: pr.number)
                let fresh = GitHubOperations.prSnapshot(ghPath: ghPath, at: directory, number: pr.number)
                return (required, fresh)
            }.value
            commitChanges {
                checkRefreshInFlight.remove(pr.url)
                guard let fresh = result.1 else {
                    requiredChecksCache[pr.checksIdentity] = (nil, Date())
                    return
                }
                let key = "\(directory)|\(pr.branch)"
                // A newer background refresh wins over an older detail response.
                if let current = githubBranchPRCache[key],
                   current.url != pr.url || (current.fetchedAt ?? .distantPast) > (fresh.fetchedAt ?? .distantPast) { return }
                githubBranchPRCache[key] = fresh
                if var prs = githubPRCache[directory], let index = prs.firstIndex(where: { $0.url == pr.url }) {
                    if fresh.state == "OPEN" { prs[index] = fresh } else { prs.remove(at: index) }
                    githubPRCache[directory] = prs
                }
                if fresh.headOID == pr.headOID, !fresh.headOID.isEmpty {
                    requiredChecksCache[fresh.checksIdentity] = (result.0, Date())
                }
            }
        }
    }

    /// Send a single `objectWillChange` notification around a batch of mutations.
    /// Callers should batch every coherent refresh cycle into one call so subscribers
    /// invalidate once per transaction rather than once per property.
    @discardableResult
    private func commitChanges<T>(_ body: () -> T) -> T {
        objectWillChange.send()
        return body()
    }

    func refresh(onLiveSessions: (@MainActor @Sendable ([UUID: LiveAgentSession], [UUID: TerminalSession]) -> Void)? = nil) {
        commitChanges { isDetecting = true }
        let reconnect = onLiveSessions != nil && UserDefaults.standard.bool(forKey: "dockyard.tmuxMode")
        Task.detached {
            let tools = ToolStatus.detect()
            let terminals = AppInfo.detectTerminals()
            let browsers = AppInfo.detectBrowsers()
            let path = reconnect ? tools.tmux.path : nil
            let sessions = path.map { LiveAgentSession.discover(tmuxPath: $0) } ?? [:]
            let terminalsByID = path.map { TerminalSession.discover(tmuxPath: $0) } ?? [:]
            await MainActor.run {
                self.commitChanges {
                    self.toolStatus = tools
                    self.installedTerminals = terminals
                    self.installedBrowsers = browsers
                    self.isDetecting = false
                }
                onLiveSessions?(sessions, terminalsByID)
            }
        }
    }

    // MARK: - Origin Fetch

    private var lastOriginFetch: [String: Date] = [:]
    private static let originFetchInterval: TimeInterval = 120 // 2 minutes

    /// Fetch the default branch from origin for each project directory.
    /// Throttled to once every 2 minutes per project. Skips repos without
    /// a remote and fails silently on network errors.
    func fetchOrigin(projects: [Project]) {
        let now = Date()
        for project in projects {
            let dir = project.directory
            if let lastFetch = lastOriginFetch[dir],
               now.timeIntervalSince(lastFetch) < Self.originFetchInterval
            {
                continue
            }
            lastOriginFetch[dir] = now
            Task.detached {
                GitOperations.fetchDefaultBranch(at: dir)
            }
        }
    }

    // MARK: - Repo Info

    func repoInfo(for directory: String) -> GitRepoInfo? {
        repoInfoCache[directory]
    }

    func refreshRepoInfo(for directory: String) {
        // Skip if refreshed within the last 5 seconds
        if let lastRefresh = repoInfoTimestamps[directory],
           Date().timeIntervalSince(lastRefresh) < 5
        {
            return
        }
        repoInfoTimestamps[directory] = Date()

        Task.detached {
            let info = GitOperations.repoInfo(at: directory)
            await MainActor.run {
                self.commitChanges {
                    self.repoInfoCache[directory] = info
                }
            }
        }
    }

    /// Refresh repo info for all tracked projects. Recently active projects
    /// refresh more often than stale ones.
    func refreshAllRepoInfo(projects: [Project]) {
        let now = Date()
        for project in projects {
            let age = now.timeIntervalSince(project.lastAccessedAt)
            let minInterval: TimeInterval = age < 300 ? 10 : 60 // 10s for recent, 60s for stale

            if let lastRefresh = repoInfoTimestamps[project.directory],
               now.timeIntervalSince(lastRefresh) < minInterval
            {
                continue
            }

            repoInfoTimestamps[project.directory] = now
            let dir = project.directory
            Task.detached {
                let info = GitOperations.repoInfo(at: dir)
                await MainActor.run {
                    self.commitChanges {
                        self.repoInfoCache[dir] = info
                    }
                }
            }
        }
    }

    // MARK: - Path Validity

    func isPathValid(_ path: String?) -> Bool {
        guard let path else { return true }
        return pathValidityCache[path] ?? true
    }

    func branchName(for worktreePath: String?) -> String? {
        guard let path = worktreePath else { return nil }
        return branchNameCache[path]
    }

    func isGitRepo(_ directory: String) -> Bool {
        gitRepoCache[directory] ?? false
    }

    func hasGitHubRemote(_ directory: String) -> Bool {
        githubRemoteCache[directory] ?? false
    }

    /// Browser-openable GitHub URL for a project directory.
    /// Prefers the `origin` remote URL to ensure forks are opened instead of upstream base repos.
    func githubURL(for directory: String, branch: String? = nil) -> URL? {
        var base: String?
        if let remoteURL = repoInfoCache[directory]?.remoteURL {
            base = GitHubOperations.browserURL(from: remoteURL)?.absoluteString
        } else if let ghURL = githubRepoCache[directory]?.url {
            base = ghURL
        }

        guard let base else { return nil }
        if let branch, !branch.isEmpty {
            let encodedBranch = branch.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? branch
            return URL(string: "\(base)/tree/\(encodedBranch)")
        }
        return URL(string: base)
    }

    func worktreeState(for path: String) -> WorktreeState {
        worktreeStateCache[path] ?? WorktreeState()
    }

    private var worktreeStateTimestamps: [String: Date] = [:]
    private var worktreeStateGenerations: [String: Int] = [:]
    private static let worktreeStateRefreshInterval: TimeInterval = 5

    /// Refresh working tree state for a single worktree path. Throttled to once
    /// every `worktreeStateRefreshInterval` seconds per path so chatty terminal
    /// activity doesn't spawn git subprocesses on every keystroke.
    func refreshWorktreeState(for worktreePath: String, projectDirectory: String, force: Bool = false) {
        let now = Date()
        if !force,
           let last = worktreeStateTimestamps[worktreePath],
           now.timeIntervalSince(last) < Self.worktreeStateRefreshInterval
        {
            return
        }
        worktreeStateTimestamps[worktreePath] = now
        let generation = (worktreeStateGenerations[worktreePath] ?? 0) + 1
        worktreeStateGenerations[worktreePath] = generation

        let path = worktreePath
        let projectDir = projectDirectory
        Task.detached {
            let state = WorktreeState(
                hasUncommittedChanges: GitOperations.hasUncommittedChanges(at: path),
                hasUnpushedCommits: GitOperations.hasUnpushedCommits(at: path),
                hasBranchCommits: GitOperations.hasBranchCommits(at: path, projectPath: projectDir),
                hasRemote: GitOperations.hasRemote(at: path),
                commitsAhead: GitOperations.commitsAhead(at: path, projectPath: projectDir),
                uncommittedCount: GitOperations.uncommittedCount(at: path),
                branchCreatedDate: GitOperations.branchCreatedDate(at: path, projectPath: projectDir),
                worktreeCreatedDate: (try? FileManager.default.attributesOfItem(atPath: path)[.creationDate]) as? Date,
                baseBranch: GitOperations.defaultBranch(at: projectDir)
            )
            await self.deferWorktreeStateUpdate(state, for: path, generation: generation)
        }
    }

    private func deferWorktreeStateUpdate(_ state: WorktreeState, for path: String, generation: Int) {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 50_000_000)
            guard self.worktreeStateGenerations[path] == generation else { return }
            self.commitChanges {
                self.worktreeStateCache[path] = state
            }
        }
    }

    func hasActivePort(_ workstreamID: UUID) -> Bool {
        activePortCache.contains(workstreamID)
    }

    func taskDescription(for worktreePath: String?) -> String? {
        guard let path = worktreePath else { return nil }
        return taskDescriptionCache[path]
    }

    /// Refresh just the branch name and task description for a single worktree path.
    /// Used by the HEAD watcher for an instant update after a `git branch -m`, instead of
    /// waiting for the next full poll. Awaits the git read off the main actor, then commits
    /// the cache change so callers can read the fresh branch name immediately afterwards.
    func refreshBranchAndDescription(for worktreePath: String) async {
        let path = worktreePath
        let (branch, description): (String?, String?) = await Task.detached {
            let branch = GitOperations.currentBranch(at: path)
            let description = TaskDescriptionReader.read(for: path)
            return (branch, description)
        }.value

        commitChanges {
            if let branch, branch != "HEAD" {
                self.branchNameCache[path] = branch
            }
            if let description {
                self.taskDescriptionCache[path] = description
            }
        }
    }

    /// Returns IDs of projects whose directories no longer exist.
    var missingProjectIDs: Set<UUID> = []

    func refreshPathValidity(projects: [Project]) {
        Task.detached {
            var results: [String: Bool] = [:]
            var missing: Set<UUID> = []
            var gitRepoResults: [String: Bool] = [:]
            var githubRemoteResults: [String: Bool] = [:]
            var portResults: Set<UUID> = []
            var descriptionResults: [String: String] = [:]

            // Collect valid worktree paths that need git info
            var validPaths: [String] = []

            for project in projects {
                var isDir: ObjCBool = false
                let exists = FileManager.default.fileExists(atPath: project.directory, isDirectory: &isDir) && isDir.boolValue
                if !exists {
                    logger.warning("[Dockyard] refreshPathValidity: project \(project.name, privacy: .public) directory MISSING: \(project.directory, privacy: .public)")
                    missing.insert(project.id)
                }

                gitRepoResults[project.directory] = GitOperations.isGitRepo(at: project.directory)
                githubRemoteResults[project.directory] = GitHubOperations.hasGitHubRemote(at: project.directory)

                for ws in project.workstreams {
                    if RunStateStore.loadValidated(for: ws.id)?.detectedPorts.isEmpty == false {
                        portResults.insert(ws.id)
                    }
                    guard let path = ws.worktreePath else { continue }
                    var wsIsDir: ObjCBool = false
                    let valid = FileManager.default.fileExists(atPath: path, isDirectory: &wsIsDir) && wsIsDir.boolValue
                    results[path] = valid
                    if valid {
                        validPaths.append(path)
                        if let description = TaskDescriptionReader.read(for: path) {
                            descriptionResults[path] = description
                        }
                    }
                }
            }

            // Map worktree paths to their project directory for state detection
            var worktreeToProject: [String: String] = [:]
            for project in projects {
                for ws in project.workstreams {
                    if let path = ws.worktreePath, validPaths.contains(path) {
                        worktreeToProject[path] = project.directory
                    }
                }
            }

            // Run git info calls in parallel
            let branches: [String: String] = await withTaskGroup(
                of: (String, String?).self
            ) { group in
                for path in validPaths {
                    group.addTask {
                        let info = GitOperations.repoInfo(at: path)
                        return (path, info.branch)
                    }
                }
                var collected: [String: String] = [:]
                for await (path, branch) in group {
                    if let branch {
                        collected[path] = branch
                    }
                }
                return collected
            }

            // Compute worktree state in parallel
            let worktreeStates: [String: WorktreeState] = await withTaskGroup(
                of: (String, WorktreeState).self
            ) { group in
                for (path, projectDir) in worktreeToProject {
                    group.addTask {
                        let state = WorktreeState(
                            hasUncommittedChanges: GitOperations.hasUncommittedChanges(at: path),
                            hasUnpushedCommits: GitOperations.hasUnpushedCommits(at: path),
                            hasBranchCommits: GitOperations.hasBranchCommits(at: path, projectPath: projectDir),
                            hasRemote: GitOperations.hasRemote(at: path),
                            commitsAhead: GitOperations.commitsAhead(at: path, projectPath: projectDir),
                            uncommittedCount: GitOperations.uncommittedCount(at: path),
                            branchCreatedDate: GitOperations.branchCreatedDate(at: path, projectPath: projectDir),
                            worktreeCreatedDate: (try? FileManager.default.attributesOfItem(atPath: path)[.creationDate]) as? Date,
                            baseBranch: GitOperations.defaultBranch(at: projectDir)
                        )
                        return (path, state)
                    }
                }
                var collected: [String: WorktreeState] = [:]
                for await (path, state) in group {
                    collected[path] = state
                }
                return collected
            }

            await MainActor.run {
                self.commitChanges {
                    self.pathValidityCache.merge(results) { _, new in new }
                    self.branchNameCache.merge(branches) { _, new in new }
                    self.missingProjectIDs = missing
                    self.gitRepoCache.merge(gitRepoResults) { _, new in new }
                    self.githubRemoteCache.merge(githubRemoteResults) { _, new in new }
                    self.worktreeStateCache.merge(worktreeStates) { _, new in new }
                    self.activePortCache = portResults
                    self.taskDescriptionCache = descriptionResults
                }
            }
        }
    }

    // MARK: - GitHub

    var ghAvailable: Bool {
        toolStatus.gh.isInstalled
    }

    func githubRepo(for directory: String) -> GitHubRepoInfo? {
        githubRepoCache[directory]
    }

    func githubPRs(for directory: String) -> [GitHubPR] {
        githubPRCache[directory] ?? []
    }

    func githubPR(for directory: String, branch: String) -> GitHubPR? {
        githubBranchPRCache["\(directory)|\(branch)"]
    }

    func githubPRLookupCompleted(for directory: String, branch: String) -> Bool {
        githubBranchPRLookupCompleted.contains("\(directory)|\(branch)")
    }

    /// All open PRs across the given projects, derived from the per-workstream branch PR
    /// cache. Used by the sidebar status strip (count) and the global Open PRs section.
    func openPullRequests(projects: [Project]) -> [OpenPRItem] {
        var items: [OpenPRItem] = []
        var seen: Set<String> = []
        for project in projects {
            for ws in project.workstreams {
                guard let path = ws.worktreePath,
                      let branch = branchNameCache[path],
                      let pr = githubBranchPRCache["\(project.directory)|\(branch)"],
                      pr.state == "OPEN" else { continue }
                let key = "\(project.directory)#\(pr.number)"
                if seen.contains(key) { continue }
                seen.insert(key)
                items.append(OpenPRItem(
                    pr: pr,
                    projectName: project.name,
                    projectDirectory: project.directory,
                    workstreamID: ws.id
                ))
            }
        }
        return items.sorted { $0.pr.number > $1.pr.number }
    }

    func clearBranchPR(for directory: String, branch: String) {
        commitChanges {
            let key = "\(directory)|\(branch)"
            githubBranchPRCache.removeValue(forKey: key)
            githubBranchPRLookupCompleted.remove(key)
        }
    }

    func refreshGitHubInfo(for directory: String, branch: String? = nil) {
        guard ghAvailable, let ghPath = toolStatus.gh.path else { return }
        guard GitHubOperations.hasGitHubRemote(at: directory) else { return }

        Task.detached {
            let repo = GitHubOperations.repoInfo(ghPath: ghPath, at: directory)
            let prs = GitHubOperations.openPRSnapshot(ghPath: ghPath, at: directory, limit: 100)
            var branchPR: GitHubPR?
            if let branch {
                branchPR = GitHubOperations.prForBranch(ghPath: ghPath, at: directory, branch: branch)
                if branchPR == nil {
                    branchPR = GitHubOperations.mergedPRForBranch(ghPath: ghPath, at: directory, branch: branch)
                }
            }

            await MainActor.run {
                self.commitChanges {
                    if let repo { self.githubRepoCache[directory] = repo }
                    if let prs { self.githubPRCache[directory] = prs }
                    if let branch, let pr = branchPR {
                        self.githubBranchPRCache["\(directory)|\(branch)"] = pr
                    }
                }
            }
        }
    }

    // MARK: - Branch PR Refresh

    private var lastBranchPRRefresh: Date = .distantPast

    /// Refresh PRs for all workstream branches. One gh call per project.
    /// Populate the branch PR cache for a set of branches in a single `gh` call.
    func refreshBranchPRs(for directory: String, branches: Set<String>) {
        guard ghAvailable, let ghPath = toolStatus.gh.path, !branches.isEmpty,
              !branchPRRefreshInFlight.contains(directory) else { return }
        branchPRRefreshInFlight.insert(directory)
        Task {
            defer { branchPRRefreshInFlight.remove(directory) }
            guard let prs = await Task.detached(operation: {
                GitHubOperations.openPRSnapshot(ghPath: ghPath, at: directory, limit: 100)
            }).value else { return }
            let prsByBranch = Dictionary(prs.map { ($0.branch, $0) }, uniquingKeysWith: { first, _ in first })
            let branchesWithoutOpenPR = branches.filter { prsByBranch[$0] == nil }
            let mergedLookups = await withTaskGroup(
                of: (String, GitHubPRLookupResult).self
            ) { group in
                for branch in branchesWithoutOpenPR {
                    group.addTask {
                        let result = GitHubOperations.mergedPRLookupForBranch(
                            ghPath: ghPath,
                            at: directory,
                            branch: branch
                        )
                        return (branch, result)
                    }
                }

                var results: [String: GitHubPRLookupResult] = [:]
                for await (branch, result) in group {
                    results[branch] = result
                }
                return results
            }

            await MainActor.run {
                self.commitChanges {
                    for branch in branches {
                        let key = "\(directory)|\(branch)"
                        if let pr = prsByBranch[branch] {
                            self.githubBranchPRCache[key] = pr
                            self.githubBranchPRLookupCompleted.insert(key)
                        } else if case let .some(.found(pr)) = mergedLookups[branch] {
                            self.githubBranchPRCache[key] = pr
                            self.githubBranchPRLookupCompleted.insert(key)
                        } else if case .some(.notFound) = mergedLookups[branch] {
                            self.githubBranchPRCache.removeValue(forKey: key)
                            self.githubBranchPRLookupCompleted.insert(key)
                        } else {
                            self.githubBranchPRLookupCompleted.remove(key)
                        }
                    }
                }
            }
        }
    }

    /// Throttled to run at most every 30 seconds.
    func refreshAllBranchPRs(projects: [Project]) {
        let now = Date()
        guard now.timeIntervalSince(lastBranchPRRefresh) >= 30 else { return }
        lastBranchPRRefresh = now

        guard ghAvailable, let ghPath = toolStatus.gh.path else { return }

        // Collect branches per project directory
        var projectBranches: [String: Set<String>] = [:]
        for project in projects {
            var branches: Set<String> = []
            for ws in project.workstreams {
                guard let path = ws.worktreePath,
                      let branch = branchNameCache[path] else { continue }
                branches.insert(branch)
            }
            if !branches.isEmpty, !branchPRRefreshInFlight.contains(project.directory) {
                projectBranches[project.directory] = branches
            }
        }

        guard !projectBranches.isEmpty else { return }
        branchPRRefreshInFlight.formUnion(projectBranches.keys)

        // Snapshot currently cached PR states to detect transitions
        var cachedStates: [String: String] = [:]
        for (dir, branches) in projectBranches {
            for branch in branches {
                let key = "\(dir)|\(branch)"
                if let pr = githubBranchPRCache[key] {
                    cachedStates[key] = pr.state
                }
            }
        }

        Task {
            defer { branchPRRefreshInFlight.subtract(projectBranches.keys) }
            // One gh call per project fetches all open PRs
            var allOpenPRs: [(String, [GitHubPR])] = []
            await withTaskGroup(of: (String, [GitHubPR]?).self) { group in
                for (dir, _) in projectBranches {
                    group.addTask {
                        let prs = GitHubOperations.openPRSnapshot(ghPath: ghPath, at: dir, limit: 100)
                        return (dir, prs)
                    }
                }
                for await result in group {
                    if let prs = result.1 { allOpenPRs.append((result.0, prs)) }
                }
            }

            // Update cache with open PRs, collect branches needing merged lookup
            var mergedLookups: [(dir: String, branch: String, key: String)] = []
            for (dir, prs) in allOpenPRs {
                let branches = projectBranches[dir] ?? []
                let prsByBranch = Dictionary(prs.map { ($0.branch, $0) }, uniquingKeysWith: { first, _ in first })

                await MainActor.run {
                    self.commitChanges {
                        self.githubPRCache[dir] = prs
                        for branch in branches {
                            let key = "\(dir)|\(branch)"
                            if let pr = prsByBranch[branch] {
                                self.githubBranchPRCache[key] = pr
                            } else if cachedStates[key] == "MERGED" {
                                // Already cached as merged, no need to re-fetch
                            } else if cachedStates[key] != nil {
                                // Had an open PR that's no longer open, check if merged
                                mergedLookups.append((dir: dir, branch: branch, key: key))
                            } else {
                                // Never had a cached PR, nothing to do
                            }
                        }
                    }
                }
            }

            // Targeted merged lookups for branches whose open PR disappeared
            if !mergedLookups.isEmpty {
                await withTaskGroup(of: (String, GitHubPRLookupResult).self) { group in
                    for lookup in mergedLookups {
                        group.addTask {
                            let pr = GitHubOperations.mergedPRLookupForBranch(ghPath: ghPath, at: lookup.dir, branch: lookup.branch)
                            return (lookup.key, pr)
                        }
                    }
                    for await (key, result) in group {
                        await MainActor.run {
                            self.commitChanges {
                                switch result {
                                case let .found(pr):
                                    self.githubBranchPRCache[key] = pr
                                case .notFound:
                                    self.githubBranchPRCache.removeValue(forKey: key)
                                case .unavailable:
                                    break
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
