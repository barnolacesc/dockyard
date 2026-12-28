// ABOUTME: Handles atomic file writes for JSON persistence.
// ABOUTME: Ensures the config directory exists and writes via temp file for crash safety.

import Darwin
import Foundation
import OSLog

private let logger = Logger(subsystem: "dockyard", category: "file-persistence")

enum FilePersistence {
    /// A watcher and a writer can both be the first to recreate a missing directory.
    /// Foundation applies attributes after creation, so pass the private mode to mkdir itself.
    static func preparePrivateDirectory(at directory: URL) throws {
        let path = directory.path
        let mode = mode_t(0o700)
        var result = mkdir(path, mode)
        if result != 0, errno == ENOENT {
            try FileManager.default.createDirectory(
                at: directory.deletingLastPathComponent(),
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            result = mkdir(path, mode)
        }
        guard result == 0 || errno == EEXIST else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }

        // Repair existing directories by descriptor without following a replacement symlink.
        let descriptor = open(path, O_RDONLY | O_CLOEXEC | O_DIRECTORY | O_NOFOLLOW)
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(descriptor) }
        var info = stat()
        guard fstat(descriptor, &info) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        guard info.st_uid == geteuid() else { throw POSIXError(.EPERM) }
        if info.st_mode & 0o7777 != mode, fchmod(descriptor, mode) != 0 {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    /// Write data atomically to a file, creating parent directories if needed.
    /// Writes to a temporary file first, then renames for crash safety.
    static func writeAtomically(_ data: Data, to url: URL) throws {
        let directory = url.deletingLastPathComponent()
        try preparePrivateDirectory(at: directory)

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
