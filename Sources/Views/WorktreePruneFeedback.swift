// ABOUTME: Inline progress and individual removal results in the Git Worktrees section.
// ABOUTME: Kept worktrees and retained branches are called out without desktop alerts.

import SwiftUI

extension WorktreePruneOutcome {
    var explanation: LocalizedStringKey {
        switch self {
        case .removed: "Worktree removed"
        case .branchRetained: "Worktree removed. Git kept the local branch."
        case .dirty: "Kept to protect uncommitted changes"
        case .locked: "Kept because Git has locked this worktree"
        case .changed: "Kept because the branch or revision changed"
        case .inUse: "Kept because a workstream now uses it"
        case .unverified: "Kept because the revision or working tree could not be verified"
        case .failed: "Git could not remove this worktree. Check its permissions and try again."
        }
    }
}

struct WorktreePruneFeedback: View {
    let run: WorktreePruneRun
    let dismiss: () -> Void
    @State private var showRemoved = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let target = run.next {
                HStack {
                    Text(String(
                        format: NSLocalizedString("Pruning %d of %d", comment: "Current worktree and batch size"),
                        run.outcomes.count + 1, run.targets.count
                    ))
                    .fontWeight(.medium)
                    .tabularNumbers()
                    .fixedSize()
                    Text(target.name)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(target.path)
                    Spacer()
                    ProgressView().controlSize(.small)
                }
                ProgressView(value: Double(run.outcomes.count), total: Double(run.targets.count))
                    .accessibilityLabel("Pruning worktrees")
            } else {
                let success = run.outcomes.values.allSatisfy { $0 == .removed }
                HStack(spacing: 8) {
                    Image(systemName: success ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(success ? DesignColor.statusSuccess : DesignColor.statusWarning)
                    Text(String(
                        format: NSLocalizedString("%d removed · %d skipped · %d failed", comment: "Worktree pruning results"),
                        run.removedPaths.count, run.skipped, run.failed
                    ))
                    .tabularNumbers()
                    .fontWeight(.medium)
                    Spacer()
                    Button("Dismiss", systemImage: "xmark", action: dismiss)
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .help("Dismiss")
                }
                ForEach(run.targets) { target in
                    if let outcome = run.outcomes[target.path], outcome != .removed {
                        resultRow(target, outcome)
                    }
                }
                if run.outcomes.values.contains(.removed) {
                    DisclosureGroup("Removed worktrees", isExpanded: $showRemoved) {
                        ForEach(run.targets) { target in
                            if run.outcomes[target.path] == .removed {
                                resultRow(target, .removed)
                            }
                        }
                    }
                    .font(.caption)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func resultRow(_ target: WorktreePruneTarget, _ outcome: WorktreePruneOutcome) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(target.name)
                .font(.system(.caption, design: .monospaced))
                .lineLimit(1)
                .truncationMode(.middle)
                .help(target.path)
            Text(outcome.explanation)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
