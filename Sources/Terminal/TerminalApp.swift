// ABOUTME: Singleton that owns the ghostty_app_t lifecycle and runtime callbacks.
// ABOUTME: All terminal surfaces are created through this app instance.

import Cocoa
import os

private let logger = Logger(subsystem: "dockyard", category: "terminal-app")

@MainActor
protocol TerminalSurfaceLifecycleTarget: AnyObject, Sendable {
    var hasLiveSurface: Bool { get }
    func surfaceClosed()
}

extension TerminalView: TerminalSurfaceLifecycleTarget {
    var hasLiveSurface: Bool { surface != nil }
}

/// Resolves the surface view synchronously while Ghostty still guarantees `userdata` is alive,
/// then hops to the main queue with a weak reference so deallocated or destroyed views are ignored.
func scheduleTerminalSurfaceClose<View: TerminalSurfaceLifecycleTarget>(
    _ userdata: UnsafeMutableRawPointer?,
    as _: View.Type = TerminalView.self,
    enqueue: (@escaping @MainActor @Sendable () -> Void) -> Void = { block in
        DispatchQueue.main.async { block() }
    }
) {
    guard let userdata else { return }
    let surfaceView = Unmanaged<View>.fromOpaque(userdata).takeUnretainedValue()
    enqueue { [weak surfaceView] in
        guard let surfaceView, surfaceView.hasLiveSurface else { return }
        surfaceView.surfaceClosed()
    }
}

/// Runs a main-actor action against a surface view only if it is still alive and owns a live surface.
func scheduleTerminalSurfaceAction<View: TerminalSurfaceLifecycleTarget>(
    for view: View?,
    enqueue: (@escaping @MainActor @Sendable () -> Void) -> Void = { block in
        DispatchQueue.main.async { block() }
    },
    action: @escaping @MainActor @Sendable (View) -> Void
) {
    guard let view else { return }
    enqueue { [weak view] in
        guard let view, view.hasLiveSurface else { return }
        action(view)
    }
}

private func handleTerminalWakeup(_ userdata: UnsafeMutableRawPointer?) {
    guard let userdata else { return }
    let userdataBits = UInt(bitPattern: userdata)
    DispatchQueue.main.async {
        let userdata = UnsafeMutableRawPointer(bitPattern: userdataBits)!
        let app = Unmanaged<TerminalApp>.fromOpaque(userdata).takeUnretainedValue()
        app.tick()
    }
}

private func handleTerminalAction(
    _: UnsafeMutableRawPointer?,
    _ target: ghostty_target_s,
    _ action: ghostty_action_s
) -> Bool {
    switch action.tag {
    case GHOSTTY_ACTION_RELOAD_CONFIG:
        let soft = action.action.reload_config.soft
        if soft {
            if target.tag == GHOSTTY_TARGET_APP {
                DispatchQueue.main.async {
                    guard let app = TerminalApp.shared.app,
                          let config = TerminalApp.shared.config else { return }
                    ghostty_app_update_config(app, config)
                }
            } else if target.tag == GHOSTTY_TARGET_SURFACE {
                guard let surface = target.target.surface,
                      let view = TerminalView.view(for: surface) else { return true }
                scheduleTerminalSurfaceAction(for: view) { liveView in
                    guard let surface = liveView.surface,
                          let config = TerminalApp.shared.config else { return }
                    ghostty_surface_update_config(surface, config)
                }
            }
        }
        return true
    default:
        break
    }

    guard target.tag == GHOSTTY_TARGET_SURFACE else { return false }
    switch action.tag {
    case GHOSTTY_ACTION_SET_TITLE:
        guard let cstr = action.action.set_title.title else { return false }
        let title = String(cString: cstr)
        guard let view = TerminalView.view(for: target.target.surface),
              let wsID = view.workstreamID else { return false }
        var userInfo: [AnyHashable: Any] = ["title": title]
        if let surfaceID = view.surfaceID {
            userInfo["surfaceID"] = surfaceID
        }
        DispatchQueue.main.async {
            NotificationCenter.default.post(
                name: .terminalTitleChanged,
                object: wsID,
                userInfo: userInfo
            )
        }
        return true
    case GHOSTTY_ACTION_DESKTOP_NOTIFICATION:
        let notification = action.action.desktop_notification
        let title = notification.title.map { String(cString: $0) } ?? ""
        let body = notification.body.map { String(cString: $0) } ?? ""
        guard let view = TerminalView.view(for: target.target.surface) else { return false }
        scheduleTerminalSurfaceAction(for: view) { live in
            guard let source = AttentionNotificationTarget(ownerID: live.workstreamID, surfaceID: live.surfaceID) else { return }
            AgentAttentionNotifier.shared.notifyTerminalNotification(source: source, title: title, body: body)
        }
        return true
    case GHOSTTY_ACTION_RING_BELL:
        guard let view = TerminalView.view(for: target.target.surface) else { return false }
        scheduleTerminalSurfaceAction(for: view) { live in
            guard let source = AttentionNotificationTarget(ownerID: live.workstreamID, surfaceID: live.surfaceID) else { return }
            AgentAttentionNotifier.shared.notifyTerminalBell(source: source)
        }
        return true
    case GHOSTTY_ACTION_SHOW_CHILD_EXITED:
        let exitCode = action.action.child_exited.exit_code
        guard let view = TerminalView.view(for: target.target.surface),
              let wsID = view.workstreamID else { return false }
        scheduleTerminalSurfaceAction(for: view) { liveView in
            NotificationCenter.default.post(
                name: .terminalChildExited,
                object: wsID,
                userInfo: ["exitCode": Int32(exitCode), "surfaceView": liveView]
            )
        }
        return true
    case GHOSTTY_ACTION_OPEN_URL:
        let openUrl = action.action.open_url
        guard let cstr = openUrl.url else { return false }
        let urlString = String(cString: cstr)
        guard let url = URL(string: urlString) ?? URL(string: urlString.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "") else {
            return false
        }
        let wsID = TerminalView.view(for: target.target.surface)?.workstreamID
        DispatchQueue.main.async {
            LinkOpener.open(url: url, workstreamID: wsID)
        }
        return true
    default:
        return false
    }
}

private func readTerminalClipboard(
    _ userdata: UnsafeMutableRawPointer?,
    _: ghostty_clipboard_e,
    _ state: UnsafeMutableRawPointer?
) -> Bool {
    guard let userdata else { return false }
    guard let state else { return false }
    let userdataBits = UInt(bitPattern: userdata)
    let stateBits = UInt(bitPattern: state)

    if Thread.isMainThread {
        return completeClipboardRead(userdataBits: userdataBits, stateBits: stateBits)
    }
    return DispatchQueue.main.sync {
        completeClipboardRead(userdataBits: userdataBits, stateBits: stateBits)
    }
}

private func writeTerminalClipboard(
    _: UnsafeMutableRawPointer?,
    _: ghostty_clipboard_e,
    _ content: UnsafePointer<ghostty_clipboard_content_s>?,
    _ len: Int,
    _: Bool
) {
    guard let content, len > 0 else { return }
    let entries = (0 ..< len).compactMap { index -> String? in
        let item = content[index]
        guard let mime = item.mime, let data = item.data else { return nil }
        let mimeStr = String(cString: mime)
        guard mimeStr == "text/plain" else { return nil }
        return String(cString: data)
    }
    guard let plainText = entries.first else { return }

    if Thread.isMainThread {
        writeClipboardText(plainText)
    } else {
        DispatchQueue.main.sync {
            writeClipboardText(plainText)
        }
    }
}

private func closeTerminalSurface(
    _ userdata: UnsafeMutableRawPointer?,
    _: Bool
) {
    scheduleTerminalSurfaceClose(userdata)
}

private func completeClipboardRead(userdataBits: UInt, stateBits: UInt) -> Bool {
    let userdata = UnsafeMutableRawPointer(bitPattern: userdataBits)!
    let state = UnsafeMutableRawPointer(bitPattern: stateBits)!
    let surfaceView = Unmanaged<TerminalView>.fromOpaque(userdata).takeUnretainedValue()
    guard MainActor.assumeIsolated({ surfaceView.inputSurface != nil }),
          let surface = surfaceView.surface,
          let str = NSPasteboard.general.string(forType: .string) else { return false }
    str.withCString { cstr in
        ghostty_surface_complete_clipboard_request(surface, cstr, state, true)
    }
    return true
}

private func writeClipboardText(_ plainText: String) {
    let pasteboard = NSPasteboard.general
    pasteboard.clearContents()
    pasteboard.setString(plainText, forType: .string)
}

@MainActor
final class TerminalApp {
    static let shared = TerminalApp()

    private(set) nonisolated(unsafe) var app: ghostty_app_t?
    private(set) nonisolated(unsafe) var config: ghostty_config_t?
    private var appearanceObserver: NSKeyValueObservation?

    /// Initializes the Ghostty terminal application and runtime configuration.
    ///
    /// Skips initialization when running under XCTest to prevent dereferencing uninitialized engine structures.
    private init() {
        guard !isRunningXCTest() else { return }

        // Create config
        guard let config = ghostty_config_new() else {
            logger.error("ghostty_config_new failed")
            return
        }
        ghostty_config_load_default_files(config)
        // A restart while the display sleeps can leave Core Video with no active
        // display link. Ghostty then rejects even the hidden clients used to reconnect.
        var displayCount: UInt32 = 0
        if CGGetActiveDisplayList(0, nil, &displayCount) == .success, displayCount == 0,
           let path = Bundle.main.path(forResource: "ghostty-no-display", ofType: "conf")
        {
            ghostty_config_load_file(config, path)
        }
        ghostty_config_finalize(config)

        // Create runtime config with callbacks
        var runtimeConfig = ghostty_runtime_config_s(
            userdata: Unmanaged.passUnretained(self).toOpaque(),
            supports_selection_clipboard: false,
            wakeup_cb: handleTerminalWakeup,
            action_cb: handleTerminalAction,
            read_clipboard_cb: readTerminalClipboard,
            confirm_read_clipboard_cb: nil,
            write_clipboard_cb: writeTerminalClipboard,
            close_surface_cb: closeTerminalSurface
        )

        guard let app = ghostty_app_new(&runtimeConfig, config) else {
            logger.error("ghostty_app_new failed")
            ghostty_config_free(config)
            return
        }
        self.app = app
        self.config = config

        // Defer focus setup until NSApp exists
        DispatchQueue.main.async { [weak self] in
            guard let self, let app = self.app else { return }
            if let nsApp = NSApp {
                ghostty_app_set_focus(app, nsApp.isActive)
            }
        }

        // Sync terminal color scheme with system appearance so conditional
        // themes (e.g. "light:X,dark:Y") switch automatically.
        appearanceObserver = NSApplication.shared.observe(
            \.effectiveAppearance,
            options: [.new, .initial]
        ) { [weak self] _, _ in
            DispatchQueue.main.async {
                guard let app = self?.app else { return }
                let scheme: ghostty_color_scheme_e = NSApplication.shared.effectiveAppearance.isDark
                    ? GHOSTTY_COLOR_SCHEME_DARK
                    : GHOSTTY_COLOR_SCHEME_LIGHT
                ghostty_app_set_color_scheme(app, scheme)
                for (ptr, _) in TerminalView.surfaceRegistry {
                    ghostty_surface_set_color_scheme(ptr, scheme)
                }
            }
        }

        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let app = self?.app else { return }
            ghostty_app_set_focus(app, true)
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let app = self?.app else { return }
            ghostty_app_set_focus(app, false)
        }
    }

    fileprivate func tick() {
        guard let app else { return }
        ghostty_app_tick(app)
    }

    deinit {
        if let app {
            ghostty_app_free(app)
        }
        if let config {
            ghostty_config_free(config)
        }
    }
}
