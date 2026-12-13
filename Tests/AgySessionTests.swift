// ABOUTME: Tests exact workspace-scoped Antigravity CLI conversation resolution and resume wrapping.
// ABOUTME: Verifies agy never falls back to global --continue or hijacks prefix/parent/subagent sessions.

@testable import Dockyard
import SQLite3
import XCTest

final class AgySessionTests: XCTestCase {
    private var tempDir: URL!
    private var dbURL: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("dockyard-agy-session-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        dbURL = tempDir.appendingPathComponent("conversation_summaries.db")
        try createDatabase(at: dbURL)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
        try super.tearDownWithError()
    }

    func testResolvesExactWorkspaceAndRejectsPrefixAndParentCollisions() throws {
        let homeDir = tempDir.appendingPathComponent("home", isDirectory: true)
        let scrollDir = homeDir.appendingPathComponent("worktrees/dockyard/scroll", isDirectory: true)
        let scrollFixDir = homeDir.appendingPathComponent("worktrees/dockyard/scroll-fix", isDirectory: true)
        let freshDir = homeDir.appendingPathComponent("worktrees/dockyard/new-ws", isDirectory: true)
        for dir in [homeDir, scrollDir, scrollFixDir, freshDir] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }

        // Newer unrelated conversation in parent $HOME and prefix-matching sibling worktree
        try insertConversation(id: "conv-home-newest", uris: [fileURI(homeDir)], modified: "2026-12-13 22:30:00+00:00")
        try insertConversation(id: "conv-scroll-fix", uris: [fileURI(scrollFixDir)], modified: "2026-12-13 22:25:00+00:00")
        try insertConversation(id: "conv-scroll-older", uris: [fileURI(scrollDir)], modified: "2026-12-13 22:10:00+00:00")
        try insertConversation(id: "conv-scroll-latest", uris: [fileURI(scrollDir)], modified: "2026-12-13 22:20:00+00:00")

        // Exact match returns latest conversation for scroll, ignoring newer $HOME and scroll-fix
        XCTAssertEqual(
            AgySession.latestConversationID(for: scrollDir.path, dbPath: dbURL.path),
            "conv-scroll-latest"
        )

        // Fresh worktree returns nil despite newer $HOME conversation
        XCTAssertNil(
            AgySession.latestConversationID(for: freshDir.path, dbPath: dbURL.path)
        )

        // Prefix collision check: a directory whose path is a prefix of scroll-fix must NOT match scroll-fix
        let prefixDir = homeDir.appendingPathComponent("worktrees/dockyard/scrol", isDirectory: true)
        try FileManager.default.createDirectory(at: prefixDir, withIntermediateDirectories: true)
        XCTAssertNil(
            AgySession.latestConversationID(for: prefixDir.path, dbPath: dbURL.path)
        )
    }

    func testIgnoresSubagentConversationsAndSecondaryAddDirWorkspaces() throws {
        let wsA = tempDir.appendingPathComponent("ws-a", isDirectory: true)
        let wsB = tempDir.appendingPathComponent("ws-b", isDirectory: true)
        try FileManager.default.createDirectory(at: wsA, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: wsB, withIntermediateDirectories: true)

        // Conversation owned by wsA that added wsB via --add-dir
        try insertConversation(
            id: "conv-a-with-add-dir",
            uris: [fileURI(wsA), fileURI(wsB)],
            modified: "2026-12-13 22:20:00+00:00"
        )
        // Newer subagent row in wsA must be ignored
        try insertConversation(
            id: "subagent-in-a",
            uris: [fileURI(wsA)],
            parentID: "conv-a-with-add-dir",
            modified: "2026-12-13 22:25:00+00:00"
        )

        XCTAssertEqual(
            AgySession.latestConversationID(for: wsA.path, dbPath: dbURL.path),
            "conv-a-with-add-dir"
        )
        XCTAssertNil(
            AgySession.latestConversationID(for: wsB.path, dbPath: dbURL.path)
        )
    }

    func testHandlesSpacesAndPercentEncodingInWorkspacePaths() throws {
        let spacedDir = tempDir.appendingPathComponent("my worktree dir", isDirectory: true)
        try FileManager.default.createDirectory(at: spacedDir, withIntermediateDirectories: true)

        try insertConversation(
            id: "conv-spaced-123",
            uris: [fileURI(spacedDir)],
            modified: "2026-12-13 22:00:00+00:00"
        )

        XCTAssertEqual(
            AgySession.latestConversationID(for: spacedDir.path, dbPath: dbURL.path),
            "conv-spaced-123"
        )
    }

    func testRejectsUnsafeConversationIDs() throws {
        let ws = tempDir.appendingPathComponent("unsafe-check", isDirectory: true)
        try FileManager.default.createDirectory(at: ws, withIntermediateDirectories: true)

        try insertConversation(
            id: "bad; rm -rf /",
            uris: [fileURI(ws)],
            modified: "2026-12-13 22:30:00+00:00"
        )
        try insertConversation(
            id: "good_conv-42",
            uris: [fileURI(ws)],
            modified: "2026-12-13 22:20:00+00:00"
        )

        XCTAssertEqual(
            AgySession.latestConversationID(for: ws.path, dbPath: dbURL.path),
            "good_conv-42"
        )
    }

    func testHelperWrapResumesExactConversationAndStartsFreshWhenAbsent() throws {
        let helperPath = try XCTUnwrap(AgentHooks.bundledHelperPath)
        let worktree = tempDir.appendingPathComponent("wrapped-ws", isDirectory: true)
        try FileManager.default.createDirectory(at: worktree, withIntermediateDirectories: true)

        let argsLog = tempDir.appendingPathComponent("agy-args.log")
        let mockAgy = tempDir.appendingPathComponent("mock-agy.sh")
        let mockScript = """
        #!/bin/sh
        printf '%s\\n' "$*" >> \(CommandBuilder.shellQuote(argsLog.path))
        if [ "${MOCK_FAIL_RESUME:-0}" = "1" ] && [ "$1" = "--resume" ]; then
          exit 1
        fi
        exit 0
        """
        try mockScript.write(to: mockAgy, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: mockAgy.path)

        let wrapped = AgySession.wrap(
            fresh: "\(CommandBuilder.shellQuote(mockAgy.path)) --dangerously-skip-permissions",
            resume: "\(CommandBuilder.shellQuote(mockAgy.path)) --resume \"$dockyard_agy_conversation\" --dangerously-skip-permissions",
            helperPath: helperPath,
            workstreamID: UUID(),
            workingDirectory: worktree.path,
            dbPath: dbURL.path,
            shell: "/bin/sh"
        )

        // 1. Fresh worktree: launches without --resume or --continue
        XCTAssertEqual(try runShell(wrapped), 0)
        var lines = try String(contentsOf: argsLog, encoding: .utf8).split(separator: "\n").map(String.init)
        XCTAssertEqual(lines, ["--dangerously-skip-permissions"])

        // 2. Existing conversation: launches with --resume <exact_id> and does not fall back to fresh on exit 0
        try insertConversation(id: "d190b3a7-3582-4ec6-b8c3-be353bf6eb0d", uris: [fileURI(worktree)], modified: "2026-12-13 22:15:00+00:00")
        try "".write(to: argsLog, atomically: true, encoding: .utf8)
        XCTAssertEqual(try runShell(wrapped), 0)
        lines = try String(contentsOf: argsLog, encoding: .utf8).split(separator: "\n").map(String.init)
        XCTAssertEqual(lines, ["--resume d190b3a7-3582-4ec6-b8c3-be353bf6eb0d --dangerously-skip-permissions"])

        // 3. Resume failure (exit 1): falls back cleanly to fresh session
        try "".write(to: argsLog, atomically: true, encoding: .utf8)
        XCTAssertEqual(try runShell(wrapped, extraEnv: ["MOCK_FAIL_RESUME": "1"]), 0)
        lines = try String(contentsOf: argsLog, encoding: .utf8).split(separator: "\n").map(String.init)
        XCTAssertEqual(lines, [
            "--resume d190b3a7-3582-4ec6-b8c3-be353bf6eb0d --dangerously-skip-permissions",
            "--dangerously-skip-permissions",
        ])
    }

    // MARK: - Helpers

    private func fileURI(_ url: URL) -> String {
        var uri = url.standardizedFileURL.resolvingSymlinksInPath().absoluteString
        while uri.hasSuffix("/") {
            uri.removeLast()
        }
        return uri
    }

    private func createDatabase(at url: URL) throws {
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        let sql = """
        CREATE TABLE conversation_summaries (
            conversation_id TEXT PRIMARY KEY,
            workspace_uris TEXT NOT NULL,
            parent_conversation_id TEXT NOT NULL DEFAULT '',
            last_modified_time DATETIME NOT NULL
        );
        """
        XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK)
    }

    private func insertConversation(
        id: String,
        uris: [String],
        parentID: String = "",
        modified: String
    ) throws {
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(dbURL.path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        let urisJSON = try String(data: JSONSerialization.data(withJSONObject: uris), encoding: .utf8)!
        let sql = "INSERT INTO conversation_summaries (conversation_id, workspace_uris, parent_conversation_id, last_modified_time) VALUES (?, ?, ?, ?);"
        var stmt: OpaquePointer?
        XCTAssertEqual(sqlite3_prepare_v2(db, sql, -1, &stmt, nil), SQLITE_OK)
        defer { sqlite3_finalize(stmt) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        sqlite3_bind_text(stmt, 1, id, -1, transient)
        sqlite3_bind_text(stmt, 2, urisJSON, -1, transient)
        sqlite3_bind_text(stmt, 3, parentID, -1, transient)
        sqlite3_bind_text(stmt, 4, modified, -1, transient)
        XCTAssertEqual(sqlite3_step(stmt), SQLITE_DONE)
    }

    private func runShell(_ command: String, extraEnv: [String: String] = [:]) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", command]
        var env = ProcessInfo.processInfo.environment
        for (key, value) in extraEnv {
            env[key] = value
        }
        process.environment = env
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }
}
