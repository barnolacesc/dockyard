// ABOUTME: Glanceable overview of current work across every Dockyard project.
// ABOUTME: Prioritizes workstreams that need input, then groups active, review, and ready work.

import SwiftUI

struct UnreadCountBadge: View {
    let count: Int
    var compact = false
    var tint: Color = DesignColor.statusWarning
    var foreground: Color = DesignColor.badgeForeground

    var body: some View {
        Text("\(count)")
            .font(.system(size: compact ? 9 : 10, weight: .bold, design: .rounded))
            .tabularNumbers()
            .foregroundStyle(foreground)
            .padding(.horizontal, compact ? 4 : 6)
            .padding(.vertical, compact ? 1 : 2)
            .background(tint, in: Capsule())
    }
}

struct SidebarAttentionButton: View {
    @Environment(\.controlSize) private var controlSize
    let attentionCount: Int
    var hasWaiting: Bool = true
    let isSelected: Bool
    var compact = false
    var onJump: (() -> Void)?
    let action: () -> Void

    private var badge: some View {
        UnreadCountBadge(
            count: attentionCount,
            compact: true,
            tint: hasWaiting ? DesignColor.statusWarning : DesignColor.statusSuccess
        )
        .fixedSize()
    }

    private var jumpLabel: String {
        hasWaiting
            ? NSLocalizedString("Agents waiting on you (⌘⇧A to jump)", comment: "Status strip waiting count tooltip")
            : NSLocalizedString("Workstreams finished while you were away (⌘⇧A to jump)", comment: "Status strip finished count tooltip")
    }

    var body: some View {
        HStack(spacing: 0) {
            Button(action: action) {
                HStack(spacing: 4) {
                    Image(systemName: isSelected ? "tray.fill" : "tray")
                        .font(.system(size: controlSize == .large ? 15 : 12, weight: .medium))
                    if !compact {
                        Text("Attention")
                            .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                            .lineLimit(1)
                    }
                    if attentionCount > 0, onJump == nil { badge }
                }
                .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
                .padding(.horizontal, compact ? 3 : 5)
                .frame(minWidth: controlSize == .large ? 40 : 26, minHeight: controlSize == .large ? 40 : 26)
                .background(isSelected ? Color.accentColor.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: DesignRadius.sm))
            }
            .pressable()
            .hoverHighlight(radius: DesignRadius.sm)
            .help("Attention")
            .accessibilityLabel("Attention")
            .accessibilityValue(attentionCount > 0 ? String(format: NSLocalizedString("%d need attention", comment: "Current agents waiting for attention count"), attentionCount) : "")

            if attentionCount > 0, let onJump {
                Button(action: onJump) {
                    badge.frame(minWidth: 24, minHeight: 26).contentShape(Rectangle())
                }
                .pressable()
                .hoverHighlight(radius: DesignRadius.sm)
                .help(jumpLabel)
                .accessibilityLabel(jumpLabel)
            }
        }
    }
}

enum AttentionCategory: Int, CaseIterable, Identifiable {
    case needsYou, justFinished, inProgress, review, ready
    var id: Int {
        rawValue
    }

    static func category(for workstream: Workstream, state: AgentState?, unread: Set<UUID>) -> Self? {
        guard workstream.stage != .done else { return nil }
        switch state {
        case .waiting: return .needsYou
        case .working: return .inProgress
        case .idle, nil:
            if unread.contains(workstream.id) { return .justFinished }
            return workstream.stage == .review ? .review : .ready
        }
    }

    static func counts(in projects: [Project], states: [UUID: AgentState], unread: Set<UUID>) -> (waiting: Int, finished: Int) {
        var waiting = 0
        var finished = 0
        for workstream in projects.lazy.flatMap(\.workstreams) {
            switch category(for: workstream, state: states[workstream.id], unread: unread) {
            case .needsYou: waiting += 1
            case .justFinished: finished += 1
            default: break
            }
        }
        return (waiting, finished)
    }

    var title: LocalizedStringKey {
        switch self {
        case .needsYou: "Needs you"
        case .justFinished: "Just finished"
        case .inProgress: "In progress"
        case .review: "In review"
        case .ready: "Ideas & ready"
        }
    }

    var summaryTitle: LocalizedStringKey {
        switch self {
        case .needsYou: "Waiting"
        case .justFinished: "Finished"
        case .inProgress: "Working"
        case .review: "Review"
        case .ready: "Ready"
        }
    }

    var systemImage: String {
        switch self {
        case .needsYou: "exclamationmark.bubble.fill"
        case .justFinished: "checkmark.circle.fill"
        case .inProgress: "bolt.fill"
        case .review: "arrow.triangle.pull"
        case .ready: "lightbulb.fill"
        }
    }

    var tint: Color {
        switch self {
        case .needsYou: DesignColor.statusWarning
        case .justFinished: DesignColor.statusSuccess
        case .inProgress: DesignColor.statusInfo
        case .review: DesignColor.statusMerged
        case .ready: .secondary
        }
    }

    var sectionDescription: LocalizedStringKey {
        switch self {
        case .needsYou: "Waiting for your input or approval."
        case .justFinished: "Completed while you were away."
        case .inProgress: "Coding Agents working right now."
        case .review: "Workstreams ready to review."
        case .ready: "Ideas and workstreams ready to continue."
        }
    }
}

struct AttentionWorkstream: Identifiable, Equatable {
    let id: UUID
    let projectName: String
    let projectColor: ProjectColor?
    let workstreamName: String
    let lastAccessedAt: Date
    let category: AttentionCategory
    let codingCLI: CodingCLI
    let taskDescription: String?
    let isMuted: Bool
    var displayName: String {
        taskDescription ?? workstreamName
    }

    static func grouped(
        projects: [Project],
        states: [UUID: AgentState],
        tools: ToolStatus,
        globalCLI: String,
        unread: Set<UUID> = [],
        muted: Set<UUID> = [],
        taskDescription: (String?) -> String?
    ) -> [AttentionCategory: [Self]] {
        let rows: [Self] = projects.flatMap { project in
            project.workstreams.compactMap { workstream in
                guard let category = AttentionCategory.category(for: workstream, state: states[workstream.id], unread: unread) else { return nil }
                return Self(
                    id: workstream.id,
                    projectName: project.name,
                    projectColor: project.color,
                    workstreamName: workstream.name,
                    lastAccessedAt: workstream.lastAccessedAt,
                    category: category,
                    codingCLI: tools.resolvedCodingCLI(
                        storedValue: effectiveCodingCLIRaw(workstream: workstream.codingCLI, global: globalCLI)
                    ),
                    taskDescription: taskDescription(workstream.worktreePath),
                    isMuted: muted.contains(workstream.id)
                )
            }
        }
        return Dictionary(grouping: rows, by: \.category).mapValues { group in
            group.sorted {
                if $0.lastAccessedAt != $1.lastAccessedAt { return $0.lastAccessedAt > $1.lastAccessedAt }
                return $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
            }
        }
    }
}

struct AttentionView: View {
    let projects: [Project]
    let onSelectWorkstream: (UUID) -> Void
    @EnvironmentObject private var agentStateStore: AgentStateStore
    @EnvironmentObject private var appEnv: AppEnvironment
    @ObservedObject private var attentionNotifier = AgentAttentionNotifier.shared
    @AppStorage("dockyard.codingCLI") private var globalCodingCLIRaw: String = ""
    @AppStorage(DesktopNotificationPreferences.modeKey) private var notificationModeRaw: String = DesktopNotificationMode.all.rawValue

    @State private var compactHeader = false

    private var isDesktopNotificationsOff: Bool {
        (DesktopNotificationMode(rawValue: notificationModeRaw) ?? .all) == .off
    }

    var body: some View {
        let groups = AttentionWorkstream.grouped(
            projects: projects, states: agentStateStore.states, tools: appEnv.toolStatus,
            globalCLI: globalCodingCLIRaw, unread: attentionNotifier.unreadCompletedWorkstreamIDs,
            muted: attentionNotifier.mutedWorkstreamIDs, taskDescription: appEnv.taskDescription(for:)
        )
        let waiting = groups[.needsYou, default: []]
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                header(waiting: waiting, finishedCount: groups[.justFinished, default: []].count)
                if groups.isEmpty {
                    emptyState
                } else {
                    summary(groups)
                    ForEach(AttentionCategory.allCases) { category in
                        let rows = groups[category, default: []]
                        if !rows.isEmpty { workspaceSection(category, workstreams: rows) }
                    }
                }
            }
            .frame(maxWidth: 840, alignment: .leading)
            .padding(.horizontal, 28)
            .padding(.vertical, 18)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onGeometryChange(for: Bool.self, of: { $0.size.width < 800 }) { compactHeader = $0 }
        .onChange(of: waiting) { _, rows in AttentionPanelController.shared.update(rows) }
        .onDisappear { AttentionPanelController.shared.dismiss() }
    }

    private func header(waiting: [AttentionWorkstream], finishedCount: Int) -> some View {
        let layout = compactHeader
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
            : AnyLayout(HStackLayout(spacing: 14))
        return layout {
            heading(waitingCount: waiting.count, attentionCount: waiting.count + finishedCount)
            AttentionBrowserLauncher(waiting: waiting)
                .fixedSize()
        }
    }

    private func heading(waitingCount: Int, attentionCount: Int) -> some View {
        HStack(alignment: .top, spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: DesignRadius.lg, style: .continuous)
                    .fill(Color.accentColor.opacity(0.12))
                Image(systemName: "rectangle.3.group.bubble.fill")
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
            }
            .frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text("Dockyard overview").font(.title2.weight(.semibold))
                    if attentionCount > 0 {
                        UnreadCountBadge(
                            count: attentionCount,
                            tint: waitingCount > 0 ? DesignColor.statusWarning : DesignColor.statusSuccess
                        )
                    }
                    notificationButton
                }
                Text("See what needs you, what just finished, and what is moving. Press ⌘⇧A to jump to the next workstream needing attention.")
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 16)
        }
    }

    @ViewBuilder
    private var notificationButton: some View {
        if isDesktopNotificationsOff {
            Button {
                notificationModeRaw = DesktopNotificationMode.all.rawValue
            } label: {
                Label("Notifications Off", systemImage: "bell.slash")
            }
            .buttonStyle(.bordered)
            .help(NSLocalizedString("Click to re-enable desktop notifications", comment: "Attention view enable notifications tooltip"))
        } else {
            Button {
                NotificationCenter.default.post(name: .openSettings, object: nil)
            } label: {
                Image(systemName: "bell.badge")
            }
            .buttonStyle(.bordered)
            .help(NSLocalizedString("Notification Settings…", comment: "Attention view notification settings tooltip"))
            .accessibilityLabel(Text("Notification Settings…"))
        }
    }

    private func summary(_ groups: [AttentionCategory: [AttentionWorkstream]]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 138), spacing: 10)], spacing: 10) {
            ForEach(AttentionCategory.allCases) { category in
                HStack(spacing: 10) {
                    Image(systemName: category.systemImage)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(category.tint)
                        .frame(width: 30, height: 30)
                        .background(category.tint.opacity(0.11), in: RoundedRectangle(cornerRadius: DesignRadius.sm, style: .continuous))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(groups[category, default: []].count)").font(.headline.monospacedDigit())
                        Text(category.summaryTitle).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(10)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: DesignRadius.lg, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: DesignRadius.lg, style: .continuous).strokeBorder(category.tint.opacity(0.12)) }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(DesignColor.statusSuccess)
            Text("Nothing on deck").font(.headline)
            Text("Create a workstream and it will appear here as part of your Dockyard overview.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 72)
    }

    private func workspaceSection(_ category: AttentionCategory, workstreams: [AttentionWorkstream]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(category.title).font(.headline)
                Text(category.sectionDescription).font(.caption).foregroundStyle(.secondary)
                Spacer()
                if category == .justFinished {
                    Button("Mark all read") { attentionNotifier.markAllCompletedRead() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
                Text("\(workstreams.count)").font(.caption.monospacedDigit()).foregroundStyle(.tertiary)
            }
            VStack(spacing: 1) {
                ForEach(workstreams) { workstream in
                    workspaceRow(workstream)
                    if workstream.id != workstreams.last?.id { Divider().padding(.leading, 62) }
                }
            }
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: DesignRadius.xl, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: DesignRadius.xl, style: .continuous).strokeBorder(.primary.opacity(0.07)) }
        }
    }

    private func workspaceRow(_ workstream: AttentionWorkstream) -> some View {
        Button { onSelectWorkstream(workstream.id) } label: {
            HStack(spacing: 14) {
                Image(systemName: workstream.category.systemImage)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(workstream.category.tint)
                    .frame(width: 40, height: 40)
                    .background(workstream.category.tint.opacity(0.11), in: RoundedRectangle(cornerRadius: DesignRadius.md, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        CodingCLIIcon(cli: workstream.codingCLI, size: 11, useBrandColor: true)
                        Text(workstream.displayName).font(.body.weight(.semibold)).foregroundStyle(.primary).lineLimit(1)
                        if workstream.isMuted {
                            Image(systemName: "bell.slash")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .help(NSLocalizedString("Notifications muted for this workstream", comment: "Workstream muted tooltip"))
                        }
                    }
                    HStack(spacing: 5) {
                        if let color = workstream.projectColor {
                            Circle()
                                .fill(color.swiftUIColor)
                                .frame(width: 6, height: 6)
                        }
                        Text(workstream.projectName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 12)
                Text(workstream.lastAccessedAt, style: .relative)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.tertiary)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.quaternary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pressable()
        .hoverHighlight(radius: DesignRadius.lg)
        .accessibilityHint(NSLocalizedString("Open workstream", comment: "Attention row accessibility hint"))
    }
}
