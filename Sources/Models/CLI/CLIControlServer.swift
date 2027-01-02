// ABOUTME: Local Unix domain socket server embedded in Dockyard for `dy` CLI control and `watch` streaming.
// ABOUTME: Runs with zero network ports, works with Mobile Companion off, and validates peer UID on every connection.

import Darwin
import Foundation

final class CLIControlServer: @unchecked Sendable {
    static let shared = CLIControlServer()

    let socketPath: String
    let controller: DockyardCLIController

    private let acceptQueue = DispatchQueue(label: "dockyard.cli-control.accept")
    private let clientQueue = DispatchQueue(label: "dockyard.cli-control.clients", attributes: .concurrent)
    private let stateLock = NSLock()
    private var listenFD: Int32 = -1
    private var isRunning = false
    private var watchPollIntervalSeconds: TimeInterval

    init(
        socketPath: String = CLISocketPaths.defaultSocketPath(),
        controller: DockyardCLIController = DockyardCLIController(),
        watchPollIntervalSeconds: TimeInterval = 1.0
    ) {
        self.socketPath = socketPath
        self.controller = controller
        self.watchPollIntervalSeconds = max(0.15, watchPollIntervalSeconds)
    }

    deinit {
        stop()
    }

    func start() throws {
        try stateLock.withLock {
            guard !isRunning else { return }

            let socketURL = URL(fileURLWithPath: socketPath)
            let parentDir = socketURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(
                at: parentDir,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: parentDir.path)

            // Remove stale socket file if present
            _ = Darwin.unlink(socketPath)

            let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
            guard fd >= 0 else {
                throw CLITransportError.ioError(errno)
            }
            CLIUnixSocketIO.configureSocket(fd, timeoutSeconds: 0)

            var (addr, length) = try CLIUnixSocketIO.makeAddress(path: socketPath)
            let bindResult = withUnsafePointer(to: &addr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                    Darwin.bind(fd, sockPtr, length)
                }
            }
            guard bindResult == 0 else {
                let err = errno
                Darwin.close(fd)
                throw CLITransportError.ioError(err)
            }

            _ = Darwin.chmod(socketPath, 0o600)

            guard Darwin.listen(fd, 32) == 0 else {
                let err = errno
                Darwin.close(fd)
                _ = Darwin.unlink(socketPath)
                throw CLITransportError.ioError(err)
            }

            listenFD = fd
            isRunning = true

            acceptQueue.async { [weak self] in
                self?.acceptLoop(listenFD: fd)
            }
        }
    }

    func stop() {
        let fdToClose: Int32? = stateLock.withLock {
            guard isRunning else { return nil }
            isRunning = false
            let fd = listenFD
            listenFD = -1
            return fd
        }
        if let fd = fdToClose, fd >= 0 {
            Darwin.shutdown(fd, SHUT_RDWR)
            Darwin.close(fd)
        }
        _ = Darwin.unlink(socketPath)
    }

    private func acceptLoop(listenFD: Int32) {
        while true {
            let running = stateLock.withLock { isRunning && self.listenFD == listenFD }
            guard running else { break }

            var clientAddr = sockaddr_storage()
            var clientLen = socklen_t(MemoryLayout<sockaddr_storage>.size)
            let clientFD = withUnsafeMutablePointer(to: &clientAddr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                    Darwin.accept(listenFD, sockPtr, &clientLen)
                }
            }
            if clientFD < 0 {
                if errno == EINTR { continue }
                let stillRunning = stateLock.withLock { isRunning }
                if !stillRunning { break }
                Thread.sleep(forTimeInterval: 0.05)
                continue
            }

            clientQueue.async { [weak self] in
                self?.handleClient(fd: clientFD)
            }
        }
    }

    private func handleClient(fd: Int32) {
        CLIUnixSocketIO.configureSocket(fd, timeoutSeconds: CLISchema.defaultRequestTimeoutSeconds)

        // Verify peer UID matches current user UID
        guard let creds = CLIUnixSocketIO.peerCredentials(for: fd),
              creds.uid == geteuid()
        else {
            let denied = CLIRPCResponse(
                ok: false,
                exitCode: .permissionDenied,
                error: CLIErrorPayload(
                    code: .permissionDenied,
                    message: "Local CLI socket rejected connection from unauthorized user."
                )
            )
            if let data = try? CLIJSONCoding.makeEncoder().encode(denied) {
                try? CLIUnixSocketIO.writeLine(data, to: fd)
            }
            Darwin.close(fd)
            return
        }

        let requestLine: Data
        do {
            requestLine = try CLIUnixSocketIO.readLine(from: fd)
        } catch {
            Darwin.close(fd)
            return
        }

        let request: CLIRPCRequest
        do {
            request = try CLIJSONCoding.makeDecoder().decode(CLIRPCRequest.self, from: requestLine)
        } catch {
            let badReq = CLIRPCResponse(
                ok: false,
                exitCode: .invalidArguments,
                error: CLIErrorPayload(code: .invalidArguments, message: "Malformed CLI request payload.")
            )
            if let data = try? CLIJSONCoding.makeEncoder().encode(badReq) {
                try? CLIUnixSocketIO.writeLine(data, to: fd)
            }
            Darwin.close(fd)
            return
        }

        // Override caller PID with kernel-verified LOCAL_PEERPID when available
        let verifiedCaller = CLICallerContext(
            clientVersion: request.caller.clientVersion,
            protocolVersion: request.caller.protocolVersion,
            pid: creds.pid ?? request.caller.pid,
            workstreamId: request.caller.workstreamId,
            projectDir: request.caller.projectDir,
            worktreeDir: request.caller.worktreeDir,
            tmuxSession: request.caller.tmuxSession,
            workingDirectory: request.caller.workingDirectory
        )
        let verifiedRequest = CLIRPCRequest(
            method: request.method,
            caller: verifiedCaller,
            projectFilter: request.projectFilter,
            target: request.target,
            includeOrphans: request.includeOrphans,
            orphansOnly: request.orphansOnly,
            ifIdle: request.ifIdle,
            keepWorktree: request.keepWorktree,
            dryRun: request.dryRun,
            expectRevision: request.expectRevision,
            allowUntracked: request.allowUntracked,
            requestId: request.requestId,
            messageText: request.messageText,
            pauseMode: request.pauseMode,
            reason: request.reason,
            sampleMs: request.sampleMs,
            sinceSequence: request.sinceSequence
        )

        if verifiedRequest.method == .watch {
            Task { [weak self] in
                defer { Darwin.close(fd) }
                await self?.streamWatch(request: verifiedRequest, to: fd)
            }
            return
        }

        Task { [weak self] in
            defer { Darwin.close(fd) }
            guard let self else { return }
            // The browser must fail closed if LOCAL_PEERPID is unavailable. The
            // legacy caller context above can contain a self-reported PID.
            let response = await controller.handle(verifiedRequest, peerPID: creds.pid)
            if let encoded = try? CLIJSONCoding.makeEncoder().encode(response) {
                try? CLIUnixSocketIO.writeLine(encoded, to: fd)
            }
        }
    }

    private func streamWatch(request: CLIRPCRequest, to fd: Int32) async {
        // Check read permissions before streaming
        let scope = CLIWatchScope(request: request, allowedProjectIDs: controller.policy.allowedProjectIDs)
        func canStream() -> Bool {
            stateLock.withLock { isRunning }
                && controller.policy.evaluateRead(caller: request.caller) == .allowed
                && scope.allowedProjectIDs == controller.policy.allowedProjectIDs
        }
        guard canStream() else { return }

        let encoder = CLIJSONCoding.makeEncoder()
        let hub = controller.watchHub

        // If client reconnected with sinceSequence, replay missed events or emit resync_required
        if let since = request.sinceSequence, since > 0 {
            let (needsResync, missed) = await hub.events(since: since, scope: scope)
            if needsResync {
                let seq = await hub.nextSequence()
                let resyncEvent = CLIWatchEvent(
                    sequence: seq,
                    type: "resync_required",
                    reason: "missed_events_buffer_exceeded"
                )
                guard canStream(), writeEvent(resyncEvent, encoder: encoder, to: fd) else { return }
            } else {
                for ev in missed {
                    guard canStream(), writeEvent(ev, encoder: encoder, to: fd) else { return }
                }
            }
        }

        let initial = await controller.buildWorkstreamListSnapshot(
            caller: request.caller,
            projectFilter: request.projectFilter,
            includeOrphans: true,
            sampleMs: scope.sampleMs
        )
        guard case let .success(first) = initial, canStream() else { return }

        let snapEvent = await hub.record(scope: scope) { sequence in
            CLIWatchEvent(sequence: sequence, type: "snapshot", snapshot: first)
        }
        guard canStream(), writeEvent(snapEvent, encoder: encoder, to: fd) else { return }
        var previousSnapshot = first
        let sleepNs = UInt64(watchPollIntervalSeconds * 1_000_000_000)

        while true {
            do {
                try await Task.sleep(nanoseconds: sleepNs)
            } catch {
                return
            }
            guard canStream(), !Self.watchDisconnected(fd) else { break }

            let nextResult = await controller.buildWorkstreamListSnapshot(
                caller: request.caller,
                projectFilter: request.projectFilter,
                includeOrphans: true,
                sampleMs: 0,
                watchPoll: true
            )
            guard case let .success(currentSnapshot) = nextResult else {
                if case let .failure(error) = nextResult, error.code == .permissionDenied { return }
                continue
            }
            guard canStream() else { return }

            let diffs = computeDiffEvents(previous: previousSnapshot, current: currentSnapshot)
            for diff in diffs {
                let event = await hub.record(scope: scope) { sequence in
                    CLIWatchEvent(
                        sequence: sequence,
                        type: diff.type,
                        workstreamId: diff.workstreamId,
                        sessionId: diff.sessionId,
                        workstream: diff.workstream,
                        orphanSession: diff.orphanSession,
                        reason: diff.reason
                    )
                }
                guard canStream(), writeEvent(event, encoder: encoder, to: fd) else { return }
            }
            previousSnapshot = currentSnapshot
        }
    }

    /// A quiet watch may never have a diff to write. Stop polling when its peer is gone.
    static func watchDisconnected(_ fd: Int32) -> Bool {
        // Darwin requires an interest mask to surface hangups. Observing the write
        // direction also accepts clients that only half-close their request side.
        var socket = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
        return Darwin.poll(&socket, 1, 0) > 0 && socket.revents & Int16(POLLHUP | POLLERR | POLLNVAL) != 0
    }

    private struct DiffDescriptor {
        let type: String
        let workstreamId: String?
        let sessionId: String?
        let workstream: CLIWorkstreamReport?
        let orphanSession: CLIOrphanSessionReport?
        let reason: String?
    }

    private func computeDiffEvents(
        previous: CLIWorkstreamListData,
        current: CLIWorkstreamListData
    ) -> [DiffDescriptor] {
        var diffs: [DiffDescriptor] = []

        let prevWS = Dictionary(uniqueKeysWithValues: previous.workstreams.map { ($0.identity.workstreamId, $0) })
        let currWS = Dictionary(uniqueKeysWithValues: current.workstreams.map { ($0.identity.workstreamId, $0) })

        for (id, ws) in currWS {
            guard let old = prevWS[id] else {
                diffs.append(DiffDescriptor(type: "workstream_added", workstreamId: id, sessionId: nil, workstream: ws, orphanSession: nil, reason: nil))
                continue
            }
            if old.activity.pause != ws.activity.pause {
                diffs.append(DiffDescriptor(type: "pause_changed", workstreamId: id, sessionId: nil, workstream: ws, orphanSession: nil, reason: ws.activity.pause.state.rawValue))
            } else if old.activity.observedState != ws.activity.observedState
                || old.closeEvaluation.decision != ws.closeEvaluation.decision
                || old.closeEvaluation.revision != ws.closeEvaluation.revision
            {
                diffs.append(DiffDescriptor(type: "workstream_changed", workstreamId: id, sessionId: nil, workstream: ws, orphanSession: nil, reason: nil))
            }
        }

        for id in prevWS.keys where currWS[id] == nil {
            diffs.append(DiffDescriptor(type: "workstream_removed", workstreamId: id, sessionId: nil, workstream: nil, orphanSession: nil, reason: nil))
        }

        let prevOrphans = Dictionary(uniqueKeysWithValues: previous.orphanSessions.map { ($0.sessionId, $0) })
        let currOrphans = Dictionary(uniqueKeysWithValues: current.orphanSessions.map { ($0.sessionId, $0) })

        for (sid, orphan) in currOrphans {
            if let old = prevOrphans[sid] {
                if old.closeEvaluation.decision != orphan.closeEvaluation.decision
                    || old.closeEvaluation.revision != orphan.closeEvaluation.revision
                {
                    diffs.append(DiffDescriptor(type: "orphan_session_changed", workstreamId: nil, sessionId: sid, workstream: nil, orphanSession: orphan, reason: nil))
                }
            } else {
                diffs.append(DiffDescriptor(type: "orphan_session_added", workstreamId: nil, sessionId: sid, workstream: nil, orphanSession: orphan, reason: nil))
            }
        }

        for sid in prevOrphans.keys where currOrphans[sid] == nil {
            diffs.append(DiffDescriptor(type: "orphan_session_removed", workstreamId: nil, sessionId: sid, workstream: nil, orphanSession: nil, reason: nil))
        }

        return diffs
    }

    private func writeEvent(_ event: CLIWatchEvent, encoder: JSONEncoder, to fd: Int32) -> Bool {
        guard let data = try? encoder.encode(event) else { return false }
        do {
            try CLIUnixSocketIO.writeLine(data, to: fd)
            return true
        } catch {
            return false
        }
    }
}
