// ABOUTME: Tests for collapsed sidebar rail mapping, status bubbling, and mode persistence.

@testable import Dockyard
import XCTest

final class SidebarRailTests: XCTestCase {
    private static let testSuiteName = "dockyard.sidebar-rail.tests"
    private let defaults = UserDefaults(suiteName: testSuiteName)!

    override func tearDown() {
        defaults.removePersistentDomain(forName: Self.testSuiteName)
        super.tearDown()
    }

    func testProjectNumberMappingUsesManualOrder() {
        let oldest = Project(
            name: "oldest",
            directory: "/repo/oldest",
            id: UUID(),
            lastAccessedAt: Date(timeIntervalSince1970: 10)
        )
        let newest = Project(
            name: "newest",
            directory: "/repo/newest",
            id: UUID(),
            lastAccessedAt: Date(timeIntervalSince1970: 30)
        )
        let middle = Project(
            name: "middle",
            directory: "/repo/middle",
            id: UUID(),
            lastAccessedAt: Date(timeIntervalSince1970: 20)
        )

        let sorted = sidebarRailSortedProjects([oldest, newest, middle])

        XCTAssertEqual(sorted.map(\.id), [oldest.id, newest.id, middle.id])
        XCTAssertEqual(sorted.indices.map(sidebarRailProjectLabel), ["1", "2", "3"])
    }

    func testProjectIconMappingUsesIconWhenPresent() {
        let withEmoji = Project(name: "dockyard", directory: "/dockyard", icon: "🚀")
        let withSymbol = Project(name: "terminal", directory: "/terminal", icon: "terminal.fill")
        let withoutIcon = Project(name: "plain", directory: "/plain")

        let sorted = sidebarRailSortedProjects([withEmoji, withSymbol, withoutIcon])

        XCTAssertEqual(sidebarRailProjectLabel(for: sorted[0], at: 0), "🚀")
        XCTAssertEqual(sidebarRailProjectLabel(for: sorted[1], at: 1), "terminal.fill")
        XCTAssertEqual(sidebarRailProjectLabel(for: sorted[2], at: 2), "3")
    }

    func testWorkstreamLetterMappingUsesManualOrder() {
        let a = Workstream(name: "a", id: UUID(), lastAccessedAt: Date(timeIntervalSince1970: 10))
        let b = Workstream(name: "b", id: UUID(), lastAccessedAt: Date(timeIntervalSince1970: 30))
        let c = Workstream(name: "c", id: UUID(), lastAccessedAt: Date(timeIntervalSince1970: 20))

        let sorted = sidebarRailSortedWorkstreams([a, b, c])

        XCTAssertEqual(sorted.map(\.id), [a.id, b.id, c.id])
        XCTAssertEqual(sorted.indices.map(sidebarRailWorkstreamLabel), ["a", "b", "c"])
    }

    func testCollapsedProjectStatusPrefersWaitingThenWorkingThenIdle() {
        let working = Workstream(name: "working", id: UUID())
        let waiting = Workstream(name: "waiting", id: UUID())
        let idle = Workstream(name: "idle", id: UUID())
        let project = Project(name: "app", directory: "/app", workstreams: [idle, waiting, working])

        // Waiting wins over working so a project that needs input is never hidden.
        XCTAssertEqual(
            sidebarRailProjectStatus(
                for: project,
                agentStatesByWorkstreamID: [
                    idle.id: .idle,
                    waiting.id: .waiting,
                    working.id: .working,
                ],
                dirtyCountsByWorkstreamID: [:]
            ).agentState,
            .waiting
        )
        XCTAssertEqual(
            sidebarRailProjectStatus(
                for: project,
                agentStatesByWorkstreamID: [
                    idle.id: .idle,
                    working.id: .working,
                ],
                dirtyCountsByWorkstreamID: [:]
            ).agentState,
            .working
        )
        XCTAssertEqual(
            sidebarRailProjectStatus(
                for: project,
                agentStatesByWorkstreamID: [
                    idle.id: .idle,
                ],
                dirtyCountsByWorkstreamID: [:]
            ).agentState,
            .idle
        )
    }

    func testCollapsedProjectStatusKeepsDirtyCount() {
        let clean = Workstream(name: "clean", id: UUID())
        let dirty = Workstream(name: "dirty", id: UUID())
        let project = Project(name: "app", directory: "/app", workstreams: [clean, dirty])

        let status = sidebarRailProjectStatus(
            for: project,
            agentStatesByWorkstreamID: [:],
            dirtyCountsByWorkstreamID: [dirty.id: 4]
        )

        XCTAssertEqual(status, SidebarRailStatus(agentState: nil, dirtyCount: 4))
    }

    func testExpandedProjectShowsStatusPerWorkstream() {
        let waiting = Workstream(name: "waiting", id: UUID())
        let dirty = Workstream(name: "dirty", id: UUID())

        let waitingStatus = sidebarRailWorkstreamStatus(
            for: waiting,
            agentStatesByWorkstreamID: [waiting.id: .waiting],
            dirtyCountsByWorkstreamID: [dirty.id: 2]
        )
        let dirtyStatus = sidebarRailWorkstreamStatus(
            for: dirty,
            agentStatesByWorkstreamID: [waiting.id: .waiting],
            dirtyCountsByWorkstreamID: [dirty.id: 2]
        )

        XCTAssertEqual(waitingStatus, SidebarRailStatus(agentState: .waiting, dirtyCount: 0))
        XCTAssertEqual(dirtyStatus, SidebarRailStatus(agentState: nil, dirtyCount: 2))
    }

    func testSidebarRailStatusPropagatesUnreadCompletion() {
        let finished = Workstream(name: "finished", id: UUID())
        let idle = Workstream(name: "idle", id: UUID())
        let project = Project(name: "app", directory: "/app", workstreams: [idle, finished])

        let projectStatus = sidebarRailProjectStatus(
            for: project,
            agentStatesByWorkstreamID: [finished.id: .idle, idle.id: .idle],
            dirtyCountsByWorkstreamID: [:],
            unreadWorkstreamIDs: [finished.id]
        )
        XCTAssertTrue(projectStatus.hasUnreadCompletion)

        let finishedStatus = sidebarRailWorkstreamStatus(
            for: finished,
            agentStatesByWorkstreamID: [finished.id: .idle],
            dirtyCountsByWorkstreamID: [:],
            unreadWorkstreamIDs: [finished.id]
        )
        let idleStatus = sidebarRailWorkstreamStatus(
            for: idle,
            agentStatesByWorkstreamID: [idle.id: .idle],
            dirtyCountsByWorkstreamID: [:],
            unreadWorkstreamIDs: [finished.id]
        )
        XCTAssertTrue(finishedStatus.hasUnreadCompletion)
        XCTAssertFalse(idleStatus.hasUnreadCompletion)
    }

    func testWorkstreamStageStyleReviewStageShowsFilledPillWithoutReceding() {
        let style = WorkstreamStageStyle(
            displayStage: .review,
            isManuallySet: false,
            prNumber: 24
        )

        XCTAssertFalse(style.recedesRow)
        XCTAssertEqual(
            style.stagePill,
            WorkstreamStagePillStyle(
                appearance: .filled,
                iconSystemName: "arrow.triangle.pull",
                titleKey: "Review",
                prNumber: 24,
                showsManualMark: false
            )
        )
    }

    func testWorkstreamStageStyleDoneStageShowsOutlinePillAndRecedes() {
        let style = WorkstreamStageStyle(
            displayStage: .done,
            isManuallySet: false,
            prNumber: 24
        )

        XCTAssertTrue(style.recedesRow)
        XCTAssertEqual(
            style.stagePill,
            WorkstreamStagePillStyle(
                appearance: .outline,
                iconSystemName: "checkmark",
                titleKey: "Merged",
                prNumber: 24,
                showsManualMark: false
            )
        )
    }

    func testWorkstreamStageStyleNormalStageShowsNoPillUnlessManual() {
        XCTAssertNil(WorkstreamStageStyle(displayStage: .normal, isManuallySet: false, prNumber: nil).stagePill)

        XCTAssertEqual(
            WorkstreamStageStyle(displayStage: .normal, isManuallySet: true, prNumber: nil).stagePill,
            WorkstreamStagePillStyle(
                appearance: .bare,
                iconSystemName: nil,
                titleKey: "Working",
                prNumber: nil,
                showsManualMark: true
            )
        )
    }

    func testWorkstreamStageStyleManualDoneUsesDoneLabelAndManualMark() {
        let style = WorkstreamStageStyle(
            displayStage: .done,
            isManuallySet: true,
            prNumber: nil
        )

        XCTAssertEqual(style.stagePill?.titleKey, "Done")
        XCTAssertEqual(style.stagePill?.showsManualMark, true)
    }

    func testGitHubPRStagePillWithCodeRabbitFindingsUsesWarningTintAndBadgeForeground() throws {
        let payload: [String: Any] = [
            "number": 212,
            "title": "PR",
            "state": "OPEN",
            "headRefName": "feat",
            "url": "https://example.com/212",
            "statusCheckRollup": [
                ["name": "CodeRabbit", "status": "COMPLETED", "conclusion": "SUCCESS"],
            ],
            "latestReviews": [
                [
                    "author": ["login": "coderabbitai[bot]"],
                    "state": "COMMENTED",
                    "body": "**Actionable comments posted: 1**\n\n---\n<!-- autofix_checkbox_start -->",
                ],
            ],
        ]
        let pr = try XCTUnwrap(GitHubPR.decode(payload))
        let pill = try XCTUnwrap(pr.stagePill(isManuallySet: false))

        XCTAssertEqual(pill.appearance, .filled)
        XCTAssertEqual(pill.iconSystemName, "sparkles")
        XCTAssertEqual(pill.titleKey, "1")
        XCTAssertEqual(pill.prNumber, 212)
        XCTAssertEqual(pill.tintColor, DesignColor.statusWarning)
        XCTAssertEqual(pill.foregroundColor, DesignColor.badgeForeground)
    }

    func testSidebarModePersistenceRoundTripsAndKeepsLastVisibleMode() {
        SidebarMode.save(.collapsed, defaults: defaults)
        SidebarMode.save(.hidden, defaults: defaults)

        XCTAssertEqual(SidebarMode.load(defaults: defaults), .hidden)
        XCTAssertEqual(SidebarMode.loadLastVisible(defaults: defaults), .collapsed)

        SidebarMode.save(.expanded, defaults: defaults)

        XCTAssertEqual(SidebarMode.load(defaults: defaults), .expanded)
        XCTAssertEqual(SidebarMode.loadLastVisible(defaults: defaults), .expanded)
    }
}
