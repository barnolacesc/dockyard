// ABOUTME: Delivers actionable macOS desktop notifications for Coding Agent lifecycle events and terminal alerts.
// ABOUTME: Coordinates macOS Notification Center, automatic floating banner fallback, sound, Dock badge, and Dock bounce.

import AppKit
import Combine
import CoreGraphics
import Foundation
import os
import UserNotifications

private let agentAttentionLogger = Logger(subsystem: "dockyard", category: "agent-attention")

@MainActor
protocol AgentNotificationRequestAdding {
    func add(
        _ request: UNNotificationRequest,
        withCompletionHandler completionHandler: (@Sendable (Error?) -> Void)?
    )
    func removeDeliveredNotifications(withIdentifiers identifiers: [String])
    func fetchAuthorizationStatus(_ completion: @escaping @Sendable (UNAuthorizationStatus) -> Void)
    func requestDesktopAuthorization(
        options: UNAuthorizationOptions,
        completion: @escaping @Sendable (Bool, (any Error)?) -> Void
    )
}

extension AgentNotificationRequestAdding {
    func removeDeliveredNotifications(withIdentifiers _: [String]) {}

    func fetchAuthorizationStatus(_ completion: @escaping @Sendable (UNAuthorizationStatus) -> Void) {
        completion(.authorized)
    }

    func requestDesktopAuthorization(
        options _: UNAuthorizationOptions,
        completion: @escaping @Sendable (Bool, (any Error)?) -> Void
    ) {
        completion(true, nil)
    }
}

extension UNUserNotificationCenter: AgentNotificationRequestAdding {
    func fetchAuthorizationStatus(_ completion: @escaping @Sendable (UNAuthorizationStatus) -> Void) {
        getNotificationSettings { settings in
            completion(settings.authorizationStatus)
        }
    }

    func requestDesktopAuthorization(
        options: UNAuthorizationOptions,
        completion: @escaping @Sendable (Bool, (any Error)?) -> Void
    ) {
        requestAuthorization(options: options, completionHandler: completion)
    }
}

/// Brings Dockyard's main workspace window forward reliably, un-miniaturizing it and avoiding floating/log windows.
@MainActor
enum DockyardWindowActivator {
    static func mainWindow() -> NSWindow? {
        if let main = NSApp.mainWindow, isPrimaryWorkspaceWindow(main) {
            return main
        }
        return NSApp.windows.first(where: { isPrimaryWorkspaceWindow($0) })
    }

    static func isMainWindowVisible() -> Bool {
        guard let window = mainWindow() else { return false }
        return window.isVisible && !window.isMiniaturized
    }

    static func activateMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        guard let window = mainWindow() else { return }
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        window.makeKeyAndOrderFront(nil)
    }

    static func openWorkstream(_ workstreamID: UUID, eventID: UUID = UUID()) {
        if AttentionPanelController.shared.preview(workstreamID) { return }
        activateMainWindow()
        let payload = AgentAttentionPayload(workstreamID: workstreamID, eventID: eventID)
        NotificationCenter.default.post(name: .openAgentAttention, object: payload)
    }

    private static func isPrimaryWorkspaceWindow(_ window: NSWindow) -> Bool {
        guard !(window is NSPanel) else { return false }
        guard window.canBecomeMain else { return false }
        let title = window.title
        if title == "Logs" || title == NSLocalizedString("Logs", comment: "") {
            return false
        }
        return true
    }
}

/// Plays the bundled notification chime for floating banners, debounced so simultaneous alerts do not overlap.
@MainActor
final class DesktopNotificationSoundPlayer {
    static let shared = DesktopNotificationSoundPlayer()

    private var lastPlayedAt: Date?
    private let minimumInterval: TimeInterval = 1.5
    private var activeSound: NSSound?

    func play(now: Date = Date()) {
        guard !isRunningXCTest() else { return }
        if let lastPlayedAt, now.timeIntervalSince(lastPlayedAt) < minimumInterval {
            return
        }
        lastPlayedAt = now
        if let url = Bundle.main.url(forResource: "notification", withExtension: "wav"),
           let sound = NSSound(contentsOf: url, byReference: true)
        {
            activeSound = sound
            sound.play()
        } else {
            NSSound.beep()
        }
    }
}

struct AgentAttentionPayload: Equatable {
    static let kind = "agent-attention"

    let workstreamID: UUID
    let eventID: UUID

    init(workstreamID: UUID, eventID: UUID) {
        self.workstreamID = workstreamID
        self.eventID = eventID
    }

    init?(notificationUserInfo: [AnyHashable: Any]) {
        guard notificationUserInfo["kind"] as? String == Self.kind,
              let workstreamString = notificationUserInfo["workstreamID"] as? String,
              let eventString = notificationUserInfo["eventID"] as? String,
              let workstreamID = UUID(uuidString: workstreamString),
              let eventID = UUID(uuidString: eventString)
        else { return nil }
        self.init(workstreamID: workstreamID, eventID: eventID)
    }

    var notificationUserInfo: [AnyHashable: Any] {
        [
            "kind": Self.kind,
            "workstreamID": workstreamID.uuidString.lowercased(),
            "eventID": eventID.uuidString.lowercased(),
        ]
    }
}

@MainActor
final class AgentAttentionNotifier: ObservableObject {
    static let shared = AgentAttentionNotifier()

    private static let idlePromptDedupWindow: TimeInterval = 120
    private static let terminalDedupWindow: TimeInterval = 5
    static let mobilePushIdleThresholdSeconds: TimeInterval = 45

    @Published private(set) var authorizationState: DesktopNotificationAuthorizationState
    @Published private(set) var lastTestResult: DesktopNotificationDeliveryResult?
    @Published private(set) var unreadCompletedWorkstreamIDs = Set<UUID>()
    @Published private(set) var mutedWorkstreamIDs = Set<UUID>()

    private let notificationCenter: AgentNotificationRequestAdding
    private let bannerPresenter: DesktopNotificationBannerPresenting
    private let projectsProvider: () -> [Project]
    private let taskDescriptionProvider: (String) -> String?
    private let applicationIsActive: () -> Bool
    private let mainWindowIsVisible: () -> Bool
    private let defaults: UserDefaults
    private let playSound: () -> Void
    private let requestUserAttention: () -> Void
    private let updateDockBadge: (String?) -> Void
    private let nowProvider: () -> Date
    private let agentStateProvider: (UUID) -> AgentState?
    private let inboxTurnProvider: (UUID) -> CompanionInboxTurn
    private let macIdleSecondsProvider: () -> TimeInterval
    private let sendMobilePush: @MainActor (String, String, UUID?, DesktopNotificationKind) -> Void

    private nonisolated(unsafe) var activityObserver: NSObjectProtocol?
    private nonisolated(unsafe) var activeAppObserver: NSObjectProtocol?
    private nonisolated(unsafe) var workstreamRemovedObserver: NSObjectProtocol?
    private nonisolated(unsafe) var defaultsObserver: NSObjectProtocol?
    private var stateCancellable: AnyCancellable?

    private var visibleAgentWorkstreamIDs = Set<UUID>()
    private var waitingWorkstreamIDs = Set<UUID>()
    private var deliveredIdentifiersByWorkstream: [UUID: Set<String>] = [:]
    private var lastHookNotificationAt: [UUID: Date] = [:]
    private var lastCompletedNotificationAt: [UUID: Date] = [:]
    private var lastMobileEventID: [UUID: UUID] = [:]
    private var readState: WorkstreamReadState

    init(
        notificationCenter: AgentNotificationRequestAdding = UNUserNotificationCenter.current(),
        bannerPresenter: DesktopNotificationBannerPresenting = DesktopNotificationBannerController.shared,
        projectsProvider: @escaping () -> [Project] = { ProjectStore.load() },
        taskDescriptionProvider: @escaping (String) -> String? = { TaskDescriptionReader.read(for: $0) },
        applicationIsActive: @escaping () -> Bool = { NSApp.isActive },
        mainWindowIsVisible: @escaping () -> Bool = { DockyardWindowActivator.isMainWindowVisible() },
        defaults: UserDefaults = .standard,
        playSound: @escaping () -> Void = { DesktopNotificationSoundPlayer.shared.play() },
        requestUserAttention: @escaping () -> Void = {
            guard !isRunningXCTest() else { return }
            NSApp.requestUserAttention(.informationalRequest)
        },
        updateDockBadge: @escaping (String?) -> Void = { label in
            guard !isRunningXCTest() else { return }
            NSApp.dockTile.badgeLabel = label
        },
        nowProvider: @escaping () -> Date = { Date() },
        agentStateProvider: @escaping (UUID) -> AgentState? = { AgentStateStore.shared.agentState(for: $0) },
        inboxTurnProvider: @escaping (UUID) -> CompanionInboxTurn = { id in
            let store = AgentStateStore.shared
            return CompanionInboxTurn(state: store.states[id], snapshot: store.snapshots[id])
        },
        macIdleSecondsProvider: @escaping () -> TimeInterval = {
            CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        },
        sendMobilePush: @escaping @MainActor (String, String, UUID?, DesktopNotificationKind) -> Void = { title, body, workstreamID, kind in
            guard !isRunningXCTest(), CompanionServer.shared.isRunning else { return }
            Task {
                await CompanionWebPushService.shared.sendWorkstreamPush(
                    title: title, body: body, workstreamID: workstreamID, kind: kind
                )
            }
        },
        initialAuthorizationState: DesktopNotificationAuthorizationState = .unknown
    ) {
        self.notificationCenter = notificationCenter
        self.bannerPresenter = bannerPresenter
        self.projectsProvider = projectsProvider
        self.taskDescriptionProvider = taskDescriptionProvider
        self.applicationIsActive = applicationIsActive
        self.mainWindowIsVisible = mainWindowIsVisible
        self.defaults = defaults
        self.playSound = playSound
        self.requestUserAttention = requestUserAttention
        self.updateDockBadge = updateDockBadge
        self.nowProvider = nowProvider
        self.agentStateProvider = agentStateProvider
        self.inboxTurnProvider = inboxTurnProvider
        self.macIdleSecondsProvider = macIdleSecondsProvider
        self.sendMobilePush = sendMobilePush
        readState = WorkstreamReadState(defaults: defaults)
        authorizationState = initialAuthorizationState
        mutedWorkstreamIDs = DesktopNotificationPreferences.mutedWorkstreamIDs(in: defaults)
        refreshUnreadCompletions()
    }

    deinit {
        if let activityObserver {
            NotificationCenter.default.removeObserver(activityObserver)
        }
        if let activeAppObserver {
            NotificationCenter.default.removeObserver(activeAppObserver)
        }
        if let workstreamRemovedObserver {
            NotificationCenter.default.removeObserver(workstreamRemovedObserver)
        }
        if let defaultsObserver {
            NotificationCenter.default.removeObserver(defaultsObserver)
        }
    }

    func start() {
        guard activityObserver == nil else { return }
        _ = AgentActivityStore.shared
        refreshAuthorizationState()

        activityObserver = NotificationCenter.default.addObserver(
            forName: .agentActivityEventsAdded,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let events = notification.object as? [AgentActivityEvent] else { return }
            Task { @MainActor [weak self] in
                for event in events {
                    self?.notifyIfNeeded(for: event)
                }
            }
        }

        activeAppObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleApplicationDidBecomeActive()
            }
        }

        workstreamRemovedObserver = NotificationCenter.default.addObserver(
            forName: .workstreamRemoved,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let wsID = notification.object as? UUID else { return }
            Task { @MainActor [weak self] in
                self?.setReadMarker(nil, for: wsID)
                self?.dismissNotifications(for: wsID)
                self?.syncDockBadge()
                self?.lastMobileEventID.removeValue(forKey: wsID)
                self?.lastCompletedNotificationAt.removeValue(forKey: wsID)
                self?.lastHookNotificationAt.removeValue(forKey: wsID)
            }
        }

        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: defaults,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.syncDockBadge()
            }
        }

        stateCancellable = AgentStateStore.shared.$states
            .receive(on: DispatchQueue.main)
            .sink { [weak self] states in
                self?.syncWaitingStates(states)
            }
    }

    // MARK: - Authorization & Settings Support

    func handleAuthorizationResult(granted: Bool, error: (any Error)?) {
        if let error {
            authorizationState = .unavailable(error.localizedDescription)
        } else if granted {
            authorizationState = .authorized
        } else {
            authorizationState = .denied
        }
    }

    func refreshAuthorizationState() {
        notificationCenter.fetchAuthorizationStatus { [weak self] status in
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch status {
                case .authorized:
                    self.authorizationState = .authorized
                case .provisional:
                    self.authorizationState = .provisional
                case .denied:
                    if case .unavailable = self.authorizationState {
                        return
                    }
                    self.authorizationState = .denied
                case .notDetermined:
                    if case .unavailable = self.authorizationState {
                        return
                    }
                    self.authorizationState = .notDetermined
                @unknown default:
                    break
                }
            }
        }
    }

    func requestSystemAuthorization(completion: (@MainActor (DesktopNotificationAuthorizationState) -> Void)? = nil) {
        notificationCenter.requestDesktopAuthorization(options: [.alert, .sound, .badge]) { [weak self] granted, error in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.handleAuthorizationResult(granted: granted, error: error)
                if error == nil {
                    self.refreshAuthorizationState()
                }
                completion?(self.authorizationState)
            }
        }
    }

    func openSystemNotificationSettings() {
        guard !isRunningXCTest() else { return }
        let urls = [
            "x-apple.systempreferences:com.apple.Notifications-Settings.extension",
            "x-apple.systempreferences:com.apple.preference.notifications",
        ]
        for raw in urls {
            if let url = URL(string: raw), NSWorkspace.shared.open(url) {
                return
            }
        }
    }

    // MARK: - Visibility & Clearing

    func setAgentVisible(_ visible: Bool, for workstreamID: UUID) {
        if visible {
            visibleAgentWorkstreamIDs.insert(workstreamID)
            if applicationIsActive(), mainWindowIsVisible() {
                clearWorkstreamNotifications(for: workstreamID)
            }
        } else {
            visibleAgentWorkstreamIDs.remove(workstreamID)
        }
    }

    func handleApplicationDidBecomeActive() {
        refreshAuthorizationState()
        guard mainWindowIsVisible() else { return }
        for workstreamID in visibleAgentWorkstreamIDs {
            clearWorkstreamNotifications(for: workstreamID)
        }
    }

    func clearWorkstreamNotifications(for workstreamID: UUID) {
        let turn = inboxTurnProvider(workstreamID)
        setReadMarker(turn.needsAttention ? .seen(turn.key) : nil, for: workstreamID)
        dismissNotifications(for: workstreamID)
        syncDockBadge()
    }

    private func dismissNotifications(for workstreamID: UUID) {
        bannerPresenter.dismiss(workstreamID: workstreamID)
        if let identifiers = deliveredIdentifiersByWorkstream.removeValue(forKey: workstreamID), !identifiers.isEmpty {
            notificationCenter.removeDeliveredNotifications(withIdentifiers: Array(identifiers))
        }
    }

    func markAllCompletedRead() {
        let ids = unreadCompletedWorkstreamIDs
        readState.markCompletedRead(ids, turnForID: inboxTurnProvider)
        refreshUnreadCompletions()
        for id in ids {
            dismissNotifications(for: id)
        }
        syncDockBadge()
    }

    private func setReadMarker(_ marker: WorkstreamReadState.Marker?, for id: UUID) {
        readState.set(marker, for: id)
        refreshUnreadCompletions()
    }

    private func refreshUnreadCompletions() {
        let visible = readState.unreadCompletions.subtracting(mutedWorkstreamIDs)
        if visible != unreadCompletedWorkstreamIDs { unreadCompletedWorkstreamIDs = visible }
    }

    func inboxItem(for id: UUID) -> CompanionInboxItem {
        let turn = inboxTurnProvider(id)
        return CompanionInboxItem(
            turn: turn.key, unread: readState.isUnread(id, turn: turn),
            muted: isMuted(workstreamID: id), failed: turn.failed
        )
    }

    /// Validate against the same live projects and agent state as the Mac,
    /// without suspending between validation and mutation.
    func updateInbox(_ change: CompanionInboxChange, for id: UUID) -> CompanionInboxItem? {
        guard projectsProvider().contains(where: { $0.workstreams.contains(where: { $0.id == id }) }) else { return nil }
        switch change {
        case let .mute(muted):
            setMuted(muted, for: id)
        case let .unread(unread, key):
            let turn = inboxTurnProvider(id)
            guard key == turn.key else { return inboxItem(for: id) }
            if !unread {
                clearWorkstreamNotifications(for: id)
            } else if !readState.isUnread(id, turn: turn) {
                switch turn.state {
                case .waiting: setReadMarker(nil, for: id) // Restore the default for a question.
                case .working: setReadMarker(.unread, for: id)
                case .idle, nil: setReadMarker(.completed(nowProvider()), for: id)
                }
                syncDockBadge()
            }
        }
        return inboxItem(for: id)
    }

    func isMuted(workstreamID: UUID) -> Bool {
        mutedWorkstreamIDs.contains(workstreamID)
    }

    func setMuted(_ muted: Bool, for workstreamID: UUID) {
        guard muted != isMuted(workstreamID: workstreamID) else { return }
        if muted {
            mutedWorkstreamIDs.insert(workstreamID)
            // Silencing alerts does not acknowledge the current question.
            dismissNotifications(for: workstreamID)
        } else {
            mutedWorkstreamIDs.remove(workstreamID)
        }
        DesktopNotificationPreferences.saveMutedWorkstreamIDs(mutedWorkstreamIDs, in: defaults)
        refreshUnreadCompletions()
        syncDockBadge()
    }

    func toggleMuted(for workstreamID: UUID) {
        setMuted(!isMuted(workstreamID: workstreamID), for: workstreamID)
    }

    /// Selects the next workstream needing attention: waiting agents first, then unread completed turns.
    func nextActionableWorkstreamID(
        in projects: [Project],
        currentWorkstreamID: UUID?,
        agentStates: [UUID: AgentState]
    ) -> UUID? {
        let allWorkstreams = projects.flatMap(\.workstreams)
        let waitingIDs = allWorkstreams
            .filter { agentStates[$0.id] == .waiting }
            .map(\.id)
        let waitingSet = Set(waitingIDs)
        let unreadIDs = allWorkstreams
            .filter { !waitingSet.contains($0.id) && unreadCompletedWorkstreamIDs.contains($0.id) }
            .sorted { (readState.completedAt($0.id) ?? $0.lastAccessedAt) > (readState.completedAt($1.id) ?? $1.lastAccessedAt) }
            .map(\.id)

        let prioritizedIDs = waitingIDs + unreadIDs
        return nextCycledID(in: prioritizedIDs, excluding: currentWorkstreamID)
    }

    private func nextCycledID(in orderedIDs: [UUID], excluding currentID: UUID?) -> UUID? {
        guard !orderedIDs.isEmpty else { return nil }
        guard let currentID,
              let index = orderedIDs.firstIndex(of: currentID)
        else {
            return orderedIDs.first
        }
        guard orderedIDs.count > 1 else { return orderedIDs.first }
        return orderedIDs[(index + 1) % orderedIDs.count]
    }

    func syncWaitingStates(_ states: [UUID: AgentState]) {
        waitingWorkstreamIDs = Set(states.compactMap { $0.value == .waiting ? $0.key : nil })
        let existingIDs = Set(projectsProvider().flatMap { $0.workstreams.map(\.id) })
        readState.reconcile(with: states, existingIDs: existingIDs)
        refreshUnreadCompletions()
        syncDockBadge(existingIDs: existingIDs)
    }

    // MARK: - Agent Lifecycle Events

    func notifyIfNeeded(for event: AgentActivityEvent) {
        switch event.kind {
        case .started:
            waitingWorkstreamIDs.remove(event.workstreamID)
            setReadMarker(nil, for: event.workstreamID)
            dismissNotifications(for: event.workstreamID)
            syncDockBadge()
            return

        case .inactive:
            waitingWorkstreamIDs.remove(event.workstreamID)
            syncDockBadge()
            return

        case .waiting:
            waitingWorkstreamIDs.insert(event.workstreamID)
            syncDockBadge()

            guard event.reason != AgentStateReason.authSuccess else { return }
            if event.reason == AgentStateReason.idlePrompt,
               let lastCompleted = lastCompletedNotificationAt[event.workstreamID],
               nowProvider().timeIntervalSince(lastCompleted) < Self.idlePromptDedupWindow
            {
                return
            }

            guard !isMuted(workstreamID: event.workstreamID) else { return }
            guard let context = workstreamContext(for: event.workstreamID) else { return }

            let format = event.reason == AgentStateReason.permissionPrompt
                ? NSLocalizedString(
                    "Coding Agent is waiting for approval in “%@”.",
                    comment: "System notification shown when an agent is waiting for tool permission approval"
                )
                : NSLocalizedString(
                    "Coding Agent needs your attention in “%@”.",
                    comment: "System notification shown when an agent is waiting for user input"
                )
            let focused = isAgentCurrentlyFocused(for: event.workstreamID)
            sendAgentPush(for: event, context: context, format: format, kind: .waiting, focused: focused)
            guard !focused, DesktopNotificationPreferences.mode(in: defaults) != .off else { return }

            let now = nowProvider()
            lastHookNotificationAt[event.workstreamID] = now

            deliverNotification(
                identifier: "agent-attention.\(event.id.uuidString.lowercased())",
                workstreamID: event.workstreamID,
                eventID: event.id,
                context: context,
                title: context.projectName,
                body: String(format: format, context.displayName),
                kind: .waiting
            )

        case .completed:
            waitingWorkstreamIDs.remove(event.workstreamID)
            let isError = event.reason == AgentStateReason.error
            guard event.previousState == .working || (event.previousState == .waiting && isError) else {
                syncDockBadge()
                return
            }
            guard !event.isDecayed else {
                syncDockBadge()
                return
            }
            guard event.reason != AgentStateReason.userCanceled else {
                syncDockBadge()
                return
            }
            guard !isMuted(workstreamID: event.workstreamID) else {
                syncDockBadge()
                return
            }
            guard let context = workstreamContext(for: event.workstreamID) else {
                syncDockBadge()
                return
            }

            let kind: DesktopNotificationKind = isError ? .error : .completed
            let format = isError
                ? NSLocalizedString(
                    "Coding Agent stopped with an error in “%@”.",
                    comment: "System notification shown when an agent stops with an error"
                )
                : NSLocalizedString(
                    "Coding Agent finished in “%@”.",
                    comment: "System notification shown when an agent finishes a turn"
                )
            let focused = isAgentCurrentlyFocused(for: event.workstreamID)
            sendAgentPush(for: event, context: context, format: format, kind: kind, focused: focused)
            // Desktop completions keep their existing working-to-idle policy.
            guard event.previousState == .working, !focused, DesktopNotificationPreferences.mode(in: defaults) == .all else {
                syncDockBadge()
                return
            }

            let now = nowProvider()
            setReadMarker(.completed(now), for: event.workstreamID)
            syncDockBadge()

            lastHookNotificationAt[event.workstreamID] = now
            lastCompletedNotificationAt[event.workstreamID] = now

            deliverNotification(
                identifier: "agent-attention.\(event.id.uuidString.lowercased())",
                workstreamID: event.workstreamID,
                eventID: event.id,
                context: context,
                title: context.projectName,
                body: String(format: format, context.displayName),
                kind: kind
            )
        }
    }

    /// Only an actionable transition should interrupt the phone. Desktop delivery
    /// and the in-app history retain their own policies.
    private func sendAgentPush(
        for event: AgentActivityEvent,
        context: WorkstreamNotificationContext,
        format: String,
        kind: DesktopNotificationKind,
        focused: Bool
    ) {
        let id = event.workstreamID
        guard kind == .waiting || kind == .error,
              !event.isDecayed, event.reason != AgentStateReason.idlePrompt,
              event.reason != AgentStateReason.userCanceled,
              lastMobileEventID[id] != event.id,
              !focused || macIdleSecondsProvider() >= Self.mobilePushIdleThresholdSeconds
        else { return }
        lastMobileEventID[id] = event.id
        // Never send task descriptions, commands or terminal text to the lock screen.
        sendMobilePush(context.projectName, String(format: format, context.workstreamName), id, kind)
    }

    // MARK: - Terminal Notifications (OSC 9 / OSC 777 / Bell)

    func notifyTerminalNotification(
        workstreamID: UUID?,
        title: String,
        body: String
    ) {
        guard DesktopNotificationPreferences.mode(in: defaults) != .off else { return }

        if let workstreamID {
            if isMuted(workstreamID: workstreamID) { return }
            if isAgentCurrentlyFocused(for: workstreamID) { return }
            if hasRecentHookNotification(for: workstreamID) { return }
        }

        let context = workstreamID.flatMap { workstreamContext(for: $0) }
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedBody = body.trimmingCharacters(in: .whitespacesAndNewlines)

        let resolvedTitle = !trimmedTitle.isEmpty
            ? trimmedTitle
            : (context?.projectName ?? AppConstants.appName)
        let resolvedBody: String
        if !trimmedBody.isEmpty {
            resolvedBody = trimmedBody
        } else if let context {
            let format = NSLocalizedString(
                "Terminal alert in “%@”.",
                comment: "System notification shown when a terminal sends an alert without a message body"
            )
            resolvedBody = String(format: format, context.displayName)
        } else {
            resolvedBody = NSLocalizedString(
                "Terminal alert",
                comment: "Fallback system notification body for a terminal alert"
            )
        }

        let eventID = UUID()
        deliverNotification(
            identifier: "terminal-notification.\(eventID.uuidString.lowercased())",
            workstreamID: workstreamID,
            eventID: eventID,
            context: context,
            title: resolvedTitle,
            body: resolvedBody,
            kind: .terminal
        )
    }

    func notifyTerminalBell(workstreamID: UUID?) {
        guard DesktopNotificationPreferences.mode(in: defaults) != .off else { return }
        guard let workstreamID else { return }
        guard !isMuted(workstreamID: workstreamID) else { return }
        guard !isAgentCurrentlyFocused(for: workstreamID) else { return }
        guard !hasRecentHookNotification(for: workstreamID) else { return }
        // Avoid duplicating hook-based waiting notifications for hook-capable agents.
        if agentStateProvider(workstreamID) == .waiting {
            return
        }

        guard let context = workstreamContext(for: workstreamID) else { return }
        let format = NSLocalizedString(
            "Terminal needs your attention in “%@”.",
            comment: "System notification shown when a terminal bell fires in a workstream"
        )
        let body = String(format: format, context.displayName)
        let eventID = UUID()
        deliverNotification(
            identifier: "terminal-bell.\(eventID.uuidString.lowercased())",
            workstreamID: workstreamID,
            eventID: eventID,
            context: context,
            title: context.projectName,
            body: body,
            kind: .terminal
        )
    }

    // MARK: - Test Notification

    func sendTestNotification(completion: (@MainActor (DesktopNotificationDeliveryResult) -> Void)? = nil) {
        let title = AppConstants.appName
        let body = NSLocalizedString(
            "Desktop notifications are working for your workstreams.",
            comment: "Body text for the test desktop notification triggered from Settings"
        )
        let eventID = UUID()
        let context = WorkstreamNotificationContext(
            projectName: AppConstants.appName,
            projectColor: .blue,
            workstreamName: NSLocalizedString("Test Notification", comment: "Workstream label shown in test desktop notification"),
            displayName: NSLocalizedString("Test Notification", comment: "Workstream label shown in test desktop notification"),
            codingCLI: nil
        )
        deliverNotification(
            identifier: "dockyard-test.\(eventID.uuidString.lowercased())",
            workstreamID: nil,
            eventID: eventID,
            context: context,
            title: title,
            body: body,
            kind: .test,
            bounceDock: false
        ) { [weak self] result in
            self?.lastTestResult = result
            completion?(result)
        }
    }

    // MARK: - Delivery Pipeline

    private struct WorkstreamNotificationContext {
        let projectName: String
        let projectColor: ProjectColor?
        let workstreamName: String
        let displayName: String
        let codingCLI: CodingCLI?
    }

    private func deliverNotification(
        identifier: String,
        workstreamID: UUID?,
        eventID: UUID,
        context: WorkstreamNotificationContext?,
        title: String,
        body: String,
        kind: DesktopNotificationKind,
        bounceDock: Bool = true,
        completion: (@MainActor (DesktopNotificationDeliveryResult) -> Void)? = nil
    ) {
        let delivery = DesktopNotificationPreferences.delivery(in: defaults)
        let soundEnabled = DesktopNotificationPreferences.soundEnabled(in: defaults)

        if bounceDock,
           DesktopNotificationPreferences.dockBounceEnabled(in: defaults),
           !applicationIsActive()
        {
            requestUserAttention()
        }

        let bannerItem = DesktopNotificationBannerItem(
            id: eventID,
            workstreamID: workstreamID,
            projectName: context?.projectName ?? title,
            projectColor: context?.projectColor,
            workstreamName: context?.displayName ?? "",
            title: title,
            body: body,
            kind: kind,
            codingCLI: context?.codingCLI,
            createdAt: nowProvider()
        )

        let presentFloatingBanner: @MainActor (String?) -> Void = { [weak self] fallbackReason in
            guard let self else { return }
            self.bannerPresenter.present(bannerItem) {
                if let workstreamID {
                    DockyardWindowActivator.openWorkstream(workstreamID, eventID: eventID)
                } else {
                    DockyardWindowActivator.activateMainWindow()
                }
            }
            if soundEnabled {
                self.playSound()
            }
            completion?(.deliveredViaFloatingBanner(fallbackReason: fallbackReason))
        }

        switch delivery {
        case .floatingBanner:
            presentFloatingBanner(nil)
            return

        case .automatic:
            if authorizationState.isSystemBlocked || authorizationState == .notDetermined {
                let reason: String? = switch authorizationState {
                case let .unavailable(message):
                    message
                case .denied:
                    NSLocalizedString("Blocked in macOS Notification Settings", comment: "Fallback reason when macOS notifications are denied")
                case .notDetermined:
                    NSLocalizedString("macOS notification permission has not been granted yet", comment: "Fallback reason when macOS notification permission is not determined")
                default:
                    nil
                }
                presentFloatingBanner(reason)
                return
            }

        case .systemOnly:
            break
        }

        let content = UNMutableNotificationContent()
        content.title = title
        if let context, !context.displayName.isEmpty, context.displayName != title {
            content.subtitle = context.displayName
        }
        content.body = body
        if let workstreamID {
            content.threadIdentifier = workstreamID.uuidString.lowercased()
            content.userInfo = AgentAttentionPayload(
                workstreamID: workstreamID,
                eventID: eventID
            ).notificationUserInfo
        }
        if soundEnabled {
            content.sound = UNNotificationSound(named: UNNotificationSoundName("notification.wav"))
        }
        if kind == .waiting || kind == .error {
            content.interruptionLevel = .timeSensitive
        } else {
            content.interruptionLevel = .active
        }

        let request = UNNotificationRequest(
            identifier: identifier,
            content: content,
            trigger: nil
        )

        if let workstreamID {
            deliveredIdentifiersByWorkstream[workstreamID, default: []].insert(identifier)
        }

        notificationCenter.add(request) { [weak self] error in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let error {
                    let message = error.localizedDescription
                    agentAttentionLogger.warning(
                        "Failed to deliver desktop notification: \(message, privacy: .public)"
                    )
                    self.authorizationState = .unavailable(message)
                    if delivery == .automatic {
                        presentFloatingBanner(message)
                    } else {
                        completion?(.failed(message))
                    }
                    return
                }
                if self.authorizationState == .unknown {
                    self.authorizationState = .authorized
                }
                completion?(.deliveredViaSystem)
            }
        }
    }

    // MARK: - Helpers

    private func isAgentCurrentlyFocused(for workstreamID: UUID) -> Bool {
        applicationIsActive() && mainWindowIsVisible() && visibleAgentWorkstreamIDs.contains(workstreamID)
    }

    private func hasRecentHookNotification(for workstreamID: UUID) -> Bool {
        guard let lastHook = lastHookNotificationAt[workstreamID] else { return false }
        return nowProvider().timeIntervalSince(lastHook) < Self.terminalDedupWindow
    }

    func syncDockBadge(existingIDs: Set<UUID>? = nil) {
        guard DesktopNotificationPreferences.dockBadgeEnabled(in: defaults) else {
            updateDockBadge(nil)
            return
        }
        let existingWorkstreamIDs = existingIDs ?? Set(projectsProvider().flatMap { $0.workstreams.map(\.id) })
        let actionable = waitingWorkstreamIDs
            .union(unreadCompletedWorkstreamIDs)
            .subtracting(mutedWorkstreamIDs)
            .intersection(existingWorkstreamIDs)
        updateDockBadge(actionable.isEmpty ? nil : "\(actionable.count)")
    }

    private func workstreamContext(for workstreamID: UUID) -> WorkstreamNotificationContext? {
        let globalCLIRaw = defaults.string(forKey: "dockyard.codingCLI") ?? ""
        for project in projectsProvider() {
            if let workstream = project.workstreams.first(where: { $0.id == workstreamID }) {
                let taskTitle = workstream.worktreePath
                    .flatMap { taskDescriptionProvider($0) }?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let displayName = (taskTitle?.isEmpty == false) ? taskTitle! : workstream.name
                let rawCLI = effectiveCodingCLIRaw(workstream: workstream.codingCLI, global: globalCLIRaw)
                let normalizedCLI = rawCLI == "gemini" ? CodingCLI.agy.rawValue : rawCLI
                let cli = CodingCLI(rawValue: normalizedCLI)
                return WorkstreamNotificationContext(
                    projectName: project.name,
                    projectColor: project.color,
                    workstreamName: workstream.name,
                    displayName: displayName,
                    codingCLI: cli
                )
            }
        }
        return nil
    }
}
