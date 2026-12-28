// ABOUTME: Exercises browser handoff with synthetic sessions, clients, operations and time.
// ABOUTME: No Companion server, live browser, preferences or wall-clock waits are needed.

// swiftformat:options --throw-capturing assertRejected
@testable import Dockyard
import XCTest

@MainActor
final class CompanionBrowserHandoffTests: XCTestCase {
    private enum Input: Hashable {
        case tap, scroll, navigate
    }

    private typealias Handoff = CompanionBrowserHandoff<Input>

    private final class Clock {
        var now = ContinuousClock.now
    }

    private let clock = Clock()
    private let phone = UUID()
    private let browser = Handoff.Browser(workstreamID: UUID(), browserID: UUID())
    private let limits = Handoff.Limits(
        commandLifetime: .seconds(5), requestLifetime: .seconds(10),
        controlLifetime: .seconds(30), maximumOperations: 2
    )
    private lazy var handoff = Handoff(limits: limits, now: { [clock] in clock.now })

    func testAgentKeepsControlUntilMacApprovesAndReceivesTheSameSessionBack() throws {
        let initial = start()
        XCTAssertEqual(initial.owner, .agent)
        XCTAssertEqual(initial.phase, .agent)
        assertRejected(.invalidTransition, try send(.operation(.tap), initial))
        assertRejected(.invalidTransition, try send(.handBack, initial))

        let pending = try send(.requestControl, initial)
        XCTAssertEqual(pending.owner, .agent)
        XCTAssertTrue(handoff.agentHasControl(in: initial.session))
        XCTAssertEqual(pending.phase.expiresAt, clock.now + limits.requestLifetime)
        assertRejected(.invalidTransition, try send(.operation(.tap), pending))
        assertRejected(.invalidTransition, try send(.requestControl, pending))
        XCTAssertEqual(try handoff.snapshot(for: initial.session), pending)

        let request = try pendingRequest(in: pending)
        XCTAssertEqual(request.clientID, phone)
        clock.now += .seconds(2)
        let granted = try handoff.decide(.approve, for: request)
        XCTAssertEqual(granted.owner, .user)
        XCTAssertFalse(handoff.agentHasControl(in: initial.session))
        XCTAssertEqual(
            granted.phase, .user(request, remainingOperations: 2, expiresAt: clock.now + limits.controlLifetime)
        )
        assertRejected(.staleRequest, try handoff.decide(.approve, for: request))
        assertRejected(.invalidTransition, try send(.requestControl, granted))

        let afterTap = try send(.operation(.tap), granted)
        XCTAssertEqual(afterTap.owner, .user)
        let returned = try send(.handBack, afterTap)
        XCTAssertEqual(returned.phase, .agent)
        XCTAssertEqual(returned.session, initial.session)
        XCTAssertTrue(handoff.agentHasControl(in: initial.session))
        assertRejected(.staleCommand, try send(.handBack, afterTap))
        assertRejected(.invalidTransition, try send(.operation(.tap), returned))
    }

    func testCancelledOrDeniedRequestsCannotApproveOrReclaimALaterGrant() throws {
        let first = try send(.requestControl, start())
        let cancelled = try pendingRequest(in: first)
        let agent = try send(.handBack, first)
        XCTAssertEqual(agent.phase, .agent)
        let denied = try pendingRequest(in: send(.requestControl, agent))
        assertRejected(.staleRequest, try handoff.decide(.approve, for: cancelled))
        let deniedState = try handoff.decide(.deny, for: denied)
        XCTAssertEqual(deniedState.phase, .agent)

        let next = try pendingRequest(in: send(.requestControl, deniedState))
        assertRejected(.staleRequest, try handoff.decide(.approve, for: denied))
        assertRejected(.staleRequest, try handoff.decide(.deny, for: cancelled))
        let granted = try handoff.decide(.approve, for: next)
        assertRejected(.staleRequest, try handoff.decide(.reclaim, for: denied))
        assertRejected(.staleRequest, try handoff.decide(.deny, for: next))
        XCTAssertEqual(try handoff.snapshot(for: next.session), granted)
        XCTAssertEqual(try handoff.decide(.reclaim, for: next).phase, .agent)
        assertRejected(.staleCommand, try send(.operation(.tap), granted))
    }

    func testAnotherClientCannotCancelUseOrReturnControlEvenWithCurrentCommand() throws {
        let otherPhone = UUID()
        let pending = try send(.requestControl, start())
        assertRejected(.wrongClient, try send(.handBack, pending, from: otherPhone))
        assertRejected(.invalidTransition, try send(.requestControl, pending, from: otherPhone))
        let granted = try handoff.decide(.approve, for: pendingRequest(in: pending))
        assertRejected(.wrongClient, try send(.operation(.tap), granted, from: otherPhone))
        assertRejected(.wrongClient, try send(.handBack, granted, from: otherPhone))
        XCTAssertEqual(try handoff.snapshot(for: granted.session), granted)
        XCTAssertEqual(try send(.handBack, granted).owner, .agent)
    }

    func testReadOnlySessionCannotBeHandedOffAndGrantNeverExpandsOperations() throws {
        let readOnly = handoff.beginSession(for: browser)
        assertRejected(.operationNotAllowed, try send(.requestControl, readOnly))
        XCTAssertEqual(try handoff.snapshot(for: readOnly.session), readOnly)

        let granted = try grant(start())
        assertRejected(.operationNotAllowed, try send(.operation(.navigate), granted))
        XCTAssertEqual(try handoff.snapshot(for: granted.session), granted)
        let first = try send(.operation(.scroll), granted)
        XCTAssertEqual(first.owner, .user)
        let last = try send(.operation(.tap), first)
        XCTAssertEqual(last.phase, .agent)
        assertRejected(.invalidTransition, try send(.operation(.tap), last))
        XCTAssertEqual(try send(.requestControl, last).owner, .agent)
    }

    func testNonPositiveLimitsDisableControlEvenWhenTheBrowserAllowsInput() throws {
        let disabled: [Handoff.Limits] = [
            .init(commandLifetime: .zero), .init(requestLifetime: .seconds(-1)),
            .init(controlLifetime: .zero), .init(maximumOperations: 0),
        ]
        for policy in disabled {
            let store = Handoff(limits: policy, now: { [clock] in clock.now })
            let state = store.beginSession(for: browser, allowedOperations: [.tap])
            assertRejected(.operationNotAllowed, try store.handle(
                .requestControl, from: phone, command: state.nextCommand, in: state.session
            ))
            XCTAssertEqual(try store.snapshot(for: state.session), state)
        }
    }

    func testReplaysGapsAndPredictedCommandsDoNotAdvanceOrSpendTheBudget() throws {
        let initial = start()
        let pending = try send(.requestControl, initial)
        assertRejected(.staleCommand, try send(.requestControl, initial))
        let next = pending.nextCommand
        let predicted = Handoff.Command(sessionID: next.sessionID, sequence: next.sequence + 1, id: next.id)
        assertRejected(.outOfOrder, try handoff.handle(.handBack, from: phone, command: predicted, in: initial.session))

        let granted = try handoff.decide(.approve, for: pendingRequest(in: pending))
        XCTAssertEqual(granted.nextCommand.sequence, predicted.sequence)
        assertRejected(.staleCommand, try handoff.handle(
            .operation(.tap), from: phone, command: predicted, in: initial.session
        ))
        assertRejected(.staleCommand, try send(.handBack, pending))
        let afterTap = try send(.operation(.tap), granted)
        assertRejected(.staleCommand, try send(.operation(.tap), granted))
        assertRejected(.staleCommand, try send(.handBack, granted))
        XCTAssertEqual(try handoff.snapshot(for: initial.session), afterTap)
        XCTAssertEqual(try send(.operation(.scroll), afterTap).phase, .agent)
    }

    func testRegrantToSamePhoneRejectsInputAndHandBackFromPreviousGrant() throws {
        let previous = try grant(start())
        let returned = try send(.handBack, previous)
        let current = try grant(returned)
        XCTAssertEqual(previous.session, current.session)
        assertRejected(.staleCommand, try send(.operation(.tap), previous))
        assertRejected(.staleCommand, try send(.handBack, previous))
        XCTAssertEqual(try handoff.snapshot(for: current.session), current)
    }

    func testOldCommandsExpireWhileIdleAndDoNotExtendARequest() throws {
        let initial = start()
        clock.now = initial.commandExpiresAt
        assertRejected(.staleCommand, try send(.requestControl, initial))
        let fresh = try handoff.snapshot(for: initial.session)
        XCTAssertEqual(fresh.phase, .agent)
        XCTAssertNotEqual(fresh.nextCommand, initial.nextCommand)
        let pending = try send(.requestControl, fresh)
        let request = try pendingRequest(in: pending)
        clock.now = pending.commandExpiresAt
        let refreshed = try handoff.snapshot(for: initial.session)
        XCTAssertEqual(refreshed.phase, pending.phase)
        XCTAssertNotEqual(refreshed.nextCommand, pending.nextCommand)
        clock.now = try XCTUnwrap(pending.phase.expiresAt)
        assertRejected(.staleRequest, try handoff.decide(.approve, for: request))
        XCTAssertEqual(try handoff.snapshot(for: initial.session).phase, .agent)
    }

    func testMacCanConfirmAfterPhoneCommandExpiresAndAgentResumesWithoutPolling() throws {
        let pending = try send(.requestControl, start())
        let request = try pendingRequest(in: pending)
        clock.now = try XCTUnwrap(pending.phase.expiresAt) - .nanoseconds(1)
        let granted = try handoff.decide(.approve, for: request)
        XCTAssertFalse(handoff.agentHasControl(in: granted.session))
        clock.now = try XCTUnwrap(granted.phase.expiresAt)
        XCTAssertTrue(handoff.agentHasControl(in: granted.session))
        assertRejected(.staleCommand, try send(.handBack, granted))
    }

    func testOperationsAndCommandRefreshDoNotSlideTheControlDeadline() throws {
        let granted = try grant(start())
        let deadline = try XCTUnwrap(granted.phase.expiresAt)
        clock.now = granted.commandExpiresAt
        assertRejected(.staleCommand, try send(.operation(.tap), granted))
        clock.now = deadline - .nanoseconds(1)
        let refreshed = try handoff.snapshot(for: granted.session)
        XCTAssertEqual(refreshed.phase, granted.phase)
        let beforeExpiry = try send(.operation(.scroll), refreshed)
        XCTAssertEqual(beforeExpiry.phase.expiresAt, deadline)
        XCTAssertEqual(beforeExpiry.commandExpiresAt, deadline)
        clock.now = deadline
        assertRejected(.staleCommand, try send(.operation(.tap), beforeExpiry))
        XCTAssertEqual(try handoff.snapshot(for: granted.session).phase, .agent)
    }

    func testReplacingTheSameTabInvalidatesPendingDecisionsAndActiveCommands() throws {
        let first = try send(.requestControl, start())
        let request = try pendingRequest(in: first)
        let second = start()
        XCTAssertNotEqual(first.session.id, second.session.id)
        assertRejected(.inactiveSession, try handoff.decide(.approve, for: request))
        let granted = try grant(second)
        let replacement = handoff.beginSession(for: browser)
        XCTAssertEqual(replacement.phase, .agent)
        XCTAssertFalse(handoff.agentHasControl(in: granted.session))
        assertRejected(.inactiveSession, try send(.handBack, granted))
        assertRejected(.inactiveSession, try handoff.handle(
            .operation(.tap), from: phone, command: granted.nextCommand, in: replacement.session
        ))
        handoff.invalidate(granted.session)
        XCTAssertEqual(try handoff.snapshot(for: replacement.session), replacement)
        handoff.invalidate(replacement.session)
        XCTAssertFalse(handoff.agentHasControl(in: replacement.session))
        assertRejected(.inactiveSession, try handoff.snapshot(for: replacement.session))
        assertRejected(.inactiveSession, try send(.requestControl, replacement))
    }

    func testBrowserAndWorkstreamBothScopeOwnership() throws {
        let original = try grant(start())
        let otherTab = start(.init(workstreamID: browser.workstreamID, browserID: UUID()))
        let otherStream = start(.init(workstreamID: UUID(), browserID: browser.browserID))
        for independent in [otherTab, otherStream] {
            XCTAssertEqual(independent.owner, .agent)
            assertRejected(.inactiveSession, try handoff.handle(
                .requestControl, from: phone, command: independent.nextCommand, in: original.session
            ))
        }
        XCTAssertEqual(try handoff.snapshot(for: original.session), original)
        handoff.invalidate(original.session)
        XCTAssertEqual(try handoff.snapshot(for: otherTab.session), otherTab)
        XCTAssertEqual(try handoff.snapshot(for: otherStream.session), otherStream)
    }

    private func start(_ target: Handoff.Browser? = nil) -> Handoff.Snapshot {
        handoff.beginSession(for: target ?? browser, allowedOperations: [.tap, .scroll])
    }

    private func send(
        _ action: Handoff.PhoneAction, _ state: Handoff.Snapshot, from client: UUID? = nil
    ) throws -> Handoff.Snapshot {
        try handoff.handle(action, from: client ?? phone, command: state.nextCommand, in: state.session)
    }

    private func pendingRequest(in state: Handoff.Snapshot) throws -> Handoff.Request {
        guard case let .pending(request, _) = state.phase else {
            XCTFail("Expected a pending request")
            throw Handoff.Rejection.invalidTransition
        }
        return request
    }

    private func grant(_ state: Handoff.Snapshot) throws -> Handoff.Snapshot {
        let pending = try send(.requestControl, state)
        return try handoff.decide(.approve, for: pendingRequest(in: pending))
    }

    private func assertRejected(
        _ reason: Handoff.Rejection, _ transition: @autoclosure () throws -> Handoff.Snapshot,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertThrowsError(try transition(), file: file, line: line) { error in
            XCTAssertEqual(error as? Handoff.Rejection, reason, file: file, line: line)
        }
    }
}
