// ABOUTME: Native floating NSPanel and trigger button for Dockyard's persistent global terminal.
// ABOUTME: Backed by macOS WindowServer for 120fps hardware-accelerated dragging, live resizing, and state persistence.

import AppKit
import Combine
import SwiftUI

/// A floating circular button positioned at the bottom-right corner to toggle the global terminal.
struct GlobalTerminalButton: View {
    @ObservedObject var state: GlobalTerminalState
    let onToggle: () -> Void

    var body: some View {
        DraggableGlobalTerminalBubble(state: state, onToggle: onToggle)
    }
}

/// An interactive floating button that can be dragged across the screen and snaps to the borders of the Dockyard app.
struct DraggableGlobalTerminalBubble: View {
    @ObservedObject var state: GlobalTerminalState
    let onToggle: () -> Void

    @State private var dragOffset: CGSize = .zero
    @State private var isDragging: Bool = false
    @State private var isHovering: Bool = false

    private let buttonSize: CGFloat = 36
    private let padding: CGFloat = 16

    private var isActive: Bool {
        state.isOpen && !state.isMinimized
    }

    private var accessibilityLabelKey: LocalizedStringKey {
        if !state.isOpen {
            return "Open Global Terminal"
        } else if state.isMinimized {
            return "Restore Global Terminal"
        } else {
            return "Minimize Global Terminal"
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let restingOrigin = GlobalTerminalState.restingBubbleOrigin(
                for: state.bubblePosition,
                in: proxy.size,
                buttonSize: buttonSize,
                padding: padding
            )

            let minX = padding
            let maxX = max(minX, proxy.size.width - buttonSize - padding)
            let minY: CGFloat = 28
            let maxY = max(minY, proxy.size.height - buttonSize - padding)

            let currentX = min(max(restingOrigin.x + dragOffset.width, minX), maxX)
            let currentY = min(max(restingOrigin.y + dragOffset.height, minY), maxY)

            ZStack(alignment: .topLeading) {
                bubbleContent
                    .frame(width: buttonSize, height: buttonSize)
                    .contentShape(Circle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                let dist = hypot(value.translation.width, value.translation.height)
                                if dist > 3 {
                                    isDragging = true
                                }
                                dragOffset = value.translation
                            }
                            .onEnded { value in
                                let dist = hypot(value.translation.width, value.translation.height)
                                if dist < 4 {
                                    onToggle()
                                    dragOffset = .zero
                                    isDragging = false
                                } else {
                                    let droppedPoint = CGPoint(
                                        x: min(max(restingOrigin.x + value.translation.width, minX), maxX),
                                        y: min(max(restingOrigin.y + value.translation.height, minY), maxY)
                                    )
                                    let newPos = GlobalTerminalState.snapBubbleToBorder(
                                        droppedPoint: droppedPoint,
                                        in: proxy.size,
                                        buttonSize: buttonSize,
                                        padding: padding
                                    )
                                    withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) {
                                        state.saveBubblePosition(newPos)
                                        dragOffset = .zero
                                        isDragging = false
                                    }
                                }
                            }
                    )
                    .offset(x: currentX, y: currentY)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private var bubbleContent: some View {
        ZStack {
            Circle()
                .fill(.regularMaterial)
                .frame(width: buttonSize, height: buttonSize)
                .overlay(
                    Circle()
                        .strokeBorder(Color.primary.opacity(isHovering || isDragging ? 0.25 : 0.1), lineWidth: 1)
                )
                .shadow(color: .black.opacity(isDragging ? 0.3 : 0.18), radius: isDragging ? 8 : 4, y: isDragging ? 4 : 2)

            Image(systemName: isActive ? "terminal.fill" : "terminal")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(isActive ? Color.accentColor : (isHovering ? .primary : .secondary))
        }
        .overlay(alignment: .topTrailing) {
            if state.isMinimized, state.hasUnreadAlerts {
                Circle()
                    .fill(DesignColor.statusInfo)
                    .frame(width: 8, height: 8)
                    .overlay(
                        Circle()
                            .strokeBorder(Color(nsColor: .windowBackgroundColor), lineWidth: 1.5)
                    )
                    .offset(x: -1, y: 1)
            }
        }
        .frame(width: buttonSize, height: buttonSize)
        .contentShape(Circle())
        .scaleEffect(isDragging ? 1.08 : (isHovering ? 1.04 : 1.0))
        .animation(DesignMotion.interaction, value: isHovering)
        .animation(DesignMotion.interaction, value: isDragging)
        .onHover { isHovering = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabelKey)
        .accessibilityValue(state.isMinimized && state.hasUnreadAlerts ? Text("Needs attention") : Text(""))
        .accessibilityHint("Toggles the persistent floating global terminal")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onToggle() }
        .help(accessibilityLabelKey)
    }
}

/// Keep the title bar on AppKit's normal, coalesced mouse event path.
struct WindowDragHandle: NSViewRepresentable {
    func makeNSView(context _: Context) -> DragView {
        DragView()
    }

    func updateNSView(_: DragView, context _: Context) {}

    final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool {
            false
        }

        override func acceptsFirstMouse(for _: NSEvent?) -> Bool {
            true
        }

        private func screenPoint(for event: NSEvent) -> CGPoint {
            event.window?.convertPoint(toScreen: event.locationInWindow) ?? event.locationInWindow
        }

        override func mouseDown(with event: NSEvent) {
            guard let panel = window as? GlobalTerminalPanel, panel.dragContainer != nil else {
                window?.performDrag(with: event)
                return
            }
            panel.beginTitleBarDrag(at: screenPoint(for: event))
        }

        override func mouseDragged(with event: NSEvent) {
            (window as? GlobalTerminalPanel)?.dragTitleBar(to: screenPoint(for: event))
        }

        override func mouseUp(with event: NSEvent) {
            guard let panel = window as? GlobalTerminalPanel else { return }
            panel.dragTitleBar(to: screenPoint(for: event))
            panel.endTitleBarDrag()
        }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            if window !== newWindow { (window as? GlobalTerminalPanel)?.endTitleBarDrag() }
            super.viewWillMove(toWindow: newWindow)
        }
    }
}

/// An individual tab button within the floating terminal title bar.
private struct GlobalTerminalTabButton: View {
    let title: String
    let isActive: Bool
    let hasUnreadAlert: Bool
    let canClose: Bool
    let isEditing: Bool
    @Binding var draftName: String
    let onSelect: () -> Void
    let onStartRename: () -> Void
    let onCommitRename: () -> Void
    let onCancelRename: () -> Void
    let onClose: () -> Void

    @State private var isHovering = false
    @FocusState private var isTextFieldFocused: Bool

    var body: some View {
        HStack(spacing: DesignSpacing.xs) {
            HStack(spacing: DesignSpacing.xs) {
                Image(systemName: "terminal")
                    .font(.system(size: 10, weight: isActive ? .semibold : .regular))
                    .foregroundStyle(isActive ? .primary : .secondary)

                if isEditing {
                    TextField("Rename Tab", text: $draftName, prompt: Text(title))
                        .textFieldStyle(.plain)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.primary)
                        .frame(minWidth: 56, maxWidth: 150)
                        .focused($isTextFieldFocused)
                        .onSubmit {
                            onCommitRename()
                        }
                        .onExitCommand {
                            onCancelRename()
                        }
                        .onAppear {
                            isTextFieldFocused = true
                        }
                        .onChange(of: isTextFieldFocused) { _, focused in
                            if !focused {
                                onCommitRename()
                            }
                        }
                } else {
                    Text(title)
                        .font(.system(size: 11, weight: isActive ? .medium : .regular))
                        .foregroundStyle(isActive ? .primary : .secondary)
                        .lineLimit(1)
                        .accessibilityAddTraits(.isButton)
                        .accessibilityValue(hasUnreadAlert && !isActive ? Text("Needs attention") : Text(""))
                        .accessibilityAction { onSelect() }
                        .accessibilityAction(named: Text("Rename Tab")) { onStartRename() }

                    if hasUnreadAlert, !isActive {
                        Circle()
                            .fill(DesignColor.statusInfo)
                            .frame(width: 6, height: 6)
                    }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture(count: 2) {
                if !isEditing {
                    onStartRename()
                }
            }
            .onTapGesture {
                if !isEditing {
                    onSelect()
                }
            }

            if canClose, !isEditing {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.secondary)
                        .opacity(isHovering || isActive ? 1 : 0)
                        .frame(width: 14, height: 14)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close Tab")
                .help(Text("Close Tab") + Text(" (⌘W)"))
            }
        }
        .padding(.horizontal, DesignSpacing.sm)
        .frame(height: 24)
        .background(
            isActive ? Color.accentColor.opacity(0.15) : (isHovering ? Color.primary.opacity(0.06) : Color.clear),
            in: RoundedRectangle(cornerRadius: DesignRadius.sm)
        )
        .contentShape(RoundedRectangle(cornerRadius: DesignRadius.sm))
        .onHover { isHovering = $0 }
        .contextMenu {
            Button("Rename Tab") {
                onStartRename()
            }
            if canClose {
                Divider()
                Button("Close Tab", role: .destructive) {
                    onClose()
                }
            }
        }
    }
}

/// The content view hosted inside the native floating GlobalTerminalPanel NSPanel.
struct FloatingTerminalPanel: View {
    @ObservedObject var state: GlobalTerminalState
    let onClose: () -> Void
    let onMinimize: () -> Void

    @EnvironmentObject var surfaceCache: TerminalSurfaceCache
    @State private var editingTabID: UUID?
    @State private var draftTabName: String = ""

    var body: some View {
        VStack(spacing: 0) {
            titleBar
            Divider()
            if let activeID = state.activeTabID {
                PersistentTerminalView(
                    surfaceID: activeID,
                    workstreamID: GlobalTerminalState.globalWorkstreamID,
                    workingDirectory: state.workingDirectory,
                    isFocused: editingTabID == nil,
                    isSelected: { state.isOpen && state.activeTabID == activeID }
                )
                .id(activeID)
            } else {
                Color.clear
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .ignoresSafeArea()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Global Terminal")
        .onChange(of: state.tabs) { _, newTabs in
            if let editingTabID, !newTabs.contains(editingTabID) {
                self.editingTabID = nil
            }
        }
    }

    private var tabStrip: some View {
        HStack(spacing: DesignSpacing.xxs) {
            ForEach(state.tabs, id: \.self) { tabID in
                let isActive = tabID == state.activeTabID
                GlobalTerminalTabButton(
                    title: state.displayTitle(for: tabID),
                    isActive: isActive,
                    hasUnreadAlert: state.alertedTabIDs.contains(tabID),
                    canClose: state.tabs.count > 1,
                    isEditing: editingTabID == tabID,
                    draftName: $draftTabName,
                    onSelect: {
                        if editingTabID != nil {
                            commitRename()
                        }
                        state.selectTab(tabID, surfaceCache: surfaceCache)
                    },
                    onStartRename: {
                        startRename(for: tabID)
                    },
                    onCommitRename: {
                        if editingTabID == tabID { commitRename() }
                    },
                    onCancelRename: {
                        if editingTabID == tabID { editingTabID = nil }
                    },
                    onClose: {
                        if editingTabID == tabID {
                            editingTabID = nil
                        }
                        state.closeTab(tabID, surfaceCache: surfaceCache)
                    }
                )
            }

            Button(action: {
                state.addNewTab(surfaceCache: surfaceCache)
            }) {
                Image(systemName: "plus")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
                    .hoverHighlight(radius: DesignRadius.sm)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("New Tab")
            .help(Text("New Tab") + Text(" (⌘T)"))
        }
    }

    private func startRename(for tabID: UUID) {
        if state.activeTabID != tabID {
            state.selectTab(tabID, surfaceCache: surfaceCache)
        }
        draftTabName = state.customTabNames[tabID] ?? ""
        editingTabID = tabID
        GlobalTerminalWindowController.shared.makePanelKeyForEditing()
    }

    private func commitRename() {
        guard let editingTabID else { return }
        state.renameTab(editingTabID, to: draftTabName)
        self.editingTabID = nil
    }

    private var titleBar: some View {
        ZStack {
            WindowDragHandle()

            HStack(spacing: DesignSpacing.xs) {
                // An empty scroll viewport consumes drags. Only install it for overflowing tabs.
                ViewThatFits(in: .horizontal) {
                    tabStrip.fixedSize(horizontal: true, vertical: false)
                    ScrollView(.horizontal, showsIndicators: false) {
                        tabStrip
                    }
                    .scrollClipDisabled()
                }

                Spacer(minLength: 44)

                HStack(spacing: DesignSpacing.xs) {
                    Button(action: onMinimize) {
                        Image(systemName: "minus")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.secondary)
                            .frame(width: 22, height: 22)
                            .hoverHighlight(radius: DesignRadius.sm)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Minimize Global Terminal")
                    .help("Minimize")

                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.secondary)
                            .frame(width: 22, height: 22)
                            .hoverHighlight(radius: DesignRadius.sm)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close Global Terminal")
                    .help("Close")
                }
            }
            .padding(.horizontal, DesignSpacing.lg)
        }
        .frame(height: 32)
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.95))
    }
}

/// The SwiftUI title bar controls must work on the first click over another app.
final class FloatingTerminalHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for _: NSEvent?) -> Bool {
        true
    }
}

/// A specialized NSPanel that can become key to accept keyboard input in the terminal.
final class GlobalTerminalPanel: NSPanel {
    override var canBecomeKey: Bool {
        true
    }

    override var canBecomeMain: Bool {
        false
    }

    override var hidesOnDeactivate: Bool {
        get { false }
        set {}
    }

    override init(
        contentRect: NSRect,
        styleMask style: NSWindow.StyleMask,
        backing backingStoreType: NSWindow.BackingStoreType,
        defer flag: Bool
    ) {
        // Set this at creation so clicking a floating control never activates Dockyard.
        super.init(contentRect: contentRect, styleMask: style.union(.nonactivatingPanel), backing: backingStoreType, defer: flag)
        becomesKeyOnlyIfNeeded = true
        hideTrafficLights()
    }

    private struct TitleBarDrag {
        let start: CGPoint
        var pointer: CGPoint
        var origin: CGPoint
    }

    weak var dragContainer: NSWindow?
    private var drag: TitleBarDrag?
    var isDraggingTitleBar: Bool {
        drag != nil
    }

    fileprivate func beginTitleBarDrag(at pointer: CGPoint) {
        drag = TitleBarDrag(start: frame.origin, pointer: pointer, origin: frame.origin)
    }

    fileprivate func dragTitleBar(to pointer: CGPoint) {
        guard let drag, let dragContainer, pointer != drag.pointer else { return }
        let candidate = NSRect(origin: drag.origin, size: frame.size).offsetBy(
            dx: pointer.x - drag.pointer.x, dy: pointer.y - drag.pointer.y
        )
        let origin = GlobalTerminalState.clampPanelFrame(candidate, inside: dragContainer.frame).origin
        // Advance the pointer even at a boundary so reversing direction moves immediately.
        self.drag?.pointer = pointer
        self.drag?.origin = origin
        if origin != drag.origin { setFrameOrigin(origin) }
    }

    fileprivate func endTitleBarDrag() {
        guard let drag else { return }
        self.drag = nil
        guard frame.origin != drag.start else { return }
        (delegate as? GlobalTerminalWindowController)?.didFinishDragging(self)
    }

    func hideTrafficLights() {
        for buttonType in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            if let button = super.standardWindowButton(buttonType) {
                button.isHidden = true
                button.removeFromSuperview()
            }
        }
    }

    override func standardWindowButton(_: NSWindow.ButtonType) -> NSButton? {
        nil
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if firstResponder is NSTextView {
            return super.performKeyEquivalent(with: event)
        }
        if event.type == .keyDown {
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let chars = event.charactersIgnoringModifiers ?? ""

            // Cmd+T: New Tab
            if flags == .command && chars == "t" {
                GlobalTerminalWindowController.shared.addNewTab()
                return true
            }

            // Cmd+W: Close Active Tab
            if flags == .command && chars == "w" {
                GlobalTerminalWindowController.shared.closeActiveTab()
                return true
            }

            // Cmd+Shift+[ or Cmd+{ : Previous Tab
            if (flags == [.command, .shift] && chars == "[") || chars == "{" {
                GlobalTerminalWindowController.shared.selectPreviousTab()
                return true
            }

            // Cmd+Shift+] or Cmd+} : Next Tab
            if (flags == [.command, .shift] && chars == "]") || chars == "}" {
                GlobalTerminalWindowController.shared.selectNextTab()
                return true
            }

            // Cmd+1 ... Cmd+9: Switch to Tab 1..9
            if flags == .command, let num = Int(chars), num >= 1 && num <= 9 {
                GlobalTerminalWindowController.shared.selectTabAtIndex(num - 1)
                return true
            }
        }
        return super.performKeyEquivalent(with: event)
    }
}

/// Coordinates the lifecycle and synchronization of the native floating NSPanel for Dockyard.
@MainActor
final class GlobalTerminalWindowController: NSObject, NSWindowDelegate {
    static let shared = GlobalTerminalWindowController()

    private(set) var panel: GlobalTerminalPanel?
    private var state: GlobalTerminalState?
    private var surfaceCache: TerminalSurfaceCache?
    private var cancellables = Set<AnyCancellable>()

    var isPanelKeyWindow: Bool {
        panel?.isKeyWindow == true
    }

    var focusedTabID: UUID? {
        guard let state, state.isOpen, !state.isMinimized,
              let panel, panel.isVisible, panel.isKeyWindow
        else { return nil }
        return state.activeTabID
    }

    func tabDisplayTitle(for surfaceID: UUID) -> String? {
        guard let state, state.tabs.contains(surfaceID) else { return nil }
        return state.displayTitle(for: surfaceID)
    }

    func markTabAlerted(_ surfaceID: UUID) {
        state?.markTabAlerted(surfaceID)
    }

    func makePanelKeyForEditing() {
        panel?.makeKeyAndOrderFront(nil)
    }

    func focusTab(_ surfaceID: UUID) {
        guard let state, state.revealTabForAlert(surfaceID, surfaceCache: surfaceCache) else { return }
        AgentAttentionNotifier.shared.clearSurfaceNotifications(for: surfaceID)
        NSApp.activate(ignoringOtherApps: true)
        panel?.makeKeyAndOrderFront(nil)
    }

    func addNewTab() {
        guard let state else { return }
        state.addNewTab(surfaceCache: surfaceCache)
    }

    func closeActiveTab() {
        guard let state else { return }
        state.closeActiveTab(surfaceCache: surfaceCache)
    }

    func selectNextTab() {
        guard let state else { return }
        state.selectNextTab(surfaceCache: surfaceCache)
    }

    func selectPreviousTab() {
        guard let state else { return }
        state.selectPreviousTab(surfaceCache: surfaceCache)
    }

    func selectTabAtIndex(_ index: Int) {
        guard let state else { return }
        state.selectTabAtIndex(index, surfaceCache: surfaceCache)
    }

    func setup(state: GlobalTerminalState, surfaceCache: TerminalSurfaceCache) {
        self.state = state
        self.surfaceCache = surfaceCache

        cancellables.removeAll()

        Publishers.CombineLatest3(state.$isOpen, state.$isMinimized, state.$activeTabID)
            .receive(on: RunLoop.main)
            .sink { [weak self] isOpen, isMinimized, activeTabID in
                self?.syncWindowState(isOpen: isOpen, isMinimized: isMinimized, activeTabID: activeTabID)
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .toggleTerminal)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self, self.isPanelKeyWindow else { return }
                self.addNewTab()
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .closeTerminal)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self, self.isPanelKeyWindow else { return }
                self.closeActiveTab()
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .prevTab)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self, self.isPanelKeyWindow else { return }
                self.selectPreviousTab()
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .nextTab)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self, self.isPanelKeyWindow else { return }
                self.selectNextTab()
            }
            .store(in: &cancellables)
    }

    func syncWindowState(isOpen: Bool, isMinimized: Bool, activeTabID: UUID?) {
        guard let state, let surfaceCache else { return }

        if isOpen, !isMinimized, activeTabID != nil {
            showPanel(state: state, surfaceCache: surfaceCache)
            if let activeTabID, focusedTabID == activeTabID {
                state.clearTabAlert(activeTabID)
                AgentAttentionNotifier.shared.clearSurfaceNotifications(for: activeTabID)
            }
        } else {
            hidePanel()
        }
    }

    func findMainWindow() -> NSWindow? {
        if let window = NSApp.windows.first(where: { !($0 is NSPanel) && $0.isVisible && $0.identifier?.rawValue == "main" }) {
            return window
        }
        if let mainWindow = NSApp.mainWindow, !(mainWindow is NSPanel) {
            return mainWindow
        }
        return NSApp.windows.first(where: { !($0 is NSPanel) && $0.canBecomeKey })
    }

    fileprivate func didFinishDragging(_ panel: GlobalTerminalPanel) {
        state?.savePosition(panel.frame.origin)
    }

    private var mainWindowObservers: [NSObjectProtocol] = []
    private var lastMainWindowFrame: NSRect?

    func observeMainWindow(_ mainWindow: NSWindow) {
        clearMainWindowObservers()
        panel?.dragContainer = mainWindow
        lastMainWindowFrame = mainWindow.frame

        let center = NotificationCenter.default
        mainWindowObservers.append(
            center.addObserver(forName: NSWindow.didMoveNotification, object: mainWindow, queue: .main) { [weak self] _ in
                self?.mainWindowDidMove(mainWindow)
            }
        )
        mainWindowObservers.append(
            center.addObserver(forName: NSWindow.didResizeNotification, object: mainWindow, queue: .main) { [weak self] _ in
                self?.mainWindowDidResize(mainWindow)
            }
        )
        mainWindowObservers.append(
            center.addObserver(forName: NSWindow.didMiniaturizeNotification, object: mainWindow, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.hidePanel() }
            }
        )
        mainWindowObservers.append(
            center.addObserver(forName: NSWindow.didDeminiaturizeNotification, object: mainWindow, queue: .main) { [weak self] _ in
                guard let self, let state = self.state, state.isOpen, !state.isMinimized else { return }
                self.panel?.orderFrontRegardless()
            }
        )
    }

    private func clearMainWindowObservers() {
        for observer in mainWindowObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        mainWindowObservers.removeAll()
    }

    private func mainWindowDidMove(_ mainWindow: NSWindow) {
        guard let panel else { return }
        let currentFrame = mainWindow.frame
        if let lastFrame = lastMainWindowFrame {
            let dx = currentFrame.origin.x - lastFrame.origin.x
            let dy = currentFrame.origin.y - lastFrame.origin.y
            if dx != 0 || dy != 0 {
                var newFrame = panel.frame.offsetBy(dx: dx, dy: dy)
                newFrame = GlobalTerminalState.clampPanelFrame(newFrame, inside: currentFrame)
                panel.setFrame(newFrame, display: true)
                state?.savePosition(newFrame.origin)
            }
        }
        lastMainWindowFrame = currentFrame
    }

    private func mainWindowDidResize(_ mainWindow: NSWindow) {
        guard let panel else { return }
        let currentFrame = mainWindow.frame
        let clamped = GlobalTerminalState.clampPanelFrame(panel.frame, inside: currentFrame)
        if clamped != panel.frame {
            panel.setFrame(clamped, display: true)
            state?.saveSize(clamped.size)
            state?.savePosition(clamped.origin)
        }
        lastMainWindowFrame = currentFrame
    }

    private func showPanel(state: GlobalTerminalState, surfaceCache: TerminalSurfaceCache) {
        if panel == nil {
            createPanel(state: state, surfaceCache: surfaceCache)
        }

        guard let panel else { return }
        if let mainWindow = findMainWindow() {
            observeMainWindow(mainWindow)
            let clamped = GlobalTerminalState.clampPanelFrame(panel.frame, inside: mainWindow.frame)
            if clamped != panel.frame {
                panel.setFrame(clamped, display: true)
            }
        }
        if let activeTabID = state.activeTabID {
            surfaceCache.setSurfaceAlwaysVisible(activeTabID, isAlwaysVisible: true)
        }
        panel.orderFrontRegardless()
        panel.makeKeyAndOrderFront(nil)
    }

    private func hidePanel() {
        panel?.endTitleBarDrag()
        panel?.orderOut(nil)
    }

    private func createPanel(state: GlobalTerminalState, surfaceCache: TerminalSurfaceCache) {
        let initialSize = state.size ?? CGSize(
            width: GlobalTerminalState.defaultWidth,
            height: GlobalTerminalState.defaultHeight
        )

        var targetRect = NSRect(origin: .zero, size: initialSize)
        if let savedPos = state.position {
            targetRect.origin = savedPos
        }

        if let mainWindow = findMainWindow() {
            let mainFrame = mainWindow.frame
            let clampedSize = CGSize(
                width: min(initialSize.width, max(GlobalTerminalState.minWidth, mainFrame.width - GlobalTerminalState.padding * 2)),
                height: min(initialSize.height, max(GlobalTerminalState.minHeight, mainFrame.height - GlobalTerminalState.padding * 2))
            )
            let x = max(mainFrame.minX + GlobalTerminalState.padding, mainFrame.maxX - clampedSize.width - GlobalTerminalState.padding - 12)
            let y = max(mainFrame.minY + GlobalTerminalState.padding, mainFrame.minY + 48)
            let candidateRect = NSRect(origin: state.position ?? CGPoint(x: x, y: y), size: clampedSize)
            targetRect = GlobalTerminalState.clampPanelFrame(candidateRect, inside: mainFrame)
        } else if let screen = NSScreen.main ?? NSScreen.screens.first {
            let screenRect = screen.visibleFrame
            let x = screenRect.maxX - initialSize.width - 24
            let y = screenRect.minY + 48
            targetRect.origin = CGPoint(x: x, y: y)
        } else {
            targetRect.origin = CGPoint(x: 100, y: 100)
        }

        let panel = GlobalTerminalPanel(
            contentRect: targetRect,
            styleMask: [
                .titled,
                .resizable,
                .fullSizeContentView,
            ],
            backing: .buffered,
            defer: false
        )

        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.titlebarSeparatorStyle = .none
        panel.isReleasedWhenClosed = false
        panel.minSize = NSSize(width: GlobalTerminalState.minWidth, height: GlobalTerminalState.minHeight)
        panel.hasShadow = true
        panel.backgroundColor = .windowBackgroundColor
        panel.delegate = self

        panel.hideTrafficLights()

        // AppKit closes even hidden panels on quit. Only the explicit close controls
        // may forget the tabs and end their shells, never a window teardown callback.
        let contentView = FloatingTerminalPanel(
            state: state,
            onClose: { [weak self, weak state] in
                guard let state, let self else { return }
                state.close(surfaceCache: self.surfaceCache)
            },
            onMinimize: { [weak self, weak state] in
                guard let state, let self else { return }
                state.minimize(surfaceCache: self.surfaceCache)
            }
        )
        .environmentObject(surfaceCache)

        // The panel owns its saved size and minimum bounds. Asking SwiftUI to
        // resize it around the temporary loading view can loop during restoration.
        let host = FloatingTerminalHostingView(rootView: contentView)
        host.sizingOptions = []
        panel.contentView = host
        self.panel = panel
    }

    // MARK: - NSWindowDelegate

    func windowDidBecomeKey(_: Notification) {
        guard let state, let activeTabID = state.activeTabID else { return }
        state.clearTabAlert(activeTabID)
        AgentAttentionNotifier.shared.clearSurfaceNotifications(for: activeTabID)
    }

    func windowWillResize(_: NSWindow, to frameSize: NSSize) -> NSSize {
        guard let mainWindow = findMainWindow() else { return frameSize }
        let maxW = max(GlobalTerminalState.minWidth, mainWindow.frame.width - GlobalTerminalState.padding * 2)
        let maxH = max(GlobalTerminalState.minHeight, mainWindow.frame.height - GlobalTerminalState.padding * 2)
        return NSSize(width: min(frameSize.width, maxW), height: min(frameSize.height, maxH))
    }

    func windowDidMove(_ notification: Notification) {
        guard let panel = notification.object as? GlobalTerminalPanel, !panel.isDraggingTitleBar else { return }
        if let mainWindow = panel.dragContainer ?? findMainWindow() {
            let clamped = GlobalTerminalState.clampPanelFrame(panel.frame, inside: mainWindow.frame)
            if clamped != panel.frame {
                panel.setFrame(clamped, display: true)
            }
        }
        state?.savePosition(panel.frame.origin)
    }

    func windowDidResize(_: Notification) {
        guard let panel else { return }
        if let mainWindow = findMainWindow() {
            let clamped = GlobalTerminalState.clampPanelFrame(panel.frame, inside: mainWindow.frame)
            if clamped != panel.frame {
                panel.setFrame(clamped, display: true)
            }
        }
        state?.saveSize(panel.frame.size)
        state?.savePosition(panel.frame.origin)
    }
}
