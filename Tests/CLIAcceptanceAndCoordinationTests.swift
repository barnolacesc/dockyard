// ABOUTME: End-to-end acceptance tests (Section 2 scenario), messaging, cooperative pause,
// ABOUTME: watch streaming/reconnection, concurrency/state-change guards, and 32-workstream benchmark.

@testable import Dockyard
import Darwin
import XCTest

final class CLIAcceptanceAndCoordinationTests: XCTestCase {
    private var root: URL!
    private var testTmuxSocket: String!
    private var tmuxPath: String?
    private var server: CLIControlServer?
    private var spawnedProcesses: [(process: Process, exited: DispatchSemaphore)] = []
    private var defaultsSuiteName: String!
    private var defaults: UserDefaults!

    override func setUpWithError() throws {
        try super.setUpWithError()
        root = URL(fileURLWithPath: "/tmp", isDirectory: true)
            .appendingPathComponent("dy-e2e-\(UUID().uuidString.prefix(8))", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        testTmuxSocket = "dy-test-\(UUID().uuidString.prefix(8).lowercased())"
        tmuxPath = CommandLineTools.path(for: "tmux")
        defaultsSuiteName = "dockyard.cli.e2e.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: defaultsSuiteName)!
    }

    private func startFixtureProcess(_ process: Process) throws {
        // The test can start a child on a different thread from synchronous XCTest teardown.
        // Observe exit before launch so cleanup never waits on the launching thread's run loop.
        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }
        try process.run()
        spawnedProcesses.append((process, exited))
    }

    override func tearDownWithError() throws {
        server?.stop()
        server = nil
        for (process, exited) in spawnedProcesses {
            if process.isRunning { process.terminate() }
            XCTAssertEqual(exited.wait(timeout: .now() + 5), .success, "Fixture child did not exit")
        }
        spawnedProcesses.removeAll()
        if let tmuxPath {
            // Only kill our isolated test tmux server — NEVER touch Dockyard's real server!
            let p = Process()
            p.executableURL = URL(fileURLWithPath: tmuxPath)
            p.arguments = ["-L", testTmuxSocket, "kill-server"]
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            try? p.run()
            p.waitUntilExit()
        }
        defaults.removePersistentDomain(forName: defaultsSuiteName)
        try? FileManager.default.removeItem(at: root)
        try super.tearDownWithError()
    }

    private func builtDyCLIBinaryURL() -> URL? {
        let bundleURL = Bundle(for: type(of: self)).bundleURL
        let candidates = [
            bundleURL.deletingLastPathComponent().appendingPathComponent("dy-cli"),
            Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/dy-cli"),
            bundleURL.deletingLastPathComponent().appendingPathComponent("Dockyard Debug.app/Contents/Helpers/dy-cli"),
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0.path) }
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

    private func createTmuxSession(
        name: String,
        cwd: URL,
        command: String? = nil,
        env: [String: String] = [:]
    ) throws {
        let tmux = try XCTUnwrap(tmuxPath)
        let socket: String = testTmuxSocket
        var args: [String] = ["-L", socket, "new-session", "-d", "-s", name, "-c", cwd.path]
        for (k, v) in env {
            args += ["-e", "\(k)=\(v)"]
        }
        if let command {
            args.append(command)
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tmux)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        XCTAssertEqual(p.terminationStatus, 0, "Failed creating tmux session \(name)")
    }

    private func writeAgentState(_ snap: AgentStateSnapshot, id: UUID, in dir: URL) throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        try enc.encode(snap).write(to: dir.appendingPathComponent("\(id.uuidString.lowercased()).json"))
    }

    private func runCLI(_ args: [String], socketPath: String, extraEnv: [String: String] = [:], stdinText: String? = nil) async throws -> (exitCode: Int32, stdout: String, stderr: String) {
        let dyCLI = try XCTUnwrap(builtDyCLIBinaryURL(), "dy-cli binary must be built")
        return try await Task.detached(priority: .userInitiated) {
            let p = Process()
            p.executableURL = dyCLI
            p.arguments = args
            var env = ProcessInfo.processInfo.environment
            env["DY_CONTROL_SOCKET"] = socketPath
            env.removeValue(forKey: "DY_WORKSTREAM_ID")
            env.removeValue(forKey: "TMUX")
            for (k, v) in extraEnv { env[k] = v }
            p.environment = env

            let outPipe = Pipe()
            let errPipe = Pipe()
            p.standardOutput = outPipe
            p.standardError = errPipe
            if let stdinText {
                let inPipe = Pipe()
                p.standardInput = inPipe
                try p.run()
                try inPipe.fileHandleForWriting.write(contentsOf: Data(stdinText.utf8))
                try inPipe.fileHandleForWriting.close()
            } else {
                try p.run()
            }

            let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            return (
                p.terminationStatus,
                String(data: outData, encoding: .utf8) ?? "",
                String(data: errData, encoding: .utf8) ?? ""
            )
        }.value
    }

    func testTmuxInspectionPreservesSessionAndPaneFieldsInCLocale() throws {
        guard let tmuxPath else { throw XCTSkip("tmux required") }
        let name = "\(testTmuxSocket!)/\(UUID().uuidString.lowercased())/codex"
        try createTmuxSession(name: name, cwd: root, command: "/bin/sh", env: ["DY_PROJECT": "Cafè"])

        // Isolate the client locale without changing the environment of other tests.
        let client = root.appendingPathComponent("tmux-c-locale")
        let script = """
        #!/bin/sh
        unset TMUX
        export LC_ALL=C LC_CTYPE=C LANG=C
        exec \(CommandBuilder.shellQuote(tmuxPath)) "$@"
        """
        try script.write(to: client, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: client.path)

        let sessions = TmuxInspector.inspectAllSessions(tmuxPath: client.path, socket: testTmuxSocket)
        let session = try XCTUnwrap(sessions.first { $0.sessionName == name })
        XCTAssertEqual(session.envProjectName, "Cafè")
        XCTAssertGreaterThan(try XCTUnwrap(session.panes.first).panePid, 0)
    }

    // MARK: - Section 2 Full Acceptance Test

    func testSection2AcceptanceScenarioEndToEnd() async throws {
        guard tmuxPath != nil else { throw XCTSkip("tmux required for acceptance test") }

        let agentDir = root.appendingPathComponent("agent-state", isDirectory: true)
        let runStateDir = root.appendingPathComponent("run-state", isDirectory: true)
        let pauseDir = root.appendingPathComponent("cli-pause", isDirectory: true)
        let socketPath = root.appendingPathComponent("ctrl.sock").path

        // 1. Setup main repo `trailtrace-next` + bare remote
        let mainRepo = root.appendingPathComponent("trailtrace-next", isDirectory: true)
        try FileManager.default.createDirectory(at: mainRepo, withIntermediateDirectories: true)
        runGit(["init", "-b", "main"], in: mainRepo)
        runGit(["config", "user.email", "test@dockyard.local"], in: mainRepo)
        runGit(["config", "user.name", "Dockyard Test"], in: mainRepo)
        try Data("local-artifacts/\n".utf8).write(to: mainRepo.appendingPathComponent(".gitignore"))
        try Data("# trailtrace-next\n".utf8).write(to: mainRepo.appendingPathComponent("README.md"))
        runGit(["add", ".gitignore", "README.md"], in: mainRepo)
        runGit(["commit", "-m", "initial"], in: mainRepo)

        let bareRemote = root.appendingPathComponent("trailtrace-next-origin.git", isDirectory: true)
        runGit(["init", "--bare", bareRemote.path], in: root)
        runGit(["remote", "add", "origin", bareRemote.path], in: mainRepo)
        runGit(["push", "-u", "origin", "main"], in: mainRepo)

        // Helper to add a worktree
        func addWorktree(dirName: String, branch: String) -> URL {
            let wt = root.appendingPathComponent("wt/\(dirName)", isDirectory: true)
            try? FileManager.default.createDirectory(at: wt.deletingLastPathComponent(), withIntermediateDirectories: true)
            runGit(["worktree", "add", "-b", branch, wt.path, "main"], in: mainRepo)
            return wt
        }

        // --- WS 1: Incidències i cerca a Strava (ELIGIBLE, guide + ZIP preserved) ---
        let wt1 = addWorktree(dirName: "strava", branch: "dy/incidencies-strava")
        try Data("strava fix\n".utf8).write(to: wt1.appendingPathComponent("strava.txt"))
        runGit(["add", "strava.txt"], in: wt1)
        runGit(["commit", "-m", "fix: strava search"], in: wt1)
        runGit(["push", "-u", "origin", "dy/incidencies-strava"], in: wt1)
        let artifacts1 = wt1.appendingPathComponent("local-artifacts", isDirectory: true)
        try FileManager.default.createDirectory(at: artifacts1, withIntermediateDirectories: true)
        let guideBytes = Data("Guia local de Strava amb accents: è, ò, ç.\n".utf8)
        let zipBytes = Data([0x50, 0x4B, 0x03, 0x04, 0x14, 0x00, 0x00, 0x00])
        try guideBytes.write(to: artifacts1.appendingPathComponent("guia-strava.md"))
        try zipBytes.write(to: artifacts1.appendingPathComponent("evidencia.zip"))
        let ws1HeadBefore = runGit(["rev-parse", "HEAD"], in: wt1).trimmingCharacters(in: .whitespacesAndNewlines)

        let ws1 = Workstream(name: "incidencies-strava", worktreePath: wt1.path, codingCLI: "claude")
        try writeAgentState(AgentStateSnapshot(state: .idle, updatedAt: Date(), pid: getpid()), id: ws1.id, in: agentDir)

        // --- WS 2: Recordatoris de pagament (ELIGIBLE, pushed to DIFFERENT remote branch name!) ---
        let wt2 = addWorktree(dirName: "pagament", branch: "dy/recordatoris-pagament")
        try Data("reminders\n".utf8).write(to: wt2.appendingPathComponent("reminders.txt"))
        runGit(["add", "reminders.txt"], in: wt2)
        runGit(["commit", "-m", "feat: payment reminders"], in: wt2)
        runGit(["push", "origin", "HEAD:refs/heads/payment-reminders-alt-remote"], in: wt2)
        let ws2HeadBefore = runGit(["rev-parse", "HEAD"], in: wt2).trimmingCharacters(in: .whitespacesAndNewlines)

        let ws2 = Workstream(name: "recordatoris-pagament", worktreePath: wt2.path, codingCLI: "codex")
        try writeAgentState(AgentStateSnapshot(state: .idle, updatedAt: Date(), pid: getpid()), id: ws2.id, in: agentDir)

        // --- WS 3: Revisió de la campanya (BLOCKED: live HTTP review server + videos + local changes) ---
        let wt3 = addWorktree(dirName: "campanya", branch: "dy/revisio-campanya")
        let videoBytes = Data("FAKE_MP4_VIDEO_PAYLOAD_2026".utf8)
        try videoBytes.write(to: wt3.appendingPathComponent("preview.mp4"))
        let ws3 = Workstream(name: "revisio-campanya", worktreePath: wt3.path, codingCLI: "claude")
        try writeAgentState(AgentStateSnapshot(state: .idle, updatedAt: Date(), pid: getpid()), id: ws3.id, in: agentDir)

        // Start an actual lightweight Python HTTP review server bound to an ephemeral port on 127.0.0.1
        let portFile = root.appendingPathComponent("review-server.port")
        let pyServer = Process()
        pyServer.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        pyServer.arguments = [
            "-c",
            """
            import http.server, socketserver, pathlib
            class H(http.server.BaseHTTPRequestHandler):
                def do_GET(self):
                    self.send_response(200); self.end_headers(); self.wfile.write(b'campaign-ok')
                def log_message(self, *args): pass
            with socketserver.TCPServer(('127.0.0.1', 0), H) as httpd:
                pathlib.Path('\(portFile.path)').write_text(str(httpd.server_address[1]))
                httpd.serve_forever()
            """,
        ]
        pyServer.standardOutput = FileHandle.nullDevice
        pyServer.standardError = FileHandle.nullDevice
        try startFixtureProcess(pyServer)

        var reviewPort = 0
        for _ in 0 ..< 40 {
            if let s = try? String(contentsOf: portFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
               let p = Int(s), p > 0
            {
                reviewPort = p
                break
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertGreaterThan(reviewPort, 0, "Review HTTP server failed to start")

        // Record dy-run state file pointing to the review server PID + port
        try FileManager.default.createDirectory(at: runStateDir, withIntermediateDirectories: true)
        let runSnap = RunStateSnapshot(
            workstreamID: ws3.id,
            pid: pyServer.processIdentifier,
            status: .running,
            detectedPorts: [reviewPort],
            selectedPort: reviewPort,
            startedAt: Date()
        )
        let runEnc = JSONEncoder()
        runEnc.dateEncodingStrategy = .iso8601
        try runEnc.encode(runSnap).write(to: runStateDir.appendingPathComponent("\(ws3.id.uuidString.lowercased()).json"))

        // --- WS 4: Desplegaments sense interrupcions (BLOCKED: uncommitted changes + related directory) ---
        let wt4 = addWorktree(dirName: "desplegaments", branch: "dy/desplegaments-zero-downtime")
        try Data("uncommitted deploy script\n".utf8).write(to: wt4.appendingPathComponent("deploy.sh"))
        let relatedDir = root.appendingPathComponent("related-infra-repo", isDirectory: true)
        try FileManager.default.createDirectory(at: relatedDir, withIntermediateDirectories: true)
        runGit(["init", "-b", "main"], in: relatedDir)
        runGit(["config", "user.email", "test@dockyard.local"], in: relatedDir)
        runGit(["config", "user.name", "Dockyard Test"], in: relatedDir)
        try Data("infra\n".utf8).write(to: relatedDir.appendingPathComponent("main.tf"))
        runGit(["add", "main.tf"], in: relatedDir)
        runGit(["commit", "-m", "init"], in: relatedDir)
        try Data("dirty infra change\n".utf8).write(to: relatedDir.appendingPathComponent("main.tf"))

        let stateDir4 = wt4.appendingPathComponent(".dockyard-state", isDirectory: true)
        try FileManager.default.createDirectory(at: stateDir4, withIntermediateDirectories: true)
        try JSONEncoder().encode([relatedDir.path]).write(to: stateDir4.appendingPathComponent("related-workspaces.json"))
        let ws4 = Workstream(name: "desplegaments", worktreePath: wt4.path, codingCLI: "claude")
        try writeAgentState(AgentStateSnapshot(state: .idle, updatedAt: Date(), pid: getpid()), id: ws4.id, in: agentDir)

        // Create tmux sessions for WS1 and WS2 (so close actually kills them!)
        try createTmuxSession(
            name: "\(testTmuxSocket!)/trailtrace-next/incidencies-strava/agent",
            cwd: wt1,
            env: ["DY_WORKSTREAM_ID": ws1.id.uuidString.lowercased(), "DY_PROJECT_DIR": mainRepo.path, "DY_WORKTREE_DIR": wt1.path]
        )
        try createTmuxSession(
            name: "\(testTmuxSocket!)/\(ws2.id.uuidString.lowercased())/codex",
            cwd: wt2,
            env: ["DY_WORKSTREAM_ID": ws2.id.uuidString.lowercased(), "DY_PROJECT_DIR": mainRepo.path, "DY_WORKTREE_DIR": wt2.path]
        )

        // Inactive registered trees belong in the initial listing only.
        let inactive = addWorktree(dirName: "inactive", branch: "dy/inactive")
        try Data("pending".utf8).write(to: inactive.appendingPathComponent("pending.txt"))

        // --- 6 ORPHAN TMUX SESSIONS for trailtrace-next ---
        // Orphan 1 (ELIGIBLE): verified ownership, pushed worktree, demonstrable idle via idle hook
        let orphWT1 = addWorktree(dirName: "orphan-eligible-1", branch: "dy/orphan-e1")
        runGit(["push", "-u", "origin", "dy/orphan-e1"], in: orphWT1)
        let orphID1 = UUID()
        try writeAgentState(AgentStateSnapshot(state: .idle, updatedAt: Date(), pid: getpid()), id: orphID1, in: agentDir)
        try createTmuxSession(
            name: "\(testTmuxSocket!)/\(orphID1.uuidString.lowercased())/codex",
            cwd: orphWT1,
            env: ["DY_WORKSTREAM_ID": orphID1.uuidString.lowercased(), "DY_PROJECT_DIR": mainRepo.path, "DY_WORKTREE_DIR": orphWT1.path]
        )

        // Orphan 2 (ELIGIBLE): verified ownership, legacy format, pushed worktree, demonstrable idle via idle hook
        let orphWT2 = addWorktree(dirName: "orphan-eligible-2", branch: "dy/orphan-e2")
        runGit(["push", "-u", "origin", "dy/orphan-e2"], in: orphWT2)
        let orphID2 = UUID()
        try writeAgentState(AgentStateSnapshot(state: .idle, updatedAt: Date(), pid: getpid()), id: orphID2, in: agentDir)
        try createTmuxSession(
            name: "\(testTmuxSocket!)/trailtrace-next/old-finished/agent",
            cwd: orphWT2,
            // Resolve ownership from the registered Git path without a project environment hint.
            env: ["DY_WORKSTREAM_ID": orphID2.uuidString.lowercased(), "DY_WORKTREE_DIR": orphWT2.path]
        )

        // Orphan 3 (BLOCKED): uncommitted files
        let orphWT3 = addWorktree(dirName: "orphan-dirty", branch: "dy/orphan-dirty")
        runGit(["push", "-u", "origin", "dy/orphan-dirty"], in: orphWT3)
        try Data("wip\n".utf8).write(to: orphWT3.appendingPathComponent("wip.txt"))
        let orphID3 = UUID()
        try writeAgentState(AgentStateSnapshot(state: .idle, updatedAt: Date(), pid: getpid()), id: orphID3, in: agentDir)
        try createTmuxSession(
            name: "\(testTmuxSocket!)/\(orphID3.uuidString.lowercased())/agy",
            cwd: orphWT3,
            env: ["DY_WORKSTREAM_ID": orphID3.uuidString.lowercased(), "DY_PROJECT_DIR": mainRepo.path, "DY_WORKTREE_DIR": orphWT3.path]
        )

        // Orphan 4 (BLOCKED): active worker command (`sleep 120`)
        let orphWT4 = addWorktree(dirName: "orphan-active", branch: "dy/orphan-active")
        runGit(["push", "-u", "origin", "dy/orphan-active"], in: orphWT4)
        try createTmuxSession(
            name: "\(testTmuxSocket!)/trailtrace-next/orphan-active/agent",
            cwd: orphWT4,
            command: "/bin/sleep 120",
            env: ["DY_PROJECT_DIR": mainRepo.path, "DY_WORKTREE_DIR": orphWT4.path]
        )

        // Orphan 5 (UNKNOWN): unverified ownership (points to /tmp, no DY_PROJECT_DIR)
        try createTmuxSession(
            name: "\(testTmuxSocket!)/trailtrace-next/mystery-session/agent",
            cwd: URL(fileURLWithPath: "/tmp")
        )

        // Orphan 6 (BLOCKED): unpushed local commit
        let orphWT6 = addWorktree(dirName: "orphan-unpushed", branch: "dy/orphan-unpushed")
        try Data("unpushed\n".utf8).write(to: orphWT6.appendingPathComponent("local.txt"))
        runGit(["add", "local.txt"], in: orphWT6)
        runGit(["commit", "-m", "local only"], in: orphWT6)
        let orphID6 = UUID()
        try writeAgentState(AgentStateSnapshot(state: .idle, updatedAt: Date(), pid: getpid()), id: orphID6, in: agentDir)
        try createTmuxSession(
            name: "\(testTmuxSocket!)/trailtrace-next/orphan-unpushed/agent",
            cwd: orphWT6,
            env: ["DY_WORKSTREAM_ID": orphID6.uuidString.lowercased(), "DY_PROJECT_DIR": mainRepo.path, "DY_WORKTREE_DIR": orphWT6.path]
        )

        // --- OTHER PROJECT WITH SIMILAR NAME (MUST REMAIN COMPLETELY INTACT!) ---
        let otherRepo = root.appendingPathComponent("trailtrace-next-staging", isDirectory: true)
        try FileManager.default.createDirectory(at: otherRepo, withIntermediateDirectories: true)
        runGit(["init", "-b", "main"], in: otherRepo)
        runGit(["config", "user.email", "test@dockyard.local"], in: otherRepo)
        runGit(["config", "user.name", "Dockyard Test"], in: otherRepo)
        try Data("other\n".utf8).write(to: otherRepo.appendingPathComponent("README.md"))
        runGit(["add", "README.md"], in: otherRepo)
        runGit(["commit", "-m", "init"], in: otherRepo)
        let otherWS = Workstream(name: "incidencies-strava", worktreePath: otherRepo.path, codingCLI: "claude")
        try createTmuxSession(
            name: "\(testTmuxSocket!)/trailtrace-next-staging/incidencies-strava/agent",
            cwd: otherRepo,
            env: ["DY_WORKSTREAM_ID": otherWS.id.uuidString.lowercased(), "DY_PROJECT_DIR": otherRepo.path, "DY_WORKTREE_DIR": otherRepo.path]
        )

        let trailtraceProject = Project(name: "trailtrace-next", directory: mainRepo.path, workstreams: [ws1, ws2, ws3, ws4])
        let otherProject = Project(name: "trailtrace-next-staging", directory: otherRepo.path, workstreams: [otherWS])

        let bridge = await MainActor.run {
            let b = MockRuntimeBridge(projects: [trailtraceProject, otherProject])
            b.titlesByPath[wt1.path] = "Incidències i cerca a Strava"
            b.titlesByPath[wt2.path] = "Recordatoris de pagament"
            b.titlesByPath[wt3.path] = "Revisió de la campanya"
            b.titlesByPath[wt4.path] = "Desplegaments sense interrupcions"
            b.prsByKey["\(mainRepo.path)|dy/incidencies-strava"] = LivePRCacheSnapshot(
                pr: GitHubPR(
                    number: 412,
                    title: "Fix Strava search & incidents",
                    state: "OPEN",
                    branch: "dy/incidencies-strava",
                    url: "https://github.com/example/trailtrace-next/pull/412",
                    checks: [GitHubCheck(name: "CI", state: .passed, link: "")],
                    isDraft: false,
                    reviewDecision: "APPROVED",
                    fetchedAt: Date()
                ),
                requiredChecks: nil
            )
            return b
        }

        let controller = DockyardCLIController(
            configuration: .init(
                socketPath: socketPath,
                tmuxSocket: testTmuxSocket,
                tmuxPathOverride: tmuxPath,
                agentStateDirectory: agentDir,
                runStateDirectory: runStateDir,
                defaultSampleMs: 50
            ),
            policy: CLIAccessPolicy(defaults: defaults, configDirectory: root),
            pauseStore: CLIPauseStore(directoryURL: pauseDir),
            bridgeProvider: { bridge }
        )

        let srv = CLIControlServer(socketPath: socketPath, controller: controller, watchPollIntervalSeconds: 0.2)
        try srv.start()
        self.server = srv

        // STEP A: Inventory via real `dy-cli` -> must start with 4 visible workstreams + 6 orphan sessions
        let listBeforeRes = try await runCLI(["workstream", "list", "--project", "trailtrace-next", "--include-orphans", "--json"], socketPath: socketPath)
        XCTAssertEqual(listBeforeRes.exitCode, 0, listBeforeRes.stderr)
        let decoder = CLIJSONCoding.makeDecoder()
        let beforeEnv = try decoder.decode(CLIEnvelope<CLIWorkstreamListData>.self, from: Data(listBeforeRes.stdout.utf8))
        XCTAssertTrue(beforeEnv.ok)
        let beforeData = try XCTUnwrap(beforeEnv.data)
        XCTAssertEqual(beforeData.workstreams.count, 4)
        XCTAssertEqual(beforeData.orphanSessions.count, 6)
        let diskOnly = try XCTUnwrap(beforeData.orphanWorktrees.first { $0.branch == "dy/inactive" })
        XCTAssertTrue(diskOnly.isDirty)
        XCTAssertTrue(diskOnly.hasUnpushedCommits)
        XCTAssertEqual(beforeData.orphanWorktrees.count, 1)

        // The narrow projection must match the full listing, including verified
        // worktree ownership, the unknown session and the active review server.
        let resourceResult = try await runCLI(["resources", "--project", "trailtrace-next", "--json"], socketPath: socketPath)
        XCTAssertEqual(resourceResult.exitCode, 0, resourceResult.stderr)
        let envelope = try decoder.decode(CLIEnvelope<CLIResourcesData>.self, from: Data(resourceResult.stdout.utf8))
        let rows = try XCTUnwrap(envelope.data?.entries)
        XCTAssertEqual(rows.count, beforeData.workstreams.count + beforeData.orphanSessions.count)
        XCTAssertEqual(rows.map(\.resources.rssBytes), rows.map(\.resources.rssBytes).sorted(by: >))
        for ws in beforeData.workstreams {
            let item = try XCTUnwrap(rows.first { $0.targetId == ws.identity.workstreamId })
            XCTAssertEqual(item.label, ws.identity.uiTitle)
            XCTAssertEqual(item.projectName, ws.identity.projectName)
            XCTAssertEqual(item.resources.partialReason, ws.resources.partialReason)
            XCTAssertEqual(item.resources.listeningPorts, ws.resources.listeningPorts)
        }
        for session in beforeData.orphanSessions {
            let item = try XCTUnwrap(rows.first { $0.targetId == session.sessionId })
            XCTAssertEqual(item.label, session.sessionName)
            XCTAssertEqual(item.projectName, session.projectName)
            XCTAssertEqual(item.resources.partialReason, session.resources.partialReason)
        }

        let r1 = try XCTUnwrap(beforeData.workstreams.first { $0.identity.workstreamId == ws1.id.uuidString.lowercased() })
        let r2 = try XCTUnwrap(beforeData.workstreams.first { $0.identity.workstreamId == ws2.id.uuidString.lowercased() })
        let r3 = try XCTUnwrap(beforeData.workstreams.first { $0.identity.workstreamId == ws3.id.uuidString.lowercased() })
        let r4 = try XCTUnwrap(beforeData.workstreams.first { $0.identity.workstreamId == ws4.id.uuidString.lowercased() })

        XCTAssertEqual(r1.closeEvaluation.decision, .eligible)
        XCTAssertEqual(r1.pr?.number, 412)
        XCTAssertEqual(r2.closeEvaluation.decision, .eligible)
        XCTAssertEqual(r2.git.unpushedCommits, 0)
        XCTAssertTrue(r2.git.publishedRemoteRefs.contains("origin/payment-reminders-alt-remote"))
        XCTAssertEqual(r3.closeEvaluation.decision, .blocked)
        XCTAssertTrue(r3.closeEvaluation.reasons.contains("server_running"))
        XCTAssertTrue(r3.closeEvaluation.reasons.contains("uncommitted_changes"))
        XCTAssertEqual(r4.closeEvaluation.decision, .blocked)
        XCTAssertTrue(r4.closeEvaluation.reasons.contains("uncommitted_changes"))
        XCTAssertEqual(r4.git.relatedWorkspaces?.first?.dirtyCount, 1)

        let eligibleOrphans = beforeData.orphanSessions.filter { $0.closeEvaluation.decision == .eligible }
        let keptOrphans = beforeData.orphanSessions.filter { $0.closeEvaluation.decision != .eligible }
        XCTAssertEqual(eligibleOrphans.count, 2)
        XCTAssertEqual(keptOrphans.count, 4)

        // STEP B: Preview (--dry-run) on blocked WS3 succeeds (ok: true) with wouldClose: false,
        // while apply returns non-zero (.blocked)
        let dry3 = try await runCLI(["workstream", "close", ws3.id.uuidString.lowercased(), "--if-idle", "--keep-worktree", "--dry-run", "--json"], socketPath: socketPath)
        XCTAssertEqual(dry3.exitCode, 0)
        let dry3Env = try decoder.decode(CLIEnvelope<CLICloseResultData>.self, from: Data(dry3.stdout.utf8))
        XCTAssertTrue(dry3Env.ok)
        XCTAssertEqual(dry3Env.data?.decision, .blocked)
        XCTAssertEqual(dry3Env.data?.wouldClose, false)

        let apply3 = try await runCLI(["workstream", "close", ws3.id.uuidString.lowercased(), "--if-idle", "--keep-worktree", "--json"], socketPath: socketPath)
        XCTAssertEqual(apply3.exitCode, CLIExitCode.blocked.rawValue)

        // STEP C: Dry-run + apply close on the 2 eligible workstreams and 2 eligible orphan sessions
        for wsReport in [r1, r2] {
            let dry = try await runCLI(["workstream", "close", wsReport.identity.workstreamId, "--if-idle", "--keep-worktree", "--dry-run", "--json"], socketPath: socketPath)
            XCTAssertEqual(dry.exitCode, 0)
            let dryEnv = try decoder.decode(CLIEnvelope<CLICloseResultData>.self, from: Data(dry.stdout.utf8))
            let rev = try XCTUnwrap(dryEnv.data?.revision)

            let apply = try await runCLI([
                "workstream", "close", wsReport.identity.workstreamId,
                "--if-idle", "--keep-worktree", "--expect-revision", rev, "--json",
            ], socketPath: socketPath)
            XCTAssertEqual(apply.exitCode, 0, apply.stdout + apply.stderr)
            let applyEnv = try decoder.decode(CLIEnvelope<CLICloseResultData>.self, from: Data(apply.stdout.utf8))
            XCTAssertEqual(applyEnv.data?.closed, true)
            XCTAssertEqual(applyEnv.data?.preservesWorktree, true)
        }

        for orphan in eligibleOrphans {
            let dry = try await runCLI(["sessions", "close", orphan.sessionId, "--if-idle", "--dry-run", "--json"], socketPath: socketPath)
            XCTAssertEqual(dry.exitCode, 0)
            let dryEnv = try decoder.decode(CLIEnvelope<CLICloseResultData>.self, from: Data(dry.stdout.utf8))
            let rev = try XCTUnwrap(dryEnv.data?.revision)

            let apply = try await runCLI(["sessions", "close", orphan.sessionId, "--if-idle", "--expect-revision", rev, "--json"], socketPath: socketPath)
            XCTAssertEqual(apply.exitCode, 0, apply.stdout + apply.stderr)
            let applyEnv = try decoder.decode(CLIEnvelope<CLICloseResultData>.self, from: Data(apply.stdout.utf8))
            XCTAssertEqual(applyEnv.data?.closed, true)
        }

        // STEP D: Verify final state: 2 visible workstreams + 4 orphan sessions remain
        let listAfterRes = try await runCLI(["workstream", "list", "--project", "trailtrace-next", "--include-orphans", "--json"], socketPath: socketPath)
        XCTAssertEqual(listAfterRes.exitCode, 0)
        let afterEnv = try decoder.decode(CLIEnvelope<CLIWorkstreamListData>.self, from: Data(listAfterRes.stdout.utf8))
        let afterData = try XCTUnwrap(afterEnv.data)
        XCTAssertEqual(afterData.workstreams.count, 2)
        XCTAssertEqual(afterData.orphanSessions.count, 4)

        // Live GUI/bridge state updated immediately without restart
        let liveRemaining = await MainActor.run {
            bridge.projects.first { $0.name == "trailtrace-next" }?.workstreams.count
        }
        XCTAssertEqual(liveRemaining, 2)

        // Other similarly named project + its tmux session remain completely intact
        let otherListRes = try await runCLI(["workstream", "list", "--project", "trailtrace-next-staging", "--include-orphans", "--json"], socketPath: socketPath)
        XCTAssertEqual(otherListRes.exitCode, 0)
        let otherEnv = try decoder.decode(CLIEnvelope<CLIWorkstreamListData>.self, from: Data(otherListRes.stdout.utf8))
        XCTAssertEqual(otherEnv.data?.workstreams.count, 1)
        XCTAssertNotNil(otherEnv.data?.workstreams.first?.identity.tmuxSessionName)

        // Review server still responds HTTP 200!
        let (httpData, httpResp) = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:\(reviewPort)/")!)
        XCTAssertEqual((httpResp as? HTTPURLResponse)?.statusCode, 200)
        XCTAssertEqual(String(data: httpData, encoding: .utf8), "campaign-ok")

        // All local artifacts, branches, and commits are intact!
        XCTAssertEqual(try Data(contentsOf: artifacts1.appendingPathComponent("guia-strava.md")), guideBytes)
        XCTAssertEqual(try Data(contentsOf: artifacts1.appendingPathComponent("evidencia.zip")), zipBytes)
        XCTAssertEqual(try Data(contentsOf: wt3.appendingPathComponent("preview.mp4")), videoBytes)
        XCTAssertEqual(runGit(["rev-parse", "HEAD"], in: wt1).trimmingCharacters(in: .whitespacesAndNewlines), ws1HeadBefore)
        XCTAssertEqual(runGit(["rev-parse", "HEAD"], in: wt2).trimmingCharacters(in: .whitespacesAndNewlines), ws2HeadBefore)
    }

    // MARK: - State Change, Concurrency, Recreated Tmux Instance, and Operation Lookup

    func testStateChangeConcurrencyRecreatedSessionAndOperationStatus() async throws {
        guard let tmuxPath else { throw XCTSkip("tmux required") }

        let repo = root.appendingPathComponent("concurrency-repo", isDirectory: true)
        try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
        runGit(["init", "-b", "main"], in: repo)
        runGit(["config", "user.email", "test@dockyard.local"], in: repo)
        runGit(["config", "user.name", "Dockyard Test"], in: repo)
        try Data("v1\n".utf8).write(to: repo.appendingPathComponent("a.txt"))
        runGit(["add", "a.txt"], in: repo)
        runGit(["commit", "-m", "init"], in: repo)
        let bare = root.appendingPathComponent("concurrency-bare.git", isDirectory: true)
        runGit(["init", "--bare", bare.path], in: root)
        runGit(["remote", "add", "origin", bare.path], in: repo)
        runGit(["push", "-u", "origin", "main"], in: repo)

        let agentDir = root.appendingPathComponent("agent-state", isDirectory: true)
        let ws = Workstream(name: "race-ws", worktreePath: repo.path, codingCLI: "claude")
        try writeAgentState(AgentStateSnapshot(state: .idle, updatedAt: Date(), pid: getpid()), id: ws.id, in: agentDir)

        let project = Project(name: "RaceProj", directory: repo.path, workstreams: [ws])
        let bridge = await MainActor.run { MockRuntimeBridge(projects: [project]) }
        let controller = DockyardCLIController(
            configuration: .init(
                socketPath: root.appendingPathComponent("race.sock").path,
                tmuxSocket: testTmuxSocket,
                tmuxPathOverride: tmuxPath,
                macTornPathOverride: "",
                agentStateDirectory: agentDir,
                runStateDirectory: root.appendingPathComponent("run-state", isDirectory: true),
                defaultSampleMs: 0
            ),
            policy: CLIAccessPolicy(defaults: defaults, configDirectory: root),
            pauseStore: CLIPauseStore(directoryURL: root.appendingPathComponent("cli-pause")),
            bridgeProvider: { bridge }
        )

        let caller = CLICallerContext(clientVersion: "test", pid: getpid())

        // Even without --expect-revision, close must not reuse a recently eligible read.
        let target = ws.id.uuidString.lowercased()
        let listing = await controller.handle(CLIRPCRequest(
            method: .workstreamList, caller: caller, includeOrphans: true, sampleMs: 0
        ))
        let idle = try XCTUnwrap(listing.workstreamList?.workstreams.first)
        XCTAssertEqual(idle.identity.workstreamId, target)
        XCTAssertEqual(idle.closeEvaluation.decision, .eligible)
        try writeAgentState(AgentStateSnapshot(state: .working, updatedAt: Date(), pid: getpid()), id: ws.id, in: agentDir)
        let blocked = await controller.handle(CLIRPCRequest(
            method: .workstreamClose, caller: caller, target: target, ifIdle: true, dryRun: false, sampleMs: 0
        ))
        XCTAssertEqual(blocked.error?.code, .blocked)
        XCTAssertTrue(blocked.closeResult?.reasons.contains("agent_working") == true)
        XCTAssertEqual(blocked.closeResult?.closed, false)
        let removed = await MainActor.run { bridge.removedWorkstreamIDs }
        XCTAssertTrue(removed.isEmpty)
        try writeAgentState(AgentStateSnapshot(state: .idle, updatedAt: Date(), pid: getpid()), id: ws.id, in: agentDir)

        // 1. State change between dry-run and apply -> state_changed (exit 6)
        let preview = await controller.handle(CLIRPCRequest(method: .workstreamClose, caller: caller, target: ws.id.uuidString.lowercased(), dryRun: true))
        let rev = try XCTUnwrap(preview.closeResult?.revision)

        // Mutate repo after preview (simulates work/test starting between dry-run and close)
        try Data("new dirty file".utf8).write(to: repo.appendingPathComponent("midflight.txt"))
        let staleApply = await controller.handle(CLIRPCRequest(
            method: .workstreamClose,
            caller: caller,
            target: ws.id.uuidString.lowercased(),
            dryRun: false,
            expectRevision: rev
        ))
        XCTAssertFalse(staleApply.ok)
        XCTAssertEqual(staleApply.exitCode, CLIExitCode.stateChangedOrConflict.rawValue)
        XCTAssertEqual(staleApply.error?.code, .stateChanged)

        // Clean up the dirty file, then issue two simultaneous close requests
        try FileManager.default.removeItem(at: repo.appendingPathComponent("midflight.txt"))
        async let firstClose = controller.handle(CLIRPCRequest(
            method: .workstreamClose,
            caller: caller,
            target: ws.id.uuidString.lowercased(),
            dryRun: false,
            requestId: "close-req-1"
        ))
        async let secondClose = controller.handle(CLIRPCRequest(
            method: .workstreamClose,
            caller: caller,
            target: ws.id.uuidString.lowercased(),
            dryRun: false
        ))
        let (rA, rB) = await (firstClose, secondClose)
        let okCount = [rA, rB].filter(\.ok).count
        XCTAssertEqual(okCount, 1, "Exactly one concurrent close must succeed")
        let winner = rA.ok ? rA : rB
        let opID = try XCTUnwrap(winner.closeResult?.operationId)

        // Query operation status after completion
        let opStatus = await controller.handle(CLIRPCRequest(method: .operationStatus, caller: caller, target: opID))
        XCTAssertTrue(opStatus.ok)
        XCTAssertEqual(opStatus.operationRecord?.status, "completed")

        // 2. Partial result: workstream removed from Dockyard, but an attributed process lingers -> exit 11 (partial_result)
        let lingerProc = Process()
        lingerProc.executableURL = URL(fileURLWithPath: "/bin/sleep")
        lingerProc.arguments = ["30"]
        lingerProc.standardOutput = FileHandle.nullDevice
        lingerProc.standardError = FileHandle.nullDevice
        try startFixtureProcess(lingerProc)

        let wsPartial = Workstream(name: "partial-ws", worktreePath: repo.path, codingCLI: "claude")
        try writeAgentState(
            AgentStateSnapshot(state: .idle, updatedAt: Date(), pid: lingerProc.processIdentifier),
            id: wsPartial.id,
            in: agentDir
        )
        await MainActor.run {
            bridge.projects[0].workstreams.append(wsPartial)
        }
        let partialResp = await controller.handle(CLIRPCRequest(
            method: .workstreamClose,
            caller: caller,
            target: wsPartial.id.uuidString.lowercased(),
            dryRun: false
        ))
        XCTAssertFalse(partialResp.ok)
        XCTAssertEqual(partialResp.exitCode, CLIExitCode.partialResult.rawValue)
        XCTAssertEqual(partialResp.error?.code, .partialResult)
        XCTAssertEqual(partialResp.closeResult?.partial, true)
        XCTAssertEqual(partialResp.closeResult?.closed, true)
        XCTAssertTrue(partialResp.closeResult?.lingeringPids.contains(lingerProc.processIdentifier) ?? false)
        lingerProc.terminate()

        // 3. Recreated tmux session gets a new instance sessionId; closing old ID never kills the new session
        let sessionName = "\(testTmuxSocket!)/RaceProj/recreated/agent"
        try createTmuxSession(name: sessionName, cwd: repo, env: ["DY_PROJECT_DIR": repo.path, "DY_WORKTREE_DIR": repo.path])
        let oldSessions = TmuxInspector.inspectAllSessions(tmuxPath: tmuxPath, socket: testTmuxSocket)
        let oldID = try XCTUnwrap(oldSessions.first { $0.sessionName == sessionName }?.sessionId)

        // Kill and recreate with the exact same name
        TmuxInspector.killExactSession(tmuxPath: tmuxPath, socket: testTmuxSocket, sessionName: sessionName)
        try await Task.sleep(nanoseconds: 1_050_000_000) // guarantee distinct tmux created epoch / session_id
        try createTmuxSession(name: sessionName, cwd: repo, env: ["DY_PROJECT_DIR": repo.path, "DY_WORKTREE_DIR": repo.path])

        let closeOld = await controller.handle(CLIRPCRequest(method: .sessionsClose, caller: caller, target: oldID, dryRun: false))
        XCTAssertFalse(closeOld.ok)
        XCTAssertEqual(closeOld.exitCode, CLIExitCode.notFound.rawValue)

        let stillAlive = TmuxInspector.inspectAllSessions(tmuxPath: tmuxPath, socket: testTmuxSocket)
            .contains { $0.sessionName == sessionName }
        XCTAssertTrue(stillAlive, "Recreated session must NOT be killed by stale sessionId")
    }

    // MARK: - Messaging, Cooperative Pause/Resume, and Watch JSONL

    func testMessagingPauseResumeAndWatchReconnection() async throws {
        guard let tmuxPath else { throw XCTSkip("tmux required") }

        let repo = root.appendingPathComponent("coord-repo", isDirectory: true)
        try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
        runGit(["init", "-b", "main"], in: repo)
        runGit(["config", "user.email", "test@dockyard.local"], in: repo)
        runGit(["config", "user.name", "Dockyard Test"], in: repo)
        try Data("ok\n".utf8).write(to: repo.appendingPathComponent("f.txt"))
        runGit(["add", "f.txt"], in: repo)
        runGit(["commit", "-m", "init"], in: repo)

        let agentDir = root.appendingPathComponent("agent-state", isDirectory: true)
        let pauseDir = root.appendingPathComponent("cli-pause", isDirectory: true)
        let socketPath = root.appendingPathComponent("coord.sock").path

        let ws = Workstream(name: "coord-ws", worktreePath: repo.path, codingCLI: "claude")
        let wsShell = Workstream(name: "shell-ws", worktreePath: repo.path, codingCLI: "claude")
        try writeAgentState(AgentStateSnapshot(state: .working, updatedAt: Date(), pid: getpid()), id: ws.id, in: agentDir)

        // Start a mock agent reader in tmux directly (no shell wrapper, so pane_current_command is python3, not sh)
        let receivedFile = root.appendingPathComponent("received.txt")
        let mockAgentScript = root.appendingPathComponent("mock-agent.py")
        try Data("import sys\nwith open('\(receivedFile.path)', 'w') as f:\n    for line in sys.stdin:\n        f.write(line); f.flush()\n".utf8).write(to: mockAgentScript)
        try createTmuxSession(
            name: "\(testTmuxSocket!)/\(ws.id.uuidString.lowercased())/codex",
            cwd: repo,
            command: "/usr/bin/python3 \(mockAgentScript.path)",
            env: ["DY_WORKSTREAM_ID": ws.id.uuidString.lowercased(), "DY_PROJECT_DIR": repo.path, "DY_WORKTREE_DIR": repo.path]
        )
        // Start a plain interactive shell session for wsShell (messaging must refuse with unsupported!)
        try createTmuxSession(
            name: "\(testTmuxSocket!)/\(wsShell.id.uuidString.lowercased())/codex",
            cwd: repo,
            command: "/bin/sh",
            env: ["DY_WORKSTREAM_ID": wsShell.id.uuidString.lowercased(), "DY_PROJECT_DIR": repo.path, "DY_WORKTREE_DIR": repo.path]
        )
        try await Task.sleep(nanoseconds: 250_000_000)

        let project = Project(name: "CoordProj", directory: repo.path, workstreams: [ws, wsShell])
        let bridge = await MainActor.run { MockRuntimeBridge(projects: [project]) }
        let controller = DockyardCLIController(
            configuration: .init(
                socketPath: socketPath,
                tmuxSocket: testTmuxSocket,
                tmuxPathOverride: tmuxPath,
                macTornPathOverride: "",
                agentStateDirectory: agentDir,
                runStateDirectory: root.appendingPathComponent("run-state", isDirectory: true),
                defaultSampleMs: 0
            ),
            policy: CLIAccessPolicy(defaults: defaults, configDirectory: root),
            pauseStore: CLIPauseStore(directoryURL: pauseDir),
            bridgeProvider: { bridge }
        )

        let srv = CLIControlServer(socketPath: socketPath, controller: controller, watchPollIntervalSeconds: 0.15)
        try srv.start()
        self.server = srv

        let decoder = CLIJSONCoding.makeDecoder()
        let multilineMsg = "Acaba la tanda en curs i avisa quan puguis cedir el torn.\nSegona línia: ç, à, é, ü, \"cometes\"."

        // 1. Send multiline UTF-8 message via --stdin with --request-id
        let msg1 = try await runCLI(
            ["workstream", "message", ws.id.uuidString.lowercased(), "--stdin", "--request-id", "req-msg-1", "--json"],
            socketPath: socketPath,
            stdinText: multilineMsg + "\n"
        )
        XCTAssertEqual(msg1.exitCode, 0, msg1.stdout + msg1.stderr)
        let msg1Env = try decoder.decode(CLIEnvelope<CLIMessageResultData>.self, from: Data(msg1.stdout.utf8))
        XCTAssertEqual(msg1Env.data?.delivered, true)
        XCTAssertEqual(msg1Env.data?.duplicate, false)
        XCTAssertEqual(msg1Env.data?.deliveryStatus, "delivered_to_terminal")

        // 2. Duplicate retry with identical requestId + content -> duplicate: true
        let msgDup = try await runCLI(
            ["workstream", "message", ws.id.uuidString.lowercased(), "--stdin", "--request-id", "req-msg-1", "--json"],
            socketPath: socketPath,
            stdinText: multilineMsg + "\n"
        )
        XCTAssertEqual(msgDup.exitCode, 0)
        let dupEnv = try decoder.decode(CLIEnvelope<CLIMessageResultData>.self, from: Data(msgDup.stdout.utf8))
        XCTAssertEqual(dupEnv.data?.duplicate, true)

        // 3. Same requestId with DIFFERENT content -> conflict (exit 6)
        let msgConflict = try await runCLI(
            ["workstream", "message", ws.id.uuidString.lowercased(), "Diferent contingut", "--request-id", "req-msg-1", "--json"],
            socketPath: socketPath
        )
        XCTAssertEqual(msgConflict.exitCode, CLIExitCode.stateChangedOrConflict.rawValue)

        // 4. Refuses messaging a plain shell (unsupported, exit 8)
        let msgShell = try await runCLI(
            ["workstream", "message", wsShell.id.uuidString.lowercased(), "hello", "--request-id", "req-shell", "--json"],
            socketPath: socketPath
        )
        XCTAssertEqual(msgShell.exitCode, CLIExitCode.unsupported.rawValue)

        // 5. Read a clean idle snapshot, then require both controls to observe a new approval prompt.
        try writeAgentState(AgentStateSnapshot(state: .idle, updatedAt: Date(), pid: getpid()), id: ws.id, in: agentDir)
        let caller = CLICallerContext(clientVersion: "test", pid: getpid())
        let target = ws.id.uuidString.lowercased()
        let listing = await controller.handle(CLIRPCRequest(
            method: .workstreamList, caller: caller, includeOrphans: true, sampleMs: 0
        ))
        let idle = try XCTUnwrap(listing.workstreamList?.workstreams.first { $0.identity.workstreamId == target })
        XCTAssertEqual(idle.activity.observedState, "idle")
        XCTAssertFalse(idle.activity.decayed)
        try writeAgentState(
            AgentStateSnapshot(state: .waiting, updatedAt: Date(), pid: getpid(), reason: AgentStateReason.permissionPrompt),
            id: ws.id,
            in: agentDir
        )
        let msgPerm = try await runCLI(
            ["workstream", "message", ws.id.uuidString.lowercased(), "proceed", "--request-id", "req-perm", "--json"],
            socketPath: socketPath
        )
        XCTAssertEqual(msgPerm.exitCode, CLIExitCode.stateChangedOrConflict.rawValue)
        let denied = try decoder.decode(CLIEnvelope<CLIMessageResultData>.self, from: Data(msgPerm.stdout.utf8))
        XCTAssertEqual(denied.error?.code, .busy)
        XCTAssertEqual(denied.error?.reasons, ["approval_prompt_active"])
        XCTAssertNil(denied.data)

        let deferred = await controller.handle(CLIRPCRequest(
            method: .workstreamPause, caller: caller, target: target, pauseMode: "after_current"
        ))
        XCTAssertEqual(deferred.pauseResult?.pause.state, .pauseRequested)
        XCTAssertEqual(deferred.pauseResult?.pause.advisoryDelivery, "recorded_only")
        let cleared = await controller.handle(CLIRPCRequest(method: .workstreamResume, caller: caller, target: target))
        XCTAssertEqual(cleared.pauseResult?.pause.state, CLIPauseState.none)

        // 6. Cooperative pause while working -> pause_requested (NOT paused)
        try writeAgentState(AgentStateSnapshot(state: .working, updatedAt: Date(), pid: getpid()), id: ws.id, in: agentDir)
        let pauseRes = try await runCLI(
            ["workstream", "pause", ws.id.uuidString.lowercased(), "--after-current", "--reason", "Pressió de memòria", "--json"],
            socketPath: socketPath
        )
        XCTAssertEqual(pauseRes.exitCode, 0)
        let pauseEnv = try decoder.decode(CLIEnvelope<CLIPauseResultData>.self, from: Data(pauseRes.stdout.utf8))
        XCTAssertEqual(pauseEnv.data?.pause.state, .pauseRequested)

        // Agent finishes turn cleanly (Stop hook -> idle) -> transitions to paused
        try writeAgentState(AgentStateSnapshot(state: .idle, updatedAt: Date(), pid: getpid()), id: ws.id, in: agentDir)
        let statusAfterStop = try await runCLI(["workstream", "status", ws.id.uuidString.lowercased(), "--json"], socketPath: socketPath)
        let statusEnv = try decoder.decode(CLIEnvelope<CLIWorkstreamReport>.self, from: Data(statusAfterStop.stdout.utf8))
        XCTAssertEqual(statusEnv.data?.activity.pause.state, .paused)

        // Resume clears pause cleanly
        let resumeRes = try await runCLI(["workstream", "resume", ws.id.uuidString.lowercased(), "--json"], socketPath: socketPath)
        XCTAssertEqual(resumeRes.exitCode, 0)
        let resumeEnv = try decoder.decode(CLIEnvelope<CLIPauseResultData>.self, from: Data(resumeRes.stdout.utf8))
        XCTAssertEqual(resumeEnv.data?.pause.state, CLIPauseState.none)

        // 7. Unknown future cursor, initial snapshot and a live pause diff.
        let client = CLIUnixSocketClient(socketPath: socketPath, timeoutSeconds: 5.0)
        let collector = WatchEventCollector()
        let watchReq = CLIRPCRequest(
            method: .watch,
            caller: CLICallerContext(clientVersion: "test", pid: getpid()),
            projectFilter: "CoordProj",
            sampleMs: 0,
            sinceSequence: 9999
        )
        let stopBox = StopFlag()
        let streamTask = Task.detached {
            try? client.streamWatch(request: watchReq, shouldStop: { stopBox.isStopped }) { ev in
                collector.append(ev)
                if ev.type == "pause_changed" {
                    stopBox.stop()
                }
            }
        }
        // Wait deterministically for initial snapshot before triggering a pause diff
        for _ in 0 ..< 60 {
            if collector.snapshot().contains(where: { $0.type == "snapshot" }) { break }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        _ = try await runCLI(["workstream", "pause", ws.id.uuidString.lowercased(), "--after-current", "--reason", "Watch test", "--json"], socketPath: socketPath)
        for _ in 0 ..< 60 {
            if collector.snapshot().contains(where: { $0.type == "pause_changed" }) { break }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        stopBox.stop()
        await streamTask.value

        let collected = collector.snapshot()
        XCTAssertTrue(collected.contains { $0.type == "resync_required" }, "Expected resync_required for a future cursor")
        XCTAssertTrue(collected.contains { $0.type == "snapshot" }, "Expected initial snapshot")
        XCTAssertTrue(collected.contains { $0.type == "pause_changed" }, "Expected pause_changed diff event")
    }

    // MARK: - Watch cursor lifetime and access

    private func watchFixture() async throws -> (DockyardCLIController, CLIUnixSocketClient) {
        let socketPath = root.appendingPathComponent("watch.sock").path
        let projects = try ["WatchFixture", "OtherFixture"].map { name in
            let directory = root.appendingPathComponent(name, isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let ws = Workstream(name: "watched", worktreePath: directory.path, codingCLI: "claude")
            return Project(name: name, directory: directory.path, workstreams: [ws])
        }
        let bridge = await MainActor.run { MockRuntimeBridge(projects: projects) }
        let controller = DockyardCLIController(
            configuration: .init(
                socketPath: socketPath,
                tmuxSocket: testTmuxSocket,
                tmuxPathOverride: "",
                gitPathOverride: "",
                macTornPathOverride: "",
                agentStateDirectory: root.appendingPathComponent("agent-state"),
                runStateDirectory: root.appendingPathComponent("run-state"),
                defaultSampleMs: 0
            ),
            policy: CLIAccessPolicy(defaults: defaults, configDirectory: root),
            pauseStore: CLIPauseStore(directoryURL: root.appendingPathComponent("cli-pause")),
            bridgeProvider: { bridge }
        )
        let srv = CLIControlServer(socketPath: socketPath, controller: controller, watchPollIntervalSeconds: 0.15)
        try srv.start()
        server = srv
        return (controller, CLIUnixSocketClient(socketPath: socketPath))
    }

    private func watchRequest(project: String = "WatchFixture", since sequence: UInt64? = nil) -> CLIRPCRequest {
        CLIRPCRequest(
            method: .watch,
            caller: CLICallerContext(clientVersion: "test", pid: getpid()),
            projectFilter: project,
            sampleMs: 0,
            sinceSequence: sequence
        )
    }

    // streamWatch opens and closes one Unix socket per call. Its one-second read
    // timeout lets the deadline end a silent stream without a blocking XCTest wait.
    private func readWatch(
        _ client: CLIUnixSocketClient,
        _ request: CLIRPCRequest,
        stopAfter: @escaping @Sendable (CLIWatchEvent) -> Bool = { $0.type == "snapshot" }
    ) async throws -> (events: [CLIWatchEvent], reachedEOF: Bool) {
        return try await Task.detached {
            let deadline = DispatchTime.now() + .seconds(5)
            let stop = StopFlag()
            var events: [CLIWatchEvent] = []
            do {
                try client.streamWatch(request: request, shouldStop: { stop.isStopped || DispatchTime.now() >= deadline }) { event in
                    events.append(event)
                    if stopAfter(event) { stop.stop() }
                }
            } catch CLITransportError.connectionClosed {
                return (events, true)
            }
            guard stop.isStopped else { throw CLITransportError.timeout }
            return (events, false)
        }.value
    }

    func testWatchReplaysOnlyMatchingProjectAndResyncsAfterCursorEviction() async throws {
        let (controller, client) = try await watchFixture()
        let request = watchRequest()
        let first = try await readWatch(client, request)
        let cursor = try XCTUnwrap(first.events.last?.sequence)
        XCTAssertFalse(first.reachedEOF)

        // Two readers create real events while the first reader is disconnected.
        let second = try await readWatch(client, request)
        let missed = try XCTUnwrap(second.events.last)
        XCTAssertGreaterThan(missed.sequence, cursor)
        let other = try await readWatch(client, watchRequest(project: "OtherFixture"))
        let unrelated = try XCTUnwrap(other.events.last)
        XCTAssertEqual(unrelated.snapshot?.workstreams.first?.identity.projectName, "OtherFixture")
        let replay = try await readWatch(client, watchRequest(since: cursor)) { event in
            event.type == "snapshot" && event.sequence > missed.sequence && event.snapshot?.projectFilter == request.projectFilter
        }
        XCTAssertEqual(replay.events.map(\.type), ["snapshot", "snapshot"])
        XCTAssertEqual(replay.events.first?.eventId, missed.eventId)
        XCTAssertFalse(replay.events.contains { $0.eventId == unrelated.eventId })
        let fresh = try XCTUnwrap(replay.events.last)
        XCTAssertGreaterThan(fresh.sequence, missed.sequence)
        XCTAssertEqual(fresh.snapshot?.projectFilter, "WatchFixture")

        // Evict the real cursor from the 128-event ring without 129 expensive poll cycles.
        let hub = controller.watchHub
        let scope = CLIWatchScope(request: request, allowedProjectIDs: nil)
        for _ in 0...128 {
            _ = await hub.record(scope: scope) { CLIWatchEvent(sequence: $0, type: "workstream_changed") }
        }
        let expired = try await readWatch(client, watchRequest(since: fresh.sequence))
        XCTAssertEqual(expired.events.map(\.type), ["resync_required", "snapshot"])
        XCTAssertEqual(expired.events.first?.reason, "missed_events_buffer_exceeded")
        XCTAssertEqual(expired.events.last?.snapshot?.workstreams.count, 1)
        XCTAssertGreaterThan(try XCTUnwrap(expired.events.last?.sequence), try XCTUnwrap(expired.events.first?.sequence))
    }

    func testRevokingReadAccessEndsAnIdleWatchAndRejectsReconnect() async throws {
        let (controller, client) = try await watchFixture()
        let policy = controller.policy
        let live = try await readWatch(client, watchRequest()) { event in
            if event.type == "snapshot" { policy.setMode(.disabled) }
            return false // The server must disconnect the client even without a new diff.
        }
        XCTAssertTrue(live.reachedEOF)
        XCTAssertEqual(live.events.map(\.type), ["snapshot"])
        let cursor = try XCTUnwrap(live.events.first?.sequence)
        let denied = try await readWatch(client, watchRequest(since: cursor))
        XCTAssertTrue(denied.reachedEOF)
        XCTAssertTrue(denied.events.isEmpty)
    }

    // MARK: - Performance Benchmark (32 Workstreams)

    func testPerformanceWith32Workstreams() async throws {
        let baseRepo = root.appendingPathComponent("perf-base", isDirectory: true)
        try FileManager.default.createDirectory(at: baseRepo, withIntermediateDirectories: true)
        runGit(["init", "-b", "main"], in: baseRepo)
        runGit(["config", "user.email", "test@dockyard.local"], in: baseRepo)
        runGit(["config", "user.name", "Dockyard Test"], in: baseRepo)
        try Data("perf\n".utf8).write(to: baseRepo.appendingPathComponent("README.md"))
        runGit(["add", "README.md"], in: baseRepo)
        runGit(["commit", "-m", "init"], in: baseRepo)

        let agentDir = root.appendingPathComponent("perf-agent-state", isDirectory: true)
        var projects: [Project] = []
        for pIdx in 0 ..< 4 {
            var workstreams: [Workstream] = []
            for wIdx in 0 ..< 8 {
                let ws = Workstream(name: "ws-\(pIdx)-\(wIdx)", worktreePath: baseRepo.path, codingCLI: "claude")
                try writeAgentState(AgentStateSnapshot(state: .idle, updatedAt: Date(), pid: getpid()), id: ws.id, in: agentDir)
                workstreams.append(ws)
            }
            projects.append(Project(name: "PerfProj-\(pIdx)", directory: baseRepo.path, workstreams: workstreams))
        }

        let bridge = await MainActor.run { MockRuntimeBridge(projects: projects) }
        let controller = DockyardCLIController(
            configuration: .init(
                socketPath: root.appendingPathComponent("perf.sock").path,
                tmuxSocket: "dockyard-test-none-\(UUID().uuidString.prefix(6))",
                tmuxPathOverride: "",
                agentStateDirectory: agentDir,
                runStateDirectory: root.appendingPathComponent("perf-run-state", isDirectory: true),
                maxConcurrentInspectors: 4,
                defaultSampleMs: 50
            ),
            policy: CLIAccessPolicy(defaults: defaults, configDirectory: root),
            bridgeProvider: { bridge }
        )

        let start = CFAbsoluteTimeGetCurrent()
        let resp = await controller.handle(CLIRPCRequest(
            method: .workstreamList,
            caller: CLICallerContext(clientVersion: "perf", pid: getpid()),
            includeOrphans: false,
            sampleMs: 50
        ))
        let elapsed = CFAbsoluteTimeGetCurrent() - start

        XCTAssertTrue(resp.ok)
        XCTAssertEqual(resp.workstreamList?.workstreams.count, 32)
        XCTAssertLessThan(elapsed, 8.0, "Inspecting 32 workstreams should complete rapidly (took \(String(format: "%.2f", elapsed))s)")
    }
}

private final class StopFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var flag = false

    var isStopped: Bool { lock.withLock { flag } }
    func stop() { lock.withLock { flag = true } }
}

private final class WatchEventCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var events: [CLIWatchEvent] = []

    var count: Int { lock.withLock { events.count } }
    func append(_ event: CLIWatchEvent) { lock.withLock { events.append(event) } }
    func snapshot() -> [CLIWatchEvent] { lock.withLock { events } }
}
