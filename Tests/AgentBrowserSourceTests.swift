// ABOUTME: Exercises workstream and tab ownership using synthetic surfaces and a temporary registry.
// ABOUTME: Never asks a running browser, Ghostty, the process table or the real user's database for data.

import Darwin
@testable import Dockyard
import SQLite3
import XCTest

final class AgentBrowserSourceTests: XCTestCase {
    private let source = AgentBrowserSource(workstreamID: UUID(), surfaceID: UUID(), executable: "/test/bin/terminal-browser")
    private let client = AgentBrowserSource.Client(
        pid: 456, tty: "/dev/ttys012", startedAt: Date(timeIntervalSince1970: 100), previewPort: 44141
    )
    private let targetID = "ABCDEF0123456789ABCDEF0123456789"
    private typealias Instance = TerminalBrowserRegistry.Instance

    func testOnlyLiveDedicatedSurfacesQualifyAndAmbiguityFailsClosed() throws {
        let other = UUID()
        func select(_ tabs: [WorkspaceTab], path: String? = "/test/bin/terminal-browser", live: Set<UUID>) throws -> AgentBrowserSource {
            try AgentBrowserSource.selectSurface(for: source.workstreamID, executable: path, tabs: tabs, isLive: live.contains)
        }
        let mixed: [WorkspaceTab] = [.agent, .browser(other), .terminal(other), .agentBrowser(source.surfaceID)]
        XCTAssertEqual(try select(mixed, live: [source.surfaceID]), source)
        XCTAssertThrowsError(try select(mixed, live: [other])) { XCTAssertEqual($0 as? BrowserPreviewError, .embeddedOnly) }
        XCTAssertThrowsError(try select([.agent], live: [])) { XCTAssertEqual($0 as? BrowserPreviewError, .notOpen) }
        XCTAssertThrowsError(try select(mixed, path: nil, live: [source.surfaceID])) {
            XCTAssertEqual($0 as? BrowserPreviewError, .notInstalled)
        }
        XCTAssertThrowsError(try select(mixed + [.agentBrowser(other)], live: [source.surfaceID, other])) {
            XCTAssertEqual($0 as? BrowserPreviewError, .ambiguous)
        }
    }

    func testOnlyTheMarkedOpenClientCanSupplyTheLaunchPort() {
        let script = "/test/cli/dist/main.js"
        let launch = ["terminal-browser", script, "open", "http://localhost:44141/"]
        func port(_ arguments: [String], _ marker: UUID?) -> Int? {
            source.launchPort(.init(execPath: "/test/terminal-browser", arguments: arguments, surfaceID: marker), script: script)
        }
        XCTAssertEqual(port(launch, source.surfaceID), 44141)
        XCTAssertNil(port(launch, nil))
        XCTAssertNil(port(launch, UUID()))
        XCTAssertNil(port(["terminal-browser", "/test/browser/dist/main.js", "--daemon"], source.surfaceID))
        XCTAssertNil(port(["terminal-browser", "/other/cli/dist/main.js", "open", "http://localhost:44141/"], source.surfaceID))
        XCTAssertNil(port(["terminal-browser", script, "open", "https://other.invalid:44141/"], source.surfaceID))
    }

    func testOnlyTheOriginalActiveTargetAtTheLaunchPortQualifies() throws {
        let url = "http://localhost:44141/private/path?token=secret#fragment"
        let original = Instance.Tab(id: 1, active: true, targetId: targetID, url: url)
        let popup = Instance.Tab(id: 2, active: true, targetId: String(repeating: "B", count: 32), url: url)
        func select(_ tabs: [Instance.Tab], port: Int = 49001, start: TimeInterval = 110) throws -> AgentBrowserTarget {
            try source.select(
                Instance(key: "789-1", pid: 789, debugPort: port, startedAt: Date(timeIntervalSince1970: start), tabs: tabs),
                client: client
            )
        }
        XCTAssertEqual(try select([original]).targetID, targetID)
        XCTAssertThrowsError(try select([original], start: 99)) // Reused tty.
        XCTAssertThrowsError(try select([original], port: 44141))
        XCTAssertThrowsError(try select([original], port: 65536))
        XCTAssertThrowsError(try select([]))
        XCTAssertThrowsError(try select([popup]))
        XCTAssertThrowsError(try select([original, popup]))
        XCTAssertThrowsError(try select([.init(id: 1, active: false, targetId: targetID, url: url), popup]))
        XCTAssertThrowsError(try select([.init(id: 1, active: true, targetId: nil, url: url)]))
        XCTAssertThrowsError(try select([.init(id: 1, active: true, targetId: "../other", url: url)]))
        for privateURL in [
            "http://localhost:44142/", "https://localhost.example.com:44141", "file:///Users/test/secret",
            "http://name:password@localhost:44141/", "https://localhost:44141@elsewhere.invalid:44141/",
            "data:text/html,hello", "chrome://settings", "http://localhost:44141/" + String(repeating: "a", count: 8192),
        ] {
            XCTAssertThrowsError(try select([.init(id: 1, active: true, targetId: targetID, url: privateURL)])) {
                XCTAssertEqual($0 as? BrowserPreviewError, .outsidePreview)
            }
        }
    }

    func testDistributionPathAndReadOnlyRegistryLookupByTTY() throws {
        // Foundation can shorten /private/var to /var, which SQLite rejects with NOFOLLOW.
        let temporaryPath = try XCTUnwrap(realpath(FileManager.default.temporaryDirectory.path, nil))
        defer { free(temporaryPath) }
        let directory = URL(fileURLWithPath: String(cString: temporaryPath), isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let root = URL(fileURLWithPath: "/opt/homebrew/Caskroom/terminal-browser/0.11.1/terminal-browser")
        let path = TerminalBrowserRegistry.databaseURL(installRoot: root, dataHome: directory)
        XCTAssertEqual(path.lastPathComponent, "terminal-browser.db")
        XCTAssertEqual(path.deletingLastPathComponent().lastPathComponent, "terminal-browser-58a67c5b")

        let file = directory.appendingPathComponent("fixture.db")
        XCTAssertThrowsError(try TerminalBrowserRegistry.instance(for: client.tty, at: file))
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(file.path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        let sql = """
        CREATE TABLE instances (key TEXT, pid INTEGER, tty TEXT, cdp_port INTEGER, started_at INTEGER, tabs TEXT, loading INTEGER);
        INSERT INTO instances VALUES ('789-1', 789, '/dev/ttys008', 49001, 102000, 'not JSON', 0);
        INSERT INTO instances VALUES ('789-2', 789, '/dev/ttys012', 49001, 103000,
            '[{"active":true,"id":1,"targetId":"\(targetID)","url":"http://localhost:44141/","title":"private"}]', 0);
        """
        XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK)
        let record = try TerminalBrowserRegistry.instance(for: client.tty, at: file)
        XCTAssertEqual(try source.select(record, client: client).browserKey, "789-2")
        let alias = directory.appendingPathComponent("alias.db")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: file)
        XCTAssertThrowsError(try TerminalBrowserRegistry.instance(for: client.tty, at: alias))
        XCTAssertThrowsError(try TerminalBrowserRegistry.instance(for: "/dev/ttys013", at: file))
        XCTAssertThrowsError(try TerminalBrowserRegistry.instance(for: "/dev/ttys008", at: file))
        XCTAssertEqual(sqlite3_exec(db, "UPDATE instances SET loading = 1", nil, nil, nil), SQLITE_OK)
        XCTAssertThrowsError(try TerminalBrowserRegistry.instance(for: client.tty, at: file)) {
            XCTAssertEqual($0 as? BrowserPreviewError, .loading)
        }
        XCTAssertEqual(sqlite3_exec(db, "UPDATE instances SET loading = 0", nil, nil, nil), SQLITE_OK)
        XCTAssertEqual(sqlite3_exec(db, "INSERT INTO instances SELECT * FROM instances", nil, nil, nil), SQLITE_OK)
        XCTAssertThrowsError(try TerminalBrowserRegistry.instance(for: client.tty, at: file))
    }

    func testNavigationStopsAtOtherSitesAndOmitsForwardEntriesAndPrivateFields() throws {
        let history = AgentBrowserHistory(currentIndex: 3, entries: [
            .init(id: 1, url: "http://localhost:44141/", transitionType: "typed"),
            .init(id: 2, url: "https://private.invalid", transitionType: "link"),
            .init(id: 3, url: "http://127.0.0.1:44141/secret?token=abc#test", transitionType: "link"),
            .init(id: 4, url: "http://localhost:44141/result", transitionType: "form_submit"),
            .init(id: 5, url: "http://localhost:44141/forward", transitionType: "reload"),
        ])
        XCTAssertEqual(try history.milestones(port: 44141), [.form, .link])
        XCTAssertThrowsError(try history.milestones(port: 44142))
        XCTAssertThrowsError(try AgentBrowserHistory(currentIndex: -1, entries: []).milestones(port: 44141))
        let long = AgentBrowserHistory(currentIndex: 9, entries: Array(repeating: history.entries[3], count: 10))
        XCTAssertEqual(try long.milestones(port: 44141).count, 6)
    }
}
