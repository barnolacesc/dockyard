// ABOUTME: Compact control-center popover for desktop workstream notifications.
// ABOUTME: Accessible from the sidebar status strip to switch modes, toggle cues, jump to waiting/finished workstreams, or test delivery.

import SwiftUI

struct DesktopNotificationPopoverView: View {
    let projects: [Project]
    let onSelectWorkstream: (UUID) -> Void
    let onOpenSettings: () -> Void
    let onDismiss: () -> Void

    @ObservedObject private var notifier = AgentAttentionNotifier.shared
    @EnvironmentObject private var agentStateStore: AgentStateStore
    @EnvironmentObject private var appEnv: AppEnvironment

    @AppStorage(DesktopNotificationPreferences.modeKey) private var modeRaw: String = DesktopNotificationMode.all.rawValue
    @AppStorage(DesktopNotificationPreferences.deliveryKey) private var deliveryRaw: String = DesktopNotificationDelivery.automatic.rawValue
    @AppStorage(DesktopNotificationPreferences.soundKey) private var soundEnabled: Bool = true
    @AppStorage(DesktopNotificationPreferences.dockBounceKey) private var dockBounceEnabled: Bool = true
    @AppStorage(DesktopNotificationPreferences.dockBadgeKey) private var dockBadgeEnabled: Bool = true

    private var mode: DesktopNotificationMode {
        DesktopNotificationMode(rawValue: modeRaw) ?? .all
    }

    private var delivery: DesktopNotificationDelivery {
        DesktopNotificationDelivery(rawValue: deliveryRaw) ?? .automatic
    }

    private struct ActionableItem: Identifiable {
        let id: UUID
        let projectName: String
        let projectColor: ProjectColor?
        let title: String
        let isWaiting: Bool
    }

    private var actionableItems: [ActionableItem] {
        var waiting: [ActionableItem] = []
        var finished: [ActionableItem] = []

        for project in projects {
            for ws in project.workstreams {
                let state = agentStateStore.agentState(for: ws.id)
                let title = appEnv.taskDescription(for: ws.worktreePath) ?? ws.name
                if state == .waiting {
                    waiting.append(ActionableItem(
                        id: ws.id,
                        projectName: project.name,
                        projectColor: project.color,
                        title: title,
                        isWaiting: true
                    ))
                } else if notifier.unreadCompletedWorkstreamIDs.contains(ws.id) {
                    finished.append(ActionableItem(
                        id: ws.id,
                        projectName: project.name,
                        projectColor: project.color,
                        title: title,
                        isWaiting: false
                    ))
                }
            }
        }
        return Array((waiting + finished).prefix(5))
    }

    private var channelStatusPill: (label: String, tint: Color) {
        if mode == .off {
            return (NSLocalizedString("Muted", comment: "Notification popover status pill: muted"), .secondary)
        }
        switch delivery {
        case .floatingBanner:
            return (NSLocalizedString("Floating", comment: "Notification popover status pill: floating banner"), DesignColor.statusInfo)
        case .systemOnly:
            if notifier.authorizationState.isSystemAllowed {
                return ("macOS", DesignColor.statusSuccess)
            }
            return (NSLocalizedString("Blocked", comment: "Notification popover status pill: blocked"), DesignColor.statusError)
        case .automatic:
            if notifier.authorizationState.isSystemAllowed {
                return ("macOS", DesignColor.statusSuccess)
            }
            return (NSLocalizedString("Floating", comment: "Notification popover status pill: floating banner fallback"), DesignColor.statusInfo)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header
            HStack(spacing: 8) {
                Image(systemName: mode == .off ? "bell.slash.fill" : "bell.badge.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(mode == .off ? Color.secondary : Color.accentColor)
                Text("Desktop notifications")
                    .font(.headline)
                Spacer()
                Text(channelStatusPill.label)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(channelStatusPill.tint)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(channelStatusPill.tint.opacity(0.14), in: Capsule())
            }

            // Quick Mode Picker
            Picker("", selection: $modeRaw) {
                Text("All").tag(DesktopNotificationMode.all.rawValue)
                Text("Input only").tag(DesktopNotificationMode.waitingOnly.rawValue)
                Text("Off").tag(DesktopNotificationMode.off.rawValue)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            // Quick Cue Toggles
            HStack(spacing: 6) {
                cueToggleButton(
                    icon: soundEnabled ? "speaker.wave.2.fill" : "speaker.slash",
                    label: "Sound",
                    isOn: $soundEnabled
                )
                .disabled(mode == .off)

                cueToggleButton(
                    icon: "dock.arrow.up.rectangle",
                    label: "Bounce",
                    isOn: $dockBounceEnabled
                )
                .disabled(mode == .off)

                cueToggleButton(
                    icon: "app.badge",
                    label: "Badge",
                    isOn: $dockBadgeEnabled
                )
                .onChange(of: dockBadgeEnabled) { _, _ in
                    notifier.syncDockBadge()
                }
            }

            // Actionable workstreams queue
            if !actionableItems.isEmpty {
                Divider()

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Needs attention")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        if !notifier.unreadCompletedWorkstreamIDs.isEmpty {
                            Button("Mark all read") {
                                notifier.markAllCompletedRead()
                            }
                            .buttonStyle(.link)
                            .font(.caption2)
                        }
                    }

                    ForEach(actionableItems) { item in
                        Button {
                            onDismiss()
                            onSelectWorkstream(item.id)
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: item.isWaiting ? "exclamationmark.bubble.fill" : "checkmark.circle.fill")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(item.isWaiting ? DesignColor.statusWarning : DesignColor.statusSuccess)
                                    .frame(width: 16)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.title)
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    HStack(spacing: 4) {
                                        if let color = item.projectColor {
                                            Circle()
                                                .fill(color.swiftUIColor)
                                                .frame(width: 5, height: 5)
                                        }
                                        Text(item.projectName)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer(minLength: 4)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 5)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .hoverHighlight(radius: DesignRadius.sm)
                    }
                }
            }

            // System permission hint when blocked
            if mode != .off, notifier.authorizationState.isSystemBlocked || notifier.authorizationState == .notDetermined {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: delivery == .systemOnly ? "exclamationmark.triangle.fill" : "info.circle.fill")
                        .font(.caption)
                        .foregroundStyle(delivery == .systemOnly ? DesignColor.statusError : DesignColor.statusInfo)
                        .padding(.top, 1)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(permissionHintText)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        if notifier.authorizationState == .notDetermined {
                            Button("Allow…") {
                                notifier.requestSystemAuthorization()
                            }
                            .buttonStyle(.link)
                            .font(.caption2)
                        } else {
                            Button("Open System Settings") {
                                notifier.openSystemNotificationSettings()
                            }
                            .buttonStyle(.link)
                            .font(.caption2)
                        }
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: DesignRadius.md, style: .continuous))
            }

            Divider()

            // Footer actions
            HStack {
                Button {
                    notifier.sendTestNotification()
                } label: {
                    Label("Send Test", systemImage: "paperplane")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(mode == .off)

                Spacer()

                Button {
                    onDismiss()
                    onOpenSettings()
                } label: {
                    Text("Settings…")
                        .font(.caption)
                }
                .buttonStyle(.link)
            }
        }
        .padding(14)
        .frame(width: 296)
        .onAppear {
            notifier.refreshAuthorizationState()
        }
    }

    private var permissionHintText: String {
        if delivery == .systemOnly {
            return NSLocalizedString(
                "macOS Notification Center is blocked for this build. Enable it in System Settings or switch to Automatic.",
                comment: "Popover hint when system-only delivery is blocked"
            )
        }
        return NSLocalizedString(
            "macOS Notification Center is unavailable for this build. Using floating Dockyard banners automatically.",
            comment: "Popover hint when automatic fallback banner is active"
        )
    }

    private func cueToggleButton(
        icon: String,
        label: LocalizedStringKey,
        isOn: Binding<Bool>
    ) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .medium))
                Text(label)
                    .font(.caption2.weight(.medium))
                    .lineLimit(1)
            }
            .foregroundStyle(isOn.wrappedValue ? Color.accentColor : Color.secondary)
            .frame(maxWidth: .infinity, minHeight: 28)
            .background(
                RoundedRectangle(cornerRadius: DesignRadius.sm, style: .continuous)
                    .fill(isOn.wrappedValue ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.04))
            )
            .overlay {
                RoundedRectangle(cornerRadius: DesignRadius.sm, style: .continuous)
                    .strokeBorder(isOn.wrappedValue ? Color.accentColor.opacity(0.24) : Color.primary.opacity(0.06), lineWidth: 0.75)
            }
        }
        .buttonStyle(.plain)
        .pressable()
    }
}
