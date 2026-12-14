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

private enum AttentionCategory: Int, CaseIterable, Identifiable {
    case needsYou, justFinished, inProgress, review, ready
    var id: Int {
        rawValue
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

private struct AttentionWorkstream: Identifiable {
    let id: UUID
    let projectName: String
    let projectColor: ProjectColor?
    let workstreamName: String
    let lastAccessedAt: Date
    let category: AttentionCategory
    var codingCLI: CodingCLI = .claude
    var isMuted: Bool = false
}

struct AttentionView: View {
    let projects: [Project]
    let onSelectWorkstream: (UUID) -> Void
    @EnvironmentObject private var agentStateStore: AgentStateStore
    @EnvironmentObject private var appEnv: AppEnvironment
    @ObservedObject private var attentionNotifier = AgentAttentionNotifier.shared
    @AppStorage("dockyard.codingCLI") private var globalCodingCLIRaw: String = ""
    @AppStorage(DesktopNotificationPreferences.modeKey) private var notificationModeRaw: String = DesktopNotificationMode.all.rawValue

    private var currentWorkstreams: [AttentionWorkstream] {
        projects.flatMap { project in
            project.workstreams.compactMap { workstream in
                guard workstream.stage != .done else { return nil }
                let resolvedCodingCLI = appEnv.toolStatus.resolvedCodingCLI(
                    storedValue: effectiveCodingCLIRaw(workstream: workstream.codingCLI, global: globalCodingCLIRaw)
                )
                let displayName = appEnv.taskDescription(for: workstream.worktreePath) ?? workstream.name
                return AttentionWorkstream(
                    id: workstream.id,
                    projectName: project.name,
                    projectColor: project.color,
                    workstreamName: displayName,
                    lastAccessedAt: workstream.lastAccessedAt,
                    category: category(for: workstream),
                    codingCLI: resolvedCodingCLI,
                    isMuted: attentionNotifier.isMuted(workstreamID: workstream.id)
                )
            }
        }
    }

    private var waitingCount: Int {
        workstreams(in: .needsYou).count
    }

    private var finishedUnreadCount: Int {
        workstreams(in: .justFinished).count
    }

    private var attentionCount: Int {
        waitingCount + finishedUnreadCount
    }

    private var isDesktopNotificationsOff: Bool {
        (DesktopNotificationMode(rawValue: notificationModeRaw) ?? .all) == .off
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                header
                if currentWorkstreams.isEmpty {
                    emptyState
                } else {
                    summary
                    ForEach(AttentionCategory.allCases) { category in
                        let rows = workstreams(in: category)
                        if !rows.isEmpty { workspaceSection(category, workstreams: rows) }
                    }
                }
            }
            .frame(maxWidth: 840, alignment: .leading)
            .padding(32)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var header: some View {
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
                }
                Text("See what needs you, what just finished, and what is moving. Press ⌘⇧A to jump to the next workstream needing attention.")
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 16)
            HStack(spacing: 8) {
                if finishedUnreadCount > 0 {
                    Button("Mark all read") {
                        attentionNotifier.markAllCompletedRead()
                    }
                    .buttonStyle(.bordered)
                }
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
        }
    }

    private var summary: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 138), spacing: 10)], spacing: 10) {
            ForEach(AttentionCategory.allCases) { category in
                HStack(spacing: 10) {
                    Image(systemName: category.systemImage)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(category.tint)
                        .frame(width: 30, height: 30)
                        .background(category.tint.opacity(0.11), in: RoundedRectangle(cornerRadius: DesignRadius.sm, style: .continuous))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(workstreams(in: category).count)").font(.headline.monospacedDigit())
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
                        Text(workstream.workstreamName).font(.body.weight(.semibold)).foregroundStyle(.primary).lineLimit(1)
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

    private func workstreams(in category: AttentionCategory) -> [AttentionWorkstream] {
        currentWorkstreams.filter { $0.category == category }.sorted {
            if $0.lastAccessedAt != $1.lastAccessedAt { return $0.lastAccessedAt > $1.lastAccessedAt }
            return $0.workstreamName.localizedCaseInsensitiveCompare($1.workstreamName) == .orderedAscending
        }
    }

    private func category(for workstream: Workstream) -> AttentionCategory {
        switch agentStateStore.agentState(for: workstream.id) {
        case .waiting:
            return .needsYou
        case .working:
            return .inProgress
        case .idle, nil:
            if attentionNotifier.unreadCompletedWorkstreamIDs.contains(workstream.id) {
                return .justFinished
            }
            return workstream.stage == .review ? .review : .ready
        }
    }
}
