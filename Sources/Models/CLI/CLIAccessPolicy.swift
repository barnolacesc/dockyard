// ABOUTME: Local CLI authorization policy separating read and control permissions.
// ABOUTME: Enforces self-target protection, project authorization, and workstream access rules.

import Foundation

struct CLIPolicyConfigFile: Codable, Equatable, Sendable {
    var mode: CLIControlMode?
    var allowedProjectIds: [String]?
    var allowedControllerWorkstreamIds: [String]?
    var blockedControllerWorkstreamIds: [String]?
    var respectWorktreeRestriction: Bool?

    init(
        mode: CLIControlMode? = nil,
        allowedProjectIds: [String]? = nil,
        allowedControllerWorkstreamIds: [String]? = nil,
        blockedControllerWorkstreamIds: [String]? = nil,
        respectWorktreeRestriction: Bool? = nil
    ) {
        self.mode = mode
        self.allowedProjectIds = allowedProjectIds
        self.allowedControllerWorkstreamIds = allowedControllerWorkstreamIds
        self.blockedControllerWorkstreamIds = blockedControllerWorkstreamIds
        self.respectWorktreeRestriction = respectWorktreeRestriction
    }
}

enum CLIAccessDecision: Equatable, Sendable {
    case allowed
    case denied(code: CLIErrorCode, message: String, hint: String)
}

final class CLIAccessPolicy: @unchecked Sendable {
    static let modeStorageKey = "dockyard.cliControlMode"
    static let respectWorktreeRestrictionKey = "dockyard.cliRespectWorktreeRestriction"
    static let policyFileName = "cli-policy.json"

    private let defaults: UserDefaults
    private let configDirectory: URL

    init(
        defaults: UserDefaults = .standard,
        configDirectory: URL = AppConstants.configDirectory
    ) {
        self.defaults = defaults
        self.configDirectory = configDirectory
    }

    var policyFileURL: URL {
        configDirectory.appendingPathComponent(Self.policyFileName)
    }

    func loadFileConfig() -> CLIPolicyConfigFile? {
        let url = policyFileURL
        guard FileManager.default.fileExists(atPath: url.path),
              let data = AgentStateFiles.readBoundedSnapshotData(from: url)
        else {
            return nil
        }
        return try? JSONDecoder().decode(CLIPolicyConfigFile.self, from: data)
    }

    var effectiveMode: CLIControlMode {
        if let fileMode = loadFileConfig()?.mode {
            return fileMode
        }
        if let raw = defaults.string(forKey: Self.modeStorageKey),
           let mode = CLIControlMode(rawValue: raw)
        {
            return mode
        }
        return .full
    }

    func setMode(_ mode: CLIControlMode) {
        defaults.set(mode.rawValue, forKey: Self.modeStorageKey)
    }

    var respectWorktreeRestriction: Bool {
        if let fileValue = loadFileConfig()?.respectWorktreeRestriction {
            return fileValue
        }
        return defaults.bool(forKey: Self.respectWorktreeRestrictionKey)
    }

    var allowedProjectIDs: Set<String>? {
        guard let list = loadFileConfig()?.allowedProjectIds else { return nil }
        return Set(list.map { $0.lowercased() })
    }

    func isProjectAuthorized(_ project: Project) -> Bool {
        guard let allowed = allowedProjectIDs else { return true }
        return allowed.contains(project.id.uuidString.lowercased())
    }

    func filterAuthorizedProjects(_ projects: [Project]) -> [Project] {
        guard let allowed = allowedProjectIDs else { return projects }
        return projects.filter { allowed.contains($0.id.uuidString.lowercased()) }
    }

    func evaluateRead(caller: CLICallerContext) -> CLIAccessDecision {
        guard effectiveMode != .disabled else {
            return .denied(
                code: .permissionDenied,
                message: "Local CLI access is disabled in Dockyard.",
                hint: "Enable local CLI access in Dockyard Settings > Environment or cli-policy.json."
            )
        }
        return .allowed
    }

    func permissionSummary(
        caller: CLICallerContext,
        projects: [Project]
    ) -> CLIPermissionSummary {
        let readDecision = evaluateRead(caller: caller)
        let canRead = (readDecision == .allowed)
        let projectScope: String
        if let allowed = allowedProjectIDs {
            projectScope = "restricted(\(allowed.count))"
        } else {
            projectScope = "all"
        }

        if !canRead {
            let reason: String? = if case let .denied(_, msg, _) = readDecision { msg } else { nil }
            return CLIPermissionSummary(
                canRead: false,
                canControl: false,
                callerWorkstreamId: caller.workstreamId,
                projectScope: projectScope,
                denialReason: reason
            )
        }

        let controlDecision = evaluateControl(
            caller: caller,
            targetWorkstreamID: nil,
            targetSessionName: nil,
            targetProjectID: nil,
            projects: projects
        )
        let canControl = (controlDecision == .allowed)
        let denialReason: String? = if case let .denied(_, msg, _) = controlDecision { msg } else { nil }
        return CLIPermissionSummary(
            canRead: true,
            canControl: canControl,
            callerWorkstreamId: caller.workstreamId,
            projectScope: projectScope,
            denialReason: denialReason
        )
    }

    /// Only the server-resolved owner can open its own browser. This operation
    /// has no workstream or session target and never grants cross-worktree control.
    func evaluateAgentBrowser(ownerID: UUID, projectID: UUID) -> CLIAccessDecision {
        evaluateControlScope(
            callerWSIDNormalized: ownerID.uuidString.lowercased(), targetProjectID: projectID, fileConfig: loadFileConfig()
        )
    }

    private func evaluateControlScope(
        callerWSIDNormalized: String?, targetProjectID: UUID?, fileConfig: CLIPolicyConfigFile?
    ) -> CLIAccessDecision {
        let mode = effectiveMode
        switch mode {
        case .disabled:
            return .denied(
                code: .permissionDenied,
                message: "Local CLI access is disabled in Dockyard.",
                hint: "Enable local CLI access in Dockyard Settings > Environment."
            )
        case .readOnly:
            return .denied(
                code: .permissionDenied,
                message: "Local CLI control actions are disabled (read-only mode).",
                hint: "Switch Local CLI access to Full Control in Dockyard Settings > Environment or set mode='full' in cli-policy.json."
            )
        case .full:
            break
        }

        if let targetProjectID, let allowed = allowedProjectIDs {
            if !allowed.contains(targetProjectID.uuidString.lowercased()) {
                return .denied(
                    code: .permissionDenied,
                    message: "Project is not in the authorized CLI project list.",
                    hint: "Update allowedProjectIds in \(policyFileURL.path)."
                )
            }
        }

        if let callerWSIDNormalized, !callerWSIDNormalized.isEmpty {
            if let blocked = fileConfig?.blockedControllerWorkstreamIds?.map({ $0.lowercased() }),
               blocked.contains(callerWSIDNormalized)
            {
                return .denied(
                    code: .permissionDenied,
                    message: "Caller workstream is blocked from issuing CLI control actions.",
                    hint: "Remove it from blockedControllerWorkstreamIds in \(policyFileURL.path)."
                )
            }

            if let allowedControllers = fileConfig?.allowedControllerWorkstreamIds?.map({ $0.lowercased() }),
               !allowedControllers.contains(callerWSIDNormalized)
            {
                return .denied(
                    code: .permissionDenied,
                    message: "Caller workstream is not authorized to issue CLI control actions.",
                    hint: "Add \(callerWSIDNormalized) to allowedControllerWorkstreamIds in \(policyFileURL.path)."
                )
            }
        }
        return .allowed
    }

    func evaluateControl(
        caller: CLICallerContext,
        targetWorkstreamID: UUID?,
        targetSessionName: String?,
        targetProjectID: UUID?,
        projects: [Project],
        callerOwnedSessionNames: Set<String> = []
    ) -> CLIAccessDecision {
        let callerWSIDNormalized = caller.workstreamId?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let fileConfig = loadFileConfig()
        let scope = evaluateControlScope(
            callerWSIDNormalized: callerWSIDNormalized, targetProjectID: targetProjectID, fileConfig: fileConfig
        )
        guard scope == .allowed else { return scope }

        if let callerWSIDNormalized, !callerWSIDNormalized.isEmpty {
            // Respect worktree write restriction when configured: a restricted workstream
            // cannot mutate other workstreams unless explicitly allowlisted or bypassPermissions is on.
            if respectWorktreeRestriction,
               let callerUUID = UUID(uuidString: callerWSIDNormalized),
               let callerWS = projects.flatMap(\.workstreams).first(where: { $0.id == callerUUID })
            {
                let allowOutside = defaults.bool(forKey: "dockyard.allowOutsideWorktree")
                let explicitlyAllowed = fileConfig?.allowedControllerWorkstreamIds?
                    .map { $0.lowercased() }
                    .contains(callerWSIDNormalized) ?? false
                if !allowOutside, !callerWS.bypassPermissions, !explicitlyAllowed {
                    return .denied(
                        code: .permissionDenied,
                        message: "Workstream access restriction prevents controlling other workstreams from a restricted workstream.",
                        hint: "Authorize this coordinator workstream in \(policyFileURL.path) or disable workstream restriction for CLI control."
                    )
                }
            }
        }

        // Self-target protection: never let a caller close/mutate its own workstream or tmux session.
        if let targetWorkstreamID,
           let callerWSIDNormalized,
           callerWSIDNormalized == targetWorkstreamID.uuidString.lowercased()
        {
            return .denied(
                code: .permissionDenied,
                message: "Refusing to target the caller's own workstream (\(targetWorkstreamID.uuidString.lowercased())).",
                hint: "Run this command from outside the target workstream."
            )
        }

        if let targetSessionName {
            if let callerSession = caller.tmuxSession, !callerSession.isEmpty, callerSession == targetSessionName {
                return .denied(
                    code: .permissionDenied,
                    message: "Refusing to target the caller's own tmux session (\(targetSessionName)).",
                    hint: "Run this command from another session or terminal."
                )
            }
            if callerOwnedSessionNames.contains(targetSessionName) {
                return .denied(
                    code: .permissionDenied,
                    message: "Refusing to target the tmux session hosting the CLI process (\(targetSessionName)).",
                    hint: "Run this command from outside the target tmux session."
                )
            }
        }

        return .allowed
    }
}
