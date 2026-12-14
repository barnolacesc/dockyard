// ABOUTME: Exercises the floating Attention queue, regular browser selection and live previews.

import AppKit
@testable import Dockyard
import XCTest

@MainActor
final class AttentionBrowserTests: XCTestCase {
    func testWaitingQueueAndSidebarExcludeDoneAndNonWaitingWorkstreams() {
        let pending = Workstream(name: "pending", worktreePath: "/pending", codingCLI: "codex")
        let working = Workstream(name: "working")
        let review = Workstream(name: "review", stage: .review)
        let ready = Workstream(name: "ready")
        let done = Workstream(name: "done", stage: .done)
        let projects = [Project(name: "App", directory: "/app", workstreams: [working, pending, review, ready, done])]
        let states: [UUID: AgentState] = [pending.id: .waiting, working.id: .working, review.id: .idle, done.id: .waiting]
        let groups = AttentionWorkstream.grouped(
            projects: projects, states: states, tools: ToolStatus(), globalCLI: "claude",
            taskDescription: { $0 == "/pending" ? "Choose an icon" : nil }
        )

        XCTAssertEqual(AttentionCategory.counts(in: projects, states: states, unread: []).waiting, 1)
        XCTAssertEqual(groups[.needsYou]?.map(\.id), [pending.id])
        XCTAssertEqual(groups[.needsYou]?.first?.taskDescription, "Choose an icon")
        XCTAssertEqual(groups[.needsYou]?.first?.codingCLI, .codex)
        XCTAssertEqual(groups[.inProgress]?.map(\.id), [working.id])
        XCTAssertEqual(groups[.review]?.map(\.id), [review.id])
        XCTAssertEqual(groups[.ready]?.map(\.id), [ready.id])
    }

    func testUnreadCompletionsStayInTheOverviewAndNeverEnterTheFloatingBar() {
        let waiting = Workstream(name: "waiting")
        let finished = Workstream(name: "finished", stage: .review)
        let running = Workstream(name: "running")
        let done = Workstream(name: "archived", stage: .done)
        let rows = [waiting, finished, running, done]
        let projects = [Project(name: "App", directory: "/app", workstreams: rows)]
        let states: [UUID: AgentState] = [waiting.id: .waiting, running.id: .working, finished.id: .idle]
        let unread = Set(rows.map(\.id))
        let counts = AttentionCategory.counts(in: projects, states: states, unread: unread)
        let groups = AttentionWorkstream.grouped(
            projects: projects, states: states, tools: ToolStatus(), globalCLI: "claude",
            unread: unread, muted: [waiting.id], taskDescription: { _ in nil }
        )
        XCTAssertEqual(counts.waiting, 1)
        XCTAssertEqual(counts.finished, 1)
        XCTAssertEqual(groups[.justFinished]?.map(\.id), [finished.id])
        XCTAssertEqual(groups[.inProgress]?.map(\.id), [running.id])
        var state = AttentionPanelState()
        state.update(groups.values.flatMap { $0 })
        XCTAssertEqual(state.waiting.map(\.id), [waiting.id])
        XCTAssertEqual(state.waiting.first?.isMuted, true)
        XCTAssertFalse(state.select(finished.id))
    }

    func testWaitingWorkstreamsAreIdentifiedAcrossProjectsAndDisappearOnResume() {
        let first = Workstream(name: "main", lastAccessedAt: .distantPast)
        let second = Workstream(name: "main", lastAccessedAt: .now, stage: .review)
        let projects = [
            Project(name: "App", directory: "/app", workstreams: [first]),
            Project(name: "Website", directory: "/site", workstreams: [second]),
        ]
        func waiting(_ states: [UUID: AgentState]) -> [AttentionWorkstream] {
            AttentionWorkstream.grouped(
                projects: projects, states: states, tools: ToolStatus(), globalCLI: "claude",
                taskDescription: { _ in nil }
            )[.needsYou, default: []]
        }
        let rows = waiting([first.id: .waiting, second.id: .waiting])
        XCTAssertEqual(rows.map(\.id), [second.id, first.id])
        XCTAssertEqual(rows.map(\.projectName), ["Website", "App"])
        XCTAssertEqual(waiting([first.id: .waiting, second.id: .working]).map(\.id), [first.id])
        XCTAssertTrue(waiting([second.id: .idle]).isEmpty)
    }

    func testBrowserDefaultsToTheSystemBrowserAndSupportsAnAttentionOnlyOverride() {
        let brave = AppInfo(name: "Brave", bundleID: "com.brave.Browser")
        let safari = AppInfo(name: "Safari", bundleID: "com.apple.Safari")
        let other = AppInfo(name: "Other", bundleID: "test.browser")
        func choice(_ preferred: String = "", system: AppInfo? = nil) -> String? {
            AttentionBrowserLauncher.browser(preferredID: preferred, installed: [safari, brave], system: system)?.bundleID
        }

        XCTAssertEqual(choice(system: brave), brave.bundleID)
        XCTAssertEqual(choice(brave.bundleID, system: safari), brave.bundleID)
        XCTAssertEqual(choice("removed", system: brave), brave.bundleID)
        XCTAssertEqual(choice(system: other), other.bundleID)
        XCTAssertEqual(choice(), safari.bundleID)
        XCTAssertNil(AttentionBrowserLauncher.browser(preferredID: "", installed: [], system: nil))
    }

    func testOpeningTheBrowserDoesNotRequestANewPageUnlessAShortcutWasChosen() {
        XCTAssertNil(AttentionBrowserDestination.current.url)
        XCTAssertEqual(AttentionBrowserDestination.youtube.url?.absoluteString, "https://www.youtube.com/")
        XCTAssertEqual(AttentionBrowserDestination.x.url?.absoluteString, "https://x.com/")
    }

    func testBarOnlyPreviewsWaitingAgentsAndNeverReopensAResumedAgent() {
        let first = row()
        let second = row()
        let working = row(.inProgress)
        var state = AttentionPanelState()
        state.update([first, second, working])
        XCTAssertEqual(state.waiting.map(\.id), [first.id, second.id])
        XCTAssertNil(state.selected)
        XCTAssertTrue(state.select(first.id))
        XCTAssertFalse(state.select(working.id))
        XCTAssertEqual(state.selected, first)
        XCTAssertTrue(state.select(second.id))
        state.update([second])
        XCTAssertEqual(state.selected, second)
        state.update([first])
        XCTAssertNil(state.selectedID)
        XCTAssertFalse(state.select(second.id))
        state.update([first, second])
        XCTAssertNil(state.selected)
    }

    func testBarExpandsFromTheSameCornerAndStaysInsideTheScreen() {
        let screen = NSRect(x: -1440, y: 120, width: 1440, height: 900)
        let first = row()
        var state = AttentionPanelState()
        let empty = state.frame(anchoredAt: nil, on: screen)
        XCTAssertEqual(empty.height, AttentionPanelState.barHeight)
        XCTAssertLessThan(empty.maxY, screen.maxY)
        state.update([first])
        let waiting = state.frame(anchoredAt: nil, on: screen)
        XCTAssertEqual(empty.minX, waiting.minX)
        XCTAssertLessThan(waiting.maxX, screen.midX)
        state.select(first.id)
        let expanded = state.frame(anchoredAt: nil, on: screen)
        XCTAssertGreaterThan(expanded.height, waiting.height)
        XCTAssertEqual(expanded.maxY, waiting.maxY)
        XCTAssertEqual(expanded.minX, waiting.minX)
        let anchor = NSPoint(x: -735, y: 762)
        let dragged = state.frame(anchoredAt: anchor, on: screen)
        XCTAssertEqual(dragged.minX, anchor.x)
        XCTAssertEqual(dragged.maxY, anchor.y)
        let smaller = NSRect(x: 0, y: 0, width: 512, height: 370)
        XCTAssertTrue(smaller.contains(state.frame(anchoredAt: anchor, on: smaller)))
        state.select(nil)
        XCTAssertEqual(state.frame(anchoredAt: nil, on: screen), waiting)
    }

    func testFloatingBarDoesNotActivateDockyardOrTakeKeyboardFocusAtRest() {
        let panel = AttentionPanel()
        defer { panel.close() }

        XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
        XCTAssertTrue(panel.collectionBehavior.contains(.canJoinAllApplications))
        XCTAssertTrue(panel.collectionBehavior.contains(.canJoinAllSpaces))
        XCTAssertTrue(panel.collectionBehavior.contains(.fullScreenAuxiliary))
        XCTAssertEqual(panel.level, .floating)
        XCTAssertFalse(panel.hidesOnDeactivate)
        XCTAssertFalse(panel.canBecomeMain)
        XCTAssertFalse(panel.canBecomeKey)
        panel.acceptsInput = true
        XCTAssertTrue(panel.canBecomeKey)
    }

    func testPreviewDoesNotStartMissingAgentAndClosedBarDoesNotClaimNotifications() throws {
        let controller = AttentionPanelController()
        let cache = TerminalSurfaceCache()
        let waiting = row()
        controller.show([waiting], cache: cache)
        defer { controller.dismiss() }
        let panel = try XCTUnwrap(controller.panel)
        panel.orderOut(nil)
        XCTAssertTrue(controller.preview(waiting.id))
        panel.contentView?.layoutSubtreeIfNeeded()
        XCTAssertEqual(controller.state.selected, waiting)
        XCTAssertFalse(panel.canBecomeKey)
        XCTAssertNil(cache.existingAgentView(for: waiting.id))
        XCTAssertFalse(cache.isSurfaceCached(for: waiting.id))
        controller.update([])
        XCTAssertNil(controller.state.selected)
        controller.dismiss()
        XCTAssertFalse(controller.preview(waiting.id))
        XCTAssertFalse(controller.isPresented)
        XCTAssertNil(panel.contentView)
    }

    private func row(_ category: AttentionCategory = .needsYou) -> AttentionWorkstream {
        AttentionWorkstream(id: UUID(), projectName: "App", projectColor: nil, workstreamName: "main", lastAccessedAt: .now,
                            category: category, codingCLI: .claude, taskDescription: nil, isMuted: false)
    }

    func testWhatsNewOffersManualBrowserTour() throws {
        let entry = try XCTUnwrap(WhatsNewCatalog.releases.flatMap(\.entries).first { $0.tourFlowID == AttentionBrowserFlow.id })
        let flow = try XCTUnwrap(TourFlowCatalog.make(flowID: XCTUnwrap(entry.tourFlowID)))
        XCTAssertEqual(flow.steps.compactMap(\.anchor), [.attentionBrowser, .attentionBar])
        XCTAssertTrue(flow.steps.allSatisfy { $0.onEnter == nil })
    }
}
