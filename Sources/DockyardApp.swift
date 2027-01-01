// ABOUTME: Main application entry point.
// ABOUTME: Initializes the ghostty terminal engine and presents the main window.

import os
import Sparkle
import SwiftUI
import UserNotifications

private let logger = Logger(subsystem: "dockyard", category: "app")

protocol NotificationAuthorizationRequesting {
    func requestAuthorization(
        options: UNAuthorizationOptions,
        completionHandler: @escaping @Sendable (Bool, (any Error)?) -> Void
    )
}

extension UNUserNotificationCenter: NotificationAuthorizationRequesting {}

extension Notification.Name {
    static let openDirectory = Notification.Name("dockyard.openDirectory")
    static let openSettings = Notification.Name("dockyard.openSettings")
    static let openHelp = Notification.Name("dockyard.openHelp")
    static let switchToProject = Notification.Name("dockyard.switchToProject")
    static let toggleSidebar = Notification.Name("dockyard.toggleSidebar")
    static let toggleSidebarWidth = Notification.Name("dockyard.toggleSidebarWidth")
    static let switchByNumber = Notification.Name("dockyard.switchByNumber") // object: Int (1-9)
    static let dismissOverlay = Notification.Name("dockyard.dismissOverlay")
    static let openExternalBrowser = Notification.Name("dockyard.openExternalBrowser")
    static let clearProjects = Notification.Name("dockyard.clearProjects")
    static let openExternalTerminal = Notification.Name("dockyard.openExternalTerminal")
    static let nextWorkstream = Notification.Name("dockyard.nextWorkstream")
    static let prevWorkstream = Notification.Name("dockyard.prevWorkstream")
    static let nextGlobalWorkstream = Notification.Name("dockyard.nextGlobalWorkstream")
    static let prevGlobalWorkstream = Notification.Name("dockyard.prevGlobalWorkstream")
    static let nextProject = Notification.Name("dockyard.nextProject")
    static let prevProject = Notification.Name("dockyard.prevProject")
    static let archiveWorkstream = Notification.Name("dockyard.archiveWorkstream")
    static let openAgentAttention = Notification.Name("dockyard.openAgentAttention")
    static let jumpToNextAttention = Notification.Name("dockyard.jumpToNextAttention")
    static let toggleGlobalTerminal = Notification.Name("dockyard.toggleGlobalTerminal")
    static let openMobileCompanion = Notification.Name("dockyard.openMobileCompanion")
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    enum NotificationAuthorizationLogLevel {
        case info
        case warning
    }

    func applicationDidFinishLaunching(_: Notification) {
        guard !isRunningXCTest() else { return }

        ShortcutHintController.shared.start()
        CaffeinateController.shared.start()
        do {
            try CLIControlServer.shared.start()
            NotificationCenter.default.addObserver(
                forName: NSApplication.willTerminateNotification,
                object: nil,
                queue: .main
            ) { _ in
                CLIControlServer.shared.stop()
            }
        } catch {
            logger.warning("Local CLI control server failed to start: \(error.localizedDescription, privacy: .public)")
        }

        // Debug settings should not persist across launches
        UserDefaults.standard.set(false, forKey: "dockyard.quickActionDebug")

        let center = UNUserNotificationCenter.current()
        center.delegate = self
        AgentAttentionNotifier.shared.start()
        Self.requestNotificationAuthorization(using: center, onResult: { granted, error in
            AgentAttentionNotifier.shared.handleAuthorizationResult(granted: granted, error: error)
        })

        // Contextual shortcuts via key monitor (avoids cluttering the menu bar)
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.numericPad, .function])
            guard flags == .command, let chars = event.charactersIgnoringModifiers else { return event }
            if let digit = chars.first?.wholeNumberValue, (1 ... 9).contains(digit) {
                NotificationCenter.default.post(name: .switchByNumber, object: digit)
                return nil
            }
            if chars == "l" {
                NotificationCenter.default.post(name: .focusAddressBar, object: nil)
                return nil
            }
            return event
        }
    }

    nonisolated static func handleNotificationAuthorizationResult(
        granted: Bool,
        error: (any Error)?,
        log: @escaping @Sendable (String, NotificationAuthorizationLogLevel) -> Void = { message, level in
            switch level {
            case .info:
                logger.info("\(message, privacy: .public)")
            case .warning:
                logger.warning("\(message, privacy: .public)")
            }
        },
        onResult: (@MainActor @Sendable (Bool, (any Error)?) -> Void)? = nil
    ) {
        if Thread.isMainThread {
            if let error {
                log("Notification permission error: \(error.localizedDescription)", .warning)
            } else if !granted {
                log("Notification permission denied by user", .info)
            }
            if let onResult {
                MainActor.assumeIsolated {
                    onResult(granted, error)
                }
            }
            return
        }

        Task { @MainActor in
            if let error {
                log("Notification permission error: \(error.localizedDescription)", .warning)
            } else if !granted {
                log("Notification permission denied by user", .info)
            }
            onResult?(granted, error)
        }
    }

    nonisolated static func requestNotificationAuthorization(
        using center: NotificationAuthorizationRequesting,
        log: @escaping @Sendable (String, NotificationAuthorizationLogLevel) -> Void = { message, level in
            switch level {
            case .info:
                logger.info("\(message, privacy: .public)")
            case .warning:
                logger.warning("\(message, privacy: .public)")
            }
        },
        onResult: (@MainActor @Sendable (Bool, (any Error)?) -> Void)? = nil
    ) {
        center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, error in
            handleNotificationAuthorizationResult(granted: granted, error: error, log: log, onResult: onResult)
        }
    }

    nonisolated func userNotificationCenter(
        _: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        var options: UNNotificationPresentationOptions = [.banner, .list]
        if notification.request.content.sound != nil {
            options.insert(.sound)
        }
        completionHandler(options)
    }

    nonisolated func userNotificationCenter(
        _: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        defer { completionHandler() }
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }

        let userInfo = response.notification.request.content.userInfo
        let payload = AgentAttentionPayload(notificationUserInfo: userInfo)
        let isTestNotification = response.notification.request.identifier.hasPrefix("dockyard-test.")

        guard payload != nil || isTestNotification else { return }

        Task { @MainActor in
            if let payload {
                switch payload.target {
                case let .workstreamAgent(workstreamID):
                    AgentAttentionNotifier.shared.clearWorkstreamNotifications(for: workstreamID)
                case let .workstreamTerminal(_, surfaceID),
                     let .projectTerminal(_, surfaceID),
                     let .floatingTerminal(surfaceID):
                    AgentAttentionNotifier.shared.clearSurfaceNotifications(for: surfaceID)
                }
                DockyardWindowActivator.open(payload)
            } else {
                DockyardWindowActivator.activateMainWindow()
            }
        }
    }

    func applicationShouldTerminate(_: NSApplication) -> NSApplication.TerminateReply {
        if UpdateRestart.shared.requested {
            return AppUpdater.scheduleRelaunch() ? .terminateNow : .terminateCancel
        }
        let confirmQuit = UserDefaults.standard.object(forKey: "dockyard.confirmQuit") as? Bool ?? true
        guard confirmQuit else { return .terminateNow }
        let projects = ProjectStore.load()
        let hasWorkstreams = projects.contains { !$0.workstreams.isEmpty }
        guard hasWorkstreams else { return .terminateNow }
        guard let window = NSApp.keyWindow ?? NSApp.mainWindow else { return .terminateNow }

        let alert = NSAlert()
        alert.messageText = NSLocalizedString("Quit Dockyard?", comment: "")
        alert.informativeText = NSLocalizedString(
            "Agents and terminals running in tmux will keep working. Other processes may stop.",
            comment: "Quit confirmation"
        )
        alert.alertStyle = .warning
        alert.addButton(withTitle: NSLocalizedString("Quit", comment: ""))
        alert.addButton(withTitle: NSLocalizedString("Cancel", comment: ""))

        alert.beginSheetModal(for: window) { response in
            NSApp.reply(toApplicationShouldTerminate: response == .alertFirstButtonReturn)
        }
        return .terminateLater
    }
}

private struct LogsCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(after: .appSettings) {
            Button("Show Logs") {
                openWindow(id: "logs")
            }
        }
    }
}

@main
struct DockyardApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var updater = Updater()
    @StateObject private var shortcutHints = ShortcutHintController.shared
    @StateObject private var tourController = TourController.shared
    @State private var pendingURLDirectory: String?

    init() {
        guard !isRunningXCTest() else { return }

        // Retired language overrides should return to the supported system default.
        let defaults = UserDefaults.standard
        if let language = defaults.string(forKey: "dockyard.languageOverride"),
           ["de", "es", "sv"].contains(language)
        {
            defaults.removeObject(forKey: "dockyard.languageOverride")
            defaults.removeObject(forKey: "AppleLanguages")
        }

        guard ghostty_init(UInt(CommandLine.argc), CommandLine.unsafeArgv) == GHOSTTY_SUCCESS else {
            let alert = NSAlert()
            alert.messageText = NSLocalizedString("Dockyard cannot start", comment: "")
            alert.informativeText = NSLocalizedString(
                "The terminal engine (Ghostty) failed to initialize. This may indicate a system compatibility issue.",
                comment: ""
            )
            alert.alertStyle = .critical
            alert.addButton(withTitle: NSLocalizedString("Quit", comment: ""))
            alert.runModal()
            exit(1)
        }
    }

    /// Resolve the directory from CLI arguments.
    /// Only returns a path when an explicit argument is provided.
    /// Returns nil if no argument, or the path doesn't exist or isn't a directory.
    private static var launchDirectory: String? {
        guard CommandLine.arguments.count > 1 else { return nil }

        let resolved = NSString(string: CommandLine.arguments[1]).expandingTildeInPath
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: resolved, isDirectory: &isDir), isDir.boolValue else {
            return nil
        }
        return resolved
    }

    var body: some Scene {
        Window(AppConstants.appName, id: "main") {
            if isRunningXCTest() {
                EmptyView()
            } else {
                ContentView()
                    .environmentObject(updater)
                    .environmentObject(shortcutHints)
                    .environmentObject(tourController)
                    .onAppear {
                        // Telemetry was removed; clear identifiers persisted by older versions.
                        UserDefaults.standard.removeObject(forKey: "dockyard.telemetryEnabled")
                        UserDefaults.standard.removeObject(forKey: "dockyard.installationID")
                        UserDefaults.standard.removeObject(forKey: "dockyard.editorTabActive")
                        UserDefaults.standard.removeObject(forKey: "dockyard.editorFileDirty")
                        UserDefaults.standard.removeObject(forKey: "dockyard.useTerminalEditor")
                        if let dir = Self.launchDirectory {
                            DispatchQueue.main.async {
                                NotificationCenter.default.post(name: .openDirectory, object: dir)
                            }
                        }
                    }
                    .onOpenURL { url in
                        guard url.scheme == AppConstants.urlScheme else { return }
                        let path = url.path
                        guard !path.isEmpty else { return }
                        var isDir: ObjCBool = false
                        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else { return }
                        pendingURLDirectory = path
                    }
                    .alert(
                        Text("Open Directory"),
                        isPresented: Binding(
                            get: { pendingURLDirectory != nil },
                            set: { if !$0 { pendingURLDirectory = nil } }
                        )
                    ) {
                        Button("Allow") {
                            if let path = pendingURLDirectory {
                                NotificationCenter.default.post(name: .openDirectory, object: path)
                            }
                            pendingURLDirectory = nil
                        }
                        Button("Cancel", role: .cancel) {
                            pendingURLDirectory = nil
                        }
                    } message: {
                        Text("An external application wants to open \(pendingURLDirectory ?? "") in \(AppConstants.appName).")
                    }
            }
        }
        .defaultSize(width: 1200, height: 800)
        .commands {
            // Remove the default Help menu so Cmd+Shift+/ doesn't open it
            CommandGroup(replacing: .help) {}

            CommandGroup(replacing: .newItem) {
                // Cmd+N: context-sensitive — add workstream if a project/workstream is selected,
                // otherwise open a directory picker to add an existing folder as a project.
                Button("New") {
                    NotificationCenter.default.post(name: .addNew, object: nil)
                }
                .keyboardShortcut("n", modifiers: .command)

                // Cmd+Shift+N: open directory picker to add an existing project.
                Button("Open Project Directory...") {
                    NotificationCenter.default.post(name: .addProject, object: nil)
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            }
            // Cmd+,: toggle settings
            CommandGroup(after: .appSettings) {
                Button("Check for Updates...") {
                    updater.checkForUpdates()
                }
                .disabled(!updater.canCheckForUpdates)

                Button("Settings") {
                    NotificationCenter.default.post(name: .openSettings, object: nil)
                }
                .keyboardShortcut(",", modifiers: .command)

                Button("Help") {
                    NotificationCenter.default.post(name: .openHelp, object: nil)
                }
                .keyboardShortcut("/", modifiers: .command)

                Button("Restart Tour…") {
                    NotificationCenter.default.post(name: .startTour, object: nil)
                }

                Button("What's New…") {
                    NotificationCenter.default.post(name: .openWhatsNew, object: nil)
                }
            }
            LogsCommands()
            // View menu
            CommandGroup(after: .sidebar) {
                Button("Toggle Sidebar") {
                    NotificationCenter.default.post(name: .toggleSidebar, object: nil)
                }
                .keyboardShortcut("s", modifiers: [.command, .option])

                Button("Toggle Sidebar Width") {
                    NotificationCenter.default.post(name: .toggleSidebarWidth, object: nil)
                }
                .keyboardShortcut(".", modifiers: [.command, .option])

                Divider()

                Button("Mobile Companion…") {
                    NotificationCenter.default.post(name: .openMobileCompanion, object: nil)
                }
            }
            // Tabs
            CommandGroup(after: .toolbar) {
                Button("Coding Agent") {
                    NotificationCenter.default.post(name: .focusAgent, object: nil)
                }
                .keyboardShortcut(.return, modifiers: .command)

                Button("Workstream Info") {
                    NotificationCenter.default.post(name: .toggleInfo, object: nil)
                }
                .keyboardShortcut("i", modifiers: .command)

                Button("New Terminal") {
                    NotificationCenter.default.post(name: .toggleTerminal, object: nil)
                }
                .keyboardShortcut("t", modifiers: .command)

                Button("Global Terminal") {
                    NotificationCenter.default.post(name: .toggleGlobalTerminal, object: nil)
                }

                Button("Split Terminal") {
                    NotificationCenter.default.post(name: .splitTerminal, object: nil)
                }
                .keyboardShortcut("t", modifiers: [.command, .shift])

                Button("New Browser") {
                    NotificationCenter.default.post(name: .toggleBrowser, object: nil)
                }
                .keyboardShortcut("b", modifiers: .command)

                Button("Split Browser") {
                    NotificationCenter.default.post(name: .splitBrowser, object: nil)
                }
                .keyboardShortcut("b", modifiers: [.command, .shift])

                Button("New Editor") {
                    NotificationCenter.default.post(name: .toggleEditor, object: nil)
                }
                .keyboardShortcut("o", modifiers: .command)

                Button("Toggle Split Orientation") {
                    NotificationCenter.default.post(name: .toggleSplitOrientation, object: nil)
                }
                .keyboardShortcut("d", modifiers: [.command, .shift])

                Button("Start/Rerun") {
                    NotificationCenter.default.post(name: .rerunScript, object: nil)
                }
                .keyboardShortcut(.return, modifiers: [.command, .shift])

                Divider()

                Button("Next Tab") {
                    NotificationCenter.default.post(name: .nextTab, object: nil)
                }
                .keyboardShortcut("]", modifiers: [.command, .shift])

                Button("Previous Tab") {
                    NotificationCenter.default.post(name: .prevTab, object: nil)
                }
                .keyboardShortcut("[", modifiers: [.command, .shift])

                Button("Reload") {
                    NotificationCenter.default.post(name: .browserReload, object: nil)
                }
                .keyboardShortcut("r", modifiers: .command)

                Button("Hard Reload") {
                    NotificationCenter.default.post(name: .browserHardReload, object: nil)
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])

                Button("Back to Project") {
                    NotificationCenter.default.post(name: .switchToProject, object: nil)
                }
                .keyboardShortcut("[", modifiers: [.command, .shift])

                Button("Address Bar") {
                    NotificationCenter.default.post(name: .focusAddressBar, object: nil)
                }
                .keyboardShortcut("0", modifiers: .command)

                Button("Toggle Mobile View") {
                    NotificationCenter.default.post(name: .browserToggleMobileView, object: nil)
                }
                .keyboardShortcut("m", modifiers: [.command, .shift])

                Divider()

                Button("Next Workstream") {
                    NotificationCenter.default.post(name: .nextWorkstream, object: nil)
                }
                .keyboardShortcut("]", modifiers: .command)

                Button("Previous Workstream") {
                    NotificationCenter.default.post(name: .prevWorkstream, object: nil)
                }
                .keyboardShortcut("[", modifiers: .command)

                Button("Next Global Workstream") {
                    NotificationCenter.default.post(name: .nextGlobalWorkstream, object: nil)
                }
                .keyboardShortcut(.tab, modifiers: .control)

                Button("Previous Global Workstream") {
                    NotificationCenter.default.post(name: .prevGlobalWorkstream, object: nil)
                }
                .keyboardShortcut(.tab, modifiers: [.control, .shift])

                Button("Next Needing Attention") {
                    NotificationCenter.default.post(name: .jumpToNextAttention, object: nil)
                }
                .keyboardShortcut("a", modifiers: [.command, .shift])

                Button("Next Project") {
                    NotificationCenter.default.post(name: .nextProject, object: nil)
                }
                .keyboardShortcut(.downArrow, modifiers: .command)

                Button("Previous Project") {
                    NotificationCenter.default.post(name: .prevProject, object: nil)
                }
                .keyboardShortcut(.upArrow, modifiers: .command)

                Divider()

                Button("Split Agent") {
                    NotificationCenter.default.post(name: .splitAgent, object: nil)
                }
                .keyboardShortcut(.return, modifiers: [.command, .option])

                Button("Open in External Browser") {
                    NotificationCenter.default.post(name: .openExternalBrowser, object: nil)
                }
                .keyboardShortcut("b", modifiers: [.command, .option])

                Button("Open in External Terminal") {
                    NotificationCenter.default.post(name: .openExternalTerminal, object: nil)
                }
                .keyboardShortcut("t", modifiers: [.command, .option])

                Divider()

                Button("Archive Workstream") {
                    NotificationCenter.default.post(name: .archiveWorkstream, object: nil)
                }
                .keyboardShortcut("w", modifiers: [.command, .shift])
            }
        }

        Window("Logs", id: "logs") {
            LogsWindowView()
        }
        .defaultSize(width: 1000, height: 560)
    }
}
