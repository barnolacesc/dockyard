// ABOUTME: Covers source update notices, guarded restarts and workspace restoration.
// ABOUTME: Verifies bounded output collection and parsing for update checks.

@testable import Dockyard
import Foundation
import XCTest

private enum UpdateCheckTestError: Error {
    case launch
}

private final class UpdateCheckProcessDouble: UpdateCheckProcess, @unchecked Sendable {
    var result: UpdateCheckProcessResult
    var runError: Error?
    private(set) var runCallCount = 0
    private(set) var waitCallCount = 0

    init(
        output: Data = Data(),
        terminationStatus: Int32 = 0,
        outputExceededLimit: Bool = false,
        didFinishOutput: Bool = true
    ) {
        result = UpdateCheckProcessResult(
            output: output,
            terminationStatus: terminationStatus,
            outputExceededLimit: outputExceededLimit,
            didFinishOutput: didFinishOutput
        )
    }

    func run() throws {
        runCallCount += 1
        if let runError { throw runError }
    }

    func waitForExit() -> UpdateCheckProcessResult {
        waitCallCount += 1
        return result
    }
}

final class AppUpdaterTests: XCTestCase {
    private func isolatedDefaults() throws -> UserDefaults {
        let suite = "AppUpdaterTests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        return defaults
    }

    func testLaterKeepsReleaseInSidebarWithoutNaggingOnPollChannelReturnOrRelaunch() throws {
        let defaults = try isolatedDefaults()
        var state = SourceUpdateState(defaults: defaults, appCommit: "aaaaaaa")
        state.checked(releaseTag: "v1.2.3", commitsAhead: 0)
        XCTAssertEqual(state.notice, .release("v1.2.3"))
        state.dismiss()
        XCTAssertNil(state.notice)
        XCTAssertTrue(state.canInstall)
        state.checked(releaseTag: "v1.2.3", commitsAhead: 0)
        XCTAssertNil(state.notice)

        state.checked(releaseTag: nil, commitsAhead: 2)
        XCTAssertEqual(state.notice, .commits(2))
        state.checked(releaseTag: nil, commitsAhead: 0)
        XCTAssertNil(state.current)
        state.checked(releaseTag: "v1.2.3", commitsAhead: 0)
        XCTAssertNil(state.notice)

        var relaunched = SourceUpdateState(defaults: defaults, appCommit: "aaaaaaa")
        relaunched.checked(releaseTag: "v1.2.3", commitsAhead: 0)
        XCTAssertEqual(relaunched.current, .release("v1.2.3"))
        XCTAssertNil(relaunched.notice)
        relaunched.checked(releaseTag: "v1.2.4", commitsAhead: 0)
        XCTAssertEqual(relaunched.notice, .release("v1.2.4"))
    }

    func testLaterOnMainQuietlyRefreshesTheSidebarAndScopesDismissalToTheRunningBuild() throws {
        let defaults = try isolatedDefaults()
        var state = SourceUpdateState(defaults: defaults, appCommit: "aaaaaaa")
        state.checked(releaseTag: nil, commitsAhead: 1)
        state.dismiss()
        state.checked(releaseTag: nil, commitsAhead: 3)
        XCTAssertNil(state.notice)
        XCTAssertEqual(state.current, .commits(3))
        XCTAssertTrue(state.canInstall)

        var relaunched = SourceUpdateState(defaults: defaults, appCommit: "aaaaaaa")
        relaunched.checked(releaseTag: nil, commitsAhead: 1)
        XCTAssertNil(relaunched.notice)
        relaunched.checked(releaseTag: nil, commitsAhead: 3)
        XCTAssertEqual(relaunched.notice, .commits(3))

        var updated = SourceUpdateState(defaults: defaults, appCommit: "bbbbbbb")
        updated.checked(releaseTag: nil, commitsAhead: 1)
        XCTAssertEqual(updated.notice, .commits(1))
    }

    func testInstallAfterLaterIgnoresStaleChecksAndDefersRestartIndependently() throws {
        let defaults = try isolatedDefaults()
        var state = SourceUpdateState(defaults: defaults, appCommit: "aaaaaaa")
        XCTAssertFalse(state.beginInstall())
        state.checked(releaseTag: "v1.2.3", commitsAhead: 0)
        state.dismiss()
        XCTAssertTrue(state.beginInstall())
        XCTAssertFalse(state.beginInstall())
        XCTAssertNil(state.notice)
        state.checked(releaseTag: nil, commitsAhead: 2)
        XCTAssertEqual(state.current, .release("v1.2.3"))
        XCTAssertNil(defaults.string(forKey: WhatsNewGate.pendingSourceUpdateCommitKey))

        state.finishInstall(succeeded: true)
        XCTAssertEqual(state.notice, .readyToRestart)
        XCTAssertFalse(state.beginInstall())
        state.dismiss()
        state.checked(releaseTag: nil, commitsAhead: 2)
        state.finishInstall(succeeded: true)
        XCTAssertNil(state.notice)
        XCTAssertEqual(state.current, .readyToRestart)
        let pending = defaults.string(forKey: WhatsNewGate.pendingSourceUpdateCommitKey)
        XCTAssertEqual(pending, "aaaaaaa")
        XCTAssertFalse(WhatsNewGate.sourceUpdateWasApplied(pendingCommit: pending, currentCommit: "aaaaaaa"))
        XCTAssertTrue(WhatsNewGate.sourceUpdateWasApplied(pendingCommit: pending, currentCommit: "bbbbbbb"))
    }

    func testFailedInstallAllowsRetryWithoutRepeatedNoticesOrPrematureWhatsNew() throws {
        let defaults = try isolatedDefaults()
        for tag in ["v1.2.3", nil] {
            var state = SourceUpdateState(defaults: defaults, appCommit: "aaaaaaa")
            state.checked(releaseTag: tag, commitsAhead: tag == nil ? 1 : 0)
            XCTAssertTrue(state.beginInstall())
            state.finishInstall(succeeded: false)
            state.checked(releaseTag: tag, commitsAhead: tag == nil ? 1 : 0)
            XCTAssertNil(state.notice)
            XCTAssertNil(defaults.string(forKey: WhatsNewGate.pendingSourceUpdateCommitKey))
            XCTAssertTrue(state.beginInstall())
        }
    }

    @MainActor
    func testAcceptedRestartRestoresWorkstreamTabsAndMatchesTheSameLiveAgent() throws {
        let defaults = try isolatedDefaults()
        let workstream = Workstream(name: "docs", worktreePath: "/repo/docs", codingCLI: "codex")
        let project = Project(name: "Example", directory: "/repo", workstreams: [workstream])
        let terminal = UUID(), browser = UUID(), agentBrowser = UUID()
        let tabs = WorkspaceTabSnapshot(
            tabs: [.agent, .browser(browser), .terminal(terminal), .agentBrowser(agentBrowser)],
            terminalCount: 1, browserCount: 2, activeTab: .terminal(terminal),
            browserURLs: [browser: "https://example.org/docs"]
        )
        SidebarSelection.workstream(workstream.id).save(defaults: defaults)
        WorkspaceTabSnapshotStore.save(tabs, for: workstream.id, defaults: defaults)

        let name = TmuxSession.codexSessionName(workstreamID: workstream.id)
        let sessions = LiveAgentSession.parse("\(name)\t$1\t0\t123\t%0\t\(workstream.id)\t/repo\t/repo/docs\tcodex")
        func plan(_ projects: [Project]) -> [AgentReconnection] {
            AgentReconnection.plan(
                projects: projects, sessions: sessions, tools: ToolStatus(), globalCLI: "codex",
                directoryExists: { $0 == "/repo/docs" }
            )
        }
        let before = plan([project])
        XCTAssertEqual(before.map(\.session.workstreamID), [workstream.id])
        let impact = UpdateRestartImpact(activeAgents: [workstream.id], tmuxAgents: [workstream.id])
        UpdateRestart().request(
            impact: impact, verified: Set(before.map(\.session.workstreamID)),
            confirm: {
                XCTFail("Verified agent should reconnect")
                return false
            },
            terminate: { ProjectStore.save([project], defaults: defaults) }
        )

        let projects = ProjectStore.load(defaults: defaults)
        let selected = try XCTUnwrap(SidebarSelection.loadSaved(defaults: defaults)?.workstreamID)
        XCTAssertEqual(projects.first?.workstreams.first?.id, selected)
        let restored = startupWorkspaceTabState(
            snapshot: nil, persistedSnapshot: WorkspaceTabSnapshotStore.load(for: selected, defaults: defaults)
        )
        XCTAssertEqual(restored.tabs, tabs.tabs)
        XCTAssertEqual(restored.activeTab, .terminal(terminal))
        XCTAssertEqual(restored.browserURLs, tabs.browserURLs)
        XCTAssertEqual(plan(projects), before)
        XCTAssertTrue(impact.needsConfirmation(verified: []))
    }

    @MainActor
    func testUpdateRestoresProjectAndMinimizedPanelWithTheSameTerminalIdentities() throws {
        let defaults = try isolatedDefaults()
        let project = Project(name: "Example", directory: "/repo")
        SidebarSelection.project(project.id).save(defaults: defaults)
        ProjectTerminalTabs(defaults: defaults).select(.terminal, for: project.id)
        let panel = GlobalTerminalState(userDefaults: defaults, workingDirectory: "/repo")
        let first = panel.addNewTab()
        let second = panel.addNewTab()
        panel.selectTab(first)
        panel.minimize()

        let root = ProjectTerminal.surfaceID(for: project.id)
        let inventory = [root, first, second].enumerated().map { index, id in
            "\(TerminalSession.name(for: id))\t\(id)\t$\(index)\t%\(index)\t\(100 + index)\t0"
        }.joined(separator: "\n")
        let sessions = TerminalSession.parse(inventory)
        let selected = try XCTUnwrap(SidebarSelection.loadSaved(defaults: defaults)?.projectID)
        let projectTabs = ProjectTerminalTabs(defaults: defaults)
        let restored = GlobalTerminalState(userDefaults: defaults, workingDirectory: "/repo")
        XCTAssertEqual(projectTabs.tabs[selected], .terminal)
        XCTAssertTrue(restored.isOpen)
        XCTAssertTrue(restored.isMinimized)
        XCTAssertEqual(restored.tabs, [first, second])
        XCTAssertEqual(restored.activeTabID, first)
        let ids = [ProjectTerminal.surfaceID(for: selected)] + restored.tabs
        XCTAssertEqual(ids.compactMap { sessions[$0]?.panePID }, [100, 101, 102])
    }

    @MainActor
    func testBusyTerminalCanCancelRestartEvenWhenAllAgentsAreVerified() {
        let id = UUID()
        let impact = UpdateRestartImpact(activeAgents: [id], tmuxAgents: [id], hasOtherTerminalJobs: true)
        var asked = false
        UpdateRestart().request(
            impact: impact, verified: [id],
            confirm: {
                asked = true
                return false
            },
            terminate: { XCTFail("A cancelled restart must not terminate the app") }
        )
        XCTAssertTrue(asked)
    }

    @MainActor
    func testVerifiedAgentsRestartWithoutASecondQuitDialog() {
        let agents: Set<UUID> = [UUID(), UUID()]
        let impact = UpdateRestartImpact(activeAgents: agents, tmuxAgents: agents)
        let restart = UpdateRestart()
        var terminations = 0
        restart.request(impact: impact, verified: agents, confirm: {
            XCTFail("Healthy agents should not require confirmation")
            return false
        }, terminate: {
            XCTAssertTrue(restart.requested)
            terminations += 1
            restart.request(impact: impact, verified: agents, confirm: { true }, terminate: { terminations += 1 })
        })
        XCTAssertEqual(terminations, 1)
        XCTAssertFalse(restart.requested)
    }

    @MainActor
    func testInterruptibleWorkCanCancelWithoutSchedulingALaterRelaunch() {
        let agent = UUID()
        let restart = UpdateRestart()
        let impact = UpdateRestartImpact(activeAgents: [agent], tmuxAgents: [agent])
        var confirmations = 0
        var terminations = 0
        for accepted in [false, true] {
            restart.request(impact: impact, verified: [], confirm: {
                confirmations += 1
                XCTAssertFalse(restart.requested)
                return accepted
            }, terminate: {
                XCTAssertTrue(restart.requested)
                terminations += 1
            })
            XCTAssertFalse(restart.requested)
            XCTAssertEqual(terminations, accepted ? 1 : 0)
        }
        XCTAssertEqual(confirmations, 2)
    }

    func testTerminalJobsAndDirectAgentsAreNeverProtectedByAnUnrelatedSession() {
        let id = UUID()
        XCTAssertFalse(UpdateRestartImpact().needsConfirmation(verified: []))
        XCTAssertTrue(UpdateRestartImpact(hasOtherTerminalJobs: true).needsConfirmation(verified: [id]))
        XCTAssertTrue(UpdateRestartImpact(activeAgents: [id]).needsConfirmation(verified: [id]))
        let impact = UpdateRestartImpact(activeAgents: [id, UUID()], tmuxAgents: [id])
        XCTAssertTrue(impact.needsConfirmation(verified: [id]))
    }

    func testRestartWarningIdentifiesOnlyTheAffectedWorkstreams() {
        let direct = Workstream(name: "manual")
        let stale = Workstream(name: "missing")
        let protected = Workstream(name: "persisted")
        let project = Project(name: "Example", directory: "/example", workstreams: [direct, stale, protected])
        let impact = UpdateRestartImpact(activeAgents: [direct.id, stale.id, protected.id], tmuxAgents: [stale.id, protected.id])
        let message = impact.confirmationMessage(verified: [direct.id, protected.id], projects: [project])
        XCTAssertTrue(message.contains("Example / manual"))
        XCTAssertTrue(message.contains("Example / missing"))
        XCTAssertFalse(message.contains("Example / persisted"))
    }

    func testSourceUpdateBuildsWithoutTerminatingRunningApp() {
        XCTAssertEqual(SourceUpdateBuildMode.resolve(configuration: "Debug"), "build")
        XCTAssertEqual(SourceUpdateBuildMode.resolve(configuration: "Release"), "install-bg")
    }

    func testLatestNewReleaseTagParsesFirstTag() {
        let process = UpdateCheckProcessDouble(output: Data("v0.2.7\nv0.2.6\n".utf8))

        let tag = UpdateCheckCommandRunner.latestNewReleaseTag(at: "/tmp/dockyard source", from: "123b4d0") {
            executableURL,
            arguments,
            workingDirectoryURL,
            maximumOutputBytes in
            XCTAssertEqual(executableURL.path, "/usr/bin/git")
            XCTAssertEqual(arguments, ["tag", "--merged", "origin/main", "--no-merged", "123b4d0", "--sort=-v:refname"])
            XCTAssertEqual(workingDirectoryURL.path, "/tmp/dockyard source")
            XCTAssertEqual(maximumOutputBytes, 64 * 1024)
            return process
        }

        XCTAssertEqual(tag, "v0.2.7")
        XCTAssertEqual(process.runCallCount, 1)
        XCTAssertEqual(process.waitCallCount, 1)
    }

    func testLatestNewReleaseTagFiltersOutNonReleaseAndPrereleaseTags() {
        let process = UpdateCheckProcessDouble(
            output: Data("custom-tag\nv0.2.8-beta.1\nv0.2.8-rc1\nv0.2.7\nv0.2.6\n".utf8)
        )

        let tag = UpdateCheckCommandRunner.latestNewReleaseTag(at: "/tmp/dockyard source", from: "123b4d0") { _, _, _, _ in
            process
        }

        XCTAssertEqual(tag, "v0.2.7")
    }

    func testLatestNewReleaseTagReturnsNilWhenEmpty() {
        let process = UpdateCheckProcessDouble(output: Data("".utf8))

        let tag = UpdateCheckCommandRunner.latestNewReleaseTag(at: "/tmp", from: "123b4d0") { _, _, _, _ in
            process
        }

        XCTAssertNil(tag)
    }

    func testLatestNewReleaseTagFallsBackToHeadForInvalidCommit() {
        let process = UpdateCheckProcessDouble(output: Data("v0.2.7\n".utf8))

        let tag = UpdateCheckCommandRunner.latestNewReleaseTag(at: "/tmp", from: "invalid_hash") { _, arguments, _, _ in
            XCTAssertEqual(arguments, ["tag", "--merged", "origin/main", "--no-merged", "HEAD", "--sort=-v:refname"])
            return process
        }

        XCTAssertEqual(tag, "v0.2.7")
    }

    @MainActor
    func testUpdateChannelDefaultsAndMigration() throws {
        let suiteName = "test.dockyard.updateChannel.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        // Default when nothing set
        XCTAssertEqual(AppUpdater.loadChannel(from: defaults), .releases)

        // Legacy bleedingEdge toggle migration
        defaults.set(true, forKey: "dockyard.bleedingEdge")
        XCTAssertEqual(AppUpdater.loadChannel(from: defaults), .mainCommits)

        // Explicit updateChannel overrides bleedingEdge
        defaults.set(UpdateChannel.releases.rawValue, forKey: AppUpdater.channelStorageKey)
        XCTAssertEqual(AppUpdater.loadChannel(from: defaults), .releases)

        defaults.set(UpdateChannel.mainCommits.rawValue, forKey: AppUpdater.channelStorageKey)
        XCTAssertEqual(AppUpdater.loadChannel(from: defaults), .mainCommits)
    }

    func testSuccessfulCountPreservesGitCommandAndWorkingDirectory() {
        let process = UpdateCheckProcessDouble(output: Data("  42\n".utf8))

        let count = UpdateCheckCommandRunner.commitsAhead(at: "/tmp/dockyard source", from: "123b4d0") {
            executableURL,
            arguments,
            workingDirectoryURL,
            maximumOutputBytes in
            XCTAssertEqual(executableURL.path, "/usr/bin/git")
            XCTAssertEqual(arguments, ["rev-list", "--count", "123b4d0..origin/main"])
            XCTAssertEqual(workingDirectoryURL.path, "/tmp/dockyard source")
            XCTAssertEqual(maximumOutputBytes, 64 * 1024)
            return process
        }

        XCTAssertEqual(count, 42)
        XCTAssertEqual(process.runCallCount, 1)
        XCTAssertEqual(process.waitCallCount, 1)
    }

    func testInvalidEmbeddedCommitFallsBackToHead() {
        let process = UpdateCheckProcessDouble(output: Data("0\n".utf8))

        let count = UpdateCheckCommandRunner.commitsAhead(at: "/tmp", from: "unknown") { _, arguments, _, _ in
            XCTAssertEqual(arguments, ["rev-list", "--count", "HEAD..origin/main"])
            return process
        }

        XCTAssertEqual(count, 0)
    }

    func testCollectorRetainsExactlyTheCapAcrossChunks() {
        let collector = UpdateCheckOutputCollector(maximumOutputBytes: 5)

        collector.ingest(Data("ab".utf8))
        collector.ingest(Data("cde".utf8))

        let snapshot = collector.snapshot
        XCTAssertEqual(snapshot.output, Data("abcde".utf8))
        XCTAssertFalse(snapshot.outputExceededLimit)
    }

    func testCollectorContinuesAcceptingChunksAfterOverflowWithoutGrowing() {
        let collector = UpdateCheckOutputCollector(maximumOutputBytes: 5)

        collector.ingest(Data("abc".utf8))
        collector.ingest(Data("def".utf8))
        collector.ingest(Data("ghi".utf8))

        let snapshot = collector.snapshot
        XCTAssertEqual(snapshot.output, Data("abcde".utf8))
        XCTAssertTrue(snapshot.outputExceededLimit)
    }

    func testFailsClosedOnOverflowIncompleteDrainAndNonzeroExit() {
        let overflow = UpdateCheckProcessDouble(
            output: Data("1".utf8),
            outputExceededLimit: true
        )
        XCTAssertNil(UpdateCheckCommandRunner.commitsAhead(at: "/tmp", from: "123b4d0") { _, _, _, _ in overflow })

        let incomplete = UpdateCheckProcessDouble(
            output: Data("1".utf8),
            didFinishOutput: false
        )
        XCTAssertNil(UpdateCheckCommandRunner.commitsAhead(at: "/tmp", from: "123b4d0") { _, _, _, _ in incomplete })

        let failed = UpdateCheckProcessDouble(
            output: Data("1".utf8),
            terminationStatus: 1
        )
        XCTAssertNil(UpdateCheckCommandRunner.commitsAhead(at: "/tmp", from: "123b4d0") { _, _, _, _ in failed })
    }

    func testFailsClosedOnMalformedInvalidAndNegativeOutput() {
        for output in [Data("many".utf8), Data([0xFF]), Data("-1".utf8)] {
            let process = UpdateCheckProcessDouble(output: output)
            XCTAssertNil(UpdateCheckCommandRunner.commitsAhead(at: "/tmp", from: "123b4d0") { _, _, _, _ in process })
        }
    }

    func testFailsClosedOnFactoryAndLaunchFailureWithoutWaiting() {
        XCTAssertNil(
            UpdateCheckCommandRunner.commitsAhead(at: "/tmp", from: "123b4d0") { _, _, _, _ in
                throw UpdateCheckTestError.launch
            }
        )

        let process = UpdateCheckProcessDouble()
        process.runError = UpdateCheckTestError.launch
        XCTAssertNil(UpdateCheckCommandRunner.commitsAhead(at: "/tmp", from: "123b4d0") { _, _, _, _ in process })
        XCTAssertEqual(process.runCallCount, 1)
        XCTAssertEqual(process.waitCallCount, 0)
    }

    func testFoundationProcessDrainsNoisyOutputBeforeReturning() throws {
        let process = FoundationUpdateCheckProcess(
            executableURL: URL(fileURLWithPath: "/bin/sh"),
            arguments: ["-c", "/usr/bin/yes 7 | /usr/bin/head -c 131072"],
            workingDirectoryURL: URL(fileURLWithPath: "/tmp"),
            maximumOutputBytes: 64 * 1024
        )

        try process.run()
        let result = process.waitForExit()

        XCTAssertEqual(result.terminationStatus, 0)
        XCTAssertTrue(result.didFinishOutput)
        XCTAssertTrue(result.outputExceededLimit)
        XCTAssertEqual(result.output.count, 64 * 1024)
    }
}
