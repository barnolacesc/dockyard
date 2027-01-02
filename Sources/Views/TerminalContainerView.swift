// ABOUTME: Workspace view with dynamic tabs for agent, terminals, and browsers.
// ABOUTME: Info and Agent are always present; terminals and browsers are added on demand.

import os
import SwiftUI
import WebKit

private let logger = Logger(subsystem: "dockyard", category: "surface-cache")

extension Notification.Name {
    static let terminalSurfaceClosed = Notification.Name("dockyard.terminalSurfaceClosed")
    static let toggleInfo = Notification.Name("dockyard.toggleInfo")
    static let toggleTerminal = Notification.Name("dockyard.toggleTerminal")
    static let toggleBrowser = Notification.Name("dockyard.toggleBrowser")
    static let focusAgent = Notification.Name("dockyard.focusAgent")
    static let splitAgent = Notification.Name("dockyard.splitAgent")
    static let splitTerminal = Notification.Name("dockyard.splitTerminal")
    static let splitBrowser = Notification.Name("dockyard.splitBrowser")
    static let toggleSplitOrientation = Notification.Name("dockyard.toggleSplitOrientation")
    static let closeTerminal = Notification.Name("dockyard.closeTerminal")
    static let nextTab = Notification.Name("dockyard.nextTab")
    static let prevTab = Notification.Name("dockyard.prevTab")
    static let terminalTitleChanged = Notification.Name("dockyard.terminalTitleChanged")
    static let toggleEditor = Notification.Name("dockyard.toggleEditor")
    static let agentBrowserAdded = Notification.Name("dockyard.agentBrowserAdded")
    static let selectWorkspaceTab = Notification.Name("dockyard.selectWorkspaceTab")
    static let terminalSurfaceAlerted = Notification.Name("dockyard.terminalSurfaceAlerted")
}

enum SetupStateStore {
    private static let userDefaultsKey = "dockyard.setupCompleted"

    private struct LossyIdentifier: Decodable {
        let value: String?

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            guard let rawValue = try? container.decode(String.self),
                  let identifier = UUID(uuidString: rawValue)
            else {
                value = nil
                return
            }
            value = identifier.uuidString
        }
    }

    private static func completedIdentifiers(in defaults: UserDefaults) -> Set<String> {
        guard let data = defaults.data(forKey: userDefaultsKey),
              let decoded = try? JSONDecoder().decode([LossyIdentifier].self, from: data)
        else { return [] }
        return Set(decoded.compactMap(\.value))
    }

    static func isCompleted(for workstreamID: UUID, defaults: UserDefaults = .standard) -> Bool {
        completedIdentifiers(in: defaults).contains(workstreamID.uuidString)
    }

    static func markCompleted(for workstreamID: UUID, defaults: UserDefaults = .standard) {
        var saved = completedIdentifiers(in: defaults)
        saved.insert(workstreamID.uuidString)
        guard let data = try? JSONEncoder().encode(saved) else { return }
        defaults.set(data, forKey: userDefaultsKey)
    }

    static func remove(for workstreamID: UUID, defaults: UserDefaults = .standard) {
        var saved = completedIdentifiers(in: defaults)
        saved.remove(workstreamID.uuidString)
        guard let encoded = try? JSONEncoder().encode(saved) else { return }
        defaults.set(encoded, forKey: userDefaultsKey)
    }
}

func reorderedCustomTabs(_ tabs: [WorkspaceTab], dragging draggedTab: WorkspaceTab, to targetTab: WorkspaceTab) -> [WorkspaceTab] {
    guard draggedTab != targetTab,
          draggedTab.isCloseable,
          targetTab.isCloseable,
          let sourceIndex = tabs.firstIndex(of: draggedTab),
          let targetIndex = tabs.firstIndex(of: targetTab)
    else {
        return tabs
    }

    var reordered = tabs
    let movedTab = reordered.remove(at: sourceIndex)
    let insertionIndex = targetIndex > sourceIndex ? targetIndex - 1 : targetIndex
    reordered.insert(movedTab, at: insertionIndex)
    return reordered
}

/// A tab in the workspace. Info and Agent are permanent; terminals and browsers are closeable.
enum WorkspaceTab: Codable, Hashable {
    case info
    case agent
    case terminal(UUID)
    case browser(UUID)
    case agentBrowser(UUID)

    var isCloseable: Bool {
        switch self {
        case .info, .agent: return false
        case .terminal, .browser, .agentBrowser: return true
        }
    }
}

/// Lightweight summary of a non-agent workspace tab shown as a sub-row in the sidebar.
struct SidebarWorkstreamTab: Equatable, Identifiable {
    enum Kind: Equatable {
        case terminal
        case editor
        case browser
        case agentBrowser

        var iconSystemName: String {
            switch self {
            case .terminal: return "terminal"
            case .editor: return "doc.text"
            case .browser: return "globe"
            case .agentBrowser: return "globe.badge.chevron.backward"
            }
        }

        var fallbackTitle: String {
            switch self {
            case .terminal: return NSLocalizedString("Terminal", comment: "Sidebar open tab fallback label")
            case .editor: return NSLocalizedString("Editor", comment: "Sidebar open tab fallback label")
            case .browser: return NSLocalizedString("Browser", comment: "Sidebar open tab fallback label")
            case .agentBrowser: return NSLocalizedString("Agent Browser", comment: "Sidebar open tab fallback label")
            }
        }
    }

    let id: UUID
    let tab: WorkspaceTab
    let kind: Kind
    let title: String
    let detail: String?
    let isActive: Bool
}

func compactBrowserDisplayURL(_ rawURL: String?) -> String? {
    guard let trimmed = rawURL?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
        return nil
    }
    if let components = URLComponents(string: trimmed), let host = components.host, !host.isEmpty {
        var display = host
        if let port = components.port {
            display += ":\(port)"
        }
        let path = components.path
        if !path.isEmpty, path != "/" {
            display += path.hasSuffix("/") ? String(path.dropLast()) : path
        }
        return display
    }
    var stripped = trimmed
    if stripped.hasPrefix("https://") {
        stripped = String(stripped.dropFirst("https://".count))
    } else if stripped.hasPrefix("http://") {
        stripped = String(stripped.dropFirst("http://".count))
    }
    while stripped.hasSuffix("/") {
        stripped.removeLast()
    }
    return stripped.isEmpty ? nil : stripped
}

/// Captured workspace tab state for a workstream, used to survive navigation.
struct WorkspaceTabSnapshot: Codable {
    var tabs: [WorkspaceTab]
    var terminalCount: Int
    var browserCount: Int
    var activeTab: WorkspaceTab
    var browserTitles: [UUID: String]
    var terminalTitles: [UUID: String]
    var runStarted: Bool
    var runStoppedManually: Bool
    var terminalEditorCommands: [UUID: String] = [:]
    var browserURLs: [UUID: String] = [:]

    init(
        tabs: [WorkspaceTab],
        terminalCount: Int,
        browserCount: Int,
        activeTab: WorkspaceTab,
        browserTitles: [UUID: String] = [:],
        terminalTitles: [UUID: String] = [:],
        runStarted: Bool = false,
        runStoppedManually: Bool = false,
        terminalEditorCommands: [UUID: String] = [:],
        browserURLs: [UUID: String] = [:]
    ) {
        self.tabs = tabs
        self.terminalCount = terminalCount
        self.browserCount = browserCount
        self.activeTab = activeTab
        self.browserTitles = browserTitles
        self.terminalTitles = terminalTitles
        self.runStarted = runStarted
        self.runStoppedManually = runStoppedManually
        self.terminalEditorCommands = terminalEditorCommands
        self.browserURLs = browserURLs
    }

    enum CodingKeys: String, CodingKey {
        case tabs
        case terminalCount
        case browserCount
        case activeTab
        case browserTitles
        case terminalTitles
        case runStarted
        case runStoppedManually
        case terminalEditorCommands
        case browserURLs
    }

    private enum DecodedWorkspaceTab: Decodable {
        case info
        case agent
        case terminal(UUID)
        case browser(UUID)
        case agentBrowser(UUID)
        case legacyEditor

        private enum CodingKeys: String, CodingKey {
            case info
            case agent
            case terminal
            case browser
            case agentBrowser
            case editor
        }

        private enum AssociatedKeys: String, CodingKey {
            case _0
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            if container.contains(.info) {
                self = .info
            } else if container.contains(.agent) {
                self = .agent
            } else if container.contains(.terminal) {
                let nested = try container.nestedContainer(keyedBy: AssociatedKeys.self, forKey: .terminal)
                let id = try nested.decode(UUID.self, forKey: ._0)
                self = .terminal(id)
            } else if container.contains(.browser) {
                let nested = try container.nestedContainer(keyedBy: AssociatedKeys.self, forKey: .browser)
                let id = try nested.decode(UUID.self, forKey: ._0)
                self = .browser(id)
            } else if container.contains(.agentBrowser) {
                let nested = try container.nestedContainer(keyedBy: AssociatedKeys.self, forKey: .agentBrowser)
                let id = try nested.decode(UUID.self, forKey: ._0)
                self = .agentBrowser(id)
            } else if container.contains(.editor) {
                self = .legacyEditor
            } else {
                throw DecodingError.dataCorrupted(
                    DecodingError.Context(
                        codingPath: decoder.codingPath,
                        debugDescription: "Unknown WorkspaceTab variant"
                    )
                )
            }
        }

        var toWorkspaceTab: WorkspaceTab? {
            switch self {
            case .info: return .info
            case .agent: return .agent
            case let .terminal(id): return .terminal(id)
            case let .browser(id): return .browser(id)
            case let .agentBrowser(id): return .agentBrowser(id)
            case .legacyEditor: return nil
            }
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawTabs = try container.decode([DecodedWorkspaceTab].self, forKey: .tabs)
        let filteredTabs = rawTabs.compactMap { $0.toWorkspaceTab }.filter { $0 != .info }
        tabs = filteredTabs.isEmpty ? [.agent] : filteredTabs
        terminalCount = try container.decode(Int.self, forKey: .terminalCount)
        browserCount = try container.decode(Int.self, forKey: .browserCount)
        let rawActiveTab = try container.decode(DecodedWorkspaceTab.self, forKey: .activeTab)
        if let active = rawActiveTab.toWorkspaceTab, tabs.contains(active) {
            activeTab = active
        } else {
            activeTab = .agent
        }
        browserTitles = (try? container.decode([UUID: String].self, forKey: .browserTitles)) ?? [:]
        terminalTitles = (try? container.decode([UUID: String].self, forKey: .terminalTitles)) ?? [:]
        runStarted = (try? container.decode(Bool.self, forKey: .runStarted)) ?? false
        runStoppedManually = (try? container.decode(Bool.self, forKey: .runStoppedManually)) ?? false
        terminalEditorCommands = (try? container.decode([UUID: String].self, forKey: .terminalEditorCommands)) ?? [:]
        browserURLs = (try? container.decode([UUID: String].self, forKey: .browserURLs)) ?? [:]
    }

    /// Returns a copy with dead terminal tabs removed.
    /// Native browser tabs are kept regardless; terminal-backed tabs require a live surface.
    func reconciled(liveSurfaceIDs: Set<UUID>) -> WorkspaceTabSnapshot {
        let filteredTabs = tabs.filter { tab in
            if case .info = tab { return false }
            if case let .terminal(id) = tab {
                return liveSurfaceIDs.contains(id)
            }
            if case let .agentBrowser(id) = tab {
                return liveSurfaceIDs.contains(id)
            }
            return true
        }
        let finalTabs = filteredTabs.isEmpty ? [.agent] : filteredTabs
        let resolvedActiveTab = finalTabs.contains(activeTab) ? activeTab : .agent
        let liveTerminalEditorCommands = terminalEditorCommands.filter { liveSurfaceIDs.contains($0.key) }
        return WorkspaceTabSnapshot(
            tabs: finalTabs,
            terminalCount: terminalCount,
            browserCount: browserCount,
            activeTab: resolvedActiveTab,
            browserTitles: browserTitles,
            terminalTitles: terminalTitles,
            runStarted: runStarted,
            runStoppedManually: runStoppedManually,
            terminalEditorCommands: liveTerminalEditorCommands,
            browserURLs: browserURLs
        )
    }

    /// Keep a restored tab in place. Only the interactive button selects a new tab.
    mutating func agentBrowserTab() throws -> UUID {
        let ids = tabs.compactMap { tab -> UUID? in
            if case let .agentBrowser(id) = tab { return id }
            return nil
        }
        guard ids.count < 2 else { throw BrowserPreviewError.ambiguous }
        if let id = ids.first { return id }
        let id = UUID()
        tabs.append(.agentBrowser(id))
        return id
    }

    /// Returns a copy with the specified exited terminal/agent-browser surface removed, or nil if absent.
    func removingTerminalSurface(_ surfaceID: UUID) -> WorkspaceTabSnapshot? {
        let filteredTabs = tabs.filter { tab in
            switch tab {
            case let .terminal(id), let .agentBrowser(id):
                return id != surfaceID
            case .info, .agent, .browser:
                return true
            }
        }
        guard filteredTabs.count != tabs.count else { return nil }
        let finalTabs = filteredTabs.isEmpty ? [.agent] : filteredTabs
        let resolvedActiveTab = finalTabs.contains(activeTab) ? activeTab : .agent
        var updatedTerminalTitles = terminalTitles
        updatedTerminalTitles.removeValue(forKey: surfaceID)
        var updatedEditorCommands = terminalEditorCommands
        updatedEditorCommands.removeValue(forKey: surfaceID)
        return WorkspaceTabSnapshot(
            tabs: finalTabs,
            terminalCount: terminalCount,
            browserCount: browserCount,
            activeTab: resolvedActiveTab,
            browserTitles: browserTitles,
            terminalTitles: updatedTerminalTitles,
            runStarted: runStarted,
            runStoppedManually: runStoppedManually,
            terminalEditorCommands: updatedEditorCommands,
            browserURLs: browserURLs
        )
    }

    /// Non-agent tabs in display order for rendering under a workstream row in the sidebar.
    func sidebarOpenTabs() -> [SidebarWorkstreamTab] {
        tabs.compactMap { tab in
            switch tab {
            case .info, .agent:
                return nil
            case let .terminal(id):
                let kind: SidebarWorkstreamTab.Kind = terminalEditorCommands[id] != nil ? .editor : .terminal
                let rawTitle = terminalTitles[id]?.trimmingCharacters(in: .whitespacesAndNewlines)
                let title = (rawTitle?.isEmpty == false) ? rawTitle! : kind.fallbackTitle
                return SidebarWorkstreamTab(
                    id: id,
                    tab: tab,
                    kind: kind,
                    title: title,
                    detail: nil,
                    isActive: activeTab == tab
                )
            case let .browser(id):
                let rawTitle = browserTitles[id]?.trimmingCharacters(in: .whitespacesAndNewlines)
                let rawURL = browserURLs[id]?.trimmingCharacters(in: .whitespacesAndNewlines)
                let compactURL = compactBrowserDisplayURL(rawURL)
                let title: String
                let detail: String?
                if let rawTitle, !rawTitle.isEmpty {
                    title = rawTitle
                    detail = (rawURL?.isEmpty == false && rawURL != rawTitle) ? rawURL : nil
                } else if let compactURL {
                    title = compactURL
                    detail = (rawURL?.isEmpty == false && rawURL != compactURL) ? rawURL : nil
                } else {
                    title = SidebarWorkstreamTab.Kind.browser.fallbackTitle
                    detail = nil
                }
                return SidebarWorkstreamTab(
                    id: id,
                    tab: tab,
                    kind: .browser,
                    title: title,
                    detail: detail,
                    isActive: activeTab == tab
                )
            case let .agentBrowser(id):
                let rawTitle = terminalTitles[id]?.trimmingCharacters(in: .whitespacesAndNewlines)
                let title = (rawTitle?.isEmpty == false) ? rawTitle! : SidebarWorkstreamTab.Kind.agentBrowser.fallbackTitle
                return SidebarWorkstreamTab(
                    id: id,
                    tab: tab,
                    kind: .agentBrowser,
                    title: title,
                    detail: nil,
                    isActive: activeTab == tab
                )
            }
        }
    }
}

enum WorkspaceTabSnapshotStore {
    static let maximumRestoreBytes = 1_048_576
    private static let userDefaultsKey = "dockyard.workspaceTabSnapshots"

    static func loadAll(defaults: UserDefaults = .standard) -> [UUID: WorkspaceTabSnapshot] {
        guard let data = defaults.data(forKey: userDefaultsKey),
              data.count <= maximumRestoreBytes,
              let saved = decodeSnapshots(from: data)
        else { return [:] }
        var result: [UUID: WorkspaceTabSnapshot] = [:]
        for (key, snapshot) in saved {
            if let uuid = UUID(uuidString: key) {
                result[uuid] = snapshot
            }
        }
        return result
    }

    static func load(for workstreamID: UUID, defaults: UserDefaults = .standard) -> WorkspaceTabSnapshot? {
        guard let data = defaults.data(forKey: userDefaultsKey),
              data.count <= maximumRestoreBytes,
              let saved = decodeSnapshots(from: data)
        else { return nil }
        return saved[workstreamID.uuidString]
    }

    static func save(_ snapshot: WorkspaceTabSnapshot, for workstreamID: UUID, defaults: UserDefaults = .standard) {
        var saved: [String: WorkspaceTabSnapshot] = [:]
        if let data = defaults.data(forKey: userDefaultsKey),
           let existing = decodeSnapshots(from: data)
        {
            saved = existing
        }
        saved[workstreamID.uuidString] = snapshot
        guard let data = try? JSONEncoder().encode(saved) else { return }
        defaults.set(data, forKey: userDefaultsKey)
    }

    static func remove(for workstreamID: UUID) {
        guard let data = UserDefaults.standard.data(forKey: userDefaultsKey),
              var saved = decodeSnapshots(from: data)
        else { return }
        saved.removeValue(forKey: workstreamID.uuidString)
        guard let encoded = try? JSONEncoder().encode(saved) else { return }
        UserDefaults.standard.set(encoded, forKey: userDefaultsKey)
    }

    /// Decodes each workstream independently so one obsolete or malformed
    /// snapshot cannot prevent every other workstream from being restored.
    static func decodeSnapshots(from data: Data) -> [String: WorkspaceTabSnapshot]? {
        try? JSONDecoder().decode(LossyWorkspaceTabSnapshots.self, from: data).snapshots
    }

    private struct LossyWorkspaceTabSnapshots: Decodable {
        let snapshots: [String: WorkspaceTabSnapshot]

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: SnapshotKey.self)
            var decoded: [String: WorkspaceTabSnapshot] = [:]
            for key in container.allKeys {
                if let snapshot = try? container.decode(WorkspaceTabSnapshot.self, forKey: key) {
                    decoded[key.stringValue] = snapshot
                }
            }
            snapshots = decoded
        }
    }

    private struct SnapshotKey: CodingKey {
        let stringValue: String

        init?(stringValue: String) {
            self.stringValue = stringValue
        }

        let intValue: Int? = nil

        init?(intValue _: Int) {
            return nil
        }
    }
}

func startupWorkspaceTabState(
    snapshot: WorkspaceTabSnapshot?,
    persistedSnapshot: WorkspaceTabSnapshot?,
    preferredActiveTab: WorkspaceTab? = nil
) -> WorkspaceTabSnapshot {
    var resolved: WorkspaceTabSnapshot
    if let snapshot {
        resolved = sanitizedWorkspaceTabSnapshot(snapshot)
    } else if let persistedSnapshot {
        resolved = sanitizedWorkspaceTabSnapshot(persistedSnapshot)
    } else {
        resolved = defaultWorkspaceTabSnapshot()
    }
    if let preferredActiveTab, resolved.tabs.contains(preferredActiveTab) {
        resolved.activeTab = preferredActiveTab
    }
    return resolved
}

private func defaultWorkspaceTabSnapshot() -> WorkspaceTabSnapshot {
    WorkspaceTabSnapshot(
        tabs: [.agent],
        terminalCount: 0,
        browserCount: 0,
        activeTab: .agent,
        browserTitles: [:],
        terminalTitles: [:],
        runStarted: false,
        runStoppedManually: false,
        terminalEditorCommands: [:]
    )
}

private func sanitizedWorkspaceTabSnapshot(_ snapshot: WorkspaceTabSnapshot) -> WorkspaceTabSnapshot {
    var cleaned = snapshot
    var tabs: [WorkspaceTab] = []
    if !snapshot.tabs.contains(.agent) {
        tabs.append(.agent)
    }
    for tab in snapshot.tabs where tab != .info && !tabs.contains(tab) {
        tabs.append(tab)
    }
    cleaned.tabs = tabs.isEmpty ? [.agent] : tabs
    if !cleaned.tabs.contains(cleaned.activeTab) {
        cleaned.activeTab = .agent
    }
    return cleaned
}

func workspaceEnvironmentVariables(
    workstreamID: UUID,
    projectName: String,
    workstreamName: String,
    projectDirectory: String,
    workingDirectory: String,
    port: Int,
    codingCLI: CodingCLI,
    agentTeams: Bool,
    defaultBranch: String,
    scriptSource: String?
) -> [String: String] {
    WorkstreamEnvironment.variables(
        workstreamID: workstreamID,
        projectName: projectName,
        workstreamName: workstreamName,
        projectDirectory: projectDirectory,
        workingDirectory: workingDirectory,
        port: port,
        codingCLI: codingCLI,
        agentTeams: agentTeams,
        defaultBranch: defaultBranch,
        scriptSource: scriptSource
    )
}

func resolvedTerminalEditorCommand(_ raw: String) -> String {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? "nvim ." : trimmed
}

func terminalEditorLaunchCommand(_ raw: String, shell: String = CommandBuilder.userShell) -> String {
    let command = resolvedTerminalEditorCommand(raw)
    if command.hasPrefix(shell) && command.contains(" -lic ") {
        return command
    }
    return CommandBuilder.loginCommand(command, shell: shell)
}

func terminalBrowserLaunchCommand(path: String, url: String) -> String {
    "\(CommandBuilder.shellQuote(path)) open \(CommandBuilder.shellQuote(url))"
}

func terminalBrowserEnvironment(surfaceID: UUID, base: [String: String] = [:]) -> [String: String] {
    base.merging([
        "TMUX": "", "TMUX_PANE": "",
        ProjectTerminal.surfaceIDEnvVar: surfaceID.uuidString,
        "TERMINAL_BROWSER_NO_MERGE": "1",
    ]) { _, marker in marker }
}

func terminalBackedSurfaceIDs(in snapshot: WorkspaceTabSnapshot?) -> Set<UUID> {
    Set(snapshot?.tabs.compactMap { tab in
        switch tab {
        case let .terminal(id), let .agentBrowser(id): return id
        case .info, .agent, .browser: return nil
        }
    } ?? [])
}

enum TerminalSessionMode: Equatable {
    case standard
    case tmux
    case waitingForTools

    static func resolve(tmuxModeEnabled: Bool, isDetectingTools: Bool, tmuxInstalled: Bool) -> Self {
        if tmuxModeEnabled {
            if isDetectingTools {
                return .waitingForTools
            }
            if tmuxInstalled {
                return .tmux
            }
        }
        return .standard
    }
}

struct TerminalContainerView: View {
    let workstreamID: UUID
    let workingDirectory: String
    let projectDirectory: String
    let projectName: String
    let workstreamName: String
    let initialAgentPrompt: String?
    let agentModel: String?
    @Binding var bypassPermissions: Bool
    @Binding var workstreamCodingCLI: String?
    let isActive: Bool

    @EnvironmentObject var surfaceCache: TerminalSurfaceCache
    @EnvironmentObject var appEnv: AppEnvironment
    @EnvironmentObject var agentStateStore: AgentStateStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("dockyard.codingCLI") private var codingCLIRaw: String = ""
    @AppStorage("dockyard.defaultBrowser") private var defaultBrowser: String = ""
    @AppStorage("dockyard.tmuxMode") private var tmuxMode: Bool = false
    @AppStorage("dockyard.agentTeams") private var agentTeams: Bool = false
    @AppStorage("dockyard.autoRenameBranch") private var autoRenameBranch: Bool = true
    @AppStorage("dockyard.allowOutsideWorktree") private var allowOutsideWorktree: Bool = false
    @AppStorage("dockyard.quickActionDebug") private var quickActionDebug: Bool = false
    @AppStorage("dockyard.terminalEditorCommand") private var terminalEditorCommand: String = "nvim ."
    @State private var activeTab: WorkspaceTab = .agent
    @State private var splitTab: WorkspaceTab?
    @AppStorage("dockyard.splitOrientation") private var splitOrientation: String = "horizontal"
    @State private var tabs: [WorkspaceTab] = [.agent]
    @State private var showWorkstreamInfo = false
    @State private var activeAgentAction: QuickAction?
    @State private var activeActionInvocationID: UUID?
    @State private var observedAgentTurn = false
    @State private var terminalCount = 0
    @State private var browserCount = 0
    @State private var unreadTabs = Set<WorkspaceTab>()
    @State private var scriptConfig: ScriptConfig = .empty
    @State private var browserTitles: [UUID: String] = [:]
    @State private var terminalTitles: [UUID: String] = [:]
    @State private var terminalEditorCommands: [UUID: String] = [:]
    @State private var browserURLs: [UUID: String] = [:]
    @State private var cachedAgentCommand: String?
    @State private var draggedCustomTab: WorkspaceTab?
    @StateObject private var portDetector: PortDetector
    @StateObject private var setupRunner: SetupRunner
    @State private var runStoppedManually = false
    @State private var runStarted = false
    @State private var workspaceStarted = false
    @State private var defaultBranch = "main"
    @State private var livePermissionHint: String?
    @State private var showScriptApproval = false
    @State private var showScriptApprovalNotice = false
    @State private var didOfferScriptApproval = false
    @State private var scriptApprovalNoticeTask: Task<Void, Never>?
    init(
        workstreamID: UUID,
        workingDirectory: String,
        projectDirectory: String,
        projectName: String,
        workstreamName: String,
        initialAgentPrompt: String? = nil,
        agentModel: String? = nil,
        bypassPermissions: Binding<Bool> = .constant(false),
        workstreamCodingCLI: Binding<String?> = .constant(nil),
        isActive: Bool,
        scriptConfig: ScriptConfig = .empty,
        initialTabState: WorkspaceTabSnapshot = startupWorkspaceTabState(snapshot: nil, persistedSnapshot: nil)
    ) {
        self.workstreamID = workstreamID
        self.workingDirectory = workingDirectory
        self.projectDirectory = projectDirectory
        self.projectName = projectName
        self.workstreamName = workstreamName
        self.initialAgentPrompt = initialAgentPrompt
        self.agentModel = agentModel
        _bypassPermissions = bypassPermissions
        _workstreamCodingCLI = workstreamCodingCLI
        self.isActive = isActive
        _activeTab = State(initialValue: initialTabState.activeTab)
        _tabs = State(initialValue: initialTabState.tabs)
        _terminalCount = State(initialValue: initialTabState.terminalCount)
        _browserCount = State(initialValue: initialTabState.browserCount)
        _scriptConfig = State(initialValue: scriptConfig)
        _browserTitles = State(initialValue: initialTabState.browserTitles)
        _terminalTitles = State(initialValue: initialTabState.terminalTitles)
        _terminalEditorCommands = State(initialValue: initialTabState.terminalEditorCommands)
        _browserURLs = State(initialValue: initialTabState.browserURLs)
        _runStoppedManually = State(initialValue: initialTabState.runStoppedManually)
        _runStarted = State(initialValue: initialTabState.runStarted)
        _portDetector = StateObject(wrappedValue: PortDetector(workstreamID: workstreamID))
        _setupRunner = StateObject(wrappedValue: SetupRunner(workstreamID: workstreamID))
    }

    private var selectedCodingCLI: CodingCLI {
        appEnv.toolStatus.resolvedCodingCLI(storedValue: effectiveCodingCLIStoredValue)
    }

    private var effectiveCodingCLIStoredValue: String {
        effectiveCodingCLIRaw(workstream: workstreamCodingCLI, global: codingCLIRaw)
    }

    private var selectedCodingCLIPath: String? {
        appEnv.toolStatus.path(for: selectedCodingCLI)
    }

    private var terminalBrowserPath: String? {
        appEnv.toolStatus.terminalBrowser.path
    }

    private var supportsLivePermissionControl: Bool {
        selectedCodingCLI.capabilities.supportsLivePermissionControl
    }

    private var agentID: UUID {
        workstreamID
    }

    private var quickActionRunner: QuickActionRunner {
        surfaceCache.quickActionRunner(for: workstreamID)
    }

    /// Surface IDs that should be rendering for the active tab.
    private var visibleSurfaceIDs: Set<UUID>? {
        if activeTab == .info || splitTab == .info { return nil }

        var ids: Set<UUID> = []
        let tabsToCheck = splitTab == nil ? [activeTab] : [activeTab, splitTab!]

        for tab in tabsToCheck {
            switch tab {
            case .agent:
                ids.insert(agentID)
            case let .terminal(id): ids.insert(id)
            case let .agentBrowser(id): ids.insert(id)
            case .info, .browser: break
            }
        }
        return ids
    }

    private var sessionMode: TerminalSessionMode {
        TerminalSessionMode.resolve(
            tmuxModeEnabled: tmuxMode,
            isDetectingTools: appEnv.isDetecting,
            tmuxInstalled: appEnv.toolStatus.tmux.isInstalled
        )
    }

    private var useTmux: Bool {
        sessionMode == .tmux
    }

    private var workstreamPort: Int {
        PortAllocator.port(for: workingDirectory)
    }

    private var portSubtitle: String {
        let label = appEnv.taskDescription(for: workingDirectory) ?? projectName
        if let port = portDetector.selectedPort {
            return "\(label) · localhost:\(port) · \u{2318}B for browser"
        }
        return label
    }

    private var browserDefaultURL: String {
        let port = portDetector.selectedPort ?? workstreamPort
        return "http://localhost:\(port)/"
    }

    private var branchPR: GitHubPR? {
        guard let branch = appEnv.branchName(for: workingDirectory) else { return nil }
        return appEnv.githubPR(for: projectDirectory, branch: branch)
    }

    /// Branch-derived display name for the agent session (prefix stripped),
    /// so renaming the branch renames the session in the CLI's resume picker.
    private var agentSessionName: String? {
        guard let branch = appEnv.branchName(for: workingDirectory) else { return nil }
        return branch.split(separator: "/").last.map(String.init) ?? branch
    }

    private func buildAgentCommand() -> String? {
        guard let cliPath = selectedCodingCLIPath else { return nil }

        if selectedCodingCLI == .agy {
            AgentHooks.ensureAgyWorkspaceTrusted(workingDirectory: workingDirectory)
        }

        var hookInvocation: AgentHookInvocation?
        if let helperPath = AgentHooks.bundledHelperPath {
            do {
                hookInvocation = try AgentHooks.hookInvocation(
                    for: selectedCodingCLI,
                    workstreamID: workstreamID,
                    helperPath: helperPath,
                    workingDirectory: workingDirectory,
                    cliVersion: appEnv.toolStatus.version(for: selectedCodingCLI)
                )
            } catch {
                // Falling back to no hooks is acceptable; indicator stays unknown.
                hookInvocation = nil
            }
        }

        let command = buildAgentLaunchCommand(
            cliPath: cliPath,
            hookInvocation: hookInvocation,
            initialPrompt: initialAgentPrompt
        )

        if UserDefaults.standard.bool(forKey: "dockyard.detailedLogging") {
            let loggedCommand: AgentLaunchCommand
            if let initialAgentPrompt, !initialAgentPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                loggedCommand = buildAgentLaunchCommand(
                    cliPath: cliPath,
                    hookInvocation: hookInvocation,
                    initialPrompt: "[REDACTED]"
                )
            } else {
                loggedCommand = command
            }

            LaunchLogger.log(LaunchLogEntry(
                workstreamID: workstreamID,
                event: "agent-start",
                finalCommand: loggedCommand.finalCommand,
                intermediateCommands: loggedCommand.intermediateCommands,
                environmentVariables: agentEnvironmentVars,
                workingDirectory: workingDirectory,
                toolPaths: LaunchLogEntry.ToolPaths(
                    agentCLI: selectedCodingCLI.rawValue,
                    claude: appEnv.toolStatus.claude.path,
                    codex: appEnv.toolStatus.codex.path,
                    agy: appEnv.toolStatus.agy.path,
                    tmux: appEnv.toolStatus.tmux.path,
                    ffRun: RunLauncher.executableURL()?.path
                ),
                settings: LaunchLogEntry.Settings(
                    tmuxMode: tmuxMode,
                    bypassPermissions: bypassPermissions,
                    agentTeams: agentTeams,
                    autoRenameBranch: autoRenameBranch,
                    allowOutsideWorktree: allowOutsideWorktree
                ),
                shell: CommandBuilder.userShell
            ))
        }

        return command.finalCommand
    }

    private func buildAgentLaunchCommand(
        cliPath: String,
        hookInvocation: AgentHookInvocation?,
        initialPrompt: String?
    ) -> AgentLaunchCommand {
        CodingCLICommandBuilder.buildAgentCommand(
            cli: selectedCodingCLI,
            cliPath: cliPath,
            workingDirectory: workingDirectory,
            projectName: projectName,
            workstreamName: workstreamName,
            sessionName: agentSessionName,
            workstreamID: workstreamID,
            tmuxPath: appEnv.toolStatus.tmux.path,
            useTmux: tmuxMode,
            bypassPermissions: bypassPermissions,
            allowOutsideWorktree: allowOutsideWorktree,
            autoRenameBranch: autoRenameBranch,
            envVars: agentEnvironmentVars,
            supportsSessionName: appEnv.toolStatus.supportsSessionName(for: selectedCodingCLI),
            hookInvocation: hookInvocation,
            terminalBrowserPath: terminalBrowserPath,
            initialPrompt: initialPrompt,
            model: agentModel
        )
    }

    private func rebuildAgentCommand() {
        cachedAgentCommand = buildAgentCommand()
    }

    private var fixedTabs: [WorkspaceTab] {
        tabs.filter { !$0.isCloseable }
    }

    private var closeableTabs: [WorkspaceTab] {
        tabs.filter(\.isCloseable)
    }

    private var tabBar: some View {
        HStack(spacing: 8) {
            // Fixed tabs (Agent)
            ForEach(fixedTabs, id: \.self) { tab in
                tabButton(for: tab)
                    .tourAnchor(tab == .info ? .infoTab : .agentTab)
            }

            // Scrollable closeable tabs (terminals, browsers)
            if !closeableTabs.isEmpty {
                ScrollableTabStrip(
                    tabs: closeableTabs,
                    activeTab: activeTab,
                    tabButton: { tab in tabButton(for: tab) }
                )
                .layoutPriority(-1)
            }

            // Quick actions to add tabs
            HStack(spacing: 2) {
                TabBarActionButton(icon: "terminal", shortcut: "\u{2318}T", tooltip: "New Terminal (\u{2318}T)", action: addTerminal)
                    .shortcutHint(ShortcutHint(command: "T", commandShift: "T"))
                TabBarActionButton(icon: "globe", shortcut: "\u{2318}B", tooltip: "New Browser (\u{2318}B)", action: addBrowser)
                    .shortcutHint(ShortcutHint(command: "B", commandShift: "B"))
                TabBarActionButton(
                    icon: "globe.badge.chevron.backward",
                    shortcut: "",
                    tooltip: "New Agent Browser",
                    action: addAgentBrowser
                )
                TabBarActionButton(icon: "doc.text", shortcut: "\u{2318}O", tooltip: "New Editor (\u{2318}O)", action: openEditor)
                    .shortcutHint(ShortcutHint(command: "O"))
            }
            .fixedSize()

            Spacer()

            // Center: Workstream Lifecycle Status Pill
            WorkstreamLifecyclePill(
                branchPR: branchPR,
                worktreeState: appEnv.worktreeState(for: workingDirectory),
                agentState: agentStateStore.agentState(for: workstreamID),
                codingCLI: selectedCodingCLI,
                isRunningSetup: setupRunner.state == .running,
                activeAgentAction: activeAgentAction,
                runningQuickAction: quickActionRunner.runningAction,
                isAgentReady: surfaceCache.hasSurface(for: agentID),
                directory: projectDirectory,
                onOpenPR: {
                    if let pr = branchPR, let url = URL(string: pr.url) {
                        NSWorkspace.shared.open(url)
                    }
                },
                onAddressFindings: {
                    handleAgentAction(.addressReviewFindings)
                },
                onFocusAgent: {
                    activeTab = .agent
                }
            )

            Spacer()

            // Right: Dev Server + GitHub Action Menu + Workstream Info
            HStack(spacing: 8) {
                if let port = portDetector.selectedPort {
                    Button(action: addBrowser) {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(DesignColor.statusSuccess)
                                .frame(width: 6, height: 6)
                            Text(verbatim: ":\(port)")
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(DesignColor.statusSuccess.opacity(0.12))
                        .foregroundStyle(DesignColor.statusSuccess)
                        .clipShape(RoundedRectangle(cornerRadius: DesignRadius.sm, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .help(String(format: NSLocalizedString("Open localhost:%d in browser (⌘B)", comment: ""), port))
                }

                GitHubActionMenu(
                    runner: quickActionRunner,
                    ghPath: appEnv.toolStatus.gh.path,
                    workingDirectory: workingDirectory,
                    branchName: appEnv.branchName(for: workingDirectory),
                    worktreeState: appEnv.worktreeState(for: workingDirectory),
                    hasGitHubRemote: appEnv.hasGitHubRemote(projectDirectory),
                    branchPR: branchPR,
                    delegatedAction: activeAgentAction,
                    agentState: currentAgentState,
                    isAgentReady: surfaceCache.hasSurface(for: agentID),
                    onSendToAgent: { action in
                        handleAgentAction(action)
                    }
                )

                Button {
                    showWorkstreamInfo.toggle()
                } label: {
                    Image(systemName: "info.circle")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .padding(4)
                .contentShape(Rectangle())
                .help(NSLocalizedString("Workstream Info (⌘I)", comment: ""))
            }
            .fixedSize()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(.bar)
        .tourAnchor(.workspaceTabBar)
    }

    @ViewBuilder
    private func tabButton(for tab: WorkspaceTab) -> some View {
        let shortcut = tabShortcut(tab) ?? closeableTabShortcut(tab)
        let subagents = tab == .agent ? agentStateStore.activeSubagents(
            for: workstreamID, cli: selectedCodingCLI, version: appEnv.toolStatus.version(for: selectedCodingCLI)
        ) : []
        let button = WorkspaceTabButton(
            tab: tab,
            label: tabLabel(tab),
            icon: tabIcon(tab),
            codingCLI: tab == .agent ? selectedCodingCLI : nil,
            shortcut: shortcut,
            isActive: activeTab == tab,
            isUnread: unreadTabs.contains(tab),
            isChromeActive: tab == .agent && agentStateStore.isChromeActive(for: workstreamID),
            subagents: subagents,
            onSelect: { activeTab = tab },
            onClose: tab.isCloseable ? { closeTab(tab) } : nil
        )
        .shortcutHint(shortcutHint(for: tab))

        if tab.isCloseable {
            button
                .onDrag {
                    draggedCustomTab = tab
                    return NSItemProvider(object: NSString(string: tabDragIdentifier(tab)))
                }
                .onDrop(of: [.text], delegate: WorkspaceTabDropDelegate {
                    moveCustomTab(to: tab)
                })
        } else {
            button
        }
    }

    private var workstreamInfoView: some View {
        WorkstreamInfoView(
            workstreamID: workstreamID,
            workstreamName: workstreamName,
            workingDirectory: workingDirectory,
            projectName: projectName,
            projectDirectory: projectDirectory,
            scriptConfig: scriptConfig,
            useTmux: useTmux,
            environmentVars: terminalEnvVars,
            workstreamCodingCLI: $workstreamCodingCLI,
            bypassPermissions: $bypassPermissions,
            runStoppedManually: $runStoppedManually,
            runStarted: $runStarted,
            sessionMode: sessionMode,
            setupRunner: setupRunner,
            livePermissionControlAvailable: supportsLivePermissionControl,
            livePermissionHint: livePermissionHint,
            onRunSetupInTerminal: { runSetupInNewTerminal() },
            onConfigGenerated: {
                scriptConfig = ScriptConfig.load(from: workingDirectory, fallbackDirectory: projectDirectory)
                NotificationCenter.default.post(name: .configGenerated, object: nil)
            },
            onChangeLivePermissions: {
                openLivePermissionControl()
            }
        )
    }

    @ViewBuilder
    private func paneContent(for tab: WorkspaceTab) -> some View {
        switch tab {
        case .info:
            workstreamInfoView
        case .agent:
            if sessionMode == .waitingForTools || appEnv.isDetecting {
                terminalLoadingView(message: "Checking terminal tools...")
            } else if selectedCodingCLIPath == nil, surfaceCache.existingAgentView(for: agentID) != nil {
                // A live session is usable even if an update moved the provider binary.
                GeometryReader { geo in
                    TerminalSurfaceHost(size: geo.size, focus: .onAttach) {
                        surfaceCache.existingAgentView(for: agentID)
                    }
                }
            } else if selectedCodingCLIPath == nil {
                VStack(spacing: 16) {
                    Image(systemName: "sparkle")
                        .font(.system(size: 40))
                        .foregroundStyle(.tertiary)
                    Text(selectedCodingCLI.missingTitle)
                        .font(.title3)
                        .foregroundStyle(.secondary)
                    Text(selectedCodingCLI.missingDescription)
                        .foregroundStyle(.tertiary)
                    Link(selectedCodingCLI.installLabel, destination: selectedCodingCLI.installURL)
                        .buttonStyle(.bordered)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let agentCommand = cachedAgentCommand {
                SingleTerminalView(
                    surfaceID: agentID,
                    workstreamID: workstreamID,
                    workingDirectory: workingDirectory,
                    command: agentCommand,
                    consumesInitialPrompt: initialAgentPrompt != nil,
                    isTmuxAgent: useTmux,
                    isFocused: true,
                    environmentVars: agentEnvironmentVars
                )
            } else {
                terminalLoadingView(message: "Preparing Coding Agent...")
            }
        case let .terminal(id):
            SingleTerminalView(
                surfaceID: id,
                workstreamID: workstreamID,
                workingDirectory: workingDirectory,
                command: terminalEditorCommands[id].map { terminalEditorLaunchCommand($0) },
                isFocused: true,
                environmentVars: terminalEnvVars
            )
        case let .browser(id):
            BrowserView(
                defaultURL: browserDefaultURL,
                initialURL: browserURLs[id],
                tabID: id,
                workstreamID: workstreamID,
                webView: surfaceCache.webView(for: id)
            )
            .id(id)
        case let .agentBrowser(id):
            if appEnv.isDetecting {
                terminalLoadingView(message: "Checking Terminal Browser...")
            } else if let terminalBrowserPath {
                SingleTerminalView(
                    surfaceID: id,
                    workstreamID: workstreamID,
                    workingDirectory: workingDirectory,
                    command: terminalBrowserLaunchCommand(path: terminalBrowserPath, url: browserDefaultURL),
                    isFocused: true,
                    environmentVars: terminalBrowserEnvironment(surfaceID: id, base: terminalEnvVars)
                )
                .safeAreaInset(edge: .top, spacing: 0) {
                    AgentBrowserOwnerLabel(workstreamID: workstreamID)
                }
            } else {
                VStack(spacing: 16) {
                    Image(systemName: "globe.badge.chevron.backward")
                        .font(.system(size: 40))
                        .foregroundStyle(.tertiary)
                    Text("Terminal Browser not found")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                    Text("Install Terminal Browser to give the Coding Agent a controllable browser.")
                        .foregroundStyle(.tertiary)
                    Link("Install Terminal Browser", destination: URL(string: "https://terminal-browser.com/")!)
                        .buttonStyle(.bordered)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var currentAgentState: AgentState? {
        agentStateStore.agentState(for: workstreamID)
    }

    private func handleAgentStateChange(_ state: AgentState?) {
        guard activeAgentAction != nil else { return }
        if state == .working {
            observedAgentTurn = true
        } else if state == .idle || state == nil, observedAgentTurn {
            activeAgentAction = nil
            activeActionInvocationID = nil
            observedAgentTurn = false
        }
    }

    private func withOverlayAndSheets<Content: View>(_ content: Content) -> some View {
        content
            .overlay(alignment: .bottomTrailing) {
                if showScriptApprovalNotice {
                    ScriptApprovalNotice(
                        source: scriptConfig.source,
                        onReview: {
                            dismissScriptApprovalNotice()
                            showScriptApproval = true
                        },
                        onSuppress: {
                            ScriptTrustStore.suppressReminder(projectDirectory: projectDirectory)
                            dismissScriptApprovalNotice()
                        },
                        onDismiss: { dismissScriptApprovalNotice() }
                    )
                    .preference(key: ScriptApprovalNoticeVisibleKey.self, value: true)
                    .padding(16)
                    .transition(reduceMotion ? .identity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(reduceMotion ? nil : DesignMotion.interaction, value: showScriptApprovalNotice)
            .sheet(isPresented: $showScriptApproval) {
                ScriptApprovalSheet(
                    source: scriptConfig.source,
                    setup: scriptConfig.setup,
                    run: scriptConfig.run,
                    teardown: scriptConfig.teardown,
                    onApprove: {
                        ScriptTrustStore.trust(projectDirectory: projectDirectory, config: scriptConfig)
                        showScriptApproval = false
                        startSetupIfNeeded()
                    },
                    onDecline: { showScriptApproval = false }
                )
            }
    }

    private func withStateListeners<Content: View>(_ content: Content) -> some View {
        content
            .onAppear { updateAgentNotificationVisibility() }
            .onDisappear {
                AgentAttentionNotifier.shared.setAgentVisible(false, for: workstreamID)
                AgentAttentionNotifier.shared.clearVisibleMainWindowSurfaces(ownerID: workstreamID)
            }
            .onChange(of: isActive) { updateAgentNotificationVisibility() }
            .onChange(of: activeTab) { updateAgentNotificationVisibility() }
            .onChange(of: currentAgentState) { _, state in
                handleAgentStateChange(state)
            }
            .onChange(of: tmuxMode) { rebuildAgentCommand() }
            .onChange(of: bypassPermissions) { rebuildAgentCommand() }
            .onChange(of: autoRenameBranch) { rebuildAgentCommand() }
            .onChange(of: allowOutsideWorktree) { rebuildAgentCommand() }
            .onChange(of: workstreamName) { rebuildAgentCommand() }
            .onChange(of: agentSessionName) { rebuildAgentCommand() }
            .onChange(of: initialAgentPrompt) { rebuildAgentCommand() }
            .onChange(of: agentModel) { rebuildAgentCommand() }
            .onChange(of: effectiveCodingCLIStoredValue) {
                livePermissionHint = nil
                CodexSession.terminateOwnedProcesses(for: workstreamID, beforeTermination: {
                    if let tmuxPath = appEnv.toolStatus.tmux.path {
                        TmuxSession.killSession(tmuxPath: tmuxPath, sessionName: TmuxSession.codexSessionName(workstreamID: workstreamID))
                        TmuxSession.killSession(tmuxPath: tmuxPath, sessionName: TmuxSession.agySessionName(workstreamID: workstreamID))
                    }
                })
                surfaceCache.removeSurface(for: agentID)
                surfaceCache.respawnableIDs.insert(agentID)
                rebuildAgentCommand()
                preloadSurfaces()
            }
            .onChange(of: appEnv.isDetecting) {
                rebuildAgentCommand()
                startSetupIfNeeded()
                if isActive { preloadSurfaces() }
            }
    }

    private func withNotificationListeners<Content: View>(_ content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: .toggleInfo)) { _ in
                guard isActive else { return }
                showWorkstreamInfo.toggle()
            }
            .onReceive(NotificationCenter.default.publisher(for: .focusAgent)) { _ in
                guard isActive else { return }
                activeTab = .agent
            }
            .onReceive(NotificationCenter.default.publisher(for: .rerunScript)) { _ in
                guard isActive else { return }
                showWorkstreamInfo = true
            }
            .onReceive(NotificationCenter.default.publisher(for: .toggleTerminal)) { _ in
                guard isActive else { return }
                guard !GlobalTerminalWindowController.shared.isPanelKeyWindow else { return }
                addTerminal()
            }
            .onReceive(NotificationCenter.default.publisher(for: .toggleBrowser)) { _ in
                guard isActive else { return }
                addBrowser()
            }
            .onReceive(NotificationCenter.default.publisher(for: .toggleEditor)) { _ in
                guard isActive else { return }
                openEditor()
            }
            .onReceive(NotificationCenter.default.publisher(for: .closeTerminal)) { _ in
                guard isActive else { return }
                guard !GlobalTerminalWindowController.shared.isPanelKeyWindow else { return }
                if activeTab.isCloseable { closeTab(activeTab) }
            }
            .onReceive(NotificationCenter.default.publisher(for: .splitAgent)) { _ in toggleSplit(for: .agent) }
            .onReceive(NotificationCenter.default.publisher(for: .splitTerminal)) { _ in toggleSplit(for: .terminal) }
            .onReceive(NotificationCenter.default.publisher(for: .splitBrowser)) { _ in toggleSplit(for: .browser) }
            .onReceive(NotificationCenter.default.publisher(for: .toggleSplitOrientation)) { _ in
                guard isActive else { return }
                splitOrientation = (splitOrientation == "vertical") ? "horizontal" : "vertical"
            }
    }

    private var mainContent: some View {
        withNotificationListeners(
            withStateListeners(
                withOverlayAndSheets(mainLayout)
            )
        )
    }

    private func updateAgentNotificationVisibility() {
        AgentAttentionNotifier.shared.setAgentVisible(
            isActive && (activeTab == .agent || splitTab == .agent),
            for: workstreamID
        )
        if isActive {
            AgentAttentionNotifier.shared.setVisibleMainWindowSurfaces(visibleSurfaceIDs ?? [], ownerID: workstreamID)
        } else {
            AgentAttentionNotifier.shared.clearVisibleMainWindowSurfaces(ownerID: workstreamID)
        }
    }

    private var mainLayout: some View {
        VStack(spacing: 0) {
            tabBar
            Divider()
            splitPane
            if quickActionDebug {
                Divider()
                QuickActionDebugView(runner: quickActionRunner)
            }
        }
        .task(id: workstreamID) {
            try? await Task.sleep(nanoseconds: 50_000_000)
            guard !Task.isCancelled else { return }
            let branch = await Task.detached {
                GitOperations.defaultBranch(at: projectDirectory)
            }.value
            guard !Task.isCancelled else { return }
            await MainActor.run {
                startWorkspace(defaultBranch: branch)
            }
        }
        .onAppear {
            appEnv.refreshWorktreeState(for: workingDirectory, projectDirectory: projectDirectory)
            cachedAgentCommand = buildAgentCommand()
            scriptConfig = ScriptConfig.load(from: workingDirectory, fallbackDirectory: projectDirectory)
            surfaceCache.respawnableIDs.insert(agentID)
            if let snapshot = surfaceCache.restoreTabSnapshot(for: workstreamID) {
                applyTabSnapshot(snapshot)
            }
            splitTab = surfaceCache.splitTabs[workstreamID]
            let alertedIDs = AgentAttentionNotifier.shared.unreadTerminalSurfaceIDs
            for tab in tabs {
                switch tab {
                case let .terminal(id), let .agentBrowser(id):
                    if alertedIDs.contains(id), tab != activeTab, tab != splitTab {
                        unreadTabs.insert(tab)
                    }
                case .info, .agent, .browser:
                    break
                }
            }
            while let pendingURL = LinkOpener.consumePendingURL(for: workstreamID) {
                addBrowser(url: pendingURL.absoluteString)
            }
        }
        .onChange(of: splitTab) { _, newValue in
            surfaceCache.splitTabs[workstreamID] = newValue
            if let newValue {
                unreadTabs.remove(newValue)
            }
            updateAgentNotificationVisibility()
            guard isActive else { return }
            surfaceCache.updateOcclusion(visibleSurfaceIDs: visibleSurfaceIDs)
        }
        .onDisappear {
            scriptApprovalNoticeTask?.cancel()
            guard workspaceStarted else { return }
            saveTabSnapshot()
        }
        .onChange(of: activeTab) {
            guard isActive else { return }
            unreadTabs.remove(activeTab)
            surfaceCache.updateOcclusion(visibleSurfaceIDs: visibleSurfaceIDs)
            saveTabSnapshot()
            appEnv.refreshWorktreeState(for: workingDirectory, projectDirectory: projectDirectory)
        }
        .onReceive(NotificationCenter.default.publisher(for: .terminalSurfaceAlerted)) { notification in
            guard let wsID = notification.object as? UUID, wsID == workstreamID,
                  let surfaceID = notification.userInfo?["surfaceID"] as? UUID
            else { return }
            if let tab = surfaceCache.terminalTab(for: surfaceID, in: workstreamID)?.tab,
               tab != activeTab, tab != splitTab
            {
                unreadTabs.insert(tab)
            }
        }
        .onChange(of: isActive ? surfaceCache.requestedRunConsole[workstreamID] : nil, initial: true) { _, surfaceID in
            if surfaceID != nil { showWorkstreamInfo = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: .terminalActivity)) { notification in
            guard let wsID = notification.object as? UUID, wsID == workstreamID else { return }
            if let surfaceID = notification.userInfo?["surfaceID"] as? UUID {
                let tab: WorkspaceTab
                if surfaceID == agentID {
                    tab = .agent
                } else if tabs.contains(.agentBrowser(surfaceID)) {
                    tab = .agentBrowser(surfaceID)
                } else {
                    tab = .terminal(surfaceID)
                }
                if tab != activeTab {
                    unreadTabs.insert(tab)
                }
            }
            guard isActive else { return }
            appEnv.refreshWorktreeState(for: workingDirectory, projectDirectory: projectDirectory)
        }
    }

    var body: some View {
        mainContent
            .sheet(isPresented: $showWorkstreamInfo) {
                VStack(spacing: 0) {
                    HStack {
                        Text(NSLocalizedString("Workstream Info", comment: ""))
                            .font(.headline)
                        Spacer()
                        Button(NSLocalizedString("Done", comment: "")) {
                            showWorkstreamInfo = false
                        }
                        .keyboardShortcut(.defaultAction)
                    }
                    .padding()
                    Divider()
                    workstreamInfoView
                }
                .frame(minWidth: 540, idealWidth: 620, minHeight: 460, idealHeight: 580)
            }
            .onReceive(NotificationCenter.default.publisher(for: .switchByNumber)) { notification in
                guard isActive else { return }
                guard let n = notification.object as? Int, n >= 1 else { return }
                // Cmd+1-9 maps to all tabs in display order
                guard n <= tabs.count else { return }
                activeTab = tabs[n - 1]
            }
            .onReceive(NotificationCenter.default.publisher(for: .nextTab)) { _ in
                guard isActive else { return }
                guard !GlobalTerminalWindowController.shared.isPanelKeyWindow else { return }
                guard let currentIndex = tabs.firstIndex(of: activeTab) else { return }
                activeTab = tabs[(currentIndex + 1) % tabs.count]
            }
            .onReceive(NotificationCenter.default.publisher(for: .prevTab)) { _ in
                guard isActive else { return }
                guard !GlobalTerminalWindowController.shared.isPanelKeyWindow else { return }
                guard let currentIndex = tabs.firstIndex(of: activeTab) else { return }
                activeTab = tabs[(currentIndex - 1 + tabs.count) % tabs.count]
            }
            .onReceive(NotificationCenter.default.publisher(for: .terminalTabExited)) { notification in
                guard let surfaceID = notification.object as? UUID else { return }
                if let tab = tabs.first(where: {
                    if case let .terminal(id) = $0 { return id == surfaceID }
                    if case let .agentBrowser(id) = $0 { return id == surfaceID }
                    return false
                }) {
                    closeTab(tab)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .browserTitleChanged)) { notification in
                guard let tabID = notification.object as? UUID,
                      tabs.contains(.browser(tabID))
                else { return }
                let newTitle = notification.userInfo?["title"] as? String
                if browserTitles[tabID] != newTitle {
                    browserTitles[tabID] = newTitle
                    syncTabSnapshotInMemory()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .terminalTitleChanged)) { notification in
                let surfaceID = (notification.userInfo?["surfaceID"] as? UUID) ?? (notification.object as? UUID)
                guard let surfaceID,
                      tabs.contains(.terminal(surfaceID)) || tabs.contains(.agentBrowser(surfaceID))
                else { return }
                let newTitle = notification.userInfo?["title"] as? String
                if terminalTitles[surfaceID] != newTitle {
                    terminalTitles[surfaceID] = newTitle
                    syncTabSnapshotInMemory()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .agentBrowserAdded)) { notification in
                guard notification.object as? UUID == workstreamID,
                      let id = notification.userInfo?["surfaceID"] as? UUID,
                      !tabs.contains(.agentBrowser(id)) else { return }
                tabs.append(.agentBrowser(id))
            }
            .onReceive(NotificationCenter.default.publisher(for: .selectWorkspaceTab)) { notification in
                guard let targetWorkstreamID = notification.object as? UUID,
                      targetWorkstreamID == workstreamID,
                      let tab = notification.userInfo?["tab"] as? WorkspaceTab,
                      tabs.contains(tab)
                else { return }
                activeTab = tab
                surfaceCache.clearPendingActiveTab(for: workstreamID)
            }
            .onReceive(NotificationCenter.default.publisher(for: .openInAppBrowser)) { notification in
                let targetWorkstreamID = notification.object as? UUID
                if let targetWorkstreamID {
                    guard targetWorkstreamID == workstreamID else { return }
                } else {
                    guard isActive else { return }
                }
                guard let url = notification.userInfo?["url"] as? URL else { return }
                _ = LinkOpener.consumePendingURL(for: workstreamID)
                addBrowser(url: url.absoluteString)
            }
            .onReceive(NotificationCenter.default.publisher(for: .browserURLChanged)) { notification in
                guard let tabID = notification.object as? UUID,
                      let url = notification.userInfo?["url"] as? String else { return }
                browserURLs[tabID] = url
                saveTabSnapshot()
            }
            .onReceive(NotificationCenter.default.publisher(for: .openExternalBrowser)) { _ in
                guard isActive else { return }
                var targetURL: URL?
                if case let .browser(id) = activeTab {
                    targetURL = surfaceCache.webView(for: id).url ?? URL(string: browserURLs[id] ?? "")
                }
                guard let url = targetURL ?? URL(string: browserDefaultURL) else { return }
                LinkOpener.openExternal(url: url)
            }
            .toolbar {
                if isActive {
                    ToolbarItemGroup(placement: .primaryAction) {
                        if let githubURL = appEnv.githubURL(for: projectDirectory, branch: appEnv.branchName(for: workingDirectory)) {
                            Button {
                                NSWorkspace.shared.open(githubURL)
                            } label: {
                                Label(NSLocalizedString("GitHub", comment: ""), image: "github")
                                    .labelStyle(.iconOnly)
                            }
                            .help("Open on GitHub")
                        }
                    }
                }
            }
            .onChange(of: isActive) { _, active in
                if active {
                    surfaceCache.updateOcclusion(visibleSurfaceIDs: visibleSurfaceIDs)
                } else {
                    saveTabSnapshot()
                }
            }
    }

    // MARK: - Tab management

    /// Number of closeable tabs beyond which labels are hidden to save space.
    private static let compactTabThreshold = 3

    private var useCompactTabs: Bool {
        tabs.filter(\.isCloseable).count > Self.compactTabThreshold
    }

    private func tabLabel(_ tab: WorkspaceTab) -> String? {
        switch tab {
        case .info: return NSLocalizedString("Info", comment: "")
        case .agent: return NSLocalizedString("Agent", comment: "")
        case let .terminal(id):
            if terminalEditorCommands[id] != nil {
                return NSLocalizedString("Editor", comment: "")
            }
            return nil
        case let .browser(id):
            guard !useCompactTabs else { return nil }
            guard let title = browserTitles[id], !title.isEmpty else { return nil }
            return title.count > 20 ? String(title.prefix(20)) + "..." : title
        case .agentBrowser:
            return NSLocalizedString("Agent Browser", comment: "")
        }
    }

    private func tabIcon(_ tab: WorkspaceTab) -> String {
        switch tab {
        case .info: return "info.circle"
        case .agent: return "sparkle"
        case let .terminal(id): return terminalEditorCommands[id] != nil ? "doc.text" : "terminal"
        case .browser: return "globe"
        case .agentBrowser: return "globe.badge.chevron.backward"
        }
    }

    private func closeableTabShortcut(_ tab: WorkspaceTab) -> String? {
        guard tab.isCloseable,
              let idx = tabs.firstIndex(of: tab),
              idx < 9 else { return nil }
        return "\(idx + 1)"
    }

    private func shortcutHint(for tab: WorkspaceTab) -> ShortcutHint {
        guard let index = tabs.firstIndex(of: tab), index < 9 else {
            return ShortcutHint()
        }
        return ShortcutHint(
            command: "\(index + 1)",
            commandOption: tab == .agent ? "↩" : nil
        )
    }

    private func tabShortcut(_ tab: WorkspaceTab) -> String? {
        switch tab {
        case .agent: return "\u{21A9}"
        default: return nil
        }
    }

    private func tabDragIdentifier(_ tab: WorkspaceTab) -> String {
        switch tab {
        case let .terminal(id), let .browser(id), let .agentBrowser(id):
            return id.uuidString
        case .info:
            return "info"
        case .agent:
            return "agent"
        }
    }

    private enum SplitTargetType {
        case agent, terminal, browser
    }

    private func toggleSplit(for tabType: SplitTargetType) {
        var target: WorkspaceTab?
        switch tabType {
        case .agent:
            target = .agent
        case .terminal:
            if let lastTerminal = tabs.last(where: { if case .terminal = $0 { return true }; return false }) {
                target = lastTerminal
            } else {
                terminalCount += 1
                let id = derivedUUID(from: workstreamID, salt: "terminal-\(terminalCount)")
                target = .terminal(id)
                tabs.append(target!)
                saveTabSnapshot()
            }
        case .browser:
            if let lastBrowser = tabs.last(where: { if case .browser = $0 { return true }; return false }) {
                target = lastBrowser
            } else {
                browserCount += 1
                let id = derivedUUID(from: workstreamID, salt: "browser-\(browserCount)")
                target = .browser(id)
                tabs.append(target!)
                saveTabSnapshot()
            }
        }

        guard let target else { return }

        if splitTab == target {
            splitTab = nil
        } else if activeTab == target {
            if let split = splitTab {
                activeTab = split
                splitTab = nil
            }
        } else {
            splitTab = target
        }
    }

    @ViewBuilder
    private var splitPane: some View {
        if splitOrientation == "vertical", splitTab != nil {
            VStack(spacing: 0) {
                paneContent(for: activeTab)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if let splitTab {
                    Divider()
                    paneContent(for: splitTab)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        } else {
            HStack(spacing: 0) {
                paneContent(for: activeTab)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if let splitTab {
                    Divider()
                    paneContent(for: splitTab)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
    }

    private func handleAgentAction(_ action: QuickAction) {
        guard activeAgentAction == nil else { return }
        guard currentAgentState != .working else { return }
        guard let prompt = action.prompt else { return }
        activeTab = .agent
        guard surfaceCache.sendText(to: agentID, text: prompt + "\r") else { return }

        let invocationID = UUID()
        activeActionInvocationID = invocationID
        activeAgentAction = action
        observedAgentTurn = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 15.0) {
            if activeActionInvocationID == invocationID, !observedAgentTurn {
                activeAgentAction = nil
                activeActionInvocationID = nil
            }
        }
    }

    private func handleAddressReviewFindings() {
        handleAgentAction(.addressReviewFindings)
    }

    private func addTerminal() {
        terminalCount += 1
        let id = derivedUUID(from: workstreamID, salt: "terminal-\(terminalCount)")
        let tab = WorkspaceTab.terminal(id)
        tabs.append(tab)
        activeTab = tab
        saveTabSnapshot()
    }

    private func addBrowser() {
        addBrowser(url: nil)
    }

    private func addBrowser(url: String?) {
        browserCount += 1
        let id = derivedUUID(from: workstreamID, salt: "browser-\(browserCount)")
        if let url {
            browserURLs[id] = url
        }
        let tab = WorkspaceTab.browser(id)
        tabs.append(tab)
        activeTab = tab
        saveTabSnapshot()
    }

    private func addAgentBrowser() {
        browserCount += 1
        let id = derivedUUID(from: workstreamID, salt: "agent-browser-\(browserCount)")
        let tab = WorkspaceTab.agentBrowser(id)
        tabs.append(tab)
        activeTab = tab
        saveTabSnapshot()
    }

    private func openEditor() {
        terminalCount += 1
        let id = derivedUUID(from: workstreamID, salt: "terminal-\(terminalCount)")
        terminalEditorCommands[id] = resolvedTerminalEditorCommand(terminalEditorCommand)
        let tab = WorkspaceTab.terminal(id)
        tabs.append(tab)
        activeTab = tab
        saveTabSnapshot()
    }

    private func closeTab(_ tab: WorkspaceTab) {
        guard let index = tabs.firstIndex(of: tab) else { return }
        tabs.remove(at: index)
        // Clean up cached views
        switch tab {
        case let .terminal(id):
            terminalEditorCommands.removeValue(forKey: id)
            surfaceCache.removeSurface(for: id)
        case let .agentBrowser(id):
            surfaceCache.removeSurface(for: id)
        case let .browser(id):
            browserURLs.removeValue(forKey: id)
            browserTitles.removeValue(forKey: id)
            surfaceCache.removeWebView(for: id)
        default:
            break
        }
        // Switch to previous tab or agent
        if activeTab == tab {
            let newIndex = min(index, tabs.count - 1)
            activeTab = tabs[newIndex]
        }
        saveTabSnapshot()
    }

    private func currentTabSnapshot() -> WorkspaceTabSnapshot {
        WorkspaceTabSnapshot(
            tabs: tabs,
            terminalCount: terminalCount,
            browserCount: browserCount,
            activeTab: activeTab,
            browserTitles: browserTitles,
            terminalTitles: terminalTitles,
            runStarted: runStarted,
            runStoppedManually: runStoppedManually,
            terminalEditorCommands: terminalEditorCommands,
            browserURLs: browserURLs
        )
    }

    private func applyTabSnapshot(_ snapshot: WorkspaceTabSnapshot) {
        tabs = snapshot.tabs.filter { $0 != .info }
        if tabs.isEmpty { tabs = [.agent] }
        terminalCount = snapshot.terminalCount
        browserCount = snapshot.browserCount
        activeTab = (snapshot.activeTab == .info || !tabs.contains(snapshot.activeTab)) ? .agent : snapshot.activeTab
        browserTitles = snapshot.browserTitles
        terminalTitles = snapshot.terminalTitles
        runStarted = snapshot.runStarted
        runStoppedManually = snapshot.runStoppedManually
        terminalEditorCommands = snapshot.terminalEditorCommands
        browserURLs = snapshot.browserURLs
    }

    private func saveTabSnapshot() {
        let snapshot = currentTabSnapshot()
        surfaceCache.saveTabSnapshot(for: workstreamID, snapshot: snapshot)
        WorkspaceTabSnapshotStore.save(snapshot, for: workstreamID)
    }

    private func syncTabSnapshotInMemory() {
        surfaceCache.saveTabSnapshot(for: workstreamID, snapshot: currentTabSnapshot())
    }

    private func moveCustomTab(to targetTab: WorkspaceTab) {
        guard let currentDraggedTab = draggedCustomTab else { return }
        tabs = reorderedCustomTabs(tabs, dragging: currentDraggedTab, to: targetTab)
        draggedCustomTab = nil
        saveTabSnapshot()
    }

    private func startSetupIfNeeded() {
        guard workspaceStarted else { return }
        guard !appEnv.isDetecting else { return }
        guard let setupScript = scriptConfig.setup else { return }
        guard !SetupStateStore.isCompleted(for: workstreamID) else { return }
        guard setupRunner.state == .idle else { return }
        guard ScriptTrustStore.isTrusted(projectDirectory: projectDirectory, config: scriptConfig) else {
            offerScriptApprovalNoticeIfNeeded()
            return
        }

        setupRunner.start(
            script: setupScript,
            workingDirectory: workingDirectory,
            environmentVars: terminalEnvVars
        )
    }

    private func offerScriptApprovalNoticeIfNeeded() {
        guard isActive, !didOfferScriptApproval else { return }
        didOfferScriptApproval = true
        guard !ScriptTrustStore.isReminderSuppressed(projectDirectory: projectDirectory) else { return }

        withAnimation(reduceMotion ? nil : DesignMotion.interaction) {
            showScriptApprovalNotice = true
        }
        scriptApprovalNoticeTask?.cancel()
        scriptApprovalNoticeTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(10))
            guard !Task.isCancelled else { return }
            dismissScriptApprovalNotice()
        }
    }

    private func dismissScriptApprovalNotice() {
        scriptApprovalNoticeTask?.cancel()
        scriptApprovalNoticeTask = nil
        withAnimation(reduceMotion ? nil : DesignMotion.interaction) {
            showScriptApprovalNotice = false
        }
    }

    @MainActor
    private func startWorkspace(defaultBranch: String) {
        workspaceStarted = true
        self.defaultBranch = defaultBranch
        quickActionRunner.onSuccess = { action in
            appEnv.refreshWorktreeState(for: workingDirectory, projectDirectory: projectDirectory)
            if let branch = appEnv.branchName(for: workingDirectory) {
                if action == .closePR {
                    appEnv.clearBranchPR(for: projectDirectory, branch: branch)
                }
                if action == .createPR || action == .closePR {
                    appEnv.refreshGitHubInfo(for: projectDirectory, branch: branch)
                }
            }
        }
        appEnv.refreshWorktreeState(for: workingDirectory, projectDirectory: projectDirectory)
        cachedAgentCommand = buildAgentCommand()
        surfaceCache.respawnableIDs.insert(agentID)
        surfaceCache.clearPendingActiveTab(for: workstreamID)
        startSetupIfNeeded()
        preloadSurfaces()
        syncTabSnapshotInMemory()
        surfaceCache.updateOcclusion(visibleSurfaceIDs: visibleSurfaceIDs)
    }

    /// Pre-create terminal surfaces so they start running before their tab is visible.
    private func preloadSurfaces() {
        guard sessionMode != .waitingForTools else { return }
        guard let app = TerminalApp.shared.app else { return }

        // Agent surface
        if let cmd = cachedAgentCommand {
            _ = surfaceCache.surface(
                for: agentID,
                workstreamID: workstreamID,
                app: app,
                workingDirectory: workingDirectory,
                command: cmd,
                consumesInitialPrompt: initialAgentPrompt != nil,
                isTmuxAgent: useTmux,
                environmentVars: agentEnvironmentVars
            )
        }
    }

    /// Env vars for plain terminal tabs. Clears tmux vars to prevent inheritance.
    private var terminalEnvVars: [String: String] {
        var vars = envVars
        vars["TMUX"] = ""
        vars["TMUX_PANE"] = ""
        return vars
    }

    /// Agent-only environment additions. OpenCode reads this inline config at
    /// launch, so the rename instructions do not leak into ordinary terminals.
    private var agentEnvironmentVars: [String: String] {
        var vars = envVars
        guard selectedCodingCLI == .opencode, autoRenameBranch else { return vars }

        do {
            vars["OPENCODE_CONFIG_CONTENT"] = try AgentHooks.openCodeAutoRenameConfiguration(workstreamID: workstreamID)
        } catch {
            // Starting OpenCode without this optional instruction is safer than
            // preventing the Coding Agent from starting when cache I/O fails.
        }
        return vars
    }

    private var envVars: [String: String] {
        workspaceEnvironmentVariables(
            workstreamID: workstreamID,
            projectName: projectName,
            workstreamName: workstreamName,
            projectDirectory: projectDirectory,
            workingDirectory: workingDirectory,
            port: workstreamPort,
            codingCLI: selectedCodingCLI,
            agentTeams: agentTeams,
            defaultBranch: defaultBranch,
            scriptSource: scriptConfig.source
        )
    }

    private func openLivePermissionControl() {
        activeTab = .agent
        switch selectedCodingCLI {
        case .codex:
            surfaceCache.sendText(to: agentID, text: "/permissions\r")
            livePermissionHint = nil
        case .claude:
            livePermissionHint = NSLocalizedString("Press Shift+Tab in the Agent tab to switch permission modes.", comment: "")
        case .opencode, .agy, .pi:
            livePermissionHint = NSLocalizedString("Live permission controls are not available for this Coding Agent yet.", comment: "")
        }
    }

    private func terminalLoadingView(message: String) -> some View {
        VStack(spacing: 12) {
            ProgressView()
                .controlSize(.regular)
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func runSetupInNewTerminal() {
        guard let setupScript = scriptConfig.setup, !setupScript.isEmpty else { return }
        guard ScriptTrustStore.isTrusted(projectDirectory: projectDirectory, config: scriptConfig) else {
            showScriptApproval = true
            return
        }
        guard let app = TerminalApp.shared.app else { return }
        terminalCount += 1
        let id = derivedUUID(from: workstreamID, salt: "setup-terminal-\(terminalCount)")
        let tab = WorkspaceTab.terminal(id)
        tabs.append(tab)
        activeTab = tab
        saveTabSnapshot()
        _ = surfaceCache.surface(
            for: id,
            workstreamID: workstreamID,
            app: app,
            workingDirectory: workingDirectory,
            command: scriptCommand(script: setupScript, role: "setup"),
            environmentVars: terminalEnvVars
        )
    }
}

// MARK: - Tab button

private struct WorkspaceTabButton: View {
    let tab: WorkspaceTab
    let label: String?
    let icon: String
    var codingCLI: CodingCLI? = nil
    var shortcut: String? = nil
    let isActive: Bool
    var isUnread: Bool = false
    var isChromeActive: Bool = false
    var subagents: [AgentSubagentSnapshot] = []
    let onSelect: () -> Void
    var onClose: (() -> Void)?

    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 0) {
            tabButton
            if let first = subagents.first {
                SubagentStatusButton(subagents: subagents, onSelect: onSelect)
                    .id(first.workstreamID)
            }
        }
        .background(isActive ? Color.accentColor.opacity(0.15) : (isHovering ? Color.primary.opacity(0.05) : .clear))
        .clipShape(RoundedRectangle(cornerRadius: DesignRadius.md, style: .continuous))
        .onHover { isHovering = $0 }
    }

    private var tabButton: some View {
        Button(action: onSelect) {
            HStack(spacing: 4) {
                if isUnread && !isActive {
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 6, height: 6)
                }
                if let codingCLI {
                    CodingCLIIcon(cli: codingCLI, size: 11, useBrandColor: isActive)
                        .offset(y: 0.5)
                } else {
                    Image(systemName: icon)
                        .font(.system(size: 11))
                        .offset(y: 0.5)
                }
                if isChromeActive {
                    Image(systemName: "globe")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(DesignColor.statusInfo)
                        .accessibilityLabel("Claude in Chrome is active")
                }
                if let label {
                    Text(label)
                        .font(.system(size: 12, weight: isActive ? .semibold : .regular))
                        .lineLimit(1)
                }
                if let shortcut {
                    (Text(Image(systemName: "command")) + Text(shortcut))
                        .font(.system(size: 9))
                        .tabularNumbers()
                        .foregroundStyle(.tertiary)
                }
                if let onClose, isHovering || isActive {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 14, height: 14)
                        .background(Color.primary.opacity(0.1))
                        .clipShape(Circle())
                        .onTapGesture(perform: onClose)
                        .accessibilityLabel("Close tab")
                }
            }
            .padding(.leading, DesignSpacing.md)
            .padding(.trailing, subagents.isEmpty ? DesignSpacing.md : 0)
            .padding(.vertical, DesignSpacing.xs)
            .frame(minHeight: 40)
            .foregroundStyle(isActive ? .primary : .secondary)
            .contentShape(Rectangle())
        }
        .pressable()
    }
}

extension AgentSubagentSnapshot {
    var displayName: String {
        agentType == "Subagent" ? NSLocalizedString("Subagent", comment: "Unnamed subagent") : agentType
    }

    var activityLabel: String {
        switch activity {
        case .started: NSLocalizedString("Started", comment: "Subagent start hook")
        case .invoked: NSLocalizedString("Invoked", comment: "Subagent invocation hook")
        case .working: NSLocalizedString("Working", comment: "Subagent activity hook")
        case .requestedApproval: NSLocalizedString("Requested approval", comment: "Last subagent event")
        case .requestedInput: NSLocalizedString("Requested input", comment: "Last subagent event")
        case nil: NSLocalizedString("Active", comment: "Legacy subagent snapshot")
        }
    }
}

private struct SubagentStatusButton: View {
    let subagents: [AgentSubagentSnapshot]
    let onSelect: () -> Void
    @State private var isPresented = false

    private var summary: String {
        subagents.count == 1
            ? NSLocalizedString("1 active subagent", comment: "")
            : String(format: NSLocalizedString("%d active subagents", comment: ""), subagents.count)
    }

    private var preview: String {
        let rows = subagents.prefix(4).map { "\($0.displayName) · \($0.activityLabel)" }
        return ([summary] + rows).joined(separator: "\n")
    }

    var body: some View {
        let hasRequest = subagents.contains(where: \.lastEventIsRequest)
        let tint = hasRequest ? DesignColor.statusInfo : DesignColor.statusSuccess
        Button {
            onSelect()
            isPresented.toggle()
        } label: {
            HStack(spacing: DesignSpacing.xxs) {
                Image(systemName: hasRequest ? "questionmark.bubble.fill" : "point.3.connected.trianglepath.dotted")
                Text(verbatim: String(subagents.count))
                    .tabularNumbers()
                Image(systemName: "chevron.down")
                    .font(.system(size: 7, weight: .bold))
            }
            .font(.system(size: 10, weight: .semibold))
            .padding(.horizontal, DesignSpacing.xs)
            .padding(.vertical, DesignSpacing.xxs)
            .foregroundStyle(tint)
            .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: DesignRadius.xs))
            .padding(.horizontal, DesignSpacing.xs)
            .frame(minWidth: 40, minHeight: 40)
            .contentShape(Rectangle())
        }
        .pressable()
        .help(Text(verbatim: preview))
        .accessibilityLabel("Show subagent status")
        .accessibilityValue(Text(verbatim: preview))
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            VStack(spacing: DesignSpacing.md) {
                HStack {
                    Text(verbatim: summary).font(.headline)
                    Spacer()
                    Text("Last event").foregroundStyle(.secondary)
                }
                Divider()
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(subagents, id: \.agentID) { subagent in
                            row(subagent)
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: CGFloat(min(6, subagents.count)) * rowHeight)
            }
            .frame(width: 336)
            .padding(DesignSpacing.lg)
        }
    }

    private let rowHeight: CGFloat = 46

    private func row(_ subagent: AgentSubagentSnapshot) -> some View {
        HStack(spacing: DesignSpacing.md) {
            Image(systemName: subagent.lastEventIsRequest ? "questionmark.bubble.fill" : "point.3.connected.trianglepath.dotted")
                .foregroundStyle(subagent.lastEventIsRequest ? DesignColor.statusInfo : DesignColor.statusSuccess)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: DesignSpacing.xxs) {
                Text(verbatim: subagent.displayName)
                    .fontWeight(.medium)
                    .help(subagent.displayName)
                Text(verbatim: subagent.agentID)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .truncationMode(.middle)
                    .help(subagent.agentID)
            }
            Spacer(minLength: DesignSpacing.xs)
            VStack(alignment: .trailing, spacing: DesignSpacing.xxs) {
                Text(verbatim: subagent.activityLabel)
                Text(subagent.updatedAt, format: .dateTime.hour().minute().second())
                    .font(.caption)
                    .tabularNumbers()
                    .foregroundStyle(.secondary)
                    .help(subagent.updatedAt.formatted(date: .long, time: .standard))
            }
            .fixedSize()
        }
        .lineLimit(1)
        .frame(height: rowHeight)
        .accessibilityElement(children: .combine)
    }
}

struct TabBarActionButton: View {
    let icon: String
    let shortcut: String
    let tooltip: LocalizedStringKey
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 11))
                    .offset(y: 0.5)
                Text(shortcut)
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .tabularNumbers()
            }
            .foregroundStyle(isHovering ? .primary : .tertiary)
            .padding(.horizontal, 6)
            .frame(minWidth: 40, minHeight: 40)
            .background(isHovering ? Color.primary.opacity(0.08) : .clear)
            .clipShape(RoundedRectangle(cornerRadius: DesignRadius.md, style: .continuous))
        }
        .pressable()
        .onHover { isHovering = $0 }
        .help(tooltip)
    }
}

private struct WorkspaceTabDropDelegate: DropDelegate {
    let onDropTab: () -> Void

    func validateDrop(info _: DropInfo) -> Bool {
        true
    }

    func performDrop(info _: DropInfo) -> Bool {
        onDropTab()
        return true
    }
}

struct WorkstreamLifecyclePill: View {
    let branchPR: GitHubPR?
    let worktreeState: WorktreeState
    let agentState: AgentState?
    var codingCLI: CodingCLI = .claude
    let isRunningSetup: Bool
    let activeAgentAction: QuickAction?
    var runningQuickAction: QuickAction? = nil
    var isAgentReady: Bool = true
    let directory: String
    let onOpenPR: () -> Void
    let onAddressFindings: () -> Void
    var onFocusAgent: (() -> Void)? = nil

    @State private var isPulsing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if isRunningSetup {
            HStack(spacing: 5) {
                ProgressView()
                    .controlSize(.mini)
                Text(NSLocalizedString("Running setup...", comment: ""))
                    .font(.system(size: 11, weight: .medium))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(DesignColor.statusInfo.opacity(0.12))
            .foregroundStyle(DesignColor.statusInfo)
            .clipShape(RoundedRectangle(cornerRadius: DesignRadius.sm, style: .continuous))
        } else if let action = activeAgentAction {
            HStack(spacing: 4) {
                Button { onFocusAgent?() } label: {
                    HStack(spacing: 5) {
                        ProgressView()
                            .controlSize(.mini)
                        CodingCLIIcon(cli: codingCLI, size: 10, useBrandColor: true)
                        if let pr = branchPR {
                            Text(verbatim: "#\(pr.number)")
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .tabularNumbers()
                        }
                        Text(action.inProgressTitle)
                            .font(.system(size: 11, weight: .medium))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(DesignColor.statusInfo.opacity(0.12))
                    .foregroundStyle(DesignColor.statusInfo)
                    .clipShape(RoundedRectangle(cornerRadius: DesignRadius.sm, style: .continuous))
                }
                .buttonStyle(.plain)
                .help(NSLocalizedString("Agent is actively processing. Click to view terminal.", comment: ""))

                if let pr = branchPR {
                    PRChecksBadge(pr: pr, directory: directory, compact: true)
                }
            }
        } else if let action = runningQuickAction {
            HStack(spacing: 4) {
                HStack(spacing: 5) {
                    ProgressView()
                        .controlSize(.mini)
                    if let pr = branchPR {
                        Text(verbatim: "#\(pr.number)")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .tabularNumbers()
                    }
                    Text(action.inProgressTitle)
                        .font(.system(size: 11, weight: .medium))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(DesignColor.statusInfo.opacity(0.12))
                .foregroundStyle(DesignColor.statusInfo)
                .clipShape(RoundedRectangle(cornerRadius: DesignRadius.sm, style: .continuous))

                if let pr = branchPR {
                    PRChecksBadge(pr: pr, directory: directory, compact: true)
                }
            }
        } else if let pr = branchPR {
            prPill(pr)
        } else {
            localStatePill
        }
    }

    @ViewBuilder
    private func prPill(_ pr: GitHubPR) -> some View {
        if pr.state == "MERGED" {
            Button(action: onOpenPR) {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.triangle.merge")
                        .font(.system(size: 11))
                    Text(verbatim: "#\(pr.number)")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .tabularNumbers()
                    Text(NSLocalizedString("Merged", comment: ""))
                        .font(.system(size: 11, weight: .medium))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(DesignColor.statusMerged.opacity(0.14))
                .foregroundStyle(DesignColor.statusMerged)
                .clipShape(RoundedRectangle(cornerRadius: DesignRadius.sm, style: .continuous))
            }
            .buttonStyle(.plain)
            .help(pr.title)
        } else if pr.state == "CLOSED" {
            Button(action: onOpenPR) {
                HStack(spacing: 5) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11))
                    Text(verbatim: "#\(pr.number)")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .tabularNumbers()
                    Text(NSLocalizedString("Closed", comment: ""))
                        .font(.system(size: 11, weight: .medium))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.secondary.opacity(0.12))
                .foregroundStyle(.secondary)
                .clipShape(RoundedRectangle(cornerRadius: DesignRadius.sm, style: .continuous))
            }
            .buttonStyle(.plain)
            .help(pr.title)
        } else if pr.hasConflicts {
            HStack(spacing: 4) {
                Button(action: onOpenPR) {
                    HStack(spacing: 5) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 11))
                        Text(verbatim: "#\(pr.number)")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .tabularNumbers()
                        Text(NSLocalizedString("Conflicts", comment: ""))
                            .font(.system(size: 11, weight: .medium))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(DesignColor.statusError.opacity(0.14))
                    .foregroundStyle(DesignColor.statusError)
                    .clipShape(RoundedRectangle(cornerRadius: DesignRadius.sm, style: .continuous))
                }
                .buttonStyle(.plain)
                .help(NSLocalizedString("Merge conflicts with base branch. Click to view on GitHub.", comment: ""))

                PRChecksBadge(pr: pr, directory: directory, compact: true)
            }
        } else if agentState == .working {
            HStack(spacing: 4) {
                Button { onFocusAgent?() } label: {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(DesignColor.statusSuccess)
                            .frame(width: 6, height: 6)
                            .opacity(isPulsing ? 0.4 : 1.0)
                            .animation(
                                reduceMotion ? nil : .easeInOut(duration: 0.8).repeatForever(autoreverses: true),
                                value: isPulsing
                            )
                            .onAppear { isPulsing = true }
                        CodingCLIIcon(cli: codingCLI, size: 10, useBrandColor: true)
                        Text(verbatim: "#\(pr.number)")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .tabularNumbers()
                        Text(NSLocalizedString("Agent Working", comment: ""))
                            .font(.system(size: 11, weight: .medium))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(DesignColor.statusSuccess.opacity(0.12))
                    .foregroundStyle(DesignColor.statusSuccess)
                    .clipShape(RoundedRectangle(cornerRadius: DesignRadius.sm, style: .continuous))
                }
                .buttonStyle(.plain)
                .help(NSLocalizedString("Agent is actively processing. Click to view terminal.", comment: ""))

                PRChecksBadge(pr: pr, directory: directory, compact: true)
            }
        } else if agentState == .waiting {
            HStack(spacing: 4) {
                Button { onFocusAgent?() } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "bell.fill")
                            .font(.system(size: 10))
                        CodingCLIIcon(cli: codingCLI, size: 10, useBrandColor: true)
                        Text(verbatim: "#\(pr.number)")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .tabularNumbers()
                        Text(NSLocalizedString("Waiting for Input", comment: ""))
                            .font(.system(size: 11, weight: .medium))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(DesignColor.statusInfo.opacity(0.12))
                    .foregroundStyle(DesignColor.statusInfo)
                    .clipShape(RoundedRectangle(cornerRadius: DesignRadius.sm, style: .continuous))
                }
                .buttonStyle(.plain)
                .help(NSLocalizedString("Agent is waiting for your response. Click to view terminal.", comment: ""))

                PRChecksBadge(pr: pr, directory: directory, compact: true)
            }
        } else if worktreeState.hasUncommittedChanges {
            HStack(spacing: 4) {
                Button(action: onOpenPR) {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(DesignColor.statusWarning)
                            .frame(width: 6, height: 6)
                        Text(verbatim: "#\(pr.number)")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .tabularNumbers()
                        Text(NSLocalizedString("Uncommitted Changes", comment: ""))
                            .font(.system(size: 11, weight: .medium))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(DesignColor.statusWarning.opacity(0.10))
                    .foregroundStyle(DesignColor.statusWarning)
                    .clipShape(RoundedRectangle(cornerRadius: DesignRadius.sm, style: .continuous))
                }
                .buttonStyle(.plain)
                .help(pr.title)

                PRChecksBadge(pr: pr, directory: directory, compact: true)
            }
        } else if worktreeState.hasUnpushedCommits && worktreeState.hasRemote {
            HStack(spacing: 4) {
                Button(action: onOpenPR) {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 10, weight: .semibold))
                        Text(verbatim: "#\(pr.number)")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .tabularNumbers()
                        Text(NSLocalizedString("Unpushed Commits", comment: ""))
                            .font(.system(size: 11, weight: .medium))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(DesignColor.statusInfo.opacity(0.10))
                    .foregroundStyle(DesignColor.statusInfo)
                    .clipShape(RoundedRectangle(cornerRadius: DesignRadius.sm, style: .continuous))
                }
                .buttonStyle(.plain)
                .help(pr.title)

                PRChecksBadge(pr: pr, directory: directory, compact: true)
            }
        } else if case let .hasFindings(count) = pr.codeRabbitStatus {
            HStack(spacing: 4) {
                Button(action: onAddressFindings) {
                    HStack(spacing: 5) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 11))
                        Text(verbatim: "#\(pr.number)")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .tabularNumbers()
                        if let count {
                            Text(String(format: NSLocalizedString("Address AI Comments (%d)", comment: ""), count))
                                .font(.system(size: 11, weight: .medium))
                        } else {
                            Text(NSLocalizedString("Address AI Reviewer Comments", comment: ""))
                                .font(.system(size: 11, weight: .medium))
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(DesignColor.statusWarning.opacity(0.14))
                    .foregroundStyle(DesignColor.statusWarning)
                    .clipShape(RoundedRectangle(cornerRadius: DesignRadius.sm, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(!isAgentReady)
                .help(!isAgentReady ? NSLocalizedString("Coding Agent terminal is not ready", comment: "") : NSLocalizedString("AI review comments detected. Click to address with agent.", comment: ""))

                PRChecksBadge(pr: pr, directory: directory, compact: true)
            }
        } else if pr.reviewDecision == "CHANGES_REQUESTED" {
            HStack(spacing: 4) {
                Button(action: onAddressFindings) {
                    HStack(spacing: 5) {
                        Image(systemName: "exclamationmark.bubble.fill")
                            .font(.system(size: 11))
                        Text(verbatim: "#\(pr.number)")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .tabularNumbers()
                        Text(NSLocalizedString("Address Review Changes", comment: ""))
                            .font(.system(size: 11, weight: .medium))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(DesignColor.statusError.opacity(0.14))
                    .foregroundStyle(DesignColor.statusError)
                    .clipShape(RoundedRectangle(cornerRadius: DesignRadius.sm, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(!isAgentReady)
                .help(!isAgentReady ? NSLocalizedString("Coding Agent terminal is not ready", comment: "") : NSLocalizedString("Review changes requested. Click to address with agent.", comment: ""))

                PRChecksBadge(pr: pr, directory: directory, compact: true)
            }
        } else if pr.reviewDecision == "APPROVED" {
            HStack(spacing: 4) {
                Button(action: onOpenPR) {
                    HStack(spacing: 5) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 11))
                        Text(verbatim: "#\(pr.number)")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .tabularNumbers()
                        Text(NSLocalizedString("Approved", comment: ""))
                            .font(.system(size: 11, weight: .medium))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(DesignColor.statusSuccess.opacity(0.14))
                    .foregroundStyle(DesignColor.statusSuccess)
                    .clipShape(RoundedRectangle(cornerRadius: DesignRadius.sm, style: .continuous))
                }
                .buttonStyle(.plain)
                .help(pr.title)

                PRChecksBadge(pr: pr, directory: directory, compact: true)
            }
        } else if pr.isDraft {
            HStack(spacing: 4) {
                Button(action: onOpenPR) {
                    HStack(spacing: 5) {
                        Image(systemName: "doc.text")
                            .font(.system(size: 11))
                        Text(verbatim: "#\(pr.number)")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .tabularNumbers()
                        Text(NSLocalizedString("Draft PR", comment: ""))
                            .font(.system(size: 11, weight: .medium))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.secondary.opacity(0.12))
                    .foregroundStyle(.secondary)
                    .clipShape(RoundedRectangle(cornerRadius: DesignRadius.sm, style: .continuous))
                }
                .buttonStyle(.plain)
                .help(pr.title)

                PRChecksBadge(pr: pr, directory: directory, compact: true)
            }
        } else if pr.codeRabbitStatus == .reviewing {
            HStack(spacing: 4) {
                Button(action: onOpenPR) {
                    HStack(spacing: 5) {
                        ProgressView()
                            .controlSize(.mini)
                        Text(verbatim: "#\(pr.number)")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .tabularNumbers()
                        Text(NSLocalizedString("AI Reviewing...", comment: ""))
                            .font(.system(size: 11, weight: .medium))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(DesignColor.statusInfo.opacity(0.12))
                    .foregroundStyle(DesignColor.statusInfo)
                    .clipShape(RoundedRectangle(cornerRadius: DesignRadius.sm, style: .continuous))
                }
                .buttonStyle(.plain)
                .help(pr.title)

                PRChecksBadge(pr: pr, directory: directory, compact: true)
            }
        } else if pr.state == "OPEN" {
            HStack(spacing: 4) {
                Button(action: onOpenPR) {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.triangle.pull")
                            .font(.system(size: 11))
                        Text(verbatim: "#\(pr.number)")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .tabularNumbers()
                        Text(NSLocalizedString("Awaiting Review", comment: ""))
                            .font(.system(size: 11, weight: .medium))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(DesignColor.statusInfo.opacity(0.12))
                    .foregroundStyle(DesignColor.statusInfo)
                    .clipShape(RoundedRectangle(cornerRadius: DesignRadius.sm, style: .continuous))
                }
                .buttonStyle(.plain)
                .help(pr.title)

                PRChecksBadge(pr: pr, directory: directory, compact: true)
            }
        }
    }

    @ViewBuilder
    private var localStatePill: some View {
        if agentState == .working {
            Button { onFocusAgent?() } label: {
                HStack(spacing: 5) {
                    Circle()
                        .fill(DesignColor.statusSuccess)
                        .frame(width: 6, height: 6)
                        .opacity(isPulsing ? 0.4 : 1.0)
                        .animation(
                            reduceMotion ? nil : .easeInOut(duration: 0.8).repeatForever(autoreverses: true),
                            value: isPulsing
                        )
                        .onAppear { isPulsing = true }
                    CodingCLIIcon(cli: codingCLI, size: 10, useBrandColor: true)
                    Text(NSLocalizedString("Agent Working", comment: ""))
                        .font(.system(size: 11, weight: .medium))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(DesignColor.statusSuccess.opacity(0.12))
                .foregroundStyle(DesignColor.statusSuccess)
                .clipShape(RoundedRectangle(cornerRadius: DesignRadius.sm, style: .continuous))
            }
            .buttonStyle(.plain)
            .help(NSLocalizedString("Agent is actively processing. Click to view terminal.", comment: ""))
        } else if agentState == .waiting {
            Button { onFocusAgent?() } label: {
                HStack(spacing: 5) {
                    Image(systemName: "bell.fill")
                        .font(.system(size: 10))
                    CodingCLIIcon(cli: codingCLI, size: 10, useBrandColor: true)
                    Text(NSLocalizedString("Waiting for Input", comment: ""))
                        .font(.system(size: 11, weight: .medium))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(DesignColor.statusInfo.opacity(0.12))
                .foregroundStyle(DesignColor.statusInfo)
                .clipShape(RoundedRectangle(cornerRadius: DesignRadius.sm, style: .continuous))
            }
            .buttonStyle(.plain)
            .help(NSLocalizedString("Agent is waiting for your response. Click to view terminal.", comment: ""))
        } else if worktreeState.hasUncommittedChanges {
            HStack(spacing: 5) {
                Circle()
                    .fill(DesignColor.statusWarning)
                    .frame(width: 6, height: 6)
                Text(NSLocalizedString("Uncommitted Changes", comment: ""))
                    .font(.system(size: 11, weight: .medium))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(DesignColor.statusWarning.opacity(0.10))
            .foregroundStyle(DesignColor.statusWarning)
            .clipShape(RoundedRectangle(cornerRadius: DesignRadius.sm, style: .continuous))
        } else if worktreeState.hasBranchCommits {
            HStack(spacing: 5) {
                Image(systemName: "checkmark")
                    .font(.system(size: 10, weight: .semibold))
                Text(NSLocalizedString("Ready for PR", comment: ""))
                    .font(.system(size: 11, weight: .medium))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(DesignColor.statusInfo.opacity(0.10))
            .foregroundStyle(DesignColor.statusInfo)
            .clipShape(RoundedRectangle(cornerRadius: DesignRadius.sm, style: .continuous))
        }
    }
}

private struct GitHubActionMenu: View {
    @ObservedObject var runner: QuickActionRunner
    let ghPath: String?
    let workingDirectory: String
    let branchName: String?
    let worktreeState: WorktreeState
    let hasGitHubRemote: Bool
    let branchPR: GitHubPR?
    let delegatedAction: QuickAction?
    var agentState: AgentState? = nil
    var isAgentReady: Bool = true
    let onSendToAgent: (QuickAction) -> Void

    private var prState: String? {
        branchPR?.state
    }

    private var hasOpenPR: Bool {
        prState == "OPEN"
    }

    private var isMerged: Bool {
        prState == "MERGED"
    }

    /// The most relevant next action to move the workflow forward.
    private var primaryAction: PrimaryAction? {
        if isMerged {
            return nil
        }
        if hasOpenPR {
            if worktreeState.hasUncommittedChanges {
                return .quickAction(.commit)
            }
            if worktreeState.hasUnpushedCommits, worktreeState.hasRemote {
                return .quickAction(.push)
            }
            if branchPR?.hasReviewFindings == true {
                return .quickAction(.addressReviewFindings)
            }
            if let pr = branchPR {
                return .openPR(pr)
            }
        }
        if prState == nil, hasGitHubRemote, worktreeState.hasBranchCommits {
            return .quickAction(.createPR)
        }
        if worktreeState.hasUncommittedChanges {
            return .quickAction(.commit)
        }
        if worktreeState.hasUnpushedCommits, worktreeState.hasRemote {
            return .quickAction(.push)
        }
        return nil
    }

    /// Secondary actions shown in the dropdown, excluding the primary.
    private var secondaryActions: [PrimaryAction] {
        guard let primary = primaryAction else { return [] }
        var actions: [PrimaryAction] = []

        if worktreeState.hasUncommittedChanges {
            actions.append(.quickAction(.commit))
        }
        if worktreeState.hasUnpushedCommits, worktreeState.hasRemote {
            actions.append(.quickAction(.push))
        }
        if prState == nil, hasGitHubRemote, worktreeState.hasBranchCommits {
            actions.append(.quickAction(.createPR))
        }
        if let pr = branchPR, hasOpenPR {
            actions.append(.openPR(pr))
            if pr.hasReviewFindings {
                actions.append(.quickAction(.addressReviewFindings))
            }
            actions.append(.quickAction(.closePR))
        }

        return actions.filter { $0 != primary }
    }

    private var isRunning: Bool {
        if delegatedAction != nil { return true }
        if case .running = runner.state { return true }
        return false
    }

    private func isRunningAction(_ action: QuickAction) -> Bool {
        if delegatedAction == action { return true }
        if case let .running(a) = runner.state { return a == action }
        return false
    }

    private func resultState(for action: QuickAction) -> QuickActionState? {
        switch runner.state {
        case let .succeeded(a) where a == action: return runner.state
        case let .failed(a) where a == action: return runner.state
        default: return nil
        }
    }

    private func disabledReason(for action: QuickAction) -> String? {
        if delegatedAction == action {
            return action.inProgressTitle
        }
        if action.delegatesToAgent {
            if !isAgentReady {
                return NSLocalizedString("Coding Agent terminal is not ready", comment: "")
            }
            if agentState == .working {
                return NSLocalizedString("Agent is working", comment: "")
            }
        }
        return action.disabledReason(ghPath: ghPath)
    }

    private func runAction(_ action: QuickAction) {
        guard disabledReason(for: action) == nil else { return }
        if action.delegatesToAgent {
            onSendToAgent(action)
            return
        }
        runner.run(
            action: action,
            ghPath: ghPath,
            workingDirectory: workingDirectory,
            branchName: branchName
        )
    }

    private func executePrimary(_ action: PrimaryAction) {
        guard !isRunning else { return }
        switch action {
        case let .quickAction(qa):
            runAction(qa)
        case let .openPR(pr):
            if let url = URL(string: pr.url) {
                NSWorkspace.shared.open(url)
            }
        }
    }

    @ViewBuilder
    private func label(for action: PrimaryAction) -> some View {
        switch action {
        case let .quickAction(qa):
            if isRunningAction(qa) {
                ProgressView()
                    .controlSize(.mini)
            } else if case .succeeded = resultState(for: qa) {
                Label(qa.label, systemImage: "checkmark.circle.fill")
                    .labelStyle(.titleAndIcon)
                    .foregroundStyle(DesignColor.statusSuccess)
            } else if case .failed = resultState(for: qa) {
                Label(qa.label, systemImage: "xmark.circle.fill")
                    .labelStyle(.titleAndIcon)
                    .foregroundStyle(DesignColor.statusError)
            } else {
                Label(qa.label, systemImage: qa.icon)
                    .labelStyle(.titleAndIcon)
            }
        case let .openPR(pr):
            Label(
                String(format: NSLocalizedString("Open #%d", comment: ""), pr.number),
                systemImage: "arrow.up.forward"
            )
            .labelStyle(.titleAndIcon)
        }
    }

    var body: some View {
        if let primary = primaryAction {
            let secondary = secondaryActions
            if secondary.isEmpty {
                Button { executePrimary(primary) } label: { label(for: primary) }
                    .disabled(isRunning || primaryDisabled(primary))
                    .help(primaryHelp(primary))
            } else {
                Menu {
                    ForEach(secondary) { action in
                        switch action {
                        case let .quickAction(qa):
                            Button { runAction(qa) } label: {
                                Label(qa.label, systemImage: qa.icon)
                            }
                            .disabled(isRunning || disabledReason(for: qa) != nil)
                        case let .openPR(pr):
                            Button {
                                if let url = URL(string: pr.url) {
                                    NSWorkspace.shared.open(url)
                                }
                            } label: {
                                Label(
                                    String(format: NSLocalizedString("Open #%d", comment: ""), pr.number),
                                    systemImage: "arrow.up.forward"
                                )
                            }
                        }
                    }
                } label: {
                    label(for: primary)
                } primaryAction: {
                    executePrimary(primary)
                }
                .disabled(isRunning)
                .menuIndicator(.hidden)
                .help(primaryHelp(primary))
            }
        }
    }

    private func primaryDisabled(_ action: PrimaryAction) -> Bool {
        if case let .quickAction(qa) = action {
            return disabledReason(for: qa) != nil
        }
        return false
    }

    private func primaryHelp(_ action: PrimaryAction) -> String {
        if case let .quickAction(qa) = action {
            return disabledReason(for: qa) ?? qa.label
        }
        if case let .openPR(pr) = action {
            return pr.title
        }
        return ""
    }
}

/// Represents either a quick action or opening a PR in the browser.
private enum PrimaryAction: Equatable, Identifiable {
    case quickAction(QuickAction)
    case openPR(GitHubPR)

    var id: String {
        switch self {
        case let .quickAction(qa): return qa.id
        case let .openPR(pr): return "openPR-\(pr.number)"
        }
    }
}

private struct ScrollableTabStrip<TabContent: View>: View {
    let tabs: [WorkspaceTab]
    let activeTab: WorkspaceTab
    @ViewBuilder let tabButton: (WorkspaceTab) -> TabContent

    @State private var contentOverflows = false
    @State private var scrollOffset: CGFloat = 0
    @State private var contentWidth: CGFloat = 0
    @State private var viewportWidth: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var canScrollLeft: Bool {
        scrollOffset > 0
    }

    private var canScrollRight: Bool {
        scrollOffset < contentWidth - viewportWidth
    }

    var body: some View {
        HStack(spacing: 0) {
            if contentOverflows, canScrollLeft {
                scrollArrow(direction: .left)
            }

            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 0) {
                        ForEach(tabs, id: \.self) { tab in
                            tabButton(tab)
                                .id(tab)
                        }
                    }
                    .background(GeometryReader { geo in
                        Color.clear.preference(key: ContentWidthKey.self, value: geo.size.width)
                    })
                }
                .onPreferenceChange(ContentWidthKey.self) { width in
                    contentWidth = width
                    checkOverflow()
                }
                .background(GeometryReader { geo in
                    Color.clear
                        .onAppear { viewportWidth = geo.size.width; checkOverflow() }
                        .onChange(of: geo.size.width) { _, new in viewportWidth = new; checkOverflow() }
                })
                .onChange(of: activeTab) {
                    if reduceMotion {
                        proxy.scrollTo(activeTab, anchor: .center)
                    } else {
                        withAnimation(DesignMotion.interaction) {
                            proxy.scrollTo(activeTab, anchor: .center)
                        }
                    }
                }
            }

            if contentOverflows, canScrollRight {
                scrollArrow(direction: .right)
            }
        }
    }

    private enum ScrollDirection {
        case left, right
    }

    private func scrollArrow(direction: ScrollDirection) -> some View {
        Button(action: {}) {
            Image(systemName: direction == .left ? "chevron.left" : "chevron.right")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(minWidth: 40, minHeight: 40)
                .contentShape(Rectangle())
        }
        .pressable()
    }

    private func checkOverflow() {
        contentOverflows = contentWidth > viewportWidth + 1
    }
}

private struct ContentWidthKey: PreferenceKey {
    nonisolated(unsafe) static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

private struct AddTabButton: View {
    let label: String
    let icon: String
    let shortcut: String
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 11))
                Text(label)
                    .font(.system(size: 11))
                (Text(Image(systemName: "command")) + Text(shortcut))
                    .font(.system(size: 9))
                    .tabularNumbers()
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(isHovering ? Color.primary.opacity(0.05) : .clear)
            .clipShape(RoundedRectangle(cornerRadius: DesignRadius.md, style: .continuous))
            .foregroundStyle(.secondary)
            .frame(minHeight: 40)
        }
        .pressable()
        .onHover { isHovering = $0 }
    }
}

/// Project and floating tabs must wait for the startup inventory before creating a new shell.
struct PersistentTerminalView: View {
    let surfaceID: UUID
    let workstreamID: UUID
    let workingDirectory: String
    var isFocused: Bool = true
    let isSelected: () -> Bool
    @EnvironmentObject private var surfaceCache: TerminalSurfaceCache
    @AppStorage("dockyard.tmuxMode") private var tmuxMode = false

    var body: some View {
        if (tmuxMode && surfaceCache.terminalTmux == nil) || surfaceCache.closingTerminals.contains(surfaceID) {
            ProgressView()
                .controlSize(.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            SingleTerminalView(
                surfaceID: surfaceID, workstreamID: workstreamID, workingDirectory: workingDirectory,
                isFocused: isFocused,
                environmentVars: [ProjectTerminal.surfaceIDEnvVar: surfaceID.uuidString],
                terminalTmuxPath: tmuxMode ? surfaceCache.terminalTmux?.path : nil,
                canMount: { isSelected() && !surfaceCache.closingTerminals.contains(surfaceID) }
            )
        }
    }
}

// MARK: - SingleTerminalView

struct SingleTerminalView: View {
    let surfaceID: UUID
    let workstreamID: UUID
    let workingDirectory: String
    var command: String?
    var initialInput: String? = nil
    var consumesInitialPrompt: Bool = false
    var isTmuxAgent: Bool = false
    var isFocused: Bool = true
    var environmentVars: [String: String] = [:]
    var terminalTmuxPath: String?
    var canMount: () -> Bool = { true }

    @EnvironmentObject var surfaceCache: TerminalSurfaceCache

    var body: some View {
        if let failedCommand = surfaceCache.failedSurfaces[surfaceID] {
            SurfaceErrorView(command: failedCommand) {
                surfaceCache.retrySurface(for: surfaceID)
            }
        } else {
            GeometryReader { geo in
                // Background tab and title updates must leave the current responder alone.
                TerminalSurfaceHost(size: geo.size, focus: isFocused ? .onAttach : .never) {
                    // A departing SwiftUI view can still update after its cache entry was removed.
                    guard canMount(), let app = TerminalApp.shared.app else { return nil }
                    return surfaceCache.surface(
                        for: surfaceID,
                        workstreamID: workstreamID,
                        app: app,
                        workingDirectory: workingDirectory,
                        command: command,
                        initialInput: initialInput,
                        consumesInitialPrompt: consumesInitialPrompt,
                        isTmuxAgent: isTmuxAgent,
                        environmentVars: environmentVars,
                        terminalTmuxPath: terminalTmuxPath
                    )
                }
            }
        }
    }
}

private struct SurfaceErrorView: View {
    let command: String
    let onRetry: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 36))
                .foregroundStyle(.secondary)
            Text("Terminal failed to start")
                .font(.title3)
                .foregroundStyle(.secondary)
            Text(command)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.tertiary)
                .lineLimit(3)
                .truncationMode(.middle)
                .padding(.horizontal, 40)
            Button("Retry", action: onRetry)
                .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Mounts a cached terminal without deciding whether a new session should be started.
struct TerminalSurfaceHost: NSViewRepresentable {
    enum Focus { case onAttach, never }

    let size: CGSize
    let focus: Focus
    let resolve: () -> TerminalView?

    func makeNSView(context _: Context) -> NSView {
        let container = NSView()
        container.wantsLayer = true
        return container
    }

    func updateNSView(_ container: NSView, context _: Context) {
        guard let terminalView = resolve() else {
            container.subviews.forEach { $0.removeFromSuperview() }
            return
        }

        let attaching = terminalView.superview !== container
        if attaching {
            terminalView.removeFromSuperview()
            container.subviews.forEach { $0.removeFromSuperview() }
            container.addSubview(terminalView)
            terminalView.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                terminalView.topAnchor.constraint(equalTo: container.topAnchor),
                terminalView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
                terminalView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                terminalView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            ])
        }

        // Explicitly push the SwiftUI-measured size to the Ghostty surface.
        // SwiftUI does not reliably call NSView.setFrameSize on resize
        // (see Ghostty SurfaceView.swift:613-616), so we drive it from
        // the GeometryReader instead.
        if terminalView.window != nil {
            terminalView.notifySizeChanged(size)
        }

        if focus == .onAttach, attaching {
            DispatchQueue.main.async {
                if terminalView.superview === container, let window = terminalView.window, window.firstResponder !== terminalView {
                    window.makeFirstResponder(terminalView)
                }
            }
        }
    }
}

// MARK: - Quick action debug

private struct QuickActionDebugView: View {
    @ObservedObject var runner: QuickActionRunner

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Quick Action Log")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.secondary)
                Spacer()
                if !runner.log.isEmpty {
                    Button("Clear") { runner.clearLog() }
                        .font(.system(size: 10))
                        .pressable()
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)

            if runner.log.isEmpty {
                Text("No quick actions run yet.")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 8)
                    .padding(.bottom, 4)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(runner.log) { entry in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(Self.timeFormatter.string(from: entry.timestamp))
                                        .foregroundStyle(.tertiary)
                                    Text(entry.action.label)
                                        .foregroundStyle(.primary)
                                    if let code = entry.exitCode {
                                        Text("exit \(code)")
                                            .foregroundStyle(code == 0 ? .green : .red)
                                    } else {
                                        ProgressView()
                                            .controlSize(.mini)
                                    }
                                }
                                .font(.system(size: 11, weight: .medium, design: .monospaced))

                                Text("$ " + entry.command)
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)

                                if !entry.output.isEmpty {
                                    Text(entry.output)
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(.primary)
                                        .textSelection(.enabled)
                                }
                            }
                            .padding(.horizontal, 8)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .frame(height: 200)
        .background(.background)
    }
}

// MARK: - Surface cache

extension Notification.Name {
    static let terminalTabExited = Notification.Name("dockyard.terminalTabExited")
}

@MainActor
final class TerminalSurfaceCache: ObservableObject {
    weak static var shared: TerminalSurfaceCache?

    private var surfaces: [UUID: TerminalView] = [:]
    private var surfaceParams: [UUID: SurfaceParams] = [:]
    private var tabSnapshots: [UUID: WorkspaceTabSnapshot] = [:]
    /// Background opening before the first visit must preserve saved, unmounted terminal tabs.
    private var awaitingWorkspaceMount = Set<UUID>()
    /// Published per-workstream list of non-agent open tabs for sidebar sub-rows.
    @Published private(set) var openTabsByWorkstream: [UUID: [SidebarWorkstreamTab]] = [:]
    /// Published per-project terminal titles and detected running Coding Agent CLIs.
    @Published private(set) var projectTerminalTitles: [UUID: String] = [:]
    @Published private(set) var projectTerminalAgents: [UUID: CodingCLI] = [:]
    /// Desired tab when the user clicks a sidebar sub-row for an unvisited or background workstream.
    private var pendingActiveTabs: [UUID: WorkspaceTab] = [:]
    @Published private(set) var requestedRunConsole: [UUID: UUID] = [:]
    private var trackedProjectTerminals: [UUID: UUID] = [:]
    @Published var terminalTmux: BinaryStatus?
    @Published private(set) var closingTerminals = Set<UUID>()
    private var closedDuringDiscovery = Set<UUID>()
    private var projectTerminalMonitorTask: Task<Void, Never>?
    private var projectTerminalRefreshDebounceTask: Task<Void, Never>?
    private var projectTerminalRefreshID = 0
    private var webViews: [UUID: WKWebView] = [:]
    private var quickActionRunners: [UUID: QuickActionRunner] = [:]
    private var pendingPromptReceipts: [UUID: URL] = [:]
    private var consumedPromptWorkstreams: Set<UUID> = []
    private var promptReceiptTask: Task<Void, Never>?
    /// Surface IDs that should respawn when closed (e.g., the agent).
    var respawnableIDs: Set<UUID> = []
    /// Guards against concurrent respawns for the same surface ID.
    private var respawning = Set<UUID>()
    /// An attach-only client must never respawn an agent if the session disappears.
    private var backgroundAttachments = Set<UUID>()
    /// Surface IDs where creation failed, with the command that was attempted.
    private(set) var failedSurfaces: [UUID: String] = [:]
    /// Tracks when each surface was created, for detecting immediate process death.
    private var creationTimes: [UUID: Date] = [:]
    var splitTabs: [UUID: WorkspaceTab] = [:]
    /// Surfaces that died within this interval after creation are treated as launch failures.
    private static let healthCheckWindow: TimeInterval = 2.0

    struct SurfaceParams {
        let workstreamID: UUID
        let workingDirectory: String
        var command: String?
        var initialInput: String?
        let environmentVars: [String: String]
        let waitAfterCommand: Bool
        let isTmuxAgent: Bool
        var terminalTmuxPath: String?
    }

    private nonisolated(unsafe) var notificationObservers: [NSObjectProtocol] = []

    init() {
        Self.shared = self
        notificationObservers.append(
            NotificationCenter.default.addObserver(
                forName: .terminalSurfaceClosed,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                guard let self, let closedView = notification.object as? TerminalView else { return }
                Task { @MainActor in
                    self.handleSurfaceClosed(closedView)
                }
            }
        )
        notificationObservers.append(
            NotificationCenter.default.addObserver(
                forName: .terminalChildExited, object: nil, queue: .main
            ) { [weak self] notification in
                // Ghostty may report a short-lived command here without sending a close event.
                guard let view = notification.userInfo?["surfaceView"] as? TerminalView,
                      let code = notification.userInfo?["exitCode"] as? Int32 else { return }
                Task { @MainActor in
                    guard let self, let id = view.surfaceID, self.surfaceParams[id]?.terminalTmuxPath != nil else { return }
                    self.handleSurfaceClosed(view, exitCode: code)
                }
            }
        )
        notificationObservers.append(
            NotificationCenter.default.addObserver(
                forName: .terminalTitleChanged,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                guard let self else { return }
                let surfaceID = (notification.userInfo?["surfaceID"] as? UUID) ?? (notification.object as? UUID)
                guard let surfaceID else { return }
                let title = notification.userInfo?["title"] as? String
                Task { @MainActor in
                    self.updateBackgroundTerminalTitle(title, for: surfaceID)
                    self.handleProjectTerminalTitleChanged(title, for: surfaceID)
                }
            }
        )
        notificationObservers.append(
            NotificationCenter.default.addObserver(
                forName: .terminalActivity,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                guard let self, let surfaceID = notification.userInfo?["surfaceID"] as? UUID else { return }
                Task { @MainActor in
                    self.handleProjectTerminalActivity(for: surfaceID)
                }
            }
        )
        notificationObservers.append(
            NotificationCenter.default.addObserver(
                forName: .browserTitleChanged,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                guard let self, let tabID = notification.object as? UUID else { return }
                let title = notification.userInfo?["title"] as? String
                Task { @MainActor in
                    self.updateBackgroundBrowserTitle(title, for: tabID)
                }
            }
        )
    }

    deinit {
        for observer in notificationObservers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    /// Surface IDs that should remain visible regardless of workspace/workstream visibility (e.g. global floating terminal).
    var alwaysVisibleSurfaceIDs: Set<UUID> = []

    /// Marks surfaces in the given set as visible; all others are occluded.
    /// Surfaces in `alwaysVisibleSurfaceIDs` remain visible regardless of `visibleSurfaceIDs`.
    /// Pass nil to mark all surfaces as visible.
    func updateOcclusion(visibleSurfaceIDs: Set<UUID>?) {
        for (id, view) in surfaces {
            let visible = visibleSurfaceIDs.map { $0.contains(id) || alwaysVisibleSurfaceIDs.contains(id) } ?? true
            view.setVisible(visible)
        }
    }

    /// Sets whether a specific surface should always remain visible regardless of workspace/workstream occlusion.
    func setSurfaceAlwaysVisible(_ id: UUID, isAlwaysVisible: Bool) {
        if isAlwaysVisible {
            alwaysVisibleSurfaceIDs.insert(id)
            surfaces[id]?.setVisible(true)
        } else {
            alwaysVisibleSurfaceIDs.remove(id)
            surfaces[id]?.setVisible(false)
        }
    }

    func reconnectAgents(_ plan: [AgentReconnection], tmuxPath: String) {
        guard let app = TerminalApp.shared.app else { return }
        var changed = false
        for item in plan {
            let id = item.session.workstreamID
            guard !isSurfaceCached(for: id) else { continue }
            let view = surface(
                for: id, workstreamID: id, app: app, workingDirectory: item.workingDirectory,
                command: item.attachCommand(tmuxPath: tmuxPath), isTmuxAgent: true,
                environmentVars: ["TMUX": "", "TMUX_PANE": ""], waitAfterCommand: false
            )
            guard view.surface != nil else {
                discardAttachment(for: id)
                continue
            }
            backgroundAttachments.insert(id)
            view.setVisible(false)
            changed = true
        }
        if changed { objectWillChange.send() }
    }

    /// Reattach only live saved tabs, including minimized panels and background projects.
    func restoreTerminals(
        tmux: BinaryStatus, sessions: [UUID: TerminalSession], projects: [Project],
        openProjects: Set<UUID>, floatingTabs: [UUID], floatingDirectory: String
    ) {
        terminalTmux = tmux
        let closed = closedDuringDiscovery
        closedDuringDiscovery.removeAll()
        guard let path = tmux.path, !sessions.isEmpty else { return }
        for id in closed where sessions[id] != nil {
            endTerminalSession(id, tmuxPath: path)
        }
        guard let app = TerminalApp.shared.app else { return }
        func restore(_ id: UUID, owner: UUID, directory: String) {
            guard let session = sessions[id], !isSurfaceCached(for: id), !closingTerminals.contains(id) else { return }
            let view = surface(
                for: id, workstreamID: owner, app: app, workingDirectory: directory,
                command: session.attachCommand(tmuxPath: path),
                environmentVars: [ProjectTerminal.surfaceIDEnvVar: id.uuidString], terminalTmuxPath: path
            )
            view.setVisible(false)
        }
        for id in floatingTabs {
            restore(id, owner: GlobalTerminalState.globalWorkstreamID, directory: floatingDirectory)
        }
        for project in projects where openProjects.contains(project.id) {
            restore(ProjectTerminal.surfaceID(for: project.id), owner: project.id, directory: project.directory)
        }
    }

    /// Dropping an attach-only client must not terminate the provider or discard tab state.
    private func discardAttachment(for id: UUID) {
        backgroundAttachments.remove(id)
        surfaces.removeValue(forKey: id)?.destroy()
        surfaceParams.removeValue(forKey: id)
        failedSurfaces.removeValue(forKey: id)
        creationTimes.removeValue(forKey: id)
        objectWillChange.send()
    }

    func surface(
        for id: UUID, workstreamID: UUID, app: ghostty_app_t, workingDirectory: String,
        command: String? = nil, initialInput: String? = nil, consumesInitialPrompt: Bool = false,
        isTmuxAgent: Bool = false, environmentVars: [String: String] = [:], waitAfterCommand: Bool = true,
        terminalTmuxPath: String? = nil
    ) -> TerminalView {
        if environmentVars[ProjectTerminal.surfaceIDEnvVar] != nil, id == ProjectTerminal.surfaceID(for: workstreamID) {
            registerProjectTerminal(projectID: workstreamID, surfaceID: id)
        }
        if consumesInitialPrompt {
            trackInitialPrompt(for: workstreamID)
        }
        if let existing = surfaces[id] {
            existing.surfaceID = id
            existing.workstreamID = workstreamID
            if surfaceParams[id]?.terminalTmuxPath != nil {
                existing.setVisible(workstreamID != GlobalTerminalState.globalWorkstreamID || alwaysVisibleSurfaceIDs.contains(id))
                return existing
            }
            // From the first explicit visit, use the normal launch parameters for
            // future retries. Leave the live tmux process and its input untouched.
            if let command, backgroundAttachments.remove(id) != nil {
                surfaceParams[id] = SurfaceParams(
                    workstreamID: workstreamID, workingDirectory: workingDirectory, command: command,
                    initialInput: nil, environmentVars: environmentVars, waitAfterCommand: waitAfterCommand,
                    isTmuxAgent: true
                )
                existing.setVisible(true)
            }
            // Refresh the stored command (e.g. session name follows a branch
            // rename) so a future respawn uses the up-to-date invocation.
            if let command, var params = surfaceParams[id], params.command != command {
                params.command = command
                surfaceParams[id] = params
            }
            return existing
        }
        var command = command
        var environmentVars = environmentVars
        // Bind a direct shell to this live launch. Never use a caller-provided
        // DY_WORKSTREAM_ID or a marker inherited by a shared tmux server as proof.
        if !isTmuxAgent, terminalTmuxPath == nil,
           environmentVars["DY_WORKSTREAM_ID"] == workstreamID.uuidString.lowercased(),
           environmentVars[ProjectTerminal.surfaceIDEnvVar] == nil
        {
            environmentVars[ProjectTerminal.surfaceIDEnvVar] = UUID().uuidString
        }
        let waitAfterCommand = terminalTmuxPath == nil && waitAfterCommand
        if let terminalTmuxPath {
            command = command ?? TerminalSession.startCommand(for: id, directory: workingDirectory, tmuxPath: terminalTmuxPath)
            // Only the pane gets the marker via new-session -e. Keep the shared server environment clean.
            environmentVars.removeValue(forKey: ProjectTerminal.surfaceIDEnvVar)
            environmentVars["TMUX"] = ""
            environmentVars["TMUX_PANE"] = ""
        }
        let view = TerminalView(app: app, workingDirectory: workingDirectory, command: command, initialInput: initialInput, environmentVars: environmentVars, waitAfterCommand: waitAfterCommand)
        view.surfaceID = id
        view.workstreamID = workstreamID
        surfaces[id] = view
        surfaceParams[id] = SurfaceParams(
            workstreamID: workstreamID, workingDirectory: workingDirectory, command: command,
            initialInput: initialInput, environmentVars: environmentVars, waitAfterCommand: waitAfterCommand,
            isTmuxAgent: isTmuxAgent, terminalTmuxPath: terminalTmuxPath
        )
        if view.surface == nil {
            logger.error("Surface creation failed for \(id, privacy: .public) command=\(command ?? "<shell>", privacy: .public)")
            failedSurfaces[id] = command ?? "(default shell)"
            objectWillChange.send()
        } else {
            creationTimes[id] = Date()
            // Initial task text is a one-shot seed; never replay it on respawn.
            surfaceParams[id]?.initialInput = nil
            if initialInput != nil {
                DispatchQueue.main.async {
                    NotificationCenter.default.post(name: .initialAgentPromptConsumed, object: workstreamID)
                }
            }
        }
        return view
    }

    /// Retry creating a surface that previously failed.
    func retrySurface(for id: UUID) {
        guard let params = surfaceParams[id],
              let app = TerminalApp.shared.app else { return }
        logger.detailed("Retrying surface creation for \(id)")
        if let view = surfaces.removeValue(forKey: id) {
            view.destroy()
        }
        failedSurfaces.removeValue(forKey: id)
        let view = TerminalView(app: app, workingDirectory: params.workingDirectory, command: params.command, initialInput: params.initialInput, environmentVars: params.environmentVars, waitAfterCommand: params.waitAfterCommand)
        view.surfaceID = id
        view.workstreamID = params.workstreamID
        surfaces[id] = view
        if view.surface == nil {
            logger.error("Surface retry failed for \(id, privacy: .public)")
            failedSurfaces[id] = params.command ?? "(default shell)"
        } else {
            creationTimes[id] = Date()
            surfaceParams[id]?.initialInput = nil
            if params.initialInput != nil {
                DispatchQueue.main.async {
                    NotificationCenter.default.post(name: .initialAgentPromptConsumed, object: params.workstreamID)
                }
            }
        }
        objectWillChange.send()
    }

    /// The shell writes a receipt only after a successful interactive session.
    /// Polling also handles tmux sessions completing while Dockyard was closed.
    func trackInitialPrompt(for workstreamID: UUID, receiptURL: URL? = nil) {
        guard !consumedPromptWorkstreams.contains(workstreamID) else { return }
        pendingPromptReceipts[workstreamID] = receiptURL ?? AgentInitialPrompt.receiptURL(for: workstreamID)
        guard promptReceiptTask == nil else { return }
        promptReceiptTask = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .milliseconds(500))
                } catch {
                    return
                }
                guard let self else { return }
                checkPendingInitialPrompts()
                if pendingPromptReceipts.isEmpty {
                    promptReceiptTask = nil
                    return
                }
            }
        }
    }

    func checkPendingInitialPrompts() {
        for (workstreamID, receiptURL) in pendingPromptReceipts {
            guard FileManager.default.fileExists(atPath: receiptURL.path) else { continue }
            pendingPromptReceipts.removeValue(forKey: workstreamID)
            consumedPromptWorkstreams.insert(workstreamID)
            NotificationCenter.default.post(name: .initialAgentPromptConsumed, object: workstreamID)
        }
    }

    func webView(for id: UUID) -> WKWebView {
        if let existing = webViews[id] { return existing }
        let view = BrowserWebView()
        webViews[id] = view
        return view
    }

    func quickActionRunner(for workstreamID: UUID) -> QuickActionRunner {
        if let existing = quickActionRunners[workstreamID] {
            return existing
        }
        let runner = QuickActionRunner()
        quickActionRunners[workstreamID] = runner
        return runner
    }

    func removeWebView(for id: UUID) {
        webViews.removeValue(forKey: id)
    }

    /// Removes and destroys the terminal surface view for the given ID, cleaning up parameters and visibility tracking.
    func removeSurface(for id: UUID) {
        if let owner = surfaceParams[id]?.workstreamID, requestedRunConsole[owner] == id {
            requestedRunConsole.removeValue(forKey: owner)
        }
        backgroundAttachments.remove(id)
        if let projectID = trackedProjectTerminals.first(where: { $0.value == id })?.key {
            clearProjectTerminalTracking(for: projectID)
        }
        if surfaceParams[id]?.workstreamID == id {
            CodexSession.terminateOwnedProcesses(for: id)
        }
        respawnableIDs.remove(id)
        alwaysVisibleSurfaceIDs.remove(id)
        #if DEBUG
            testSurfaceIDs.remove(id)
        #endif
        if let view = surfaces.removeValue(forKey: id) {
            view.destroy()
        }
        surfaceParams.removeValue(forKey: id)
        failedSurfaces.removeValue(forKey: id)
        creationTimes.removeValue(forKey: id)
        AgentAttentionNotifier.shared.clearSurfaceNotifications(for: id)
    }

    func removeWorkstreamSurfaces(for workstreamID: UUID) {
        BrowserBridge.browserControl.invalidate(workstreamID: workstreamID)
        CodexSession.terminateOwnedProcesses(for: workstreamID)
        pendingPromptReceipts.removeValue(forKey: workstreamID)
        if pendingPromptReceipts.isEmpty {
            promptReceiptTask?.cancel()
            promptReceiptTask = nil
        }
        let snapshot = tabSnapshots[workstreamID] ?? WorkspaceTabSnapshotStore.load(for: workstreamID)
        let recordedSurfaceIDs = terminalBackedSurfaceIDs(in: snapshot)
        awaitingWorkspaceMount.remove(workstreamID)
        tabSnapshots.removeValue(forKey: workstreamID)
        pendingActiveTabs.removeValue(forKey: workstreamID)
        openTabsByWorkstream.removeValue(forKey: workstreamID)
        WorkspaceTabSnapshotStore.remove(for: workstreamID)
        if let runner = quickActionRunners.removeValue(forKey: workstreamID) {
            runner.cancel()
        }
        // Remove agent surface
        removeSurface(for: workstreamID)
        // Build a set of all possible derived IDs and remove matches
        var derivedIDs = Set<UUID>()
        for prefix in ["terminal", "browser", "agent-browser", "env-setup", "env-run"] {
            for i in 0 ... 99 {
                derivedIDs.insert(derivedUUID(from: workstreamID, salt: "\(prefix)-\(i)"))
            }
        }
        derivedIDs.formUnion(recordedSurfaceIDs)
        derivedIDs.formUnion(surfaceParams.compactMap { $0.value.workstreamID == workstreamID ? $0.key : nil })
        for id in derivedIDs {
            if surfaces[id] != nil { removeSurface(for: id) }
            if webViews[id] != nil { removeWebView(for: id) }
        }
    }

    func removeProjectRootSurface(for projectID: UUID) {
        closeTerminal(for: ProjectTerminal.surfaceID(for: projectID))
    }

    /// UI close is destructive. Dropping a client during app shutdown or a shell exit is not.
    func closeTerminal(for id: UUID) {
        let path = surfaceParams[id]?.terminalTmuxPath
        if terminalTmux == nil, surfaceParams[id] == nil { closedDuringDiscovery.insert(id) }
        removeSurface(for: id)
        if let path { endTerminalSession(id, tmuxPath: path) }
    }

    private func endTerminalSession(_ id: UUID, tmuxPath: String) {
        guard closingTerminals.insert(id).inserted else { return }
        Task {
            await Task.detached {
                TerminalSession.close(id, tmuxPath: tmuxPath)
            }.value
            closingTerminals.remove(id)
        }
    }

    // MARK: - Project terminal monitoring

    func projectTerminalInfo(for projectID: UUID, isOpen: Bool, isActive: Bool = false) -> SidebarProjectTerminal? {
        guard isOpen else { return nil }
        return SidebarProjectTerminal(
            projectID: projectID,
            surfaceID: ProjectTerminal.surfaceID(for: projectID),
            detectedCLI: projectTerminalAgents[projectID],
            terminalTitle: projectTerminalTitles[projectID],
            isActive: isActive
        )
    }

    func registerProjectTerminal(projectID: UUID, surfaceID: UUID) {
        trackedProjectTerminals[projectID] = surfaceID
        guard !isRunningXCTest(), projectTerminalMonitorTask == nil else { return }
        projectTerminalMonitorTask = Task { [weak self] in
            while !Task.isCancelled {
                guard self?.trackedProjectTerminals.isEmpty == false else { break }
                await self?.refreshProjectTerminalAgents()
                do {
                    try await Task.sleep(for: .seconds(2))
                } catch {
                    break
                }
            }
        }
    }

    func setProjectTerminalState(for projectID: UUID, title: String?, detectedCLI: CodingCLI?) {
        let trimmed = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let trimmed, !trimmed.isEmpty {
            projectTerminalTitles[projectID] = trimmed
        } else {
            projectTerminalTitles.removeValue(forKey: projectID)
        }
        if let detectedCLI {
            projectTerminalAgents[projectID] = detectedCLI
        } else {
            projectTerminalAgents.removeValue(forKey: projectID)
        }
    }

    private func clearProjectTerminalTracking(for projectID: UUID) {
        trackedProjectTerminals.removeValue(forKey: projectID)
        projectTerminalRefreshID &+= 1
        projectTerminalTitles.removeValue(forKey: projectID)
        projectTerminalAgents.removeValue(forKey: projectID)
        if trackedProjectTerminals.isEmpty {
            projectTerminalMonitorTask?.cancel()
            projectTerminalMonitorTask = nil
            projectTerminalRefreshDebounceTask?.cancel()
            projectTerminalRefreshDebounceTask = nil
        }
    }

    private func handleProjectTerminalTitleChanged(_ title: String?, for surfaceID: UUID) {
        // Title notifications queued before close must not repopulate a closed terminal.
        guard let projectID = trackedProjectTerminals.first(where: { $0.value == surfaceID })?.key else { return }

        let trimmed = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let trimmed, !trimmed.isEmpty {
            if projectTerminalTitles[projectID] != trimmed {
                projectTerminalTitles[projectID] = trimmed
            }
        } else {
            projectTerminalTitles.removeValue(forKey: projectID)
        }
        scheduleProjectTerminalAgentRefresh()
    }

    private func handleProjectTerminalActivity(for surfaceID: UUID) {
        guard trackedProjectTerminals.values.contains(surfaceID) else { return }
        scheduleProjectTerminalAgentRefresh()
    }

    private func scheduleProjectTerminalAgentRefresh() {
        guard !isRunningXCTest(), !trackedProjectTerminals.isEmpty else { return }
        projectTerminalRefreshDebounceTask?.cancel()
        projectTerminalRefreshDebounceTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(300))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            await self?.refreshProjectTerminalAgents()
        }
    }

    private func refreshProjectTerminalAgents() async {
        let projectIDBySurfaceID = Dictionary(uniqueKeysWithValues: trackedProjectTerminals.map { ($1, $0) })
        let targetIDs = Set(projectIDBySurfaceID.keys)
        guard !targetIDs.isEmpty else { return }

        // Periodic and activity-triggered scans can finish out of order.
        projectTerminalRefreshID &+= 1
        let refreshID = projectTerminalRefreshID
        let tmuxPath = targetIDs.compactMap { surfaceParams[$0]?.terminalTmuxPath }.first
        let detectedBySurface = await Task.detached(priority: .utility) {
            let sessions = tmuxPath.map { TerminalSession.discover(tmuxPath: $0) } ?? [:]
            return TerminalAgentDetector.detectAgentsBySurfaceID(
                targetSurfaceIDs: targetIDs, terminalPIDs: Set(targetIDs.compactMap { sessions[$0]?.panePID })
            )
        }.value
        guard !Task.isCancelled, refreshID == projectTerminalRefreshID else { return }

        var next: [UUID: CodingCLI] = [:]
        for (surfaceID, cli) in detectedBySurface {
            if let projectID = projectIDBySurfaceID[surfaceID],
               trackedProjectTerminals[projectID] == surfaceID
            {
                next[projectID] = cli
            }
        }
        if projectTerminalAgents != next {
            projectTerminalAgents = next
        }
    }

    private func handleSurfaceClosed(_ closedView: TerminalView, exitCode: Int32? = nil) {
        guard let (id, _) = surfaces.first(where: { $0.value === closedView }) else { return }
        if let workstreamID = closedView.workstreamID {
            BrowserBridge.browserControl.invalidate(workstreamID: workstreamID, surfaceID: id)
        }
        guard failedSurfaces[id] == nil else { return }
        if backgroundAttachments.contains(id) {
            discardAttachment(for: id)
            return
        }

        // Check if the surface died immediately after creation (launch failure).
        let diedImmediately: Bool
        if let created = creationTimes[id] {
            let age = Date().timeIntervalSince(created)
            // The age of a reattached tmux client says nothing about the age of its shell.
            let normalShellExit = surfaceParams[id]?.terminalTmuxPath != nil && (exitCode ?? 0) == 0
            diedImmediately = !normalShellExit && age < Self.healthCheckWindow
            if diedImmediately {
                logger.error("Surface \(id, privacy: .public) died after \(String(format: "%.1f", age), privacy: .public)s, treating as launch failure")
            }
        } else {
            diedImmediately = false
        }

        if respawnableIDs.contains(id) {
            // If the surface died immediately, show error state instead of respawning in a loop.
            if diedImmediately {
                let command = surfaceParams[id]?.command ?? "(default shell)"
                failedSurfaces[id] = command
                objectWillChange.send()
                return
            }

            guard !respawning.contains(id) else {
                logger.detailed("Skipping concurrent respawn for surface \(id)")
                return
            }
            guard let params = surfaceParams[id],
                  let app = TerminalApp.shared.app else { return }

            respawning.insert(id)
            surfaces.removeValue(forKey: id)
            let newView = TerminalView(app: app, workingDirectory: params.workingDirectory, command: params.command, initialInput: params.initialInput, environmentVars: params.environmentVars, waitAfterCommand: params.waitAfterCommand)
            newView.surfaceID = id
            newView.workstreamID = params.workstreamID
            surfaces[id] = newView
            respawning.remove(id)
            if newView.surface == nil {
                logger.error("Respawn failed for surface \(id, privacy: .public)")
                failedSurfaces[id] = params.command ?? "(default shell)"
            } else {
                creationTimes[id] = Date()
                logger.detailed("Respawned surface \(id)")
            }
            objectWillChange.send()
        } else if diedImmediately {
            // Terminal tab died immediately: show error instead of closing the tab.
            let command = surfaceParams[id]?.command ?? "(default shell)"
            failedSurfaces[id] = command
            objectWillChange.send()
        } else {
            let exitedWorkstreamID = surfaceParams[id]?.workstreamID
            removeSurface(for: id)
            if let exitedWorkstreamID {
                pruneExitedTabSurface(id, in: exitedWorkstreamID)
            }
            NotificationCenter.default.post(name: .terminalTabExited, object: id)
        }
    }

    // MARK: - Text injection

    /// Returns true if a live terminal surface exists for the given ID.
    func hasSurface(for id: UUID) -> Bool {
        surfaces[id]?.surface != nil
    }

    func updateRestartImpact(verifiedTerminals: Set<UUID>) -> UpdateRestartImpact {
        var impact = UpdateRestartImpact()
        for (id, view) in surfaces {
            guard let surface = view.surface, !ghostty_surface_process_exited(surface) else { continue }
            if surfaceParams[id]?.terminalTmuxPath != nil {
                if !verifiedTerminals.contains(id) { impact.hasOtherTerminalJobs = true }
            } else if let params = surfaceParams[id], params.workstreamID == id, params.command != nil {
                impact.activeAgents.insert(id)
                if params.isTmuxAgent { impact.tmuxAgents.insert(id) }
            } else if ghostty_surface_needs_confirm_quit(surface) {
                impact.hasOtherTerminalJobs = true
            }
        }
        return impact
    }

    /// Attention can borrow the running Coding Agent, but must never launch a
    /// shell, replace its launch parameters, or attach a different terminal.
    func existingAgentView(for workstreamID: UUID) -> TerminalView? {
        guard failedSurfaces[workstreamID] == nil,
              let view = surfaces[workstreamID], view.workstreamID == workstreamID,
              surfaceParams[workstreamID]?.command != nil,
              let surface = view.surface, !ghostty_surface_process_exited(surface)
        else { return nil }
        return view
    }

    #if DEBUG
        private var testSurfaceIDs: Set<UUID> = []

        /// Injects a surface entry for testing cache lifecycle, occlusion, and eviction without requiring Ghostty GPU initialization.
        func registerTestSurface(for id: UUID) {
            testSurfaceIDs.insert(id)
        }
    #endif

    func browserCallerWorkstream(marker: UUID) -> UUID? {
        let matches = surfaceParams.filter { id, params in
            let owner = params.workstreamID
            guard !params.isTmuxAgent, params.environmentVars[ProjectTerminal.surfaceIDEnvVar] == marker.uuidString,
                  params.environmentVars["DY_WORKSTREAM_ID"] == owner.uuidString.lowercased(),
                  id == owner || tabSnapshots[owner]?.tabs.contains(.terminal(id)) == true,
                  surfaces[id]?.workstreamID == owner, let surface = surfaces[id]?.surface else { return false }
            return !ghostty_surface_process_exited(surface)
        }
        return matches.count == 1 ? matches.first?.value.workstreamID : nil
    }

    /// Start a real PTY even when no SwiftUI workspace is mounted. A second request
    /// sees the same surface synchronously, before either caller waits for Chromium.
    func agentBrowserSurface(
        for workstreamID: UUID, directory: String, executable: String?, port: Int, allowCreation: Bool
    ) throws -> (AgentBrowserSurface, created: Bool) {
        guard let executable, FileManager.default.isExecutableFile(atPath: executable) else {
            throw BrowserPreviewError.notInstalled
        }
        guard (1 ... 65535).contains(port) else { throw BrowserPreviewError.outsidePreview }
        var snapshot = tabSnapshots[workstreamID] ?? startupWorkspaceTabState(
            snapshot: nil, persistedSnapshot: WorkspaceTabSnapshotStore.load(for: workstreamID)
        )
        let id = try snapshot.agentBrowserTab()
        guard id != workstreamID, !snapshot.tabs.contains(.terminal(id)) else { throw BrowserPreviewError.changed }
        guard !surfaceParams.contains(where: { key, params in
            key != id && params.workstreamID == workstreamID && params.environmentVars["TERMINAL_BROWSER_NO_MERGE"] == "1"
        }) else { throw BrowserPreviewError.ambiguous }
        let created = surfaces[id] == nil
        if created {
            var isDirectory: ObjCBool = false
            guard allowCreation, let app = TerminalApp.shared.app,
                  FileManager.default.fileExists(atPath: directory, isDirectory: &isDirectory), isDirectory.boolValue
            else { throw BrowserPreviewError.changed }
            let view = surface(
                for: id, workstreamID: workstreamID, app: app, workingDirectory: directory,
                command: terminalBrowserLaunchCommand(path: executable, url: "http://localhost:\(port)/"),
                environmentVars: terminalBrowserEnvironment(surfaceID: id), waitAfterCommand: false
            )
            guard view.surface != nil else {
                removeSurface(for: id)
                throw BrowserPreviewError.notOpen
            }
            view.notifySizeChanged(view.bounds.size)
            view.setFocused(false)
            view.setVisible(false)
            if tabSnapshots[workstreamID] == nil { awaitingWorkspaceMount.insert(workstreamID) }
            tabSnapshots[workstreamID] = snapshot
            updateOpenTabs(for: workstreamID, from: snapshot)
            WorkspaceTabSnapshotStore.save(snapshot, for: workstreamID)
            NotificationCenter.default.post(name: .agentBrowserAdded, object: workstreamID, userInfo: ["surfaceID": id])
        }
        let source = try AgentBrowserSource.selectSurface(for: workstreamID, executable: executable, tabs: snapshot.tabs) {
            isLiveBrowserSurface($0, in: workstreamID)
        }
        guard let createdAt = creationTimes[id] else { throw BrowserPreviewError.changed }
        return (.init(source: source, createdAt: createdAt, previewPort: port), created)
    }

    func isLiveBrowserSurface(_ id: UUID, in workstreamID: UUID) -> Bool {
        guard let view = surfaces[id], view.workstreamID == workstreamID,
              let params = surfaceParams[id], params.workstreamID == workstreamID,
              params.environmentVars[ProjectTerminal.surfaceIDEnvVar] == id.uuidString,
              let surface = view.surface else { return false }
        return !ghostty_surface_process_exited(surface)
    }

    /// Returns true if a terminal view is tracked in the cache for the given ID.
    func isSurfaceCached(for id: UUID) -> Bool {
        #if DEBUG
            if testSurfaceIDs.contains(id) { return true }
        #endif
        return surfaces[id] != nil
    }

    /// Send text to a terminal surface as if it were typed. Returns true if delivered.
    @discardableResult
    func sendText(to surfaceID: UUID, text: String) -> Bool {
        guard let view = surfaces[surfaceID],
              let surface = view.inputSurface else { return false }
        text.withCString { ptr in
            ghostty_surface_text(surface, ptr, UInt(text.utf8.count))
        }
        return true
    }

    // MARK: - Workspace tab snapshots

    func openTabs(for workstreamID: UUID) -> [SidebarWorkstreamTab] {
        openTabsByWorkstream[workstreamID] ?? []
    }

    /// Use the same tab identity and label that the sidebar presents, including
    /// snapshots seeded before a workstream's first visit.
    func terminalTab(for surfaceID: UUID, in workstreamID: UUID) -> SidebarWorkstreamTab? {
        openTabs(for: workstreamID).first { $0.id == surfaceID && $0.kind != .browser }
    }

    /// Only reveal a live console. A click must never start a script or shell.
    func requestTerminalAlert(_ id: UUID, in workstreamID: UUID) -> Bool {
        guard id != workstreamID, surfaces[id]?.workstreamID == workstreamID, hasSurface(for: id) else { return false }
        if let tab = terminalTab(for: id, in: workstreamID) {
            requestActiveTab(tab.tab, for: workstreamID)
        } else {
            guard existingRunConsole(id, in: workstreamID) != nil else { return false }
            requestedRunConsole[workstreamID] = id
        }
        return true
    }

    func existingRunConsole(_ id: UUID, in workstreamID: UUID) -> TerminalView? {
        guard id != workstreamID, terminalTab(for: id, in: workstreamID) == nil,
              let params = surfaceParams[id], params.workstreamID == workstreamID, params.command != nil,
              let view = surfaces[id], view.hasLiveSurface else { return nil }
        return view
    }

    func consumeRunConsoleRequest(for workstreamID: UUID) -> UUID? {
        requestedRunConsole.removeValue(forKey: workstreamID)
    }

    func seedPersistedTabSnapshots(for workstreamIDs: Set<UUID>, defaults: UserDefaults = .standard) {
        let persisted = WorkspaceTabSnapshotStore.loadAll(defaults: defaults)
        for workstreamID in workstreamIDs {
            // Never overwrite live in-memory snapshots; restoreTabSnapshot reconciles against live surfaces.
            guard tabSnapshots[workstreamID] == nil else { continue }
            updateOpenTabs(for: workstreamID, from: persisted[workstreamID])
        }
    }

    func requestActiveTab(_ tab: WorkspaceTab, for workstreamID: UUID) {
        pendingActiveTabs[workstreamID] = tab
        if var snapshot = tabSnapshots[workstreamID], snapshot.tabs.contains(tab) {
            snapshot.activeTab = tab
            tabSnapshots[workstreamID] = snapshot
            updateOpenTabs(for: workstreamID, from: snapshot)
        } else if let existing = openTabsByWorkstream[workstreamID] {
            let updated = existing.map { item in
                SidebarWorkstreamTab(
                    id: item.id,
                    tab: item.tab,
                    kind: item.kind,
                    title: item.title,
                    detail: item.detail,
                    isActive: item.tab == tab
                )
            }
            if updated != existing {
                openTabsByWorkstream[workstreamID] = updated
            }
        }
        NotificationCenter.default.post(
            name: .selectWorkspaceTab,
            object: workstreamID,
            userInfo: ["tab": tab]
        )
    }

    func pendingActiveTab(for workstreamID: UUID) -> WorkspaceTab? {
        pendingActiveTabs[workstreamID]
    }

    func clearPendingActiveTab(for workstreamID: UUID) {
        pendingActiveTabs.removeValue(forKey: workstreamID)
    }

    func saveTabSnapshot(for workstreamID: UUID, snapshot: WorkspaceTabSnapshot) {
        awaitingWorkspaceMount.remove(workstreamID)
        tabSnapshots[workstreamID] = snapshot
        updateOpenTabs(for: workstreamID, from: snapshot)
    }

    func restoreTabSnapshot(for workstreamID: UUID) -> WorkspaceTabSnapshot? {
        guard let snapshot = tabSnapshots[workstreamID] else { return nil }
        if awaitingWorkspaceMount.contains(workstreamID) { return snapshot }
        var liveSurfaceIDs = Set(surfaces.keys)
        if let pendingTab = pendingActiveTabs[workstreamID] {
            switch pendingTab {
            case let .terminal(id), let .agentBrowser(id):
                liveSurfaceIDs.insert(id)
            case .info, .agent, .browser:
                break
            }
        }
        return snapshot.reconciled(liveSurfaceIDs: liveSurfaceIDs)
    }

    func updateBackgroundTerminalTitle(_ title: String?, for surfaceID: UUID) {
        for (workstreamID, var snapshot) in tabSnapshots {
            guard snapshot.tabs.contains(.terminal(surfaceID)) || snapshot.tabs.contains(.agentBrowser(surfaceID)) else {
                continue
            }
            guard snapshot.terminalTitles[surfaceID] != title else { return }
            snapshot.terminalTitles[surfaceID] = title
            tabSnapshots[workstreamID] = snapshot
            updateOpenTabs(for: workstreamID, from: snapshot)
            return
        }
    }

    func updateBackgroundBrowserTitle(_ title: String?, for tabID: UUID) {
        for (workstreamID, var snapshot) in tabSnapshots {
            guard snapshot.tabs.contains(.browser(tabID)) else { continue }
            guard snapshot.browserTitles[tabID] != title else { return }
            snapshot.browserTitles[tabID] = title
            tabSnapshots[workstreamID] = snapshot
            updateOpenTabs(for: workstreamID, from: snapshot)
            return
        }
    }

    func removeTabSnapshot(for workstreamID: UUID) {
        awaitingWorkspaceMount.remove(workstreamID)
        tabSnapshots.removeValue(forKey: workstreamID)
        pendingActiveTabs.removeValue(forKey: workstreamID)
        openTabsByWorkstream.removeValue(forKey: workstreamID)
        WorkspaceTabSnapshotStore.remove(for: workstreamID)
    }

    func pruneExitedTabSurface(_ surfaceID: UUID, in workstreamID: UUID) {
        guard let snapshot = tabSnapshots[workstreamID],
              let updated = snapshot.removingTerminalSurface(surfaceID)
        else { return }
        tabSnapshots[workstreamID] = updated
        WorkspaceTabSnapshotStore.save(updated, for: workstreamID)
        updateOpenTabs(for: workstreamID, from: updated)
    }

    private func updateOpenTabs(for workstreamID: UUID, from snapshot: WorkspaceTabSnapshot?) {
        let next = snapshot?.sidebarOpenTabs() ?? []
        if next.isEmpty {
            if openTabsByWorkstream[workstreamID] != nil {
                openTabsByWorkstream.removeValue(forKey: workstreamID)
            }
        } else if openTabsByWorkstream[workstreamID] != next {
            openTabsByWorkstream[workstreamID] = next
        }
    }
}
