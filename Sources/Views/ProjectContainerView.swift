// ABOUTME: Container view for project detail area with tabs for Overview and Terminal.
// ABOUTME: Preserves the project terminal surface while allowing switching to the project overview.

import SwiftUI

enum ProjectTab: String, Codable, CaseIterable {
    case overview
    case terminal
}

/// A project is present while its terminal tab is open, including when Overview is selected.
@MainActor
final class ProjectTerminalTabs: ObservableObject {
    private static let key = "dockyard.projectTerminal.tabs"
    private let defaults: UserDefaults
    @Published private(set) var tabs: [UUID: ProjectTab] {
        didSet {
            if tabs.isEmpty {
                defaults.removeObject(forKey: Self.key)
            } else {
                defaults.set(try? JSONEncoder().encode(tabs), forKey: Self.key)
            }
        }
    }

    var openIDs: Set<UUID> {
        Set(tabs.keys)
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        tabs = SidebarPersistence.decode([UUID: ProjectTab].self, forKey: Self.key, defaults: defaults) ?? [:]
    }

    func close(_ id: UUID) {
        if tabs[id] != nil { tabs.removeValue(forKey: id) }
    }

    func select(_ tab: ProjectTab, for id: UUID) {
        guard tab != (tabs[id] ?? .overview) else { return }
        tabs[id] = tab
    }

    func retainProjects(_ ids: Set<UUID>) {
        guard !openIDs.isSubset(of: ids) else { return }
        tabs = tabs.filter { ids.contains($0.key) }
    }
}

struct ProjectContainerView: View {
    @Binding var project: Project
    @ObservedObject var projectTerminals: ProjectTerminalTabs
    let onSelectWorkstream: (UUID) -> Void
    let onRemoveWorkstream: (UUID) -> Void
    let onPurgeWorkstream: (UUID) -> Void
    let onProjectChanged: () -> Void

    @EnvironmentObject private var surfaceCache: TerminalSurfaceCache
    @ObservedObject private var attentionNotifier = AgentAttentionNotifier.shared

    private var activeTab: ProjectTab {
        get { projectTerminals.tabs[project.id] ?? .overview }
        nonmutating set { projectTerminals.select(newValue, for: project.id) }
    }

    private var isTerminalOpen: Bool {
        projectTerminals.tabs[project.id] != nil
    }

    private var surfaceID: UUID {
        ProjectTerminal.surfaceID(for: project.id)
    }

    var body: some View {
        VStack(spacing: 0) {
            tabBar

            Divider()

            switch activeTab {
            case .overview:
                ProjectOverviewView(
                    project: $project,
                    onSelectWorkstream: onSelectWorkstream,
                    onRemoveWorkstream: onRemoveWorkstream,
                    onPurgeWorkstream: onPurgeWorkstream,
                    onProjectChanged: onProjectChanged
                )
            case .terminal:
                PersistentTerminalView(
                    surfaceID: surfaceID,
                    workstreamID: project.id,
                    workingDirectory: project.directory,
                    isSelected: { [projectTerminals, id = project.id] in projectTerminals.tabs[id] == .terminal }
                )
            }
        }
        .onAppear {
            updateOcclusion()
        }
        .onDisappear {
            surfaceCache.updateOcclusion(visibleSurfaceIDs: [])
            attentionNotifier.clearVisibleMainWindowSurfaces(ownerID: project.id)
        }
        .onChange(of: activeTab) { _, _ in
            updateOcclusion()
        }
        .onReceive(NotificationCenter.default.publisher(for: .switchByNumber)) { notification in
            guard !GlobalTerminalWindowController.shared.isPanelKeyWindow else { return }
            guard let digit = notification.object as? Int else { return }
            if digit == 1 {
                activeTab = .overview
            } else if digit == 2 {
                activeTab = .terminal
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .toggleTerminal)) { _ in
            guard !GlobalTerminalWindowController.shared.isPanelKeyWindow else { return }
            activeTab = .terminal
        }
        .onReceive(NotificationCenter.default.publisher(for: .closeTerminal)) { _ in
            guard !GlobalTerminalWindowController.shared.isPanelKeyWindow else { return }
            if activeTab == .terminal {
                closeTerminal()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .prevTab)) { _ in
            guard !GlobalTerminalWindowController.shared.isPanelKeyWindow else { return }
            cycleTab()
        }
        .onReceive(NotificationCenter.default.publisher(for: .nextTab)) { _ in
            guard !GlobalTerminalWindowController.shared.isPanelKeyWindow else { return }
            cycleTab()
        }
    }

    private var tabBar: some View {
        let terminalInfo = surfaceCache.projectTerminalInfo(
            for: project.id,
            isOpen: isTerminalOpen,
            isActive: activeTab == .terminal
        )
        return HStack(spacing: 0) {
            ProjectTabButton(
                label: "Overview",
                icon: "info.circle",
                shortcut: "1",
                isActive: activeTab == .overview,
                onSelect: { activeTab = .overview },
                onClose: nil
            )

            if isTerminalOpen {
                ProjectTabButton(
                    labelText: terminalInfo?.detectedCLI?.displayName
                        ?? terminalInfo?.displayTitle
                        ?? NSLocalizedString("Terminal", comment: ""),
                    icon: "terminal",
                    cli: terminalInfo?.detectedCLI,
                    shortcut: "2",
                    isActive: activeTab == .terminal,
                    hasUnreadAlert: activeTab != .terminal && attentionNotifier.unreadTerminalSurfaceIDs.contains(surfaceID),
                    onSelect: { activeTab = .terminal },
                    onClose: { closeTerminal() }
                )
            }

            Spacer()

            TabBarActionButton(
                icon: "terminal",
                shortcut: "⌘T",
                tooltip: "New Terminal (⌘T)"
            ) {
                activeTab = .terminal
            }
            .shortcutHint(ShortcutHint(command: "T"))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 2)
        .background(.bar)
    }

    private func closeTerminal() {
        projectTerminals.close(project.id)
        surfaceCache.removeProjectRootSurface(for: project.id)
    }

    private func cycleTab() {
        guard isTerminalOpen else { return }
        activeTab = (activeTab == .overview) ? .terminal : .overview
    }

    private func updateOcclusion() {
        if isTerminalOpen, activeTab == .terminal {
            surfaceCache.updateOcclusion(visibleSurfaceIDs: [surfaceID])
            attentionNotifier.setVisibleMainWindowSurfaces([surfaceID], ownerID: project.id)
        } else {
            surfaceCache.updateOcclusion(visibleSurfaceIDs: [])
            attentionNotifier.setVisibleMainWindowSurfaces([], ownerID: project.id)
        }
    }
}

private struct ProjectTabButton: View {
    var label: LocalizedStringKey? = nil
    var labelText: String? = nil
    let icon: String
    var cli: CodingCLI? = nil
    var shortcut: String? = nil
    let isActive: Bool
    var hasUnreadAlert: Bool = false
    let onSelect: () -> Void
    var onClose: (() -> Void)?

    @State private var isHovering = false

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 4) {
                if let cli {
                    CodingCLIIcon(cli: cli, size: 11, useBrandColor: true)
                } else {
                    Image(systemName: icon)
                        .font(.system(size: 11))
                        .offset(y: 0.5)
                }
                Group {
                    if let labelText {
                        Text(labelText)
                    } else if let label {
                        Text(label)
                    }
                }
                .font(.system(size: 12, weight: isActive ? .semibold : .regular))
                .lineLimit(1)
                .truncationMode(.tail)
                if hasUnreadAlert {
                    Circle()
                        .fill(DesignColor.statusInfo)
                        .frame(width: 6, height: 6)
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
            .padding(.horizontal, DesignSpacing.md)
            .padding(.vertical, DesignSpacing.xs)
            .frame(minHeight: 40)
            .background(isActive ? Color.accentColor.opacity(0.15) : (isHovering ? Color.primary.opacity(0.05) : .clear))
            .clipShape(RoundedRectangle(cornerRadius: DesignRadius.md, style: .continuous))
            .foregroundStyle(isActive ? .primary : .secondary)
            .contentShape(Rectangle())
        }
        .pressable()
        .onHover { isHovering = $0 }
    }
}
