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
        mainWindowIsKey: @escaping () -> Bool = { true },
        floatingFocusedSurfaceID: @escaping () -> UUID? = { nil },
        floatingTabTitleProvider: @escaping (UUID) -> String? = { _ in nil },
        workstreamTabTitleProvider: @escaping (UUID, UUID) -> String? = { _, _ in nil },
        projectTerminalTitleProvider: @escaping (UUID) -> String? = { _ in nil },
        onTerminalAlert: @escaping @MainActor (AttentionNotificationTarget) -> Void = { _ in },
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
            mainWindowIsKey: mainWindowIsKey,
            floatingFocusedSurfaceID: floatingFocusedSurfaceID,
            floatingTabTitleProvider: floatingTabTitleProvider,
            workstreamTabTitleProvider: workstreamTabTitleProvider,
            projectTerminalTitleProvider: projectTerminalTitleProvider,
            onTerminalAlert: onTerminalAlert,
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
        notifier.notifyTerminalBell(source: .workstreamAgent(workstreamID: workstream.id))
        notifier.notifyTerminalNotification(source: .workstreamAgent(workstreamID: workstream.id), title: "Test", body: "Done")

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
        notifier.notifyTerminalNotification(source: .workstreamAgent(workstreamID: workstream.id), title: "OpenCode", body: "Task complete")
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
        notifier.notifyTerminalBell(source: .workstreamAgent(workstreamID: workstream.id))
        XCTAssertEqual(center.requests.count, 2)

        // After 5s window passes -> bell delivers with workstream payload.
        now = now.addingTimeInterval(10)
        notifier.notifyTerminalBell(source: .workstreamAgent(workstreamID: workstream.id))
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
        notifier.notifyTerminalBell(source: .workstreamAgent(workstreamID: mutedWS.id))
        notifier.notifyTerminalNotification(source: .workstreamAgent(workstreamID: mutedWS.id), title: "Title", body: "Body")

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
        notifier.notifyTerminalNotification(source: .workstreamAgent(workstreamID: ws.id), title: "private title", body: "private terminal output")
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

    func testTerminalAlertPreferencesDefaultToEnabledWithSoundOff() {
        XCTAssertTrue(DesktopNotificationPreferences.terminalAlertsEnabled(in: defaults))
        XCTAssertFalse(DesktopNotificationPreferences.terminalAlertSoundEnabled(in: defaults))
        XCTAssertTrue(DesktopNotificationPreferences.soundEnabled(in: defaults))
    }

    func testWorkstreamSubTerminalAlertsIgnoreAgentFocusAndHookDedupAndDefaultSilent() throws {
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        var soundCount = 0
        var alertedSources: [AttentionNotificationTarget] = []
        let ws = Workstream(name: "subterm-ws")
        let project = Project(name: "Dockyard", directory: "/tmp/dockyard", workstreams: [ws])
        let subTerminalID = UUID()
        let source = AttentionNotificationTarget.workstreamTerminal(workstreamID: ws.id, surfaceID: subTerminalID)

        let (notifier, center, banner) = makeNotifier(
            projects: [project],
            applicationIsActive: { true },
            mainWindowIsVisible: { true },
            workstreamTabTitleProvider: { _, sid in sid == subTerminalID ? "Logs" : nil },
            onTerminalAlert: { alertedSources.append($0) },
            onSound: { soundCount += 1 },
            nowProvider: { now },
            agentStateProvider: { _ in .waiting }
        )

        // Agent tab is visible and just emitted a hook notification, but the sub-terminal is NOT focused.
        notifier.setAgentVisible(true, for: ws.id)
        notifier.setVisibleMainWindowSurfaces([ws.id], ownerID: ws.id)
        notifier.notifyIfNeeded(
            for: AgentActivityEvent(workstreamID: ws.id, kind: .waiting, occurredAt: now, previousState: .working)
        )
        XCTAssertEqual(center.requests.count, 0) // agent notification suppressed because agent is focused

        notifier.notifyTerminalBell(source: source)
        let bellReq = try XCTUnwrap(center.requests.last)
        XCTAssertEqual(center.requests.count, 1)
        XCTAssertEqual(bellReq.content.title, "Dockyard")
        XCTAssertEqual(bellReq.content.subtitle, "subterm-ws · Logs")
        XCTAssertTrue(bellReq.content.body.contains("Logs"))
        XCTAssertNil(bellReq.content.sound, "Sub-terminal bell must be silent by default")
        XCTAssertEqual(
            AgentAttentionPayload(notificationUserInfo: bellReq.content.userInfo)?.target,
            .workstreamTerminal(workstreamID: ws.id, surfaceID: subTerminalID)
        )
        XCTAssertTrue(notifier.unreadTerminalSurfaceIDs.contains(subTerminalID))
        XCTAssertEqual(alertedSources, [source])

        // Floating banner fallback is also silent by default.
        defaults.set(DesktopNotificationDelivery.floatingBanner.rawValue, forKey: DesktopNotificationPreferences.deliveryKey)
        now = now.addingTimeInterval(10)
        notifier.notifyTerminalNotification(source: source, title: "Build", body: "Finished")
        XCTAssertEqual(banner.presentedItems.count, 1)
        XCTAssertEqual(soundCount, 0, "Sub-terminal banner must be silent by default")

        // Focusing THAT sub-terminal clears its unread alerts and suppresses new ones.
        notifier.setVisibleMainWindowSurfaces([subTerminalID], ownerID: ws.id)
        XCTAssertFalse(notifier.unreadTerminalSurfaceIDs.contains(subTerminalID))
        XCTAssertTrue(banner.dismissedSurfaceIDs.contains(subTerminalID))
        XCTAssertFalse(center.removedIdentifiers.isEmpty)

        now = now.addingTimeInterval(10)
        notifier.notifyTerminalBell(source: source)
        XCTAssertEqual(banner.presentedItems.count, 1)

        // Muted workstream suppresses sub-terminal alerts too.
        notifier.setVisibleMainWindowSurfaces([], ownerID: ws.id)
        notifier.setMuted(true, for: ws.id)
        now = now.addingTimeInterval(10)
        notifier.notifyTerminalNotification(source: source, title: "Build", body: "Should mute")
        XCTAssertEqual(banner.presentedItems.count, 1)
    }

    func testFloatingTerminalAlertsUseCustomTabNameAndExactFocusSuppression() throws {
        var isActive = true
        var focusedTab: UUID?
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        var soundCount = 0
        var alertedSources: [AttentionNotificationTarget] = []
        let tabA = UUID()
        let tabB = UUID()
        let names: [UUID: String] = [tabA: "Deploy", tabB: "Server"]
        let (notifier, center, banner) = makeNotifier(
            projects: [],
            applicationIsActive: { isActive },
            floatingFocusedSurfaceID: { focusedTab },
            floatingTabTitleProvider: { names[$0] },
            onTerminalAlert: { alertedSources.append($0) },
            onSound: { soundCount += 1 },
            nowProvider: { now }
        )

        let sourceA = AttentionNotificationTarget.floatingTerminal(surfaceID: tabA)
        let sourceB = AttentionNotificationTarget.floatingTerminal(surfaceID: tabB)

        // Tab A is focused inside the floating window -> suppressed.
        focusedTab = tabA
        notifier.notifyTerminalBell(source: sourceA)
        XCTAssertTrue(center.requests.isEmpty)

        // Tab B is NOT focused -> delivers with custom name and silent sound.
        notifier.notifyTerminalBell(source: sourceB)
        let request = try XCTUnwrap(center.requests.first)
        XCTAssertEqual(request.content.subtitle, "Server")
        XCTAssertTrue(request.content.body.contains("Server"))
        XCTAssertNil(request.content.sound, "Floating terminal bell must be silent by default")
        XCTAssertEqual(
            AgentAttentionPayload(notificationUserInfo: request.content.userInfo)?.target,
            .floatingTerminal(surfaceID: tabB)
        )
        XCTAssertEqual(alertedSources, [sourceB])

        // App in background -> focused tab still notifies.
        isActive = false
        defaults.set(DesktopNotificationDelivery.floatingBanner.rawValue, forKey: DesktopNotificationPreferences.deliveryKey)
        notifier.notifyTerminalNotification(source: sourceA, title: "", body: "")
        XCTAssertEqual(banner.presentedItems.count, 1)
        XCTAssertEqual(banner.presentedItems.first?.workstreamName, "Deploy")
        XCTAssertEqual(soundCount, 0)

        // Explicit opt-in enables sound ONLY while global sound is also on.
        now.addTimeInterval(4)
        defaults.set(true, forKey: DesktopNotificationPreferences.terminalAlertSoundKey)
        notifier.notifyTerminalNotification(source: sourceA, title: "Deploy", body: "Done")
        XCTAssertEqual(soundCount, 1)

        now.addTimeInterval(4)
        defaults.set(false, forKey: DesktopNotificationPreferences.soundKey)
        notifier.notifyTerminalNotification(source: sourceA, title: "Deploy", body: "Done again")
        XCTAssertEqual(banner.presentedItems.count, 3)
        XCTAssertEqual(soundCount, 1)
    }

    func testProjectTerminalAlertsDeliverWithProjectTargetAndFocusSuppression() throws {
        var visibleSurfaces = Set<UUID>()
        let project = Project(name: "Dockyard", directory: "/tmp/dockyard", workstreams: [])
        let surfaceID = ProjectTerminal.surfaceID(for: project.id)
        let source = AttentionNotificationTarget.projectTerminal(projectID: project.id, surfaceID: surfaceID)

        let (notifier, center, _) = makeNotifier(
            projects: [project],
            applicationIsActive: { true },
            mainWindowIsVisible: { true },
            projectTerminalTitleProvider: { _ in "zsh" }
        )

        notifier.notifyTerminalBell(source: source)
        let request = try XCTUnwrap(center.requests.first)
        XCTAssertEqual(request.content.title, "Dockyard")
        XCTAssertTrue(request.content.body.contains("Dockyard"))
        XCTAssertNil(request.content.sound, "Project terminal bell must be silent by default")
        XCTAssertEqual(
            AgentAttentionPayload(notificationUserInfo: request.content.userInfo)?.target,
            .projectTerminal(projectID: project.id, surfaceID: surfaceID)
        )

        // Focusing project terminal clears unread state and suppresses follow-up alerts.
        visibleSurfaces.insert(surfaceID)
        notifier.setVisibleMainWindowSurfaces(visibleSurfaces, ownerID: project.id)
        XCTAssertFalse(notifier.unreadTerminalSurfaceIDs.contains(surfaceID))
        notifier.notifyTerminalNotification(source: source, title: "Project", body: "Hidden")
        XCTAssertEqual(center.requests.count, 1)
    }

    func testTerminalBellRateLimitingAndOSCToBellDeduplicationArePerSurface() {
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        let tabA = UUID()
        let tabB = UUID()
        let sourceA = AttentionNotificationTarget.floatingTerminal(surfaceID: tabA)
        let sourceB = AttentionNotificationTarget.floatingTerminal(surfaceID: tabB)
        let (notifier, center, _) = makeNotifier(projects: [], nowProvider: { now })

        // First bell on A delivers.
        notifier.notifyTerminalBell(source: sourceA)
        XCTAssertEqual(center.requests.count, 1)

        // Second bell on A 1s later is rate-limited, while bell on B delivers immediately.
        now = now.addingTimeInterval(1)
        notifier.notifyTerminalBell(source: sourceA)
        XCTAssertEqual(center.requests.count, 1)
        notifier.notifyTerminalBell(source: sourceB)
        XCTAssertEqual(center.requests.count, 2)

        // After 3s cooldown, bell on A delivers again.
        now = now.addingTimeInterval(3)
        notifier.notifyTerminalBell(source: sourceA)
        XCTAssertEqual(center.requests.count, 3)

        // OSC notification on A suppresses an immediate bell on A within 2s, but not on B.
        now = now.addingTimeInterval(10)
        notifier.notifyTerminalNotification(source: sourceA, title: "OSC", body: "Done")
        XCTAssertEqual(center.requests.count, 4)
        now = now.addingTimeInterval(1)
        notifier.notifyTerminalBell(source: sourceA)
        XCTAssertEqual(center.requests.count, 4)
        notifier.notifyTerminalBell(source: sourceB)
        XCTAssertEqual(center.requests.count, 5)
    }

    func testDisablingTerminalAlertsLeavesCodingAgentSoundBehaviorUnchanged() throws {
        var soundCount = 0
        let ws = Workstream(name: "agent-ws")
        let project = Project(name: "Dockyard", directory: "/tmp/dockyard", workstreams: [ws])
        let subTerminalID = UUID()
        let projectTerminalID = ProjectTerminal.surfaceID(for: project.id)
        let floatingTabID = UUID()

        defaults.set(false, forKey: DesktopNotificationPreferences.terminalAlertsKey)

        let (notifier, center, banner) = makeNotifier(
            projects: [project],
            onSound: { soundCount += 1 }
        )

        notifier.notifyTerminalBell(source: .workstreamTerminal(workstreamID: ws.id, surfaceID: subTerminalID))
        notifier.notifyTerminalNotification(source: .projectTerminal(projectID: project.id, surfaceID: projectTerminalID), title: "P", body: "B")
        notifier.notifyTerminalBell(source: .floatingTerminal(surfaceID: floatingTabID))
        XCTAssertTrue(center.requests.isEmpty)

        // Existing Coding Agent notifications remain enabled with sound ON by default.
        notifier.notifyIfNeeded(
            for: AgentActivityEvent(workstreamID: ws.id, kind: .waiting, occurredAt: Date(), previousState: .working)
        )
        let request = try XCTUnwrap(center.requests.first)
        XCTAssertNotNil(request.content.sound, "Coding Agent notification sound must stay enabled by default")

        defaults.set(DesktopNotificationDelivery.floatingBanner.rawValue, forKey: DesktopNotificationPreferences.deliveryKey)
        notifier.notifyIfNeeded(
            for: AgentActivityEvent(workstreamID: ws.id, kind: .completed, occurredAt: Date(), previousState: .working)
        )
        XCTAssertEqual(banner.presentedItems.count, 1)
        XCTAssertEqual(soundCount, 1)
    }

    func testSurfaceIdentityUsesTheSameIDsAfterPreloadAndReattachment() {
        let owner = UUID()
        let tab = UUID()
        let projectSurface = ProjectTerminal.surfaceID(for: owner)
        XCTAssertEqual(AttentionNotificationTarget(ownerID: owner, surfaceID: owner),
                       .workstreamAgent(workstreamID: owner))
        XCTAssertEqual(AttentionNotificationTarget(ownerID: owner, surfaceID: tab),
                       .workstreamTerminal(workstreamID: owner, surfaceID: tab))
        XCTAssertEqual(AttentionNotificationTarget(ownerID: owner, surfaceID: projectSurface),
                       .projectTerminal(projectID: owner, surfaceID: projectSurface))
        XCTAssertEqual(AttentionNotificationTarget(ownerID: GlobalTerminalState.globalWorkstreamID, surfaceID: tab),
                       .floatingTerminal(surfaceID: tab))
        XCTAssertNil(AttentionNotificationTarget(ownerID: nil, surfaceID: tab))
        XCTAssertNil(AttentionNotificationTarget(ownerID: owner, surfaceID: nil))
    }

    func testBurstOfBellAndOSCEventsDoesNotRepeatChimesOrCrossTabs() {
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        var plays = 0
        defaults.set(DesktopNotificationDelivery.floatingBanner.rawValue, forKey: DesktopNotificationPreferences.deliveryKey)
        defaults.set(true, forKey: DesktopNotificationPreferences.terminalAlertSoundKey)
        let (notifier, _, banner) = makeNotifier(projects: [], onSound: { plays += 1 }, nowProvider: { now })
        let first = AttentionNotificationTarget.floatingTerminal(surfaceID: UUID())
        let second = AttentionNotificationTarget.floatingTerminal(surfaceID: UUID())
        notifier.notifyTerminalBell(source: first)
        for _ in 0 ..< 20 {
            notifier.notifyTerminalNotification(source: first, title: "Test", body: "Finished")
            notifier.notifyTerminalBell(source: first)
        }
        XCTAssertEqual(plays, 1)
        XCTAssertEqual(banner.presentedItems.count, 1)
        notifier.notifyTerminalNotification(source: second, title: "Test", body: "Finished")
        notifier.notifyTerminalNotification(source: second, title: "Other", body: "Finished")
        XCTAssertEqual(plays, 2)
        now.addTimeInterval(3)
        notifier.notifyTerminalNotification(source: first, title: "Test", body: "Finished")
        XCTAssertEqual(plays, 3)
        XCTAssertEqual(banner.presentedItems.map(\.target), [first, second, first])
    }

    func testSwitchingWindowsWithinDockyardOnlyClearsTheNewlyFocusedTerminal() {
        var mainKey = false
        let tab = UUID()
        let floatingTab = UUID()
        let ws = Workstream(name: "tabs")
        let project = Project(name: "Dockyard", directory: "/tmp/dockyard", workstreams: [ws])
        let (notifier, center, _) = makeNotifier(
            projects: [project], applicationIsActive: { true },
            mainWindowIsKey: { mainKey }, floatingFocusedSurfaceID: { mainKey ? nil : floatingTab }
        )
        notifier.setVisibleMainWindowSurfaces([tab], ownerID: ws.id)
        let main = AttentionNotificationTarget.workstreamTerminal(workstreamID: ws.id, surfaceID: tab)
        let floating = AttentionNotificationTarget.floatingTerminal(surfaceID: floatingTab)
        notifier.notifyTerminalBell(source: main)
        notifier.notifyTerminalBell(source: floating)
        XCTAssertEqual(notifier.unreadTerminalSurfaceIDs, [tab])
        mainKey = true
        notifier.clearFocusedMainWindowAlerts()
        XCTAssertTrue(notifier.unreadTerminalSurfaceIDs.isEmpty)
        notifier.notifyTerminalBell(source: main)
        notifier.notifyTerminalBell(source: floating)
        XCTAssertEqual(notifier.unreadTerminalSurfaceIDs, [floatingTab])
        XCTAssertEqual(center.requests.count, 2)
    }

    func testOpeningRunConsoleOnlyAcknowledgesTheLiveRunSurface() {
        let ws = Workstream(name: "tabs")
        let project = Project(name: "Dockyard", directory: "/tmp/dockyard", workstreams: [ws])
        let (notifier, center, _) = makeNotifier(projects: [project], applicationIsActive: { true })
        let run = derivedUUID(from: ws.id, salt: "env-run-1")
        let other = UUID()
        let source = AttentionNotificationTarget.workstreamTerminal(workstreamID: ws.id, surfaceID: run)
        notifier.notifyTerminalBell(source: source)
        notifier.notifyTerminalBell(source: .workstreamTerminal(workstreamID: ws.id, surfaceID: other))
        notifier.setRunConsoleVisible(true, id: run)
        XCTAssertEqual(notifier.unreadTerminalSurfaceIDs, [other])
        notifier.notifyTerminalBell(source: source)
        XCTAssertEqual(center.requests.count, 2)
        notifier.setRunConsoleVisible(false, id: run)
        notifier.notifyTerminalBell(source: source)
        XCTAssertEqual(center.requests.count, 3)
    }

    func testReadingAgentKeepsOtherTabAlertsUntilReadOrMuted() throws {
        let ws = Workstream(name: "tabs")
        let project = Project(name: "Dockyard", directory: "/tmp/dockyard", workstreams: [ws])
        let first = UUID()
        let second = UUID()
        let (notifier, center, banner) = makeNotifier(projects: [project], applicationIsActive: { true })
        for id in [first, second] {
            notifier.notifyTerminalBell(source: .workstreamTerminal(workstreamID: ws.id, surfaceID: id))
        }
        XCTAssertEqual(center.requests.count, 2)
        notifier.setAgentVisible(true, for: ws.id)
        XCTAssertTrue(center.removedIdentifiers.isEmpty)
        XCTAssertTrue(banner.dismissedSurfaceIDs.isEmpty)
        XCTAssertEqual(notifier.unreadTerminalSurfaceIDs, [first, second])
        notifier.setVisibleMainWindowSurfaces([first], ownerID: ws.id)
        let firstIdentifier = try XCTUnwrap(center.requests.first?.identifier)
        XCTAssertEqual(center.removedIdentifiers, [firstIdentifier])
        XCTAssertEqual(banner.dismissedSurfaceIDs, [first])
        XCTAssertEqual(notifier.unreadTerminalSurfaceIDs, [second])
        notifier.setMuted(true, for: ws.id)
        XCTAssertEqual(center.removedIdentifiers, center.requests.map(\.identifier))
        XCTAssertEqual(banner.dismissedSurfaceIDs, [first, second])
        XCTAssertTrue(notifier.unreadTerminalSurfaceIDs.isEmpty)
    }

    func testSystemTerminalSoundRequiresBothSwitchesAndHonorsGlobalOff() throws {
        let (notifier, center, _) = makeNotifier(projects: [])
        func emit() {
            notifier.notifyTerminalBell(source: .floatingTerminal(surfaceID: UUID()))
        }
        emit()
        XCTAssertNil(try XCTUnwrap(center.requests.last).content.sound)
        defaults.set(true, forKey: DesktopNotificationPreferences.terminalAlertSoundKey)
        emit()
        XCTAssertNotNil(try XCTUnwrap(center.requests.last).content.sound)
        defaults.set(false, forKey: DesktopNotificationPreferences.soundKey)
        emit()
        XCTAssertNil(try XCTUnwrap(center.requests.last).content.sound)
        defaults.set(DesktopNotificationMode.off.rawValue, forKey: DesktopNotificationPreferences.modeKey)
        emit()
        XCTAssertEqual(center.requests.count, 3)
    }

    func testLateSystemFailureCannotSoundAfterTabWasReadOrClosed() async {
        let center = AgentNotificationCenterStub()
        center.nextError = NSError(domain: UNErrorDomain, code: UNError.Code.notificationsNotAllowed.rawValue)
        var plays = 0
        let tab = UUID()
        defaults.set(true, forKey: DesktopNotificationPreferences.terminalAlertSoundKey)
        let (notifier, _, banner) = makeNotifier(center: center, projects: [], onSound: { plays += 1 })
        notifier.notifyTerminalBell(source: .floatingTerminal(surfaceID: tab))
        notifier.clearSurfaceNotifications(for: tab)
        await Task.yield()
        await Task.yield()
        XCTAssertEqual(center.requests.count, 1)
        XCTAssertTrue(banner.presentedItems.isEmpty)
        XCTAssertEqual(plays, 0)
    }

    func testTerminalPayloadsRoundTripAndRejectMalformedValues() {
        let wsID = UUID()
        let projectID = UUID()
        let surfaceID = UUID()
        let eventID = UUID()

        let targets: [AttentionNotificationTarget] = [
            .workstreamAgent(workstreamID: wsID),
            .workstreamTerminal(workstreamID: wsID, surfaceID: surfaceID),
            .projectTerminal(projectID: projectID, surfaceID: surfaceID),
            .floatingTerminal(surfaceID: surfaceID),
        ]

        for target in targets {
            let payload = AgentAttentionPayload(target: target, eventID: eventID)
            XCTAssertEqual(AgentAttentionPayload(notificationUserInfo: payload.notificationUserInfo), payload)
        }

        XCTAssertNil(AgentAttentionPayload(notificationUserInfo: [
            "kind": AgentAttentionPayload.kind,
            "targetKind": "unknown-kind",
            "surfaceID": surfaceID.uuidString,
            "eventID": eventID.uuidString,
        ]))
        XCTAssertNil(AgentAttentionPayload(notificationUserInfo: [
            "kind": AgentAttentionPayload.kind,
            "targetKind": "floating-terminal",
            "eventID": eventID.uuidString,
        ]))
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
    private(set) var dismissedSurfaceIDs: [UUID] = []

    func present(_ item: DesktopNotificationBannerItem, onActivate _: @escaping @MainActor () -> Void) {
        presentedItems.append(item)
    }

    func dismiss(workstreamID: UUID) {
        dismissedWorkstreamIDs.append(workstreamID)
    }

    func dismiss(surfaceID: UUID) {
        dismissedSurfaceIDs.append(surfaceID)
    }
}
