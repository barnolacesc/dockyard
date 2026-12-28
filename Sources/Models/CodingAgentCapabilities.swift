// ABOUTME: Declares the versioned, truthful capability contract for each Coding Agent CLI.
// ABOUTME: Keeps launch, persistence, state, and permission UI gates from drifting apart.

import Foundation

enum CodingAgentCommandStrategy: Equatable {
    case claude
    case codex
    case agy
    case generic
}

enum CodingAgentStateReportingStrategy: Equatable {
    case claudeHooks
    case codexHooks
    case agyHooks
    case unavailable
}

struct CodingAgentCapabilities: Equatable {
    static let contractVersion = 4

    let commandStrategy: CodingAgentCommandStrategy
    let stateReportingStrategy: CodingAgentStateReportingStrategy
    let supportsDirectLaunch: Bool
    let supportsCLISessionResume: Bool
    let supportsDockyardTmuxPersistence: Bool
    let reportsMainAgentState: Bool
    let reportsSubagentState: Bool
    let supportsDangerousPermissionBypass: Bool
    let supportsLivePermissionControl: Bool
    let supportsAutoRenameBranch: Bool
    let supportsAgentTeams: Bool

    /// Only the desktop launcher knows which Codex binary it detected. Keep
    /// the unconditional, version-independent reporting contract separate.
    func subagentHookSource(forVersion version: String?) -> AgentSubagentSource? {
        switch stateReportingStrategy {
        case .claudeHooks: return .claude
        case .agyHooks: return .agy
        case .unavailable: return nil
        case .codexHooks:
            // 0.180.0 has both command-input schemas, including agent_id
            // on child UserPromptSubmit and PermissionRequest events.
            guard let version,
                  version.wholeMatch(of: /[0-9]+\.[0-9]+\.[0-9]+/) != nil,
                  version.compare("0.180.0", options: .numeric) != .orderedAscending
            else { return nil }
            return .codex
        }
    }
}

extension CodingCLI {
    var capabilities: CodingAgentCapabilities {
        switch self {
        case .claude:
            return CodingAgentCapabilities(
                commandStrategy: .claude,
                stateReportingStrategy: .claudeHooks,
                supportsDirectLaunch: true,
                supportsCLISessionResume: true,
                supportsDockyardTmuxPersistence: true,
                reportsMainAgentState: true,
                reportsSubagentState: true,
                supportsDangerousPermissionBypass: true,
                supportsLivePermissionControl: true,
                supportsAutoRenameBranch: true,
                supportsAgentTeams: true
            )
        case .codex:
            return CodingAgentCapabilities(
                commandStrategy: .codex,
                stateReportingStrategy: .codexHooks,
                supportsDirectLaunch: true,
                supportsCLISessionResume: true,
                supportsDockyardTmuxPersistence: true,
                reportsMainAgentState: true,
                reportsSubagentState: false,
                supportsDangerousPermissionBypass: true,
                supportsLivePermissionControl: true,
                supportsAutoRenameBranch: true,
                supportsAgentTeams: false
            )
        case .opencode:
            return CodingAgentCapabilities(
                commandStrategy: .generic,
                stateReportingStrategy: .unavailable,
                supportsDirectLaunch: true,
                supportsCLISessionResume: false,
                supportsDockyardTmuxPersistence: true,
                reportsMainAgentState: false,
                reportsSubagentState: false,
                supportsDangerousPermissionBypass: false,
                supportsLivePermissionControl: false,
                supportsAutoRenameBranch: true,
                supportsAgentTeams: false
            )
        case .agy:
            return CodingAgentCapabilities(
                commandStrategy: .agy,
                stateReportingStrategy: .agyHooks,
                supportsDirectLaunch: true,
                supportsCLISessionResume: true,
                supportsDockyardTmuxPersistence: true,
                reportsMainAgentState: true,
                reportsSubagentState: true,
                supportsDangerousPermissionBypass: true,
                supportsLivePermissionControl: false,
                supportsAutoRenameBranch: false,
                supportsAgentTeams: false
            )
        case .pi:
            return CodingAgentCapabilities(
                commandStrategy: .generic,
                stateReportingStrategy: .unavailable,
                supportsDirectLaunch: true,
                supportsCLISessionResume: false,
                supportsDockyardTmuxPersistence: true,
                reportsMainAgentState: false,
                reportsSubagentState: false,
                supportsDangerousPermissionBypass: false,
                supportsLivePermissionControl: false,
                supportsAutoRenameBranch: false,
                supportsAgentTeams: false
            )
        }
    }

    var supportsAgentTeams: Bool {
        capabilities.supportsAgentTeams
    }

    var supportsAutoRenameBranch: Bool {
        capabilities.supportsAutoRenameBranch
    }
}
