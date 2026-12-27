// ABOUTME: Exercises native SwiftUI sizing for the expanded sidebar.
// ABOUTME: Hidden actions must not compete with titles, even in Git repositories.

@testable import Dockyard
import SwiftUI
import XCTest

@MainActor
final class SidebarLayoutTests: XCTestCase {
    private func projectRow(isGitRepo: Bool) -> SidebarProjectRow {
        let project = Project(
            name: "trailtrace-next",
            directory: "~/repos/trailtrace-next",
            workstreams: [Workstream(name: "maps")]
        )
        return SidebarProjectRow(
            project: project, isSelected: false, isExpanded: true, onToggle: {},
            isGitRepo: isGitRepo, onAdd: {}, onAddWithPermissions: {}, onAddWithoutPermissions: {},
            onOpenTerminal: {}, onSetColor: { _ in }, onSetIcon: { _ in }, onOpenIconPicker: {}, onDelete: {}
        )
    }

    func testHiddenActionsDontConsumeProjectWidth() {
        let git = NSHostingView(rootView: projectRow(isGitRepo: true).fixedSize()).fittingSize
        let plain = NSHostingView(rootView: projectRow(isGitRepo: false).fixedSize()).fittingSize

        XCTAssertEqual(git, plain)
        // The default 200-point sidebar leaves 168 points inside the native list insets.
        XCTAssertLessThanOrEqual(git.width, 168)
    }

    func testOnlyDuplicateProjectNamesNeedPaths() {
        let client = Project(name: "app", directory: "/projects/client/app")
        let server = Project(name: "app", directory: "/projects/server/app")
        let lone = Project(name: "cv", directory: "/projects/cv")
        XCTAssertEqual(
            sidebarProjectSubtitles(for: [client, server, lone]),
            [client.id: "/projects/client", server.id: "/projects/server"]
        )
        XCTAssertTrue(sidebarProjectSubtitles(for: [client, lone]).isEmpty)
    }

    func testDuplicateCustomNamesKeepDistinctDirectoryNames() {
        let a = Project(name: "Site", directory: "/projects/marketing")
        let b = Project(name: "Site", directory: "/projects/blog")
        XCTAssertEqual(sidebarProjectSubtitles(for: [a, b]), [a.id: a.directory, b.id: b.directory])
    }

    func testProjectNameWrapsOnlyWhenNeeded() {
        let row = projectRow(isGitRepo: true)
        let narrow = NSHostingView(rootView: row.frame(width: 128)).fittingSize
        let standard = NSHostingView(rootView: row.frame(width: 168)).fittingSize
        let wide = NSHostingView(rootView: row.frame(width: 318)).fittingSize

        XCTAssertGreaterThan(narrow.height, standard.height)
        XCTAssertEqual(standard.height, wide.height)
        XCTAssertLessThanOrEqual(standard.height, 30)
    }

    func testBranchSharesRowOnlyWhenBothLabelsFit() {
        let row = SidebarWorkstreamRow(
            name: "improve-vpn", branchName: "dy/improve-vpn", isPathValid: true,
            uncommittedCount: 3, onRemove: {}, onPurge: {}
        )
        let narrow = NSHostingView(rootView: row.frame(width: 168)).fittingSize
        let wide = NSHostingView(rootView: row.frame(width: 300)).fittingSize
        XCTAssertGreaterThan(narrow.height, wide.height)
    }

    func testSelectingOneAgentDoesNotAddAnotherRow() {
        var row = SidebarWorkstreamRow(
            name: "attention", branchName: "feat/attention-browser", agentState: .working,
            isPathValid: true, taskDescription: "Attention Browser", uncommittedCount: 19,
            onRemove: {}, onPurge: {}
        )
        let before = NSHostingView(rootView: row.frame(width: 300)).fittingSize
        row.isSelected = true
        let selected = NSHostingView(rootView: row.frame(width: 300)).fittingSize
        XCTAssertEqual(before, selected)
    }

    func testPRBadgesMoveBelowBranchInNarrowWorkstream() {
        let pr = GitHubPR(
            number: 114, title: "Add offline maps for mountain trails", state: "OPEN",
            branch: "feat/maps", url: "https://example.com/pull/114", checks: [],
            mergeStateStatus: "DIRTY", fetchedAt: .now
        )
        let row = SidebarWorkstreamRow(
            name: "maps", branchName: pr.branch, isPathValid: true,
            prTitle: pr.title, prNumber: pr.number, prState: pr.state, pullRequest: pr,
            onRemove: {}, onPurge: {}
        )
        .environmentObject(AppEnvironment())

        let narrow = NSHostingView(rootView: row.frame(width: 168)).fittingSize
        let wide = NSHostingView(rootView: row.frame(width: 318)).fittingSize
        XCTAssertGreaterThan(narrow.height, wide.height)
    }

    func testOpenTabsAddSubRowsBelowWorkstream() {
        let browserID = UUID()
        let agentBrowserID = UUID()
        let baseline = SidebarWorkstreamRow(
            name: "terminal-browser", branchName: "dy/terminal-browser", isPathValid: true,
            onRemove: {}, onPurge: {}
        )
        let withTabs = SidebarWorkstreamRow(
            name: "terminal-browser",
            branchName: "dy/terminal-browser",
            openTabs: [
                SidebarWorkstreamTab(
                    id: browserID,
                    tab: .browser(browserID),
                    kind: .browser,
                    title: "localhost:3000",
                    detail: "http://localhost:3000/",
                    isActive: false
                ),
                SidebarWorkstreamTab(
                    id: agentBrowserID,
                    tab: .agentBrowser(agentBrowserID),
                    kind: .agentBrowser,
                    title: "Agent Browser",
                    detail: nil,
                    isActive: true
                ),
            ],
            isPathValid: true,
            onRemove: {},
            onPurge: {}
        )

        let baselineSize = NSHostingView(rootView: baseline.frame(width: 220)).fittingSize
        let withTabsSize = NSHostingView(rootView: withTabs.frame(width: 220)).fittingSize
        XCTAssertGreaterThan(withTabsSize.height, baselineSize.height)
    }

    func testOpenProjectTerminalAddsSubRowBelowProject() {
        let project = Project(
            name: "dockyard",
            directory: "~/repos/dockyard",
            workstreams: [Workstream(name: "sidebar")]
        )
        let baseline = SidebarProjectRow(
            project: project, isSelected: false, isExpanded: true, onToggle: {},
            isGitRepo: true, onAdd: {}, onAddWithPermissions: {}, onAddWithoutPermissions: {},
            onOpenTerminal: {}, onSetColor: { _ in }, onSetIcon: { _ in }, onOpenIconPicker: {}, onDelete: {}
        )
        let terminal = SidebarProjectTerminal(
            projectID: project.id,
            surfaceID: ProjectTerminal.surfaceID(for: project.id),
            detectedCLI: .agy,
            terminalTitle: "agy",
            isActive: true
        )
        let withTerminal = SidebarProjectRow(
            project: project, isSelected: true, isProjectRowSelected: true, openTerminal: terminal,
            isExpanded: true, onToggle: {},
            isGitRepo: true, onAdd: {}, onAddWithPermissions: {}, onAddWithoutPermissions: {},
            onOpenTerminal: {}, onSetColor: { _ in }, onSetIcon: { _ in }, onOpenIconPicker: {}, onDelete: {}
        )

        let baselineSize = NSHostingView(rootView: baseline.frame(width: 200)).fittingSize
        let withTerminalSize = NSHostingView(rootView: withTerminal.frame(width: 200)).fittingSize
        XCTAssertGreaterThan(withTerminalSize.height, baselineSize.height)
    }
}
