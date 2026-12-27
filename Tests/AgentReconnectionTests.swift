// ABOUTME: Exercises the startup plan without launching a provider or replaying a prompt.
// ABOUTME: Covers project selection, provider identity and workstreams without a separate worktree.

@testable import Dockyard
import XCTest

final class AgentReconnectionTests: XCTestCase {
    func testReattachesLiveAgentsAcrossProjectsIncludingMainDirectoryOnlyOnce() {
        let first = Workstream(name: "one", worktreePath: "/repo/one", codingCLI: "agy", initialAgentPrompt: "never replay")
        let second = Workstream(name: "two", worktreePath: "/another", codingCLI: "codex")
        let idle = Workstream(name: "idle", worktreePath: "/repo/idle", codingCLI: "agy")
        let pending = Workstream(name: "pending", codingCLI: "agy")
        let orphan = Workstream(name: "closed", codingCLI: "agy")
        let projects = [
            Project(name: "A", directory: "/repo", workstreams: [idle, first, pending]),
            Project(name: "B", directory: "/another", workstreams: [second]),
        ]
        let sessions = [
            first.id: session(first, cli: .agy),
            second.id: session(second, cli: .codex),
            pending.id: session(pending, cli: .agy),
            orphan.id: session(orphan, cli: .agy),
        ]
        let plan = AgentReconnection.plan(projects: projects, sessions: sessions, tools: ToolStatus(), globalCLI: "pi", directoryExists: { _ in true })
        XCTAssertEqual(plan.map(\.session.workstreamID), [first.id, second.id])
        XCTAssertEqual(plan.map(\.workingDirectory), ["/repo/one", "/another"])
        let command = plan[0].attachCommand(tmuxPath: "/Tools With Spaces/tmux")
        XCTAssertTrue(command.contains("attach-session"))
        for forbidden in ["never replay", "new-session", "send-keys", "respawn", "agy", "codex"] {
            XCTAssertFalse(command.contains(forbidden), command)
        }
    }

    func testSkipsMissingDirectoriesAndMismatchedIdentities() {
        let agent = Workstream(name: "feature", worktreePath: "/worktree", codingCLI: "agy")
        let other = Workstream(name: "other")
        let project = Project(name: "project", directory: "/repo", workstreams: [agent])
        func plan(_ match: LiveAgentSession, exists: Bool = true) -> [AgentReconnection] {
            AgentReconnection.plan(
                projects: [project], sessions: [agent.id: match], tools: ToolStatus(),
                globalCLI: "codex", directoryExists: { _ in exists }
            )
        }
        XCTAssertTrue(plan(session(agent, cli: .agy), exists: false).isEmpty)
        XCTAssertTrue(plan(session(agent, cli: .codex)).isEmpty)
        XCTAssertTrue(plan(session(other, cli: .agy)).isEmpty)
        XCTAssertEqual(plan(session(agent, cli: .agy)).count, 1)
    }

    func testUsesTheSameProviderResolutionAndSanitizationAsLaunch() {
        let agent = Workstream(name: "branch.with:colons", worktreePath: "/repo")
        let project = Project(name: "project", directory: "/repo", workstreams: [agent])
        for cli in CodingCLI.allCases {
            let live = session(agent, cli: cli)
            let plan = AgentReconnection.plan(
                projects: [project], sessions: [agent.id: live], tools: ToolStatus(),
                globalCLI: cli.rawValue, directoryExists: { _ in true }
            )
            XCTAssertEqual(plan.map(\.session), [live], cli.rawValue)
        }
    }

    func testRenamedLegacySessionsNeedBothDirectoriesAndTheSameProvider() {
        var agent = Workstream(name: "previous", worktreePath: "/repo/feature", codingCLI: "pi")
        var live = session(agent, cli: .pi)
        agent.name = "renamed"
        let project = Project(name: "project", directory: "/repo", workstreams: [agent])
        func plan() -> [AgentReconnection] {
            AgentReconnection.plan(
                projects: [project], sessions: [agent.id: live], tools: ToolStatus(),
                globalCLI: "pi", directoryExists: { _ in true }
            )
        }
        XCTAssertTrue(plan().isEmpty)
        live.projectDirectory = "/repo"
        live.workingDirectory = "/repo/feature"
        XCTAssertEqual(plan().count, 1)
        live.provider = "opencode"
        XCTAssertTrue(plan().isEmpty)
        live.provider = "pi"
        live.workingDirectory = "/repo/other"
        XCTAssertTrue(plan().isEmpty)
        live.workingDirectory = "/repo/feature"
        live.projectDirectory = "/elsewhere"
        XCTAssertTrue(plan().isEmpty)
    }

    private func session(_ agent: Workstream, cli: CodingCLI) -> LiveAgentSession {
        let name = TmuxSession.agentSessionName(cli: cli, workstreamID: agent.id, project: "project", workstream: agent.name)
        return LiveAgentSession(workstreamID: agent.id, name: name, sessionID: "$2", paneID: "%3", panePID: 456)
    }
}
