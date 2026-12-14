// ABOUTME: Tests for tmux session configuration and command composition.
// ABOUTME: Verifies respawn behavior is scoped to agent sessions, not global.

import Darwin
@testable import Dockyard
import XCTest

final class TmuxSessionTests: XCTestCase {
    private func startMobilePane(command: String, width: Int = 80) throws -> (String, String, String) {
        guard let tmux = ["/opt/homebrew/bin/tmux", "/usr/local/bin/tmux"].first(where: {
            FileManager.default.isExecutableFile(atPath: $0)
        }) else { throw XCTSkip("tmux is unavailable") }
        let socket = "dockyard-mobile-\(UUID().uuidString)"
        let name = "mobile"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tmux)
        process.arguments = [
            "-L", socket, "-f", "/dev/null", "new-session", "-d",
            "-x", String(width), "-y", "6", "-s", name, command,
        ]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        addTeardownBlock { TmuxSession.killSession(tmuxPath: tmux, sessionName: name, socket: socket) }
        XCTAssertEqual(process.terminationStatus, 0)
        return (tmux, name, socket)
    }

    /// tmux can return before the child writes to the PTY or the input is echoed.
    private func waitForPane(_ text: String, tmux: String, name: String, socket: String) throws -> String {
        for _ in 0 ..< 50 {
            let pane = try XCTUnwrap(TmuxSession.capturePane(tmuxPath: tmux, sessionName: name, socket: socket))
            if pane.contains(text) { return pane }
            usleep(20000)
        }
        XCTFail("Timed out waiting for \(text) in the mobile test pane")
        return ""
    }

    func testMobileInputPreservesLeadingDashesAndEscapeSequences() throws {
        let (tmux, name, socket) = try startMobilePane(command: "cat")
        for text in ["- review mobile", "\u{1B}[A", "\u{1B}[B", "\t", "draft"] {
            XCTAssertTrue(TmuxSession.sendKeys(
                tmuxPath: tmux, sessionName: name, text: text, pressEnter: false, socket: socket
            ))
        }
        let pane = try waitForPane("draft", tmux: tmux, name: name, socket: socket)
        // The PTY echoes the escape bytes as ^[. No Enter between keys.
        XCTAssertTrue(pane.contains("- review mobile^[[A^[[B"))
    }

    func testMobileCaptureJoinsSoftWrapsAndPreservesExplicitNewlinesAndColor() throws {
        let text = "a-word-longer-than-the-desktop-pane"
        let (tmux, name, socket) = try startMobilePane(
            command: "printf '\\033[32m\(text)\\033[0m\\nsecond line\\n'; exec sleep 30", width: 18
        )
        let raw = try waitForPane("second line", tmux: tmux, name: name, socket: socket)
        XCTAssertFalse(raw.contains(text))
        let joined = try XCTUnwrap(TmuxSession.capturePane(
            tmuxPath: tmux, sessionName: name, joinWrappedLines: true, socket: socket
        ))
        let lines = joined.components(separatedBy: "\n")
        XCTAssertTrue(lines.first?.contains("\u{1B}[32m\(text)") == true)
        XCTAssertTrue(lines.dropFirst().first?.contains("second line") == true)
    }

    func testKillTargetsExactOwnedSessionAndPreservesSibling() throws {
        let tmux = "/opt/homebrew/bin/tmux"
        guard FileManager.default.isExecutableFile(atPath: tmux) else { throw XCTSkip("tmux is unavailable") }
        let socket = "dockyard-test-\(UUID().uuidString)"
        let owned = TmuxSession.codexSessionName(workstreamID: UUID())
        let sibling = owned + "-sibling"
        func run(_ args: [String]) throws -> Int32 {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: tmux)
            process.arguments = ["-L", socket] + args
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus
        }
        defer { _ = try? run(["kill-server"]) }
        XCTAssertEqual(try run(["-f", "/dev/null", "new-session", "-d", "-s", owned, "sleep 60"]), 0)
        XCTAssertEqual(try run(["new-session", "-d", "-s", sibling, "sleep 60"]), 0)

        TmuxSession.killSession(tmuxPath: tmux, sessionName: owned, socket: socket)

        XCTAssertNotEqual(try run(["has-session", "-t", "=\(owned)"]), 0)
        XCTAssertEqual(try run(["has-session", "-t", "=\(sibling)"]), 0)
    }

    private var cacheDirectory: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        cacheDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("dockyard-tmux-session-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: cacheDirectory)
        try super.tearDownWithError()
    }

    func testWrapCommandCreatesPrivateDiagnosticStateBeforeRedirection() throws {
        let command = TmuxSession.wrapCommand(
            tmuxPath: "/opt/homebrew/bin/tmux",
            sessionName: "proj/ws/agent",
            command: "claude",
            shell: "/bin/zsh",
            cacheDirectory: cacheDirectory
        )
        let logURL = cacheDirectory.appendingPathComponent("tmux-stderr.log")

        XCTAssertEqual(try permissions(of: cacheDirectory), 0o700)
        XCTAssertEqual(try permissions(of: logURL), 0o600)
        XCTAssertTrue(command.contains("tmux-stderr.log"))
    }

    func testWrapCommandRepairsPermissiveDiagnosticStateWithoutReplacingLog() throws {
        try FileManager.default.createDirectory(
            at: cacheDirectory,
            withIntermediateDirectories: true
        )
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755],
            ofItemAtPath: cacheDirectory.path
        )
        let logURL = cacheDirectory.appendingPathComponent("tmux-stderr.log")
        let existingContents = Data("existing diagnostics\n".utf8)
        try existingContents.write(to: logURL)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o644],
            ofItemAtPath: logURL.path
        )

        _ = TmuxSession.wrapCommand(
            tmuxPath: "/opt/homebrew/bin/tmux",
            sessionName: "proj/ws/agent",
            command: "claude",
            shell: "/bin/zsh",
            cacheDirectory: cacheDirectory
        )

        XCTAssertEqual(try permissions(of: cacheDirectory), 0o700)
        XCTAssertEqual(try permissions(of: logURL), 0o600)
        XCTAssertEqual(try Data(contentsOf: logURL), existingContents)
    }

    func testCachedConfigReaderAcceptsRegularUTF8FileAtLimit() throws {
        try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        let configURL = cacheDirectory.appendingPathComponent("tmux.conf")
        let contents = String(repeating: "a", count: TmuxSession.maximumConfigBytes)
        try Data(contents.utf8).write(to: configURL)

        XCTAssertEqual(TmuxSession.readCachedConfig(at: configURL), contents)
    }

    func testCachedConfigReaderRejectsOversizedRegularFile() throws {
        try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        let configURL = cacheDirectory.appendingPathComponent("tmux.conf")
        try Data(repeating: 0x61, count: TmuxSession.maximumConfigBytes + 1).write(to: configURL)

        XCTAssertNil(TmuxSession.readCachedConfig(at: configURL))
    }

    func testCachedConfigReaderRejectsFileThatGrowsAfterMetadataCheck() throws {
        try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        let configURL = cacheDirectory.appendingPathComponent("tmux.conf")
        try Data(repeating: 0x61, count: TmuxSession.maximumConfigBytes).write(to: configURL)

        let result = TmuxSession.readCachedConfig(at: configURL) {
            guard let handle = try? FileHandle(forWritingTo: configURL) else { return }
            handle.seekToEndOfFile()
            handle.write(Data([0x62]))
            handle.closeFile()
        }

        XCTAssertNil(result)
        XCTAssertEqual(
            try Data(contentsOf: configURL).count,
            TmuxSession.maximumConfigBytes + 1
        )
    }

    func testCachedConfigReaderRejectsSymbolicLink() throws {
        try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        let targetURL = cacheDirectory.appendingPathComponent("target.conf")
        let linkURL = cacheDirectory.appendingPathComponent("tmux.conf")
        try TmuxSession.configContents.write(to: targetURL, atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(at: linkURL, withDestinationURL: targetURL)

        XCTAssertNil(TmuxSession.readCachedConfig(at: linkURL))
    }

    func testCachedConfigReaderRejectsDirectory() throws {
        let configURL = cacheDirectory.appendingPathComponent("tmux.conf", isDirectory: true)
        try FileManager.default.createDirectory(at: configURL, withIntermediateDirectories: true)

        XCTAssertNil(TmuxSession.readCachedConfig(at: configURL))
    }

    func testCachedConfigReaderRejectsFIFOWithoutBlocking() throws {
        try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        let configURL = cacheDirectory.appendingPathComponent("tmux.conf")
        XCTAssertEqual(mkfifo(configURL.path, 0o600), 0)

        XCTAssertNil(TmuxSession.readCachedConfig(at: configURL))
    }

    func testCachedConfigReaderRejectsInvalidUTF8() throws {
        try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        let configURL = cacheDirectory.appendingPathComponent("tmux.conf")
        try Data([0xFF, 0xFE]).write(to: configURL)

        XCTAssertNil(TmuxSession.readCachedConfig(at: configURL))
    }

    func testMatchingCachedConfigPreservesNoRewriteFastPath() throws {
        try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        let configURL = cacheDirectory.appendingPathComponent("tmux.conf")
        try TmuxSession.configContents.write(to: configURL, atomically: true, encoding: .utf8)
        let originalFileNumber = try fileNumber(of: configURL)

        _ = TmuxSession.wrapCommand(
            tmuxPath: "/opt/homebrew/bin/tmux",
            sessionName: "proj/ws/agent",
            command: "claude",
            shell: "/bin/zsh",
            cacheDirectory: cacheDirectory
        )

        XCTAssertEqual(try fileNumber(of: configURL), originalFileNumber)
        XCTAssertEqual(try String(contentsOf: configURL, encoding: .utf8), TmuxSession.configContents)
    }

    func testStaleCachedConfigIsReplaced() throws {
        try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        let configURL = cacheDirectory.appendingPathComponent("tmux.conf")
        try "stale".write(to: configURL, atomically: true, encoding: .utf8)

        _ = TmuxSession.wrapCommand(
            tmuxPath: "/opt/homebrew/bin/tmux",
            sessionName: "proj/ws/agent",
            command: "claude",
            shell: "/bin/zsh",
            cacheDirectory: cacheDirectory
        )

        XCTAssertEqual(try String(contentsOf: configURL, encoding: .utf8), TmuxSession.configContents)
    }

    func testConfigEnablesTmuxMouseScrollbackAndClipboard() {
        XCTAssertTrue(TmuxSession.configContents.contains("set -g mouse on"))
        XCTAssertFalse(TmuxSession.configContents.contains("set -g mouse off"))
        XCTAssertTrue(TmuxSession.configContents.contains("set -s set-clipboard on"))
        XCTAssertTrue(TmuxSession.configContents.contains("set -s copy-command \"pbcopy\""))
    }

    func testConfigPreservesAlternateScreenInsteadOfStrippingSmcup() {
        XCTAssertTrue(TmuxSession.configContents.contains("set -g alternate-screen on"))
        XCTAssertFalse(TmuxSession.configContents.contains("smcup@:rmcup@"))
        XCTAssertFalse(TmuxSession.configContents.contains("set -g alternate-screen off"))
    }

    func testConfigConfiguresWheelScrollAndSuppressesContextMenu() {
        XCTAssertTrue(TmuxSession.configContents.contains("bind-key -T root WheelUpPane"))
        XCTAssertTrue(TmuxSession.configContents.contains("#{>:#{history_size},0}"))
        XCTAssertTrue(TmuxSession.configContents.contains("bind-key -T copy-mode WheelUpPane select-pane \\; send-keys -X -N 1 scroll-up"))
        XCTAssertTrue(TmuxSession.configContents.contains("bind-key -T copy-mode WheelDownPane select-pane \\; send-keys -X -N 1 scroll-down"))
        XCTAssertTrue(TmuxSession.configContents.contains("bind-key -T copy-mode-vi WheelUpPane select-pane \\; send-keys -X -N 1 scroll-up"))
        XCTAssertTrue(TmuxSession.configContents.contains("bind-key -T copy-mode-vi WheelDownPane select-pane \\; send-keys -X -N 1 scroll-down"))
        XCTAssertTrue(TmuxSession.configContents.contains("bind-key -T root MouseDown3Pane if-shell -F \"#{mouse_any_flag}\""))
    }

    func testConfigSourceFileIsIdempotentWithoutDuplicatesOrErrors() throws {
        let tmux = "/opt/homebrew/bin/tmux"
        guard FileManager.default.isExecutableFile(atPath: tmux) else { throw XCTSkip("tmux is unavailable") }

        let configPath = TmuxSession.configPath(in: cacheDirectory)
        let socket = "dockyard-config-test-\(UUID().uuidString)"

        func run(_ args: [String]) throws -> (status: Int32, stdout: String, stderr: String) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: tmux)
            process.arguments = ["-L", socket] + args
            let outPipe = Pipe()
            let errPipe = Pipe()
            process.standardOutput = outPipe
            process.standardError = errPipe
            try process.run()
            let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return (
                process.terminationStatus,
                String(data: outData, encoding: .utf8) ?? "",
                String(data: errData, encoding: .utf8) ?? ""
            )
        }
        defer { _ = try? run(["kill-server"]) }

        let start = try run(["-f", configPath, "new-session", "-d", "-s", "scroll-test", "sleep 60"])
        XCTAssertEqual(start.status, 0, start.stderr)

        for _ in 0 ..< 3 {
            let reload = try run(["source-file", configPath])
            XCTAssertEqual(reload.status, 0, reload.stderr)
            XCTAssertTrue(reload.stderr.isEmpty, "Unexpected stderr on source-file: \(reload.stderr)")
        }

        let overrides = try run(["show-options", "-s", "terminal-overrides"])
        XCTAssertEqual(overrides.stdout.split(separator: "\n").count, 1)

        let features = try run(["show-options", "-s", "terminal-features"])
        XCTAssertEqual(features.stdout.split(separator: "\n").count, 4)
    }

    func testConfigDoesNotGloballyRespawnDeadPanes() {
        XCTAssertFalse(TmuxSession.configContents.contains("pane-died"))
        XCTAssertTrue(TmuxSession.configContents.contains("set -g remain-on-exit on"))
        XCTAssertTrue(TmuxSession.configContents.contains("set -g remain-on-exit-format \"\""))
    }

    func testRespawnOnExitAddsSessionLevelHook() {
        let command = TmuxSession.wrapCommand(
            tmuxPath: "/opt/homebrew/bin/tmux",
            sessionName: "proj/ws/agent",
            command: "claude",
            respawnOnExit: true,
            shell: "/bin/zsh"
        )
        XCTAssertTrue(command.contains("set-hook pane-died"))
    }

    func testDefaultDoesNotRespawn() {
        let command = TmuxSession.wrapCommand(
            tmuxPath: "/opt/homebrew/bin/tmux",
            sessionName: "proj/ws/setup",
            command: "setup.sh",
            shell: "/bin/zsh"
        )
        XCTAssertFalse(command.contains("pane-died"))
    }

    func testWrapCommandQuotesEnvVarValuesWithSpaces() {
        let command = TmuxSession.wrapCommand(
            tmuxPath: "/opt/homebrew/bin/tmux",
            sessionName: "proj/ws/agent",
            command: "echo hello",
            environmentVars: ["DY_PROJECT": "My Project"],
            shell: "/bin/zsh"
        )

        // The value must be double-quoted so the shell keeps it as one token
        XCTAssertTrue(command.contains("-e \"DY_PROJECT=My Project\""))
    }

    func testWrapCommandQuotesEnvVarValuesWithSpecialChars() {
        let command = TmuxSession.wrapCommand(
            tmuxPath: "/opt/homebrew/bin/tmux",
            sessionName: "proj/ws/agent",
            command: "echo hello",
            environmentVars: ["DY_PROJECT": "client's \"best\" $project"],
            shell: "/bin/zsh"
        )

        // Single quotes, double quotes, and dollar signs must survive nested quoting.
        // The two-layer shell wrapping (login shell -> sh) applies shellEscape twice,
        // so we verify the key and double-quote-escaped value appear at the inner level.
        XCTAssertTrue(command.contains("DY_PROJECT"))
        XCTAssertTrue(command.contains("client"))
        XCTAssertTrue(command.contains("best"))
        XCTAssertTrue(command.contains("\\$project"))
    }

    func testWrapCommandFishUsesDoubleQuotes() {
        let command = TmuxSession.wrapCommand(
            tmuxPath: "/opt/homebrew/bin/tmux",
            sessionName: "proj/ws/agent",
            command: "claude",
            respawnOnExit: true,
            shell: "/opt/homebrew/bin/fish"
        )
        XCTAssertTrue(command.hasPrefix("/opt/homebrew/bin/fish -lic \""), "Fish should use double-quote wrapping")
        XCTAssertTrue(command.contains("exec sh -c"), "Should still use sh for POSIX syntax")
        XCTAssertTrue(command.contains("new-session -A -s"))
        XCTAssertTrue(command.contains("claude"))
    }

    func testWrapCommandFishDoesNotContainPosixQuoteEscape() {
        let command = TmuxSession.wrapCommand(
            tmuxPath: "/opt/homebrew/bin/tmux",
            sessionName: "proj/ws/agent",
            command: "claude",
            shell: "/opt/homebrew/bin/fish"
        )
        // The outermost layer should NOT contain '\'' which Fish can't parse
        let outerQuoteEnd = command.index(command.startIndex, offsetBy: "/opt/homebrew/bin/fish -lic ".count)
        let outerArg = String(command[outerQuoteEnd...])
        XCTAssertTrue(outerArg.hasPrefix("\""), "Outer argument should start with double quote")
        // Inner POSIX quoting (parsed by sh, not Fish) may still use '\'' and that's fine
    }

    // MARK: - Shell syntax validation (integration tests)

    // Invoke real shell binaries to verify generated tmux commands parse correctly.
    // Ghostty passes commands to /bin/sh -c, so that's what we simulate.

    private func assertShellCanParse(_ command: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let syntaxCheck = command.replacingOccurrences(of: " -lic ", with: " -nc ")

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", syntaxCheck]
        let errPipe = Pipe()
        process.standardError = errPipe
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()

        if process.terminationStatus != 0 {
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            let errMsg = String(data: errData, encoding: .utf8) ?? "(no stderr)"
            XCTFail("Shell failed to parse command (exit \(process.terminationStatus)): \(errMsg)", file: file, line: line)
        }
    }

    private func realisticTmuxCommand(shell: String) -> String {
        TmuxSession.wrapCommand(
            tmuxPath: "/opt/homebrew/bin/tmux",
            sessionName: "dockyard/my-project/deploy-auth-fix/agent",
            command: "/opt/homebrew/bin/claude --resume a1b2c3d4 --name 'deploy auth fix'",
            environmentVars: [
                "DY_PROJECT": "My Project",
                "DY_WORKSTREAM": "deploy-auth-fix",
                "DY_DIR": "/Users/test/repos/my project's dir",
            ],
            respawnOnExit: true,
            shell: shell
        )
    }

    func testTmuxCommandParsesInFish() throws {
        let fishPath = "/opt/homebrew/bin/fish"
        guard FileManager.default.fileExists(atPath: fishPath) else {
            throw XCTSkip("Fish not installed at \(fishPath)")
        }
        let command = realisticTmuxCommand(shell: fishPath)
        try assertShellCanParse(command)
    }

    func testTmuxCommandParsesInZsh() throws {
        let command = realisticTmuxCommand(shell: "/bin/zsh")
        try assertShellCanParse(command)
    }

    func testTmuxCommandParsesInBash() throws {
        let command = realisticTmuxCommand(shell: "/bin/bash")
        try assertShellCanParse(command)
    }

    func testWrapCommandUsesLoginShellAndStartsServer() {
        let command = TmuxSession.wrapCommand(
            tmuxPath: "/opt/homebrew/bin/tmux",
            sessionName: "project/workstream/setup",
            command: "bun run build",
            shell: "/bin/zsh"
        )

        XCTAssertTrue(command.hasPrefix("/bin/zsh -lic "), "Should use interactive login shell for PATH")
        XCTAssertTrue(command.contains("exec sh -c"), "Should use sh for POSIX syntax")
        XCTAssertTrue(command.contains("start-server"))
        XCTAssertTrue(command.contains("source-file"))
        XCTAssertTrue(command.contains("new-session -A -s"))
        XCTAssertTrue(command.contains("bun run build"))
    }

    private func permissions(of url: URL) throws -> Int {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        return try XCTUnwrap(attributes[.posixPermissions] as? NSNumber).intValue & 0o777
    }

    private func fileNumber(of url: URL) throws -> UInt64 {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        return try XCTUnwrap(attributes[.systemFileNumber] as? NSNumber).uint64Value
    }
}
