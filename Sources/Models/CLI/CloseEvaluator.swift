// ABOUTME: Conservative close eligibility evaluator and deterministic plan revision generator.
// ABOUTME: Separates eligible, blocked, and unknown decisions and preserves decayed-state evidence.

import CryptoKit
import Foundation

enum CloseEvaluator {
    static let minimumOrphanIdleSeconds: Int = 60

    static func evaluateWorkstream(
        identity: CLIWorkstreamIdentity,
        activity: CLIWorkstreamActivity,
        resources: CLIWorkstreamResources,
        git: CLIGitStatus,
        pr: CLIPRStatus?,
        isSelfTarget: Bool,
        acceptedUntrackedExceptions: Set<String> = []
    ) -> CLICloseEvaluation {
        var blockers: [String] = []
        var unknowns: [String] = []
        var warnings: [CLIWarning] = []

        if isSelfTarget {
            blockers.append("self_target_protected")
        }

        // 1. Agent activity & original hook evidence
        if activity.decayed {
            unknowns.append("state_decayed_to_idle")
        } else {
            switch activity.observedState {
            case "working":
                blockers.append("agent_working")
            case "waiting":
                blockers.append("agent_waiting")
                if let reason = activity.waitingReason,
                   reason == AgentStateReason.permissionPrompt || reason == AgentStateReason.elicitationDialog
                {
                    blockers.append("permission_pending")
                }
            case "idle":
                // Idle is only trusted when backed by a real non-decayed Stop hook or confirmed offline session.
                if activity.source != "hooks" && activity.source != "offline" {
                    unknowns.append("missing_agent_evidence")
                }
            case "offline":
                // Agent process/session is not running; safe from an agent-activity perspective.
                break
            default:
                // "unknown" or provider without hooks while session is live
                if !identity.capabilities.reportsMainAgentState {
                    unknowns.append("provider_no_hooks")
                } else {
                    unknowns.append("missing_agent_evidence")
                }
            }
        }

        if activity.needsHumanAttention, !blockers.contains("agent_waiting") {
            blockers.append("agent_waiting")
        }

        if !activity.subagents.isEmpty {
            blockers.append("active_subagents")
        }

        if activity.pause.state == .pauseRequested {
            blockers.append("pause_in_progress")
        }

        // 2. Running servers, listening ports, editors, and useful processes
        if !resources.listeningPorts.isEmpty || resources.activeServices.contains(where: { $0.port > 0 }) {
            blockers.append("server_running")
        }

        let editorRunning = resources.processes.contains { $0.category == "editor" }
        if editorRunning {
            blockers.append("unsaved_editor_files")
        }

        let usefulNonServer = resources.processes.contains {
            $0.isUsefulWork && $0.category != "server" && $0.category != "editor"
        }
        if usefulNonServer {
            blockers.append("useful_process_running")
        }

        // 3. Git working tree & published commits
        if !git.available {
            unknowns.append("git_inspection_unavailable")
        } else {
            if !git.unsavedEditorFiles.isEmpty, !blockers.contains("unsaved_editor_files") {
                blockers.append("unsaved_editor_files")
            }

            let remainingUntracked = git.untrackedFiles.filter { !acceptedUntrackedExceptions.contains($0) }
            let hasWorkChanges = !git.stagedFiles.isEmpty || !git.modifiedFiles.isEmpty || !remainingUntracked.isEmpty
            if hasWorkChanges {
                blockers.append("uncommitted_changes")
            }

            if let unpushed = git.unpushedCommits {
                if unpushed > 0 {
                    blockers.append("unpushed_commits")
                }
            } else {
                unknowns.append("unpushed_status_unknown")
            }

            if !git.generatedUntrackedFiles.isEmpty {
                warnings.append(CLIWarning(
                    code: "generated_untracked_files",
                    message: "Detected generated untracked file(s); preserved on disk.",
                    paths: git.generatedUntrackedFiles
                ))
            }

            if let related = git.relatedWorkspaces, !related.isEmpty {
                let dirtyRelated = related.filter { ($0.dirtyCount ?? 0) > 0 }.map(\.path)
                warnings.append(CLIWarning(
                    code: "related_workspaces_checked",
                    message: dirtyRelated.isEmpty
                        ? "Checked \(related.count) related workspace(s)."
                        : "Related workspace(s) have uncommitted changes.",
                    paths: related.map(\.path)
                ))
            }
        }

        if let pr, pr.state == "OPEN" {
            warnings.append(CLIWarning(
                code: "pr_open",
                message: "Pull request #\(pr.number) is open and will be preserved."
            ))
        }

        let decision: CLICloseDecision
        let reasons: [String]
        if !blockers.isEmpty {
            decision = .blocked
            reasons = deduplicated(blockers + unknowns)
        } else if !unknowns.isEmpty {
            decision = .unknown
            reasons = deduplicated(unknowns)
        } else {
            decision = .eligible
            reasons = []
        }

        var plannedActions: [String] = []
        if let tmux = identity.tmuxSessionName {
            plannedActions.append("kill_tmux_session:\(tmux)")
        }
        plannedActions.append("remove_workstream_from_sidebar:\(identity.workstreamId)")

        var preservedItems = [
            "worktree_directory:\(identity.workingDirectory)",
            "local_files",
        ]
        if let branch = git.branch ?? identity.branch {
            preservedItems.append("git_branch:\(branch)")
        }
        if let pr {
            preservedItems.append("pull_request:#\(pr.number)")
        }

        let revision = computeRevision(parts: [
            "workstream",
            identity.workstreamId,
            identity.tmuxSessionName ?? "",
            activity.observedState,
            activity.rawHookState ?? "",
            String(activity.decayed),
            activity.waitingReason ?? "",
            String(activity.subagents.count),
            activity.pause.state.rawValue,
            resources.listeningPorts.map(String.init).joined(separator: ","),
            resources.processes.map { "\($0.pid):\($0.name):\($0.isUsefulWork)" }.sorted().joined(separator: ","),
            git.head ?? "",
            String(git.unpushedCommits ?? -1),
            git.stagedFiles.joined(separator: ","),
            git.modifiedFiles.joined(separator: ","),
            git.untrackedFiles.joined(separator: ","),
            git.unsavedEditorFiles.joined(separator: ","),
            acceptedUntrackedExceptions.sorted().joined(separator: ","),
            decision.rawValue,
        ])

        return CLICloseEvaluation(
            decision: decision,
            reasons: reasons,
            warnings: warnings,
            plannedActions: plannedActions,
            preservedItems: preservedItems,
            revision: revision
        )
    }

    static func evaluateOrphanSession(
        session: InspectedTmuxSession,
        ownershipConfidence: CLISessionOwnershipConfidence,
        project: Project?,
        resources: CLIWorkstreamResources,
        git: CLIGitStatus?,
        agentSnapshot: AgentStateSnapshot? = nil,
        isSelfTarget: Bool,
        now: Date = Date(),
        acceptedUntrackedExceptions: Set<String> = []
    ) -> CLICloseEvaluation {
        var blockers: [String] = []
        var unknowns: [String] = []
        var warnings: [CLIWarning] = []

        if isSelfTarget {
            blockers.append("self_target_protected")
        }

        if ownershipConfidence != .verified || project == nil {
            unknowns.append("unverified_session_ownership")
        }

        if session.attachedClients > 0 {
            blockers.append("attached_external_client")
        }

        // Check panes & processes inside the orphan session
        if !resources.listeningPorts.isEmpty || resources.activeServices.contains(where: { $0.port > 0 }) {
            blockers.append("server_running")
        }

        if resources.processes.contains(where: { $0.category == "editor" }) {
            blockers.append("unsaved_editor_files")
        }

        if resources.processes.contains(where: { $0.isUsefulWork && $0.category != "server" && $0.category != "editor" }) {
            blockers.append("useful_process_running")
        }

        // Verify demonstrable inactivity across ALL windows and panes.
        let idleShells: Set<String> = ["sh", "zsh", "bash", "fish", "dash", "tcsh", "csh", "login"]
        let allPanesIdleOrDead = !session.panes.isEmpty && session.panes.allSatisfy { pane in
            pane.isDead || idleShells.contains(pane.currentCommand.lowercased())
        }
        let idleSeconds = session.lastActivityAt.map { max(0, Int(now.timeIntervalSince($0))) }

        // Check if an agent state snapshot exists for the orphan's inferred workstream UUID
        var verifiedAgentIdle = false
        let resolvedSnapshot = agentSnapshot ?? (session.envWorkstreamID ?? session.parsedWorkstreamUUID).flatMap { AgentStateFiles.load(for: $0) }
        if let snapshot = resolvedSnapshot {
            let decayed = AgentStateStore.decayedState(snapshot, now: now) != snapshot.state
            if snapshot.state == .working && !decayed && RunStateStore.isProcessRunning(pid: snapshot.pid) {
                blockers.append("agent_working")
            } else if snapshot.state == .waiting && !decayed && RunStateStore.isProcessRunning(pid: snapshot.pid) {
                blockers.append("agent_waiting")
            } else if snapshot.state == .idle && !decayed {
                verifiedAgentIdle = true
            } else if decayed {
                unknowns.append("state_decayed_to_idle")
            }
        }

        if !allPanesIdleOrDead && !verifiedAgentIdle {
            // Pane is still running an agent/process without verified finished hook
            let runningAgent = session.panes.contains { pane in
                !pane.isDead && !idleShells.contains(pane.currentCommand.lowercased())
            }
            if runningAgent {
                unknowns.append("insufficient_idle_evidence")
            }
        }

        if let idleSeconds, idleSeconds < minimumOrphanIdleSeconds, !verifiedAgentIdle, !session.panes.allSatisfy(\.isDead) {
            blockers.append("recent_tmux_activity")
        } else if idleSeconds == nil && !verifiedAgentIdle {
            unknowns.append("insufficient_idle_evidence")
        }

        // Check Git state of the orphan session's working directory
        if let git {
            if !git.available {
                unknowns.append("git_inspection_unavailable")
            } else {
                if !git.unsavedEditorFiles.isEmpty, !blockers.contains("unsaved_editor_files") {
                    blockers.append("unsaved_editor_files")
                }
                let remainingUntracked = git.untrackedFiles.filter { !acceptedUntrackedExceptions.contains($0) }
                if !git.stagedFiles.isEmpty || !git.modifiedFiles.isEmpty || !remainingUntracked.isEmpty {
                    blockers.append("uncommitted_changes")
                }
                if let unpushed = git.unpushedCommits {
                    if unpushed > 0 {
                        blockers.append("unpushed_commits")
                    }
                } else {
                    unknowns.append("unpushed_status_unknown")
                }
                if !git.generatedUntrackedFiles.isEmpty {
                    warnings.append(CLIWarning(
                        code: "generated_untracked_files",
                        message: "Detected generated untracked file(s); preserved on disk.",
                        paths: git.generatedUntrackedFiles
                    ))
                }
            }
        } else {
            unknowns.append("git_inspection_unavailable")
        }

        let decision: CLICloseDecision
        let reasons: [String]
        if !blockers.isEmpty {
            decision = .blocked
            reasons = deduplicated(blockers + unknowns)
        } else if !unknowns.isEmpty {
            decision = .unknown
            reasons = deduplicated(unknowns)
        } else {
            decision = .eligible
            reasons = []
        }

        let plannedActions = ["kill_orphan_tmux_session:\(session.sessionName)"]
        var preservedItems = ["local_files"]
        if let dir = session.primaryWorkingDirectory {
            preservedItems.append("worktree_directory:\(dir)")
        }
        if let branch = git?.branch {
            preservedItems.append("git_branch:\(branch)")
        }

        let revision = computeRevision(parts: [
            "orphan_session",
            session.sessionId,
            session.sessionName,
            ownershipConfidence.rawValue,
            project?.id.uuidString.lowercased() ?? "",
            String(session.attachedClients),
            session.panes.map { "\($0.windowIndex).\($0.paneIndex):\($0.panePid):\($0.currentCommand):\($0.isDead)" }.joined(separator: ","),
            resources.listeningPorts.map(String.init).joined(separator: ","),
            resources.processes.map { "\($0.pid):\($0.name):\($0.isUsefulWork)" }.sorted().joined(separator: ","),
            git?.head ?? "",
            String(git?.unpushedCommits ?? -1),
            (git?.stagedFiles ?? []).joined(separator: ","),
            (git?.modifiedFiles ?? []).joined(separator: ","),
            (git?.untrackedFiles ?? []).joined(separator: ","),
            acceptedUntrackedExceptions.sorted().joined(separator: ","),
            decision.rawValue,
        ])

        return CLICloseEvaluation(
            decision: decision,
            reasons: reasons,
            warnings: warnings,
            plannedActions: plannedActions,
            preservedItems: preservedItems,
            revision: revision
        )
    }

    static func computeRevision(parts: [String]) -> String {
        let joined = parts.joined(separator: "\u{001F}")
        let digest = SHA256.hash(data: Data(joined.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return "rev-\(hex.prefix(16))"
    }

    private static func deduplicated(_ items: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for item in items where !seen.contains(item) {
            seen.insert(item)
            result.append(item)
        }
        return result
    }
}
