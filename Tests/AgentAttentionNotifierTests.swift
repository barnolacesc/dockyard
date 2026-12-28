// ABOUTME: Verifies desktop workstream notifications across trigger modes, suppression rules, fallback banners, Dock indicators, and terminal alerts.
// ABOUTME: Uses injected notification, banner, sound, Dock, and defaults stubs so tests never contact macOS Notification Center.

@testable import Dockyard
import UserNotifications
import XCTest

@MainActor
final class AgentAttentionNotifierTests: XCTestCase {
    private var defaultsSuiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        defaultsSuiteName = "dockyard.tests.notifications.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: defaultsSuiteName)!
        defaults.removePersistentDomain(forName: defaultsSuiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: defaultsSuiteName)
        defaults = nil
        defaultsSuiteName = nil
        super.tearDown()
    }

    private func makeNotifier(
        center: AgentNotificationCenterStub = AgentNotificationCenterStub(),
        banner: FloatingBannerPresenterStub = FloatingBannerPresenterStub(),
        projects: [Project],
        taskDescriptionProvider: @escaping (String) -> String? = { _ in nil },
        applicationIsActive: @escaping () -> Bool = { false },
        mainWindowIsVisible: @escaping () -> Bool = { true },
        onSound: @escaping () -> Void = {},
        onBounce: @escaping () -> Void = {},
        onDockBadge: @escaping (String?) -> Void = { _ in },
        nowProvider: @escaping () -> Date = { Date(timeIntervalSince1970: 1_800_000_000) },
        agentStateProvider: @escaping (UUID) -> AgentState? = { _ in nil },
        initialAuthorizationState: DesktopNotificationAuthorizationState = .authorized
    ) -> (AgentAttentionNotifier, AgentNotificationCenterStub, FloatingBannerPresenterStub) {
        let notifier = AgentAttentionNotifier(
            notificationCenter: center,
            bannerPresenter: banner,
            projectsProvider: { projects },
            taskDescriptionProvider: taskDescriptionProvider,
            applicationIsActive: applicationIsActive,
            mainWindowIsVisible: mainWindowIsVisible,
            defaults: defaults,
            playSound: onSound,
            requestUserAttention: onBounce,
            updateDockBadge: onDockBadge,
            nowProvider: nowProvider,
            agentStateProvider: agentStateProvider,
            inboxTurnProvider: { CompanionInboxTurn(state: agentStateProvider($0), snapshot: nil) },
            initialAuthorizationState: initialAuthorizationState
        )
        return (notifier, center, banner)
    }

    func testWaitingEventCreatesWorkstreamNotification() throws {
        let workstream = Workstream(name: "contrast-fix")
        let project = Project(name: "Dockyard", directory: "/tmp/dockyard", workstreams: [workstream])
        let (notifier, center, _) = makeNotifier(projects: [project])
        let event = AgentActivityEvent(
            workstreamID: workstream.id,
            kind: .waiting,
            occurredAt: Date(),
            previousState: .working
        )

        notifier.notifyIfNeeded(for: event)

        let request = try XCTUnwrap(center.requests.first)
        XCTAssertEqual(center.requests.count, 1)
        XCTAssertEqual(request.identifier, "agent-attention.\(event.id.uuidString.lowercased())")
        XCTAssertEqual(request.content.title, "Dockyard")
        XCTAssertEqual(request.content.subtitle, "contrast-fix")
        XCTAssertTrue(request.content.body.contains("contrast-fix"))
        XCTAssertEqual(request.content.threadIdentifier, workstream.id.uuidString.lowercased())
        XCTAssertEqual(
            AgentAttentionPayload(notificationUserInfo: request.content.userInfo),
            AgentAttentionPayload(workstreamID: workstream.id, eventID: event.id)
        )
    }

    func testCompletedFromWorkingCreatesNotificationInDefaultAllMode() throws {
        let workstream = Workstream(name: "notificacions")
        let project = Project(name: "Dockyard", directory: "/tmp/dockyard", workstreams: [workstream])
        let (notifier, center, _) = makeNotifier(projects: [project])
        let event = AgentActivityEvent(
            workstreamID: workstream.id,
            kind: .completed,
            occurredAt: Date(),
            previousState: .working
        )

        notifier.notifyIfNeeded(for: event)

        let request = try XCTUnwrap(center.requests.first)
        XCTAssertEqual(center.requests.count, 1)
        XCTAssertEqual(request.content.title, "Dockyard")
        XCTAssertTrue(request.content.body.contains("notificacions"))
        XCTAssertTrue(notifier.unreadCompletedWorkstreamIDs.contains(workstream.id))
    }

    func testWaitingOnlyModeSuppressesCompletedTurns() {
        defaults.set(DesktopNotificationMode.waitingOnly.rawValue, forKey: DesktopNotificationPreferences.modeKey)
        let workstream = Workstream(name: "workstream")
        let project = Project(name: "Project", directory: "/tmp/project", workstreams: [workstream])
        let (notifier, center, _) = makeNotifier(projects: [project])

        notifier.notifyIfNeeded(
            for: AgentActivityEvent(
                workstreamID: workstream.id,
                kind: .completed,
                occurredAt: Date(),
                previousState: .working
            )
        )
        XCTAssertTrue(center.requests.isEmpty)

        notifier.notifyIfNeeded(
            for: AgentActivityEvent(
                workstreamID: workstream.id,
                kind: .waiting,
                occurredAt: Date(),
                previousState: .working
            )
        )
        XCTAssertEqual(center.requests.count, 1)
    }

    func testOffModeSuppressesAllDesktopNotifications() {
        defaults.set(DesktopNotificationMode.off.rawValue, forKey: DesktopNotificationPreferences.modeKey)
        let workstream = Workstream(name: "workstream")
        let project = Project(name: "Project", directory: "/tmp/project", workstreams: [workstream])
        let (notifier, center, banner) = makeNotifier(projects: [project])

        notifier.notifyIfNeeded(
            for: AgentActivityEvent(workstreamID: workstream.id, kind: .waiting, occurredAt: Date(), previousState: .working)
        )
        notifier.notifyIfNeeded(
            for: AgentActivityEvent(workstreamID: workstream.id, kind: .completed, occurredAt: Date(), previousState: .working)
        )
        notifier.notifyTerminalBell(workstreamID: workstream.id)
        notifier.notifyTerminalNotification(workstreamID: workstream.id, title: "Test", body: "Done")

        XCTAssertTrue(center.requests.isEmpty)
        XCTAssertTrue(banner.presentedItems.isEmpty)
    }

    func testCompletedSuppressesNonWorkingDecayedAndUserCanceledTransitions() {
        let workstream = Workstream(name: "workstream")
        let project = Project(name: "Project", directory: "/tmp/project", workstreams: [workstream])
        let (notifier, center, _) = makeNotifier(projects: [project])

        // nil -> idle (not coming from working)
        notifier.notifyIfNeeded(
            for: AgentActivityEvent(workstreamID: workstream.id, kind: .completed, occurredAt: Date(), previousState: nil)
        )
        // decayed working -> idle (30-min timeout)
        notifier.notifyIfNeeded(
            for: AgentActivityEvent(workstreamID: workstream.id, kind: .completed, occurredAt: Date(), previousState: .working, isDecayed: true)
        )
        // user canceled turn
        notifier.notifyIfNeeded(
            for: AgentActivityEvent(
                workstreamID: workstream.id,
                kind: .completed,
                occurredAt: Date(),
                previousState: .working,
                reason: AgentStateReason.userCanceled
            )
        )
        // started & inactive
        notifier.notifyIfNeeded(
            for: AgentActivityEvent(workstreamID: workstream.id, kind: .started, occurredAt: Date())
        )
        notifier.notifyIfNeeded(
            for: AgentActivityEvent(workstreamID: workstream.id, kind: .inactive, occurredAt: Date())
        )

        XCTAssertTrue(center.requests.isEmpty)
    }

    func testIdlePromptShortlyAfterCompletedIsDeduplicated() {
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        let workstream = Workstream(name: "claude-ws")
        let project = Project(name: "Project", directory: "/tmp/project", workstreams: [workstream])
        let (notifier, center, _) = makeNotifier(projects: [project], nowProvider: { now })

        notifier.notifyIfNeeded(
            for: AgentActivityEvent(workstreamID: workstream.id, kind: .completed, occurredAt: now, previousState: .working)
        )
        XCTAssertEqual(center.requests.count, 1)

        // 60 seconds later Claude sends Notification(idle_prompt)
        now = now.addingTimeInterval(60)
        notifier.notifyIfNeeded(
            for: AgentActivityEvent(
                workstreamID: workstream.id,
                kind: .waiting,
                occurredAt: now,
                previousState: .idle,
                reason: AgentStateReason.idlePrompt
            )
        )
        XCTAssertEqual(center.requests.count, 1)
    }

    func testVisibleAgentSuppressesNotificationOnlyWhileAppAndMainWindowAreVisible() {
        let workstream = Workstream(name: "workstream")
        let project = Project(name: "Project", directory: "/tmp/project", workstreams: [workstream])
        let event = AgentActivityEvent(workstreamID: workstream.id, kind: .waiting, occurredAt: Date(), previousState: .working)

        // Active + visible main window + visible agent -> suppressed
        let (activeNotifier, activeCenter, _) = makeNotifier(
            projects: [project],
            applicationIsActive: { true },
            mainWindowIsVisible: { true }
        )
        activeNotifier.setAgentVisible(true, for: workstream.id)
        activeNotifier.notifyIfNeeded(for: event)
        XCTAssertTrue(activeCenter.requests.isEmpty)

        // Active + minimized main window + visible agent -> delivered!
        let (minimizedNotifier, minimizedCenter, _) = makeNotifier(
            projects: [project],
            applicationIsActive: { true },
            mainWindowIsVisible: { false }
        )
        minimizedNotifier.setAgentVisible(true, for: workstream.id)
        minimizedNotifier.notifyIfNeeded(for: event)
        XCTAssertEqual(minimizedCenter.requests.count, 1)

        // Background app + visible agent -> delivered!
        let (backgroundNotifier, backgroundCenter, _) = makeNotifier(
            projects: [project],
            applicationIsActive: { false },
            mainWindowIsVisible: { true }
        )
        backgroundNotifier.setAgentVisible(true, for: workstream.id)
        backgroundNotifier.notifyIfNeeded(for: event)
        XCTAssertEqual(backgroundCenter.requests.count, 1)
    }

    func testAutomaticDeliveryFallsBackToFloatingBannerWhenSystemRejectsRequest() async {
        let center = AgentNotificationCenterStub()
        center.nextError = NSError(
            domain: UNErrorDomain,
            code: UNError.Code.notificationsNotAllowed.rawValue,
            userInfo: [NSLocalizedDescriptionKey: "Notifications are not allowed for this application"]
        )
        var soundCount = 0
        let workstream = Workstream(name: "notificacions")
        let project = Project(name: "Dockyard", directory: "/tmp/dockyard", workstreams: [workstream])
        let (notifier, _, banner) = makeNotifier(
            center: center,
            projects: [project],
            onSound: { soundCount += 1 },
            initialAuthorizationState: .unknown
        )

        notifier.notifyIfNeeded(
            for: AgentActivityEvent(
                workstreamID: workstream.id,
                kind: .completed,
                occurredAt: Date(),
                previousState: .working
            )
        )

        await Task.yield()
        await Task.yield()

        XCTAssertEqual(banner.presentedItems.count, 1)
        XCTAssertEqual(banner.presentedItems.first?.workstreamID, workstream.id)
        XCTAssertEqual(banner.presentedItems.first?.kind, .completed)
        XCTAssertEqual(soundCount, 1)
        XCTAssertEqual(
            notifier.authorizationState,
            .unavailable("Notifications are not allowed for this application")
        )
    }

    func testAutomaticDeliveryUsesFloatingBannerImmediatelyWhenSystemBlocked() {
        var soundCount = 0
        let workstream = Workstream(name: "notificacions")
        let project = Project(name: "Dockyard", directory: "/tmp/dockyard", workstreams: [workstream])
        let (notifier, center, banner) = makeNotifier(
            projects: [project],
            onSound: { soundCount += 1 },
            initialAuthorizationState: .unavailable("Notifications are not allowed for this application")
        )

        notifier.notifyIfNeeded(
            for: AgentActivityEvent(
                workstreamID: workstream.id,
                kind: .completed,
                occurredAt: Date(),
                previousState: .working
            )
        )

        XCTAssertTrue(center.requests.isEmpty)
        XCTAssertEqual(banner.presentedItems.count, 1)
        XCTAssertEqual(soundCount, 1)
    }

    func testSystemOnlyDeliveryDoesNotFallBackToFloatingBannerOnError() async {
        defaults.set(DesktopNotificationDelivery.systemOnly.rawValue, forKey: DesktopNotificationPreferences.deliveryKey)
        let center = AgentNotificationCenterStub()
        center.nextError = NSError(
            domain: UNErrorDomain,
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Notifications are not allowed for this application"]
        )
        let workstream = Workstream(name: "notificacions")
        let project = Project(name: "Dockyard", directory: "/tmp/dockyard", workstreams: [workstream])
        let (notifier, _, banner) = makeNotifier(center: center, projects: [project], initialAuthorizationState: .unknown)

        notifier.notifyIfNeeded(
            for: AgentActivityEvent(workstreamID: workstream.id, kind: .waiting, occurredAt: Date(), previousState: .working)
        )

        await Task.yield()
        await Task.yield()

        XCTAssertTrue(banner.presentedItems.isEmpty)
    }

    func testFloatingBannerModeAlwaysUsesFloatingBannerAndRespectsSoundToggle() {
        defaults.set(DesktopNotificationDelivery.floatingBanner.rawValue, forKey: DesktopNotificationPreferences.deliveryKey)
        defaults.set(false, forKey: DesktopNotificationPreferences.soundKey)

        var soundCount = 0
        let workstream = Workstream(name: "workstream")
        let project = Project(name: "Dockyard", directory: "/tmp/dockyard", workstreams: [workstream])
        let (notifier, center, banner) = makeNotifier(
            projects: [project],
            onSound: { soundCount += 1 },
            initialAuthorizationState: .authorized
        )

        notifier.notifyIfNeeded(
            for: AgentActivityEvent(workstreamID: workstream.id, kind: .waiting, occurredAt: Date(), previousState: .working)
        )

        XCTAssertTrue(center.requests.isEmpty)
        XCTAssertEqual(banner.presentedItems.count, 1)
        XCTAssertEqual(soundCount, 0)
    }

    func testDockBadgeAndBounceTrackActionableWorkstreamsAndClearOnFocus() {
        var latestBadge: String?
        var bounceCount = 0
        var isActive = false

        let ws1 = Workstream(name: "ws-one")
        let ws2 = Workstream(name: "ws-two")
        let project = Project(name: "Dockyard", directory: "/tmp/dockyard", workstreams: [ws1, ws2])
        let (notifier, center, banner) = makeNotifier(
            projects: [project],
            applicationIsActive: { isActive },
            onBounce: { bounceCount += 1 },
            onDockBadge: { latestBadge = $0 }
        )

        notifier.notifyIfNeeded(
            for: AgentActivityEvent(workstreamID: ws1.id, kind: .completed, occurredAt: Date(), previousState: .working)
        )
        XCTAssertEqual(latestBadge, "1")
        XCTAssertEqual(bounceCount, 1)

        notifier.notifyIfNeeded(
            for: AgentActivityEvent(workstreamID: ws2.id, kind: .waiting, occurredAt: Date(), previousState: .working)
        )
        XCTAssertEqual(latestBadge, "2")
        XCTAssertEqual(bounceCount, 2)

        // Focus ws1 while app becomes active -> clears ws1 unread completion & delivered notifications.
        isActive = true
        notifier.setAgentVisible(true, for: ws1.id)
        XCTAssertEqual(latestBadge, "1")
        XCTAssertFalse(center.removedIdentifiers.isEmpty)
        XCTAssertTrue(banner.dismissedWorkstreamIDs.contains(ws1.id))
    }

    func testTerminalNotificationAndBellAttachWorkstreamPayloadAndDeduplicateHooks() throws {
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        let workstream = Workstream(name: "opencode-ws")
        let project = Project(name: "Dockyard", directory: "/tmp/dockyard", workstreams: [workstream])
        let (notifier, center, _) = makeNotifier(projects: [project], nowProvider: { now })

        // Direct terminal OSC notification when no recent hook fired -> delivers with payload!
        notifier.notifyTerminalNotification(workstreamID: workstream.id, title: "OpenCode", body: "Task complete")
        let request = try XCTUnwrap(center.requests.first)
        XCTAssertEqual(request.content.title, "OpenCode")
        XCTAssertEqual(request.content.body, "Task complete")
        XCTAssertEqual(
            AgentAttentionPayload(notificationUserInfo: request.content.userInfo)?.workstreamID,
            workstream.id
        )

        // Hook notification fires -> subsequent bell within 5s is deduplicated.
        notifier.notifyIfNeeded(
            for: AgentActivityEvent(workstreamID: workstream.id, kind: .completed, occurredAt: now, previousState: .working)
        )
        XCTAssertEqual(center.requests.count, 2)

        now = now.addingTimeInterval(2)
        notifier.notifyTerminalBell(workstreamID: workstream.id)
        XCTAssertEqual(center.requests.count, 2)

        // After 5s window passes -> bell delivers with workstream payload.
        now = now.addingTimeInterval(10)
        notifier.notifyTerminalBell(workstreamID: workstream.id)
        XCTAssertEqual(center.requests.count, 3)
        XCTAssertEqual(
            AgentAttentionPayload(notificationUserInfo: center.requests[2].content.userInfo)?.workstreamID,
            workstream.id
        )
    }

    func testTestNotificationDeliversEvenWhenAppIsActive() {
        let project = Project(name: "Dockyard", directory: "/tmp/dockyard", workstreams: [])
        let (notifier, _, banner) = makeNotifier(
            projects: [project],
            applicationIsActive: { true },
            initialAuthorizationState: .unavailable("Notifications are not allowed for this application")
        )

        var callbackResult: DesktopNotificationDeliveryResult?
        notifier.sendTestNotification { result in
            callbackResult = result
        }

        XCTAssertEqual(banner.presentedItems.count, 1)
        XCTAssertEqual(banner.presentedItems.first?.kind, .test)
        XCTAssertEqual(
            callbackResult,
            .deliveredViaFloatingBanner(fallbackReason: "Notifications are not allowed for this application")
        )
        XCTAssertEqual(notifier.lastTestResult, callbackResult)
    }

    func testPayloadRejectsMalformedOrUnrelatedNotifications() {
        XCTAssertNil(AgentAttentionPayload(notificationUserInfo: [:]))
        XCTAssertNil(AgentAttentionPayload(notificationUserInfo: ["kind": "other"]))
        XCTAssertNil(AgentAttentionPayload(notificationUserInfo: [
            "kind": AgentAttentionPayload.kind,
            "workstreamID": "invalid",
            "eventID": UUID().uuidString,
        ]))
    }

    func testPerWorkstreamMuteSuppressesNotificationsPersistsAndExcludesDockBadge() {
        var latestBadge: String?
        let mutedWS = Workstream(name: "muted-ws")
        let activeWS = Workstream(name: "active-ws")
        let project = Project(name: "Dockyard", directory: "/tmp/dockyard", workstreams: [mutedWS, activeWS])
        let (notifier, center, banner) = makeNotifier(
            projects: [project],
            onDockBadge: { latestBadge = $0 },
            agentStateProvider: { id in id == mutedWS.id ? .waiting : nil }
        )

        notifier.setMuted(true, for: mutedWS.id)
        XCTAssertTrue(notifier.isMuted(workstreamID: mutedWS.id))
        XCTAssertTrue(banner.dismissedWorkstreamIDs.contains(mutedWS.id))

        notifier.notifyIfNeeded(
            for: AgentActivityEvent(workstreamID: mutedWS.id, kind: .waiting, occurredAt: Date(), previousState: .working)
        )
        notifier.notifyIfNeeded(
            for: AgentActivityEvent(workstreamID: mutedWS.id, kind: .completed, occurredAt: Date(), previousState: .working)
        )
        notifier.notifyTerminalBell(workstreamID: mutedWS.id)
        notifier.notifyTerminalNotification(workstreamID: mutedWS.id, title: "Title", body: "Body")

        XCTAssertTrue(center.requests.isEmpty)
        XCTAssertNil(latestBadge)

        // Unmuted sibling still notifies and updates the Dock badge.
        notifier.notifyIfNeeded(
            for: AgentActivityEvent(workstreamID: activeWS.id, kind: .completed, occurredAt: Date(), previousState: .working)
        )
        XCTAssertEqual(center.requests.count, 1)
        XCTAssertEqual(latestBadge, "1")

        // Mute state persists via UserDefaults across notifier instances.
        let (reloaded, _, _) = makeNotifier(projects: [project])
        XCTAssertTrue(reloaded.isMuted(workstreamID: mutedWS.id))
        reloaded.toggleMuted(for: mutedWS.id)
        XCTAssertFalse(reloaded.isMuted(workstreamID: mutedWS.id))
    }

    func testMarkAllCompletedReadClearsUnreadCompletionsAndPreservesWaitingBadge() {
        var latestBadge: String?
        let waitingWS = Workstream(name: "waiting-ws")
        let finishedWS = Workstream(name: "finished-ws")
        let project = Project(name: "Dockyard", directory: "/tmp/dockyard", workstreams: [waitingWS, finishedWS])
        let (notifier, center, banner) = makeNotifier(
            projects: [project],
            onDockBadge: { latestBadge = $0 },
            agentStateProvider: { id in id == waitingWS.id ? .waiting : .idle }
        )

        notifier.notifyIfNeeded(
            for: AgentActivityEvent(workstreamID: waitingWS.id, kind: .waiting, occurredAt: Date(), previousState: .working)
        )
        notifier.notifyIfNeeded(
            for: AgentActivityEvent(workstreamID: finishedWS.id, kind: .completed, occurredAt: Date(), previousState: .working)
        )
        XCTAssertEqual(notifier.unreadCompletedWorkstreamIDs, [finishedWS.id])
        XCTAssertEqual(latestBadge, "2")

        notifier.markAllCompletedRead()

        XCTAssertTrue(notifier.unreadCompletedWorkstreamIDs.isEmpty)
        XCTAssertTrue(banner.dismissedWorkstreamIDs.contains(finishedWS.id))
        XCTAssertFalse(center.removedIdentifiers.isEmpty)
        XCTAssertEqual(latestBadge, "1")
    }

    func testNextActionableWorkstreamPrioritizesWaitingThenUnreadCompletedAndCycles() {
        let idleWS = Workstream(name: "idle")
        let finishedWS = Workstream(name: "finished")
        let waitingA = Workstream(name: "waiting-a")
        let waitingB = Workstream(name: "waiting-b")
        let project = Project(name: "Dockyard", directory: "/tmp/dockyard", workstreams: [idleWS, finishedWS, waitingA, waitingB])
        let (notifier, _, _) = makeNotifier(projects: [project])

        notifier.notifyIfNeeded(
            for: AgentActivityEvent(workstreamID: finishedWS.id, kind: .completed, occurredAt: Date(), previousState: .working)
        )

        let states: [UUID: AgentState] = [
            idleWS.id: .idle,
            finishedWS.id: .idle,
            waitingA.id: .waiting,
            waitingB.id: .waiting,
        ]

        // From no selection -> first waiting workstream
        XCTAssertEqual(
            notifier.nextActionableWorkstreamID(in: [project], currentWorkstreamID: nil, agentStates: states),
            waitingA.id
        )
        // From waitingA -> waitingB -> finishedWS -> wraps to waitingA
        XCTAssertEqual(
            notifier.nextActionableWorkstreamID(in: [project], currentWorkstreamID: waitingA.id, agentStates: states),
            waitingB.id
        )
        XCTAssertEqual(
            notifier.nextActionableWorkstreamID(in: [project], currentWorkstreamID: waitingB.id, agentStates: states),
            finishedWS.id
        )
        XCTAssertEqual(
            notifier.nextActionableWorkstreamID(in: [project], currentWorkstreamID: finishedWS.id, agentStates: states),
            waitingA.id
        )

        // When nothing is waiting or unread -> nil
        notifier.markAllCompletedRead()
        XCTAssertNil(
            notifier.nextActionableWorkstreamID(in: [project], currentWorkstreamID: nil, agentStates: [:])
        )
    }

    func testMobileAlertsAreIndependentOfDesktopAndDoNotIncludeTaskOrTerminalText() {
        let ws = Workstream(name: "push-ws", worktreePath: "/tmp/example")
        let project = Project(name: "Dockyard", directory: "/tmp/project", workstreams: [ws])
        let center = AgentNotificationCenterStub()
        var pushed: [(String, String, DesktopNotificationKind)] = []
        var now = Date()
        let notifier = AgentAttentionNotifier(
            notificationCenter: center,
            bannerPresenter: FloatingBannerPresenterStub(),
            projectsProvider: { [project] },
            taskDescriptionProvider: { _ in "private task description" },
            applicationIsActive: { false },
            defaults: defaults,
            playSound: {},
            requestUserAttention: {},
            updateDockBadge: { _ in },
            nowProvider: { now },
            sendMobilePush: { title, body, id, kind in
                XCTAssertEqual(id, ws.id)
                pushed.append((title, body, kind))
            },
            initialAuthorizationState: .authorized
        )
        defaults.set(DesktopNotificationMode.off.rawValue, forKey: DesktopNotificationPreferences.modeKey)
        let approval = AgentActivityEvent(workstreamID: ws.id, kind: .waiting, occurredAt: now, reason: AgentStateReason.permissionPrompt)
        notifier.notifyIfNeeded(for: approval)
        notifier.notifyIfNeeded(for: approval)
        notifier.notifyIfNeeded(for: .init(workstreamID: ws.id, kind: .completed, occurredAt: now, previousState: .working))
        now = now.addingTimeInterval(180)
        notifier.notifyIfNeeded(for: .init(workstreamID: ws.id, kind: .waiting, occurredAt: now, reason: AgentStateReason.idlePrompt))
        notifier.notifyIfNeeded(for: .init(workstreamID: ws.id, kind: .waiting, occurredAt: now, reason: AgentStateReason.authSuccess))
        notifier.notifyIfNeeded(for: .init(workstreamID: ws.id, kind: .completed, occurredAt: now, previousState: .working, reason: AgentStateReason.error, isDecayed: true))
        notifier.notifyIfNeeded(for: .init(workstreamID: ws.id, kind: .completed, occurredAt: now, previousState: .working, reason: AgentStateReason.error))
        notifier.notifyIfNeeded(for: .init(workstreamID: ws.id, kind: .completed, occurredAt: now, previousState: .working, reason: AgentStateReason.userCanceled))
        XCTAssertTrue(center.requests.isEmpty)
        XCTAssertTrue(notifier.unreadCompletedWorkstreamIDs.isEmpty)
        XCTAssertEqual(pushed.map(\.2), [.waiting, .error])

        defaults.set(DesktopNotificationMode.all.rawValue, forKey: DesktopNotificationPreferences.modeKey)
        now = now.addingTimeInterval(10)
        notifier.notifyTerminalNotification(workstreamID: ws.id, title: "private title", body: "private terminal output")
        notifier.notifyIfNeeded(for: .init(workstreamID: ws.id, kind: .completed, occurredAt: now, previousState: .working))
        XCTAssertEqual(pushed.map(\.2), [.waiting, .error])
        notifier.notifyIfNeeded(for: .init(workstreamID: ws.id, kind: .completed, occurredAt: now, previousState: .waiting, reason: AgentStateReason.error))
        XCTAssertEqual(pushed.map(\.2), [.waiting, .error, .error])
        XCTAssertEqual(center.requests.first?.content.body, "private terminal output")
        XCTAssertEqual(center.requests.count, 2, "Desktop terminal and completion alerts still follow Mac preferences")
        for (title, body, _) in pushed {
            XCTAssertEqual(title, project.name)
            XCTAssertTrue(body.contains(ws.name))
            XCTAssertFalse(body.contains("private"))
        }
    }

    func testMobilePushFiresWhenBackgroundedOrWhenMacIsIdleEvenIfAgentFocused() {
        var idleSeconds: TimeInterval = 5
        var isActive = true
        var pushed: [(title: String, workstreamID: UUID?, kind: DesktopNotificationKind)] = []

        let ws = Workstream(name: "push-ws")
        let project = Project(name: "Dockyard", directory: "/tmp/dockyard", workstreams: [ws])
        let notifier = AgentAttentionNotifier(
            notificationCenter: AgentNotificationCenterStub(),
            bannerPresenter: FloatingBannerPresenterStub(),
            projectsProvider: { [project] },
            applicationIsActive: { isActive },
            mainWindowIsVisible: { true },
            defaults: defaults,
            playSound: {},
            requestUserAttention: {},
            updateDockBadge: { _ in },
            inboxTurnProvider: { _ in CompanionInboxTurn(state: .waiting, snapshot: nil) },
            macIdleSecondsProvider: { idleSeconds },
            sendMobilePush: { title, _, workstreamID, kind in
                pushed.append((title, workstreamID, kind))
            },
            initialAuthorizationState: .authorized
        )

        notifier.setAgentVisible(true, for: ws.id)

        // Actively sitting at Mac watching this agent (idle 5s < 45s) -> NO mobile push
        notifier.notifyIfNeeded(
            for: AgentActivityEvent(workstreamID: ws.id, kind: .waiting, occurredAt: Date(), previousState: .working)
        )
        XCTAssertTrue(pushed.isEmpty)

        // Stepped away from desk (idle 60s >= 45s) while Dockyard stayed frontmost -> YES mobile push!
        idleSeconds = 60
        notifier.notifyIfNeeded(
            for: AgentActivityEvent(workstreamID: ws.id, kind: .waiting, occurredAt: Date(), previousState: .working, reason: AgentStateReason.elicitationDialog)
        )
        XCTAssertEqual(pushed.count, 1)
        XCTAssertEqual(pushed.first?.workstreamID, ws.id)
        XCTAssertEqual(pushed.first?.kind, .waiting)

        // Muted workstream suppresses mobile push even when backgrounded
        isActive = false
        notifier.setMuted(true, for: ws.id)
        notifier.notifyIfNeeded(
            for: AgentActivityEvent(workstreamID: ws.id, kind: .waiting, occurredAt: Date(), previousState: .working)
        )
        XCTAssertEqual(pushed.count, 1)
    }
}

@MainActor
private final class AgentNotificationCenterStub: AgentNotificationRequestAdding {
    private(set) var requests: [UNNotificationRequest] = []
    private(set) var removedIdentifiers: [String] = []
    var nextError: Error?

    func add(
        _ request: UNNotificationRequest,
        withCompletionHandler completionHandler: (@Sendable (Error?) -> Void)?
    ) {
        requests.append(request)
        completionHandler?(nextError)
    }

    func removeDeliveredNotifications(withIdentifiers identifiers: [String]) {
        removedIdentifiers.append(contentsOf: identifiers)
    }
}

@MainActor
private final class FloatingBannerPresenterStub: DesktopNotificationBannerPresenting {
    private(set) var presentedItems: [DesktopNotificationBannerItem] = []
    private(set) var dismissedWorkstreamIDs: [UUID] = []

    func present(_ item: DesktopNotificationBannerItem, onActivate _: @escaping @MainActor () -> Void) {
        presentedItems.append(item)
    }

    func dismiss(workstreamID: UUID) {
        dismissedWorkstreamIDs.append(workstreamID)
    }
}
