// ABOUTME: Exercises which worktrees a cleanup can target and how the overview reports the results.
// ABOUTME: All ownership and navigation checks use in-memory projects.

@testable import Dockyard
import XCTest

final class WorktreePruningTests: XCTestCase {
    private func checkout(_ name: String, merged: Bool = true) -> WorktreeInfo {
        WorktreeInfo(
            path: "/tmp/example/\(name)", branch: name, isDirty: false, isMain: false,
            hasUnpushedCommits: false, hasBranchCommits: !merged, headRevision: "confirmed",
            isMergedIntoBase: merged
        )
    }

    private func mergedPR(_ branch: String, head: String) -> GitHubPR {
        GitHubPR(number: 7, title: "Test change", state: "MERGED", branch: branch, url: "", headOID: head)
    }

    func testCountsExcludeMainActiveLockedDirtyAndUnverifiedCheckouts() {
        let eligible = checkout("ready")
        let active = checkout("owned")
        let main = WorktreeInfo(
            path: "/tmp/example/main", branch: "main", isDirty: false, isMain: true, hasUnpushedCommits: false,
            hasBranchCommits: false, headRevision: "main"
        )
        let dirty = WorktreeInfo(
            path: "/tmp/example/dirty", branch: "dirty", isDirty: true, isMain: false, hasUnpushedCommits: false,
            hasBranchCommits: false, headRevision: "dirty", isMergedIntoBase: true
        )
        var locked = checkout("locked")
        locked.isLocked = true
        var unavailable = checkout("unavailable")
        unavailable.statusUnavailable = true
        var unknown = checkout("unknown")
        unknown.headRevision = nil
        let ahead = checkout("ahead", merged: false)
        let choices = WorktreePruneChoices(
            worktrees: [main, active, dirty, eligible, locked, unavailable, unknown, ahead],
            inUse: [active.path], pullRequest: { _ in nil }
        )
        XCTAssertEqual(choices.merged.map(\.path), [eligible.path])
        XCTAssertTrue(choices.clean.isEmpty)
        XCTAssertEqual(choices.protected, [
            dirty.path: .dirty, locked.path: .locked, unavailable.path: .unverified, unknown.path: .unverified,
        ])
    }

    func testSquashMergeRequiresAnExactHeadEvenIfTheNameIsReused() {
        let verified = checkout("verified", merged: false)
        let changed = checkout("changed", merged: false)
        let unknown = checkout("missing", merged: false)
        let choices = WorktreePruneChoices(worktrees: [verified, changed, unknown], inUse: []) { name in
            self.mergedPR(name, head: name == "verified" ? "confirmed" : (name == "changed" ? "older" : ""))
        }
        XCTAssertEqual(choices.merged.map(\.path), [verified.path])
        XCTAssertTrue(choices.merged.first?.matchesMergedPR == true)
        XCTAssertEqual(choices.protected, [changed.path: .changed, unknown.path: .unverified])
        XCTAssertTrue(choices.clean.isEmpty)
    }

    func testPartialBatchAccountsForEveryPathAndReportsRetainedBranches() throws {
        let targets = try ["ok", "retained", "locked", "failed"].map {
            try XCTUnwrap(WorktreePruneTarget(worktree: checkout($0), pullRequest: nil))
        }
        var run = WorktreePruneRun(projectID: UUID(), targets: targets)
        XCTAssertEqual(run.next, targets[0])
        run.outcomes[targets[0].path] = .removed
        XCTAssertEqual(run.next, targets[1])
        run.outcomes[targets[1].path] = .branchRetained
        run.outcomes[targets[2].path] = .locked
        run.outcomes[targets[3].path] = .failed
        XCTAssertNil(run.next)
        XCTAssertEqual(run.removedPaths, [targets[0].path, targets[1].path])
        XCTAssertEqual(run.skipped, 1)
        XCTAssertEqual(run.failed, 1)
    }

    @MainActor
    func testDuplicateSubmissionIsBlockedAndAdoptionAfterConfirmationIsPreserved() async throws {
        let pruner = WorktreePruner()
        let projects = ProjectList()
        let project = Project(name: "Checkout", directory: "/tmp/example")
        projects.items = [project]
        let kept = checkout("keep")
        let targets = try [checkout("remove"), kept].map {
            try XCTUnwrap(WorktreePruneTarget(worktree: $0, pullRequest: nil))
        }
        let request = WorktreePruneRequest(projectID: project.id, directory: project.directory, merged: true, targets: targets)
        let job = try XCTUnwrap(pruner.start(request, projects: projects) { target, _ in
            XCTAssertEqual(target.name, "remove")
            return .removed
        })
        XCTAssertNotNil(pruner.runs[project.directory]?.next)
        pruner.dismiss(project.directory)
        XCTAssertNil(pruner.start(request, projects: projects) { _, _ in
            XCTFail("Second cleanup was not confirmed")
            return .failed
        })
        let adopted = Workstream(name: "Keep", worktreePath: kept.path)
        projects.items[0].workstreams.append(adopted)
        projects.items.insert(Project(name: "Other", directory: "/tmp/other"), at: 0)
        await job.value
        let report = try XCTUnwrap(pruner.runs[project.directory])
        XCTAssertEqual(report.outcomes, [targets[0].path: .removed, kept.path: .inUse])
        XCTAssertEqual(projects.items[1].workstreams.map(\.id), [adopted.id])
        XCTAssertNil(pruner.runs["/tmp/other"])
        XCTAssertNil(report.next)
        pruner.dismiss(project.directory)
        XCTAssertTrue(pruner.runs.isEmpty)
    }

    @MainActor
    func testRemovingProjectOrReplacingItAtTheSamePathInvalidatesTheBatch() async throws {
        let pruner = WorktreePruner()
        let projects = ProjectList()
        let project = Project(name: "Original", directory: "/tmp/example")
        let target = try XCTUnwrap(WorktreePruneTarget(worktree: checkout("keep"), pullRequest: nil))
        let request = WorktreePruneRequest(projectID: project.id, directory: project.directory, merged: false, targets: [target])
        projects.items = [Project(name: "Replacement", directory: project.directory)]
        let job = try XCTUnwrap(pruner.start(request, projects: projects) { _, _ in
            XCTFail("A replacement project must not be modified")
            return .failed
        })
        await job.value
        XCTAssertEqual(pruner.runs[project.directory]?.outcomes[target.path], .changed)
    }
}
