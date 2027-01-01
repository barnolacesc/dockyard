// ABOUTME: Preferences, delivery modes, authorization state, and banner models for desktop notifications.
// ABOUTME: Keeps notification policy decoupled from AppKit presentation and UserNotifications plumbing.

import Foundation

/// Which Coding Agent events trigger desktop notifications.
enum DesktopNotificationMode: String, CaseIterable, Identifiable, Sendable {
    case all
    case waitingOnly
    case off

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .all:
            NSLocalizedString("Needs input & finished turns", comment: "Desktop notification mode: waiting and completed")
        case .waitingOnly:
            NSLocalizedString("Needs input only", comment: "Desktop notification mode: waiting only")
        case .off:
            NSLocalizedString("Off", comment: "Desktop notification mode: off")
        }
    }

    var description: String {
        switch self {
        case .all:
            NSLocalizedString(
                "Notify when a workstream asks for input or approval, finishes a turn, or stops with an error.",
                comment: "Desktop notification mode description: all"
            )
        case .waitingOnly:
            NSLocalizedString(
                "Notify only when a Coding Agent explicitly blocks waiting for your input or approval.",
                comment: "Desktop notification mode description: waiting only"
            )
        case .off:
            NSLocalizedString(
                "Disable desktop banners, sounds, and Dock bounce alerts. Live status dots remain visible in Dockyard.",
                comment: "Desktop notification mode description: off"
            )
        }
    }
}

/// How desktop notifications are presented on macOS.
enum DesktopNotificationDelivery: String, CaseIterable, Identifiable, Sendable {
    case automatic
    case systemOnly
    case floatingBanner

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .automatic:
            NSLocalizedString("Automatic (macOS + fallback banner)", comment: "Desktop notification delivery: automatic")
        case .systemOnly:
            NSLocalizedString("macOS Notification Center only", comment: "Desktop notification delivery: system only")
        case .floatingBanner:
            NSLocalizedString("Floating Dockyard banners", comment: "Desktop notification delivery: floating banner")
        }
    }

    var description: String {
        switch self {
        case .automatic:
            NSLocalizedString(
                "Uses macOS Notification Center when permitted, and automatically falls back to a floating Dockyard banner if macOS blocks notifications (common on locally built source installs).",
                comment: "Desktop notification delivery description: automatic"
            )
        case .systemOnly:
            NSLocalizedString(
                "Always uses macOS Notification Center and strictly follows macOS Focus and Do Not Disturb settings.",
                comment: "Desktop notification delivery description: system only"
            )
        case .floatingBanner:
            NSLocalizedString(
                "Always shows Dockyard's floating desktop banner in the top-right corner across Spaces without stealing keyboard focus.",
                comment: "Desktop notification delivery description: floating banner"
            )
        }
    }
}

/// Semantic kind of desktop notification for visual styling and copy.
enum DesktopNotificationKind: String, Equatable, Sendable {
    case waiting
    case completed
    case error
    case terminal
    case test
}

/// Current macOS UserNotifications authorization state observed by Dockyard.
enum DesktopNotificationAuthorizationState: Equatable, Sendable {
    case unknown
    case notDetermined
    case authorized
    case provisional
    case denied
    case unavailable(String)

    var isSystemAllowed: Bool {
        switch self {
        case .authorized, .provisional:
            true
        case .unknown, .notDetermined, .denied, .unavailable:
            false
        }
    }

    var isSystemBlocked: Bool {
        switch self {
        case .denied, .unavailable:
            true
        case .unknown, .notDetermined, .authorized, .provisional:
            false
        }
    }
}

/// Outcome of delivering a desktop notification (primarily surfaced for Test Notification feedback).
enum DesktopNotificationDeliveryResult: Equatable, Sendable {
    case deliveredViaSystem
    case deliveredViaFloatingBanner(fallbackReason: String?)
    case failed(String)
    case suppressed
}

/// Navigation target encoded in desktop notifications and floating banners.
enum AttentionNotificationTarget: Equatable {
    case workstreamAgent(workstreamID: UUID)
    case workstreamTerminal(workstreamID: UUID, surfaceID: UUID)
    case projectTerminal(projectID: UUID, surfaceID: UUID)
    case floatingTerminal(surfaceID: UUID)

    /// Preloaded, restored and respawned surfaces all use the same identifiers.
    /// Ignore an unbound view instead of treating it as an audible agent event.
    init?(ownerID: UUID?, surfaceID: UUID?) {
        guard let ownerID, let surfaceID else { return nil }
        if ownerID == GlobalTerminalState.globalWorkstreamID {
            self = .floatingTerminal(surfaceID: surfaceID)
        } else if surfaceID == ownerID {
            self = .workstreamAgent(workstreamID: ownerID)
        } else if surfaceID == ProjectTerminal.surfaceID(for: ownerID) {
            self = .projectTerminal(projectID: ownerID, surfaceID: surfaceID)
        } else {
            self = .workstreamTerminal(workstreamID: ownerID, surfaceID: surfaceID)
        }
    }

    var workstreamID: UUID? {
        switch self {
        case let .workstreamAgent(workstreamID),
             let .workstreamTerminal(workstreamID, _):
            workstreamID
        case .projectTerminal, .floatingTerminal:
            nil
        }
    }

    var surfaceID: UUID? {
        switch self {
        case .workstreamAgent:
            nil
        case let .workstreamTerminal(_, surfaceID),
             let .projectTerminal(_, surfaceID),
             let .floatingTerminal(surfaceID):
            surfaceID
        }
    }

    var projectID: UUID? {
        switch self {
        case let .projectTerminal(projectID, _):
            projectID
        case .workstreamAgent, .workstreamTerminal, .floatingTerminal:
            nil
        }
    }
}

/// Persisted UserDefaults storage for desktop notification preferences.
enum DesktopNotificationPreferences {
    static let modeKey = "dockyard.desktopNotificationMode"
    static let deliveryKey = "dockyard.desktopNotificationDelivery"
    static let soundKey = "dockyard.desktopNotificationSound"
    static let terminalAlertsKey = "dockyard.desktopNotificationTerminalAlerts"
    static let terminalAlertSoundKey = "dockyard.desktopNotificationTerminalAlertSound"
    static let dockBounceKey = "dockyard.desktopNotificationDockBounce"
    static let dockBadgeKey = "dockyard.desktopNotificationDockBadge"
    static let mutedWorkstreamsKey = "dockyard.mutedWorkstreamIDs"

    static func mode(in defaults: UserDefaults = .standard) -> DesktopNotificationMode {
        guard let raw = defaults.string(forKey: modeKey),
              let parsed = DesktopNotificationMode(rawValue: raw)
        else {
            return .all
        }
        return parsed
    }

    static func delivery(in defaults: UserDefaults = .standard) -> DesktopNotificationDelivery {
        guard let raw = defaults.string(forKey: deliveryKey),
              let parsed = DesktopNotificationDelivery(rawValue: raw)
        else {
            return .automatic
        }
        return parsed
    }

    static func soundEnabled(in defaults: UserDefaults = .standard) -> Bool {
        if defaults.object(forKey: soundKey) == nil {
            return true
        }
        return defaults.bool(forKey: soundKey)
    }

    static func terminalAlertsEnabled(in defaults: UserDefaults = .standard) -> Bool {
        if defaults.object(forKey: terminalAlertsKey) == nil {
            return true
        }
        return defaults.bool(forKey: terminalAlertsKey)
    }

    /// Sound for non-agent terminal alerts (sub-terminals, project terminals, floating window tabs)
    /// is intentionally off by default and requires explicit opt-in.
    static func terminalAlertSoundEnabled(in defaults: UserDefaults = .standard) -> Bool {
        soundEnabled(in: defaults) && defaults.bool(forKey: terminalAlertSoundKey)
    }

    static func dockBounceEnabled(in defaults: UserDefaults = .standard) -> Bool {
        if defaults.object(forKey: dockBounceKey) == nil {
            return true
        }
        return defaults.bool(forKey: dockBounceKey)
    }

    static func dockBadgeEnabled(in defaults: UserDefaults = .standard) -> Bool {
        if defaults.object(forKey: dockBadgeKey) == nil {
            return true
        }
        return defaults.bool(forKey: dockBadgeKey)
    }

    static func mutedWorkstreamIDs(in defaults: UserDefaults = .standard) -> Set<UUID> {
        guard let raw = defaults.stringArray(forKey: mutedWorkstreamsKey) else { return [] }
        return Set(raw.compactMap { UUID(uuidString: $0) })
    }

    static func saveMutedWorkstreamIDs(_ ids: Set<UUID>, in defaults: UserDefaults = .standard) {
        let sorted = ids.map { $0.uuidString.lowercased() }.sorted()
        defaults.set(sorted, forKey: mutedWorkstreamsKey)
    }
}

/// Data model rendered inside a floating desktop notification banner.
struct DesktopNotificationBannerItem: Identifiable, Equatable, Sendable {
    let id: UUID
    let workstreamID: UUID?
    let target: AttentionNotificationTarget?
    let projectName: String
    let projectColor: ProjectColor?
    let workstreamName: String
    let title: String
    let body: String
    let kind: DesktopNotificationKind
    let codingCLI: CodingCLI?
    let createdAt: Date

    var surfaceID: UUID? {
        target?.surfaceID
    }

    init(
        id: UUID = UUID(),
        workstreamID: UUID?,
        target: AttentionNotificationTarget? = nil,
        projectName: String,
        projectColor: ProjectColor? = nil,
        workstreamName: String,
        title: String,
        body: String,
        kind: DesktopNotificationKind,
        codingCLI: CodingCLI? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.workstreamID = workstreamID
        self.target = target
        self.projectName = projectName
        self.projectColor = projectColor
        self.workstreamName = workstreamName
        self.title = title
        self.body = body
        self.kind = kind
        self.codingCLI = codingCLI
        self.createdAt = createdAt
    }
}

@MainActor
protocol DesktopNotificationBannerPresenting: AnyObject {
    func present(_ item: DesktopNotificationBannerItem, onActivate: @escaping @MainActor () -> Void)
    func dismiss(workstreamID: UUID)
    func dismiss(surfaceID: UUID)
}

extension DesktopNotificationBannerPresenting {
    func dismiss(surfaceID _: UUID) {}
}
