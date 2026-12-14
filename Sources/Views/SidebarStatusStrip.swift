// ABOUTME: Status strip at the bottom of the sidebar: provider usage meters with current and
// ABOUTME: weekly windows plus a thin project/workstream/PR count line.

import SwiftUI

struct SidebarStatusStrip: View {
    let projectCount: Int
    let workstreamCount: Int
    let openPRCount: Int
    var waitingCount: Int = 0
    var unreadCompletedCount: Int = 0
    var projects: [Project] = []
    var onSelectWorkstream: (UUID) -> Void = { _ in }
    var onJumpToAttention: (() -> Void)? = nil
    let isAttentionSelected: Bool
    let onShowAttention: () -> Void
    var selectedUsageProvider: UsageMeterProvider = .claude
    var availableUsageProviders: [UsageMeterProvider] = [.claude]
    var onPreviousUsageProvider: () -> Void = {}
    var onNextUsageProvider: () -> Void = {}

    @AppStorage(CaffeinateMode.storageKey) private var caffeinateMode: String = CaffeinateMode.off.rawValue
    @AppStorage(DesktopNotificationPreferences.modeKey) private var notificationModeRaw: String = DesktopNotificationMode.all.rawValue
    @AppStorage(DesktopNotificationPreferences.deliveryKey) private var notificationDeliveryRaw: String = DesktopNotificationDelivery.automatic.rawValue
    @ObservedObject private var companionServer = CompanionServer.shared
    @ObservedObject private var attentionNotifier = AgentAttentionNotifier.shared
    @State private var showingCompanionPairing: Bool = false
    @State private var showingNotificationsPopover: Bool = false

    private var currentCaffeinateMode: CaffeinateMode {
        CaffeinateMode(rawValue: caffeinateMode) ?? .off
    }

    private var currentNotificationMode: DesktopNotificationMode {
        DesktopNotificationMode(rawValue: notificationModeRaw) ?? .all
    }

    private var currentNotificationDelivery: DesktopNotificationDelivery {
        DesktopNotificationDelivery(rawValue: notificationDeliveryRaw) ?? .automatic
    }

    private var totalActionableCount: Int {
        waitingCount + unreadCompletedCount
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SidebarUsageMeter(
                style: .expanded,
                selectedProvider: selectedUsageProvider,
                availableProviders: availableUsageProviders,
                onPreviousProvider: onPreviousUsageProvider,
                onNextProvider: onNextUsageProvider
            )
            countsLine
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
        .tourAnchor(.sidebarStatusStrip)
    }

    // MARK: - Counts

    private var countsLine: some View {
        ViewThatFits(in: .horizontal) {
            summary(compact: false)
            summary(compact: true)
            VStack(alignment: .leading, spacing: 2) {
                totals
                tools(compact: true)
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
    }

    private func summary(compact: Bool) -> some View {
        HStack(spacing: 4) {
            totals
            tools(compact: compact)
        }
    }

    private func tools(compact: Bool) -> some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)
            SidebarAttentionButton(
                attentionCount: totalActionableCount,
                hasWaiting: waitingCount > 0,
                isSelected: isAttentionSelected,
                compact: compact,
                onJump: onJumpToAttention,
                action: onShowAttention
            )
            notificationsToggle
            companionToggle
            caffeinateToggle
        }
    }

    private var totals: some View {
        HStack(spacing: 5) {
            countItem(systemImage: "folder", count: projectCount)
            countItem(systemImage: "rectangle.stack", count: workstreamCount)
            if openPRCount > 0 {
                countItem(systemImage: "arrow.triangle.pull", count: openPRCount)
            }
        }
    }

    private var notificationsToggle: some View {
        Button {
            showingNotificationsPopover.toggle()
        } label: {
            Image(systemName: notificationIconName)
                .font(.system(size: 13))
                .frame(width: 26, height: 26)
        }
        .pressable()
        .foregroundStyle(notificationForeground)
        .help(notificationTooltip)
        .accessibilityLabel(Text("Desktop notifications"))
        .popover(isPresented: $showingNotificationsPopover, arrowEdge: .trailing) {
            DesktopNotificationPopoverView(
                projects: projects,
                onSelectWorkstream: onSelectWorkstream,
                onOpenSettings: {
                    NotificationCenter.default.post(name: .openSettings, object: nil)
                },
                onDismiss: {
                    showingNotificationsPopover = false
                }
            )
        }
        .contextMenu {
            ForEach(DesktopNotificationMode.allCases) { mode in
                Button {
                    notificationModeRaw = mode.rawValue
                } label: {
                    HStack {
                        Text(mode.displayName)
                        if currentNotificationMode == mode {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
            Divider()
            Button("Send Test Notification") {
                attentionNotifier.sendTestNotification()
            }
            .disabled(currentNotificationMode == .off)
            Button("Notification Settings…") {
                NotificationCenter.default.post(name: .openSettings, object: nil)
            }
        }
    }

    private var notificationIconName: String {
        switch currentNotificationMode {
        case .off:
            "bell.slash"
        case .waitingOnly:
            "bell"
        case .all:
            totalActionableCount > 0 ? "bell.badge.fill" : "bell.fill"
        }
    }

    private var notificationForeground: Color {
        if currentNotificationMode == .off {
            return .secondary
        }
        if currentNotificationDelivery == .systemOnly && attentionNotifier.authorizationState.isSystemBlocked {
            return DesignColor.statusWarning
        }
        if totalActionableCount > 0 {
            return waitingCount > 0 ? DesignColor.statusWarning : DesignColor.statusSuccess
        }
        return Color.accentColor
    }

    private var notificationTooltip: String {
        String(
            format: NSLocalizedString("Desktop notifications: %@ (click to manage)", comment: "Notifications toggle tooltip; %@ is mode name"),
            currentNotificationMode.displayName
        )
    }

    private var companionToggle: some View {
        Button {
            showingCompanionPairing.toggle()
        } label: {
            Image(systemName: "iphone.gen3")
                .font(.system(size: 13))
                .frame(width: 26, height: 26)
        }
        .pressable()
        .foregroundStyle(companionForeground)
        .help(companionTooltip)
        .accessibilityLabel(Text("Mobile Companion"))
        .popover(isPresented: $showingCompanionPairing, arrowEdge: .trailing) {
            CompanionPairingView()
        }
    }

    private var companionForeground: Color {
        if !companionServer.isRunning {
            return .secondary
        }
        if companionServer.connectedClientsCount > 0 {
            return DesignColor.statusSuccess
        }
        return Color.accentColor
    }

    private var companionTooltip: String {
        if !companionServer.isRunning {
            return NSLocalizedString("Mobile Companion: Offline (click to pair)", comment: "")
        }
        if companionServer.connectedClientsCount > 0 {
            return String(
                format: NSLocalizedString("Mobile Companion: %d connected (click to manage)", comment: ""),
                companionServer.connectedClientsCount
            )
        }
        return NSLocalizedString("Mobile Companion: Online (click to pair)", comment: "")
    }

    private var caffeinateToggle: some View {
        Button(action: cycleCaffeinate) {
            Image(systemName: currentCaffeinateMode == .off ? "cup.and.saucer" : "cup.and.saucer.fill")
                .font(.system(size: 13))
                .frame(width: 26, height: 26)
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

    private func countItem(systemImage: String, count: Int) -> some View {
        HStack(spacing: 3) {
            Image(systemName: systemImage)
            Text("\(count)")
                .tabularNumbers()
        }
    }

    // MARK: - Formatting

    static func formatTokens(_ n: Int) -> String {
        if n >= 1_000_000 { return String(format: "%.1fM", Double(n) / 1_000_000) }
        if n >= 1000 { return "\(n / 1000)k" }
        return "\(n)"
    }

    static func formatDuration(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        let days = total / 86400
        let hours = (total % 86400) / 3600
        let minutes = (total % 3600) / 60
        if days > 0 { return "\(days)d \(hours)h" }
        if hours > 0 { return "\(hours)h \(minutes)m" }
        return "\(minutes)m"
    }
}

struct SidebarUsageMeter: View {
    enum Style {
        case expanded
        case compact
    }

    let style: Style
    var selectedProvider: UsageMeterProvider = .claude
    var availableProviders: [UsageMeterProvider] = [.claude]
    var onPreviousProvider: () -> Void = {}
    var onNextProvider: () -> Void = {}

    @EnvironmentObject private var usageStore: ClaudeUsageStore
    @EnvironmentObject private var codexUsageStore: CodexUsageStore
    @EnvironmentObject private var agyUsageStore: AgyUsageStore
    @AppStorage("dockyard.claudePlanTier") private var planTierRaw = ClaudePlanTier.none.rawValue

    private var planTier: ClaudePlanTier {
        ClaudePlanTier(rawValue: planTierRaw) ?? .none
    }

    /// Lime green for the weekly bar, to contrast with the orange 5-hour bar.
    private static let weeklyTint = Color(red: 0.62, green: 0.80, blue: 0.30)

    var body: some View {
        switch usageMeterDisplayState(selectedHasData: hasAnyData, providerCount: availableProviders.count) {
        case .hidden:
            EmptyView()
        case .placeholder:
            // The selected provider has no data yet but others exist. Keep the switcher visible
            // (expanded only — the compact rail has no switcher) so the user can cycle back.
            if style == .expanded {
                meterShell {
                    VStack(alignment: .leading, spacing: 4) {
                        expandedHeader
                        placeholderRow
                    }
                }
            }
        case .data:
            TimelineView(.periodic(from: .now, by: 30)) { context in
                meterShell {
                    if style == .expanded {
                        VStack(alignment: .leading, spacing: 4) {
                            expandedHeader
                            ViewThatFits(in: .horizontal) {
                                HStack(alignment: .top, spacing: 12) {
                                    windows(now: context.date)
                                }
                                VStack(spacing: 6) {
                                    windows(now: context.date)
                                }
                            }
                        }
                    } else {
                        VStack(spacing: 6) {
                            providerIcon
                            windows(now: context.date)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func windows(now: Date) -> some View {
        currentRow(now: now)
        weeklyRow(now: now)
    }

    /// Common interaction wrapper for the meter: tap to refresh, pointer cursor on hover, tooltip.
    private func meterShell(@ViewBuilder _ content: () -> some View) -> some View {
        content()
            .contentShape(Rectangle())
            .onTapGesture { refreshSelectedProvider() }
            .onHover { hovering in
                if hovering { NSCursor.pointingHand.push() } else { NSCursor.pop() }
            }
            .help(usageTooltip)
    }

    private var placeholderRow: some View {
        HStack(spacing: 6) {
            if isRefreshingSelectedProvider {
                ProgressView()
                    .controlSize(.small)
                    .scaleEffect(0.7)
                Text("Fetching usage…")
            } else {
                Text("No usage data — tap to refresh")
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(.tertiary)
    }

    private var isRefreshingSelectedProvider: Bool {
        switch selectedProvider {
        case .claude:
            return usageStore.isRefreshing
        case .codex:
            return codexUsageStore.isRefreshing
        case .agy:
            return agyUsageStore.isRefreshing
        }
    }

    private var providerIcon: some View {
        CodingCLIIcon(cli: selectedProvider.codingCLI, size: 14, useBrandColor: true)
    }

    private var expandedHeader: some View {
        // Give the provider name and logo priority over the generic usage heading.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 2) {
                Label("Usage", systemImage: "gauge.with.needle.fill")
                Spacer(minLength: 2)
                providerSwitcher
            }
            HStack(spacing: 2) {
                Image(systemName: "gauge.with.needle.fill").accessibilityLabel("Usage")
                Spacer(minLength: 2)
                providerSwitcher
            }
            providerSwitcher
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(.secondary)
    }

    private var providerSwitcher: some View {
        HStack(spacing: 0) {
            if availableProviders.count > 1 {
                usageProviderButton(systemImage: "chevron.left", label: NSLocalizedString("Previous usage meter", comment: "Usage meter previous provider button")) {
                    onPreviousProvider()
                }
            }
            HStack(spacing: 4) {
                providerIcon.accessibilityHidden(true)
                Text(selectedProvider.displayName)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            if availableProviders.count > 1 {
                usageProviderButton(systemImage: "chevron.right", label: NSLocalizedString("Next usage meter", comment: "Usage meter next provider button")) {
                    onNextProvider()
                }
            }
        }
    }

    private func usageProviderButton(systemImage: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 9, weight: .bold))
                .frame(width: 24, height: 24)
        }
        .pressable()
        .hoverHighlight(radius: DesignRadius.sm)
        .foregroundStyle(.secondary)
        .help(label)
        .accessibilityLabel(label)
    }

    private var hasAnyData: Bool {
        switch selectedProvider {
        case .claude:
            return usageStore.hasAnyData
        case .codex:
            return codexUsageStore.hasAnyData
        case .agy:
            return agyUsageStore.hasAnyData
        }
    }

    /// Current (5-hour) window. Prefers the real `/usage` figure, falls back to the estimate.
    private func currentRow(now: Date) -> UsageMeterRow? {
        switch selectedProvider {
        case .claude:
            return claudeCurrentRow(now: now)
        case .codex:
            return codexCurrentRow(now: now)
        case .agy:
            return agyCurrentRow(now: now)
        }
    }

    private func claudeCurrentRow(now: Date) -> UsageMeterRow {
        let label = NSLocalizedString("Current", comment: "Claude 5-hour usage window")
        if let session = usageStore.report?.session {
            return UsageMeterRow(
                headline: "\(session.percentUsed)%",
                label: label,
                tint: DesignColor.statusWarning,
                fraction: Double(session.percentUsed) / 100,
                subtitle: session.resetText.map(Self.resetsString),
                style: style
            )
        }
        let window = usageStore.snapshot.fiveHour
        return UsageMeterRow(
            headline: estimateHeadline(tokens: window.tokens, budget: planTier.fiveHourTokenBudget),
            label: label,
            tint: DesignColor.statusWarning,
            fraction: fraction(tokens: window.tokens, budget: planTier.fiveHourTokenBudget),
            subtitle: estimateResetSubtitle(window.resetAt, now: now),
            style: style
        )
    }

    /// Weekly (7-day) window. Prefers the real `/usage` figure, falls back to the estimate.
    private func weeklyRow(now: Date) -> UsageMeterRow? {
        switch selectedProvider {
        case .claude:
            return claudeWeeklyRow
        case .codex:
            return codexWeeklyRow(now: now)
        case .agy:
            return agyWeeklyRow(now: now)
        }
    }

    private var claudeWeeklyRow: UsageMeterRow {
        let label = NSLocalizedString("Weekly", comment: "Claude 7-day usage window")
        if let week = usageStore.report?.week {
            return UsageMeterRow(
                headline: "\(week.percentUsed)%",
                label: label,
                tint: Self.weeklyTint,
                fraction: Double(week.percentUsed) / 100,
                subtitle: week.resetText.map(Self.resetsString),
                style: style
            )
        }
        let window = usageStore.snapshot.sevenDay
        return UsageMeterRow(
            headline: estimateHeadline(tokens: window.tokens, budget: planTier.weeklyTokenBudget),
            label: label,
            tint: Self.weeklyTint,
            fraction: fraction(tokens: window.tokens, budget: planTier.weeklyTokenBudget),
            subtitle: NSLocalizedString("rolling 7 days", comment: "Claude weekly usage window"),
            style: style
        )
    }

    private func codexCurrentRow(now: Date) -> UsageMeterRow? {
        codexRow(
            window: codexUsageStore.report?.fiveHour,
            label: NSLocalizedString("Current", comment: "Codex 5-hour usage window"),
            tint: DesignColor.statusWarning,
            now: now
        )
    }

    private func codexWeeklyRow(now: Date) -> UsageMeterRow? {
        codexRow(
            window: codexUsageStore.report?.week,
            label: NSLocalizedString("Weekly", comment: "Codex weekly usage window"),
            tint: Self.weeklyTint,
            now: now
        )
    }

    private func codexRow(window: CodexUsageReport.Window?, label: String, tint: Color, now: Date) -> UsageMeterRow? {
        guard let window else { return nil }
        return UsageMeterRow(
            headline: "\(window.usedPercent)%",
            label: label,
            tint: tint,
            fraction: Double(window.usedPercent) / 100,
            subtitle: estimateResetSubtitle(window.resetsAt, now: now),
            style: style
        )
    }

    private func agyCurrentRow(now: Date) -> UsageMeterRow? {
        agyRow(
            window: agyUsageStore.report?.fiveHour,
            label: NSLocalizedString("Current", comment: "Antigravity 5-hour usage window"),
            tint: DesignColor.statusWarning,
            now: now
        )
    }

    private func agyWeeklyRow(now: Date) -> UsageMeterRow? {
        agyRow(
            window: agyUsageStore.report?.week,
            label: NSLocalizedString("Weekly", comment: "Antigravity weekly usage window"),
            tint: Self.weeklyTint,
            now: now
        )
    }

    private func agyRow(window: AgyUsageReport.Window?, label: String, tint: Color, now: Date) -> UsageMeterRow? {
        guard let window else { return nil }
        return UsageMeterRow(
            headline: "\(window.usedPercent)%",
            label: label,
            tint: tint,
            fraction: Double(window.usedPercent) / 100,
            subtitle: estimateResetSubtitle(window.resetsAt, now: now),
            style: style
        )
    }

    private func fraction(tokens: Int, budget: Int?) -> Double {
        guard let budget, budget > 0 else { return 0 }
        return min(1, Double(tokens) / Double(budget))
    }

    private func estimateHeadline(tokens: Int, budget: Int?) -> String {
        guard let budget, budget > 0 else { return SidebarStatusStrip.formatTokens(tokens) }
        return "\(Int((min(1, Double(tokens) / Double(budget)) * 100).rounded()))%"
    }

    private func estimateResetSubtitle(_ resetAt: Date?, now: Date) -> String? {
        guard let resetAt, resetAt > now else { return nil }
        return String(
            format: NSLocalizedString("resets in %@", comment: "usage window reset countdown"),
            SidebarStatusStrip.formatDuration(resetAt.timeIntervalSince(now))
        )
    }

    private static func resetsString(_ text: String) -> String {
        String(format: NSLocalizedString("resets %@", comment: "usage window reset time"), text)
    }

    private func refreshSelectedProvider() {
        switch selectedProvider {
        case .claude:
            usageStore.refresh(force: true)
        case .codex:
            codexUsageStore.refresh(force: true)
        case .agy:
            agyUsageStore.refresh(force: true)
        }
    }

    private var usageTooltip: String {
        switch selectedProvider {
        case .claude:
            return claudeUsageTooltip
        case .codex:
            return NSLocalizedString("Real usage from your Codex subscription. Click to refresh.", comment: "")
        case .agy:
            return NSLocalizedString("Real usage from Antigravity CLI /usage. Click to refresh.", comment: "")
        }
    }

    private var claudeUsageTooltip: String {
        if usageStore.report != nil {
            return NSLocalizedString("Real usage from Claude Code's /usage. Click to refresh.", comment: "")
        }
        let snap = usageStore.snapshot
        let five = String(format: NSLocalizedString("Last 5 hours: %@ tokens", comment: ""), SidebarStatusStrip.formatTokens(snap.fiveHour.tokens))
        let week = String(format: NSLocalizedString("Last 7 days: %@ tokens", comment: ""), SidebarStatusStrip.formatTokens(snap.sevenDay.tokens))
        let note = NSLocalizedString("Estimated from local Claude Code transcripts (CLI only, not your full account). Percentages are approximate.", comment: "")
        return "\(five)\n\(week)\n\(note)"
    }
}

/// One usage window, with the reset time shown in the expanded sidebar.
private struct UsageMeterRow: View {
    let headline: String
    let label: String
    let tint: Color
    let fraction: Double
    let subtitle: String?
    let style: SidebarUsageMeter.Style

    /// Shift toward red as the window approaches its limit.
    private var barTint: Color {
        fraction >= 0.9 ? DesignColor.statusError : tint
    }

    var body: some View {
        switch style {
        case .expanded:
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(label)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Text(headline)
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .tabularNumbers()
                }
                .lineLimit(1)
                UsageBar(fraction: fraction, tint: barTint)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 10))
                        .tabularNumbers()
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .compact:
            VStack(alignment: .center, spacing: 3) {
                Text(headline)
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .tabularNumbers()
                    .foregroundStyle(barTint)
                    .lineLimit(1)
                UsageBar(fraction: fraction, tint: barTint)
                    .frame(width: 42)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityValue(headline)
        }
    }
}

/// A rounded progress bar that fills from the leading edge to `fraction` (0...1).
private struct UsageBar: View {
    let fraction: Double
    let tint: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.1))
                Capsule()
                    .fill(tint)
                    .frame(width: max(0, geo.size.width * fraction))
            }
        }
        .frame(height: 6)
    }
}
