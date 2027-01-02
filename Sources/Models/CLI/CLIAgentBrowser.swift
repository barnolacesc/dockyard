// ABOUTME: Binds a local CLI peer to one live workstream and opens its Agent Browser without selecting it.
// ABOUTME: Only the browser key and original tab number may leave the verified local target.

import Darwin
import Foundation

struct AgentBrowserPeer: Equatable {
    enum Origin: Equatable {
        case terminal(UUID)
        case pane(LiveAgentSession)
    }

    let startedAt: Date
    let origin: Origin

    /// A client can change its environment or cwd. Walk up from the kernel peer
    /// to Dockyard's own child or a verified pane on the dedicated tmux server.
    static func identify(pid: pid_t, tmux: String?, socket: String) async -> Self? {
        guard pid > 1, let startedAt = RunStateStore.processStartDate(pid: pid) else { return nil }
        let processes = TerminalAgentDetector.listAllProcesses()
        let parents = Dictionary(
            processes.map { ($0.kp_proc.p_pid, $0.kp_eproc.e_ppid) }, uniquingKeysWith: { _, _ in 0 }
        )
        guard let origin = resolveOrigin(
            pid: pid, appPID: getpid(), parents: parents, marker: { TerminalAgentDetector.commandInfo(pid: $0)?.surfaceID },
            isLogin: isLogin, sessions: {
                guard let tmux else { return [] }
                return Array(LiveAgentSession.discover(tmuxPath: tmux, socket: socket, timeout: 1).values)
            }
        ), RunStateStore.processStartDate(pid: pid) == startedAt else { return nil }
        return Self(startedAt: startedAt, origin: origin)
    }

    private static func isLogin(_ pid: pid_t) -> Bool {
        var path = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = path.withUnsafeMutableBytes { proc_pidpath(pid, $0.baseAddress, UInt32($0.count)) }
        return length > 0 && path.prefix(while: { $0 != 0 }).elementsEqual("/usr/bin/login".utf8)
    }

    static func resolveOrigin(
        pid: pid_t, appPID: pid_t, parents: [pid_t: pid_t], marker: (pid_t) -> UUID?,
        isLogin: (pid_t) -> Bool, sessions: () -> [LiveAgentSession]
    ) -> Origin? {
        var chain: [pid_t] = []
        var current = pid
        while current > 1, current != appPID, let parent = parents[current] {
            guard chain.count < 64, !chain.contains(current) else { return nil }
            chain.append(current)
            current = parent
        }
        if current == appPID {
            // Ghostty can launch the login shell through a root-owned login wrapper.
            guard let root = chain.last else { return nil }
            if isLogin(root) { chain.removeLast() }
            guard let shell = chain.last, let token = marker(shell) else { return nil }
            return .terminal(token)
        }
        let matches = sessions().filter { $0.panePID > 1 && chain.contains($0.panePID) }
        guard matches.count == 1, let session = matches.first else { return nil }
        return .pane(session)
    }

    struct Owner: Equatable {
        let projectID: UUID
        let workstreamID: UUID
        let directory: String
    }

    func owner(in projects: [Project], claimedID: String?, terminal: (UUID) -> UUID?) -> Owner? {
        let id: UUID
        switch origin {
        case let .terminal(marker):
            guard let verified = terminal(marker) else { return nil }
            id = verified
        case let .pane(session):
            id = session.workstreamID
        }
        if let claimedID, UUID(uuidString: claimedID) != id { return nil }
        var result: Owner?
        for project in projects {
            for workstream in project.workstreams where workstream.id == id {
                guard result == nil else { return nil }
                let directory = workstream.workingDirectory(projectDirectory: project.directory)
                if case let .pane(session) = origin {
                    guard session.projectDirectory == project.directory, session.workingDirectory == directory,
                          !session.projectDirectory.isEmpty, !session.workingDirectory.isEmpty else { return nil }
                }
                result = Owner(projectID: project.id, workstreamID: id, directory: directory)
            }
        }
        return result
    }
}

@MainActor
enum CLIAgentBrowser {
    nonisolated static var denied: CLIRPCResponse {
        failure(
            .permissionDenied,
            NSLocalizedString("Run this command inside an authorized Dockyard workstream with Full Control enabled.", comment: "Agent Browser CLI error")
        )
    }

    private nonisolated static func failure(_ code: CLIErrorCode, _ message: String) -> CLIRPCResponse {
        CLIRPCResponse(ok: false, exitCode: code.exitCode, error: CLIErrorPayload(code: code, message: message))
    }

    static func perform(
        timeout: Duration = .seconds(5),
        identify: @MainActor () async -> AgentBrowserPeer?,
        authorize: @MainActor (AgentBrowserPeer) -> AgentBrowserPeer.Owner?,
        phoneControls: @MainActor (UUID) -> Bool,
        surface: @MainActor (AgentBrowserPeer.Owner, Bool) throws -> (AgentBrowserSurface, created: Bool),
        resolve: @Sendable (AgentBrowserSource) throws -> AgentBrowserTarget = { try $0.resolve() }
    ) async -> CLIRPCResponse {
        let deadline = ContinuousClock.now + timeout
        guard let peer = await identify(), let owner = authorize(peer) else { return denied }
        let id = owner.workstreamID
        let phone = failure(
            .blocked,
            NSLocalizedString("The phone controls this Agent Browser. Wait for the user to hand it back.", comment: "Agent Browser CLI error")
        )
        let changed = failure(
            .stateChanged,
            NSLocalizedString("The Agent Browser or preview changed. Check the original tab and retry.", comment: "Agent Browser CLI error")
        )
        guard !phoneControls(id) else { return phone }

        do {
            // No suspension between authorization, checking existing tabs and publishing a new one.
            let (initial, created) = try surface(owner, true)
            guard initial.source.workstreamID == id else { return changed }
            while true {
                let target: AgentBrowserTarget?
                do {
                    target = try await inspect(initial.source, resolve: resolve)
                } catch BrowserPreviewError.loading {
                    target = nil
                } catch BrowserPreviewError.unverified where Date().timeIntervalSince(initial.createdAt) < 15 {
                    // A newly spawned client can precede both its PTY registry row and Chromium target.
                    target = nil
                }
                if let target {
                    guard target.source == initial.source, target.client.previewPort == initial.previewPort,
                          await identify() == peer,
                          try await inspect(initial.source, resolve: resolve) == target else { return changed }
                }
                guard authorize(peer) == owner else { return denied }
                guard !phoneControls(id) else { return phone }
                guard try surface(owner, false).0 == initial else { return changed }
                if let target, ContinuousClock.now < deadline {
                    return CLIRPCResponse(ok: true, exitCode: .ok, agentBrowser: CLIAgentBrowserData(
                        status: created ? .created : .reused, browserKey: target.browserKey, tabId: target.tabID
                    ))
                }
                guard ContinuousClock.now < deadline else {
                    return CLIRPCResponse(ok: true, exitCode: .ok, agentBrowser: CLIAgentBrowserData(
                        status: .starting, browserKey: nil, tabId: nil
                    ))
                }
                try await Task.sleep(for: .milliseconds(200))
            }
        } catch BrowserPreviewError.notInstalled {
            return failure(
                .unsupported,
                NSLocalizedString("Terminal Browser is unavailable. Check its installation in Dockyard Settings.", comment: "Agent Browser CLI error")
            )
        } catch BrowserPreviewError.ambiguous {
            return failure(
                .ambiguousTarget,
                NSLocalizedString("Keep just one Agent Browser open in this workstream and retry.", comment: "Agent Browser CLI error")
            )
        } catch BrowserPreviewError.outsidePreview {
            return failure(
                .blocked,
                NSLocalizedString("Return the original Agent Browser tab to this workstream’s local preview.", comment: "Agent Browser CLI error")
            )
        } catch {
            return changed
        }
    }

    private nonisolated static func inspect(
        _ source: AgentBrowserSource, resolve: @Sendable (AgentBrowserSource) throws -> AgentBrowserTarget
    ) async throws -> AgentBrowserTarget {
        try resolve(source)
    }
}
