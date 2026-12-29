// ABOUTME: A quiet, on-demand comparison in Project Overview. No file contents or notifications.
// ABOUTME: Put actionable pairs first and keep maintenance-only and muted pairs accessible.

import SwiftUI

struct WorkstreamOverlapView: View {
    let project: OverlapProject
    @ObservedObject var mutes: OverlapMutes
    let onSelect: (UUID) -> Void

    @StateObject private var monitor = OverlapMonitor()

    private var expanded: Bool {
        if case .collapsed = monitor.phase { return false }
        return true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "square.on.square")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text("Shared files")
                    .fontWeight(.medium)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 4)
                if expanded {
                    if case .checking = monitor.phase {
                        ProgressView().controlSize(.small).accessibilityLabel("Comparing workstreams")
                    } else {
                        Button { monitor.refresh() } label: {
                            Label("Refresh", systemImage: "arrow.clockwise")
                        }
                        .accessibilityIdentifier("overlap.refresh")
                    }
                    Button("Hide comparison") { monitor.close() }
                        .accessibilityIdentifier("overlap.hide")
                } else {
                    Button("Compare workstreams") { monitor.open(project) }
                        .accessibilityHint("Check which active workstreams changed the same files.")
                        .accessibilityIdentifier("overlap.check")
                }
            }
            .controlSize(.small)
            .buttonStyle(.bordered)
            switch monitor.phase {
            case .collapsed: EmptyView()
            case .checking:
                note("Comparing workstreams")
            case .stale:
                note("Changes detected. Refresh to check the latest paths.")
            case .tooMany:
                note("This project has more than 24 active workstreams. Mark finished workstreams as done to compare the rest.")
            case .unavailable:
                note("Git couldn’t verify the project and its base branch. Check the repository and try again.")
            case let .ready(report):
                if report.project == project {
                    summary(report)
                        .onAppear { mutes.reconcile(report) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: project) { _, next in
            if expanded { monitor.open(next) }
        }
        .onDisappear { monitor.close() }
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func summary(_ report: OverlapReport) -> some View {
        let visible = report.pairs.filter { !mutes.contains($0, in: project.id) }
        let primary = visible.filter { !$0.maintenanceOnly }
        let maintenance = visible.filter(\.maintenanceOnly)
        let muted = report.pairs.filter { mutes.contains($0, in: project.id) }

        HStack(spacing: 5) {
            Image(systemName: "arrow.triangle.branch").accessibilityHidden(true)
            Text(verbatim: String(
                format: NSLocalizedString("Base %@ · %@", comment: ""),
                report.baseName, String(report.baseOID.prefix(7))
            ))
            .lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 4)
            Text(verbatim: String(
                format: NSLocalizedString("Checked %@", comment: ""),
                report.checkedAt.formatted(date: .omitted, time: .standard)
            )).monospacedDigit()
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)

        if !monitor.isMonitoring {
            note("Live changes are unavailable. Refresh to check for edits.")
        }
        if report.pairs.isEmpty, report.unavailable.isEmpty {
            Label("No shared files", systemImage: "checkmark.circle")
        }
        if !report.unavailable.isEmpty {
            let names = report.unavailable.map(\.name).formatted(.list(type: .and))
            Label {
                Text(verbatim: String(
                    format: NSLocalizedString("Couldn’t compare %@. Check the worktrees, Git history and size of the changes.", comment: ""),
                    names
                ))
                .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "questionmark.circle")
            }
            .font(.callout)
            .foregroundStyle(.secondary)
        }

        if !report.pairs.isEmpty {
            if !primary.isEmpty { pairList(primary) }
            if !maintenance.isEmpty {
                DisclosureGroup {
                    pairList(maintenance)
                } label: {
                    Text(verbatim: String(format: NSLocalizedString("Maintenance only (%d)", comment: ""), maintenance.count))
                        .foregroundStyle(.secondary)
                }
                .accessibilityIdentifier("overlap.maintenance")
            }
            if !muted.isEmpty {
                DisclosureGroup {
                    pairList(muted)
                } label: {
                    Text(verbatim: String(format: NSLocalizedString("Muted pairs (%d)", comment: ""), muted.count))
                        .foregroundStyle(.secondary)
                }
                .accessibilityIdentifier("overlap.muted")
            }
            note("Two workstreams can edit different lines in the same file without a merge conflict.")
        }
    }

    private func pairList(_ pairs: [OverlapPair]) -> some View {
        OverlapPairList(pairs: pairs, mutes: mutes, projectID: project.id) { id in
            guard case let .ready(report) = monitor.phase, report.project == project,
                  project.items.contains(where: { $0.id == id }) else { return }
            monitor.close()
            onSelect(id)
        }
    }
}

private struct OverlapPairList: View {
    let pairs: [OverlapPair]
    @ObservedObject var mutes: OverlapMutes
    let projectID: UUID
    let onSelect: (UUID) -> Void
    @State private var limit = 5

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(pairs.prefix(limit)) { pair in
                Divider()
                OverlapPairView(
                    pair: pair, muted: mutes.contains(pair, in: projectID),
                    toggle: { mutes.toggle(pair, in: projectID) }, onSelect: onSelect
                )
            }
            if pairs.count > limit {
                Button("Show more pairs") { limit += 5 }
                    .buttonStyle(.link)
            }
        }
    }
}

private struct OverlapPairView: View {
    let pair: OverlapPair
    let muted: Bool
    let toggle: () -> Void
    let onSelect: (UUID) -> Void
    @State private var showAll = false

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    jump(pair.first)
                    jump(pair.second)
                }
                Spacer(minLength: 4)
                Button(action: toggle) {
                    if muted {
                        Label("Unmute pair", systemImage: "eye")
                    } else {
                        Label("Mute pair", systemImage: "eye.slash")
                    }
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .accessibilityLabel(Text(verbatim: String(
                    format: muted
                        ? NSLocalizedString("Unmute %@ and %@", comment: "")
                        : NSLocalizedString("Mute %@ and %@", comment: ""),
                    pair.first.name, pair.second.name
                )))
                .accessibilityHint(muteHint)
                .help(muteHint)
                .accessibilityIdentifier(muted ? "overlap.unmute" : "overlap.mute")
            }
            VStack(alignment: .leading, spacing: 4) {
                ForEach(pair.paths.prefix(showAll ? pair.paths.count : 3), id: \.self) { path in
                    Text(verbatim: Self.displayPath(path))
                        .font(.system(.callout, design: .monospaced))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("overlap.path")
                }
                if pair.paths.count > 3 {
                    Button {
                        showAll.toggle()
                    } label: {
                        if showAll {
                            Text("Show fewer paths")
                        } else if pair.paths.count == 4 {
                            Text("Show one more path")
                        } else {
                            Text(verbatim: String(format: NSLocalizedString("Show %d more paths", comment: ""), pair.paths.count - 3))
                        }
                    }
                    .buttonStyle(.link)
                }
                if showAll, pair.count > pair.paths.count {
                    Text(verbatim: String(format: NSLocalizedString("Showing the first 40 of %d shared paths.", comment: ""), pair.count))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.leading, 2)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: [pair.first.name, pair.second.name].formatted(.list(type: .and))))
    }

    private var muteHint: Text {
        if muted { return Text("Return this pair to the comparison.") }
        return Text("Muted until the shared paths or base change, or Dockyard quits.")
    }

    private func jump(_ item: OverlapProject.Item) -> some View {
        Button { onSelect(item.id) } label: {
            HStack(spacing: 4) {
                Text(verbatim: item.name)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .multilineTextAlignment(.leading)
                Image(systemName: "arrow.up.forward")
                    .font(.caption2.weight(.semibold))
            }
        }
        .buttonStyle(.link)
        .accessibilityLabel(Text(verbatim: String(format: NSLocalizedString("Open workstream %@", comment: ""), item.name)))
        .accessibilityIdentifier("overlap.jump." + item.id.uuidString)
        .help(Text(verbatim: item.name))
    }

    private static func displayPath(_ path: String) -> String {
        path.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) ? path.debugDescription : path
    }
}
