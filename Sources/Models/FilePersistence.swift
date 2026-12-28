// ABOUTME: Handles atomic file writes for JSON persistence.
// ABOUTME: Ensures the config directory exists and writes via temp file for crash safety.

import Foundation
import OSLog

private let logger = Logger(subsystem: "dockyard", category: "file-persistence")

enum FilePersistence {
    /// Write data atomically to a file, creating parent directories if needed.
    /// Writes to a temporary file first, then renames for crash safety.
    static func writeAtomically(_ data: Data, to url: URL) throws {
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        // `createDirectory` does not apply attributes when the directory already
        // exists. State watchers may create these directories first, so repair the
        // mode before placing a temporary file containing private state inside it.
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o700],
            ofItemAtPath: directory.path
        )

        // A valid 128-byte subagent ID already takes 223 bytes in its filename.
        // Keep the staging name independent so it always fits within NAME_MAX.
        let tempURL = directory.appendingPathComponent(".\(UUID().uuidString).tmp")
        do {
            try data.write(to: tempURL)
            _ = try FileManager.default.replaceItemAt(url, withItemAt: tempURL)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        } catch {
            // Clean up temp file on failure
            try? FileManager.default.removeItem(at: tempURL)
            throw error
        }
    }
}
