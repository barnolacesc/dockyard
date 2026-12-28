// ABOUTME: Serializes control of each live Agent Browser between the agent and one paired client.
// ABOUTME: Tracks consent and command freshness in memory without executing browser operations.

import Foundation

/// The Mac bridge owns this store. Bind a new session whenever the underlying browser
/// or its permitted operations change. Only the bridge supplies the session and client
/// identity. A command echoed by the phone is never proof of either.
@MainActor
final class CompanionBrowserHandoff<Operation: Hashable & Sendable> {
    typealias Instant = ContinuousClock.Instant

    struct Browser: Hashable {
        let workstreamID: UUID
        let browserID: UUID
    }

    struct Session: Equatable {
        let browser: Browser
        let id: UUID
        let allowedOperations: Set<Operation>
    }

    struct Limits {
        var commandLifetime: Duration = .seconds(15)
        var requestLifetime: Duration = .seconds(30)
        var controlLifetime: Duration = .seconds(120)
        var maximumOperations = 20

        var allowsControl: Bool {
            commandLifetime > .zero && requestLifetime > .zero && controlLifetime > .zero && maximumOperations > 0
        }
    }

    /// The phone must echo the next single-use command from the Mac. The random ID
    /// prevents queuing a predicted future sequence before the Mac grants control.
    struct Command: Codable, Equatable {
        let sessionID: UUID
        let sequence: UInt64
        let id: UUID
    }

    struct Request: Equatable {
        let session: Session
        let clientID: UUID
        let id: UUID
    }

    enum Owner: Equatable {
        case agent, user
    }

    enum Phase: Equatable {
        case agent
        case pending(Request, expiresAt: Instant)
        case user(Request, remainingOperations: Int, expiresAt: Instant)

        var expiresAt: Instant? {
            switch self {
            case .agent: nil
            case let .pending(_, date), let .user(_, _, date): date
            }
        }
    }

    struct Snapshot: Equatable {
        let session: Session
        let phase: Phase
        let nextCommand: Command
        let commandExpiresAt: Instant

        var owner: Owner {
            if case .user = phase { return .user }
            return .agent
        }
    }

    enum PhoneAction {
        case requestControl
        case operation(Operation)
        case handBack
    }

    enum MacDecision {
        case approve, deny, reclaim
    }

    enum Rejection: Error, Equatable {
        case inactiveSession
        case staleCommand
        case outOfOrder
        case staleRequest
        case invalidTransition
        case wrongClient
        case operationNotAllowed
    }

    let limits: Limits
    private let now: () -> Instant
    private var sessions: [Browser: Snapshot] = [:]

    init(limits: Limits = Limits(), now: @escaping () -> Instant = { .now }) {
        self.limits = limits
        self.now = now
    }

    /// Start only on a trusted lifecycle event. Even a reused tab gets a fresh ID.
    /// A read-only browser has no operations to hand off.
    func beginSession(for browser: Browser, allowedOperations: Set<Operation> = []) -> Snapshot {
        let session = Session(browser: browser, id: UUID(), allowedOperations: allowedOperations)
        return save(session, phase: .agent, sequence: 1, at: now())
    }

    func invalidate(_ session: Session) {
        guard sessions[session.browser]?.session == session else { return }
        sessions.removeValue(forKey: session.browser)
    }

    /// Expiry is enforced on every access, even if a UI timer did not run during sleep.
    func snapshot(for session: Session) throws(Rejection) -> Snapshot {
        try current(session, at: now())
    }

    /// Check at dispatch time. A closed or replaced session has no valid owner.
    func agentHasControl(in session: Session) -> Bool {
        (try? snapshot(for: session).owner) == .agent
    }

    /// The bridge checks its usual permissions, then consumes an operation and
    /// dispatches it in the same actor turn. Failed dispatches also spend the slot.
    @discardableResult
    func handle(
        _ action: PhoneAction, from clientID: UUID, command: Command, in session: Session
    ) throws(Rejection) -> Snapshot {
        guard command.sessionID == session.id else { throw .inactiveSession }
        let instant = now()
        let state = try current(session, at: instant)
        guard command.sequence <= state.nextCommand.sequence else { throw .outOfOrder }
        guard command == state.nextCommand else { throw .staleCommand }

        let next: Phase
        switch (state.phase, action) {
        case (.agent, .requestControl):
            guard !session.allowedOperations.isEmpty, limits.allowsControl else { throw .operationNotAllowed }
            let request = Request(session: session, clientID: clientID, id: UUID())
            next = .pending(request, expiresAt: instant + limits.requestLifetime)

        case let (.pending(request, _), .handBack), let (.user(request, _, _), .handBack):
            guard request.clientID == clientID else { throw .wrongClient }
            next = .agent

        case let (.user(request, remaining, deadline), .operation(operation)):
            guard request.clientID == clientID else { throw .wrongClient }
            guard session.allowedOperations.contains(operation) else { throw .operationNotAllowed }
            next = remaining == 1 ? .agent : .user(request, remainingOperations: remaining - 1, expiresAt: deadline)

        default:
            throw .invalidTransition
        }
        return save(session, phase: next, sequence: state.nextCommand.sequence + 1, at: instant)
    }

    /// Only a local Mac decision for the exact pending request can transfer control.
    /// Keep the request captured by the prompt, even if a later request replaces it.
    @discardableResult
    func decide(_ decision: MacDecision, for request: Request) throws(Rejection) -> Snapshot {
        let instant = now()
        let state = try current(request.session, at: instant)
        let next: Phase
        switch (state.phase, decision) {
        case (.pending(request, _), .approve):
            next = .user(
                request, remainingOperations: limits.maximumOperations, expiresAt: instant + limits.controlLifetime
            )
        case (.pending(request, _), .deny), (.user(request, _, _), .reclaim):
            next = .agent
        default:
            throw .staleRequest
        }
        return save(request.session, phase: next, sequence: state.nextCommand.sequence + 1, at: instant)
    }

    private func current(_ session: Session, at instant: Instant) throws(Rejection) -> Snapshot {
        guard let state = sessions[session.browser], state.session == session else { throw .inactiveSession }
        if let deadline = state.phase.expiresAt, instant >= deadline {
            return save(session, phase: .agent, sequence: state.nextCommand.sequence + 1, at: instant)
        }
        if !session.allowedOperations.isEmpty, limits.allowsControl, instant >= state.commandExpiresAt {
            return save(session, phase: state.phase, sequence: state.nextCommand.sequence + 1, at: instant)
        }
        return state
    }

    private func save(_ session: Session, phase: Phase, sequence: UInt64, at instant: Instant) -> Snapshot {
        let commandDeadline = instant + limits.commandLifetime
        let state = Snapshot(
            session: session,
            phase: phase,
            nextCommand: Command(sessionID: session.id, sequence: sequence, id: UUID()),
            commandExpiresAt: min(commandDeadline, phase.expiresAt ?? commandDeadline)
        )
        sessions[session.browser] = state
        return state
    }
}
