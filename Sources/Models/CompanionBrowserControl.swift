// ABOUTME: Binds a server-issued phone identity and single-use frame to a verified Agent Browser.
// ABOUTME: Consent and the final dispatch check share the Mac UI's actor. Nothing is persisted.

import Combine
import CryptoKit
import Foundation

struct BrowserControlAuthorization: Equatable {
    private let credential: Data
    private let generation: UUID

    init(token: String, generation: UUID) {
        credential = Data(SHA256.hash(data: Data(token.utf8)))
        self.generation = generation
    }
}

@MainActor
final class CompanionBrowserControl: ObservableObject {
    typealias Machine = CompanionBrowserHandoff<AgentBrowserInput.Kind>
    typealias Instant = ContinuousClock.Instant
    typealias Authorization = BrowserControlAuthorization
    typealias Prepare = @Sendable (
        AgentBrowserTarget, AgentBrowserCapture.Proof, AgentBrowserInput.Operation
    ) async throws -> AgentBrowserInput.Prepared

    struct Notice: Equatable, Identifiable {
        let request: Machine.Request
        let port: Int
        let expiresAt: Instant
        let remaining: Int?

        var id: UUID {
            request.id
        }

        var workstreamID: UUID {
            request.session.browser.workstreamID
        }

        var code: String {
            String(id.uuidString.prefix(6))
        }

        var owner: Machine.Owner {
            remaining == nil ? .agent : .user
        }
    }

    struct Binding {
        let phase: String
        let frameID: UUID?
        var usableMilliseconds: Int?
    }

    struct Status: Codable {
        let phase: String
        let owner: String
        var clientID: UUID?
        var command: Machine.Command?
        var code: String?
        var remaining: Int?
        var seconds: Int?
        var reason: String?
    }

    enum Rejection: String, Error {
        case staleFrame, changed, busy, revoked, unsafe, failed, staleCommand
    }

    private struct Receipt {
        let id = UUID()
        let proof: AgentBrowserCapture.Proof
        let command: Machine.Command
        let deadline: Instant
    }

    private final class Record {
        let target: AgentBrowserTarget
        let document: AgentBrowserHistory.Entry
        let session: Machine.Session
        let authorization: Authorization
        let started: Instant
        var receipt: Receipt?
        var request: Machine.Request?
        var lastSeen: Instant
        var inputSince: Instant?
        var processing = false

        init(
            target: AgentBrowserTarget, document: AgentBrowserHistory.Entry,
            session: Machine.Session, authorization: Authorization, now: Instant
        ) {
            self.target = target
            self.document = document
            self.session = session
            self.authorization = authorization
            started = now
            lastSeen = now
        }

        var id: UUID {
            target.source.workstreamID
        }
    }

    private struct Outcome {
        let client: UUID
        let authorization: Authorization
        let reason: String
        let until: Instant
    }

    @Published private(set) var notices: [UUID: Notice] = [:]
    private var records: [UUID: Record] = [:]
    private var outcomes: [UUID: Outcome] = [:]
    private var monitor: Task<Void, Never>?
    private let machine: Machine
    private let now: () -> Instant
    private let source: CompanionBrowserPreview.Source
    private let resolve: CompanionBrowserPreview.Resolve
    private let prepare: Prepare
    private let authorization: () -> Authorization?
    private let automaticMonitoring: Bool
    private var preparingInput = false
    private let contactLifetime: Duration = .seconds(12)

    init(
        limits: Machine.Limits = .init(), now: @escaping () -> Instant = { .now },
        automaticMonitoring: Bool = true, authorization: @escaping () -> Authorization?,
        resolve: @escaping CompanionBrowserPreview.Resolve = { try $0.resolve() },
        prepare: @escaping Prepare = AgentBrowserInput.prepare, source: @escaping CompanionBrowserPreview.Source
    ) {
        machine = Machine(limits: limits, now: now)
        self.now = now
        self.source = source
        self.resolve = resolve
        self.prepare = prepare
        self.authorization = authorization
        self.automaticMonitoring = automaticMonitoring
    }

    /// The receipt only names evidence. Issuing it never creates a client or transfers control.
    func bind(
        _ frame: CompanionBrowserPreview.VerifiedFrame, started: Instant,
        client: UUID?, auth: Authorization
    ) -> Binding? {
        let target = frame.target
        let id = target.source.workstreamID
        guard authorization() == auth, started <= now(), now() < started + .seconds(15) else { return nil }
        guard let proof = frame.proof,
              frame.frame.workstreamId == id.uuidString.lowercased(),
              frame.frame.port == target.client.previewPort,
              AgentBrowserSource.localPort(proof.entry.url) == target.client.previewPort,
              target.destination == AgentBrowserTarget.destinationID(proof.entry.url),
              (try? source(id)) == target.source
        else {
            previewFailed(.changed, in: id, started: started, auth: auth)
            return nil
        }

        if let existing = records[id], started < existing.started { return nil }
        if let previous = records[id], previous.target != target || previous.document != proof.entry ||
            previous.authorization != auth
        {
            end(previous, reason: "changed")
        }
        let record: Record
        if let existing = records[id] {
            record = existing
        } else {
            guard client == nil else { return Binding(phase: "agent", frameID: nil) }
            let state = machine.beginSession(
                for: .init(workstreamID: id, browserID: target.source.surfaceID),
                allowedOperations: [.scrollUp, .scrollDown, .tap]
            )
            record = Record(
                target: target, document: proof.entry, session: state.session, authorization: auth, now: now()
            )
            records[id] = record
            startMonitoring()
        }
        guard let state = try? current(record, auth: auth) else { return nil }
        let phase = phaseName(state)
        guard !record.processing, record.request?.clientID == client, phase != "pending",
              record.inputSince.map({ started >= $0 }) ?? true
        else {
            return Binding(phase: phase, frameID: nil)
        }
        let receipt = Receipt(
            proof: proof, command: state.nextCommand, deadline: min(started + .seconds(15), state.commandExpiresAt)
        )
        record.receipt = receipt
        record.lastSeen = now()
        let duration = now().duration(to: receipt.deadline).components
        let milliseconds = Int(duration.seconds * 1000 + duration.attoseconds / 1_000_000_000_000_000)
        return Binding(phase: phase, frameID: receipt.id, usableMilliseconds: max(0, milliseconds))
    }

    /// A preview can observe a tab switch before the watchdog does. Only revoke
    /// the session that existed when the capture started, never a newer one.
    func previewFailed(_ reason: BrowserPreviewError, in id: UUID, started: Instant, auth: Authorization) {
        guard let record = records[id], record.started <= started, record.authorization == auth else { return }
        switch reason {
        case .workstreamMissing, .notInstalled, .notOpen, .embeddedOnly, .ambiguous,
             .unverified, .outsidePreview, .loading, .changed:
            end(record, reason: "changed")
        case .busy, .timedOut, .captureFailed, .tooLarge:
            break
        }
    }

    /// An explicit request is the only way to mint a phone identity. The caller
    /// cannot choose that identity or supply an approval, target or operation list.
    func request(_ id: UUID, frameID: UUID, auth: Authorization) async throws -> Status {
        guard let record = records[id] else { throw Rejection.staleFrame }
        let state = try current(record, auth: auth)
        guard record.request == nil, !record.processing else { throw Rejection.busy }
        let receipt = try takeReceipt(frameID, from: record, state: state)
        record.processing = true
        defer { record.processing = false }
        try await verify(record, auth: auth)
        guard now() < receipt.deadline else { throw Rejection.staleFrame }
        let client = UUID()
        let pending = try machine.handle(.requestControl, from: client, command: receipt.command, in: record.session)
        guard case let .pending(request, _) = pending.phase else { throw Rejection.failed }
        record.request = request
        record.lastSeen = now()
        publish(record, pending)
        var response = describe(record, pending)
        response.clientID = client
        return response
    }

    /// Called only by the native consent view with its captured request.
    func decide(_ decision: Machine.MacDecision, notice: Notice) async throws {
        guard let record = records[notice.workstreamID], record.request == notice.request else {
            throw Rejection.revoked
        }
        if decision == .approve { try await verify(record, auth: record.authorization) }
        let state = try machine.decide(decision, for: notice.request)
        record.receipt = nil
        if state.owner == .agent {
            end(record, reason: decision == .deny ? "denied" : "reclaimed")
        } else {
            publish(record, state)
        }
    }

    func status(_ id: UUID, client: UUID?, auth: Authorization) throws -> Status {
        guard authorization() == auth else { throw Rejection.revoked }
        if let record = records[id], let state = try? current(record, auth: auth) {
            if let client, client == record.request?.clientID {
                record.lastSeen = now()
                return describe(record, state)
            }
            if client == nil { return describe(record, state, observer: true) }
            // A previous phone must never mistake another phone's new grant
            // for a return to the agent.
            if record.request != nil { throw Rejection.revoked }
        }
        var status = Status(phase: "agent", owner: "agent")
        if let client {
            guard let outcome = outcomes[id], outcome.client == client, outcome.authorization == auth,
                  now() < outcome.until
            else { throw Rejection.revoked }
            status.reason = outcome.reason
        }
        return status
    }

    func handBack(_ id: UUID, client: UUID, command: Machine.Command, auth: Authorization) throws -> Status {
        guard let record = records[id], record.request?.clientID == client else { throw Rejection.revoked }
        _ = try current(record, auth: auth)
        _ = try machine.handle(.handBack, from: client, command: command, in: record.session)
        end(record, reason: "returned")
        return Status(phase: "agent", owner: "agent", reason: "returned")
    }

    func perform(
        _ operation: AgentBrowserInput.Operation, in id: UUID, frameID: UUID, client: UUID, auth: Authorization
    ) async throws -> Status {
        guard let record = records[id], record.request?.clientID == client else { throw Rejection.revoked }
        let state = try current(record, auth: auth)
        guard state.owner == .user else { throw Rejection.revoked }
        guard !preparingInput, !record.processing else { throw Rejection.busy }
        let receipt = try takeReceipt(frameID, from: record, state: state)
        preparingInput = true
        record.processing = true
        defer {
            preparingInput = false
            record.processing = false
        }
        try await verify(record, auth: auth)
        let send: AgentBrowserInput.Prepared
        do {
            send = try await prepare(record.target, receipt.proof, operation)
        } catch AgentBrowserInput.Failure.unsafe {
            throw Rejection.unsafe
        } catch AgentBrowserInput.Failure.changed {
            throw Rejection.staleFrame
        } catch AgentBrowserInput.Failure.documentChanged, BrowserPreviewError.outsidePreview {
            end(record, reason: "changed")
            throw Rejection.changed
        } catch {
            end(record, reason: "failed")
            throw Rejection.failed
        }

        // Re-resolve after all asynchronous CDP work. Nothing may suspend between
        // consuming the exact command and enqueueing the single pinned gesture.
        try await verify(record, auth: auth)
        let acknowledged = try await withCheckedThrowingContinuation { (reply: CheckedContinuation<Bool, Error>) in
            do {
                try Task.checkCancellation()
                _ = try current(record, auth: auth)
                guard (try? source(id)) == record.target.source else {
                    end(record, reason: "changed")
                    throw Rejection.changed
                }
                guard now() < receipt.deadline else { throw Rejection.staleFrame }
                let next = try machine.handle(
                    .operation(operation.kind), from: client, command: receipt.command, in: record.session
                )
                send { reply.resume(returning: $0) }
                if next.owner == .agent { end(record, reason: "limit") } else { publish(record, next) }
            } catch {
                reply.resume(throwing: error)
            }
        }
        guard acknowledged else {
            end(record, reason: "failed")
            throw Rejection.failed
        }
        record.inputSince = now()
        return try status(id, client: client, auth: auth)
    }

    func owner(in workstreamID: UUID) -> Machine.Owner {
        guard let notice = notices[workstreamID], let record = records[workstreamID],
              now() < notice.expiresAt, now() < record.lastSeen + contactLifetime else { return .agent }
        return notice.owner
    }

    func blocksInput(workstreamID: UUID, surfaceID: UUID) -> Bool {
        notices[workstreamID]?.request.session.browser.browserID == surfaceID && owner(in: workstreamID) == .user
    }

    func invalidate(workstreamID: UUID, surfaceID: UUID? = nil) {
        guard let record = records[workstreamID],
              surfaceID == nil || surfaceID == record.target.source.surfaceID else { return }
        end(record, reason: "changed")
    }

    func invalidateAll() {
        for record in Array(records.values) {
            end(record, reason: "revoked")
        }
        outcomes.removeAll()
    }

    private func takeReceipt(_ id: UUID, from record: Record, state: Machine.Snapshot) throws -> Receipt {
        guard let receipt = record.receipt, receipt.id == id, receipt.command == state.nextCommand,
              now() < receipt.deadline else { throw Rejection.staleFrame }
        record.receipt = nil
        return receipt
    }

    private func current(_ record: Record, auth: Authorization) throws -> Machine.Snapshot {
        guard records[record.id] === record else { throw Rejection.revoked }
        guard authorization() == record.authorization else {
            end(record, reason: "revoked")
            throw Rejection.revoked
        }
        guard auth == record.authorization else { throw Rejection.revoked }
        let state = try machine.snapshot(for: record.session)
        if record.request != nil {
            if case .agent = state.phase {
                end(record, reason: "expired")
                throw Rejection.revoked
            }
            guard now() < record.lastSeen + contactLifetime else {
                end(record, reason: "disconnected")
                throw Rejection.revoked
            }
        }
        return state
    }

    private func verify(_ record: Record, auth: Authorization) async throws {
        let target = record.target
        let resolved = await Self.resolveTarget(target.source, using: resolve)
        try Task.checkCancellation()
        _ = try current(record, auth: auth)
        guard resolved == target, (try? source(record.id)) == target.source else {
            end(record, reason: "changed")
            throw Rejection.changed
        }
    }

    private nonisolated static func resolveTarget(
        _ source: AgentBrowserSource, using resolve: CompanionBrowserPreview.Resolve
    ) async -> AgentBrowserTarget? {
        try? resolve(source)
    }

    private func publish(_ record: Record, _ state: Machine.Snapshot) {
        guard let request = record.request, let deadline = state.phase.expiresAt else { return }
        var remaining: Int?
        if case let .user(_, count, _) = state.phase {
            record.inputSince = now()
            remaining = count
        }
        notices[record.id] = Notice(
            request: request, port: record.target.client.previewPort, expiresAt: deadline, remaining: remaining
        )
    }

    private func phaseName(_ state: Machine.Snapshot) -> String {
        switch state.phase {
        case .agent: "agent"
        case .pending: "pending"
        case .user: "user"
        }
    }

    private func describe(_ record: Record, _ state: Machine.Snapshot, observer: Bool = false) -> Status {
        var result = Status(phase: phaseName(state), owner: state.owner == .user ? "user" : "agent")
        if !observer, let notice = notices[record.id] {
            result.code = notice.code
            result.command = state.nextCommand
            result.remaining = notice.remaining
            result.seconds = max(0, Int(now().duration(to: notice.expiresAt).components.seconds))
        }
        return result
    }

    private func end(_ record: Record, reason: String) {
        guard records[record.id] === record else { return }
        machine.invalidate(record.session)
        records.removeValue(forKey: record.id)
        if let request = record.request {
            outcomes[record.id] = Outcome(
                client: request.clientID, authorization: record.authorization, reason: reason, until: now() + .seconds(30)
            )
            notices.removeValue(forKey: record.id)
        }
    }

    private func startMonitoring() {
        guard automaticMonitoring, monitor == nil else { return }
        monitor = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
                guard let self else { return }
                await sweep()
                if records.isEmpty, outcomes.isEmpty {
                    monitor = nil
                    return
                }
            }
        }
    }

    func sweep() async {
        outcomes = outcomes.filter { $0.value.until > now() }
        for record in Array(records.values) {
            if record.request != nil {
                try? await verify(record, auth: record.authorization)
            } else if now() >= record.lastSeen + .seconds(30) {
                end(record, reason: "expired")
            }
        }
    }
}
