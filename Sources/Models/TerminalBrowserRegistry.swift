// ABOUTME: Read-only adapter for Terminal Browser 0.11.1's own live instance registry.
// ABOUTME: The CLI's ls runs ensureSetup and asks every tab to evaluate a fingerprint. Avoid both.

import CryptoKit
import Darwin
import Foundation
import SQLite3

enum TerminalBrowserRegistry {
    /// Match the distribution's store/src/paths.ts, including the empty
    /// version component in the stable Homebrew install identity.
    static func databaseURL(installRoot: URL, dataHome: URL) -> URL {
        let identity = installRoot.path.replacingOccurrences(
            of: #"(/Caskroom/terminal-browser/)[^/]+"#, with: "$1", options: .regularExpression
        )
        let suffix = SHA256.hash(data: Data(identity.utf8)).prefix(4).map { String(format: "%02x", $0) }.joined()
        return dataHome.appendingPathComponent("terminal-browser-\(suffix)/terminal-browser.db")
    }

    static var dataHome: URL {
        if let configured = ProcessInfo.processInfo.environment["XDG_DATA_HOME"], configured.hasPrefix("/") {
            return URL(fileURLWithPath: configured, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/share")
    }

    struct Instance {
        struct Tab: Decodable {
            let id: Int
            let active: Bool
            let targetId: String?
            let url: String
        }

        let key: String
        let pid: Int32
        let debugPort: Int
        let startedAt: Date
        let tabs: [Tab]
    }

    static func instance(for tty: String, at database: URL) throws -> Instance {
        var metadata = stat()
        guard lstat(database.path, &metadata) == 0, metadata.st_mode & S_IFMT == S_IFREG,
              metadata.st_uid == getuid() else { throw BrowserPreviewError.unverified }
        var db: OpaquePointer?
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_NOFOLLOW
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(database.path, &db, flags, nil) == SQLITE_OK else { throw BrowserPreviewError.unverified }
        sqlite3_busy_timeout(db, 100)
        sqlite3_limit(db, SQLITE_LIMIT_LENGTH, 128 * 1024)
        // Abort unexpectedly expensive scans (including an incompatible schema).
        sqlite3_progress_handler(db, 100_000, { _ in 1 }, nil)

        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        let query = "SELECT key, pid, cdp_port, started_at, tabs, loading FROM instances WHERE tty = ? LIMIT 2"
        guard sqlite3_prepare_v2(db, query, -1, &statement, nil) == SQLITE_OK,
              sqlite3_bind_text(statement, 1, tty, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_ROW,
              let key = sqlite3_column_text(statement, 0),
              let pid = Int32(exactly: sqlite3_column_int64(statement, 1)),
              let json = sqlite3_column_blob(statement, 4)
        else { throw BrowserPreviewError.unverified }
        guard sqlite3_column_int(statement, 5) == 0 else { throw BrowserPreviewError.loading }
        let bytes = Int(sqlite3_column_bytes(statement, 4))
        guard (1 ... 64 * 1024).contains(bytes),
              let tabs = try? JSONDecoder().decode([Instance.Tab].self, from: Data(bytes: json, count: bytes))
        else { throw BrowserPreviewError.unverified }
        let instance = Instance(
            key: String(cString: key), pid: pid,
            debugPort: Int(sqlite3_column_int64(statement, 2)),
            startedAt: Date(timeIntervalSince1970: Double(sqlite3_column_int64(statement, 3)) / 1000),
            tabs: tabs
        )
        guard sqlite3_step(statement) == SQLITE_DONE else { throw BrowserPreviewError.unverified }
        return instance
    }
}
