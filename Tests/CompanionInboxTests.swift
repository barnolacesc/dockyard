// ABOUTME: Exercises the authenticated inbox handler without starting a server.
// ABOUTME: All storage, workstreams, delivery sinks and agent hooks are isolated.

@testable import Dockyard
import FlyingFox
import UserNotifications
import XCTest

@MainActor
final class CompanionInboxTests: XCTestCase {
    private let first = Workstream(name: "same name")
    private let second = Workstream(name: "same name")
    private var suite: String!
    private var defaults: UserDefaults!
    private var turn = CompanionInboxTurn(state: .waiting, snapshot: nil)

    override func setUp() {
        super.setUp()
        suite = "dockyard.tests.inbox.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    private func notifier() -> AgentAttentionNotifier {
        let project = Project(name: "Project", directory: "/test", workstreams: [first, second])
        let sink = SilentInboxSink()
        return AgentAttentionNotifier(
            notificationCenter: sink, bannerPresenter: sink,
            projectsProvider: { [project] }, taskDescriptionProvider: { _ in nil },
            applicationIsActive: { true }, mainWindowIsVisible: { true },
            defaults: defaults, playSound: { XCTFail("Unexpected sound") },
            requestUserAttention: { XCTFail("Unexpected bounce") }, updateDockBadge: { _ in },
            agentStateProvider: { _ in nil },
            inboxTurnProvider: { [unowned self] id in
                id == first.id ? turn : CompanionInboxTurn(state: .idle, snapshot: nil)
            },
            macIdleSecondsProvider: { 0 },
            sendMobilePush: { _, _, _, _ in XCTFail("Unexpected push") }
        )
    }

    private func put(
        _ body: String, on notifier: AgentAttentionNotifier, id: String? = nil,
        token: String = "fixture"
    ) async -> HTTPResponse {
        let request = HTTPRequest(
            method: .PUT, version: .http11, path: "/api/workstreams/\(id ?? first.id.uuidString)/inbox",
            query: [], headers: [.authorization: "Bearer \(token)", .contentType: "application/json"],
            body: Data(body.utf8)
        )
        return await CompanionServer.handleWorkstreamInbox(request: request, notifier: notifier, tokenProvider: { "fixture" })
    }

    func testUnauthenticatedInvalidAndMissingTargetsHaveNoSideEffects() async {
        let mac = notifier()
        let mute = #"{"muted":true}"#
        let denied = await put(mute, on: mac, token: "wrong")
        XCTAssertEqual(denied.statusCode, .unauthorized)
        let invalid = await put(mute, on: mac, id: "invalid")
        XCTAssertEqual(invalid.statusCode, .badRequest)
        let unknown = await put(mute, on: mac, id: UUID().uuidString)
        XCTAssertEqual(unknown.statusCode, .notFound)
        for body in ["{}", "[]", #"{"unread":false}"#, #"{"muted":1}"#, #"{"muted":true,"unread":false}"#,
                     #"{"unread":false,"turn":""}"#, String(repeating: " ", count: 512) + mute]
        {
            let response = await put(body, on: mac)
            XCTAssertEqual(response.statusCode, .badRequest, body)
        }
        XCTAssertTrue(mac.mutedWorkstreamIDs.isEmpty)
        XCTAssertTrue(mac.inboxItem(for: first.id).unread)
        XCTAssertTrue(mac.unreadCompletedWorkstreamIDs.isEmpty)
    }

    func testRotatingPairingTokenBeforeTheChangeRejectsAnOldCookie() async {
        let mac = notifier()
        let request = HTTPRequest(
            method: .PUT, version: .http11, path: "/api/workstreams/\(first.id)/inbox",
            query: [], headers: [.cookie: "dockyard_token=before", .contentType: "application/json"],
            body: Data(#"{"muted":true}"#.utf8)
        )
        var token = "before"
        let response = await CompanionServer.handleWorkstreamInbox(request: request, notifier: mac) {
            defer { token = "after" }
            return token
        }
        XCTAssertEqual(response.statusCode, .unauthorized)
        XCTAssertTrue(mac.mutedWorkstreamIDs.isEmpty)
    }

    func testPhoneChangesSurviveReloadAndMacFocusAcknowledgesOnlyThatTask() async throws {
        let mac = notifier()
        let receipt = #"{"unread":false,"turn":"waiting"}"#
        let response = await put(receipt, on: mac)
        XCTAssertEqual(response.statusCode, .ok)
        let data = try await response.bodyData
        let received = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(received["unread"] as? Bool, false)
        XCTAssertEqual(received["muted"] as? Bool, false)
        XCTAssertFalse(notifier().inboxItem(for: first.id).unread)
        _ = await put(#"{"unread":true,"turn":"waiting"}"#, on: mac)
        for _ in 0 ..< 2 {
            _ = await put(#"{"muted":true}"#, on: mac)
        }
        XCTAssertEqual(DesktopNotificationPreferences.mutedWorkstreamIDs(in: defaults), [first.id])
        let restored = notifier()
        XCTAssertTrue(restored.inboxItem(for: first.id).unread)
        XCTAssertTrue(restored.isMuted(workstreamID: first.id))
        XCTAssertFalse(restored.inboxItem(for: second.id).unread)
        XCTAssertFalse(restored.isMuted(workstreamID: second.id))
        XCTAssertTrue(restored.unreadCompletedWorkstreamIDs.isEmpty)
        restored.setAgentVisible(true, for: first.id)
        restored.toggleMuted(for: first.id)
        let latest = notifier().inboxItem(for: first.id)
        XCTAssertFalse(latest.unread)
        XCTAssertFalse(latest.muted)
    }

    func testStaleReadCannotAcknowledgeANewQuestionOrAnError() async {
        let mac = notifier()
        let oldTurn = turn.key
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        turn = CompanionInboxTurn(state: .waiting, snapshot: .init(state: .waiting, updatedAt: now, pid: 1))
        let conflict = await put(#"{"unread":false,"turn":"\#(oldTurn)"}"#, on: mac)
        XCTAssertEqual(conflict.statusCode, .conflict)
        XCTAssertTrue(mac.inboxItem(for: first.id).unread)
        mac.clearWorkstreamNotifications(for: first.id)
        XCTAssertFalse(notifier().inboxItem(for: first.id).unread)
        turn = CompanionInboxTurn(state: .waiting, snapshot: .init(state: .waiting, updatedAt: now.addingTimeInterval(0.1), pid: 1))
        XCTAssertTrue(notifier().inboxItem(for: first.id).unread)
        turn = CompanionInboxTurn(state: .idle, snapshot: .init(state: .idle, updatedAt: now, pid: 1, reason: AgentStateReason.error))
        let failed = mac.inboxItem(for: first.id)
        XCTAssertTrue(failed.failed)
        XCTAssertTrue(failed.unread)
        mac.clearWorkstreamNotifications(for: first.id)
        XCTAssertFalse(notifier().inboxItem(for: first.id).unread)
    }

    func testReadControlsAndMacMarkAllAgreeWithoutCreatingNotifications() async {
        let id = second.id.uuidString
        let mac = notifier()
        _ = await put(#"{"unread":true,"turn":"idle"}"#, on: mac, id: id)
        XCTAssertEqual(notifier().unreadCompletedWorkstreamIDs, [second.id])
        _ = await put(#"{"unread":false,"turn":"idle"}"#, on: mac, id: id)
        XCTAssertTrue(notifier().unreadCompletedWorkstreamIDs.isEmpty)
        _ = await put(#"{"unread":true,"turn":"idle"}"#, on: mac, id: id)
        mac.markAllCompletedRead()
        XCTAssertFalse(notifier().inboxItem(for: second.id).unread)
        XCTAssertTrue(notifier().inboxItem(for: first.id).unread)
    }

    func testMutedCompletionKeepsItsFlagButStaysOutOfMacBadgesUntilUnmuted() {
        let mac = notifier()
        let id = second.id
        _ = mac.updateInbox(.unread(true, turn: "idle"), for: id)
        mac.setMuted(true, for: id)
        let restored = notifier()
        XCTAssertTrue(restored.inboxItem(for: id).unread)
        XCTAssertTrue(restored.unreadCompletedWorkstreamIDs.isEmpty)
        restored.setMuted(false, for: id)
        XCTAssertEqual(restored.unreadCompletedWorkstreamIDs, [id])
        // A restart while a new turn is running has no .started event.
        restored.syncWaitingStates([id: .working])
        XCTAssertTrue(notifier().unreadCompletedWorkstreamIDs.isEmpty)
        XCTAssertFalse(notifier().inboxItem(for: id).unread)
    }
}

@MainActor
private final class SilentInboxSink: AgentNotificationRequestAdding, DesktopNotificationBannerPresenting {
    func add(_: UNNotificationRequest, withCompletionHandler _: (@Sendable (Error?) -> Void)?) {
        XCTFail("Unexpected system notification")
    }

    func present(_: DesktopNotificationBannerItem, onActivate _: @escaping @MainActor () -> Void) {
        XCTFail("Unexpected floating banner")
    }

    func dismiss(workstreamID _: UUID) {}
}
