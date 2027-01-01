// ABOUTME: Native floating NSPanel notification banners for desktop workstream alerts.
// ABOUTME: Floats cleanly in the top-right corner across Spaces without stealing focus and routes clicks to the workstream.

import AppKit
import SwiftUI

private final class DesktopNotificationBannerPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 412, height: 140),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isMovableByWindowBackground = false
        ignoresMouseEvents = false
    }
}

@MainActor
final class DesktopNotificationBannerController: ObservableObject, DesktopNotificationBannerPresenting {
    static let shared = DesktopNotificationBannerController()

    struct Entry: Identifiable, Equatable {
        let item: DesktopNotificationBannerItem
        var id: UUID { item.id }
    }

    static let cardWidth: CGFloat = 356
    static let estimatedCardHeight: CGFloat = 104
    static let cardSpacing: CGFloat = 10
    static let shadowInset: CGFloat = 24
    static let screenMargin: CGFloat = 14
    private static let maxVisibleBanners = 3
    private static let defaultAutoDismissSeconds: TimeInterval = 7.0
    private static let postHoverDismissSeconds: TimeInterval = 3.0

    @Published private(set) var entries: [Entry] = []

    private var panel: DesktopNotificationBannerPanel?
    private var actions: [UUID: @MainActor () -> Void] = [:]
    private var dismissTasks: [UUID: Task<Void, Never>] = [:]
    private var hoveredIDs = Set<UUID>()

    func present(_ item: DesktopNotificationBannerItem, onActivate: @escaping @MainActor () -> Void) {
        guard !isRunningXCTest() else { return }

        if let surfaceID = item.surfaceID {
            let duplicateIDs = entries.filter { $0.item.surfaceID == surfaceID }.map(\.id)
            for duplicateID in duplicateIDs {
                removeState(for: duplicateID)
            }
        } else if let workstreamID = item.workstreamID {
            let duplicateIDs = entries.filter { $0.item.surfaceID == nil && $0.item.workstreamID == workstreamID }.map(\.id)
            for duplicateID in duplicateIDs {
                removeState(for: duplicateID)
            }
        }

        actions[item.id] = onActivate
        entries.insert(Entry(item: item), at: 0)

        while entries.count > Self.maxVisibleBanners, let oldest = entries.last {
            removeState(for: oldest.id)
        }

        scheduleAutoDismiss(for: item.id, delay: Self.defaultAutoDismissSeconds)
        ensurePanelAndPosition()
    }

    func dismiss(id: UUID) {
        removeState(for: id)
        if entries.isEmpty {
            panel?.orderOut(nil)
        } else {
            ensurePanelAndPosition()
        }
    }

    func dismiss(workstreamID: UUID) {
        let matchingIDs = entries.filter {
            $0.item.workstreamID == workstreamID && $0.item.surfaceID == nil
        }.map(\.id)
        guard !matchingIDs.isEmpty else { return }
        for id in matchingIDs {
            removeState(for: id)
        }
        if entries.isEmpty {
            panel?.orderOut(nil)
        } else {
            ensurePanelAndPosition()
        }
    }

    func dismiss(surfaceID: UUID) {
        let matchingIDs = entries.filter { $0.item.surfaceID == surfaceID }.map(\.id)
        guard !matchingIDs.isEmpty else { return }
        for id in matchingIDs {
            removeState(for: id)
        }
        if entries.isEmpty {
            panel?.orderOut(nil)
        } else {
            ensurePanelAndPosition()
        }
    }

    func activate(id: UUID) {
        let action = actions[id]
        dismiss(id: id)
        action?()
    }

    func setHovered(_ hovered: Bool, id: UUID) {
        if hovered {
            hoveredIDs.insert(id)
            dismissTasks[id]?.cancel()
            dismissTasks.removeValue(forKey: id)
        } else {
            hoveredIDs.remove(id)
            if entries.contains(where: { $0.id == id }) {
                scheduleAutoDismiss(for: id, delay: Self.postHoverDismissSeconds)
            }
        }
    }

    private func removeState(for id: UUID) {
        dismissTasks[id]?.cancel()
        dismissTasks.removeValue(forKey: id)
        actions.removeValue(forKey: id)
        hoveredIDs.remove(id)
        entries.removeAll { $0.id == id }
    }

    private func scheduleAutoDismiss(for id: UUID, delay: TimeInterval) {
        dismissTasks[id]?.cancel()
        dismissTasks[id] = Task { @MainActor [weak self] in
            let nanoseconds = UInt64(max(0.1, delay) * 1_000_000_000)
            try? await Task.sleep(nanoseconds: nanoseconds)
            guard !Task.isCancelled, let self else { return }
            guard !self.hoveredIDs.contains(id) else { return }
            self.dismiss(id: id)
        }
    }

    private func ensurePanelAndPosition() {
        let activePanel: DesktopNotificationBannerPanel
        if let existing = panel {
            activePanel = existing
        } else {
            let created = DesktopNotificationBannerPanel()
            let hostingView = NSHostingView(rootView: DesktopNotificationStackView(controller: self))
            hostingView.sizingOptions = []
            created.contentView = hostingView
            panel = created
            activePanel = created
        }

        let targetScreen = screenForMouseLocation() ?? NSScreen.main ?? NSScreen.screens.first
        guard let visibleFrame = targetScreen?.visibleFrame else { return }

        let count = max(1, entries.count)
        let stackHeight = CGFloat(count) * Self.estimatedCardHeight
            + CGFloat(max(0, count - 1)) * Self.cardSpacing
        let panelWidth = Self.cardWidth + Self.shadowInset * 2
        let panelHeight = stackHeight + Self.shadowInset * 2

        let originX = visibleFrame.maxX - panelWidth + Self.shadowInset - Self.screenMargin
        let originY = visibleFrame.maxY - panelHeight + Self.shadowInset - Self.screenMargin

        activePanel.setFrame(
            NSRect(x: originX, y: originY, width: panelWidth, height: panelHeight),
            display: true
        )
        activePanel.orderFrontRegardless()
    }

    private func screenForMouseLocation() -> NSScreen? {
        let mouseLocation = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) })
    }
}

private struct DesktopNotificationStackView: View {
    @ObservedObject var controller: DesktopNotificationBannerController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .trailing, spacing: DesktopNotificationBannerController.cardSpacing) {
            ForEach(controller.entries) { entry in
                DesktopNotificationCardView(
                    item: entry.item,
                    onActivate: { controller.activate(id: entry.id) },
                    onDismiss: { controller.dismiss(id: entry.id) },
                    onHoverChanged: { hovered in controller.setHovered(hovered, id: entry.id) }
                )
                .transition(
                    reduceMotion
                        ? .opacity
                        : .asymmetric(
                            insertion: .move(edge: .trailing).combined(with: .opacity),
                            removal: .offset(y: -6).combined(with: .opacity)
                        )
                )
            }
            Spacer(minLength: 0)
        }
        .padding(DesktopNotificationBannerController.shadowInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        .animation(reduceMotion ? nil : DesignMotion.emphasis, value: controller.entries.map(\.id))
    }
}

private struct DesktopNotificationCardView: View {
    let item: DesktopNotificationBannerItem
    let onActivate: () -> Void
    let onDismiss: () -> Void
    let onHoverChanged: (Bool) -> Void

    @State private var isHovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var accentColor: Color {
        switch item.kind {
        case .waiting: DesignColor.statusWarning
        case .completed: DesignColor.statusSuccess
        case .error: DesignColor.statusError
        case .terminal: DesignColor.statusInfo
        case .test: Color.accentColor
        }
    }

    private var symbolName: String {
        switch item.kind {
        case .waiting: "exclamationmark.bubble.fill"
        case .completed: "checkmark.circle.fill"
        case .error: "exclamationmark.triangle.fill"
        case .terminal: "terminal.fill"
        case .test: "bell.badge.fill"
        }
    }

    private var actionLabel: LocalizedStringKey {
        (item.workstreamID != nil || item.target != nil) ? "Open" : "Show"
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Button(action: onActivate) {
                HStack(alignment: .center, spacing: 10) {
                    // Concentric inner radius: outer 16pt - padding 10pt = 6pt (DesignRadius.sm)
                    ZStack {
                        RoundedRectangle(cornerRadius: DesignRadius.sm, style: .continuous)
                            .fill(accentColor.opacity(0.14))
                        Image(systemName: symbolName)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(accentColor)
                    }
                    .frame(width: 36, height: 36)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            if let color = item.projectColor {
                                Circle()
                                    .fill(color.swiftUIColor)
                                    .frame(width: 6, height: 6)
                            }
                            Text(item.projectName)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            if let cli = item.codingCLI {
                                CodingCLIIcon(cli: cli, size: 10, useBrandColor: true)
                            }
                            Spacer(minLength: 4)
                            if isHovering {
                                Text(actionLabel)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Color.accentColor)
                            }
                        }

                        if !item.workstreamName.isEmpty, item.workstreamName != item.projectName {
                            Text(item.workstreamName)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                        }

                        Text(item.body)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.trailing, 28)
                }
                .padding(10)
                .frame(width: DesktopNotificationBannerController.cardWidth, alignment: .leading)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.primary.opacity(isHovering ? 0.16 : 0.09), lineWidth: 0.75)
                }
                .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)
            .pressable()
            .accessibilityHint(NSLocalizedString("Open workstream", comment: "Attention row accessibility hint"))

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .background(
                        Circle()
                            .fill(Color.primary.opacity(isHovering ? 0.09 : 0.04))
                    )
                    .frame(width: 34, height: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, 5)
            .padding(.trailing, 5)
            .accessibilityLabel(Text("Dismiss notification"))
        }
        .shadow(color: .black.opacity(0.20), radius: 16, x: 0, y: 8)
        .shadow(color: .black.opacity(0.08), radius: 3, x: 0, y: 1)
        .onHover { hovering in
            isHovering = hovering
            onHoverChanged(hovering)
        }
        .animation(reduceMotion ? nil : DesignMotion.interaction, value: isHovering)
    }
}
