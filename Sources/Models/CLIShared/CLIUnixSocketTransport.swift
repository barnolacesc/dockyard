// ABOUTME: Bounded POSIX Unix domain socket transport for local Dockyard CLI IPC.
// ABOUTME: Enforces same-UID peer validation, strict permissions, timeouts, and newline-delimited JSON framing.

import Darwin
import Foundation

public enum CLISocketPaths {
    public static let socketEnvVar = "DY_CONTROL_SOCKET"
    public static let socketFileName = "cli-control.sock"

    static func defaultSocketPath(
        cacheDirectory: URL = AppConstants.cacheDirectory,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> String {
        if let override = environment[socketEnvVar]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !override.isEmpty
        {
            return override
        }
        return cacheDirectory.appendingPathComponent(socketFileName).path
    }
}

public enum CLITransportError: Error, Equatable, Sendable {
    case socketPathTooLong
    case appUnavailable(String)
    case permissionDenied(String)
    case timeout
    case frameTooLarge
    case connectionClosed
    case invalidResponse(String)
    case ioError(Int32)
}

public struct CLIPeerCredentials: Equatable, Sendable {
    public let uid: uid_t
    public let gid: gid_t
    public let pid: pid_t?
}

public enum CLIUnixSocketIO {
    public static func configureSocket(_ fd: Int32, timeoutSeconds: TimeInterval) {
        var nosigpipe: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &nosigpipe, socklen_t(MemoryLayout<Int32>.size))

        if timeoutSeconds > 0 {
            let whole = Int(timeoutSeconds)
            let usec = Int32((timeoutSeconds - TimeInterval(whole)) * 1_000_000)
            var tv = timeval(tv_sec: whole, tv_usec: usec)
            _ = setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
            _ = setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        }
    }

    public static func makeAddress(path: String) throws -> (sockaddr_un, socklen_t) {
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        let capacity = MemoryLayout.size(ofValue: addr.sun_path)
        guard bytes.count < capacity else {
            throw CLITransportError.socketPathTooLong
        }
        withUnsafeMutableBytes(of: &addr.sun_path) { rawBuf in
            rawBuf.copyBytes(from: bytes)
            rawBuf[bytes.count] = 0
        }
        let length = socklen_t(MemoryLayout<sockaddr_un>.offset(of: \.sun_path)! + bytes.count + 1)
        return (addr, length)
    }

    public static func peerCredentials(for fd: Int32) -> CLIPeerCredentials? {
        var uid: uid_t = 0
        var gid: gid_t = 0
        guard getpeereid(fd, &uid, &gid) == 0 else {
            return nil
        }
        var pid: pid_t = 0
        var pidSize = socklen_t(MemoryLayout<pid_t>.size)
        let pidOK = getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &pid, &pidSize) == 0
        return CLIPeerCredentials(uid: uid, gid: gid, pid: pidOK ? pid : nil)
    }

    public static func writeLine(_ data: Data, to fd: Int32) throws {
        var payload = data
        payload.append(0x0A)
        guard payload.count <= CLISchema.maxFrameBytes else {
            throw CLITransportError.frameTooLarge
        }
        try payload.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return }
            var written = 0
            while written < payload.count {
                let n = Darwin.write(fd, base.advanced(by: written), payload.count - written)
                if n < 0 {
                    if errno == EINTR { continue }
                    if errno == EAGAIN || errno == EWOULDBLOCK { throw CLITransportError.timeout }
                    throw CLITransportError.ioError(errno)
                }
                if n == 0 {
                    throw CLITransportError.connectionClosed
                }
                written += n
            }
        }
    }

    public static func readLine(from fd: Int32, maxBytes: Int = CLISchema.maxFrameBytes) throws -> Data {
        var buffer = Data()
        var byte: UInt8 = 0
        while true {
            let n = Darwin.read(fd, &byte, 1)
            if n < 0 {
                if errno == EINTR { continue }
                if errno == EAGAIN || errno == EWOULDBLOCK { throw CLITransportError.timeout }
                throw CLITransportError.ioError(errno)
            }
            if n == 0 {
                if buffer.isEmpty {
                    throw CLITransportError.connectionClosed
                }
                return buffer
            }
            if byte == 0x0A {
                return buffer
            }
            buffer.append(byte)
            if buffer.count > maxBytes {
                throw CLITransportError.frameTooLarge
            }
        }
    }
}

public final class CLIUnixSocketClient: Sendable {
    public let socketPath: String
    public let timeoutSeconds: TimeInterval

    init(
        socketPath: String = CLISocketPaths.defaultSocketPath(),
        timeoutSeconds: TimeInterval = CLISchema.defaultRequestTimeoutSeconds
    ) {
        self.socketPath = socketPath
        self.timeoutSeconds = timeoutSeconds
    }

    private func connectSocket(timeoutSeconds: TimeInterval) throws -> Int32 {
        guard FileManager.default.fileExists(atPath: socketPath) else {
            throw CLITransportError.appUnavailable("Dockyard control socket not available at \(socketPath)")
        }
        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw CLITransportError.ioError(errno)
        }
        CLIUnixSocketIO.configureSocket(fd, timeoutSeconds: timeoutSeconds)

        do {
            var (addr, length) = try CLIUnixSocketIO.makeAddress(path: socketPath)
            let result = withUnsafePointer(to: &addr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                    Darwin.connect(fd, sockPtr, length)
                }
            }
            if result != 0 {
                let err = errno
                Darwin.close(fd)
                switch err {
                case ENOENT, ECONNREFUSED, EPIPE:
                    throw CLITransportError.appUnavailable("Dockyard control socket not available at \(socketPath)")
                case EACCES, EPERM:
                    throw CLITransportError.permissionDenied("Permission denied connecting to \(socketPath)")
                default:
                    throw CLITransportError.ioError(err)
                }
            }

            // Validate peer is owned by the same user.
            if let creds = CLIUnixSocketIO.peerCredentials(for: fd), creds.uid != geteuid() {
                Darwin.close(fd)
                throw CLITransportError.permissionDenied("Control socket peer UID mismatch")
            }
            return fd
        } catch {
            Darwin.close(fd)
            throw error
        }
    }

    public func send(_ request: CLIRPCRequest) throws -> CLIRPCResponse {
        let fd = try connectSocket(timeoutSeconds: timeoutSeconds)
        defer { Darwin.close(fd) }

        let encoder = CLIJSONCoding.makeEncoder()
        let requestData = try encoder.encode(request)
        try CLIUnixSocketIO.writeLine(requestData, to: fd)

        let lineData = try CLIUnixSocketIO.readLine(from: fd)
        let decoder = CLIJSONCoding.makeDecoder()
        do {
            return try decoder.decode(CLIRPCResponse.self, from: lineData)
        } catch {
            throw CLITransportError.invalidResponse(error.localizedDescription)
        }
    }

    public func streamWatch(
        request: CLIRPCRequest,
        shouldStop: @Sendable () -> Bool,
        onEvent: (CLIWatchEvent) -> Void
    ) throws {
        // Use a short read timeout so the watch loop can observe cancellation signals promptly.
        let fd = try connectSocket(timeoutSeconds: 1.0)
        defer { Darwin.close(fd) }

        let encoder = CLIJSONCoding.makeEncoder()
        let requestData = try encoder.encode(request)
        try CLIUnixSocketIO.writeLine(requestData, to: fd)

        let decoder = CLIJSONCoding.makeDecoder()
        var buffer = Data()
        var chunk = [UInt8](repeating: 0, count: 4096)

        while !shouldStop() {
            let n = Darwin.read(fd, &chunk, chunk.count)
            if n < 0 {
                if errno == EINTR { continue }
                if errno == EAGAIN || errno == EWOULDBLOCK { continue }
                throw CLITransportError.ioError(errno)
            }
            if n == 0 {
                throw CLITransportError.connectionClosed
            }
            buffer.append(contentsOf: chunk.prefix(n))
            if buffer.count > CLISchema.maxFrameBytes {
                throw CLITransportError.frameTooLarge
            }

            while let newlineIndex = buffer.firstIndex(of: 0x0A) {
                let lineData = Data(buffer[..<newlineIndex])
                buffer.removeSubrange(...newlineIndex)
                guard !lineData.isEmpty else { continue }
                let event = try decoder.decode(CLIWatchEvent.self, from: lineData)
                onEvent(event)
            }
        }
    }
}
