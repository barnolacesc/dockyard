// ABOUTME: Exercises caller binding, background tab creation, readiness and handoff races.
// ABOUTME: Synthetic processes and surfaces only. No Ghostty, browser, tmux server or user defaults.

@testable import Dockyard
import XCTest

final class CLIAgentBrowserTests: XCTestCase {
    func testPeerAncestryIgnoresDescendantMarkersAndRequiresExactlyOneOwningPane() {
        let trusted = UUID(), forged = UUID()
        let pane = LiveAgentSession(workstreamID: UUID(), name: "test", sessionID: "$1", paneID: "%4", panePID: 20)
        let other = LiveAgentSession(workstreamID: UUID(), name: "other", sessionID: "$2", paneID: "%5", panePID: 30)
        func origin(_ parents: [Int32: Int32], panes: [LiveAgentSession] = []) -> AgentBrowserPeer.Origin? {
            AgentBrowserPeer.resolveOrigin(
                pid: 40, appPID: 10, parents: parents, marker: { $0 == 20 ? trusted : forged },
                isLogin: { $0 == 15 }, sessions: { panes }
            )
        }
        XCTAssertEqual(origin([40: 30, 30: 20, 20: 15, 15: 10]), .terminal(trusted))
        XCTAssertEqual(origin([40: 30, 30: 20, 20: 10]), .terminal(trusted))
        XCTAssertNil(origin([40: 30, 30: 1], panes: [pane]))
        XCTAssertEqual(origin([40: 30, 30: 20, 20: 1], panes: [pane]), .pane(pane))
        XCTAssertNil(origin([40: 30, 30: 20, 20: 1], panes: [pane, other]))
        XCTAssertNil(origin([40: 30, 30: 40], panes: [other]))
    }

    func testOnlyVerifiedOwnerCanSupplyWorkstreamEvenWithMatchingClaim() {
        let workstream = Workstream(name: "test", worktreePath: "/repo/test")
        let project = Project(name: "repo", directory: "/repo", workstreams: [workstream])
        let marker = UUID()
        let direct = AgentBrowserPeer(startedAt: .now, origin: .terminal(marker))
        let claim = workstream.id.uuidString
        XCTAssertNil(direct.owner(in: [project], claimedID: claim) { _ in nil })
        XCTAssertNil(direct.owner(in: [project], claimedID: UUID().uuidString) { _ in workstream.id })
        XCTAssertNil(direct.owner(in: [project, project], claimedID: claim) { _ in workstream.id })
        XCTAssertNil(direct.owner(in: [], claimedID: claim) { _ in workstream.id })
        let verified = direct.owner(in: [project], claimedID: nil) { $0 == marker ? workstream.id : nil }
        XCTAssertEqual(verified?.workstreamID, workstream.id)
        XCTAssertEqual(verified?.projectID, project.id)

        var session = LiveAgentSession(
            workstreamID: workstream.id, name: "test", sessionID: "$1", paneID: "%4", panePID: 456,
            projectDirectory: project.directory, workingDirectory: "/other"
        )
        func fromPane() -> AgentBrowserPeer.Owner? {
            AgentBrowserPeer(startedAt: .now, origin: .pane(session)).owner(in: [project], claimedID: claim) { _ in nil }
        }
        XCTAssertNil(fromPane())
        session.workingDirectory = "/repo/test"
        XCTAssertEqual(fromPane(), verified)
        session.projectDirectory = "/wrong"
        XCTAssertNil(fromPane())
    }

    func testBackgroundTabDoesNotChangeSelectionAndCloseCreatesFreshIdentity() throws {
        let userTab = WorkspaceTab.browser(UUID())
        var tabs = WorkspaceTabSnapshot(tabs: [.agent, userTab], terminalCount: 0, browserCount: 1, activeTab: userTab)
        let first = try tabs.agentBrowserTab()
        XCTAssertEqual(try tabs.agentBrowserTab(), first)
        XCTAssertEqual(tabs.tabs, [.agent, userTab, .agentBrowser(first)])
        XCTAssertEqual(tabs.activeTab, userTab)
        XCTAssertEqual(tabs.sidebarOpenTabs().last?.kind, .agentBrowser)
        XCTAssertEqual(tabs.sidebarOpenTabs().last?.isActive, false)
        let env = terminalBrowserEnvironment(surfaceID: first, base: ["TMUX": "other", "TERMINAL_BROWSER_NO_MERGE": "0"])
        XCTAssertEqual(env[ProjectTerminal.surfaceIDEnvVar], first.uuidString)
        XCTAssertEqual(env["TERMINAL_BROWSER_NO_MERGE"], "1")
        XCTAssertEqual(env["TMUX"], "")
        var closed = try XCTUnwrap(tabs.removingTerminalSurface(first))
        XCTAssertNotEqual(try closed.agentBrowserTab(), first)
        tabs.tabs.append(.agentBrowser(UUID()))
        XCTAssertThrowsError(try tabs.agentBrowserTab()) { XCTAssertEqual($0 as? BrowserPreviewError, .ambiguous) }
    }

    @MainActor
    private final class Fixture {
        let owner = AgentBrowserPeer.Owner(projectID: UUID(), workstreamID: UUID(), directory: "/fixture")
        var peer = AgentBrowserPeer(startedAt: .now, origin: .terminal(UUID()))
        var snapshot = WorkspaceTabSnapshot(tabs: [.agent], terminalCount: 0, browserCount: 0, activeTab: .agent)
        var createdAt = Date()
        var previewPort = 44141
        var launches = 0
        var phone = false
        var removed = false
        var error: BrowserPreviewError?
        var onRecheck: (() -> Void)?

        func open(
            timeout: Duration = .seconds(5),
            resolve: @Sendable (AgentBrowserSource) throws -> AgentBrowserTarget = CLIAgentBrowserTests.target
        ) async -> CLIRPCResponse {
            await CLIAgentBrowser.perform(
                timeout: timeout,
                identify: {
                    if self.launches > 0 { self.onRecheck?() }
                    return self.peer
                },
                authorize: { _ in self.removed ? nil : self.owner },
                phoneControls: { _ in self.phone },
                surface: { owner, create in
                    if let error = self.error { throw error }
                    let count = self.snapshot.tabs.count
                    let id = try self.snapshot.agentBrowserTab()
                    let created = self.snapshot.tabs.count != count
                    if created {
                        XCTAssertTrue(create)
                        self.launches += 1
                    }
                    let source = AgentBrowserSource(workstreamID: owner.workstreamID, surfaceID: id, executable: "/private/test")
                    return (.init(source: source, createdAt: self.createdAt, previewPort: self.previewPort), created)
                },
                resolve: resolve
            )
        }
    }

    private static func target(_ source: AgentBrowserSource) -> AgentBrowserTarget {
        AgentBrowserTarget(
            source: source, client: .init(pid: 456, tty: "/dev/ttys012", startedAt: .distantPast, previewPort: 44141),
            browserKey: "789-1", daemonPID: 789, debugPort: 49001, tabID: 1, targetID: String(repeating: "A", count: 32)
        )
    }

    @MainActor
    func testSimultaneousRequestsShareOneSurfaceAndReturnOnlyActionSelectors() async throws {
        let fixture = Fixture()
        async let first = fixture.open()
        async let second = fixture.open()
        let results = await [first, second]
        XCTAssertEqual(fixture.launches, 1)
        XCTAssertEqual(results.compactMap { $0.agentBrowser?.status.rawValue }.sorted(), ["created", "reused"])
        for response in results {
            let data = try XCTUnwrap(response.agentBrowser)
            let encoded = try CLIJSONCoding.makeEncoder().encode(data)
            let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
            XCTAssertEqual(Set(fields.keys), ["status", "browserKey", "tabId"])
            XCTAssertEqual(data.browserKey, "789-1")
            XCTAssertEqual(data.tabId, 1)
        }
    }

    @MainActor
    func testTimeoutRetryAndSamePortInAnotherWorkstream() async {
        let fixture = Fixture()
        let starting = await fixture.open(timeout: .zero) { _ in throw BrowserPreviewError.loading }
        XCTAssertEqual(starting.agentBrowser, .init(status: .starting, browserKey: nil, tabId: nil))
        let retry = await fixture.open()
        XCTAssertEqual(retry.agentBrowser?.status, .reused)
        let other = AgentBrowserSource(workstreamID: UUID(), surfaceID: UUID(), executable: "/private/test")
        let mismatch = await fixture.open { _ in Self.target(other) }
        XCTAssertEqual(mismatch.error?.code, .stateChanged)
        XCTAssertNil(mismatch.agentBrowser)
        XCTAssertEqual(fixture.launches, 1)
    }

    @MainActor
    func testRemovalReplacementAndPhoneHandoffDiscardInFlightTargets() async {
        let removed = Fixture()
        removed.onRecheck = { [weak removed] in removed?.removed = true }
        let missing = await removed.open()
        XCTAssertEqual(missing.error?.code, .permissionDenied)
        XCTAssertNil(missing.agentBrowser)

        let changed = Fixture()
        changed.onRecheck = { [weak changed] in changed?.snapshot.tabs = [.agent, .agentBrowser(UUID())] }
        let replaced = await changed.open()
        XCTAssertEqual(replaced.error?.code, .stateChanged)
        XCTAssertNil(replaced.agentBrowser)

        let handedOff = Fixture()
        handedOff.onRecheck = { [weak handedOff] in handedOff?.phone = true }
        let blocked = await handedOff.open()
        XCTAssertEqual(blocked.error?.code, .blocked)
        XCTAssertNil(blocked.agentBrowser)
        XCTAssertEqual(handedOff.launches, 1)
    }

    @MainActor
    func testReattachmentPortChangeAndReplacedCallerCannotReturnStaleSelectors() async {
        let changes: [(Fixture) -> Void] = [
            { $0.createdAt = $0.createdAt.addingTimeInterval(1) },
            { $0.previewPort += 1 },
            { $0.peer = AgentBrowserPeer(startedAt: $0.peer.startedAt.addingTimeInterval(1), origin: $0.peer.origin) },
        ]
        for change in changes {
            let fixture = Fixture()
            fixture.onRecheck = { [weak fixture] in
                if let fixture { change(fixture) }
            }
            let response = await fixture.open()
            XCTAssertEqual(response.error?.code, .stateChanged)
            XCTAssertNil(response.agentBrowser)
            XCTAssertEqual(fixture.launches, 1)
        }
    }

    @MainActor
    func testUnavailableToolsAmbiguityAndPhoneControlNeverLaunch() async {
        let fixture = Fixture()
        for (error, code) in [(BrowserPreviewError.notInstalled, CLIErrorCode.unsupported), (.ambiguous, .ambiguousTarget)] {
            fixture.error = error
            let result = await fixture.open()
            XCTAssertEqual(result.error?.code, code)
            XCTAssertNil(result.agentBrowser)
        }
        fixture.error = nil
        fixture.phone = true
        let result = await fixture.open()
        XCTAssertEqual(result.error?.code, .blocked)
        XCTAssertNil(result.agentBrowser)
        XCTAssertEqual(fixture.launches, 0)
    }
}
