// ABOUTME: Application settings pane displayed in the detail area.
// ABOUTME: Environment, general, coding agent, and advanced settings.

import Darwin
import Foundation
import SwiftUI

enum CLIInstallationValidator {
    static let maximumScriptBytes = CLILauncherTemplate.maximumScriptBytes

    static func inspectLauncher(
        atPath path: String,
        urlScheme: String = AppConstants.urlScheme,
        fileManager: FileManager = .default
    ) -> CLILauncherInspection {
        CLILauncherTemplate.inspect(atPath: path, urlScheme: urlScheme, fileManager: fileManager)
    }

    static func isValidLauncher(
        atPath path: String,
        urlScheme: String = AppConstants.urlScheme,
        fileManager: FileManager = .default
    ) -> Bool {
        let status = CLILauncherTemplate.inspect(atPath: path, urlScheme: urlScheme, fileManager: fileManager).status
        return status == .current || status == .legacyScript
    }

    static func isCurrentLauncher(
        atPath path: String,
        urlScheme: String = AppConstants.urlScheme,
        fileManager: FileManager = .default
    ) -> Bool {
        CLILauncherTemplate.inspect(atPath: path, urlScheme: urlScheme, fileManager: fileManager).status == .current
    }
}

struct SettingsView: View {
    @ObservedObject var appUpdater: AppUpdater = .init()
    @State private var filter = SettingsFilter()
    @FocusState private var isSearchFocused: Bool
    @AppStorage("dockyard.languageOverride") private var languageOverride: String = ""
    @AppStorage("dockyard.codingCLI") private var codingCLIRaw: String = ""
    @AppStorage("dockyard.tmuxMode") private var tmuxMode: Bool = false
    @AppStorage(DesktopNotificationPreferences.modeKey) private var desktopNotificationMode: String = DesktopNotificationMode.all.rawValue
    @AppStorage(DesktopNotificationPreferences.deliveryKey) private var desktopNotificationDelivery: String = DesktopNotificationDelivery.automatic.rawValue
    @AppStorage(DesktopNotificationPreferences.soundKey) private var desktopNotificationSound: Bool = true
    @AppStorage(DesktopNotificationPreferences.terminalAlertsKey) private var desktopNotificationTerminalAlerts: Bool = true
    @AppStorage(DesktopNotificationPreferences.terminalAlertSoundKey) private var desktopNotificationTerminalAlertSound: Bool = false
    @AppStorage(DesktopNotificationPreferences.dockBounceKey) private var desktopNotificationDockBounce: Bool = true
    @AppStorage(DesktopNotificationPreferences.dockBadgeKey) private var desktopNotificationDockBadge: Bool = true
    @AppStorage(CaffeinateMode.storageKey) private var caffeinateMode: String = CaffeinateMode.off.rawValue
    @AppStorage("dockyard.bypassPermissions") private var bypassPermissions: Bool = false
    @AppStorage("dockyard.allowOutsideWorktree") private var allowOutsideWorktree: Bool = false
    @AppStorage("dockyard.agentTeams") private var agentTeams: Bool = false
    @AppStorage("dockyard.autoRenameBranch") private var autoRenameBranch: Bool = true
    @AppStorage("dockyard.claudePlanTier") private var claudePlanTier: String = ClaudePlanTier.none.rawValue
    @AppStorage("dockyard.defaultTerminal") private var defaultTerminal: String = ""
    @AppStorage("dockyard.defaultBrowser") private var defaultBrowser: String = ""
    @AppStorage(LinkOpener.targetStorageKey) private var linkOpenTarget: String = LinkOpenTarget.external.rawValue
    @AppStorage("dockyard.branchPrefix") private var branchPrefix: String = "dy"
    @AppStorage("dockyard.terminalEditorCommand") private var terminalEditorCommand: String = "nvim ."
    @AppStorage("dockyard.appearance") private var appearance: String = "system"
    @AppStorage("dockyard.symlinkEnv") private var symlinkEnv: Bool = true
    @AppStorage("dockyard.confirmQuit") private var confirmQuit: Bool = true
    @AppStorage("dockyard.showShortcutHints") private var showShortcutHints: Bool = true
    @AppStorage("dockyard.detailedLogging") private var detailedLogging: Bool = false
    @AppStorage("dockyard.quickActionDebug") private var quickActionDebug: Bool = false
    @AppStorage(AppUpdater.channelStorageKey) private var updateChannel: String = AppUpdater.loadChannel().rawValue
    @AppStorage("dockyard.baseDirectory") private var baseDirectory: String = NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true).first ?? ""
    @AppStorage(CompanionServer.customURLStorageKey) private var customCompanionURL: String = ""
    @AppStorage(CompanionServer.tokenStorageKey) private var companionToken: String = ""
    @ObservedObject private var companionServer = CompanionServer.shared
    @ObservedObject private var attentionNotifier = AgentAttentionNotifier.shared
    @StateObject private var permissionsMonitor = SystemPermissionsMonitor()
    @State private var showingCompanionPairing: Bool = false
    @State private var copiedSigningCommand: Bool = false

    @State private var launchAtLogin = LaunchAtLogin.isEnabled

    @EnvironmentObject private var appEnv: AppEnvironment
    @EnvironmentObject private var updater: Updater
    @EnvironmentObject private var shortcutHints: ShortcutHintController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showingClearConfirm = false
    @AppStorage(CLIAccessPolicy.modeStorageKey) private var cliControlModeRaw: String = CLIControlMode.full.rawValue
    @AppStorage(CLIAccessPolicy.respectWorktreeRestrictionKey) private var cliRespectWorktreeRestriction: Bool = false
    #if DEBUG
        private static let cliName = "ff-debug"
    #else
        private static let cliName = "dy"
    #endif
    @State private var cliInspection = Self.currentCLIInspection()
    private var cliInstalled: Bool { cliInspection.status == .current }

    private var selectedCodingCLI: CodingCLI {
        appEnv.toolStatus.resolvedCodingCLI(storedValue: codingCLIRaw)
    }

    private var codingCLIBinding: Binding<String> {
        Binding(
            get: { selectedCodingCLI.rawValue },
            set: { codingCLIRaw = $0 }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            searchBar
                .padding(.horizontal, DesignSpacing.xl)
                .padding(.top, DesignSpacing.md)
                .padding(.bottom, DesignSpacing.sm)

            if filter.isSearching && !filter.hasMatches {
                emptyStateView
            } else {
                settingsForm
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            Button("") {
                isSearchFocused = true
            }
            .keyboardShortcut("f", modifiers: .command)
            .hidden()
        }
        .onAppear {
            isSearchFocused = true
            attentionNotifier.refreshAuthorizationState()
            permissionsMonitor.refresh()
            if companionToken.isEmpty {
                companionToken = companionServer.token
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            attentionNotifier.refreshAuthorizationState()
            permissionsMonitor.refresh()
        }
        .alert("Clear project list?", isPresented: $showingClearConfirm) {
            Button("Cancel", role: .cancel) {}
            Button("Clear All", role: .destructive) {
                NotificationCenter.default.post(name: .clearProjects, object: nil)
            }
        } message: {
            Text("This will remove all projects and workstreams from the sidebar. No files on disk will be deleted. This cannot be undone.")
        }
    }

    private var searchBar: some View {
        HStack(spacing: DesignSpacing.sm) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .font(.system(size: 13, weight: .medium))

            TextField("Search settings…", text: $filter.query)
                .textFieldStyle(.plain)
                .font(.body)
                .focused($isSearchFocused)
                .onKeyPress(.escape) {
                    if filter.isSearching {
                        filter.query = ""
                        return .handled
                    }
                    return .ignored
                }

            if filter.isSearching {
                Button {
                    filter.query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .font(.system(size: 13))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Clear Search"))
            }
        }
        .padding(.horizontal, DesignSpacing.md)
        .padding(.vertical, DesignSpacing.sm)
        .background(
            RoundedRectangle(cornerRadius: DesignRadius.md, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: DesignRadius.md, style: .continuous)
                .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
        )
    }

    private var emptyStateView: some View {
        VStack(spacing: DesignSpacing.md) {
            Spacer()
            Image(systemName: "magnifyingglass")
                .font(.system(size: 38))
                .foregroundStyle(.tertiary)
                .padding(.bottom, DesignSpacing.xs)

            Text(String(format: NSLocalizedString("No settings match '%@'", comment: ""), filter.query.trimmingCharacters(in: .whitespacesAndNewlines)))
                .font(.headline)
                .foregroundStyle(.primary)

            Text("Try a different search term or clear the filter.")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Button("Clear Search") {
                filter.query = ""
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)
            .padding(.top, DesignSpacing.xs)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(DesignSpacing.xxxl)
    }

    private var settingsForm: some View {
        Form {
            // MARK: - Environment

            if filter.matches(section: .environment) {
                Section {
                    if filter.matches(item: .envToolClaude) {
                        ToolRow(
                            name: "claude",
                            status: appEnv.toolStatus.claude,
                            version: appEnv.toolStatus.claudeVersion
                        )
                    }
                    if filter.matches(item: .envToolCodex) {
                        ToolRow(
                            name: "codex",
                            status: appEnv.toolStatus.codex,
                            version: appEnv.toolStatus.codexVersion
                        )
                    }
                    if filter.matches(item: .envToolOpencode) {
                        ToolRow(
                            name: "opencode",
                            status: appEnv.toolStatus.opencode,
                            version: appEnv.toolStatus.opencodeVersion
                        )
                    }
                    if filter.matches(item: .envToolAgy) {
                        ToolRow(
                            name: "agy",
                            status: appEnv.toolStatus.agy,
                            version: appEnv.toolStatus.agyVersion
                        )
                    }
                    if filter.matches(item: .envToolPi) {
                        ToolRow(
                            name: "pi",
                            status: appEnv.toolStatus.pi,
                            version: appEnv.toolStatus.piVersion
                        )
                    }
                    if filter.matches(item: .envToolTerminalBrowser) {
                        ToolRow(
                            name: "terminal-browser",
                            status: appEnv.toolStatus.terminalBrowser,
                            version: appEnv.toolStatus.terminalBrowserVersion
                        )
                    }
                    if filter.matches(item: .envToolGh) {
                        ToolRow(
                            name: "gh",
                            status: appEnv.toolStatus.gh,
                            version: appEnv.toolStatus.ghVersion
                        )
                    }
                    if filter.matches(item: .envToolGit) {
                        ToolRow(
                            name: "git",
                            status: appEnv.toolStatus.git,
                            version: appEnv.toolStatus.gitVersion
                        )
                    }
                    if filter.matches(item: .envToolTmux) {
                        ToolRow(
                            name: "tmux",
                            status: appEnv.toolStatus.tmux,
                            version: appEnv.toolStatus.tmuxVersion
                        )
                    }
                } header: {
                    HStack {
                        Text("Environment")
                        Spacer()
                        Button(action: { appEnv.refresh() }) {
                            Image(systemName: "arrow.clockwise")
                                .font(.caption)
                                .rotationEffect(.degrees(appEnv.isDetecting ? 360 : 0))
                                .frame(width: 40, height: 40)
                                .animation(appEnv.isDetecting && !reduceMotion ? .linear(duration: 0.8).repeatForever(autoreverses: false) : nil, value: appEnv.isDetecting)
                        }
                        .pressable()
                        .disabled(appEnv.isDetecting)
                    }

                    if filter.matches(item: .envInstallCLI) {
                        LabeledContent(String(format: NSLocalizedString("Install '%@' command", comment: ""), Self.cliName)) {
                            Button(cliInstallButtonTitle, action: installCLI)
                                .disabled(cliInstalled)
                        }
                        Text(cliInstallDescription)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if filter.matches(item: .envCLIControl) {
                        LabeledContent("Local CLI control") {
                            HStack(spacing: 8) {
                                Picker("", selection: $cliControlModeRaw) {
                                    Text("Full control").tag(CLIControlMode.full.rawValue)
                                    Text("Read-only").tag(CLIControlMode.readOnly.rawValue)
                                    Text("Disabled").tag(CLIControlMode.disabled.rawValue)
                                }
                                .labelsHidden()
                                .frame(width: 150)

                                if cliControlModeRaw == CLIControlMode.full.rawValue {
                                    Button("Revoke Control") {
                                        cliControlModeRaw = CLIControlMode.readOnly.rawValue
                                    }
                                    .controlSize(.small)
                                }
                            }
                        }
                        Text("Control whether local `dy` commands can inspect only or also close idle sessions, pause, and message workstreams over the private Unix socket.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            // MARK: - General

            if filter.matches(section: .general) {
                Section("General") {
                    if filter.matches(item: .generalBaseDirectory) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Base directory")
                                Text("Default location when adding new projects.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(baseDirectory.abbreviatedPath)
                                .font(.system(.body, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Button("Change...") {
                                let panel = NSOpenPanel()
                                panel.canChooseFiles = false
                                panel.canChooseDirectories = true
                                panel.allowsMultipleSelection = false
                                panel.directoryURL = URL(fileURLWithPath: baseDirectory)
                                panel.message = NSLocalizedString("Choose base directory for projects", comment: "")
                                panel.begin { response in
                                    if response == .OK, let url = panel.url {
                                        baseDirectory = url.path
                                    }
                                }
                            }
                        }
                    }

                    if filter.matches(item: .generalBranchPrefix) {
                        VStack(alignment: .leading, spacing: 2) {
                            LabeledContent("Branch prefix") {
                                TextField("", text: Binding(
                                    get: { branchPrefix },
                                    set: { newValue in
                                        let filtered = String(newValue.lowercased().filter { $0.isLetter || $0 == "-" })
                                            .replacingOccurrences(of: "--", with: "-")
                                        let trimmed = filtered.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
                                        branchPrefix = trimmed
                                    }
                                ))
                                .textFieldStyle(.roundedBorder)
                                .frame(maxWidth: 150)
                            }
                            Text("e.g. \(branchPrefix.isEmpty ? "dy" : branchPrefix)/deploy-ludicrous-speed")
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.tertiary)
                        }
                    }

                    if filter.matches(item: .generalSymlinkEnv) {
                        SettingToggle(
                            "Symlink .env files",
                            isOn: $symlinkEnv,
                            description: "Symlink .env and .env.local from the main repository into new worktrees."
                        )
                    }

                    if filter.matches(item: .generalEditorCommand) {
                        VStack(alignment: .leading, spacing: 2) {
                            LabeledContent("Editor command") {
                                TextField("nvim .", text: $terminalEditorCommand)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(maxWidth: 200)
                            }
                            Text("Runs in the worktree directory when you open an editor (Cmd+O).")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    if filter.matches(item: .generalTheme) {
                        Picker("Theme", selection: $appearance) {
                            Text("System").tag("system")
                            Text("Light").tag("light")
                            Text("Dark").tag("dark")
                        }
                        .onChange(of: appearance) { _, newValue in
                            applyAppearance(newValue)
                        }
                    }

                    if filter.matches(item: .generalLanguage) {
                        Picker("Language", selection: $languageOverride) {
                            ForEach(availableLanguages, id: \.code) { lang in
                                Text(lang.name).tag(lang.code)
                            }
                        }
                        .onChange(of: languageOverride) { _, newValue in
                            applyLanguage(newValue)
                        }

                        if !languageOverride.isEmpty {
                            Text("Restart the app for the language change to take effect.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    if filter.matches(item: .generalShortcutHints) {
                        SettingToggle(
                            "Show shortcut hints while holding ⌘",
                            isOn: $showShortcutHints,
                            description: "Display contextual key badges over visible controls when you hold the Command key."
                        )
                        .onChange(of: showShortcutHints) { _, enabled in
                            shortcutHints.setEnabled(enabled)
                        }
                    }

                    if filter.matches(item: .generalConfirmQuit) {
                        SettingToggle(
                            "Confirm before quitting",
                            isOn: $confirmQuit,
                            description: "Show a confirmation dialog when quitting with active workstreams."
                        )
                    }

                    if filter.matches(item: .generalLaunchAtLogin) {
                        SettingToggle(
                            "Launch at login",
                            isOn: $launchAtLogin,
                            description: "Automatically open Dockyard when you log in."
                        )
                        .onChange(of: launchAtLogin) { _, newValue in
                            LaunchAtLogin.setEnabled(newValue)
                        }
                    }
                }
            }

            // MARK: - Notifications

            if filter.matches(section: .notifications) {
                Section("Notifications") {
                    if filter.matches(item: .notificationsTriggerMode) {
                        Picker("Desktop notifications", selection: $desktopNotificationMode) {
                            ForEach(DesktopNotificationMode.allCases) { mode in
                                Text(mode.displayName).tag(mode.rawValue)
                            }
                        }

                        Text(selectedNotificationMode.description)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if filter.matches(item: .notificationsDelivery) {
                        Picker("Notification style", selection: $desktopNotificationDelivery) {
                            ForEach(DesktopNotificationDelivery.allCases) { delivery in
                                Text(delivery.displayName).tag(delivery.rawValue)
                            }
                        }
                        .disabled(selectedNotificationMode == .off)

                        Text(selectedNotificationDelivery.description)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if filter.matches(item: .notificationsSound) {
                        SettingToggle(
                            "Play notification sound",
                            isOn: $desktopNotificationSound,
                            description: "Play a subtle chime when a workstream sends a desktop notification."
                        )
                        .disabled(selectedNotificationMode == .off)
                    }

                    if filter.matches(item: .notificationsTerminalAlerts) {
                        SettingToggle(
                            "Terminal and floating window alerts",
                            isOn: $desktopNotificationTerminalAlerts,
                            description: "Show alerts from background terminals in workstreams, projects, and the floating window."
                        )
                        .disabled(selectedNotificationMode == .off)
                    }

                    if filter.matches(item: .notificationsTerminalAlertSound) {
                        SettingToggle(
                            "Play sound for terminal alerts",
                            isOn: $desktopNotificationTerminalAlertSound,
                            description: "Terminal alerts are silent by default. To hear them, also enable “Play notification sound”."
                        )
                        .disabled(selectedNotificationMode == .off || !desktopNotificationTerminalAlerts || !desktopNotificationSound)
                    }

                    if filter.matches(item: .notificationsDockBounce) {
                        SettingToggle(
                            "Bounce Dock icon",
                            isOn: $desktopNotificationDockBounce,
                            description: "Gently bounce the Dock icon when a workstream needs attention while Dockyard is in the background."
                        )
                        .disabled(selectedNotificationMode == .off)
                    }

                    if filter.matches(item: .notificationsDockBadge) {
                        SettingToggle(
                            "Show Dock badge count",
                            isOn: $desktopNotificationDockBadge,
                            description: "Display the number of workstreams waiting for input or with unread finished turns on the Dock icon."
                        )
                        .onChange(of: desktopNotificationDockBadge) { _, _ in
                            attentionNotifier.syncDockBadge()
                        }
                    }

                    if filter.matches(item: .notificationsSystemStatus) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(notificationStatusTint)
                                    .frame(width: 8, height: 8)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(notificationStatusTitle)
                                    Text(notificationStatusSubtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 12)
                                if case .notDetermined = attentionNotifier.authorizationState {
                                    Button("Allow…") {
                                        attentionNotifier.requestSystemAuthorization()
                                    }
                                    .buttonStyle(.bordered)
                                } else if attentionNotifier.authorizationState.isSystemBlocked {
                                    Button("Open System Settings") {
                                        attentionNotifier.openSystemNotificationSettings()
                                    }
                                    .buttonStyle(.bordered)
                                }
                                Button("Send Test") {
                                    attentionNotifier.sendTestNotification()
                                }
                                .buttonStyle(.bordered)
                                .disabled(selectedNotificationMode == .off)
                            }

                            if let testFeedback = notificationTestFeedback {
                                HStack(spacing: 6) {
                                    Image(systemName: testFeedback.symbol)
                                        .font(.caption)
                                        .foregroundStyle(testFeedback.tint)
                                    Text(testFeedback.message)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }

            // MARK: - System Permissions

            if filter.matches(section: .permissions) {
                Section {
                    if filter.matches(item: .permissionsSigning) {
                        codeSigningStatusRow
                    }

                    if filter.matches(item: .permissionsFullDiskAccess) {
                        SystemPermissionRow(
                            title: "Full Disk Access",
                            description: "Allows access to protected files, including data from other apps. The status shown here is an estimate. Confirm it in System Settings.",
                            status: permissionsMonitor.snapshot.fullDiskAccess,
                            actionTitle: "Open System Settings"
                        ) {
                            permissionsMonitor.openSystemSettings(for: .fullDiskAccess)
                        }
                    }

                    if filter.matches(item: .permissionsAccessibility) {
                        SystemPermissionRow(
                            title: "Accessibility",
                            description: "Allows control of your Mac through the accessibility interface.",
                            status: permissionsMonitor.snapshot.accessibility,
                            actionTitle: permissionsMonitor.snapshot.accessibility == .granted ? "Open System Settings" : "Allow…"
                        ) {
                            permissionsMonitor.openSystemSettings(for: .accessibility)
                        }
                    }

                    if filter.matches(item: .permissionsAutomation) {
                        SystemPermissionRow(
                            title: "Automation",
                            description: "Review which apps terminal scripts can control with AppleScript.",
                            status: permissionsMonitor.snapshot.automation,
                            actionTitle: "Open System Settings"
                        ) {
                            permissionsMonitor.openSystemSettings(for: .automation)
                        }
                    }

                    if filter.matches(item: .permissionsDeveloperTools) {
                        SystemPermissionRow(
                            title: "Developer Tools",
                            description: "Allows development software to run even when it does not meet the usual macOS security requirements.",
                            status: permissionsMonitor.snapshot.developerTools,
                            actionTitle: "Open System Settings"
                        ) {
                            permissionsMonitor.openSystemSettings(for: .developerTools)
                        }
                    }

                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Grant only the access you need. Use Reveal App to locate this copy in Finder if System Settings asks you to add it.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("You can manage Coding Agent approvals separately in Coding Agent settings.")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                        Spacer(minLength: 8)
                        Button("Reveal App") {
                            permissionsMonitor.revealAppInFinder()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .padding(.vertical, 2)
                } header: {
                    HStack {
                        Text("System Permissions")
                        Spacer()
                        Button(action: { permissionsMonitor.refresh() }) {
                            Image(systemName: "arrow.clockwise")
                                .font(.caption)
                                .rotationEffect(.degrees(permissionsMonitor.isRefreshing ? 360 : 0))
                                .frame(width: 28, height: 28)
                                .animation(permissionsMonitor.isRefreshing && !reduceMotion ? .linear(duration: 0.8).repeatForever(autoreverses: false) : nil, value: permissionsMonitor.isRefreshing)
                        }
                        .pressable()
                        .disabled(permissionsMonitor.isRefreshing)
                        .accessibilityLabel(Text("Refresh permissions"))
                    }
                }
            }

            // MARK: - Power

            if filter.matches(section: .power) {
                Section("Power") {
                    if filter.matches(item: .powerKeepAwake) {
                        Picker("Keep Mac awake", selection: $caffeinateMode) {
                            ForEach(CaffeinateMode.allCases) { mode in
                                Text(mode.displayName).tag(mode.rawValue)
                            }
                        }

                        Text("Prevents idle system sleep while Dockyard is open. The display can still turn off.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            // MARK: - Updates

            if (appUpdater.isSourceBuild || updater.isConfigured) && filter.matches(section: .updates) {
                Section("Updates") {
                    if appUpdater.isSourceBuild && filter.matches(item: .updatesChannel) {
                        Picker("Release channel", selection: $updateChannel) {
                            ForEach(UpdateChannel.allCases) { channel in
                                Text(channel.displayName).tag(channel.rawValue)
                            }
                        }
                        .onChange(of: updateChannel) { _, newValue in
                            if let channel = UpdateChannel(rawValue: newValue) {
                                appUpdater.setChannel(channel)
                            }
                        }

                        Text(selectedChannelDescription)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if updater.isConfigured && filter.matches(item: .updatesAutomaticChecks) {
                        SettingToggle(
                            "Automatically check for updates",
                            isOn: Binding(
                                get: { updater.automaticallyChecksForUpdates },
                                set: { updater.automaticallyChecksForUpdates = $0 }
                            ),
                            description: "Sparkle checks daily and prompts when a new release is available."
                        )
                    }

                    if filter.matches(item: .updatesCheckNow) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Check now")
                                Text(appUpdater.isSourceBuild
                                    ? "Checks origin for updates according to your selected release channel."
                                    : "Fetches the latest appcast and installs any available update.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Check for Updates...") {
                                if appUpdater.isSourceBuild {
                                    appUpdater.checkForUpdates()
                                } else {
                                    updater.checkForUpdates()
                                }
                            }
                            .disabled(appUpdater.isChecking || (!appUpdater.isSourceBuild && !updater.canCheckForUpdates))
                        }
                    }
                }
            }

            // MARK: - Mobile Companion

            if filter.matches(section: .mobileCompanion) {
                Section("Mobile Companion") {
                    if filter.matches(item: .mobileCompanionEnable) {
                        Toggle("Enable Mobile Companion", isOn: Binding(
                            get: { companionServer.isRunning },
                            set: { enabled in
                                if enabled {
                                    companionServer.start()
                                } else {
                                    companionServer.stop()
                                }
                            }
                        ))

                        Text("Allow monitoring and steering coding agents from your phone via a local Progressive Web App.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if companionServer.isRunning {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Pairing & Status")
                                if let url = companionServer.bestPairingURL {
                                    Text(url.absoluteString)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                            }
                            Spacer()
                            Button("Pair Phone…") {
                                showingCompanionPairing = true
                            }
                            .popover(isPresented: $showingCompanionPairing, arrowEdge: .trailing) {
                                CompanionPairingView()
                            }
                        }
                    }

                    if filter.matches(item: .mobileCompanionCustomURL) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Custom Base URL")
                            TextField("https://companion.example.com", text: $customCompanionURL)
                                .textFieldStyle(.roundedBorder)

                            if customCompanionURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                               let fileURL = companionServer.configFileCustomURL {
                                Text(String(format: NSLocalizedString("Configured via companion.json: %@", comment: ""), fileURL))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            } else {
                                Text("Optional domain or reverse proxy URL (e.g. VPN, homelab, or Cloudflare tunnel). When set, pairing QR codes and links use this URL.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    if filter.matches(item: .mobileCompanionToken) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Security Token")
                            HStack(spacing: 8) {
                                TextField("Security Token", text: $companionToken)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(.body, design: .monospaced))

                                Button("Reset Token") {
                                    companionServer.rotateToken()
                                    companionToken = companionServer.token
                                }
                                .buttonStyle(.bordered)
                                .help(NSLocalizedString("Changing the token disconnects phones and clears their push subscriptions.", comment: ""))
                            }

                            if let fileToken = companionServer.configFileToken, !fileToken.isEmpty {
                                Text(String(format: NSLocalizedString("Configured via companion.json: %@", comment: ""), fileToken))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            } else {
                                Text("Shared secret required for companion app connections. Stays the same across sessions.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    if filter.matches(item: .mobileCompanionQuickPrompts) {
                        CompanionQuickPromptsSettingsView()
                    }

                    if filter.matches(item: .mobileCompanionPush) {
                        CompanionMobilePushSettingsView()
                    }
                }
            }

            // MARK: - Coding Agent

            if filter.matches(section: .codingAgent) {
                Section("Coding Agent") {
                    if filter.matches(item: .agentCodingCLI) {
                        Picker("Coding CLI", selection: codingCLIBinding) {
                            ForEach(CodingCLI.allCases) { cli in
                                Label(cli.displayName, image: cli.iconAssetName).tag(cli.rawValue)
                            }
                        }
                        Text("Used as the default for workstreams that have not chosen their own Coding Agent.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if filter.matches(item: .agentDangerousPermissions) {
                        SettingToggle(
                            "Dangerously skip permissions",
                            isOn: $bypassPermissions,
                            description: "Starts Coding Agents in their full dangerous mode. Claude Code uses bypassPermissions. Codex bypasses approvals and sandboxing. Use only for trusted workstreams.",
                            descriptionStyle: bypassPermissions ? .warning : .secondary
                        )
                        .disabled(!selectedCodingCLI.capabilities.supportsDangerousPermissionBypass)

                        if bypassPermissions, !selectedCodingCLI.capabilities.supportsDangerousPermissionBypass {
                            Text("Dangerous permission mode is only wired for Claude Code and Codex.")
                                .font(.caption)
                                .foregroundStyle(DesignColor.statusWarning)
                        }
                    }

                    if filter.matches(item: .agentAllowOutsideWorktree) {
                        SettingToggle(
                            "Allow writes outside worktree",
                            isOn: $allowOutsideWorktree,
                            description: bypassPermissions ? "Ignored while dangerous permission mode is on." : "When enabled, the coding agent can modify files anywhere on disk. When disabled, writes are restricted to the worktree directory.",
                            descriptionStyle: allowOutsideWorktree ? .warning : .secondary
                        )
                        .disabled(bypassPermissions)
                    }

                    if filter.matches(item: .agentTeams) {
                        SettingToggle(
                            "Agent Teams",
                            isOn: $agentTeams,
                            description: "Enables experimental multi-agent coordination. Agents can spawn teammates, delegate tasks, and collaborate across workstreams."
                        )
                        .disabled(!selectedCodingCLI.supportsAgentTeams)

                        if !selectedCodingCLI.supportsAgentTeams {
                            Text("Agent Teams is only available with Claude Code.")
                                .font(.caption)
                                .foregroundStyle(DesignColor.statusWarning)
                        }
                    }

                    if filter.matches(item: .agentAutoRenameBranch) {
                        SettingToggle(
                            "Auto-rename branch",
                            isOn: $autoRenameBranch,
                            description: "The agent automatically renames the branch to match your current task, updating the tab name and sidebar description."
                        )
                        .disabled(!selectedCodingCLI.supportsAutoRenameBranch)

                        if !selectedCodingCLI.supportsAutoRenameBranch {
                            Text("Auto-rename branch is only available with Claude Code.")
                                .font(.caption)
                                .foregroundStyle(DesignColor.statusWarning)
                        }
                    }

                    if filter.matches(item: .agentClaudeUsagePlan) {
                        Picker("Claude usage plan", selection: $claudePlanTier) {
                            ForEach(ClaudePlanTier.allCases) { tier in
                                Text(tier.displayName).tag(tier.rawValue)
                            }
                        }
                        Text("Sets your subscription tier so the sidebar usage meter can show an approximate percentage remaining. Consumption is read from local Claude transcripts; limits are estimates.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if filter.matches(item: .agentTmuxMode) {
                        SettingToggle(
                            "Tmux Mode",
                            isOn: $tmuxMode,
                            description: "Keep Coding Agents, project terminals and floating tabs running across Dockyard restarts. Enable this before opening them. Workstream terminal tabs are excluded. Restarting your Mac ends these sessions."
                        )
                        .disabled(!appEnv.toolStatus.tmux.isInstalled)

                        if !appEnv.toolStatus.tmux.isInstalled {
                            Text("Requires tmux to be installed.")
                                .font(.caption)
                                .foregroundStyle(DesignColor.statusWarning)
                        }
                    }

                    if filter.matches(item: .agentExternalTerminal) {
                        Picker("External Terminal", selection: $defaultTerminal) {
                            ForEach(appEnv.installedTerminals) { app in
                                Label {
                                    Text(app.name)
                                } icon: {
                                    if let icon = app.icon {
                                        Image(nsImage: icon)
                                            .resizable()
                                            .frame(width: 16, height: 16)
                                            .clipShape(RoundedRectangle(cornerRadius: DesignRadius.xs, style: .continuous))
                                            .imageOutline(radius: DesignRadius.xs)
                                    }
                                }
                                .tag(app.bundleID)
                            }
                        }
                        .onAppear {
                            if defaultTerminal.isEmpty, let first = appEnv.installedTerminals.first {
                                defaultTerminal = first.bundleID
                            }
                        }
                    }

                    if filter.matches(item: .agentOpenLinksIn) {
                        Picker("Open links in", selection: $linkOpenTarget) {
                            ForEach(LinkOpenTarget.allCases) { target in
                                Text(target.displayName).tag(target.rawValue)
                            }
                        }
                        Text("Where links clicked in the Coding Agent, terminal, and browser tabs should open.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if filter.matches(item: .agentExternalBrowser) {
                        Picker("External Browser", selection: $defaultBrowser) {
                            Text("System Default").tag("")
                            ForEach(appEnv.installedBrowsers) { app in
                                Label {
                                    Text(app.name)
                                } icon: {
                                    if let icon = app.icon {
                                        Image(nsImage: icon)
                                            .resizable()
                                            .frame(width: 16, height: 16)
                                            .clipShape(RoundedRectangle(cornerRadius: DesignRadius.xs, style: .continuous))
                                            .imageOutline(radius: DesignRadius.xs)
                                    }
                                }
                                .tag(app.bundleID)
                            }
                        }
                    }
                }
            }

            // MARK: - Advanced

            if filter.matches(section: .advanced) {
                Section("Advanced") {
                    if filter.matches(item: .advancedDetailedLogging) {
                        Toggle(isOn: $detailedLogging) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Detailed logging")
                                if detailedLogging {
                                    HStack(spacing: 0) {
                                        Text("Log setup, run, and teardown script output to files for debugging. ")
                                            .foregroundStyle(.secondary)
                                        Button("Open Logs Directory") {
                                            let url = LaunchLogger.logsDirectoryURL
                                            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
                                            NSWorkspace.shared.open(url)
                                        }
                                        .pressable()
                                        .foregroundStyle(Color.accentColor)
                                    }
                                    .font(.caption)
                                } else {
                                    Text("Log setup, run, and teardown script output to files for debugging.")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }

                    if filter.matches(item: .advancedQuickActionDebug) {
                        SettingToggle(
                            "Quick action debug",
                            isOn: $quickActionDebug,
                            description: "Show a debug panel with command output from quick actions."
                        )
                    }

                    if filter.matches(item: .advancedClearProjects) {
                        LabeledContent("Clear project list") {
                            Button("Clear All...", role: .destructive, action: { showingClearConfirm = true })
                                .pressable()
                                .foregroundStyle(DesignColor.statusError)
                        }
                        Text("Removes all projects and workstreams from the sidebar. No files or directories on disk will be deleted.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .alert("Clear project list?", isPresented: $showingClearConfirm) {
            Button("Cancel", role: .cancel) {}
            Button("Clear All", role: .destructive) {
                NotificationCenter.default.post(name: .clearProjects, object: nil)
            }
        } message: {
            Text("This will remove all projects and workstreams from the sidebar. No files on disk will be deleted. This cannot be undone.")
        }
    }

    private var selectedNotificationMode: DesktopNotificationMode {
        DesktopNotificationMode(rawValue: desktopNotificationMode) ?? .all
    }

    private var selectedNotificationDelivery: DesktopNotificationDelivery {
        DesktopNotificationDelivery(rawValue: desktopNotificationDelivery) ?? .automatic
    }

    private var codeSigningStatusRow: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: codeSigningSymbol)
                .foregroundStyle(codeSigningTint)
                .font(.system(size: 14, weight: .semibold))
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 3) {
                Text(codeSigningTitle)
                    .font(.body)
                Text(codeSigningSubtitle)
                    .font(.caption)
                    .foregroundStyle(permissionsMonitor.snapshot.signingStatus.isStable ? Color.secondary : DesignColor.statusWarning)
            }

            Spacer(minLength: 12)

            if !permissionsMonitor.snapshot.signingStatus.isStable,
               permissionsMonitor.snapshot.signingStatus != .unknown
            {
                Button(copiedSigningCommand ? "Copied" : "Copy Command") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(SystemPermissionsProbe.localSigningCommand, forType: .string)
                    copiedSigningCommand = true
                    Task {
                        try? await Task.sleep(for: .seconds(2))
                        copiedSigningCommand = false
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(.vertical, 2)
    }

    private var codeSigningSymbol: String {
        switch permissionsMonitor.snapshot.signingStatus {
        case .signed:
            return "checkmark.seal.fill"
        case .adHoc, .unsigned:
            return "exclamationmark.triangle.fill"
        case .unknown:
            return "questionmark.circle"
        }
    }

    private var codeSigningTint: Color {
        switch permissionsMonitor.snapshot.signingStatus {
        case .signed:
            return DesignColor.statusSuccess
        case .adHoc, .unsigned:
            return DesignColor.statusWarning
        case .unknown:
            return .secondary
        }
    }

    private var codeSigningTitle: String {
        switch permissionsMonitor.snapshot.signingStatus {
        case .signed:
            return NSLocalizedString("Signed build", comment: "Code signing status: stable certificate")
        case .adHoc:
            return NSLocalizedString("Ad-hoc signed build", comment: "Code signing status: ad-hoc")
        case .unsigned:
            return NSLocalizedString("Unsigned build", comment: "Code signing status: unsigned")
        case .unknown:
            return NSLocalizedString("Code signature unavailable", comment: "Code signing status: unavailable")
        }
    }

    private var codeSigningSubtitle: String {
        switch permissionsMonitor.snapshot.signingStatus {
        case let .signed(identity):
            return String(
                format: NSLocalizedString("Signed with %@.", comment: "Code signing subtitle: signed"),
                identity
            )
        case .adHoc, .unsigned:
            return NSLocalizedString("macOS may ask for access again after a rebuild. For source builds, run ./scripts/dev.sh setup-signing in the repository to create a trusted local signing certificate, then reinstall.", comment: "Code signing subtitle: ad-hoc or unsigned")
        case .unknown:
            return NSLocalizedString("Could not inspect this build's code signature.", comment: "Code signing subtitle: unknown")
        }
    }

    private var notificationStatusTint: Color {
        switch attentionNotifier.authorizationState {
        case .authorized, .provisional:
            DesignColor.statusSuccess
        case .notDetermined:
            DesignColor.statusWarning
        case .denied, .unavailable:
            DesignColor.statusError
        case .unknown:
            .secondary
        }
    }

    private var notificationStatusTitle: String {
        switch attentionNotifier.authorizationState {
        case .authorized, .provisional:
            NSLocalizedString("macOS Notification Center: Allowed", comment: "Notification permission status: allowed")
        case .notDetermined:
            NSLocalizedString("macOS Notification Center: Permission not granted yet", comment: "Notification permission status: not determined")
        case .denied:
            NSLocalizedString("macOS Notification Center: Blocked in System Settings", comment: "Notification permission status: denied")
        case .unavailable:
            NSLocalizedString("macOS Notification Center: Unavailable for this build", comment: "Notification permission status: unavailable")
        case .unknown:
            NSLocalizedString("macOS Notification Center: Checking…", comment: "Notification permission status: checking")
        }
    }

    private var notificationStatusSubtitle: String {
        switch attentionNotifier.authorizationState {
        case .authorized, .provisional:
            NSLocalizedString("Workstream alerts can be delivered natively through macOS Notification Center.", comment: "Notification permission subtitle: allowed")
        case .notDetermined:
            NSLocalizedString("Grant permission to receive native macOS alerts, or rely on Automatic fallback banners.", comment: "Notification permission subtitle: not determined")
        case .denied:
            NSLocalizedString("Enable Dockyard in macOS System Settings → Notifications, or keep Automatic mode to use floating banners.", comment: "Notification permission subtitle: denied")
        case let .unavailable(reason):
            if selectedNotificationDelivery == .automatic {
                String(
                    format: NSLocalizedString("macOS rejected system notifications (%@). Automatic mode will show floating Dockyard banners instead.", comment: "Notification permission subtitle: unavailable with automatic fallback"),
                    reason
                )
            } else {
                String(
                    format: NSLocalizedString("macOS rejected system notifications (%@). Switch Notification style to Automatic or Floating Dockyard banners.", comment: "Notification permission subtitle: unavailable without fallback"),
                    reason
                )
            }
        case .unknown:
            NSLocalizedString("Checking notification authorization with macOS.", comment: "Notification permission subtitle: checking")
        }
    }

    private var notificationTestFeedback: (symbol: String, tint: Color, message: String)? {
        guard let result = attentionNotifier.lastTestResult else { return nil }
        switch result {
        case .deliveredViaSystem:
            return (
                "checkmark.circle.fill",
                DesignColor.statusSuccess,
                NSLocalizedString("Delivered via macOS Notification Center.", comment: "Test notification result: system")
            )
        case let .deliveredViaFloatingBanner(fallbackReason):
            if let fallbackReason, !fallbackReason.isEmpty {
                return (
                    "info.circle.fill",
                    DesignColor.statusInfo,
                    String(
                        format: NSLocalizedString("Delivered via floating Dockyard banner (macOS Notification Center unavailable: %@).", comment: "Test notification result: floating banner fallback"),
                        fallbackReason
                    )
                )
            }
            return (
                "checkmark.circle.fill",
                DesignColor.statusSuccess,
                NSLocalizedString("Delivered via floating Dockyard banner.", comment: "Test notification result: floating banner")
            )
        case let .failed(reason):
            return (
                "exclamationmark.triangle.fill",
                DesignColor.statusError,
                String(
                    format: NSLocalizedString("Could not deliver notification: %@", comment: "Test notification result: failed"),
                    reason
                )
            )
        case .suppressed:
            return (
                "bell.slash",
                .secondary,
                NSLocalizedString("Notification was suppressed.", comment: "Test notification result: suppressed")
            )
        }
    }

    private var selectedChannelDescription: String {
        (UpdateChannel(rawValue: updateChannel) ?? .releases).description
    }

    private var cliInstallButtonTitle: LocalizedStringKey {
        switch cliInspection.status {
        case .current: "Installed"
        case .legacyScript, .legacySymlink: "Update..."
        case .notInstalled, .invalid: "Install..."
        }
    }

    private var cliInstallDescription: String {
        switch cliInspection.status {
        case .current:
            return String(format: NSLocalizedString("The '%@' command is installed and ready to use.", comment: ""), Self.cliName)
        case .legacyScript, .legacySymlink:
            return String(format: NSLocalizedString("A legacy '%@' launcher was detected. Update to enable full local CLI commands.", comment: ""), Self.cliName)
        case .notInstalled, .invalid:
            return String(format: NSLocalizedString("Install the '%@' command to open directories and manage workstreams in %@ from any terminal.", comment: ""), Self.cliName, AppConstants.appName)
        }
    }

    private func installCLI() {
        let script = CLILauncherTemplate.render(
            urlScheme: AppConstants.urlScheme,
            appName: AppConstants.appName
        )
        let tempPath = NSTemporaryDirectory() + Self.cliName + "-\(UUID().uuidString)"
        try? script.write(toFile: tempPath, atomically: true, encoding: .utf8)
        chmod(tempPath, 0o755)
        defer { try? FileManager.default.removeItem(atPath: tempPath) }
        installWithPrivileges(source: tempPath)
    }

    private func installWithPrivileges(source: String) {
        let destination = "/usr/local/bin/\(Self.cliName)"
        let quotedSource = source.replacingOccurrences(of: "'", with: "'\\''")
        let quotedDest = destination.replacingOccurrences(of: "'", with: "'\\''")
        // Remove any legacy symlink before installing the unified regular launcher file.
        let script = "do shell script \"mkdir -p /usr/local/bin && rm -f '\(quotedDest)' && install -m 755 '\(quotedSource)' '\(quotedDest)'\" with administrator privileges"
        if let appleScript = NSAppleScript(source: script) {
            var error: NSDictionary?
            appleScript.executeAndReturnError(&error)
            if error == nil {
                cliInspection = Self.currentCLIInspection()
            }
        }
    }

    private func chmod(_ path: String, _ mode: mode_t) {
        Darwin.chmod(path, mode)
    }

    /// Inspect whether the CLI is installed with the unified launcher.
    private static func currentCLIInspection() -> CLILauncherInspection {
        let path = "/usr/local/bin/\(cliName)"
        return CLIInstallationValidator.inspectLauncher(atPath: path)
    }

    private func applyAppearance(_ mode: String) {
        switch mode {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: NSApp.appearance = nil
        }
    }

    private var availableLanguages: [(code: String, name: String)] {
        var languages: [(String, String)] = [("", NSLocalizedString("System Default", comment: ""))]
        let bundles = Bundle.main.localizations.filter { $0 != "Base" }.sorted()
        for code in bundles {
            let nativeLocale = Locale(identifier: code)
            let name = nativeLocale.localizedString(forLanguageCode: code) ?? code
            languages.append((code, name.capitalized))
        }
        return languages
    }

    private func applyLanguage(_ code: String) {
        if code.isEmpty {
            UserDefaults.standard.removeObject(forKey: "AppleLanguages")
        } else {
            UserDefaults.standard.set([code], forKey: "AppleLanguages")
        }
    }
}

// MARK: - System Permission Row

private struct SystemPermissionRow: View {
    let title: LocalizedStringKey
    let description: LocalizedStringKey
    let status: SystemPermissionStatus
    let actionTitle: LocalizedStringKey
    let action: () -> Void

    private var statusTint: Color {
        switch status {
        case .granted:
            return DesignColor.statusSuccess
        case .notGranted:
            return DesignColor.statusWarning
        case .manageInSystemSettings, .unknown:
            return .secondary
        }
    }

    private var statusBadgeText: LocalizedStringKey? {
        switch status {
        case .granted:
            return "Allowed"
        case .notGranted:
            return "Not allowed"
        case .manageInSystemSettings:
            return nil
        case .unknown:
            return "Unknown"
        }
    }

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Circle()
                .fill(statusTint)
                .frame(width: 8, height: 8)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title)
                    if let statusBadgeText {
                        Text(statusBadgeText)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(statusTint)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(statusTint.opacity(0.14))
                            )
                    }
                }
                Text(description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 12)

            Button(actionTitle, action: action)
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Setting Toggle

private enum SettingDescriptionStyle {
    case secondary
    case warning
}

private struct SettingToggle: View {
    let title: String
    @Binding var isOn: Bool
    let description: String
    var descriptionStyle: SettingDescriptionStyle

    init(_ title: String, isOn: Binding<Bool>, description: String, descriptionStyle: SettingDescriptionStyle = .secondary) {
        self.title = title
        _isOn = isOn
        self.description = description
        self.descriptionStyle = descriptionStyle
    }

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(title))
                Text(LocalizedStringKey(description))
                    .font(.caption)
                    .foregroundStyle(descriptionStyle == .warning ? DesignColor.statusWarning : .secondary)
            }
        }
        .frame(minHeight: 40)
    }
}

// MARK: - Tool Detection

enum BinaryStatus {
    case notFound
    case found(String)

    var isInstalled: Bool {
        if case .found = self { return true }
        return false
    }

    var path: String? {
        if case let .found(p) = self { return p }
        return nil
    }
}

struct ToolStatus {
    static let probeTimeout: TimeInterval = 2
    static let probeTerminationGrace: TimeInterval = 0.25
    static let maximumProbeOutputBytes = 64 * 1024

    var tmux: BinaryStatus = .notFound
    var tmuxVersion: String?
    var claude: BinaryStatus = .notFound
    var claudeVersion: String?
    var claudeSupportsSessionName: Bool = false
    var codex: BinaryStatus = .notFound
    var codexVersion: String?
    var opencode: BinaryStatus = .notFound
    var opencodeVersion: String?
    var agy: BinaryStatus = .notFound
    var agyVersion: String?
    var pi: BinaryStatus = .notFound
    var piVersion: String?
    var terminalBrowser: BinaryStatus = .notFound
    var terminalBrowserVersion: String?
    var gh: BinaryStatus = .notFound
    var ghVersion: String?
    var git: BinaryStatus = .notFound
    var gitVersion: String?

    static func detect() -> ToolStatus {
        var status = ToolStatus()

        status.tmux = findBinary("tmux")
        if let path = status.tmux.path {
            status.tmuxVersion = runForVersion(path, args: ["-V"])
        }

        status.claude = findBinary("claude")
        if let path = status.claude.path {
            status.claudeVersion = runForVersion(path, args: ["--version"])
            status.claudeSupportsSessionName = helpContainsFlag(path, flag: "--name")
        }

        status.codex = findBinary("codex")
        if let path = status.codex.path {
            status.codexVersion = runForVersion(path, args: ["--version"])
        }

        status.opencode = findBinary("opencode")
        if let path = status.opencode.path {
            status.opencodeVersion = runForVersion(path, args: ["--version"])
        }

        status.agy = findBinary("agy")
        if let path = status.agy.path {
            status.agyVersion = runForVersion(path, args: ["--version"])
        }

        status.pi = findBinary("pi")
        if let path = status.pi.path {
            status.piVersion = runForVersion(path, args: ["--version"])
        }

        status.terminalBrowser = findBinary("terminal-browser")
        if let path = status.terminalBrowser.path {
            status.terminalBrowserVersion = runForVersion(path, args: ["--version"])
        }

        status.gh = findBinary("gh")
        if let path = status.gh.path {
            status.ghVersion = runForVersion(path, args: ["--version"])
        }

        status.git = findBinary("git")
        if let path = status.git.path {
            status.gitVersion = runForVersion(path, args: ["--version"])
        }

        return status
    }

    private static func findBinary(_ name: String) -> BinaryStatus {
        guard let path = CommandLineTools.path(for: name) else { return .notFound }
        return .found(path)
    }

    static func runForVersion(
        _ path: String,
        args: [String],
        processFactory: ToolProbeProcessFactory = defaultToolProbeProcessFactory
    ) -> String? {
        guard let output = runCommand(path, args: args, processFactory: processFactory) else { return nil }
        let trimmed = output
            .replacingOccurrences(of: "tmux ", with: "")
            .replacingOccurrences(of: "gh version ", with: "")
            .replacingOccurrences(of: "codex-cli ", with: "")
        return trimmed.components(separatedBy: .newlines).first?.trimmingCharacters(in: .whitespaces)
    }

    static func helpContainsFlag(
        _ path: String,
        flag: String,
        processFactory: ToolProbeProcessFactory = defaultToolProbeProcessFactory
    ) -> Bool {
        guard let output = runCommand(
            path,
            args: ["--help"],
            includeStderr: true,
            processFactory: processFactory
        ) else { return false }
        return output.contains(flag)
    }

    private static func checkGhAuth(_ ghPath: String) -> String? {
        guard let output = runCommand(ghPath, args: ["auth", "status"], includeStderr: true) else {
            return "Not authenticated"
        }
        if let range = output.range(of: "account ") {
            let afterAccount = output[range.upperBound...]
            let username = afterAccount.prefix(while: { !$0.isWhitespace && $0 != "(" })
            if !username.isEmpty {
                return String(username)
            }
        }
        if output.contains("Logged in") {
            return "Authenticated"
        }
        return "Not authenticated"
    }

    static func runCommand(
        _ path: String,
        args: [String],
        includeStderr: Bool = false,
        processFactory: ToolProbeProcessFactory = defaultToolProbeProcessFactory
    ) -> String? {
        let process: any ToolProbeProcess
        do {
            process = try processFactory(
                URL(fileURLWithPath: path),
                args,
                includeStderr,
                maximumProbeOutputBytes
            )
            try process.run()
        } catch {
            return nil
        }

        guard process.waitForExit(timeout: probeTimeout) else {
            process.terminate()
            if !process.waitForExit(timeout: probeTerminationGrace) {
                process.forceTerminate()
                _ = process.waitForExit(timeout: probeTerminationGrace)
            }
            return nil
        }

        let result = process.result
        guard !result.outputExceededLimit,
              result.terminationStatus == 0 || includeStderr
        else { return nil }
        return String(data: result.output, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private struct ToolRow: View {
    let name: String
    let status: BinaryStatus
    var version: String?
    var detail: String?

    var body: some View {
        HStack {
            Image(systemName: status.isInstalled ? "checkmark.circle.fill" : "xmark.circle")
                .foregroundStyle(status.isInstalled ? DesignColor.statusSuccess : .secondary)
                .accessibilityLabel(status.isInstalled ? "Installed" : "Not found")

            Text(name)
                .font(.system(.body, design: .monospaced))

            if let version {
                Text(version)
                    .font(.caption)
                    .tabularNumbers()
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if status.isInstalled {
                if let detail {
                    let isAuth = detail != "Not authenticated"
                    HStack(spacing: 4) {
                        Circle()
                            .fill(isAuth ? DesignColor.statusSuccess : DesignColor.statusWarning)
                            .frame(width: 6, height: 6)
                            .accessibilityLabel(isAuth ? "Authenticated" : "Not authenticated")
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                Text("Not found")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - App Detection

struct AppInfo: Identifiable, @unchecked Sendable {
    let name: String
    let bundleID: String
    var id: String {
        bundleID
    }

    var icon: NSImage? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
    }

    private static func isAppInstalled(_ bundleID: String) -> Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil
    }

    static func detectTerminals() -> [AppInfo] {
        let candidates: [(String, String)] = [
            ("Ghostty", "com.mitchellh.ghostty"),
            ("iTerm2", "com.googlecode.iterm2"),
            ("Terminal", "com.apple.Terminal"),
            ("Warp", "dev.warp.Warp-Stable"),
            ("Alacritty", "org.alacritty"),
            ("kitty", "net.kovidgoyal.kitty"),
        ]
        return candidates.compactMap { name, id in
            isAppInstalled(id) ? AppInfo(name: name, bundleID: id) : nil
        }
    }

    static func detectBrowsers() -> [AppInfo] {
        let candidates: [(String, String)] = [
            ("Safari", "com.apple.Safari"),
            ("Google Chrome", "com.google.Chrome"),
            ("Firefox", "org.mozilla.firefox"),
            ("Arc", "company.thebrowser.Browser"),
            ("Brave", "com.brave.Browser"),
            ("Microsoft Edge", "com.microsoft.edgemac"),
            ("Opera", "com.operasoftware.Opera"),
        ]
        return candidates.compactMap { name, id in
            isAppInstalled(id) ? AppInfo(name: name, bundleID: id) : nil
        }
    }
}

private struct CompanionMobilePushSettingsView: View {
    @ObservedObject private var pushService = CompanionWebPushService.shared
    @ObservedObject private var server = CompanionServer.shared
    @AppStorage(CompanionWebPushStore.enabledStorageKey) private var pushEnabled: Bool = true
    @State private var isTesting = false
    @State private var testFeedback: (message: String, isError: Bool)?

    private var statusCaption: String {
        let count = pushService.subscriptionCount
        if count == 0 {
            return NSLocalizedString(
                "No phones subscribed yet. Open Dockyard Mobile over HTTPS, add it to your Home Screen, and tap the bell icon.",
                comment: "Mobile push settings status when no devices subscribed"
            )
        }
        if count == 1 {
            return NSLocalizedString(
                "1 device subscribed for lock-screen push notifications.",
                comment: "Mobile push settings status for 1 device"
            )
        }
        return String(
            format: NSLocalizedString(
                "%d devices subscribed for lock-screen push notifications.",
                comment: "Mobile push settings status for multiple devices"
            ),
            count
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Send push notifications to paired phones", isOn: Binding(
                get: { pushEnabled },
                set: { newValue in
                    pushEnabled = newValue
                    CompanionWebPushStore.setEnabled(newValue)
                }
            ))

            Text(statusCaption)
                .font(.caption)
                .foregroundStyle(.secondary)

            if pushService.subscriptionCount > 0 {
                HStack(spacing: 8) {
                    Button("Send Test Push") {
                        isTesting = true
                        testFeedback = nil
                        Task {
                            let summary = await pushService.sendTestPush()
                            isTesting = false
                            if summary.delivered > 0 {
                                testFeedback = (
                                    String(
                                        format: NSLocalizedString("Push service accepted %d of %d test notifications. Check the devices.", comment: ""),
                                        summary.delivered,
                                        summary.delivered + summary.failed
                                    ),
                                    summary.failed > 0
                                )
                            } else {
                                testFeedback = (
                                    String(
                                        format: NSLocalizedString("Test push failed: %@", comment: "Mobile test push failed"),
                                        summary.lastError ?? NSLocalizedString("Invalid push subscription.", comment: "")
                                    ),
                                    true
                                )
                            }
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(isTesting || !pushEnabled || !server.isRunning)

                    Button("Clear Subscriptions") {
                        CompanionWebPushStore.removeAll()
                        testFeedback = nil
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .disabled(isTesting)
                }
            }

            if let feedback = testFeedback {
                Text(feedback.message)
                    .font(.caption2)
                    .foregroundStyle(feedback.isError ? DesignColor.statusError : DesignColor.statusSuccess)
            }
        }
        .onAppear {
            pushService.refreshSubscriptionCount()
        }
    }
}
