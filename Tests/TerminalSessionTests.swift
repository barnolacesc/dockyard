// ABOUTME: Exercises real project and floating terminal clients on a disposable tmux socket.

@testable import Dockyard
import XCTest

final class TerminalSessionTests: XCTestCase {
    func testAppBundlesTheDisplaySleepFallbackForBackgroundClients() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "ghostty-no-display", withExtension: "conf"))
        let settings = try String(contentsOf: url, encoding: .utf8).split(whereSeparator: \.isNewline)
        XCTAssertEqual(settings.filter { !$0.hasPrefix("#") }, ["window-vsync = false"])
    }

    func testInventoryRequiresOneLivePaneAndBothMatchingIdentifiers() {
        let id = UUID()
        let row = "\(TerminalSession.name(for: id))\t\(id)\t$1\t%2\t733\t0"
        XCTAssertEqual(TerminalSession.parse(row)[id], TerminalSession(sessionID: "$1", paneID: "%2", panePID: 733))
        for invalid in [
            row + "\n" + row, row.replacingOccurrences(of: "\t\(id)\t", with: "\t\(UUID())\t"),
            row.replacingOccurrences(of: "$1", with: "$oops"), row.replacingOccurrences(of: "%2", with: "2"),
            row.replacingOccurrences(of: "733\t0", with: "0\t0"), String(row.dropLast()) + "1",
            row + "\n" + String(repeating: " ", count: TmuxInspector.maximumOutputBytes),
        ] {
            XCTAssertTrue(TerminalSession.parse(invalid).isEmpty)
        }
    }

    func testProjectAndFloatingShellReconnectWithoutReplayingInputAndCloseIndependently() throws {
        guard let path = CommandLineTools.path(for: "tmux") else { throw XCTSkip("tmux is unavailable") }
        let socket = "dy-term-\(UUID().uuidString.prefix(10))"
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("Jelly's video \(UUID())")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: home) }
        let project = ProjectTerminal.surfaceID(for: UUID())
        let floating = UUID()
        @discardableResult
        func tmux(_ args: String...) -> String? {
            TmuxInspector.runTmux(tmuxPath: path, args: ["-L", socket] + args)?.trimmingCharacters(in: .newlines)
        }
        var clients: [Process] = []
        defer {
            tmux("kill-server")
            for client in clients where client.isRunning {
                client.terminate()
            }
        }
        func launch(_ command: String) throws {
            let client = Process()
            client.executableURL = URL(fileURLWithPath: "/usr/bin/script")
            client.arguments = ["-q", "/dev/null", "/bin/sh", "-c", command]
            var environment = ProcessInfo.processInfo.environment
            environment["HOME"] = home.path
            environment["TERM"] = "xterm-256color"
            environment["TMUX"] = nil
            environment["TMUX_PANE"] = nil
            client.environment = environment
            client.standardInput = Pipe()
            client.standardOutput = FileHandle.nullDevice
            client.standardError = FileHandle.nullDevice
            try client.run()
            clients.append(client)
        }
        func waitUntil(_ predicate: () -> Bool, line: UInt = #line) throws {
            let deadline = Date().addingTimeInterval(4)
            repeat {
                if predicate() { return }
                Thread.sleep(forTimeInterval: 0.04)
            } while Date() < deadline
            XCTFail("Timed out waiting for the terminal state", line: line)
            throw CocoaError(.executableRuntimeMismatch)
        }
        for id in [project, floating] {
            try launch(TerminalSession.startCommand(
                for: id, directory: home.path, tmuxPath: path, socket: socket, cacheDirectory: home, shell: "/bin/sh"
            ))
            try waitUntil { TerminalSession.discover(tmuxPath: path, socket: socket)[id] != nil }
        }
        let before = TerminalSession.discover(tmuxPath: path, socket: socket)
        let original = try XCTUnwrap(before[project])
        let other = try XCTUnwrap(before[floating])
        let marker = home.appendingPathComponent("progress")
        let input = "echo $$ >> progress; export RESUME_CHECK=continued"
        XCTAssertNotNil(tmux("send-keys", "-t", original.paneID, input, "Enter"))
        try waitUntil { FileManager.default.fileExists(atPath: marker.path) }
        XCTAssertNotNil(tmux("detach-client", "-s", original.sessionID))
        XCTAssertNotNil(tmux("detach-client", "-s", other.sessionID))
        try waitUntil { tmux("list-sessions", "-F", "#{session_attached}") == "0\n0" }
        XCTAssertEqual(before, TerminalSession.discover(tmuxPath: path, socket: socket))
        for session in [original, other] {
            let command = session.attachCommand(tmuxPath: path, socket: socket)
            XCTAssertFalse(command.contains("new-session"))
            try launch(command)
        }
        try waitUntil { tmux("list-sessions", "-F", "#{session_attached}") == "1\n1" }
        XCTAssertEqual(before, TerminalSession.discover(tmuxPath: path, socket: socket))
        XCTAssertNotNil(tmux("send-keys", "-t", original.paneID, "echo $RESUME_CHECK >> progress", "Enter"))
        try waitUntil { (try? String(contentsOf: marker, encoding: .utf8)) == "\(original.panePID)\ncontinued\n" }
        TerminalSession.close(floating, tmuxPath: path, socket: socket)
        try waitUntil { TerminalSession.discover(tmuxPath: path, socket: socket) == [project: original] }
        XCTAssertNotNil(tmux("send-keys", "-t", original.paneID, "exit", "Enter"))
        try waitUntil { tmux("list-sessions") == nil }
    }

    func testExplicitCloseLeavesAnUnrelatedSessionWithTheSameNameAlone() throws {
        guard let path = CommandLineTools.path(for: "tmux") else { throw XCTSkip("tmux is unavailable") }
        let id = UUID(), socket = "dy-term-\(UUID().uuidString.prefix(10))"
        let name = TerminalSession.name(for: id)
        defer { TmuxSession.killSession(tmuxPath: path, sessionName: name, socket: socket) }
        XCTAssertNotNil(TmuxInspector.runTmux(tmuxPath: path, args: [
            "-L", socket, "-f", "/dev/null", "new-session", "-d", "-s", name,
            "-e", "\(ProjectTerminal.surfaceIDEnvVar)=\(UUID())", "sleep 30",
        ]))
        XCTAssertTrue(TerminalSession.discover(tmuxPath: path, socket: socket).isEmpty)
        TerminalSession.close(id, tmuxPath: path, socket: socket)
        XCTAssertTrue(TmuxSession.sessionExists(tmuxPath: path, sessionName: name, socket: socket))
    }
}
