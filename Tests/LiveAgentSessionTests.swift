// ABOUTME: Deterministic and isolated-tmux tests for LiveAgentSession discovery.
// ABOUTME: Covers strict identity matching, bounded discovery and stale targets during relaunch.

import Darwin
@testable import Dockyard
import XCTest

final class LiveAgentSessionTests: XCTestCase {
    private let socket = "dockyard"
    private let id = UUID()

    private func row(
        _ name: String, session: String = "$1", dead: String = "0", pid: String = "123",
        pane: String = "%0", env: String = "", project: String = "", directory: String = "", cli: String = ""
    ) -> String {
        [name, session, dead, pid, pane, env, project, directory, cli].joined(separator: "\t")
    }

    private func parse(_ rows: String...) -> [UUID: LiveAgentSession] {
        LiveAgentSession.parse(rows.joined(separator: "\r\n") + "\r\n", socket: socket)
    }

    func testRecognizesCodexAgyAndVerifiedLegacySessions() throws {
        let agy = UUID(), legacy = UUID()
        let codexName = "\(socket)/\(id.uuidString.lowercased())/codex"
        let sessions = parse(
            row(codexName, env: id.uuidString.uppercased()),
            row("\(socket)/\(agy)/agy", session: "$2"),
            row("\(socket)/repo/one/agent", session: "$3", env: legacy.uuidString,
                project: "/repo", directory: "/work tree", cli: "pi")
        )
        XCTAssertEqual(Set(sessions.keys), [id, agy, legacy])
        XCTAssertEqual(sessions[id], LiveAgentSession(workstreamID: id, name: codexName, sessionID: "$1", paneID: "%0", panePID: 123))
        let agent = try XCTUnwrap(sessions[legacy])
        XCTAssertEqual(agent.projectDirectory, "/repo")
        XCTAssertEqual(agent.workingDirectory, "/work tree")
        XCTAssertEqual(agent.provider, "pi")
    }

    func testExcludesOtherRolesSocketsAndContradictoryOrMissingIdentities() {
        for name in [
            "dockyard-debug/\(id)/agy", "other/\(id)/codex", "\(socket)/\(id)/unknown",
            "\(socket)/project/workstream/run", "\(socket)/project/workstream/terminal",
            "\(socket)/\(id)/agy/suffix", "\(socket)/not-a-uuid/agy", "\(socket)//ws/agent",
        ] {
            XCTAssertTrue(parse(row(name, env: id.uuidString)).isEmpty, name)
        }
        let name = "\(socket)/\(id)/codex"
        let legacy = "\(socket)/project/ws/agent"
        XCTAssertTrue(parse(row(legacy)).isEmpty)
        XCTAssertTrue(parse(row(legacy, env: "invalid")).isEmpty)
        XCTAssertTrue(parse(row(name, env: "invalid")).isEmpty)
        let conflict = row(name, pane: "%1", env: UUID().uuidString)
        XCTAssertTrue(parse(row(name), conflict).isEmpty)
        XCTAssertTrue(parse(conflict, row(name)).isEmpty)
        XCTAssertEqual(parse(conflict, row(name, session: "$2"))[id]?.sessionID, "$2")
    }

    func testAcceptsOneLivePaneButNeverChoosesBetweenDistinctSessions() {
        let name = "\(socket)/\(id)/agy"
        let dead = row(name, dead: "1")
        let live = row(name, pane: "%2")
        XCTAssertTrue(parse(dead).isEmpty)
        XCTAssertEqual(parse(dead, live, row(name, pane: "%3"))[id]?.paneID, "%2")
        XCTAssertTrue(parse(live, row("\(socket)/\(id)/codex", session: "$2")).isEmpty)
        XCTAssertTrue(parse(live, row(name, session: "$2"), row(name, session: "$3")).isEmpty)
    }

    func testRejectsMalformedRowsUnsafeTargetsAndTruncatedOutput() {
        let name = "\(socket)/\(id)/codex"
        for invalid in [
            "short", row(name) + "\textra", row(name, dead: ""), row(name, pid: "0"),
            row(name, pid: "-3"), row(name, pid: "99999999999"), row(name, pane: "%3; exit"),
            row(name, pane: "1"), row(name, session: "$"), row(name, session: "$1'"),
        ] {
            XCTAssertTrue(parse(invalid).isEmpty, invalid)
        }
        let full = String(repeating: "x", count: TmuxInspector.maximumOutputBytes)
        XCTAssertTrue(parse(row(name), full).isEmpty)
    }

    func testDiscoveryIsOneReadOnlyBoundedQuery() async throws {
        let script = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: script) }
        let name = "\(socket)/\(id)/agy"
        let body = """
        #!/bin/sh
        case "$3" in
          slow) exec /bin/sleep 3 ;;
          fail) exit 1 ;;
        esac
        [ "$#" = 7 ] && [ "$1 $2 $3 $4 $5 $6" = "-u -L dockyard list-panes -a -F" ] || exit 2
        echo '\(row(name))'
        """
        try body.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
        let results = await Task.detached {
            LiveAgentSession.discover(tmuxPath: script.path, socket: "dockyard")
        }.value
        XCTAssertEqual(results[id]?.name, name)
        for invalid in ["", "/", "fail"] {
            XCTAssertTrue(LiveAgentSession.discover(tmuxPath: script.path, socket: invalid).isEmpty)
        }
        let start = Date()
        XCTAssertTrue(LiveAgentSession.discover(tmuxPath: script.path, socket: "slow", timeout: 0.1).isEmpty)
        XCTAssertLessThan(Date().timeIntervalSince(start), 2)
        XCTAssertTrue(LiveAgentSession.discover(tmuxPath: "/missing/tmux").isEmpty)
    }

    func testDiscoveryAndDisappearingTargetOnAnIsolatedServer() throws {
        guard let path = CommandLineTools.path(for: "tmux") else { throw XCTSkip("tmux is unavailable") }
        let socket = "dy-live-\(UUID().uuidString.prefix(10))"
        let name = "\(socket)/\(id.uuidString.lowercased())/codex"
        let legacy = UUID()
        @discardableResult
        func tmux(_ args: String...) -> String? {
            TmuxInspector.runTmux(tmuxPath: path, args: ["-L", socket, "-f", "/dev/null"] + args)
        }
        defer { tmux("kill-server") }
        XCTAssertNotNil(tmux("new-session", "-d", "-s", name, "-e", "DY_WORKSTREAM_ID=\(id)", "sleep 60"))
        XCTAssertNotNil(tmux("new-session", "-d", "-s", "\(socket)/repo/ws/agent",
                             "-e", "DY_WORKSTREAM_ID=\(legacy)", "-e", "DY_CODING_CLI=pi", "sleep 60"))
        XCTAssertNotNil(tmux("new-session", "-d", "-s", "\(socket)/repo/ws/run", "-e", "DY_WORKSTREAM_ID=\(id)", "sleep 60"))
        let sessions = LiveAgentSession.discover(tmuxPath: path, socket: socket)
        XCTAssertEqual(Set(sessions.keys), [id, legacy])
        XCTAssertEqual(sessions[legacy]?.provider, "pi")
        let live = try XCTUnwrap(sessions[id])
        let item = AgentReconnection(session: live, workingDirectory: "/tmp")
        let command = item.attachCommand(tmuxPath: path, socket: socket)
        XCTAssertNotNil(tmux("kill-session", "-t", live.sessionID))
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", command]
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        XCTAssertNil(LiveAgentSession.discover(tmuxPath: path, socket: socket)[id])
        XCTAssertFalse(try XCTUnwrap(tmux("list-sessions", "-F", "#{session_name}")).contains(name))
    }
}
