// ABOUTME: Tests for project terminal process parsing, Coding Agent CLI detection, and sidebar state.
// ABOUTME: Verifies KERN_PROCARGS2 parsing, wrapper handling, false-positive prevention, and cache tracking.

@testable import Dockyard
import XCTest

final class ProjectTerminalMonitorTests: XCTestCase {
    private func makeProcArgs2(execPath: String, arguments: [String], environment: [String]) -> Data {
        var data = Data()
        var argc = Int32(arguments.count).littleEndian
        withUnsafeBytes(of: &argc) { data.append(contentsOf: $0) }
        data.append(contentsOf: execPath.utf8)
        data.append(0)
        // Simulate Darwin padding between exec_path and argv[0].
        data.append(contentsOf: [0, 0, 0])
        for arg in arguments {
            data.append(contentsOf: arg.utf8)
            data.append(0)
        }
        for entry in environment {
            data.append(contentsOf: entry.utf8)
            data.append(0)
        }
        data.append(0)
        return data
    }

    func testParseProcArgs2ValidBufferWithExecArgsAndEnv() {
        let surfaceID = UUID()
        let raw = makeProcArgs2(
            execPath: "/opt/homebrew/bin/node",
            arguments: ["node", "/Users/dev/.npm-global/bin/codex", "--full-auto"],
            environment: [
                "PATH=/usr/bin:/bin",
                "\(ProjectTerminal.surfaceIDEnvVar)=\(surfaceID.uuidString)",
                "FOO=a=b=c",
            ]
        )

        let info = TerminalAgentDetector.parseProcArgs2(raw)
        XCTAssertEqual(info?.execPath, "/opt/homebrew/bin/node")
        XCTAssertEqual(info?.arguments, ["node", "/Users/dev/.npm-global/bin/codex", "--full-auto"])
        XCTAssertEqual(info?.surfaceID, surfaceID)
    }

    func testOnlyExactSurfaceMarkerInEnvironmentIsUsed() {
        let marker = "\(ProjectTerminal.surfaceIDEnvVar)=\(UUID().uuidString)"
        let data = makeProcArgs2(
            execPath: "/bin/zsh", arguments: ["zsh", marker],
            environment: ["OTHER_" + marker, "VALUE=" + marker, "DOCKYARD_SURFACE_ID=invalid"]
        )
        XCTAssertNil(TerminalAgentDetector.parseProcArgs2(data)?.surfaceID)
    }

    func testDetectsOnlyTaggedChildForTheRequestedTerminal() throws {
        let id = UUID()
        // A system binary such as /bin/sleep can have its environment hidden by macOS.
        // Run an inert script under a user-installed runtime, just like a packaged CLI.
        guard let runtime = CommandLineTools.path(for: "node") ?? CommandLineTools.path(for: "bun") else {
            throw XCTSkip("Node or Bun is required to exercise a live user process")
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(id.uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let script = directory.appendingPathComponent("codex.js")
        try "setTimeout(() => {}, 15000)".write(to: script, atomically: true, encoding: .utf8)
        let child = Process()
        child.executableURL = URL(fileURLWithPath: runtime)
        child.arguments = [script.path]
        child.environment = [ProjectTerminal.surfaceIDEnvVar: id.uuidString]
        try child.run()
        defer {
            if child.isRunning { child.terminate() }
            child.waitUntilExit()
        }
        let deadline = Date().addingTimeInterval(2)
        while Date() < deadline {
            if TerminalAgentDetector.detectAgentsBySurfaceID(targetSurfaceIDs: [id])[id] == .codex {
                XCTAssertTrue(TerminalAgentDetector.detectAgentsBySurfaceID(targetSurfaceIDs: [UUID()]).isEmpty)
                // Simulate a pane owned by the tmux server rather than a child of Dockyard.
                XCTAssertTrue(TerminalAgentDetector.detectAgentsBySurfaceID(targetSurfaceIDs: [id], rootPID: -1).isEmpty)
                XCTAssertEqual(TerminalAgentDetector.detectAgentsBySurfaceID(
                    targetSurfaceIDs: [id], rootPID: -1, terminalPIDs: [child.processIdentifier]
                )[id], .codex)
                return
            }
            Thread.sleep(forTimeInterval: 0.05)
        }
        XCTFail("Did not detect the tagged process under the app")
    }

    func testParseProcArgs2RejectsMalformedAndTruncatedBuffers() {
        XCTAssertNil(TerminalAgentDetector.parseProcArgs2(Data()))
        XCTAssertNil(TerminalAgentDetector.parseProcArgs2(Data([1, 2])))

        // Negative argc
        var negativeArgc = Data()
        var neg = Int32(-1).littleEndian
        withUnsafeBytes(of: &neg) { negativeArgc.append(contentsOf: $0) }
        XCTAssertNil(TerminalAgentDetector.parseProcArgs2(negativeArgc))

        // Unterminated exec_path
        var unterminated = Data()
        var one = Int32(1).littleEndian
        withUnsafeBytes(of: &one) { unterminated.append(contentsOf: $0) }
        unterminated.append(contentsOf: "/bin/zsh".utf8)
        XCTAssertNil(TerminalAgentDetector.parseProcArgs2(unterminated))

        // argc claims 2 arguments, buffer only has 1
        var truncatedArgs = Data()
        var two = Int32(2).littleEndian
        withUnsafeBytes(of: &two) { truncatedArgs.append(contentsOf: $0) }
        truncatedArgs.append(contentsOf: "/bin/zsh".utf8)
        truncatedArgs.append(0)
        truncatedArgs.append(contentsOf: "zsh".utf8)
        truncatedArgs.append(0)
        XCTAssertNil(TerminalAgentDetector.parseProcArgs2(truncatedArgs))
    }

    func testDetectCodingCLIForDirectBinariesAndSymlinks() {
        XCTAssertEqual(
            TerminalAgentDetector.detectCodingCLI(
                execPath: "/Users/cesc/.local/share/claude/versions/2.1.346",
                arguments: ["claude"]
            ),
            .claude
        )
        XCTAssertEqual(
            TerminalAgentDetector.detectCodingCLI(
                execPath: "/Users/cesc/.local/share/claude/versions/2.1.346",
                arguments: ["/Users/cesc/.local/share/claude/versions/2.1.346"]
            ),
            .claude
        )
        XCTAssertEqual(
            TerminalAgentDetector.detectCodingCLI(
                execPath: "/Users/cesc/.local/bin/agy",
                arguments: ["agy"]
            ),
            .agy
        )
        XCTAssertEqual(
            TerminalAgentDetector.detectCodingCLI(
                execPath: "/opt/homebrew/Cellar/opencode/1.14.50/bin/opencode",
                arguments: ["opencode"]
            ),
            .opencode
        )
        XCTAssertEqual(
            TerminalAgentDetector.detectCodingCLI(
                execPath: "/Users/cesc/.npm-global/lib/node_modules/@openai/codex/node_modules/@openai/codex-darwin-arm64/vendor/aarch64-apple-darwin/bin/codex",
                arguments: ["codex"]
            ),
            .codex
        )
        XCTAssertNil(
            TerminalAgentDetector.detectCodingCLI(
                execPath: "/Users/cesc/.npm-global/lib/node_modules/@openai/codex/node_modules/@openai/codex-darwin-arm64/vendor/aarch64-apple-darwin/bin/codex-code-mode-host",
                arguments: ["codex-code-mode-host"]
            )
        )
    }

    func testDetectCodingCLIForNodeAndEnvWrappers() {
        XCTAssertEqual(
            TerminalAgentDetector.detectCodingCLI(
                execPath: "/opt/homebrew/bin/node",
                arguments: ["node", "/Users/cesc/.npm-global/lib/node_modules/@openai/codex/bin/codex.js"]
            ),
            .codex
        )
        XCTAssertEqual(
            TerminalAgentDetector.detectCodingCLI(
                execPath: "/opt/homebrew/bin/node",
                arguments: ["node", "/Users/cesc/.npm-global/lib/node_modules/@earendil-works/pi-coding-agent/dist/bundle/cli.js"]
            ),
            .pi
        )
        XCTAssertEqual(
            TerminalAgentDetector.detectCodingCLI(
                execPath: "/usr/bin/env",
                arguments: ["env", "FOO=bar", "node", "/Users/cesc/.npm-global/bin/pi"]
            ),
            .pi
        )
        XCTAssertEqual(
            TerminalAgentDetector.detectCodingCLI(
                execPath: "/opt/homebrew/bin/npx",
                arguments: ["npx", "-y", "@anthropic-ai/claude-code"]
            ),
            .claude
        )
        XCTAssertEqual(
            TerminalAgentDetector.detectCodingCLI(
                execPath: "/opt/homebrew/bin/node",
                arguments: ["node", "--import", "tsx", "/Users/cesc/.npm-global/bin/agy"]
            ),
            .agy
        )
    }

    func testDetectCodingCLIIgnoresNormalCommandsMentioningAgentNames() {
        XCTAssertNil(
            TerminalAgentDetector.detectCodingCLI(
                execPath: "/bin/zsh",
                arguments: ["-zsh"]
            )
        )
        XCTAssertNil(
            TerminalAgentDetector.detectCodingCLI(
                execPath: "/opt/homebrew/bin/nvim",
                arguments: ["nvim", "claude.md"]
            )
        )
        XCTAssertNil(
            TerminalAgentDetector.detectCodingCLI(
                execPath: "/usr/bin/git",
                arguments: ["git", "commit", "-m", "codex"]
            )
        )
        XCTAssertNil(
            TerminalAgentDetector.detectCodingCLI(
                execPath: "/usr/bin/grep",
                arguments: ["grep", "agy", "README.md"]
            )
        )
    }

    func testSidebarProjectTerminalDisplayTitleAndTooltip() {
        let projectID = UUID()
        let surfaceID = ProjectTerminal.surfaceID(for: projectID)

        let fallback = SidebarProjectTerminal(
            projectID: projectID,
            surfaceID: surfaceID,
            detectedCLI: nil,
            terminalTitle: "   ",
            isActive: false
        )
        XCTAssertEqual(fallback.displayTitle, NSLocalizedString("Terminal", comment: ""))
        XCTAssertNil(fallback.tooltipDetail)

        let titledShell = SidebarProjectTerminal(
            projectID: projectID,
            surfaceID: surfaceID,
            detectedCLI: nil,
            terminalTitle: "zsh — dockyard",
            isActive: true
        )
        XCTAssertEqual(titledShell.displayTitle, "zsh — dockyard")
        XCTAssertNil(titledShell.tooltipDetail)

        let agyAgent = SidebarProjectTerminal(
            projectID: projectID,
            surfaceID: surfaceID,
            detectedCLI: .agy,
            terminalTitle: "agy ~/repos/dockyard",
            isActive: true
        )
        XCTAssertEqual(agyAgent.displayTitle, CodingCLI.agy.displayName)
        XCTAssertEqual(agyAgent.tooltipDetail, "agy ~/repos/dockyard")

        let sameNameAgent = SidebarProjectTerminal(
            projectID: projectID,
            surfaceID: surfaceID,
            detectedCLI: .codex,
            terminalTitle: CodingCLI.codex.displayName,
            isActive: false
        )
        XCTAssertEqual(sameNameAgent.displayTitle, CodingCLI.codex.displayName)
        XCTAssertNil(sameNameAgent.tooltipDetail)
    }

    @MainActor
    func testTerminalSurfaceCacheTracksAndClearsProjectTerminalTitleAndAgent() async {
        let cache = TerminalSurfaceCache()
        let projectID = UUID()
        let surfaceID = ProjectTerminal.surfaceID(for: projectID)

        XCTAssertNil(cache.projectTerminalInfo(for: projectID, isOpen: false))

        let closedDefault = cache.projectTerminalInfo(for: projectID, isOpen: true, isActive: true)
        XCTAssertEqual(closedDefault?.surfaceID, surfaceID)
        XCTAssertEqual(closedDefault?.isActive, true)
        XCTAssertNil(closedDefault?.detectedCLI)
        XCTAssertNil(closedDefault?.terminalTitle)

        cache.registerProjectTerminal(projectID: projectID, surfaceID: surfaceID)
        cache.setProjectTerminalState(for: projectID, title: "zsh", detectedCLI: .codex)

        let withAgent = cache.projectTerminalInfo(for: projectID, isOpen: true, isActive: false)
        XCTAssertEqual(withAgent?.detectedCLI, .codex)
        XCTAssertEqual(withAgent?.displayTitle, CodingCLI.codex.displayName)
        XCTAssertEqual(withAgent?.tooltipDetail, "zsh")

        // Verify .terminalTitleChanged carrying userInfo["surfaceID"] with object: projectID updates title.
        NotificationCenter.default.post(
            name: .terminalTitleChanged,
            object: projectID,
            userInfo: ["title": "codex ~/repos/dockyard", "surfaceID": surfaceID]
        )
        await Task.yield()
        try? await Task.sleep(for: .milliseconds(50))

        let afterTitle = cache.projectTerminalInfo(for: projectID, isOpen: true, isActive: true)
        XCTAssertEqual(afterTitle?.terminalTitle, "codex ~/repos/dockyard")
        XCTAssertEqual(afterTitle?.detectedCLI, .codex)

        cache.removeProjectRootSurface(for: projectID)
        let cleared = cache.projectTerminalInfo(for: projectID, isOpen: true, isActive: false)
        XCTAssertNil(cleared?.terminalTitle)
        XCTAssertNil(cleared?.detectedCLI)

        NotificationCenter.default.post(
            name: .terminalTitleChanged, object: projectID,
            userInfo: ["title": "stale", "surfaceID": surfaceID]
        )
        await Task.yield()
        try? await Task.sleep(for: .milliseconds(50))
        XCTAssertNil(cache.projectTerminalInfo(for: projectID, isOpen: true)?.terminalTitle)
    }
}
