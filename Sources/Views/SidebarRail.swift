// ABOUTME: Compact collapsed sidebar rail for project/workstream navigation.
// ABOUTME: Shows projects as numbers, selected project workstreams as letters, and compact status.

import SwiftUI

struct SidebarRailStatus: Equatable {
    var agentState: AgentState? = nil
    var dirtyCount: Int = 0
    var hasUnreadCompletion: Bool = false
}

func sidebarRailProjectLabel(at index: Int) -> String {
    "\(index + 1)"
}

func sidebarRailProjectLabel(for project: Project, at index: Int) -> String {
    if let icon = project.displayIcon {
        return icon
    }
    return sidebarRailProjectLabel(at: index)
}

func sidebarRailWorkstreamLabel(at index: Int) -> String {
    let alphabet = Array("abcdefghijklmnopqrstuvwxyz")
    guard index >= 0 else { return "" }
    if index < alphabet.count {
        return String(alphabet[index])
    }
    let first = alphabet[(index / alphabet.count) - 1]
    let second = alphabet[index % alphabet.count]
    return "\(first)\(second)"
}

func sidebarRailSortedProjects(_ projects: [Project]) -> [Project] {
    projects
}

func sidebarRailSortedWorkstreams(_ workstreams: [Workstream]) -> [Workstream] {
    workstreams
}

func sidebarRailProjectStatus(
    for project: Project,
    agentStatesByWorkstreamID: [UUID: AgentState],
    dirtyCountsByWorkstreamID: [UUID: Int],
    unreadWorkstreamIDs: Set<UUID> = []
) -> SidebarRailStatus {
    SidebarRailStatus(
        agentState: sidebarProjectAgentState(for: project, states: agentStatesByWorkstreamID),
        dirtyCount: project.workstreams.reduce(0) { $0 + max(0, dirtyCountsByWorkstreamID[$1.id] ?? 0) },
        hasUnreadCompletion: project.workstreams.contains { unreadWorkstreamIDs.contains($0.id) }
    )
}

func sidebarRailWorkstreamStatus(
    for workstream: Workstream,
    agentStatesByWorkstreamID: [UUID: AgentState],
    dirtyCountsByWorkstreamID: [UUID: Int],
    unreadWorkstreamIDs: Set<UUID> = []
) -> SidebarRailStatus {
    SidebarRailStatus(
        agentState: agentStatesByWorkstreamID[workstream.id],
        dirtyCount: max(0, dirtyCountsByWorkstreamID[workstream.id] ?? 0),
        hasUnreadCompletion: unreadWorkstreamIDs.contains(workstream.id)
    )
}

/// Both sidebar modes surface requests for input ahead of ongoing work.
func sidebarProjectAgentState(for project: Project, states: [UUID: AgentState]) -> AgentState? {
    var result: AgentState?
    for workstream in project.workstreams {
        switch states[workstream.id] {
        case .waiting: return .waiting
        case .working: result = .working
        case .idle: if result == nil { result = .idle }
        case nil: break
        }
    }
    return result
}

struct SidebarRail: View {
    @Binding var projects: [Project]
    @Binding var selection: SidebarSelection?
    @ObservedObject var appUpdater: AppUpdater
    let onExpand: () -> Void
    let onAddExistingDirectory: () -> Void
    let onCreateNewProject: () -> Void
    var onSetProjectColor: ((UUID, ProjectColor?) -> Void)? = nil
    var onSetProjectIcon: ((UUID, String?) -> Void)? = nil
    var onDeleteProject: ((UUID) -> Void)? = nil
    var openProjectTerminalIDs: Set<UUID> = []
    var projectActiveTabs: [UUID: ProjectTab] = [:]
    var onOpenProjectTerminal: (UUID) -> Void = { _ in }
    var selectedUsageProvider: UsageMeterProvider = .claude
    var availableUsageProviders: [UsageMeterProvider] = [.claude]

    @EnvironmentObject private var appEnv: AppEnvironment
    @EnvironmentObject private var surfaceCache: TerminalSurfaceCache
    @EnvironmentObject private var agentStateStore: AgentStateStore
    @EnvironmentObject private var activityTracker: WorkstreamActivityTracker
    @EnvironmentObject private var usageStore: ClaudeUsageStore
    @EnvironmentObject private var codexUsageStore: CodexUsageStore
    @EnvironmentObject private var agyUsageStore: AgyUsageStore
    @ObservedObject private var attentionNotifier = AgentAttentionNotifier.shared
    @AppStorage(CaffeinateMode.storageKey) private var caffeinateMode: String = CaffeinateMode.off.rawValue
    @State private var projectForIconPicker: Project?

    private var currentCaffeinateMode: CaffeinateMode {
        CaffeinateMode(rawValue: caffeinateMode) ?? .off
    }

    private var sortedProjects: [Project] {
        sidebarRailSortedProjects(projects)
    }

    private var selectedProjectID: UUID? {
        switch selection {
        case let .project(id):
            return id
        case let .workstream(workstreamID):
            return projects.first { $0.workstreams.contains { $0.id == workstreamID } }?.id
        case .attention, .settings, .help, nil:
            return nil
        }
    }

    private var selectedWorkstreamID: UUID? {
        selection?.workstreamID
    }

    var body: some View {
        let counts = AttentionCategory.counts(in: projects, states: agentStateStore.states, unread: attentionNotifier.unreadCompletedWorkstreamIDs)
        let currentAttentionCount = counts.waiting + counts.finished
        VStack(spacing: 0) {
            ScrollView {
                LazyVStack(spacing: 7) {
                    ForEach(Array(sortedProjects.enumerated()), id: \.element.id) { index, project in
                        let isSelectedProject = project.id == selectedProjectID
                        let projectStatus = isSelectedProject ? SidebarRailStatus() : status(for: project)

                        RailProjectTile(
                            label: sidebarRailProjectLabel(for: project, at: index),
                            icon: project.displayIcon,
                            tooltip: projectTooltip(project),
                            isSelected: isSelectedProject,
                            status: projectStatus,
                            projectColor: project.color,
                            onSelect: { selection = .project(project.id) },
                            onSetIcon: { newIcon in
                                onSetProjectIcon?(project.id, newIcon)
                            },
                            onSetColor: { newColor in
                                onSetProjectColor?(project.id, newColor)
                            },
                            onOpenInFinder: {
                                NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: project.directory)
                            },
                            onOpenInTerminal: {
                                openDirectoryInTerminal(project.directory)
                            },
                            onOpenIconPicker: {
                                projectForIconPicker = project
                            },
                            onDelete: {
                                onDeleteProject?(project.id)
                            }
                        )

                        if isSelectedProject {
                            if let terminal = surfaceCache.projectTerminalInfo(
                                for: project.id,
                                isOpen: openProjectTerminalIDs.contains(project.id),
                                isActive: selection == .project(project.id) && projectActiveTabs[project.id] == .terminal
                            ) {
                                RailProjectTerminalTile(
                                    terminal: terminal,
                                    onSelect: { onOpenProjectTerminal(project.id) }
                                )
                            }
                            let sortedWorkstreams = sidebarRailSortedWorkstreams(project.workstreams)
                            ForEach(Array(sortedWorkstreams.enumerated()), id: \.element.id) { workstreamIndex, workstream in
                                RailWorkstreamTile(
                                    label: sidebarRailWorkstreamLabel(at: workstreamIndex),
                                    tooltip: workstreamTooltip(workstream),
                                    isSelected: workstream.id == selectedWorkstreamID,
                                    status: status(for: workstream),
                                    onSelect: { selection = .workstream(workstream.id) }
                                )
                            }
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.top, 4)
                .padding(.bottom, 8)
            }

            Spacer(minLength: 8)

            SidebarUsageMeter(
                style: .compact,
                selectedProvider: selectedUsageProvider,
                availableProviders: availableUsageProviders
            )
            .padding(.horizontal, 8)
            .padding(.bottom, selectedUsageStoreHasData ? 10 : 0)

            VStack(spacing: 8) {
                caffeinateButton

                SidebarAttentionButton(
                    attentionCount: currentAttentionCount,
                    hasWaiting: counts.waiting > 0,
                    isSelected: selection == .attention,
                    compact: true
                ) {
                    selection = .attention
                }
                .controlSize(.large)

                updateButton

                Menu {
                    Button("Add Existing Directory…", action: onAddExistingDirectory)
                    Button("Create New Project…", action: onCreateNewProject)
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 16, weight: .medium))
                        .frame(minWidth: 40, minHeight: 40)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help(NSLocalizedString("Add project", comment: "Collapsed sidebar add project button tooltip"))
                .accessibilityLabel("Add project")
                .tourAnchor(.newProjectButton)

                Button {
                    NotificationCenter.default.post(name: .openSettings, object: nil)
                } label: {
                    Image(systemName: "gear")
                        .font(.system(size: 15, weight: .medium))
                        .frame(minWidth: 40, minHeight: 40)
                }
                .pressable()
                .help(NSLocalizedString("Settings", comment: "Collapsed sidebar settings button tooltip"))
                .accessibilityLabel("Settings")

                Button(action: onExpand) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .medium))
                        .frame(width: 40, height: 30)
                }
                .pressable()
                .hoverHighlight()
                .help("Expand sidebar")
                .accessibilityLabel("Expand sidebar")
            }
            .padding(.bottom, 8)
        }
        .frame(width: 60)
        .sheet(item: $projectForIconPicker) { project in
            ProjectIconPickerSheet(
                project: project,
                onSave: { newIcon in
                    onSetProjectIcon?(project.id, newIcon)
                    projectForIconPicker = nil
                },
                onCancel: {
                    projectForIconPicker = nil
                }
            )
        }
    }

    private var selectedUsageStoreHasData: Bool {
        switch selectedUsageProvider {
        case .claude:
            return usageStore.hasAnyData
        case .codex:
            return codexUsageStore.hasAnyData
        case .agy:
            return agyUsageStore.hasAnyData
        }
    }

    private var caffeinateButton: some View {
        Button(action: cycleCaffeinate) {
            Image(systemName: currentCaffeinateMode == .off ? "cup.and.saucer" : "cup.and.saucer.fill")
                .font(.system(size: 15, weight: .medium))
                .frame(minWidth: 40, minHeight: 40)
        }
        .pressable()
        .foregroundStyle(caffeinateForeground)
        .help(caffeinateTooltip)
        .accessibilityLabel(Text("Keep Mac awake"))
        .contextMenu {
            ForEach(CaffeinateMode.allCases) { mode in
                Button {
                    caffeinateMode = mode.rawValue
                } label: {
                    HStack {
                        Text(mode.displayName)
                        if currentCaffeinateMode == mode {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        }
    }

    private var caffeinateForeground: Color {
        switch currentCaffeinateMode {
        case .off:
            .secondary
        case .whileAgentsWork:
            Color.accentColor
        case .always:
            DesignColor.statusWarning
        }
    }

    private var caffeinateTooltip: String {
        String(
            format: NSLocalizedString("Keep Mac awake: %@ (click to cycle)", comment: "Caffeinate toggle tooltip; %@ is mode name"),
            currentCaffeinateMode.displayName
        )
    }

    private func cycleCaffeinate() {
        caffeinateMode = currentCaffeinateMode.next.rawValue
    }

    @ViewBuilder
    private var updateButton: some View {
        if appUpdater.isChecking || appUpdater.isUpdating || appUpdater.isPreparingRestart {
            ProgressView()
                .controlSize(.small)
                .frame(minWidth: 40, minHeight: 40)
        } else if appUpdater.isUpdateReady {
            Button(action: { appUpdater.restartToApplyUpdate(environment: appEnv, cache: surfaceCache) }) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Color.accentColor)
                    .frame(minWidth: 40, minHeight: 40)
            }
            .pressable()
            .accessibilityLabel("Restart to Apply")
            .help(NSLocalizedString("Restart Dockyard to apply the installed update", comment: "Collapsed sidebar update restart tooltip"))
        } else if appUpdater.hasUpdate {
            Button(action: { appUpdater.applyUpdate() }) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                        .frame(minWidth: 40, minHeight: 40)
                    if appUpdater.commitsAhead > 0 {
                        UnreadCountBadge(count: appUpdater.commitsAhead, compact: true)
                            .offset(x: 4, y: -2)
                    }
                }
            }
            .pressable()
            .help(appUpdater.availableReleaseTag != nil
                ? String(format: NSLocalizedString("Install %@ and rebuild", comment: "Collapsed sidebar update button tooltip with release tag"), appUpdater.availableReleaseTag!)
                : NSLocalizedString("Pull latest changes from main and rebuild", comment: "Collapsed sidebar update button tooltip"))
            .accessibilityLabel("Install in Background")
            .accessibilityValue(appUpdater.updateSummary)
        } else {
            Button(action: { appUpdater.checkForUpdates() }) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 14, weight: .medium))
                    .frame(minWidth: 40, minHeight: 40)
            }
            .pressable()
            .foregroundStyle(.secondary)
            .help(NSLocalizedString("Check for updates", comment: "Collapsed sidebar update check button tooltip"))
            .accessibilityLabel("Check for updates")
        }
    }

    private func status(for project: Project) -> SidebarRailStatus {
        sidebarRailProjectStatus(
            for: project,
            agentStatesByWorkstreamID: agentStatesByWorkstreamID(in: project.workstreams),
            dirtyCountsByWorkstreamID: dirtyCountsByWorkstreamID(in: project.workstreams),
            unreadWorkstreamIDs: attentionNotifier.unreadCompletedWorkstreamIDs
        )
    }

    private func status(for workstream: Workstream) -> SidebarRailStatus {
        sidebarRailWorkstreamStatus(
            for: workstream,
            agentStatesByWorkstreamID: agentStatesByWorkstreamID(in: [workstream]),
            dirtyCountsByWorkstreamID: [workstream.id: dirtyCount(for: workstream)],
            unreadWorkstreamIDs: attentionNotifier.unreadCompletedWorkstreamIDs
        )
    }

    private func agentStatesByWorkstreamID(in workstreams: [Workstream]) -> [UUID: AgentState] {
        Dictionary(uniqueKeysWithValues: workstreams.compactMap { workstream in
            guard let state = agentStateStore.agentState(for: workstream.id) else { return nil }
            return (workstream.id, state)
        })
    }

    private func dirtyCountsByWorkstreamID(in workstreams: [Workstream]) -> [UUID: Int] {
        Dictionary(uniqueKeysWithValues: workstreams.map { ($0.id, dirtyCount(for: $0)) })
    }

    private func dirtyCount(for workstream: Workstream) -> Int {
        guard let path = workstream.worktreePath else { return 0 }
        return appEnv.worktreeState(for: path).uncommittedCount
    }

    private func projectDirectoryName(_ project: Project) -> String {
        let name = URL(fileURLWithPath: project.directory).lastPathComponent
        return name.isEmpty ? project.name : name
    }

    private func projectTooltip(_ project: Project) -> String {
        let base = projectDirectoryName(project)
        guard let terminal = surfaceCache.projectTerminalInfo(
            for: project.id,
            isOpen: openProjectTerminalIDs.contains(project.id),
            isActive: selection == .project(project.id) && projectActiveTabs[project.id] == .terminal
        ) else {
            return base
        }
        return "\(base)\n\(terminal.displayTitle)"
    }

    private func workstreamTooltip(_ workstream: Workstream) -> String {
        let base = appEnv.branchName(for: workstream.worktreePath) ?? "dy/\(workstream.name)"
        let openTabs = surfaceCache.openTabs(for: workstream.id)
        guard !openTabs.isEmpty else { return base }
        return "\(base)\n\(openTabs.map(\.title).joined(separator: " · "))"
    }
}

private struct RailProjectTile: View {
    let label: String
    var icon: String? = nil
    let tooltip: String
    let isSelected: Bool
    let status: SidebarRailStatus
    let projectColor: ProjectColor?
    let onSelect: () -> Void
    var onSetIcon: ((String?) -> Void)? = nil
    var onSetColor: ((ProjectColor?) -> Void)? = nil
    var onOpenInFinder: (() -> Void)? = nil
    var onOpenInTerminal: (() -> Void)? = nil
    var onOpenIconPicker: (() -> Void)? = nil
    var onDelete: (() -> Void)? = nil

    var body: some View {
        RailTile(
            label: label,
            icon: icon,
            tooltip: tooltip,
            isSelected: isSelected,
            isWorkstream: false,
            status: status,
            tint: projectColor?.swiftUIColor,
            onSelect: onSelect
        )
        .contextMenu {
            Button {
                onOpenInFinder?()
            } label: {
                Label("Reveal in Finder", systemImage: "folder")
            }
            Button {
                onOpenInTerminal?()
            } label: {
                Label("Open in External Terminal", systemImage: "terminal")
            }
            Divider()
            Menu("Project Color") {
                Button {
                    onSetColor?(nil)
                } label: {
                    Label("No Color", systemImage: projectColor == nil ? "checkmark.circle.fill" : "circle")
                }
                Divider()
                ForEach(ProjectColor.allCases) { color in
                    Button {
                        onSetColor?(color)
                    } label: {
                        Label {
                            Text(color.localizedName)
                        } icon: {
                            Image(systemName: projectColor == color ? "checkmark.circle.fill" : "circle.fill")
                                .foregroundStyle(color.swiftUIColor)
                        }
                    }
                }
            }
            Menu("Project Icon") {
                Button {
                    onSetIcon?(nil)
                } label: {
                    Label("No Icon", systemImage: icon == nil ? "checkmark" : "")
                }
                Divider()
                ForEach(ProjectIconCatalog.quickPicks, id: \.self) { item in
                    Button {
                        onSetIcon?(item)
                    } label: {
                        HStack {
                            Text(item)
                            if icon == item {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
                Divider()
                Button {
                    onOpenIconPicker?()
                } label: {
                    Label("Choose Icon…", systemImage: "ellipsis")
                }
            }
            if onDelete != nil {
                Divider()
                Button(role: .destructive) {
                    onDelete?()
                } label: {
                    Label("Remove Project", systemImage: "trash")
                }
            }
        }
    }
}

private struct RailProjectTerminalTile: View {
    let terminal: SidebarProjectTerminal
    let onSelect: () -> Void

    private var tileShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: DesignRadius.md, style: .continuous)
    }

    private var tooltipText: String {
        if let detail = terminal.tooltipDetail, !detail.isEmpty {
            return "\(terminal.displayTitle)\n\(detail)"
        }
        return terminal.displayTitle
    }

    var body: some View {
        Button(action: onSelect) {
            Group {
                if let cli = terminal.detectedCLI {
                    CodingCLIIcon(cli: cli, size: 13, useBrandColor: true)
                } else {
                    Image(systemName: "terminal")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(terminal.isActive ? Color.accentColor : .secondary)
                }
            }
            .frame(width: 36, height: 28)
            .background(terminal.isActive ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.05), in: tileShape)
            .overlay {
                if terminal.isActive {
                    tileShape.stroke(Color.accentColor, lineWidth: 1.5)
                }
            }
            .frame(minWidth: 40, minHeight: 32)
            .contentShape(Rectangle())
        }
        .pressable()
        .help(tooltipText)
        .accessibilityLabel(Text("\(NSLocalizedString("Project Terminal", comment: "Collapsed sidebar project terminal accessibility label")): \(terminal.displayTitle)"))
    }
}

private struct RailWorkstreamTile: View {
    let label: String
    let tooltip: String
    let isSelected: Bool
    let status: SidebarRailStatus
    let onSelect: () -> Void

    var body: some View {
        RailTile(
            label: label,
            icon: nil,
            tooltip: tooltip,
            isSelected: isSelected,
            isWorkstream: true,
            status: status,
            tint: nil,
            onSelect: onSelect
        )
    }
}

private struct RailTile: View {
    let label: String
    var icon: String? = nil
    let tooltip: String
    let isSelected: Bool
    let isWorkstream: Bool
    let status: SidebarRailStatus
    let tint: Color?
    let onSelect: () -> Void

    private var tileShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: DesignRadius.md, style: .continuous)
    }

    private var foreground: Color {
        if isWorkstream, isSelected { return .accentColor }
        if let tint { return tint }
        return isSelected ? .primary : .secondary
    }

    private var background: Color {
        if isWorkstream, isSelected { return Color.accentColor.opacity(0.18) }
        if let tint { return tint.opacity(isSelected ? 0.22 : 0.10) }
        return isSelected ? Color.primary.opacity(0.08) : Color.clear
    }

    private var outline: Color {
        tint ?? Color.accentColor
    }

    var body: some View {
        Button(action: onSelect) {
            ZStack(alignment: .topTrailing) {
                Group {
                    if let icon, !icon.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        ProjectIconView(icon: icon, size: 14, foreground: foreground)
                    } else {
                        Text(label)
                            .font(.system(size: isWorkstream ? 13 : 14, weight: .semibold, design: .rounded))
                            .tabularNumbers()
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .foregroundStyle(foreground)
                    }
                }
                .frame(width: 36, height: 32)
                .background(background, in: tileShape)
                .overlay {
                    if isSelected {
                        tileShape.stroke(outline, lineWidth: 1.5)
                    }
                }

                if status.hasUnreadCompletion && status.agentState != .waiting && status.agentState != .working {
                    Circle()
                        .fill(DesignColor.statusSuccess)
                        .frame(width: 7, height: 7)
                        .offset(x: 3, y: -2)
                } else {
                    ActivityIndicator(state: status.agentState, isPathValid: true)
                        .offset(x: 5, y: -4)
                }

                if status.dirtyCount > 0 {
                    Text("\(status.dirtyCount)")
                        .font(.system(size: 8, weight: .bold, design: .rounded))
                        .tabularNumbers()
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .padding(.horizontal, 3)
                        .frame(minWidth: 13, minHeight: 13)
                        .background(Color.secondary.opacity(0.85), in: Capsule())
                        .offset(x: 4, y: 21)
                }
            }
            .frame(minWidth: 40, minHeight: 40)
            .contentShape(Rectangle())
        }
        .pressable()
        .help(tooltip)
        .accessibilityLabel(tooltip)
    }
}
