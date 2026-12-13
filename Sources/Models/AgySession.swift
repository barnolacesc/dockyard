// ABOUTME: Resolves the exact Antigravity CLI conversation owned by a worktree.
// ABOUTME: Replaces global `agy --continue` with exact workspace-scoped `agy --resume <id>`.

import Foundation
import SQLite3

enum AgySession {
    static var defaultDatabasePath: String {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".gemini/antigravity-cli/conversation_summaries.db")
            .path
    }

    static func canonicalDirectory(_ path: String) -> String {
        guard !path.isEmpty else { return "" }
        var normalized = URL(fileURLWithPath: path)
            .standardizedFileURL
            .resolvingSymlinksInPath()
            .path
        while normalized.count > 1, normalized.hasSuffix("/") {
            normalized.removeLast()
        }
        return normalized
    }

    /// Extracts and canonicalizes the primary workspace path from `workspace_uris` JSON.
    /// Using only the primary (first) URI prevents conversations that referenced another
    /// directory via `--add-dir` from hijacking that directory's workstream.
    static func primaryWorkspacePath(fromWorkspaceURIsJSON json: String) -> String? {
        guard let data = json.data(using: .utf8),
              let uris = try? JSONSerialization.jsonObject(with: data) as? [String],
              let primaryURI = uris.first,
              !primaryURI.isEmpty
        else {
            return nil
        }

        if let url = URL(string: primaryURI), url.isFileURL {
            return canonicalDirectory(url.path)
        }
        if primaryURI.hasPrefix("/") {
            return canonicalDirectory(primaryURI)
        }
        return nil
    }

    /// Validates that a conversation ID is safe to pass as a CLI argument.
    static func isValidConversationID(_ id: String) -> Bool {
        guard !id.isEmpty, id.count <= 128 else { return false }
        return id.unicodeScalars.allSatisfy { scalar in
            (scalar >= "0" && scalar <= "9")
                || (scalar >= "a" && scalar <= "z")
                || (scalar >= "A" && scalar <= "Z")
                || scalar == "-"
                || scalar == "_"
        }
    }

    /// Queries Antigravity CLI's SQLite metadata store for the most recent top-level
    /// conversation whose primary workspace matches `workingDirectory` exactly.
    /// Subagent conversations (`parent_conversation_id != ''`) are excluded.
    static func latestConversationID(
        for workingDirectory: String,
        dbPath: String? = nil
    ) -> String? {
        let targetPath = canonicalDirectory(workingDirectory)
        guard !targetPath.isEmpty else { return nil }

        let path = dbPath ?? defaultDatabasePath
        guard FileManager.default.fileExists(atPath: path) else { return nil }

        var db: OpaquePointer?
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            if let db { sqlite3_close(db) }
            return nil
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 1000)

        let query = """
        SELECT conversation_id, workspace_uris
        FROM conversation_summaries
        WHERE parent_conversation_id = ''
        ORDER BY last_modified_time DESC;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, query, -1, &stmt, nil) == SQLITE_OK else {
            return nil
        }
        defer { sqlite3_finalize(stmt) }

        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let idCString = sqlite3_column_text(stmt, 0),
                  let urisCString = sqlite3_column_text(stmt, 1)
            else {
                continue
            }
            let conversationID = String(cString: idCString)
            let workspaceURIsJSON = String(cString: urisCString)
            guard primaryWorkspacePath(fromWorkspaceURIsJSON: workspaceURIsJSON) == targetPath,
                  isValidConversationID(conversationID)
            else {
                continue
            }
            return conversationID
        }

        return nil
    }
}
