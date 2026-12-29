// ABOUTME: Covers project scope, conditional refresh, stale results and session-local mutes.

@testable import Dockyard
import XCTest

private final class OverlapFixture: OverlapReading, @unchecked Sendable {
    enum Failure: Error { case unavailable }

    struct State {
        var base = "base"
        var nextBase: String?
        var heads: [String: String] = [:]
        var files: [String: Set<String>] = [:]
        var reads: [String] = []
        var inventoryCount = 0
        var pauseAtInventory: Int?
    }

    private let lock = NSLock()
    private var state = State()
    let resume = DispatchSemaphore(value: 0)

    func edit(_ change: (inout State) -> Void) {
        lock.withLock { change(&state) }
    }

    var snapshot: State {
        lock.withLock { state }
    }

    func project(_ count: Int = 5) -> OverlapProject {
        let directory = "/overlap-fixture-\(UUID().uuidString)"
        let items = (0 ..< count).map {
            OverlapProject.Item(id: UUID(), name: "task-\($0)", directory: directory + "/\($0)")
        }
        edit { data in
            for item in items {
                data.heads[item.directory] = item.name
                data.files[item.directory] = [item.name]
            }
        }
        return OverlapProject(id: UUID(), directory: directory, items: items)
    }

    func inventory(at _: String) throws -> OverlapGit.Inventory {
        let info = lock.withLock {
            state.inventoryCount += 1
            let current = state
            if let next = state.nextBase {
                state.base = next
                state.nextBase = nil
            }
            return current
        }
        if info.inventoryCount == info.pauseAtInventory {
            guard resume.wait(timeout: .now() + 5) == .success else { throw Failure.unavailable }
        }
        guard !info.base.isEmpty else { throw Failure.unavailable }
        return .init(baseName: "main", baseOID: info.base, heads: info.heads)
    }

    func changedPaths(
        at directory: String, head _: String, baseOID _: String, includeCommits _: Bool, commonDirectory _: String?
    ) throws -> Set<String> {
        edit { $0.reads.append(directory) }
        guard let paths = snapshot.files[directory] else { throw Failure.unavailable }
        return paths
    }
}

@MainActor
final class WorkstreamOverlapTests: XCTestCase {
    private let catalog = "Sources/Tour/WhatsNewCatalog.swift"

    func testActiveItemsExcludeDoneAndKeepReviewAndProjectCheckout() {
        let project = Project(name: "demo", directory: "/project", workstreams: [
            Workstream(name: "main"),
            Workstream(name: "ready", worktreePath: "/review", stage: .review),
            Workstream(name: "done", worktreePath: "/archived", stage: .done),
        ])
        let active = OverlapProject.active(in: project, environment: AppEnvironment())
        XCTAssertEqual(active.items.map(\.name), ["main", "ready"])
        XCTAssertEqual(active.items.map(\.directory), ["/project", "/review"])
    }

    func testFiveTasksReuseUnchangedPathsAndResolveOneMatch() async throws {
        let fixture = OverlapFixture()
        let scope = fixture.project()
        let scanner = OverlapScanner(reader: fixture)
        let a = scope.items[1], b = scope.items[4]
        fixture.edit {
            $0.files[a.directory] = [catalog, "Sources/àudio curt.swift"]
            $0.files[b.directory] = [catalog, "Sources/àudio curt.swift"]
        }
        let first = try await scanner.scan(scope)
        XCTAssertEqual(first.inputs.count, 5)
        XCTAssertEqual(first.pairs.count, 1)
        let pair = try XCTUnwrap(first.pairs.first)
        XCTAssertEqual(pair.first.id, a.id)
        XCTAssertEqual(pair.second.id, b.id)
        XCTAssertFalse(pair.maintenanceOnly)
        XCTAssertEqual(pair.paths, ["Sources/àudio curt.swift", catalog])
        XCTAssertEqual(first.affected(by: [b.directory + "/new"]), [b.id])
        XCTAssertNil(first.affected(by: [b.directory + "-other/file"]))
        XCTAssertEqual(first.affected(by: nil), Set(scope.items.map(\.id)))
        fixture.edit { $0.reads.removeAll() }
        _ = try await scanner.scan(scope, reusing: first)
        XCTAssertEqual(fixture.snapshot.reads, [])

        fixture.edit { $0.files[a.directory] = [catalog] }
        let second = try await scanner.scan(scope, reusing: first, invalidated: [a.id])
        XCTAssertEqual(fixture.snapshot.reads, [a.directory])
        XCTAssertTrue(try XCTUnwrap(second.pairs.first).maintenanceOnly)
        fixture.edit {
            $0.heads[b.directory] = "moved"
            $0.files[b.directory] = []
        }
        let third = try await scanner.scan(scope, reusing: second)
        XCTAssertEqual(fixture.snapshot.reads, [a.directory, b.directory])
        XCTAssertTrue(third.pairs.isEmpty)
        fixture.edit { $0.base = "new-base" }
        _ = try await scanner.scan(scope, reusing: third)
        XCTAssertEqual(fixture.snapshot.reads.count, 7)
    }

    func testMuteTracksBothTasksBaseAndAllPathsIncludingThoseBeyondTheLimit() async throws {
        let fixture = OverlapFixture()
        let scope = fixture.project(2)
        let scanner = OverlapScanner(reader: fixture)
        let a = scope.items[0], b = scope.items[1]
        let paths = Set((0 ..< 45).map { "Sources/\($0).swift" })
        fixture.edit { $0.files[a.directory] = paths; $0.files[b.directory] = paths }
        let report = try await scanner.scan(scope)
        let pair = try XCTUnwrap(report.pairs.first)
        XCTAssertEqual(pair.count, 45)
        XCTAssertEqual(pair.paths.count, 40)
        let mutes = OverlapMutes()
        mutes.toggle(pair, in: scope.id)
        XCTAssertTrue(mutes.contains(OverlapPair(b, a, paths: paths, base: "main@base"), in: scope.id))
        XCTAssertFalse(mutes.contains(pair, in: UUID()))
        XCTAssertFalse(mutes.contains(OverlapPair(a, b, paths: paths, base: "main@new"), in: scope.id))
        let more = OverlapPair(a, b, paths: paths.union(["zz"]), base: "main@base")
        XCTAssertEqual(pair.paths, more.paths)
        XCTAssertFalse(mutes.contains(more, in: scope.id))
        mutes.toggle(pair, in: scope.id)
        XCTAssertFalse(mutes.contains(pair, in: scope.id))
        mutes.toggle(pair, in: scope.id)
        fixture.edit { $0.files[a.directory] = [] }
        try await mutes.reconcile(scanner.scan(scope))
        XCTAssertFalse(mutes.contains(pair, in: scope.id))
    }

    func testMissingWorktreesFailuresAndDuplicateCheckoutAreUnknown() async throws {
        let fixture = OverlapFixture()
        let scope = fixture.project()
        let scanner = OverlapScanner(reader: fixture)
        let a = scope.items[0], b = scope.items[1]
        var items = scope.items
        items[2] = .init(id: items[2].id, name: "duplicate", directory: items[3].directory)
        fixture.edit {
            $0.heads[a.directory] = nil
            $0.files[b.directory] = nil
        }
        let result = try await scanner.scan(.init(id: scope.id, directory: scope.directory, items: items))
        XCTAssertEqual(result.unavailable.map(\.id), items.prefix(4).map(\.id))
        XCTAssertEqual(fixture.snapshot.reads, [b.directory, items[4].directory])
        XCTAssertEqual(result.inputs.count, 1)
        XCTAssertTrue(result.pairs.isEmpty)
        let huge = fixture.project(OverlapScanner.maxWorkstreams + 1)
        do {
            _ = try await scanner.scan(huge)
            XCTFail("Must never silently compare a subset")
        } catch OverlapScanner.Failure.tooMany {}
        XCTAssertEqual(fixture.snapshot.inventoryCount, 2)
    }

    func testMetadataInvalidatesOnlyTheRightWorktreeAndNeverTreatsLocksAsEdits() {
        let scope = OverlapFixture().project(2)
        let a = scope.items[0], b = scope.items[1]
        let common = scope.directory + "/.git"
        let linked = common + "/worktrees/task"
        let report = OverlapReport(
            project: scope, baseName: "main", baseOID: "base",
            inputs: [
                a.id: .init(directory: scope.directory, head: "A", paths: []),
                b.id: .init(directory: b.directory, head: "B", paths: []),
            ],
            unavailable: [], pairs: [], checkedAt: Date(),
            commonDirectory: common, gitDirectories: [a.id: common, b.id: linked]
        )
        XCTAssertEqual(report.affected(by: [linked + "/index"]), [b.id])
        XCTAssertEqual(report.affected(by: [linked + "/HEAD"]), [b.id])
        XCTAssertEqual(report.affected(by: [common + "/index"]), [a.id])
        XCTAssertEqual(report.affected(by: [common + "/packed-refs"]), [])
        XCTAssertEqual(report.affected(by: [common + "/refs/remotes/origin/main"]), [])
        XCTAssertEqual(report.affected(by: [common + "/info/exclude"]), [a.id, b.id])
        XCTAssertEqual(report.affected(by: nil), [a.id, b.id])
        XCTAssertNil(report.affected(by: [common + "/objects/aa/object", linked + "/index.lock"]))
        XCTAssertNil(report.affected(by: [common + "/worktrees/other/index"]))
    }

    func testManualRefreshChecksDirtyFilesEvenWithoutAFileEvent() async throws {
        let fixture = OverlapFixture()
        let scope = fixture.project(2)
        let monitor = OverlapMonitor(scanner: OverlapScanner(reader: fixture))
        defer { monitor.close() }
        fixture.edit { data in
            for item in scope.items {
                data.files[item.directory] = ["shared"]
            }
        }
        monitor.open(scope)
        try await waitFor {
            if case let .ready(report) = monitor.phase { return report.pairs.count == 1 }
            return false
        }
        fixture.edit { $0.files[scope.items[1].directory] = [] }
        monitor.refresh()
        try await waitFor {
            if case let .ready(report) = monitor.phase { return report.pairs.isEmpty }
            return false
        }
        XCTAssertEqual(fixture.snapshot.reads.count, 4)
    }

    func testChangingBaseDuringReadRejectsTheWholeSnapshot() async throws {
        let fixture = OverlapFixture()
        let scope = fixture.project(2)
        fixture.edit { $0.nextBase = "new-head" }
        do {
            _ = try await OverlapScanner(reader: fixture).scan(scope)
            XCTFail("A changed base must invalidate all stale comparisons")
        } catch OverlapScanner.Failure.changed {}
    }

    func testLateReadCannotRestoreRemovedTaskOrAnotherProject() async throws {
        let fixture = OverlapFixture()
        let first = fixture.project(3)
        let second = fixture.project(2)
        let monitor = OverlapMonitor(scanner: OverlapScanner(reader: fixture))
        defer { monitor.close() }
        fixture.edit { data in
            data.pauseAtInventory = 2
            for item in first.items {
                data.files[item.directory] = ["private"]
            }
        }
        monitor.open(first)
        try await waitFor { fixture.snapshot.inventoryCount == 2 }
        monitor.open(second)
        fixture.resume.signal()
        try await waitFor {
            if case let .ready(report) = monitor.phase { return report.project == second && report.pairs.isEmpty }
            return false
        }
        fixture.edit { $0.pauseAtInventory = $0.inventoryCount + 2 }
        monitor.open(first)
        try await waitFor { fixture.snapshot.inventoryCount == fixture.snapshot.pauseAtInventory }
        let remaining = OverlapProject(id: first.id, directory: first.directory, items: Array(first.items.dropLast()))
        monitor.open(remaining)
        fixture.resume.signal()
        try await waitFor {
            if case let .ready(report) = monitor.phase { return report.project == remaining && report.pairs.count == 1 }
            return false
        }
        monitor.close()
        monitor.filesChanged(nil)
        if case .collapsed = monitor.phase {} else { XCTFail("A late event reopened the comparison") }
    }

    func testGitFailureEvictsPriorResultAndFurtherRefreshCanRecover() async throws {
        let fixture = OverlapFixture()
        let scope = fixture.project(2)
        let monitor = OverlapMonitor(scanner: OverlapScanner(reader: fixture))
        defer { monitor.close() }
        fixture.edit { data in
            for item in scope.items {
                data.files[item.directory] = ["shared"]
            }
        }
        monitor.open(scope)
        try await waitFor {
            if case let .ready(report) = monitor.phase { return report.pairs.count == 1 }
            return false
        }
        fixture.edit { $0.base = "" }
        monitor.refresh()
        try await waitFor {
            if case .unavailable = monitor.phase { return true }
            return false
        }
        fixture.edit { $0.base = "stable"; $0.files[scope.items[0].directory] = [] }
        monitor.refresh()
        try await waitFor {
            if case let .ready(report) = monitor.phase { return report.pairs.isEmpty }
            return false
        }
    }

    func testSharedFilesTourIsPassiveAndLocalized() throws {
        let entry = try XCTUnwrap(WhatsNewCatalog.releases.flatMap(\.entries).first { $0.tourFlowID == SharedFilesFlow.id })
        let flow = try XCTUnwrap(TourFlowCatalog.make(flowID: SharedFilesFlow.id))
        XCTAssertEqual(flow.steps.count, 3)
        for step in flow.steps {
            XCTAssertNil(step.onEnter)
            if case .manual = step.advance {} else { XCTFail("Unexpected automatic action") }
        }
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        for code in ["en", "ca"] {
            let url = root.appendingPathComponent("Localization/\(code).lproj/Localizable.strings")
            let data = try Data(contentsOf: url)
            let table = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String])
            for key in [entry.titleKey, entry.bodyKey] + flow.steps.flatMap({ [$0.titleKey, $0.bodyKey] }) {
                XCTAssertFalse(try XCTUnwrap(table[key], "\(code) missing \(key)").isEmpty)
            }
        }
    }

    private func waitFor(_ predicate: @MainActor () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(3)
        while !predicate() {
            if ContinuousClock.now > deadline {
                XCTFail("The expected overlap state was never reached")
                throw OverlapFixture.Failure.unavailable
            }
            try await Task.sleep(for: .milliseconds(10))
        }
    }
}
