// ABOUTME: Unit and integration tests for Dockyard CLI domain logic, access policy, privacy,
// ABOUTME: decayed/no-hook evaluation, ambiguity, renamed workstreams, and Companion compatibility.

@testable import Dockyard
import XCTest

@MainActor
final class MockRuntimeBridge: DockyardRuntimeBridge {
    var projects: [Project]
    var prsByKey: [String: LivePRCacheSnapshot] = [:]
    var titlesByPath: [String: String] = [:]
    var beforeReadingTitle: (() -> Void)?
    var branchesByPath: [String: String] = [:]
    var companionRunning: Bool = false
    var defaultCLI: String = "claude"
    var removedWorkstreamIDs: [UUID] = []
    private(set) var browserPeerPID: pid_t?

    func openAgentBrowser(peerPID: pid_t, claimedID _: String?, policy _: CLIAccessPolicy, socket _: String) async -> CLIRPCResponse {
        browserPeerPID = peerPID
        return CLIAgentBrowser.denied
    }

    init(projects: [Project] = []) {
        self.projects = projects
    }

    func currentProjects() -> [Project] { projects }

    func removeWorkstream(_ workstreamID: UUID, tmuxPath: String?) -> Bool {
        guard let pi = projects.firstIndex(where: { $0.workstreams.contains(where: { $0.id == workstreamID }) }) else {
            return false
        }
        projects[pi].workstreams.removeAll { $0.id == workstreamID }
        removedWorkstreamIDs.append(workstreamID)
        return true
    }

    func cachedPR(projectDirectory: String, branch: String) -> LivePRCacheSnapshot? {
        prsByKey["\(projectDirectory)|\(branch)"]
    }

    func cachedBranchName(worktreePath: String?) -> String? {
        worktreePath.flatMap { branchesByPath[$0] }
    }

    func cachedTaskDescription(worktreePath: String?) -> String? {
        beforeReadingTitle?()
        return worktreePath.flatMap { titlesByPath[$0] }
    }

    func companionIsRunning() -> Bool { companionRunning }
    func defaultCodingCLIRaw() -> String { defaultCLI }
}

final class CLIDomainAndPolicyTests: XCTestCase {
    private var root: URL!
    private var defaultsSuiteName: String!
    private var defaults: UserDefaults!

    override func setUpWithError() throws {
        try super.setUpWithError()
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("dockyard-cli-domain-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defaultsSuiteName = "dockyard.cli.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: defaultsSuiteName)!
    }

    override func tearDownWithError() throws {
        defaults.removePersistentDomain(forName: defaultsSuiteName)
        try? FileManager.default.removeItem(at: root)
        try super.tearDownWithError()
    }

    private func makeGitRepo(named name: String, withRemote: Bool = true) throws -> (repo: URL, bare: URL?) {
        let repo = root.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
        runGit(["init", "-b", "main"], in: repo)
        runGit(["config", "user.email", "test@dockyard.local"], in: repo)
        runGit(["config", "user.name", "Dockyard Test"], in: repo)
        try Data("hello\n".utf8).write(to: repo.appendingPathComponent("README.md"))
        runGit(["add", "README.md"], in: repo)
        runGit(["commit", "-m", "initial"], in: repo)

        var bareURL: URL?
        if withRemote {
            let bare = root.appendingPathComponent("\(name)-remote.git", isDirectory: true)
            runGit(["init", "--bare", bare.path], in: root)
            runGit(["remote", "add", "origin", bare.path], in: repo)
            runGit(["push", "-u", "origin", "main"], in: repo)
            bareURL = bare
        }
        return (repo, bareURL)
    }

    @discardableResult
    private func runGit(_ args: [String], in dir: URL) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: CommandLineTools.path(for: "git") ?? "/usr/bin/git")
        p.arguments = ["-C", dir.path] + args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        try? p.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(data: data, encoding: .utf8) ?? ""
    }

    private func writeAgentState(_ snap: AgentStateSnapshot, id: UUID, in dir: URL) throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        let data = try enc.encode(snap)
        try data.write(to: dir.appendingPathComponent("\(id.uuidString.lowercased()).json"))
    }

    private func caller(workstreamId: String? = nil, tmuxSession: String? = nil) -> CLICallerContext {
        CLICallerContext(
            clientVersion: "0.2.8-test",
            protocolVersion: CLISchema.protocolVersion,
            pid: getpid(),
            workstreamId: workstreamId,
            tmuxSession: tmuxSession
        )
    }

    private func resourceProject(_ name: String) throws -> Project {
        let directory = root.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let stream = Workstream(name: "same-name", worktreePath: directory.path, codingCLI: "codex")
        return Project(name: name, directory: directory.path, workstreams: [stream])
    }

    private func resourceController(_ projects: [Project], revokeDuringRead: Bool = false) async -> DockyardCLIController {
        let policy = CLIAccessPolicy(defaults: defaults, configDirectory: root)
        policy.setMode(.readOnly)
        let bridge = await MainActor.run {
            let bridge = MockRuntimeBridge(projects: projects)
            if revokeDuringRead {
                bridge.beforeReadingTitle = { policy.setMode(.disabled) }
            }
            return bridge
        }
        return DockyardCLIController(
            configuration: .init(
                socketPath: root.appendingPathComponent("ctrl.sock").path,
                tmuxSocket: "dy-test-\(UUID().uuidString.prefix(8))",
                tmuxPathOverride: "",
                gitPathOverride: "",
                macTornPathOverride: "",
                agentStateDirectory: root.appendingPathComponent("agent-state"),
                runStateDirectory: root.appendingPathComponent("run-state"),
                defaultSampleMs: 0
            ),
            policy: policy,
            pauseStore: CLIPauseStore(directoryURL: root.appendingPathComponent("pause")),
            bridgeProvider: { bridge }
        )
    }

    func testConcurrentResourcesKeepProjectAndSampleScopeWithoutTmux() async throws {
        let alpha = try resourceProject("alpha")
        let beta = try resourceProject("beta")
        let controller = await resourceController([alpha, beta])
        let request = CLIRPCRequest(method: .resources, caller: caller(), projectFilter: alpha.name, sampleMs: 25)
        let otherProject = CLIRPCRequest(method: .resources, caller: caller(), projectFilter: beta.name, sampleMs: 25)
        let instant = CLIRPCRequest(method: .resources, caller: caller(), projectFilter: alpha.name, sampleMs: 0)

        async let first = controller.handle(request)
        async let equivalent = controller.handle(request)
        async let differentFilter = controller.handle(otherProject)
        async let differentInterval = controller.handle(instant)
        let (a, b, c, d) = await (first, equivalent, differentFilter, differentInterval)

        for (response, project, interval) in [(a, alpha, 25), (b, alpha, 25), (c, beta, 25), (d, alpha, 0)] {
            XCTAssertTrue(response.ok)
            let data = try XCTUnwrap(response.resources)
            XCTAssertEqual(data.sampleIntervalMs, interval)
            XCTAssertEqual(data.entries.count, 1)
            let entry = try XCTUnwrap(data.entries.first)
            XCTAssertEqual(entry.targetKind, "workstream")
            XCTAssertEqual(entry.targetId, project.workstreams[0].id.uuidString.lowercased())
            XCTAssertEqual(entry.projectName, project.name)
            XCTAssertEqual(entry.resources.sampleIntervalMs, interval)
            XCTAssertTrue(entry.resources.isPartialEstimate)
            XCTAssertEqual(entry.resources.partialReason, "no_attributed_root_processes")
            XCTAssertTrue(entry.resources.processes.isEmpty)
        }
    }

    func testResourcesRecheckProjectScopeAndReadPermissionAfterRevocation() async throws {
        let alpha = try resourceProject("alpha")
        let beta = try resourceProject("beta")
        let controller = await resourceController([alpha, beta])
        let all = CLIRPCRequest(method: .resources, caller: caller())
        let filtered = CLIRPCRequest(method: .resources, caller: caller(), projectFilter: alpha.name)

        let initial = await controller.handle(all)
        let scoped = await controller.handle(filtered)
        XCTAssertEqual(initial.resources?.entries.count, 2)
        XCTAssertEqual(scoped.resources?.entries.map(\.targetId), [alpha.workstreams[0].id.uuidString.lowercased()])

        let restricted = CLIPolicyConfigFile(allowedProjectIds: [beta.id.uuidString])
        try JSONEncoder().encode(restricted).write(to: controller.policy.policyFileURL, options: .atomic)
        let remaining = await controller.handle(all)
        let hidden = await controller.handle(filtered)
        XCTAssertEqual(remaining.resources?.entries.map(\.targetId), [beta.workstreams[0].id.uuidString.lowercased()])
        XCTAssertFalse(hidden.ok)
        XCTAssertEqual(hidden.error?.code, .notFound)
        XCTAssertNil(hidden.resources)

        controller.policy.setMode(.disabled)
        let denied = await controller.handle(all)
        XCTAssertFalse(denied.ok)
        XCTAssertEqual(denied.error?.code, .permissionDenied)
        XCTAssertEqual(denied.exitCode, CLIExitCode.permissionDenied.rawValue)
        XCTAssertNil(denied.resources)
    }

    func testResourcesDiscardInFlightResponseWhenAccessIsRevoked() async throws {
        let project = try resourceProject("revoked")
        let controller = await resourceController([project], revokeDuringRead: true)
        let response = await controller.handle(CLIRPCRequest(method: .resources, caller: caller(), sampleMs: 0))
        XCTAssertEqual(controller.policy.effectiveMode, .disabled)
        XCTAssertEqual(response.error?.code, .permissionDenied)
        XCTAssertNil(response.resources)
    }

    func testResourcesDiscardRunStateWhenLivePIDHasDifferentStartTime() async throws {
        let project = try resourceProject("run-owner")
        let id = project.workstreams[0].id
        let controller = await resourceController([project])
        let directory = controller.configuration.runStateDirectory
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("\(id.uuidString.lowercased()).json")

        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/bin/sleep")
        child.arguments = ["60"]
        child.environment = [:]
        child.currentDirectoryURL = root
        child.standardInput = FileHandle.nullDevice
        child.standardOutput = FileHandle.nullDevice
        child.standardError = FileHandle.nullDevice
        let exited = DispatchSemaphore(value: 0)
        child.terminationHandler = { _ in exited.signal() }
        try child.run()
        defer {
            if child.isRunning { child.terminate() }
            XCTAssertEqual(exited.wait(timeout: .now() + 5), .success)
        }

        let pid = child.processIdentifier
        let start = try XCTUnwrap(RunStateStore.processStartDate(pid: pid))
        func writeState(startedAt: Date) throws {
            let state = RunStateSnapshot(
                workstreamID: id, pid: pid, status: .running,
                detectedPorts: [43123], selectedPort: 43123, startedAt: startedAt
            )
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            try encoder.encode(state).write(to: file, options: .atomic)
        }

        let request = CLIRPCRequest(method: .resources, caller: caller())
        try writeState(startedAt: start)
        let valid = await controller.handle(request)
        let owned = try XCTUnwrap(valid.resources?.entries.first?.resources)
        XCTAssertEqual(owned.processes.map(\.pid), [pid])
        XCTAssertEqual(owned.listeningPorts, [43123])
        XCTAssertTrue(owned.isPartialEstimate)
        XCTAssertEqual(owned.partialReason, "non_tmux_terminal_tabs_may_not_be_tracked")

        // Simulate a previous owner of the same PID without relying on process ID recycling.
        try writeState(startedAt: start.addingTimeInterval(-60))
        let stale = await controller.handle(request)
        let unowned = try XCTUnwrap(stale.resources?.entries.first?.resources)
        XCTAssertTrue(child.isRunning)
        XCTAssertEqual(unowned.processCount, 0)
        XCTAssertEqual(unowned.rssBytes, 0)
        XCTAssertTrue(unowned.processes.isEmpty)
        XCTAssertTrue(unowned.listeningPorts.isEmpty)
        XCTAssertTrue(unowned.activeServices.isEmpty)
        XCTAssertTrue(unowned.isPartialEstimate)
        XCTAssertEqual(unowned.partialReason, "no_attributed_root_processes")
    }

    func testSharedDescendantResourcesAreCountedOnlyOnce() {
        let sample = ProcessTableSample(
            sampleIntervalMs: 100,
            entriesByPID: [
                41: ProcessSnapshotEntry(pid: 41, ppid: 1, name: "sh", rssBytes: 100, cpuTimeNs: 0, startedAt: nil),
                42: ProcessSnapshotEntry(pid: 42, ppid: 41, name: "server", rssBytes: 200, cpuTimeNs: 0, startedAt: nil),
                43: ProcessSnapshotEntry(pid: 43, ppid: 1, name: "sh", rssBytes: 400, cpuTimeNs: 0, startedAt: nil),
            ],
            childrenByPPID: [41: [42]],
            cpuPercentByPID: [41: 1, 42: 2, 43: 4],
            listeningPortsByPID: [42: [43123]]
        )
        var claimed: Set<Int32> = []
        func attribute(_ roots: [Int32]) -> CLIWorkstreamResources {
            SystemMetricsCollector.attributeResources(
                rootPIDs: roots, runStatePorts: [], runStatePID: nil, sample: sample, claimedPIDs: &claimed
            )
        }

        let first = attribute([41])
        let second = attribute([43, 42])
        XCTAssertEqual(first.processCount, 2)
        XCTAssertEqual(first.cpuPercent, 3)
        XCTAssertEqual(first.rssBytes, 300)
        XCTAssertEqual(first.listeningPorts, [43123])
        XCTAssertEqual(first.activeServices.count, 1)
        XCTAssertEqual(first.activeServices.first?.pid, 42)
        XCTAssertFalse(first.isPartialEstimate)
        XCTAssertEqual(second.processCount, 1)
        XCTAssertEqual(second.processes.map(\.pid), [43])
        XCTAssertEqual(second.cpuPercent, 4)
        XCTAssertEqual(second.rssBytes, 400)
        XCTAssertTrue(second.listeningPorts.isEmpty)
        XCTAssertTrue(second.activeServices.isEmpty)
        XCTAssertTrue(second.isPartialEstimate)
        XCTAssertEqual(second.partialReason, "shared_descendants_excluded_from_double_count")
    }

    func testDecayedStateAndNoHookProviderAreMarkedUnknownNeverEligible() async throws {
        let (repo, _) = try makeGitRepo(named: "decayed-repo")
        let agentDir = root.appendingPathComponent("agent-state", isDirectory: true)
        let wsDecayed = Workstream(name: "decayed-ws", worktreePath: repo.path, codingCLI: "claude")
        let wsNoHook = Workstream(name: "opencode-ws", worktreePath: repo.path, codingCLI: "opencode")
        let project = Project(name: "alpha", directory: repo.path, workstreams: [wsDecayed, wsNoHook])

        // Snapshot older than 31 minutes with raw state .working decays to .idle in UI,
        // but CLI must preserve original evidence and refuse to mark eligible!
        let oldWorking = AgentStateSnapshot(
            state: .working,
            updatedAt: Date().addingTimeInterval(-35 * 60),
            pid: getpid()
        )
        try writeAgentState(oldWorking, id: wsDecayed.id, in: agentDir)

        let bridge = await MainActor.run { MockRuntimeBridge(projects: [project]) }
        let controller = DockyardCLIController(
            configuration: .init(
                socketPath: root.appendingPathComponent("ctrl.sock").path,
                tmuxSocket: "dockyard-test-none-\(UUID().uuidString.prefix(6))",
                tmuxPathOverride: "", // tmux absent
                agentStateDirectory: agentDir,
                runStateDirectory: root.appendingPathComponent("run-state", isDirectory: true),
                defaultSampleMs: 0
            ),
            policy: CLIAccessPolicy(defaults: defaults, configDirectory: root),
            bridgeProvider: { bridge }
        )

        let resp = await controller.handle(CLIRPCRequest(method: .workstreamList, caller: caller()))
        XCTAssertTrue(resp.ok)
        let list = try XCTUnwrap(resp.workstreamList)
        XCTAssertEqual(list.workstreams.count, 2)

        let decayedReport = try XCTUnwrap(list.workstreams.first { $0.identity.workstreamId == wsDecayed.id.uuidString.lowercased() })
        XCTAssertEqual(decayedReport.activity.observedState, "idle")
        XCTAssertEqual(decayedReport.activity.rawHookState, "working")
        XCTAssertTrue(decayedReport.activity.decayed)
        XCTAssertEqual(decayedReport.closeEvaluation.decision, .unknown)
        XCTAssertTrue(decayedReport.closeEvaluation.reasons.contains("state_decayed_to_idle"))

        // Close apply must fail with exitCode .blocked (5)
        let closeResp = await controller.handle(CLIRPCRequest(
            method: .workstreamClose,
            caller: caller(),
            target: wsDecayed.id.uuidString.lowercased(),
            ifIdle: true,
            keepWorktree: true,
            dryRun: false
        ))
        XCTAssertFalse(closeResp.ok)
        XCTAssertEqual(closeResp.exitCode, CLIExitCode.blocked.rawValue)

        // OpenCode without hooks with an active session evaluates to .unknown (provider_no_hooks)
        let fakeNoHookIdentity = CLIWorkstreamIdentity(
            projectId: project.id.uuidString.lowercased(),
            projectName: project.name,
            projectDirectory: project.directory,
            workstreamId: wsNoHook.id.uuidString.lowercased(),
            uiTitle: "OpenCode task",
            internalName: wsNoHook.name,
            workingDirectory: repo.path,
            worktreePath: repo.path,
            branch: "main",
            provider: "opencode",
            providerDisplayName: "OpenCode",
            capabilities: CLIProviderCapabilities(
                reportsMainAgentState: false,
                reportsSubagentState: false,
                supportsTmuxPersistence: true,
                supportsCLISessionResume: false,
                supportsLivePermissionControl: false,
                supportsSafeMessaging: true,
                supportsCooperativePause: true,
                stateReportingStrategy: "unavailable"
            ),
            tmuxSessionName: "dockyard/alpha/opencode-ws/agent"
        )
        let noHookEval = CloseEvaluator.evaluateWorkstream(
            identity: fakeNoHookIdentity,
            activity: CLIWorkstreamActivity(
                observedState: "unknown",
                rawHookState: nil,
                decayed: false,
                source: "tmux_only",
                observedAt: Date(),
                ageSeconds: 10,
                waitingReason: nil,
                needsHumanAttention: false,
                subagents: [],
                lastActivityAt: Date(),
                turnStartedAt: nil,
                processAgeSeconds: 100,
                turnDurationSeconds: nil,
                idleDurationSeconds: nil
            ),
            resources: CLIWorkstreamResources(cpuPercent: 0.0, sampleIntervalMs: 50, rssBytes: 1024, processCount: 1, processes: [], listeningPorts: [], activeServices: [], isPartialEstimate: false),
            git: GitInspector.inspect(directory: repo.path, projectDirectory: repo.path),
            pr: nil,
            isSelfTarget: false
        )
        XCTAssertEqual(noHookEval.decision, .unknown)
        XCTAssertTrue(noHookEval.reasons.contains("provider_no_hooks"))
    }

    func testAgentBrowserSocketUsesKernelPIDInsteadOfRPCPID() async throws {
        let directory = URL(fileURLWithPath: "/tmp/dy-browser-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent("control.sock").path
        let bridge = await MockRuntimeBridge()
        let policy = CLIAccessPolicy(defaults: defaults, configDirectory: root)
        policy.setMode(.full)
        let controller = DockyardCLIController(policy: policy, bridgeProvider: { bridge })
        let server = CLIControlServer(socketPath: path, controller: controller)
        try server.start()
        defer { server.stop() }
        let request = CLIRPCRequest(method: .agentBrowserOpen, caller: CLICallerContext(clientVersion: "test", pid: -1))
        let response = try await Task.detached {
            try CLIUnixSocketClient(socketPath: path, timeoutSeconds: 2).send(request)
        }.value
        XCTAssertEqual(response.error?.code, .permissionDenied)
        let observed = await bridge.browserPeerPID
        XCTAssertEqual(observed, getpid())
    }

    func testAgentBrowserRequiresKernelPeerAndRejectsExplicitTargets() async {
        let policy = CLIAccessPolicy(defaults: defaults, configDirectory: root)
        policy.setMode(.full)
        let controller = DockyardCLIController(policy: policy)
        let untrusted = caller(workstreamId: UUID().uuidString, tmuxSession: "forged")
        let denied = await controller.handle(CLIRPCRequest(method: .agentBrowserOpen, caller: untrusted))
        XCTAssertEqual(denied.error?.code, .permissionDenied)
        XCTAssertNil(denied.agentBrowser)
        let invalid = await controller.handle(CLIRPCRequest(method: .agentBrowserOpen, caller: untrusted, target: "other"))
        XCTAssertEqual(invalid.error?.code, .invalidArguments)
        XCTAssertNil(invalid.agentBrowser)
    }

    func testAgentBrowserChecksVerifiedProjectAndControllerWithoutRelaxingSelfProtection() throws {
        let policy = CLIAccessPolicy(defaults: defaults, configDirectory: root)
        let workstream = Workstream(name: "own")
        let project = Project(name: "example", directory: root.path, workstreams: [workstream])
        let id = workstream.id
        func allowed() -> Bool {
            policy.evaluateAgentBrowser(ownerID: id, projectID: project.id) == .allowed
        }
        for mode in [CLIControlMode.disabled, .readOnly] {
            policy.setMode(mode)
            XCTAssertFalse(allowed())
        }
        policy.setMode(.full)
        for config in [
            CLIPolicyConfigFile(allowedProjectIds: [UUID().uuidString]),
            CLIPolicyConfigFile(allowedControllerWorkstreamIds: [UUID().uuidString]),
            CLIPolicyConfigFile(blockedControllerWorkstreamIds: [id.uuidString]),
        ] {
            try JSONEncoder().encode(config).write(to: policy.policyFileURL)
            XCTAssertFalse(allowed())
        }
        defaults.set(false, forKey: "dockyard.allowOutsideWorktree")
        let restricted = CLIPolicyConfigFile(allowedProjectIds: [project.id.uuidString], respectWorktreeRestriction: true)
        try JSONEncoder().encode(restricted).write(to: policy.policyFileURL)
        XCTAssertTrue(allowed())
        for target in [id, UUID()] {
            XCTAssertNotEqual(policy.evaluateControl(
                caller: caller(workstreamId: id.uuidString), targetWorkstreamID: target,
                targetSessionName: nil, targetProjectID: project.id, projects: [project]
            ), .allowed)
        }
    }

    func testPermissionsSeparationSelfProtectionAndAmbiguousNames() async throws {
        let (repo1, _) = try makeGitRepo(named: "proj-a")
        let (repo2, _) = try makeGitRepo(named: "proj-b")
        let agentDir = root.appendingPathComponent("agent-state", isDirectory: true)

        let ws1 = Workstream(name: "shared-name", worktreePath: repo1.path, codingCLI: "claude")
        let ws2 = Workstream(name: "shared-name", worktreePath: repo2.path, codingCLI: "claude")
        try writeAgentState(AgentStateSnapshot(state: .idle, updatedAt: Date(), pid: getpid()), id: ws1.id, in: agentDir)
        try writeAgentState(AgentStateSnapshot(state: .idle, updatedAt: Date(), pid: getpid()), id: ws2.id, in: agentDir)

        let p1 = Project(name: "ProjectOne", directory: repo1.path, workstreams: [ws1])
        let p2 = Project(name: "ProjectTwo", directory: repo2.path, workstreams: [ws2])
        let bridge = await MainActor.run { MockRuntimeBridge(projects: [p1, p2]) }
        let policy = CLIAccessPolicy(defaults: defaults, configDirectory: root)

        let controller = DockyardCLIController(
            configuration: .init(
                socketPath: root.appendingPathComponent("ctrl.sock").path,
                tmuxSocket: "dockyard-test-none-\(UUID().uuidString.prefix(6))",
                tmuxPathOverride: "",
                agentStateDirectory: agentDir,
                runStateDirectory: root.appendingPathComponent("run-state", isDirectory: true),
                defaultSampleMs: 0
            ),
            policy: policy,
            bridgeProvider: { bridge }
        )

        // 1. Ambiguous workstream name across two projects returns ambiguous_target (exit 4) with candidates
        let ambig = await controller.handle(CLIRPCRequest(method: .workstreamStatus, caller: caller(), target: "shared-name"))
        XCTAssertFalse(ambig.ok)
        XCTAssertEqual(ambig.exitCode, CLIExitCode.ambiguousTarget.rawValue)
        XCTAssertEqual(ambig.error?.candidates?.count, 2)

        // 2. Filtering by --project disambiguates cleanly
        let disambig = await controller.handle(CLIRPCRequest(method: .workstreamStatus, caller: caller(), projectFilter: "ProjectOne", target: "shared-name"))
        XCTAssertTrue(disambig.ok)
        XCTAssertEqual(disambig.workstreamStatus?.identity.workstreamId, ws1.id.uuidString.lowercased())

        // 3. Read-only mode permits reads & dry-run, blocks close apply with permission_denied (exit 7)
        policy.setMode(.readOnly)
        let dryRun = await controller.handle(CLIRPCRequest(method: .workstreamClose, caller: caller(), target: ws1.id.uuidString.lowercased(), dryRun: true))
        XCTAssertTrue(dryRun.ok)
        let denied = await controller.handle(CLIRPCRequest(method: .workstreamClose, caller: caller(), target: ws1.id.uuidString.lowercased(), dryRun: false))
        XCTAssertFalse(denied.ok)
        XCTAssertEqual(denied.exitCode, CLIExitCode.permissionDenied.rawValue)
        XCTAssertEqual(denied.error?.code, .permissionDenied)

        // 4. Full mode with self-target protection blocks closing caller's own workstream
        policy.setMode(.full)
        let selfClose = await controller.handle(CLIRPCRequest(
            method: .workstreamClose,
            caller: caller(workstreamId: ws1.id.uuidString.lowercased()),
            target: ws1.id.uuidString.lowercased(),
            dryRun: false
        ))
        XCTAssertFalse(selfClose.ok)
        XCTAssertEqual(selfClose.exitCode, CLIExitCode.permissionDenied.rawValue)

        // 5. Companion is OFF, yet doctor & list work over private socket
        let doctor = await controller.handle(CLIRPCRequest(method: .doctor, caller: caller()))
        XCTAssertTrue(doctor.ok)
        XCTAssertEqual(doctor.doctor?.companionRunning, false)
        XCTAssertEqual(doctor.doctor?.tmuxAvailable, false)
    }

    func testGeneratedProfrawWarningUntrackedExceptionAndPrivacyHygiene() async throws {
        let (repo, _) = try makeGitRepo(named: "profraw-repo")
        let agentDir = root.appendingPathComponent("agent-state", isDirectory: true)
        let secretPrompt = "TOP_SECRET_PROMPT_VALUE_991234"
        let ws = Workstream(name: "internal-slug", worktreePath: repo.path, codingCLI: "claude", initialAgentPrompt: secretPrompt)
        try writeAgentState(AgentStateSnapshot(state: .idle, updatedAt: Date(), pid: getpid()), id: ws.id, in: agentDir)

        // Write generated default.profraw (untracked) -> should be a warning, NOT hidden or deleted, and still eligible
        try Data("profraw-bytes".utf8).write(to: repo.appendingPathComponent("default.profraw"))

        let project = Project(name: "ProfProject", directory: repo.path, workstreams: [ws])
        let bridge = await MainActor.run {
            let b = MockRuntimeBridge(projects: [project])
            b.titlesByPath[repo.path] = "Renamed UI Title"
            b.branchesByPath[repo.path] = "main"
            // Partial GitHub PR data: nil checks + stale fetchedAt
            b.prsByKey["\(repo.path)|main"] = LivePRCacheSnapshot(
                pr: GitHubPR(
                    number: 77,
                    title: "Partial GH PR",
                    state: "OPEN",
                    branch: "main",
                    url: "https://github.com/example/prof/pull/77",
                    checks: nil,
                    isDraft: false,
                    reviewDecision: nil,
                    fetchedAt: Date().addingTimeInterval(-3600)
                ),
                requiredChecks: nil
            )
            return b
        }
        let controller = DockyardCLIController(
            configuration: .init(
                socketPath: root.appendingPathComponent("ctrl.sock").path,
                tmuxSocket: "dockyard-test-none-\(UUID().uuidString.prefix(6))",
                tmuxPathOverride: "",
                agentStateDirectory: agentDir,
                runStateDirectory: root.appendingPathComponent("run-state", isDirectory: true),
                defaultSampleMs: 0
            ),
            policy: CLIAccessPolicy(defaults: defaults, configDirectory: root),
            bridgeProvider: { bridge }
        )

        let statusResp = await controller.handle(CLIRPCRequest(method: .workstreamStatus, caller: caller(), target: ws.id.uuidString.lowercased()))
        XCTAssertTrue(statusResp.ok)
        let report = try XCTUnwrap(statusResp.workstreamStatus)

        // Renamed title, internal name, and real branch are reported separately
        XCTAssertEqual(report.identity.uiTitle, "Renamed UI Title")
        XCTAssertEqual(report.identity.internalName, "internal-slug")
        XCTAssertEqual(report.identity.branch, "main")

        // default.profraw appears as generatedUntrackedFiles + warning, NOT hidden
        XCTAssertEqual(report.git.generatedUntrackedFiles, ["default.profraw"])
        XCTAssertTrue(report.closeEvaluation.warnings.contains { $0.code == "generated_untracked_files" && $0.paths == ["default.profraw"] })
        XCTAssertEqual(report.closeEvaluation.decision, .eligible)

        // Privacy check: secret initial prompt & companion token must NEVER appear in serialized CLI output
        let encoded = String(data: try CLIJSONCoding.makeEncoder().encode(statusResp), encoding: .utf8) ?? ""
        XCTAssertFalse(encoded.contains(secretPrompt))
        XCTAssertFalse(encoded.contains(CompanionServer.currentToken()))

        // Real untracked work file blocks close unless explicitly accepted with --allow-untracked + --expect-revision
        try Data("notes".utf8).write(to: repo.appendingPathComponent("draft-notes.md"))
        let blockedDry = await controller.handle(CLIRPCRequest(method: .workstreamClose, caller: caller(), target: ws.id.uuidString.lowercased(), dryRun: true))
        XCTAssertEqual(blockedDry.closeResult?.decision, .blocked)
        XCTAssertEqual(blockedDry.closeResult?.wouldClose, false)

        // Exception without --expect-revision on apply is rejected
        let missingRev = await controller.handle(CLIRPCRequest(
            method: .workstreamClose,
            caller: caller(),
            target: ws.id.uuidString.lowercased(),
            dryRun: false,
            allowUntracked: ["draft-notes.md"]
        ))
        XCTAssertFalse(missingRev.ok)
        XCTAssertEqual(missingRev.exitCode, CLIExitCode.invalidArguments.rawValue)

        // Preview with exception gives matching revision, and apply preserves both files on disk
        let exceptedDry = await controller.handle(CLIRPCRequest(
            method: .workstreamClose,
            caller: caller(),
            target: ws.id.uuidString.lowercased(),
            dryRun: true,
            allowUntracked: ["draft-notes.md"]
        ))
        XCTAssertEqual(exceptedDry.closeResult?.decision, .eligible)
        let rev = try XCTUnwrap(exceptedDry.closeResult?.revision)

        let applied = await controller.handle(CLIRPCRequest(
            method: .workstreamClose,
            caller: caller(),
            target: ws.id.uuidString.lowercased(),
            dryRun: false,
            expectRevision: rev,
            allowUntracked: ["draft-notes.md"]
        ))
        XCTAssertTrue(applied.ok)
        XCTAssertEqual(applied.closeResult?.closed, true)
        XCTAssertTrue(FileManager.default.fileExists(atPath: repo.appendingPathComponent("default.profraw").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: repo.appendingPathComponent("draft-notes.md").path))
    }

    func testGitInspectorDetectsDifferentRemoteBranchNameAndEditorSwpFiles() throws {
        let (repo, _) = try makeGitRepo(named: "alt-remote-repo")
        runGit(["checkout", "-b", "dy/recordatoris-pagament"], in: repo)
        try Data("payment reminders\n".utf8).write(to: repo.appendingPathComponent("payments.txt"))
        runGit(["add", "payments.txt"], in: repo)
        runGit(["commit", "-m", "feat: payment reminders"], in: repo)
        // Push to a DIFFERENT remote branch name without setting upstream!
        runGit(["push", "origin", "HEAD:refs/heads/payment-reminders-v2"], in: repo)

        let gitStatus = GitInspector.inspect(directory: repo.path, projectDirectory: repo.path)
        XCTAssertTrue(gitStatus.available)
        XCTAssertEqual(gitStatus.branch, "dy/recordatoris-pagament")
        XCTAssertNil(gitStatus.upstream)
        XCTAssertEqual(gitStatus.commitsAheadOfDefault, 1)
        XCTAssertEqual(gitStatus.unpushedCommits, 0)
        XCTAssertTrue(gitStatus.publishedRemoteRefs.contains("origin/payment-reminders-v2"))

        // Unsaved Vim swap file is detected as unsavedEditorFiles
        try Data("swap".utf8).write(to: repo.appendingPathComponent(".payments.txt.swp"))
        let swpStatus = GitInspector.inspect(directory: repo.path, projectDirectory: repo.path)
        XCTAssertEqual(swpStatus.unsavedEditorFiles, [".payments.txt.swp"])
    }
}
