// ABOUTME: Central domain controller for Dockyard CLI RPC requests, watch streaming, and GUI synchronization.
// ABOUTME: Serializes mutating operations per target, bounds concurrency, and shares live app state with GUI and Companion.

import Foundation

// MARK: - Runtime Bridge (Shared by GUI, Companion, and CLI)

struct LivePRCacheSnapshot: Sendable {
    let pr: GitHubPR
    let requiredChecks: [GitHubCheck]?
}

@MainActor
protocol DockyardRuntimeBridge: AnyObject {
    func currentProjects() -> [Project]
    func removeWorkstream(_ workstreamID: UUID, tmuxPath: String?) -> Bool
    func cachedPR(projectDirectory: String, branch: String) -> LivePRCacheSnapshot?
    func cachedBranchName(worktreePath: String?) -> String?
    func cachedTaskDescription(worktreePath: String?) -> String?
    func companionIsRunning() -> Bool
    func defaultCodingCLIRaw() -> String
    func openAgentBrowser(peerPID: pid_t, claimedID: String?, policy: CLIAccessPolicy, socket: String) async -> CLIRPCResponse
}

@MainActor
final class LiveDockyardRuntimeBridge: DockyardRuntimeBridge {
    static let shared = LiveDockyardRuntimeBridge()

    private weak var projectList: ProjectList?
    private weak var appEnvironment: AppEnvironment?
    private weak var surfaceCache: TerminalSurfaceCache?

    init() {}

    func attach(
        projectList: ProjectList,
        appEnvironment: AppEnvironment,
        surfaceCache: TerminalSurfaceCache
    ) {
        self.projectList = projectList
        self.appEnvironment = appEnvironment
        self.surfaceCache = surfaceCache
    }

    func currentProjects() -> [Project] {
        if let projectList {
            return projectList.items
        }
        return ProjectStore.load()
    }

    func openAgentBrowser(peerPID: pid_t, claimedID: String?, policy: CLIAccessPolicy, socket: String) async -> CLIRPCResponse {
        guard let cache = surfaceCache, let appEnvironment, let projectList else { return CLIAgentBrowser.denied }
        let tmux = appEnvironment.toolStatus.tmux.path
        return await CLIAgentBrowser.perform(
            identify: { await AgentBrowserPeer.identify(pid: peerPID, tmux: tmux, socket: socket) },
            authorize: { peer in
                guard let owner = peer.owner(
                    in: projectList.items, claimedID: claimedID, terminal: cache.browserCallerWorkstream
                ), policy.evaluateAgentBrowser(ownerID: owner.workstreamID, projectID: owner.projectID) == .allowed
                else { return nil }
                return owner
            },
            phoneControls: { BrowserBridge.browserControl.owner(in: $0) == .user },
            surface: { owner, create in
                let port = RunStateStore.loadValidated(for: owner.workstreamID)?.selectedPort
                    ?? PortAllocator.port(for: owner.directory)
                return try cache.agentBrowserSurface(
                    for: owner.workstreamID, directory: owner.directory, executable: appEnvironment.toolStatus.terminalBrowser.path,
                    port: port, allowCreation: create
                )
            }
        )
    }

    func removeWorkstream(_ workstreamID: UUID, tmuxPath: String?) -> Bool {
        let cache = surfaceCache ?? TerminalSurfaceCache.shared ?? TerminalSurfaceCache()
        if let projectList {
            guard let projectIndex = projectList.items.firstIndex(where: { $0.workstreams.contains(where: { $0.id == workstreamID }) }) else {
                return false
            }
            WorkstreamArchiver.remove(workstreamID, in: &projectList.items[projectIndex], surfaceCache: cache, tmuxPath: tmuxPath)
            ProjectStore.save(projectList.items)
            NotificationCenter.default.post(name: .workstreamRemoved, object: workstreamID)
            CompanionServer.shared.broadcastCurrentSnapshot()
            return true
        }

        var persisted = ProjectStore.load()
        guard let projectIndex = persisted.firstIndex(where: { $0.workstreams.contains(where: { $0.id == workstreamID }) }) else {
            return false
        }
        WorkstreamArchiver.remove(workstreamID, in: &persisted[projectIndex], surfaceCache: cache, tmuxPath: tmuxPath)
        ProjectStore.save(persisted)
        NotificationCenter.default.post(name: .workstreamRemoved, object: workstreamID)
        CompanionServer.shared.broadcastCurrentSnapshot()
        return true
    }

    func cachedPR(projectDirectory: String, branch: String) -> LivePRCacheSnapshot? {
        guard let env = appEnvironment,
              let pr = env.githubPR(for: projectDirectory, branch: branch)
        else { return nil }
        return LivePRCacheSnapshot(pr: pr, requiredChecks: env.requiredChecks(for: pr))
    }

    func cachedBranchName(worktreePath: String?) -> String? {
        appEnvironment?.branchName(for: worktreePath)
    }

    func cachedTaskDescription(worktreePath: String?) -> String? {
        appEnvironment?.taskDescription(for: worktreePath)
    }

    func companionIsRunning() -> Bool {
        CompanionServer.shared.isRunning
    }

    func defaultCodingCLIRaw() -> String {
        UserDefaults.standard.string(forKey: "dockyard.codingCLI") ?? ""
    }
}

// MARK: - Per-Target Operation Serializer

actor TargetOperationSerializer {
    private var inFlight: Set<String> = []

    func tryAcquire(_ key: String) -> Bool {
        if inFlight.contains(key) {
            return false
        }
        inFlight.insert(key)
        return true
    }

    func release(_ key: String) {
        inFlight.remove(key)
    }
}

// MARK: - Watch Event Hub

/// A reconnect may have a new client PID. Its project visibility, caller context
/// and requested sampling must still match the original stream.
struct CLIWatchScope: Equatable, Sendable {
    let projectFilter: String?
    let allowedProjectIDs: Set<String>?
    let workstreamID: String?
    let tmuxSession: String?
    let sampleMs: Int

    init(request: CLIRPCRequest, allowedProjectIDs: Set<String>?) {
        projectFilter = request.projectFilter
        self.allowedProjectIDs = allowedProjectIDs
        workstreamID = request.caller.workstreamId
        tmuxSession = request.caller.tmuxSession
        sampleMs = request.sampleMs ?? 50
    }
}

actor CLIWatchHub {
    private var sequence: UInt64 = 0
    private var history: [(scope: CLIWatchScope, event: CLIWatchEvent)] = []
    private let maxHistory = 128

    func nextSequence() -> UInt64 {
        sequence += 1
        return sequence
    }

    /// Assign and publish the sequence in one actor turn, including simultaneous subscribers.
    func record(scope: CLIWatchScope, makeEvent: @Sendable (UInt64) -> CLIWatchEvent) -> CLIWatchEvent {
        let event = makeEvent(nextSequence())
        history.append((scope, event))
        if history.count > maxHistory {
            history.removeFirst(history.count - maxHistory)
        }
        return event
    }

    func events(since seq: UInt64, scope: CLIWatchScope) -> (needsResync: Bool, events: [CLIWatchEvent]) {
        guard seq > 0, seq <= sequence, let oldest = history.first,
              seq >= oldest.event.sequence - 1
        else { return (true, []) }
        if let cursor = history.first(where: { $0.event.sequence == seq }), cursor.scope != scope {
            return (true, [])
        }
        return (false, history.compactMap { $0.scope == scope && $0.event.sequence > seq ? $0.event : nil })
    }
}

// MARK: - Main CLI Domain Controller

final class DockyardCLIController: @unchecked Sendable {
    struct Configuration: Sendable {
        var socketPath: String
        var tmuxSocket: String
        var tmuxPathOverride: String?
        var gitPathOverride: String?
        var macTornPathOverride: String?
        var launcherPath: String
        var urlScheme: String
        var agentStateDirectory: URL
        var runStateDirectory: URL
        var maxConcurrentInspectors: Int
        var defaultSampleMs: Int

        init(
            socketPath: String = CLISocketPaths.defaultSocketPath(),
            tmuxSocket: String = AppConstants.appID,
            tmuxPathOverride: String? = nil,
            gitPathOverride: String? = nil,
            macTornPathOverride: String? = nil,
            launcherPath: String = "/usr/local/bin/dy",
            urlScheme: String = AppConstants.urlScheme,
            agentStateDirectory: URL = AgentStateFiles.directoryURL,
            runStateDirectory: URL = RunStateStore.directoryURL,
            maxConcurrentInspectors: Int = 4,
            defaultSampleMs: Int = SystemMetricsCollector.defaultSampleIntervalMs
        ) {
            self.socketPath = socketPath
            self.tmuxSocket = tmuxSocket
            self.tmuxPathOverride = tmuxPathOverride
            self.gitPathOverride = gitPathOverride
            self.macTornPathOverride = macTornPathOverride
            self.launcherPath = launcherPath
            self.urlScheme = urlScheme
            self.agentStateDirectory = agentStateDirectory
            self.runStateDirectory = runStateDirectory
            self.maxConcurrentInspectors = max(1, min(maxConcurrentInspectors, 8))
            self.defaultSampleMs = defaultSampleMs
        }
    }

    let configuration: Configuration
    let policy: CLIAccessPolicy
    let messageLedger: CLIMessageLedger
    let pauseStore: CLIPauseStore
    let operationLedger: CLIOperationLedger
    let watchHub: CLIWatchHub
    private let serializer = TargetOperationSerializer()
    private let bridgeProvider: @MainActor @Sendable () -> any DockyardRuntimeBridge

    init(
        configuration: Configuration = Configuration(),
        policy: CLIAccessPolicy = CLIAccessPolicy(),
        messageLedger: CLIMessageLedger = CLIMessageLedger(),
        pauseStore: CLIPauseStore = CLIPauseStore(),
        operationLedger: CLIOperationLedger = CLIOperationLedger(),
        watchHub: CLIWatchHub = CLIWatchHub(),
        bridgeProvider: @escaping @MainActor @Sendable () -> any DockyardRuntimeBridge = { LiveDockyardRuntimeBridge.shared }
    ) {
        self.configuration = configuration
        self.policy = policy
        self.messageLedger = messageLedger
        self.pauseStore = pauseStore
        self.operationLedger = operationLedger
        self.watchHub = watchHub
        self.bridgeProvider = bridgeProvider
    }

    private func resolvedTmuxPath() -> String? {
        if let override = configuration.tmuxPathOverride {
            return override.isEmpty ? nil : override
        }
        return CommandLineTools.path(for: "tmux")
    }

    private func resolvedGitPath() -> String? {
        if let override = configuration.gitPathOverride {
            return override.isEmpty ? nil : override
        }
        return CommandLineTools.path(for: "git")
    }

    // MARK: - RPC Dispatch

    func handle(_ request: CLIRPCRequest, peerPID: pid_t? = nil) async -> CLIRPCResponse {
        if request.caller.protocolVersion != CLISchema.protocolVersion {
            return CLIRPCResponse(
                ok: false,
                exitCode: .unsupported,
                error: CLIErrorPayload(
                    code: .protocolIncompatible,
                    message: "CLI protocol v\(request.caller.protocolVersion) is incompatible with Dockyard protocol v\(CLISchema.protocolVersion).",
                    hint: "Reinstall the dy launcher from Dockyard Settings > Environment or update Dockyard."
                )
            )
        }

        // Doctor is allowed even in read-only/disabled modes so operators can diagnose policy state.
        if request.method == .doctor {
            return await handleDoctor(request)
        }

        if case let .denied(code, message, hint) = policy.evaluateRead(caller: request.caller) {
            return CLIRPCResponse(
                ok: false,
                exitCode: code.exitCode,
                error: CLIErrorPayload(code: code, message: message, hint: hint)
            )
        }

        switch request.method {
        case .agentBrowserOpen:
            guard request.target == nil, request.projectFilter == nil, request.messageText == nil,
                  request.dryRun == nil, request.requestId == nil, request.reason == nil,
                  request.includeOrphans == nil, request.orphansOnly == nil, request.ifIdle == nil,
                  request.keepWorktree == nil, request.expectRevision == nil, request.allowUntracked == nil,
                  request.pauseMode == nil, request.sampleMs == nil, request.sinceSequence == nil
            else {
                return CLIRPCResponse(ok: false, exitCode: .invalidArguments, error: CLIErrorPayload(
                    code: .invalidArguments,
                    message: NSLocalizedString("Agent Browser accepts no target or options.", comment: "Agent Browser CLI error")
                ))
            }
            guard let peerPID, peerPID > 1, policy.effectiveMode == .full else {
                return CLIAgentBrowser.denied
            }
            return await openAgentBrowser(peerPID: peerPID, claimedID: request.caller.workstreamId)
        case .doctor:
            return await handleDoctor(request)
        case .projectList:
            return await handleProjectList(request)
        case .workstreamList:
            return await handleWorkstreamList(request)
        case .workstreamStatus:
            return await handleWorkstreamStatus(request)
        case .resources:
            return await handleResources(request)
        case .sessionsList:
            return await handleSessionsList(request)
        case .workstreamClose:
            return await handleWorkstreamClose(request)
        case .sessionsClose:
            return await handleSessionClose(request)
        case .workstreamMessage:
            return await handleWorkstreamMessage(request)
        case .workstreamPause:
            return await handleWorkstreamPause(request)
        case .workstreamResume:
            return await handleWorkstreamResume(request)
        case .operationStatus:
            return handleOperationStatus(request)
        case .watch:
            return CLIRPCResponse(
                ok: false,
                exitCode: .invalidArguments,
                error: CLIErrorPayload(code: .invalidArguments, message: "watch must use streaming mode.")
            )
        }
    }

    @MainActor
    private func openAgentBrowser(peerPID: pid_t, claimedID: String?) async -> CLIRPCResponse {
        await bridgeProvider().openAgentBrowser(
            peerPID: peerPID, claimedID: claimedID, policy: policy, socket: configuration.tmuxSocket
        )
    }

    // MARK: - Doctor

    private func handleDoctor(_ request: CLIRPCRequest) async -> CLIRPCResponse {
        let allProjects = await MainActor.run { bridgeProvider().currentProjects() }
        let companionRunning = await MainActor.run { bridgeProvider().companionIsRunning() }
        let tmuxPath = resolvedTmuxPath()
        let tmuxVersion: String? = tmuxPath.flatMap { path in
            TmuxInspector.runTmux(tmuxPath: path, args: ["-V"], timeout: 1.5)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let launcherInspection = CLILauncherTemplate.inspect(
            atPath: configuration.launcherPath,
            urlScheme: configuration.urlScheme
        )
        let permissions = policy.permissionSummary(caller: request.caller, projects: allProjects)
        let macTorn = SystemMetricsCollector.readMacTornStatus(executablePath: configuration.macTornPathOverride)

        var actions: [String] = []
        if tmuxPath == nil {
            actions.append("Install tmux (brew install tmux) to enable persistent sessions, messaging, and orphan session inspection.")
        }
        if launcherInspection.status != .current {
            actions.append("Run 'dy --install' or click Install in Dockyard Settings > Environment to update the launcher (\(launcherInspection.status.rawValue)).")
        }
        if !permissions.canControl {
            actions.append("Local CLI control actions are currently restricted (\(policy.effectiveMode.rawValue)). Adjust in Dockyard Settings > Environment or \(policy.policyFileURL.path).")
        }

        let data = CLIDoctorData(
            clientVersion: request.caller.clientVersion,
            appVersion: AppConstants.displayVersion,
            appRunning: true,
            protocolVersion: request.caller.protocolVersion,
            appProtocolVersion: CLISchema.protocolVersion,
            protocolCompatible: true,
            socketPath: configuration.socketPath,
            socketReachable: true,
            tmuxAvailable: tmuxPath != nil,
            tmuxPath: tmuxPath,
            tmuxVersion: tmuxVersion,
            tmuxSocket: configuration.tmuxSocket,
            companionRunning: companionRunning,
            controlMode: policy.effectiveMode,
            permissions: permissions,
            capabilities: [
                "agent-browser.open",
                "project.list",
                "workstream.list",
                "workstream.status",
                "workstream.close",
                "workstream.message",
                "workstream.pause",
                "workstream.resume",
                "resources",
                "sessions.list",
                "sessions.close",
                "watch.jsonl",
                "operation.status",
            ],
            launcherStatus: launcherInspection.status.rawValue,
            launcherPath: configuration.launcherPath,
            macTorn: macTorn,
            actions: actions
        )
        return CLIRPCResponse(ok: true, exitCode: .ok, doctor: data)
    }

    // MARK: - Project List

    private func handleProjectList(_ request: CLIRPCRequest) async -> CLIRPCResponse {
        let allProjects = await MainActor.run { bridgeProvider().currentProjects() }
        let authorized = policy.filterAuthorizedProjects(allProjects)
        let gitPath = resolvedGitPath()

        let summaries: [CLIProjectSummary] = authorized.map { project in
            let isRepo = GitOperations.isGitRepo(at: project.directory)
            let defaultBranch = isRepo ? gitPath.flatMap {
                GitInspector.runGit(gitPath: $0, args: ["symbolic-ref", "--short", "-q", "HEAD"], in: project.directory, timeout: 1.5)?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            } : nil
            return CLIProjectSummary(
                id: project.id.uuidString.lowercased(),
                name: project.name,
                directory: project.directory,
                isGitRepo: isRepo,
                defaultBranch: defaultBranch,
                workstreamCount: project.workstreams.count,
                lastAccessedAt: project.lastAccessedAt
            )
        }

        return CLIRPCResponse(
            ok: true,
            exitCode: .ok,
            projectList: CLIProjectListData(generatedAt: Date(), projects: summaries)
        )
    }

    // MARK: - Workstream List & Snapshot Builder

    /// Each reader samples its own tmux server, processes and authorization. Only
    /// simultaneous Git queries with identical inputs can join the same task.
    private struct ReadContext {
        let now: Date
        let allProjects: [Project]
        let selectedProjects: [Project]
        let allowedIDs: Set<String>?
        let classification: TmuxClassificationResult
        let sample: ProcessTableSample

        var targets: [(project: Project, workstream: Workstream)] {
            selectedProjects.flatMap { p in p.workstreams.map { (p, $0) } }
        }
    }

    private struct Orphan {
        let session: InspectedTmuxSession
        let confidence: CLISessionOwnershipConfidence
        let project: Project?
    }

    private struct Worktree: Hashable, Sendable {
        let projectID: UUID
        let projectName: String
        let path: String
        let branch: String?
    }

    private struct GitTarget: Hashable, Sendable {
        let id: UUID
        let directory: String
        let projectID: UUID
        let projectDirectory: String
    }

    private struct GitRequest: Hashable, Sendable {
        let targets: [GitTarget]
        let orphanWorktrees: [Worktree]
        let gitPath: String?
        let projectFilter: String?
        let allowedIDs: Set<String>?
        let sampleMs: Int
    }

    private struct GitReports: Sendable {
        let statuses: [UUID: CLIGitStatus]
        let orphanWorktrees: [CLIOrphanWorktreeReport]
    }

    private let gitReads = CLIInFlightReads<GitRequest, GitReports>()

    private func prepareRead(
        caller: CLICallerContext,
        projectFilter: String?,
        sampleMs: Int?
    ) async throws(CLIErrorPayload) -> ReadContext {
        let now = Date()
        let allowedIDs = policy.allowedProjectIDs
        try checkReadAccess(caller, allowedIDs: allowedIDs)
        let allProjects = await MainActor.run { bridgeProvider().currentProjects() }
        let authorizedProjects = allProjects.filter { allowedIDs?.contains($0.id.uuidString.lowercased()) ?? true }
        let selectedProjects: [Project]
        if let projectFilter, !projectFilter.isEmpty {
            selectedProjects = [try resolveProjectFilter(projectFilter, in: authorizedProjects).get()]
        } else {
            selectedProjects = authorizedProjects
        }

        let tmuxPath = resolvedTmuxPath()
        let allTmuxSessions = TmuxInspector.inspectAllSessions(tmuxPath: tmuxPath, socket: configuration.tmuxSocket)
        let classification = TmuxInspector.classify(sessions: allTmuxSessions, projects: allProjects)

        let allPanePIDs = allTmuxSessions.flatMap { $0.panes.map(\.panePid) }.filter { $0 > 1 }
        let runStatePIDs = selectedProjects.flatMap(\.workstreams).compactMap { loadValidatedRunState(for: $0.id)?.pid }.filter { $0 > 1 }
        let sample = SystemMetricsCollector.sampleProcessTable(
            sampleIntervalMs: sampleMs ?? configuration.defaultSampleMs,
            portInspectionRootPIDs: allPanePIDs + runStatePIDs
        )
        return ReadContext(
            now: now, allProjects: allProjects, selectedProjects: selectedProjects,
            allowedIDs: allowedIDs, classification: classification, sample: sample
        )
    }

    private func checkReadAccess(_ caller: CLICallerContext, allowedIDs: Set<String>?) throws(CLIErrorPayload) {
        if case let .denied(code, message, hint) = policy.evaluateRead(caller: caller) {
            throw CLIErrorPayload(code: code, message: message, hint: hint)
        }
        guard allowedIDs == policy.allowedProjectIDs else {
            throw CLIErrorPayload(code: .permissionDenied, message: "Project is not in the authorized CLI project list.")
        }
    }

    private func inventory(_ projects: [Project]) -> [Worktree] {
        var entries: [Worktree] = []
        for project in projects where GitOperations.isGitRepo(at: project.directory) {
            let main = URL(fileURLWithPath: project.directory).standardizedFileURL.path
            for entry in GitOperations.listWorktreeEntries(at: project.directory) {
                guard URL(fileURLWithPath: entry.path).standardizedFileURL.path != main else { continue }
                entries.append(Worktree(projectID: project.id, projectName: project.name, path: entry.path, branch: entry.branch))
            }
        }
        return entries
    }

    private func ownershipPaths(_ entries: [Worktree]) -> [UUID: Set<String>] {
        var paths: [UUID: Set<String>] = [:]
        for entry in entries {
            paths[entry.projectID, default: []].insert(TmuxInspector.canonicalPath(entry.path))
        }
        return paths
    }

    /// Check all projects for ambiguous ownership, then apply the caller's visibility.
    private func discoverOrphans(
        _ context: ReadContext,
        projectFilter: String?,
        includeDisk: Bool
    ) -> (sessions: [Orphan], worktrees: [Worktree]) {
        let candidates = context.classification.orphanSessions
        guard includeDisk || !candidates.isEmpty else { return ([], []) }
        let entries = inventory(candidates.isEmpty ? context.selectedProjects : context.allProjects)
        let paths = ownershipPaths(entries)
        let selectedIDs = Set(context.selectedProjects.map(\.id))
        var sessions: [Orphan] = []
        for session in candidates {
            let (confidence, project) = TmuxInspector.resolveOrphanOwnership(
                session: session, projects: context.allProjects, worktreePathsByProject: paths
            )
            if let project {
                guard selectedIDs.contains(project.id) else { continue }
            } else if let projectFilter, !projectFilter.isEmpty {
                // A matching slug can surface an unknown session, never authorize a close.
                let slug = TmuxSession.sanitize(context.selectedProjects.first?.name ?? projectFilter).lowercased()
                guard session.parsedProjectSlug?.lowercased() == slug
                    || session.sessionName.lowercased().contains("/\(slug)/")
                else { continue }
            }
            sessions.append(Orphan(session: session, confidence: confidence, project: project))
        }

        guard includeDisk else { return (sessions, []) }
        let registered = context.allProjects.flatMap(\.workstreams).compactMap(\.worktreePath)
        let inUse = Set((registered + candidates.compactMap(\.primaryWorkingDirectory)).map(TmuxInspector.canonicalPath))
        let worktrees = entries.filter { selectedIDs.contains($0.projectID) && !inUse.contains(TmuxInspector.canonicalPath($0.path)) }
        return (sessions, worktrees)
    }

    private static func inspectGit(_ request: GitRequest, now: Date, workers: Int) async -> GitReports {
        // Preserve the registered order, even when individual inspections finish out of order.
        let statuses = await inspect(request.targets, workers: workers) { target in
            GitInspector.inspect(
                directory: target.directory,
                projectDirectory: target.projectDirectory,
                gitPath: request.gitPath,
                now: now
            )
        }
        let reports = await inspect(request.orphanWorktrees, workers: workers) { entry in
            CLIOrphanWorktreeReport(
                projectId: entry.projectID.uuidString.lowercased(),
                projectName: entry.projectName,
                path: entry.path,
                branch: entry.branch,
                isDirty: GitOperations.hasUncommittedChanges(at: entry.path),
                hasUnpushedCommits: GitOperations.hasUnpushedCommits(at: entry.path)
            )
        }
        return GitReports(
            statuses: Dictionary(zip(request.targets.map(\.id), statuses), uniquingKeysWith: { _, latest in latest }),
            orphanWorktrees: reports
        )
    }

    private static func inspect<Input: Sendable, Output: Sendable>(
        _ items: [Input],
        workers: Int,
        using operation: @escaping @Sendable (Input) -> Output
    ) async -> [Output] {
        await withTaskGroup(of: (Int, Output).self) { group in
            var results = [Output?](repeating: nil, count: items.count)
            var remaining = items.indices.makeIterator()
            func enqueueNext() {
                guard let index = remaining.next() else { return }
                group.addTask { (index, operation(items[index])) }
            }
            for _ in 0 ..< min(workers, items.count) { enqueueNext() }
            for await (index, result) in group {
                results[index] = result
                enqueueNext()
            }
            return results.compactMap { $0 }
        }
    }

    func buildWorkstreamListSnapshot(
        caller: CLICallerContext,
        projectFilter: String?,
        includeOrphans: Bool,
        sampleMs: Int?,
        watchPoll: Bool = false
    ) async -> Result<CLIWorkstreamListData, CLIErrorPayload> {
        let context: ReadContext
        do {
            context = try await prepareRead(caller: caller, projectFilter: projectFilter, sampleMs: sampleMs)
        } catch {
            return .failure(error)
        }
        let now = context.now
        let sample = context.sample
        let classification = context.classification
        let callerAncestors = SystemMetricsCollector.ancestorPIDs(of: caller.pid, in: sample)
        let gitPath = resolvedGitPath()
        // Watch diffs only contain workstreams and orphan sessions. Only an initial
        // snapshot needs the extra orphan worktree fields and optional queue status.
        let orphans = includeOrphans ? discoverOrphans(context, projectFilter: projectFilter, includeDisk: !watchPoll) : (sessions: [], worktrees: [])
        let targets = context.targets

        let defaultCLIRaw = await MainActor.run { bridgeProvider().defaultCodingCLIRaw() }

        // Pre-fetch MainActor cached metadata once for all targets
        struct MainActorWorkstreamMeta: Sendable {
            let cachedBranch: String?
            let cachedTaskTitle: String?
            let prSnapshot: LivePRCacheSnapshot?
        }

        var metaByID: [UUID: MainActorWorkstreamMeta] = [:]
        for (project, ws) in targets {
            let meta = await MainActor.run { () -> MainActorWorkstreamMeta in
                let bridge = bridgeProvider()
                let branch = bridge.cachedBranchName(worktreePath: ws.worktreePath)
                let title = bridge.cachedTaskDescription(worktreePath: ws.worktreePath)
                let pr = branch.flatMap { bridge.cachedPR(projectDirectory: project.directory, branch: $0) }
                return MainActorWorkstreamMeta(cachedBranch: branch, cachedTaskTitle: title, prSnapshot: pr)
            }
            metaByID[ws.id] = meta
        }

        let gitRequest = GitRequest(
            targets: targets.map { project, ws in
                GitTarget(
                    id: ws.id, directory: ws.workingDirectory(projectDirectory: project.directory),
                    projectID: project.id, projectDirectory: project.directory
                )
            },
            orphanWorktrees: orphans.worktrees,
            gitPath: gitPath,
            projectFilter: projectFilter,
            allowedIDs: context.allowedIDs,
            sampleMs: sampleMs ?? configuration.defaultSampleMs
        )
        let workers = configuration.maxConcurrentInspectors
        let inspection = await gitReads.begin(key: gitRequest) {
            await Self.inspectGit(gitRequest, now: now, workers: workers)
        }
        let reports = await inspection.value
        let gitByWorkstreamID = reports.statuses

        // Also resolve PR from real branch if cachedBranch was nil
        for (project, ws) in targets {
            if metaByID[ws.id]?.prSnapshot == nil, let realBranch = gitByWorkstreamID[ws.id]?.branch {
                let pr = await MainActor.run {
                    bridgeProvider().cachedPR(projectDirectory: project.directory, branch: realBranch)
                }
                if let pr {
                    let old = metaByID[ws.id]
                    metaByID[ws.id] = MainActorWorkstreamMeta(
                        cachedBranch: old?.cachedBranch ?? realBranch,
                        cachedTaskTitle: old?.cachedTaskTitle,
                        prSnapshot: pr
                    )
                }
            }
        }

        // Attribute processes deterministically without double-counting
        var claimedPIDs = Set<Int32>()
        var workstreamReports: [CLIWorkstreamReport] = []
        workstreamReports.reserveCapacity(targets.count)

        for (project, ws) in targets {
            let session = classification.workstreamSessions[ws.id]
            let git = gitByWorkstreamID[ws.id] ?? GitInspector.inspect(directory: ws.workingDirectory(projectDirectory: project.directory), projectDirectory: project.directory, gitPath: gitPath, now: now)
            let meta = metaByID[ws.id]
            let report = buildWorkstreamReport(
                project: project,
                workstream: ws,
                session: session,
                git: git,
                cachedTitle: meta?.cachedTaskTitle,
                prSnapshot: meta?.prSnapshot,
                defaultCLIRaw: defaultCLIRaw,
                sample: sample,
                claimedPIDs: &claimedPIDs,
                caller: caller,
                callerAncestors: callerAncestors,
                now: now
            )
            workstreamReports.append(report)
        }

        let orphanSessionReports = orphans.sessions.map { orphan in
            buildOrphanSessionReport(
                session: orphan.session,
                ownershipConfidence: orphan.confidence,
                project: orphan.project,
                sample: sample,
                claimedPIDs: &claimedPIDs,
                caller: caller,
                callerAncestors: callerAncestors,
                gitPath: gitPath,
                now: now
            )
        }

        let systemMemory = SystemMetricsCollector.systemMemoryPressure(now: now)
        let macTorn = watchPoll ? nil : SystemMetricsCollector.readMacTornStatus(executablePath: configuration.macTornPathOverride, now: now)
        do {
            try checkReadAccess(caller, allowedIDs: context.allowedIDs)
        } catch {
            return .failure(error)
        }
        return .success(CLIWorkstreamListData(
            generatedAt: now,
            projectFilter: projectFilter,
            workstreams: workstreamReports,
            orphanSessions: orphanSessionReports,
            orphanWorktrees: reports.orphanWorktrees,
            systemMemory: systemMemory,
            macTorn: macTorn
        ))
    }

    private func handleWorkstreamList(_ request: CLIRPCRequest) async -> CLIRPCResponse {
        let result = await buildWorkstreamListSnapshot(
            caller: request.caller,
            projectFilter: request.projectFilter,
            includeOrphans: request.includeOrphans ?? false,
            sampleMs: request.sampleMs
        )
        switch result {
        case let .success(data):
            return CLIRPCResponse(ok: true, exitCode: .ok, workstreamList: data)
        case let .failure(err):
            return CLIRPCResponse(ok: false, exitCode: err.code.exitCode, error: err)
        }
    }

    // MARK: - Workstream Status (Single Target)

    private func handleWorkstreamStatus(_ request: CLIRPCRequest) async -> CLIRPCResponse {
        guard let target = request.target?.trimmingCharacters(in: .whitespacesAndNewlines), !target.isEmpty else {
            return CLIRPCResponse(
                ok: false,
                exitCode: .invalidArguments,
                error: CLIErrorPayload(code: .invalidArguments, message: "Missing workstream identifier.")
            )
        }

        let snapshotResult = await buildWorkstreamListSnapshot(
            caller: request.caller,
            projectFilter: request.projectFilter,
            includeOrphans: false,
            sampleMs: request.sampleMs
        )
        guard case let .success(list) = snapshotResult else {
            if case let .failure(err) = snapshotResult {
                return CLIRPCResponse(ok: false, exitCode: err.code.exitCode, error: err)
            }
            return CLIRPCResponse(ok: false, exitCode: .internalError)
        }

        switch resolveWorkstreamTarget(target, in: list.workstreams, requireExactID: false) {
        case let .success(report):
            return CLIRPCResponse(ok: true, exitCode: .ok, workstreamStatus: report)
        case let .failure(err):
            return CLIRPCResponse(ok: false, exitCode: err.code.exitCode, error: err)
        }
    }

    // MARK: - Resources

    private func handleResources(_ request: CLIRPCRequest) async -> CLIRPCResponse {
        let context: ReadContext
        do {
            context = try await prepareRead(caller: request.caller, projectFilter: request.projectFilter, sampleMs: request.sampleMs)
        } catch {
            return CLIRPCResponse(ok: false, exitCode: error.code.exitCode, error: error)
        }

        // Resource rows need labels and process ownership, never publication, merge,
        // PR or close eligibility. Keep the same attribution order as the full list.
        let orphans = discoverOrphans(context, projectFilter: request.projectFilter, includeDisk: false)
        let targets = context.targets
        let titles = await MainActor.run {
            let bridge = bridgeProvider()
            return targets.map { bridge.cachedTaskDescription(worktreePath: $0.workstream.worktreePath) }
        }
        var entries: [CLIResourcesEntry] = []
        var claimedPIDs = Set<Int32>()
        for ((project, ws), title) in zip(targets, titles) {
            let workDir = ws.workingDirectory(projectDirectory: project.directory)
            let resources = workstreamResources(
                workstreamID: ws.id, session: context.classification.workstreamSessions[ws.id],
                rawSnapshot: loadAgentSnapshot(for: ws.id), sample: context.sample, claimedPIDs: &claimedPIDs
            )
            entries.append(CLIResourcesEntry(
                targetKind: "workstream",
                targetId: ws.id.uuidString.lowercased(),
                label: title ?? TaskDescriptionReader.read(for: workDir) ?? ws.name,
                projectName: project.name,
                resources: resources
            ))
        }
        for orphan in orphans.sessions {
            entries.append(CLIResourcesEntry(
                targetKind: "orphan_session",
                targetId: orphan.session.sessionId,
                label: orphan.session.sessionName,
                projectName: orphan.project?.name,
                resources: orphanResources(session: orphan.session, sample: context.sample, claimedPIDs: &claimedPIDs)
            ))
        }
        entries.sort { $0.resources.rssBytes > $1.resources.rssBytes }

        let systemMemory = SystemMetricsCollector.systemMemoryPressure(now: context.now)
        // The optional queue helper may take a full second to sample the system.
        // Keep the existing timeout representation without delaying process telemetry.
        let macTorn = SystemMetricsCollector.readMacTornStatus(
            executablePath: configuration.macTornPathOverride, now: context.now, timeout: 0.2
        )
        do {
            try checkReadAccess(request.caller, allowedIDs: context.allowedIDs)
        } catch {
            return CLIRPCResponse(ok: false, exitCode: error.code.exitCode, error: error)
        }
        let data = CLIResourcesData(
            generatedAt: context.now,
            cpuScale: "single_core_100",
            sampleIntervalMs: request.sampleMs ?? configuration.defaultSampleMs,
            systemMemory: systemMemory,
            macTorn: macTorn,
            entries: entries,
            unattributedServices: []
        )
        return CLIRPCResponse(ok: true, exitCode: .ok, resources: data)
    }

    // MARK: - Sessions List

    private func handleSessionsList(_ request: CLIRPCRequest) async -> CLIRPCResponse {
        let orphansOnly = request.orphansOnly ?? false
        let snapshotResult = await buildWorkstreamListSnapshot(
            caller: request.caller,
            projectFilter: request.projectFilter,
            includeOrphans: true,
            sampleMs: request.sampleMs
        )
        guard case let .success(list) = snapshotResult else {
            if case let .failure(err) = snapshotResult {
                return CLIRPCResponse(ok: false, exitCode: err.code.exitCode, error: err)
            }
            return CLIRPCResponse(ok: false, exitCode: .internalError)
        }

        var items: [CLISessionListItem] = []

        if !orphansOnly {
            let allProjects = await MainActor.run { bridgeProvider().currentProjects() }
            let allSessions = TmuxInspector.inspectAllSessions(tmuxPath: resolvedTmuxPath(), socket: configuration.tmuxSocket)
            let classified = TmuxInspector.classify(sessions: allSessions, projects: allProjects)
            let wsByID = Dictionary(uniqueKeysWithValues: list.workstreams.map { ($0.identity.workstreamId, $0) })

            for (wsUUID, session) in classified.workstreamSessions {
                guard let wsReport = wsByID[wsUUID.uuidString.lowercased()] else { continue }
                items.append(CLISessionListItem(
                    sessionId: session.sessionId,
                    sessionName: session.sessionName,
                    socket: session.socket,
                    isOrphan: false,
                    workstreamId: wsReport.identity.workstreamId,
                    projectId: wsReport.identity.projectId,
                    projectName: wsReport.identity.projectName,
                    role: session.role,
                    ownershipConfidence: .verified,
                    workingDirectory: wsReport.identity.workingDirectory,
                    attachedClients: session.attachedClients,
                    createdAt: session.createdAt,
                    lastActivityAt: session.lastActivityAt,
                    panes: session.panes,
                    closeEvaluation: wsReport.closeEvaluation
                ))
            }
        }

        for orphan in list.orphanSessions {
            items.append(CLISessionListItem(
                sessionId: orphan.sessionId,
                sessionName: orphan.sessionName,
                socket: orphan.socket,
                isOrphan: true,
                workstreamId: nil,
                projectId: orphan.projectId,
                projectName: orphan.projectName,
                role: orphan.role,
                ownershipConfidence: orphan.ownershipConfidence,
                workingDirectory: orphan.workingDirectory,
                attachedClients: orphan.attachedClients,
                createdAt: orphan.createdAt,
                lastActivityAt: orphan.lastActivityAt,
                panes: orphan.panes,
                closeEvaluation: orphan.closeEvaluation
            ))
        }

        items.sort { $0.sessionName < $1.sessionName }

        let data = CLISessionsListData(
            generatedAt: list.generatedAt,
            socket: configuration.tmuxSocket,
            orphansOnly: orphansOnly,
            sessions: items,
            orphanSessions: list.orphanSessions
        )
        return CLIRPCResponse(ok: true, exitCode: .ok, sessionsList: data)
    }

    // MARK: - Workstream Close (Dry-Run + Serialized Apply)

    private func handleWorkstreamClose(_ request: CLIRPCRequest) async -> CLIRPCResponse {
        guard let target = request.target?.trimmingCharacters(in: .whitespacesAndNewlines), !target.isEmpty else {
            return CLIRPCResponse(
                ok: false,
                exitCode: .invalidArguments,
                error: CLIErrorPayload(code: .invalidArguments, message: "Workstream close requires an exact workstream UUID.")
            )
        }
        guard let targetUUID = UUID(uuidString: target) else {
            return CLIRPCResponse(
                ok: false,
                exitCode: .invalidArguments,
                error: CLIErrorPayload(
                    code: .invalidArguments,
                    message: "Mutating operations require an exact workstream UUID, got '\(target)'.",
                    hint: "Run 'dy workstream list --json' to obtain the exact workstreamId."
                )
            )
        }

        let keepWorktree = request.keepWorktree ?? true
        guard keepWorktree else {
            return CLIRPCResponse(
                ok: false,
                exitCode: .unsupported,
                error: CLIErrorPayload(
                    code: .unsupported,
                    message: "Purging worktrees or deleting branches is intentionally forbidden from the CLI.",
                    hint: "Use --keep-worktree (default) to close safely while preserving files and branches."
                )
            )
        }

        let dryRun = request.dryRun ?? false
        let ifIdle = request.ifIdle ?? true
        let acceptedUntracked = Set(request.allowUntracked ?? [])

        if !dryRun, !acceptedUntracked.isEmpty, (request.expectRevision ?? "").isEmpty {
            return CLIRPCResponse(
                ok: false,
                exitCode: .invalidArguments,
                error: CLIErrorPayload(
                    code: .invalidArguments,
                    message: "--allow-untracked requires --expect-revision when applying a close.",
                    hint: "Run with --dry-run first to inspect exact untracked files and obtain the plan revision."
                )
            )
        }

        let targetKey = "workstream:\(targetUUID.uuidString.lowercased())"

        if !dryRun, let reqID = request.requestId, !reqID.isEmpty,
           let existing = operationLedger.lookup(kind: "workstream.close", targetId: targetUUID.uuidString.lowercased(), requestId: reqID)
        {
            return CLIRPCResponse(
                ok: existing.error == nil,
                exitCode: existing.error?.code.exitCode ?? (existing.closeResult?.partial == true ? .partialResult : .ok),
                error: existing.error,
                closeResult: existing.closeResult
            )
        }

        if !dryRun {
            let acquired = await serializer.tryAcquire(targetKey)
            if !acquired {
                return CLIRPCResponse(
                    ok: false,
                    exitCode: .stateChangedOrConflict,
                    error: CLIErrorPayload(
                        code: .busy,
                        message: "Another operation is already running on workstream \(targetUUID.uuidString.lowercased()).",
                        retryable: true
                    )
                )
            }
        }
        defer {
            if !dryRun {
                Task { await serializer.release(targetKey) }
            }
        }

        // Live inspection right before deciding/acting
        let allProjects = await MainActor.run { bridgeProvider().currentProjects() }
        guard let matchedProject = allProjects.first(where: { $0.workstreams.contains(where: { $0.id == targetUUID }) }),
              let matchedWS = matchedProject.workstreams.first(where: { $0.id == targetUUID })
        else {
            return CLIRPCResponse(
                ok: false,
                exitCode: .notFound,
                error: CLIErrorPayload(
                    code: .notFound,
                    message: "Workstream '\(targetUUID.uuidString.lowercased())' was not found."
                )
            )
        }

        let tmuxPath = resolvedTmuxPath()
        let gitPath = resolvedGitPath()
        let allSessions = TmuxInspector.inspectAllSessions(tmuxPath: tmuxPath, socket: configuration.tmuxSocket)
        let classified = TmuxInspector.classify(sessions: allSessions, projects: allProjects)
        let session = classified.workstreamSessions[targetUUID]

        let wsRoots = (session?.panes.map(\.panePid) ?? []) + ([loadValidatedRunState(for: targetUUID)?.pid].compactMap { $0 })
        let sample = SystemMetricsCollector.sampleProcessTable(
            sampleIntervalMs: request.sampleMs ?? 60,
            portInspectionRootPIDs: wsRoots.filter { $0 > 1 }
        )
        let callerAncestors = SystemMetricsCollector.ancestorPIDs(of: request.caller.pid, in: sample)
        let callerSessionNames = sessionNamesContainingAny(pids: callerAncestors, in: allSessions)

        if !dryRun {
            if case let .denied(code, message, hint) = policy.evaluateControl(
                caller: request.caller,
                targetWorkstreamID: targetUUID,
                targetSessionName: session?.sessionName,
                targetProjectID: matchedProject.id,
                projects: allProjects,
                callerOwnedSessionNames: callerSessionNames
            ) {
                return CLIRPCResponse(
                    ok: false,
                    exitCode: code.exitCode,
                    error: CLIErrorPayload(code: code, message: message, hint: hint)
                )
            }
        }

        let now = Date()
        let defaultCLIRaw = await MainActor.run { bridgeProvider().defaultCodingCLIRaw() }
        let cachedMeta = await MainActor.run { () -> (String?, LivePRCacheSnapshot?) in
            let bridge = bridgeProvider()
            let title = bridge.cachedTaskDescription(worktreePath: matchedWS.worktreePath)
            let branch = bridge.cachedBranchName(worktreePath: matchedWS.worktreePath)
            let pr = branch.flatMap { bridge.cachedPR(projectDirectory: matchedProject.directory, branch: $0) }
            return (title, pr)
        }
        let git = GitInspector.inspect(
            directory: matchedWS.workingDirectory(projectDirectory: matchedProject.directory),
            projectDirectory: matchedProject.directory,
            gitPath: gitPath,
            now: now
        )
        var claimedPIDs = Set<Int32>()
        let report = buildWorkstreamReport(
            project: matchedProject,
            workstream: matchedWS,
            session: session,
            git: git,
            cachedTitle: cachedMeta.0,
            prSnapshot: cachedMeta.1,
            defaultCLIRaw: defaultCLIRaw,
            sample: sample,
            claimedPIDs: &claimedPIDs,
            caller: request.caller,
            callerAncestors: callerAncestors,
            now: now,
            acceptedUntrackedExceptions: acceptedUntracked
        )

        let eval = report.closeEvaluation
        let affectedSessions = session.map { [$0.sessionName] } ?? []

        if let expected = request.expectRevision, !expected.isEmpty, expected != eval.revision {
            let resultData = CLICloseResultData(
                operationId: nil,
                targetKind: "workstream",
                workstreamId: report.identity.workstreamId,
                sessionId: nil,
                dryRun: dryRun,
                decision: eval.decision,
                reasons: eval.reasons,
                wouldClose: false,
                closed: false,
                partial: false,
                preservesWorktree: true,
                affectedSessions: affectedSessions,
                preservedItems: eval.preservedItems,
                acceptedUntrackedExceptions: acceptedUntracked.sorted(),
                revision: eval.revision
            )
            return CLIRPCResponse(
                ok: false,
                exitCode: .stateChangedOrConflict,
                warnings: eval.warnings,
                error: CLIErrorPayload(
                    code: .stateChanged,
                    message: "Workstream state changed since preview (expected \(expected), current \(eval.revision)).",
                    hint: "Re-run with --dry-run to inspect the updated state before closing.",
                    retryable: true,
                    reasons: eval.reasons
                ),
                closeResult: resultData
            )
        }

        let wouldClose = (eval.decision == .eligible) || (!ifIdle && !eval.reasons.contains("self_target_protected"))

        if dryRun {
            let data = CLICloseResultData(
                operationId: nil,
                targetKind: "workstream",
                workstreamId: report.identity.workstreamId,
                sessionId: nil,
                dryRun: true,
                decision: eval.decision,
                reasons: eval.reasons,
                wouldClose: wouldClose,
                closed: false,
                partial: false,
                preservesWorktree: true,
                affectedSessions: affectedSessions,
                preservedItems: eval.preservedItems,
                acceptedUntrackedExceptions: acceptedUntracked.sorted(),
                revision: eval.revision
            )
            return CLIRPCResponse(ok: true, exitCode: .ok, warnings: eval.warnings, closeResult: data)
        }

        // Refuse apply when decision is not eligible (when --if-idle, which is default)
        if !wouldClose {
            let opID = UUID().uuidString.lowercased()
            let errPayload = CLIErrorPayload(
                code: .blocked,
                message: "Refusing to close workstream \(report.identity.workstreamId): decision is '\(eval.decision.rawValue)'.",
                hint: "Resolve blocking conditions or inspect with 'dy workstream status \(report.identity.workstreamId) --json'.",
                reasons: eval.reasons,
                operationId: opID
            )
            let data = CLICloseResultData(
                operationId: opID,
                targetKind: "workstream",
                workstreamId: report.identity.workstreamId,
                sessionId: nil,
                dryRun: false,
                decision: eval.decision,
                reasons: eval.reasons,
                wouldClose: false,
                closed: false,
                partial: false,
                preservesWorktree: true,
                affectedSessions: affectedSessions,
                preservedItems: eval.preservedItems,
                acceptedUntrackedExceptions: acceptedUntracked.sorted(),
                revision: eval.revision
            )
            return CLIRPCResponse(ok: false, exitCode: .blocked, warnings: eval.warnings, error: errPayload, closeResult: data)
        }

        // Execute shared remove path inside Dockyard (NEVER purge!)
        let opID = UUID().uuidString.lowercased()
        let attributedPIDsBefore = report.resources.processes.map(\.pid)
        let removed = await MainActor.run {
            bridgeProvider().removeWorkstream(targetUUID, tmuxPath: tmuxPath)
        }

        // Also kill the exact session on our configured tmux socket (important for isolated test sockets)
        if let tmuxPath, let sessionName = session?.sessionName {
            TmuxInspector.killExactSession(tmuxPath: tmuxPath, socket: configuration.tmuxSocket, sessionName: sessionName)
        }
        pauseStore.remove(workstreamID: targetUUID)

        // Post-close verification: confirm row is gone and check for lingering processes/sessions
        let lingering = verifyPostClose(
            sessionName: session?.sessionName,
            attributedPIDs: attributedPIDsBefore,
            tmuxPath: tmuxPath
        )

        let isPartial = removed && !lingering.isEmpty
        let resultData = CLICloseResultData(
            operationId: opID,
            targetKind: "workstream",
            workstreamId: report.identity.workstreamId,
            sessionId: nil,
            dryRun: false,
            decision: eval.decision,
            reasons: isPartial ? ["lingering_processes_detected"] : eval.reasons,
            wouldClose: true,
            closed: removed,
            partial: isPartial,
            preservesWorktree: true,
            affectedSessions: affectedSessions,
            preservedItems: eval.preservedItems,
            lingeringPids: lingering,
            acceptedUntrackedExceptions: acceptedUntracked.sorted(),
            revision: eval.revision
        )

        let err: CLIErrorPayload?
        let exitCode: CLIExitCode
        if !removed {
            err = CLIErrorPayload(
                code: .notFound,
                message: "Workstream disappeared before removal could complete.",
                operationId: opID
            )
            exitCode = .notFound
        } else if isPartial {
            err = CLIErrorPayload(
                code: .partialResult,
                message: "Workstream removed from Dockyard, but \(lingering.count) process(es) or tmux session remained alive.",
                hint: "Inspect lingering PIDs \(lingering) before retrying.",
                reasons: ["lingering_processes_detected"],
                operationId: opID
            )
            exitCode = .partialResult
        } else {
            err = nil
            exitCode = .ok
        }

        operationLedger.record(CLIOperationRecord(
            operationId: opID,
            requestId: request.requestId,
            kind: "workstream.close",
            targetId: report.identity.workstreamId,
            status: isPartial ? "partial" : (removed ? "completed" : "failed"),
            recordedAt: Date(),
            closeResult: resultData,
            error: err
        ))

        return CLIRPCResponse(
            ok: err == nil,
            exitCode: exitCode,
            warnings: eval.warnings,
            error: err,
            closeResult: resultData
        )
    }

    // MARK: - Orphan Session Close (Dry-Run + Serialized Apply)

    private func handleSessionClose(_ request: CLIRPCRequest) async -> CLIRPCResponse {
        guard let target = request.target?.trimmingCharacters(in: .whitespacesAndNewlines), !target.isEmpty else {
            return CLIRPCResponse(
                ok: false,
                exitCode: .invalidArguments,
                error: CLIErrorPayload(code: .invalidArguments, message: "Session close requires an exact sessionId.")
            )
        }

        let dryRun = request.dryRun ?? false
        let ifIdle = request.ifIdle ?? true
        let acceptedUntracked = Set(request.allowUntracked ?? [])

        if !dryRun, !acceptedUntracked.isEmpty, (request.expectRevision ?? "").isEmpty {
            return CLIRPCResponse(
                ok: false,
                exitCode: .invalidArguments,
                error: CLIErrorPayload(
                    code: .invalidArguments,
                    message: "--allow-untracked requires --expect-revision when applying a close."
                )
            )
        }

        let targetKey = "session:\(target)"
        if !dryRun, let reqID = request.requestId, !reqID.isEmpty,
           let existing = operationLedger.lookup(kind: "sessions.close", targetId: target, requestId: reqID)
        {
            return CLIRPCResponse(
                ok: existing.error == nil,
                exitCode: existing.error?.code.exitCode ?? (existing.closeResult?.partial == true ? .partialResult : .ok),
                error: existing.error,
                closeResult: existing.closeResult
            )
        }

        if !dryRun {
            let acquired = await serializer.tryAcquire(targetKey)
            if !acquired {
                return CLIRPCResponse(
                    ok: false,
                    exitCode: .stateChangedOrConflict,
                    error: CLIErrorPayload(code: .busy, message: "Another operation is already running on session '\(target)'.", retryable: true)
                )
            }
        }
        defer {
            if !dryRun {
                Task { await serializer.release(targetKey) }
            }
        }

        let tmuxPath = resolvedTmuxPath()
        guard let tmuxPath else {
            return CLIRPCResponse(
                ok: false,
                exitCode: .unsupported,
                error: CLIErrorPayload(code: .unsupported, message: "tmux is not installed on this Mac.")
            )
        }

        let allProjects = await MainActor.run { bridgeProvider().currentProjects() }
        let allSessions = TmuxInspector.inspectAllSessions(tmuxPath: tmuxPath, socket: configuration.tmuxSocket)
        let classified = TmuxInspector.classify(sessions: allSessions, projects: allProjects)

        // Check if target belongs to a registered workstream (must be managed via workstream close!)
        if let managed = classified.workstreamSessions.first(where: { $0.value.sessionId == target }) {
            return CLIRPCResponse(
                ok: false,
                exitCode: .blocked,
                error: CLIErrorPayload(
                    code: .managedByWorkstream,
                    message: "Session '\(target)' belongs to registered workstream \(managed.key.uuidString.lowercased()).",
                    hint: "Use 'dy workstream close \(managed.key.uuidString.lowercased())' instead."
                )
            )
        }

        guard let session = classified.orphanSessions.first(where: { $0.sessionId == target }) else {
            return CLIRPCResponse(
                ok: false,
                exitCode: .notFound,
                error: CLIErrorPayload(
                    code: .notFound,
                    message: "Orphan session '\(target)' was not found on tmux socket '\(configuration.tmuxSocket)'.",
                    hint: "Session may already be closed or recreated with a new instance ID. Run 'dy sessions list --orphans --json'."
                )
            )
        }

        let worktreePathsByProject = ownershipPaths(inventory(allProjects))

        let (confidence, ownerProject) = TmuxInspector.resolveOrphanOwnership(
            session: session,
            projects: allProjects,
            worktreePathsByProject: worktreePathsByProject
        )

        let sessionRoots = session.panes.map(\.panePid).filter { $0 > 1 }
        let sample = SystemMetricsCollector.sampleProcessTable(
            sampleIntervalMs: request.sampleMs ?? 60,
            portInspectionRootPIDs: sessionRoots
        )
        let callerAncestors = SystemMetricsCollector.ancestorPIDs(of: request.caller.pid, in: sample)
        let callerSessionNames = sessionNamesContainingAny(pids: callerAncestors, in: allSessions)

        if !dryRun {
            if case let .denied(code, message, hint) = policy.evaluateControl(
                caller: request.caller,
                targetWorkstreamID: nil,
                targetSessionName: session.sessionName,
                targetProjectID: ownerProject?.id,
                projects: allProjects,
                callerOwnedSessionNames: callerSessionNames
            ) {
                return CLIRPCResponse(
                    ok: false,
                    exitCode: code.exitCode,
                    error: CLIErrorPayload(code: code, message: message, hint: hint)
                )
            }
        }

        var claimedPIDs = Set<Int32>()
        let orphanReport = buildOrphanSessionReport(
            session: session,
            ownershipConfidence: confidence,
            project: ownerProject,
            sample: sample,
            claimedPIDs: &claimedPIDs,
            caller: request.caller,
            callerAncestors: callerAncestors,
            gitPath: resolvedGitPath(),
            now: Date(),
            acceptedUntrackedExceptions: acceptedUntracked
        )

        let eval = orphanReport.closeEvaluation

        if let expected = request.expectRevision, !expected.isEmpty, expected != eval.revision {
            let data = CLICloseResultData(
                operationId: nil,
                targetKind: "orphan_session",
                workstreamId: nil,
                sessionId: session.sessionId,
                dryRun: dryRun,
                decision: eval.decision,
                reasons: eval.reasons,
                wouldClose: false,
                closed: false,
                partial: false,
                preservesWorktree: true,
                affectedSessions: [session.sessionName],
                preservedItems: eval.preservedItems,
                acceptedUntrackedExceptions: acceptedUntracked.sorted(),
                revision: eval.revision
            )
            return CLIRPCResponse(
                ok: false,
                exitCode: .stateChangedOrConflict,
                warnings: eval.warnings,
                error: CLIErrorPayload(
                    code: .stateChanged,
                    message: "Orphan session state changed since preview (expected \(expected), current \(eval.revision)).",
                    retryable: true,
                    reasons: eval.reasons
                ),
                closeResult: data
            )
        }

        // Unknown ownership is ALWAYS excluded from actions even without --if-idle.
        let canClose = (eval.decision == .eligible)
            || (!ifIdle && confidence == .verified && !eval.reasons.contains("self_target_protected"))

        if dryRun {
            let data = CLICloseResultData(
                operationId: nil,
                targetKind: "orphan_session",
                workstreamId: nil,
                sessionId: session.sessionId,
                dryRun: true,
                decision: eval.decision,
                reasons: eval.reasons,
                wouldClose: canClose,
                closed: false,
                partial: false,
                preservesWorktree: true,
                affectedSessions: [session.sessionName],
                preservedItems: eval.preservedItems,
                acceptedUntrackedExceptions: acceptedUntracked.sorted(),
                revision: eval.revision
            )
            return CLIRPCResponse(ok: true, exitCode: .ok, warnings: eval.warnings, closeResult: data)
        }

        if !canClose {
            let opID = UUID().uuidString.lowercased()
            let err = CLIErrorPayload(
                code: .blocked,
                message: "Refusing to close orphan session '\(session.sessionName)': decision is '\(eval.decision.rawValue)'.",
                reasons: eval.reasons,
                operationId: opID
            )
            let data = CLICloseResultData(
                operationId: opID,
                targetKind: "orphan_session",
                workstreamId: nil,
                sessionId: session.sessionId,
                dryRun: false,
                decision: eval.decision,
                reasons: eval.reasons,
                wouldClose: false,
                closed: false,
                partial: false,
                preservesWorktree: true,
                affectedSessions: [session.sessionName],
                preservedItems: eval.preservedItems,
                acceptedUntrackedExceptions: acceptedUntracked.sorted(),
                revision: eval.revision
            )
            return CLIRPCResponse(ok: false, exitCode: .blocked, warnings: eval.warnings, error: err, closeResult: data)
        }

        // Re-verify exact instance identity immediately before killing
        let recheck = TmuxInspector.inspectAllSessions(tmuxPath: tmuxPath, socket: configuration.tmuxSocket)
        guard recheck.contains(where: { $0.sessionId == session.sessionId }) else {
            return CLIRPCResponse(
                ok: false,
                exitCode: .stateChangedOrConflict,
                error: CLIErrorPayload(
                    code: .stateChanged,
                    message: "Orphan session instance changed or exited before close could execute.",
                    retryable: true
                )
            )
        }

        let opID = UUID().uuidString.lowercased()
        let pidsBefore = orphanReport.resources.processes.map(\.pid)
        let killed = TmuxInspector.killExactSession(
            tmuxPath: tmuxPath,
            socket: configuration.tmuxSocket,
            sessionName: session.sessionName
        )

        let lingering = verifyPostClose(
            sessionName: session.sessionName,
            attributedPIDs: pidsBefore,
            tmuxPath: tmuxPath
        )
        let isPartial = killed && !lingering.isEmpty

        let resultData = CLICloseResultData(
            operationId: opID,
            targetKind: "orphan_session",
            workstreamId: nil,
            sessionId: session.sessionId,
            dryRun: false,
            decision: eval.decision,
            reasons: isPartial ? ["lingering_processes_detected"] : eval.reasons,
            wouldClose: true,
            closed: killed,
            partial: isPartial,
            preservesWorktree: true,
            affectedSessions: [session.sessionName],
            preservedItems: eval.preservedItems,
            lingeringPids: lingering,
            acceptedUntrackedExceptions: acceptedUntracked.sorted(),
            revision: eval.revision
        )

        let err: CLIErrorPayload?
        let exitCode: CLIExitCode
        if !killed {
            err = CLIErrorPayload(code: .internalError, message: "Failed to close tmux session '\(session.sessionName)'.", operationId: opID)
            exitCode = .internalError
        } else if isPartial {
            err = CLIErrorPayload(
                code: .partialResult,
                message: "Tmux session closed, but \(lingering.count) attributed process(es) remained alive.",
                reasons: ["lingering_processes_detected"],
                operationId: opID
            )
            exitCode = .partialResult
        } else {
            err = nil
            exitCode = .ok
        }

        operationLedger.record(CLIOperationRecord(
            operationId: opID,
            requestId: request.requestId,
            kind: "sessions.close",
            targetId: session.sessionId,
            status: isPartial ? "partial" : (killed ? "completed" : "failed"),
            recordedAt: Date(),
            closeResult: resultData,
            error: err
        ))

        return CLIRPCResponse(ok: err == nil, exitCode: exitCode, warnings: eval.warnings, error: err, closeResult: resultData)
    }

    // MARK: - Workstream Messaging

    private func handleWorkstreamMessage(_ request: CLIRPCRequest) async -> CLIRPCResponse {
        guard let target = request.target?.trimmingCharacters(in: .whitespacesAndNewlines),
              let wsUUID = UUID(uuidString: target)
        else {
            return CLIRPCResponse(
                ok: false,
                exitCode: .invalidArguments,
                error: CLIErrorPayload(code: .invalidArguments, message: "Messaging requires an exact workstream UUID.")
            )
        }

        guard let text = request.messageText, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return CLIRPCResponse(
                ok: false,
                exitCode: .invalidArguments,
                error: CLIErrorPayload(code: .invalidArguments, message: "Message text cannot be empty.")
            )
        }

        guard text.utf8.count <= CLISchema.maxMessageBytes else {
            return CLIRPCResponse(
                ok: false,
                exitCode: .invalidArguments,
                error: CLIErrorPayload(
                    code: .invalidArguments,
                    message: "Message exceeds maximum allowed size (\(CLISchema.maxMessageBytes) bytes)."
                )
            )
        }

        let requestID = (request.requestId?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? UUID().uuidString.lowercased()

        // Idempotency & conflict check before doing anything
        switch messageLedger.lookup(workstreamID: wsUUID, requestID: requestID, text: text) {
        case let .duplicate(entry):
            let data = CLIMessageResultData(
                operationId: entry.operationId,
                workstreamId: wsUUID.uuidString.lowercased(),
                requestId: requestID,
                delivered: true,
                duplicate: true,
                deliveryStatus: "delivered_to_terminal",
                deliveredAt: entry.deliveredAt,
                targetSession: entry.targetSession,
                byteCount: entry.byteCount
            )
            return CLIRPCResponse(ok: true, exitCode: .ok, messageResult: data)
        case let .conflict(existingOpID):
            return CLIRPCResponse(
                ok: false,
                exitCode: .stateChangedOrConflict,
                error: CLIErrorPayload(
                    code: .conflict,
                    message: "requestId '\(requestID)' was already used for a different message on this workstream.",
                    hint: "Generate a new --request-id for a new message.",
                    operationId: existingOpID
                )
            )
        case .miss:
            break
        }

        let allProjects = await MainActor.run { bridgeProvider().currentProjects() }
        guard let project = allProjects.first(where: { $0.workstreams.contains(where: { $0.id == wsUUID }) }) else {
            return CLIRPCResponse(
                ok: false,
                exitCode: .notFound,
                error: CLIErrorPayload(code: .notFound, message: "Workstream '\(wsUUID.uuidString.lowercased())' was not found.")
            )
        }

        let tmuxPath = resolvedTmuxPath()
        let allSessions = TmuxInspector.inspectAllSessions(tmuxPath: tmuxPath, socket: configuration.tmuxSocket)
        let classified = TmuxInspector.classify(sessions: allSessions, projects: allProjects)
        let session = classified.workstreamSessions[wsUUID]

        if case let .denied(code, message, hint) = policy.evaluateControl(
            caller: request.caller,
            targetWorkstreamID: wsUUID,
            targetSessionName: session?.sessionName,
            targetProjectID: project.id,
            projects: allProjects
        ) {
            return CLIRPCResponse(
                ok: false,
                exitCode: code.exitCode,
                error: CLIErrorPayload(code: code, message: message, hint: hint)
            )
        }

        let rawSnapshot = loadAgentSnapshot(for: wsUUID)
        let liveState = rawSnapshot.map { AgentStateStore.decayedState($0, now: Date()) }
        let captured = (tmuxPath != nil && session != nil)
            ? TmuxInspector.capturePaneText(tmuxPath: tmuxPath!, socket: configuration.tmuxSocket, sessionName: session!.sessionName, lines: 50)
            : nil

        switch MessageSafetyChecker.evaluate(
            session: session,
            agentState: liveState,
            rawHookReason: rawSnapshot?.reason,
            capturedPaneText: captured
        ) {
        case .safe:
            break
        case let .unsupported(reason, message):
            return CLIRPCResponse(
                ok: false,
                exitCode: .unsupported,
                error: CLIErrorPayload(code: .unsupported, message: message, reasons: [reason])
            )
        case let .busy(reason, message):
            return CLIRPCResponse(
                ok: false,
                exitCode: .stateChangedOrConflict,
                error: CLIErrorPayload(code: .busy, message: message, retryable: true, reasons: [reason])
            )
        }

        guard let tmuxPath, let session else {
            return CLIRPCResponse(
                ok: false,
                exitCode: .unsupported,
                error: CLIErrorPayload(code: .unsupported, message: "tmux session unavailable.")
            )
        }

        let delivered = TmuxInspector.deliverText(
            tmuxPath: tmuxPath,
            socket: configuration.tmuxSocket,
            sessionName: session.sessionName,
            text: text,
            pressEnter: true
        )
        let opID = UUID().uuidString.lowercased()
        let now = Date()

        guard delivered else {
            return CLIRPCResponse(
                ok: false,
                exitCode: .internalError,
                error: CLIErrorPayload(code: .internalError, message: "Failed to deliver text to tmux session.", operationId: opID)
            )
        }

        let entry = CLIMessageLedgerEntry(
            operationId: opID,
            workstreamID: wsUUID,
            requestID: requestID,
            contentHash: CLIMessageLedger.contentHash(text),
            deliveredAt: now,
            targetSession: session.sessionName,
            byteCount: text.utf8.count
        )
        messageLedger.record(entry)

        let data = CLIMessageResultData(
            operationId: opID,
            workstreamId: wsUUID.uuidString.lowercased(),
            requestId: requestID,
            delivered: true,
            duplicate: false,
            deliveryStatus: "delivered_to_terminal",
            deliveredAt: now,
            targetSession: session.sessionName,
            byteCount: text.utf8.count
        )

        operationLedger.record(CLIOperationRecord(
            operationId: opID,
            requestId: requestID,
            kind: "workstream.message",
            targetId: wsUUID.uuidString.lowercased(),
            status: "completed",
            recordedAt: now,
            messageResult: data
        ))

        return CLIRPCResponse(ok: true, exitCode: .ok, messageResult: data)
    }

    // MARK: - Cooperative Pause / Resume

    private func handleWorkstreamPause(_ request: CLIRPCRequest) async -> CLIRPCResponse {
        guard let target = request.target?.trimmingCharacters(in: .whitespacesAndNewlines),
              let wsUUID = UUID(uuidString: target)
        else {
            return CLIRPCResponse(
                ok: false,
                exitCode: .invalidArguments,
                error: CLIErrorPayload(code: .invalidArguments, message: "Pause requires an exact workstream UUID.")
            )
        }

        let allProjects = await MainActor.run { bridgeProvider().currentProjects() }
        guard let project = allProjects.first(where: { $0.workstreams.contains(where: { $0.id == wsUUID }) }),
              let ws = project.workstreams.first(where: { $0.id == wsUUID })
        else {
            return CLIRPCResponse(
                ok: false,
                exitCode: .notFound,
                error: CLIErrorPayload(code: .notFound, message: "Workstream '\(wsUUID.uuidString.lowercased())' was not found.")
            )
        }

        let tmuxPath = resolvedTmuxPath()
        let allSessions = TmuxInspector.inspectAllSessions(tmuxPath: tmuxPath, socket: configuration.tmuxSocket)
        let classified = TmuxInspector.classify(sessions: allSessions, projects: allProjects)
        let session = classified.workstreamSessions[wsUUID]

        if case let .denied(code, message, hint) = policy.evaluateControl(
            caller: request.caller,
            targetWorkstreamID: wsUUID,
            targetSessionName: session?.sessionName,
            targetProjectID: project.id,
            projects: allProjects
        ) {
            return CLIRPCResponse(
                ok: false,
                exitCode: code.exitCode,
                error: CLIErrorPayload(code: code, message: message, hint: hint)
            )
        }

        let now = Date()
        let rawSnapshot = loadAgentSnapshot(for: wsUUID)
        let decayed = rawSnapshot.map { AgentStateStore.decayedState($0, now: now) != $0.state } ?? false
        let isCleanIdle = (rawSnapshot?.state == .idle && !decayed)

        // Cooperative advisory delivery if safe; NEVER Ctrl+C or SIGSTOP.
        var advisoryDelivery = "recorded_only"
        var deliveryNote = "Cooperative pause request recorded in Dockyard state and worktree marker (.dockyard-state/pause.json). No signal or Ctrl+C was sent."

        if let tmuxPath, let session {
            let captured = TmuxInspector.capturePaneText(tmuxPath: tmuxPath, socket: configuration.tmuxSocket, sessionName: session.sessionName, lines: 40)
            let safety = MessageSafetyChecker.evaluate(
                session: session,
                agentState: rawSnapshot.map { AgentStateStore.decayedState($0, now: now) },
                rawHookReason: rawSnapshot?.reason,
                capturedPaneText: captured
            )
            if safety == .safe {
                let reasonSuffix = (request.reason?.isEmpty == false) ? " Reason: \(request.reason!)." : ""
                let notice = "[Dockyard cooperative pause] Please finish the current step and pause before starting another heavy batch until resumed.\(reasonSuffix)"
                if TmuxInspector.deliverText(tmuxPath: tmuxPath, socket: configuration.tmuxSocket, sessionName: session.sessionName, text: notice, pressEnter: true) {
                    advisoryDelivery = "delivered_to_terminal"
                    deliveryNote = "Cooperative pause recorded and advisory notice delivered to terminal (not yet confirmed by agent until turn finishes)."
                }
            }
        }

        let info = pauseStore.requestPause(
            workstreamID: wsUUID,
            mode: request.pauseMode ?? "after_current",
            reason: request.reason,
            requestId: request.requestId,
            advisoryDelivery: advisoryDelivery,
            isAlreadyCleanIdle: isCleanIdle,
            worktreePath: ws.worktreePath,
            now: now
        )

        let opID = UUID().uuidString.lowercased()
        let data = CLIPauseResultData(
            operationId: opID,
            workstreamId: wsUUID.uuidString.lowercased(),
            pause: info,
            deliveryNote: deliveryNote
        )

        operationLedger.record(CLIOperationRecord(
            operationId: opID,
            requestId: request.requestId,
            kind: "workstream.pause",
            targetId: wsUUID.uuidString.lowercased(),
            status: "completed",
            recordedAt: now,
            pauseResult: data
        ))

        return CLIRPCResponse(ok: true, exitCode: .ok, pauseResult: data)
    }

    private func handleWorkstreamResume(_ request: CLIRPCRequest) async -> CLIRPCResponse {
        guard let target = request.target?.trimmingCharacters(in: .whitespacesAndNewlines),
              let wsUUID = UUID(uuidString: target)
        else {
            return CLIRPCResponse(
                ok: false,
                exitCode: .invalidArguments,
                error: CLIErrorPayload(code: .invalidArguments, message: "Resume requires an exact workstream UUID.")
            )
        }

        let allProjects = await MainActor.run { bridgeProvider().currentProjects() }
        guard let project = allProjects.first(where: { $0.workstreams.contains(where: { $0.id == wsUUID }) }),
              let ws = project.workstreams.first(where: { $0.id == wsUUID })
        else {
            return CLIRPCResponse(
                ok: false,
                exitCode: .notFound,
                error: CLIErrorPayload(code: .notFound, message: "Workstream '\(wsUUID.uuidString.lowercased())' was not found.")
            )
        }

        let tmuxPath = resolvedTmuxPath()
        let allSessions = TmuxInspector.inspectAllSessions(tmuxPath: tmuxPath, socket: configuration.tmuxSocket)
        let classified = TmuxInspector.classify(sessions: allSessions, projects: allProjects)
        let session = classified.workstreamSessions[wsUUID]

        if case let .denied(code, message, hint) = policy.evaluateControl(
            caller: request.caller,
            targetWorkstreamID: wsUUID,
            targetSessionName: session?.sessionName,
            targetProjectID: project.id,
            projects: allProjects
        ) {
            return CLIRPCResponse(
                ok: false,
                exitCode: code.exitCode,
                error: CLIErrorPayload(code: code, message: message, hint: hint)
            )
        }

        let (wasPaused, info) = pauseStore.resume(workstreamID: wsUUID, worktreePath: ws.worktreePath)
        let opID = UUID().uuidString.lowercased()
        let now = Date()

        // Does NOT reopen closed conversations or respawn dead sessions.
        let note: String
        if !wasPaused {
            note = "Workstream was not paused; pause state remains cleared."
        } else if session == nil {
            note = "Cooperative pause cleared. No live tmux session is attached; did not reopen any closed conversation."
        } else {
            note = "Cooperative pause cleared for active workstream."
        }

        let data = CLIPauseResultData(
            operationId: opID,
            workstreamId: wsUUID.uuidString.lowercased(),
            pause: info,
            deliveryNote: note
        )

        operationLedger.record(CLIOperationRecord(
            operationId: opID,
            requestId: request.requestId,
            kind: "workstream.resume",
            targetId: wsUUID.uuidString.lowercased(),
            status: "completed",
            recordedAt: now,
            pauseResult: data
        ))

        return CLIRPCResponse(ok: true, exitCode: .ok, pauseResult: data)
    }

    // MARK: - Operation Status Lookup

    private func handleOperationStatus(_ request: CLIRPCRequest) -> CLIRPCResponse {
        guard let opID = request.target?.trimmingCharacters(in: .whitespacesAndNewlines), !opID.isEmpty else {
            return CLIRPCResponse(
                ok: false,
                exitCode: .invalidArguments,
                error: CLIErrorPayload(code: .invalidArguments, message: "Missing operation ID.")
            )
        }
        guard let record = operationLedger.lookup(operationID: opID) else {
            return CLIRPCResponse(
                ok: false,
                exitCode: .notFound,
                error: CLIErrorPayload(code: .notFound, message: "Operation '\(opID)' not found or expired.")
            )
        }
        return CLIRPCResponse(ok: true, exitCode: .ok, operationRecord: record)
    }

    // MARK: - Helpers

    private func workstreamResources(
        workstreamID: UUID,
        session: InspectedTmuxSession?,
        rawSnapshot: AgentStateSnapshot?,
        sample: ProcessTableSample,
        claimedPIDs: inout Set<Int32>
    ) -> CLIWorkstreamResources {
        let rootPIDs = collectRootPIDs(workstreamID: workstreamID, session: session, agentSnapshot: rawSnapshot)
        let runSnapshot = loadValidatedRunState(for: workstreamID)
        return SystemMetricsCollector.attributeResources(
            rootPIDs: rootPIDs,
            agentPID: rawSnapshot?.pid,
            runStatePorts: runSnapshot?.detectedPorts ?? [],
            runStatePID: runSnapshot?.pid,
            sample: sample,
            claimedPIDs: &claimedPIDs,
            hasIncompleteRoots: session == nil
        )
    }

    private func orphanResources(
        session: InspectedTmuxSession,
        sample: ProcessTableSample,
        claimedPIDs: inout Set<Int32>
    ) -> CLIWorkstreamResources {
        let panePIDs = session.panes.map(\.panePid).filter { $0 > 1 }
        return SystemMetricsCollector.attributeResources(
            rootPIDs: panePIDs,
            runStatePorts: [],
            runStatePID: nil,
            sample: sample,
            claimedPIDs: &claimedPIDs,
            hasIncompleteRoots: false
        )
    }

    private func buildWorkstreamReport(
        project: Project,
        workstream: Workstream,
        session: InspectedTmuxSession?,
        git: CLIGitStatus,
        cachedTitle: String?,
        prSnapshot: LivePRCacheSnapshot?,
        defaultCLIRaw: String,
        sample: ProcessTableSample,
        claimedPIDs: inout Set<Int32>,
        caller: CLICallerContext,
        callerAncestors: Set<Int32>,
        now: Date,
        acceptedUntrackedExceptions: Set<String> = []
    ) -> CLIWorkstreamReport {
        let workDir = workstream.workingDirectory(projectDirectory: project.directory)
        let cli = CompanionServer.resolveCodingCLI(workstreamRaw: workstream.codingCLI, globalRaw: defaultCLIRaw)
        let caps = cli.capabilities

        let uiTitle = cachedTitle ?? TaskDescriptionReader.read(for: workDir) ?? workstream.name
        let stateStrategy: String
        switch caps.stateReportingStrategy {
        case .claudeHooks: stateStrategy = "claude_hooks"
        case .codexHooks: stateStrategy = "codex_hooks"
        case .agyHooks: stateStrategy = "agy_hooks"
        case .unavailable: stateStrategy = "unavailable"
        }

        let cliCaps = CLIProviderCapabilities(
            reportsMainAgentState: caps.reportsMainAgentState,
            reportsSubagentState: caps.reportsSubagentState,
            supportsTmuxPersistence: caps.supportsDockyardTmuxPersistence,
            supportsCLISessionResume: caps.supportsCLISessionResume,
            supportsLivePermissionControl: caps.supportsLivePermissionControl,
            supportsSafeMessaging: session != nil,
            supportsCooperativePause: true,
            stateReportingStrategy: stateStrategy
        )

        let identity = CLIWorkstreamIdentity(
            projectId: project.id.uuidString.lowercased(),
            projectName: project.name,
            projectDirectory: project.directory,
            workstreamId: workstream.id.uuidString.lowercased(),
            uiTitle: uiTitle,
            internalName: workstream.name,
            workingDirectory: workDir,
            worktreePath: workstream.worktreePath,
            branch: git.branch,
            provider: cli.rawValue,
            providerDisplayName: cli.displayName,
            capabilities: cliCaps,
            tmuxSessionName: session?.sessionName
        )

        // Activity (preserving original hook state and decay status)
        let rawSnapshot = loadAgentSnapshot(for: workstream.id)
        let subagents = caps.reportsSubagentState ? loadActiveSubagents(for: workstream.id) : []
        let decayedState = rawSnapshot.map { AgentStateStore.decayedState($0, now: now) }
        let isDecayed = (rawSnapshot != nil && decayedState != rawSnapshot?.state && subagents.isEmpty)

        let observedState: String
        let source: String
        if !subagents.isEmpty && rawSnapshot?.state != .waiting {
            observedState = "working"
            source = "hooks"
        } else if let rawSnapshot {
            observedState = (decayedState ?? rawSnapshot.state).rawValue
            source = "hooks"
        } else if session != nil {
            observedState = caps.reportsMainAgentState ? "unknown" : "unknown"
            source = "tmux_only"
        } else {
            observedState = "offline"
            source = "offline"
        }

        let observedAt = rawSnapshot?.updatedAt ?? session?.lastActivityAt
        let ageSeconds = observedAt.map { max(0, Int(now.timeIntervalSince($0))) }
        let waitingReason = (observedState == "waiting" || rawSnapshot?.state == .waiting) ? rawSnapshot?.reason : nil
        let needsHumanAttention = (observedState == "waiting") || (waitingReason == AgentStateReason.permissionPrompt) || (waitingReason == AgentStateReason.elicitationDialog)

        let resources = workstreamResources(
            workstreamID: workstream.id, session: session, rawSnapshot: rawSnapshot,
            sample: sample, claimedPIDs: &claimedPIDs
        )

        let earliestProcessStart = resources.processes.compactMap(\.startedAt).min()
        let processAgeSeconds = earliestProcessStart.map { max(0, Int(now.timeIntervalSince($0))) }
        let turnStartedAt: Date? = (observedState == "working") ? rawSnapshot?.updatedAt : nil
        let turnDurationSeconds: Int? = turnStartedAt.map { max(0, Int(now.timeIntervalSince($0))) }
        let idleDurationSeconds: Int? = (observedState == "idle") ? ageSeconds : nil

        let pauseInfo = pauseStore.info(
            for: workstream.id,
            currentAgentState: decayedState,
            decayed: isDecayed
        )

        let prStatus: CLIPRStatus? = prSnapshot.map { snap in
            let pr = snap.pr
            let effectiveChecks = snap.requiredChecks ?? pr.checks
            let summary = GitHubCheck.summary(effectiveChecks)
            let passed = effectiveChecks?.filter { $0.state == .passed }.count ?? 0
            let failed = effectiveChecks?.filter { $0.state == .failed || $0.state == .cancelled }.count ?? 0
            let pending = effectiveChecks?.filter { $0.state == .pending }.count ?? 0
            let total = effectiveChecks?.count ?? 0
            let reviewStr: String
            switch pr.reviewStatus {
            case .draft: reviewStr = "draft"
            case .changesRequested: reviewStr = "changes_requested"
            case .awaitingReview: reviewStr = "awaiting_review"
            case .approved: reviewStr = "approved"
            case .none: reviewStr = "none"
            }
            return CLIPRStatus(
                number: pr.number,
                title: pr.title,
                state: pr.state,
                url: pr.url,
                isDraft: pr.isDraft,
                hasConflicts: pr.hasConflicts,
                reviewStatus: reviewStr,
                checksSummary: summary.rawValue,
                checksPassed: passed,
                checksFailed: failed,
                checksPending: pending,
                checksTotal: total,
                checksStale: pr.checksAreStale(at: now),
                fetchedAt: pr.fetchedAt
            )
        }

        let nextStep = inferNextStep(
            observedState: observedState,
            waitingReason: waitingReason,
            resources: resources,
            git: git,
            pr: prStatus,
            pause: pauseInfo
        )

        let activity = CLIWorkstreamActivity(
            observedState: observedState,
            rawHookState: rawSnapshot?.state.rawValue,
            decayed: isDecayed,
            source: source,
            observedAt: observedAt,
            ageSeconds: ageSeconds,
            waitingReason: waitingReason,
            needsHumanAttention: needsHumanAttention,
            subagents: subagents,
            lastActivityAt: session?.lastActivityAt ?? observedAt,
            turnStartedAt: turnStartedAt,
            processAgeSeconds: processAgeSeconds,
            turnDurationSeconds: turnDurationSeconds,
            idleDurationSeconds: idleDurationSeconds,
            eta: nil,
            pause: pauseInfo,
            nextStep: nextStep
        )

        let isSelf = isCallerTargetingWorkstream(
            caller: caller,
            callerAncestors: callerAncestors,
            workstreamID: workstream.id,
            session: session
        )

        let closeEval = CloseEvaluator.evaluateWorkstream(
            identity: identity,
            activity: activity,
            resources: resources,
            git: git,
            pr: prStatus,
            isSelfTarget: isSelf,
            acceptedUntrackedExceptions: acceptedUntrackedExceptions
        )

        return CLIWorkstreamReport(
            identity: identity,
            activity: activity,
            resources: resources,
            git: git,
            pr: prStatus,
            closeEvaluation: closeEval
        )
    }

    private func buildOrphanSessionReport(
        session: InspectedTmuxSession,
        ownershipConfidence: CLISessionOwnershipConfidence,
        project: Project?,
        sample: ProcessTableSample,
        claimedPIDs: inout Set<Int32>,
        caller: CLICallerContext,
        callerAncestors: Set<Int32>,
        gitPath: String?,
        now: Date,
        acceptedUntrackedExceptions: Set<String> = []
    ) -> CLIOrphanSessionReport {
        let resources = orphanResources(session: session, sample: sample, claimedPIDs: &claimedPIDs)

        let git: CLIGitStatus?
        if let dir = session.primaryWorkingDirectory, !dir.isEmpty, FileManager.default.fileExists(atPath: dir) {
            git = GitInspector.inspect(
                directory: dir,
                projectDirectory: project?.directory ?? dir,
                gitPath: gitPath,
                now: now
            )
        } else {
            git = nil
        }

        let orphanAgentSnapshot = (session.envWorkstreamID ?? session.parsedWorkstreamUUID).flatMap { loadAgentSnapshot(for: $0) }
        let isSelf = isCallerTargetingSession(caller: caller, callerAncestors: callerAncestors, session: session)
        let eval = CloseEvaluator.evaluateOrphanSession(
            session: session,
            ownershipConfidence: ownershipConfidence,
            project: project,
            resources: resources,
            git: git,
            agentSnapshot: orphanAgentSnapshot,
            isSelfTarget: isSelf,
            now: now,
            acceptedUntrackedExceptions: acceptedUntrackedExceptions
        )

        let idleDuration = session.lastActivityAt.map { max(0, Int(now.timeIntervalSince($0))) }

        return CLIOrphanSessionReport(
            sessionId: session.sessionId,
            sessionName: session.sessionName,
            socket: session.socket,
            format: session.format,
            role: session.role,
            ownershipConfidence: ownershipConfidence,
            projectId: project?.id.uuidString.lowercased(),
            projectName: project?.name,
            projectDirectory: project?.directory,
            inferredWorkstreamId: (session.envWorkstreamID ?? session.parsedWorkstreamUUID)?.uuidString.lowercased(),
            workingDirectory: session.primaryWorkingDirectory,
            attachedClients: session.attachedClients,
            createdAt: session.createdAt,
            lastActivityAt: session.lastActivityAt,
            idleDurationSeconds: idleDuration,
            panes: session.panes,
            resources: resources,
            git: git,
            closeEvaluation: eval
        )
    }

    private func loadAgentSnapshot(for workstreamID: UUID) -> AgentStateSnapshot? {
        let url = configuration.agentStateDirectory.appendingPathComponent("\(workstreamID.uuidString.lowercased()).json")
        guard let snap = AgentStateFiles.load(from: url),
              RunStateStore.isProcessRunning(pid: snap.pid)
        else { return nil }
        return snap
    }

    private func loadActiveSubagents(for workstreamID: UUID) -> [CLISubagentInfo] {
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: configuration.agentStateDirectory,
            includingPropertiesForKeys: nil
        ) else { return [] }
        let prefix = "\(workstreamID.uuidString.lowercased())--"
        var list: [CLISubagentInfo] = []
        for url in entries where url.lastPathComponent.hasPrefix(prefix) && AgentSubagentFiles.isSubagentFile(url) {
            guard let snap = AgentSubagentFiles.load(from: url),
                  RunStateStore.isProcessRunning(pid: snap.pid)
            else { continue }
            list.append(CLISubagentInfo(id: snap.agentID, type: snap.agentType, updatedAt: snap.updatedAt))
        }
        return list.sorted { $0.id < $1.id }
    }

    private func loadValidatedRunState(for workstreamID: UUID) -> RunStateSnapshot? {
        let url = configuration.runStateDirectory.appendingPathComponent("\(workstreamID.uuidString.lowercased()).json")
        return RunStateStore.loadValidated(for: workstreamID, from: url)
    }

    private func collectRootPIDs(
        workstreamID: UUID,
        session: InspectedTmuxSession?,
        agentSnapshot: AgentStateSnapshot?
    ) -> [Int32] {
        let selfPID = getpid()
        var pids: [Int32] = []
        if let session {
            pids.append(contentsOf: session.panes.map(\.panePid).filter { $0 > 1 && $0 != selfPID })
        }
        if let pid = agentSnapshot?.pid, pid > 1, pid != selfPID, !pids.contains(pid) {
            pids.append(pid)
        }
        return pids
    }

    private func isCallerTargetingWorkstream(
        caller: CLICallerContext,
        callerAncestors: Set<Int32>,
        workstreamID: UUID,
        session: InspectedTmuxSession?
    ) -> Bool {
        if let wsStr = caller.workstreamId?.lowercased(), wsStr == workstreamID.uuidString.lowercased() {
            return true
        }
        if let session {
            return isCallerTargetingSession(caller: caller, callerAncestors: callerAncestors, session: session)
        }
        return false
    }

    private func isCallerTargetingSession(
        caller: CLICallerContext,
        callerAncestors: Set<Int32>,
        session: InspectedTmuxSession
    ) -> Bool {
        if let callerSession = caller.tmuxSession, !callerSession.isEmpty, callerSession == session.sessionName {
            return true
        }
        return session.panes.contains { pane in
            pane.panePid > 1 && callerAncestors.contains(pane.panePid)
        }
    }

    private func sessionNamesContainingAny(pids: Set<Int32>, in sessions: [InspectedTmuxSession]) -> Set<String> {
        var result = Set<String>()
        for session in sessions {
            if session.panes.contains(where: { $0.panePid > 1 && pids.contains($0.panePid) }) {
                result.insert(session.sessionName)
            }
        }
        return result
    }

    private func verifyPostClose(
        sessionName: String?,
        attributedPIDs: [Int32],
        tmuxPath: String?
    ) -> [Int32] {
        // Give SIGTERM a brief grace window to exit cleanly
        for _ in 0 ..< 5 {
            let alive = attributedPIDs.filter { $0 > 1 && $0 != getpid() && RunStateStore.isProcessRunning(pid: $0) }
            let sessionAlive: Bool
            if let tmuxPath, let sessionName {
                sessionAlive = TmuxInspector.inspectAllSessions(tmuxPath: tmuxPath, socket: configuration.tmuxSocket)
                    .contains { $0.sessionName == sessionName }
            } else {
                sessionAlive = false
            }
            if alive.isEmpty && !sessionAlive {
                return []
            }
            Thread.sleep(forTimeInterval: 0.08)
        }

        return attributedPIDs.filter { $0 > 1 && $0 != getpid() && RunStateStore.isProcessRunning(pid: $0) }
    }

    private func inferNextStep(
        observedState: String,
        waitingReason: String?,
        resources: CLIWorkstreamResources,
        git: CLIGitStatus,
        pr: CLIPRStatus?,
        pause: CLIPauseInfo
    ) -> String {
        if observedState == "waiting" {
            return waitingReason == AgentStateReason.permissionPrompt ? "approve_or_deny_permission" : "answer_agent"
        }
        if pause.state == .pauseRequested {
            return "await_turn_boundary_pause"
        }
        if pause.state == .paused {
            return "resume_when_ready"
        }
        if observedState == "working" {
            return "monitor_active_turn"
        }
        if !resources.listeningPorts.isEmpty {
            return "keep_active_server"
        }
        if !git.stagedFiles.isEmpty || !git.modifiedFiles.isEmpty || !git.untrackedFiles.isEmpty {
            return "commit_or_review_local_changes"
        }
        if (git.unpushedCommits ?? 0) > 0 {
            return "push_local_commits"
        }
        if let pr, pr.state == "OPEN" {
            return pr.checksSummary == "failed" ? "fix_failing_pr_checks" : "safe_to_close_keep_pr"
        }
        return "review_close_plan"
    }

    // MARK: - Target Resolution (UUID, Path, or Unambiguous Name)

    func resolveProjectFilter(_ filter: String, in projects: [Project]) -> Result<Project, CLIErrorPayload> {
        let trimmed = filter.trimmingCharacters(in: .whitespacesAndNewlines)

        // 1. Exact UUID
        if let uuid = UUID(uuidString: trimmed),
           let match = projects.first(where: { $0.id == uuid })
        {
            return .success(match)
        }

        // 2. Exact canonical path
        let canonical = TmuxInspector.canonicalPath(NSString(string: trimmed).expandingTildeInPath)
        let pathMatches = projects.filter { TmuxInspector.canonicalPath($0.directory) == canonical }
        if pathMatches.count == 1 {
            return .success(pathMatches[0])
        }
        if pathMatches.count > 1 {
            return .failure(ambiguousProjectError(query: trimmed, matches: pathMatches))
        }

        // 3. Exact case-insensitive name
        let nameMatches = projects.filter { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }
        if nameMatches.count == 1 {
            return .success(nameMatches[0])
        }
        if nameMatches.count > 1 {
            return .failure(ambiguousProjectError(query: trimmed, matches: nameMatches))
        }

        return .failure(CLIErrorPayload(
            code: .notFound,
            message: "Project '\(trimmed)' was not found among authorized projects.",
            hint: "Run 'dy project list --json' to list available projects."
        ))
    }

    private func ambiguousProjectError(query: String, matches: [Project]) -> CLIErrorPayload {
        CLIErrorPayload(
            code: .ambiguousTarget,
            message: "Project '\(query)' is ambiguous (\(matches.count) matches). Use an exact project UUID or directory.",
            candidates: matches.map {
                CLIAmbiguousCandidate(id: $0.id.uuidString.lowercased(), kind: "project", name: $0.name, directory: $0.directory)
            }
        )
    }

    func resolveWorkstreamTarget(
        _ query: String,
        in reports: [CLIWorkstreamReport],
        requireExactID: Bool
    ) -> Result<CLIWorkstreamReport, CLIErrorPayload> {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)

        // 1. Exact UUID
        if let uuid = UUID(uuidString: trimmed) {
            let lowered = uuid.uuidString.lowercased()
            if let found = reports.first(where: { $0.identity.workstreamId == lowered }) {
                return .success(found)
            }
            return .failure(CLIErrorPayload(
                code: .notFound,
                message: "Workstream '\(lowered)' was not found."
            ))
        }

        if requireExactID {
            return .failure(CLIErrorPayload(
                code: .invalidArguments,
                message: "An exact workstream UUID is required."
            ))
        }

        // 2. Canonical path
        let canonical = TmuxInspector.canonicalPath(NSString(string: trimmed).expandingTildeInPath)
        let pathMatches = reports.filter { TmuxInspector.canonicalPath($0.identity.workingDirectory) == canonical }
        if pathMatches.count == 1 {
            return .success(pathMatches[0])
        }
        if pathMatches.count > 1 {
            return .failure(ambiguousWorkstreamError(query: trimmed, matches: pathMatches))
        }

        // 3. Exact match on internalName, uiTitle, or branch (case-insensitive)
        let nameMatches = reports.filter {
            $0.identity.internalName.caseInsensitiveCompare(trimmed) == .orderedSame
                || $0.identity.uiTitle.caseInsensitiveCompare(trimmed) == .orderedSame
                || ($0.identity.branch?.caseInsensitiveCompare(trimmed) == .orderedSame)
        }
        if nameMatches.count == 1 {
            return .success(nameMatches[0])
        }
        if nameMatches.count > 1 {
            return .failure(ambiguousWorkstreamError(query: trimmed, matches: nameMatches))
        }

        return .failure(CLIErrorPayload(
            code: .notFound,
            message: "Workstream '\(trimmed)' was not found.",
            hint: "Run 'dy workstream list --json' to list available workstreams."
        ))
    }

    private func ambiguousWorkstreamError(query: String, matches: [CLIWorkstreamReport]) -> CLIErrorPayload {
        CLIErrorPayload(
            code: .ambiguousTarget,
            message: "Workstream '\(query)' is ambiguous (\(matches.count) matches). Specify --project or use the exact workstreamId.",
            candidates: matches.map {
                CLIAmbiguousCandidate(
                    id: $0.identity.workstreamId,
                    kind: "workstream",
                    name: $0.identity.uiTitle,
                    projectName: $0.identity.projectName,
                    directory: $0.identity.workingDirectory
                )
            }
        )
    }
}
