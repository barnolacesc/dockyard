// ABOUTME: A movable, nonactivating Attention bar above the user's regular browser.
// ABOUTME: A preview borrows the live Coding Agent terminal only while Attention is selected.

import SwiftUI

struct AttentionPanelState: Equatable {
    private(set) var waiting: [AttentionWorkstream] = []
    private(set) var selectedID: UUID?

    var selected: AttentionWorkstream? {
        waiting.first { $0.id == selectedID }
    }

    mutating func update(_ rows: [AttentionWorkstream]) {
        waiting = rows.filter { $0.category == .needsYou }
        if selected == nil { selectedID = nil }
    }

    @discardableResult
    mutating func select(_ id: UUID?) -> Bool {
        guard id == nil || waiting.contains(where: { $0.id == id }) else { return false }
        selectedID = id
        return true
    }

    static let barHeight: CGFloat = 48

    /// Keep the drag handle in place when the queue grows or a preview expands.
    func frame(anchoredAt anchor: NSPoint?, on screen: NSRect) -> NSRect {
        let bounds = screen.insetBy(dx: 8, dy: 8)
        let barWidth: CGFloat = switch waiting.count {
        case 0: 246
        case 1: 308
        default: 508
        }
        let width = min(bounds.width, selectedID == nil ? barWidth : 628)
        let height = min(bounds.height, selectedID == nil ? Self.barHeight : 416)
        // Leave the browser toolbar and the top-right notification stack accessible.
        let topLeft = anchor ?? NSPoint(x: screen.minX + 18, y: screen.maxY - 92)
        return NSRect(
            x: min(max(topLeft.x, bounds.minX), bounds.maxX - width),
            y: max(bounds.minY, min(topLeft.y, bounds.maxY) - height),
            width: width,
            height: height
        )
    }
}

final class AttentionPanel: NSPanel {
    override var canBecomeMain: Bool {
        false
    }

    override var canBecomeKey: Bool {
        acceptsInput
    }

    var acceptsInput = false

    init() {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        title = NSLocalizedString("Floating Attention bar", comment: "")
        level = .floating
        isFloatingPanel = true
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllApplications, .canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isReleasedWhenClosed = false
        isMovable = true
        isOpaque = false
        hasShadow = true
        backgroundColor = .clear
    }
}

@MainActor
final class AttentionPanelController: NSObject, ObservableObject, NSWindowDelegate {
    static let shared = AttentionPanelController()

    @Published private(set) var state = AttentionPanelState()
    @Published private(set) var panel: AttentionPanel?
    var isPresented: Bool {
        panel != nil
    }

    private weak var surfaceCache: TerminalSurfaceCache?
    private var anchor: NSPoint?
    private var requestedFrame: NSRect?

    func show(_ rows: [AttentionWorkstream], cache: TerminalSurfaceCache) {
        if let panel {
            update(rows)
            panel.orderFrontRegardless()
            return
        }
        surfaceCache = cache
        state.update(rows)
        let panel = AttentionPanel()
        self.panel = panel
        panel.delegate = self
        position()
        let host = NSHostingView(rootView: AttentionPanelView(controller: self, cache: cache))
        host.sizingOptions = []
        panel.contentView = host
        panel.orderFrontRegardless()
    }

    func update(_ rows: [AttentionWorkstream]) {
        guard isPresented, state.waiting != rows else { return }
        let previous = state.selectedID
        state.update(rows)
        if previous != state.selectedID { syncPreview() }
        position()
    }

    @discardableResult
    func preview(_ id: UUID) -> Bool {
        guard isPresented, state.select(id) else { return false }
        position()
        syncPreview()
        return true
    }

    func collapse() {
        state.select(nil)
        syncPreview()
        position()
    }

    func dismiss() {
        guard let panel else { return }
        panel.orderOut(nil)
        panel.delegate = nil
        panel.contentView = nil
        panel.close()
        self.panel = nil
        surfaceCache = nil
        state = AttentionPanelState()
    }

    func openWorkstream() {
        guard let id = state.selectedID else { return }
        dismiss()
        DockyardWindowActivator.openWorkstream(id)
    }

    private func syncPreview() {
        guard let panel else { return }
        panel.acceptsInput = state.selectedID.flatMap { surfaceCache?.existingAgentView(for: $0) } != nil
        if panel.acceptsInput {
            panel.makeKeyAndOrderFront(nil)
        } else if panel.isKeyWindow {
            // Give the keyboard back to the foreground app when the agent resumes.
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
    }

    private func position() {
        guard let panel else { return }
        let screen = anchor.flatMap { point in NSScreen.screens.first { $0.frame.contains(point) } }
            ?? DockyardWindowActivator.mainWindow()?.screen ?? NSScreen.main
        guard let screen else { return }
        let frame = state.frame(anchoredAt: anchor, on: screen.visibleFrame)
        guard panel.frame != frame else { return }
        requestedFrame = frame
        panel.setFrame(frame, display: true)
        panel.invalidateShadow()
    }

    func windowDidMove(_: Notification) {
        guard let frame = panel?.frame, frame != requestedFrame else { return }
        anchor = NSPoint(x: frame.minX, y: frame.maxY)
    }

    func windowDidChangeScreen(_: Notification) {
        position()
    }
}

private struct AttentionPanelView: View {
    @ObservedObject var controller: AttentionPanelController
    @ObservedObject var cache: TerminalSurfaceCache

    var body: some View {
        let selected = controller.state.selected
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Image(systemName: "square.grid.3x2.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(90))
                    .frame(width: 26, height: 40)
                    .overlay { AttentionDragHandle() }
                    .help("Drag to move the bar")

                if let selected {
                    previewHeader(selected)
                } else if controller.state.waiting.isEmpty {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(DesignColor.statusSuccess)
                    Text("You're all caught up")
                        .font(.callout.weight(.medium))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                } else {
                    if controller.state.waiting.count > 1 { waitingMenu }
                    ScrollView(.horizontal) {
                        HStack(spacing: 4) {
                            ForEach(controller.state.waiting) { row in
                                Button { controller.preview(row.id) } label: {
                                    title(row)
                                        .frame(width: 170, height: 40, alignment: .leading)
                                        .padding(.horizontal, 8)
                                        .contentShape(Rectangle())
                                }
                                .pressable()
                                .hoverHighlight()
                                .help(Text(verbatim: "\(row.projectName) · \(row.workstreamName)"))
                                .accessibilityHint("Preview and reply to the Coding Agent")
                            }
                        }
                    }
                    .scrollIndicators(.never)
                }
                barButton("Close floating bar", systemImage: "xmark", action: controller.dismiss)
            }
            .padding(.horizontal, 6)
            .frame(height: AttentionPanelState.barHeight)
            if let selected {
                Divider()
                agentPreview(selected)
                    .id(selected.id)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(.thickMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(.primary.opacity(0.1))
                .allowsHitTesting(false)
        }
    }

    private var waitingMenu: some View {
        Menu {
            ForEach(controller.state.waiting) { row in
                Button { controller.preview(row.id) } label: {
                    Text(verbatim: "\(row.projectName) · \(row.workstreamName)")
                }
            }
        } label: {
            Text("\(controller.state.waiting.count)")
                .font(.callout.weight(.semibold))
                .tabularNumbers()
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .frame(minWidth: 40, minHeight: 26)
        .background(DesignColor.statusWarning.opacity(0.18), in: Capsule())
        .help("Agents waiting on you")
        .accessibilityLabel("Agents waiting on you")
        .accessibilityValue(Text("\(controller.state.waiting.count)"))
    }

    private func title(_ row: AttentionWorkstream) -> some View {
        HStack(spacing: 8) {
            CodingCLIIcon(cli: row.codingCLI, size: 16, useBrandColor: true)
            VStack(alignment: .leading, spacing: 1) {
                Text(row.displayName)
                    .font(.system(size: 12, weight: .semibold))
                Text(verbatim: row.taskDescription == nil ? row.projectName : "\(row.projectName) · \(row.workstreamName)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
        }
    }

    @ViewBuilder
    private func previewHeader(_ row: AttentionWorkstream) -> some View {
        if controller.state.waiting.count > 1 { waitingMenu }
        title(row).padding(.leading, 6)
        Spacer(minLength: 0)
        barButton("Open workstream", systemImage: "arrow.up.right.square", action: controller.openWorkstream)
        barButton("Close preview", systemImage: "chevron.up", action: controller.collapse)
    }

    private func barButton(_ label: LocalizedStringKey, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .frame(width: 40, height: 40)
        }
        .pressable()
        .hoverHighlight()
        .help(label)
        .accessibilityLabel(label)
    }

    @ViewBuilder
    private func agentPreview(_ row: AttentionWorkstream) -> some View {
        if let terminal = cache.existingAgentView(for: row.id) {
            GeometryReader { proxy in
                TerminalSurfaceHost(size: proxy.size, focus: .onAttach) { terminal }
            }
            .id(ObjectIdentifier(terminal))
            .onAppear {
                terminal.setVisible(true)
                // The nonactivating panel can be visible while the browser is the active app.
                AgentAttentionNotifier.shared.clearWorkstreamNotifications(for: row.id)
            }
            .onDisappear {
                // Navigation may have already moved this terminal back into the workspace.
                if terminal.window == nil || terminal.window is AttentionPanel { terminal.setVisible(false) }
            }
        } else {
            VStack(spacing: 12) {
                Text("Coding Agent terminal is not ready")
                    .foregroundStyle(.secondary)
                Button("Open workstream", action: controller.openWorkstream)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct AttentionDragHandle: NSViewRepresentable {
    final class Handle: NSView {
        override func acceptsFirstMouse(for _: NSEvent?) -> Bool {
            true
        }

        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }

        override func resetCursorRects() {
            addCursorRect(bounds, cursor: .openHand)
        }
    }

    func makeNSView(context _: Context) -> NSView {
        Handle()
    }

    func updateNSView(_: NSView, context _: Context) {}
}
