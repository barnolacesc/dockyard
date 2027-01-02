// ABOUTME: Freezes the worktrees offered for pruning and records each actual Git result.
// ABOUTME: Progress belongs to the project, even while the overview is off screen.

import Combine
import Foundation

enum WorktreePruneOutcome: Equatable {
    case removed, branchRetained
    case dirty, locked, changed, inUse, unverified, failed

    var removedWorktree: Bool {
        self == .removed || self == .branchRetained
    }
}

struct WorktreePruneTarget: Identifiable, Equatable {
    let path: String
    let branch: String?
    let revision: String
    let matchesMergedPR: Bool

    var id: String {
        path
    }

    var name: String {
        branch ?? URL(fileURLWithPath: path).lastPathComponent
    }

    init?(worktree: WorktreeInfo, pullRequest: GitHubPR?) {
        guard !worktree.isMain, !worktree.isDirty, !worktree.isLocked, !worktree.statusUnavailable,
              let head = worktree.headRevision, !head.isEmpty else { return nil }
        matchesMergedPR = pullRequest?.state == "MERGED" && pullRequest?.branch == worktree.branch && pullRequest?.headOID == head
        guard worktree.isMergedIntoBase || matchesMergedPR || (!worktree.hasBranchCommits && pullRequest?.state != "MERGED") else {
            return nil
        }
        path = worktree.path
        branch = worktree.branch
        revision = head
    }
}

struct WorktreePruneChoices {
    var merged: [WorktreePruneTarget] = []
    var clean: [WorktreePruneTarget] = []
    var protected: [String: WorktreePruneOutcome] = [:]

    init(worktrees: [WorktreeInfo], inUse: Set<String>, pullRequest: (String) -> GitHubPR?) {
        for worktree in worktrees where !worktree.isMain {
            guard !inUse.contains(URL(fileURLWithPath: worktree.path).standardizedFileURL.path) else { continue }
            let pr = worktree.branch.flatMap(pullRequest)
            let isMerged = worktree.isMergedIntoBase || pr?.state == "MERGED"
            if let target = WorktreePruneTarget(worktree: worktree, pullRequest: pr) {
                if isMerged { merged.append(target) } else { clean.append(target) }
            } else if isMerged {
                if worktree.isLocked {
                    protected[worktree.path] = .locked
                } else if worktree.isDirty {
                    protected[worktree.path] = .dirty
                } else if worktree.statusUnavailable || worktree.headRevision == nil || pr?.headOID.isEmpty != false {
                    protected[worktree.path] = .unverified
                } else {
                    protected[worktree.path] = .changed
                }
            }
        }
    }
}

struct WorktreePruneRequest {
    let projectID: UUID
    let directory: String
    let merged: Bool
    let targets: [WorktreePruneTarget]
}

struct WorktreePruneRun: Identifiable, Equatable {
    let id = UUID()
    let projectID: UUID
    let targets: [WorktreePruneTarget]
    var outcomes: [String: WorktreePruneOutcome] = [:]

    var next: WorktreePruneTarget? {
        outcomes.count < targets.count ? targets[outcomes.count] : nil
    }

    var removedPaths: Set<String> {
        Set(outcomes.compactMap { $0.value.removedWorktree ? $0.key : nil })
    }

    var skipped: Int {
        outcomes.values.count(where: { !$0.removedWorktree && $0 != .failed })
    }

    var failed: Int {
        outcomes.values.count(where: { $0 == .failed })
    }
}

@MainActor
final class WorktreePruner: ObservableObject {
    @Published private(set) var runs: [String: WorktreePruneRun] = [:]

    func dismiss(_ directory: String) {
        guard runs[directory]?.next == nil else { return }
        runs[directory] = nil
    }

    /// The project list is read again for each target, including after switching
    /// projects. A newly adopted worktree must never be removed from the sidebar.
    @discardableResult
    func start(
        _ request: WorktreePruneRequest,
        projects: ProjectList,
        remove: @escaping @Sendable (WorktreePruneTarget, String) async -> WorktreePruneOutcome = { target, directory in
            await Task.detached(priority: .userInitiated) {
                GitOperations.pruneWorktree(target, at: directory)
            }.value
        }
    ) -> Task<Void, Never>? {
        let directory = request.directory
        guard runs[directory]?.next == nil, !request.targets.isEmpty,
              Set(request.targets.map(\.path)).count == request.targets.count else { return nil }
        runs[directory] = WorktreePruneRun(projectID: request.projectID, targets: request.targets)
        return Task {
            for target in request.targets {
                let ownerExists = projects.items.contains { $0.id == request.projectID && $0.directory == directory }
                let inUse = projects.items.contains { project in
                    project.workstreams.contains { workstream in
                        guard let path = workstream.worktreePath else { return false }
                        return ProjectOverviewState.matchesProject(loadedFor: path, currentDirectory: target.path)
                    }
                }
                let outcome: WorktreePruneOutcome = if !ownerExists {
                    .changed
                } else if inUse {
                    .inUse
                } else {
                    await remove(target, directory)
                }
                runs[directory]?.outcomes[target.path] = outcome
            }
        }
    }
}
