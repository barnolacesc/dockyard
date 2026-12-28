// ABOUTME: Locks the versioned Coding Agent capability contract to proven behavior.
// ABOUTME: Prevents UI and command gates from claiming unsupported CLI features.

@testable import Dockyard
import XCTest

final class CodingAgentCapabilitiesTests: XCTestCase {
    func testContractVersionIsFour() {
        XCTAssertEqual(CodingAgentCapabilities.contractVersion, 4)
    }

    func testClaudeCapabilitiesMatchSpecializedAdapter() {
        XCTAssertEqual(
            CodingCLI.claude.capabilities,
            CodingAgentCapabilities(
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
        )
    }

    func testCodexCapabilitiesMatchSpecializedAdapter() {
        XCTAssertEqual(
            CodingCLI.codex.capabilities,
            CodingAgentCapabilities(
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
        )
    }

    func testOpenCodeCapabilitiesIncludeAutoRenameInstructions() {
        XCTAssertTrue(CodingCLI.opencode.supportsAutoRenameBranch)
        XCTAssertEqual(CodingCLI.opencode.capabilities.commandStrategy, .generic)
    }

    func testAgyCapabilitiesMatchSpecializedAdapter() {
        XCTAssertEqual(
            CodingCLI.agy.capabilities,
            CodingAgentCapabilities(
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
        )
    }

    func testClaudeAndAgyClaimSubagentStatus() {
        XCTAssertTrue(CodingCLI.claude.capabilities.reportsSubagentState)
        XCTAssertTrue(CodingCLI.agy.capabilities.reportsSubagentState)
        XCTAssertTrue([CodingCLI.codex, .opencode, .pi].allSatisfy {
            !$0.capabilities.reportsSubagentState
        })
    }

    func testDesktopSubagentHooksRequireACompatibleClient() {
        XCTAssertEqual(CodingCLI.claude.capabilities.subagentHookSource(forVersion: nil), .claude)
        XCTAssertEqual(CodingCLI.agy.capabilities.subagentHookSource(forVersion: nil), .agy)
        for cli in [CodingCLI.opencode, .pi] {
            XCTAssertNil(cli.capabilities.subagentHookSource(forVersion: "0.180.0"))
        }

        let codex = CodingCLI.codex.capabilities
        for version in [nil, "", "unknown", "0.99.0", "0.179.99", "0.180", "0.180.0-alpha.1", "1.0.0 extra"] {
            XCTAssertNil(codex.subagentHookSource(forVersion: version))
        }
        for version in ["0.180.0", "0.180.1", "0.181.0", "1.0.0"] {
            XCTAssertEqual(codex.subagentHookSource(forVersion: version), .codex)
        }
    }

    func testPiCapabilitiesMatchGenericLaunchContract() {
        XCTAssertEqual(
            CodingCLI.pi.capabilities,
            CodingAgentCapabilities(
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
        )
    }

    func testMainAgentStatusClaimsHaveAReportingStrategy() {
        for cli in CodingCLI.allCases {
            let capabilities = cli.capabilities
            XCTAssertEqual(
                capabilities.reportsMainAgentState,
                capabilities.stateReportingStrategy != .unavailable
            )
        }
    }

    func testExistingUICompatibilityPropertiesUseCapabilityContract() {
        for cli in CodingCLI.allCases {
            XCTAssertEqual(cli.supportsAgentTeams, cli.capabilities.supportsAgentTeams)
            XCTAssertEqual(cli.supportsAutoRenameBranch, cli.capabilities.supportsAutoRenameBranch)
        }
    }
}
