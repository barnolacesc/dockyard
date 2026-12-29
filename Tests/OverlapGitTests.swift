// ABOUTME: Exercises overlap discovery in disposable repositories and linked worktrees.

@testable import Dockyard
import XCTest

final class OverlapGitTests: XCTestCase {
    private var root: URL!
    private var repository: URL!
    private var gitPath: String!
    private var reader: OverlapGit {
        OverlapGit(gitPath: gitPath)
    }

    override func setUpWithError() throws {
        try super.setUpWithError()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("overlap-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        root = directory
        repository = directory.appendingPathComponent("repositori principal")
        try FileManager.default.createDirectory(at: repository, withIntermediateDirectories: false)

        // Isolate both fixture setup and production reads from user hooks, excludes,
        // signing settings and any inherited GIT_DIR or GIT_WORK_TREE.
        let executable = directory.appendingPathComponent("git")
        let script = #"""
        #!/bin/sh
        exec /usr/bin/env -i HOME="$(/usr/bin/dirname "$0")" PATH=/usr/bin:/bin LC_ALL=C \
          GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_TERMINAL_PROMPT=0 GIT_OPTIONAL_LOCKS=0 \
          /usr/bin/git -c core.hooksPath=/dev/null -c user.name=Fixture -c user.email=fixture@example.invalid "$@"
        """#
        try Data(script.utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        gitPath = executable.path
        try git(["init", "-q", "-b", "main"])
    }

    @discardableResult
    private func git(
        _ args: [String], in directory: URL? = nil, file: StaticString = #filePath, line: UInt = #line
    ) throws -> String {
        let result = GitInspector.runGit(gitPath: gitPath, args: args, in: directory?.path ?? repository.path, timeout: 5)
        return try XCTUnwrap(result, "Fixture git \(args[0]) failed", file: file, line: line)
            .trimmingCharacters(in: .newlines)
    }

    private func write(_ value: String, to path: String, in directory: URL) throws {
        try Data(value.utf8).write(to: directory.appendingPathComponent(path))
    }

    private func canonical(_ url: URL) -> String {
        OverlapGit.physicalPath(url.path)
    }

    private func paths(in directory: URL, using inventory: OverlapGit.Inventory, includeCommits: Bool = true) throws -> Set<String> {
        let head = try XCTUnwrap(inventory.heads[canonical(directory)])
        return try reader.changedPaths(
            at: directory.path, head: head, baseOID: inventory.baseOID,
            includeCommits: includeCommits, commonDirectory: inventory.commonDirectory
        )
    }

    func testRawFileEventsUsePhysicalWorktreePathsAfterDeletion() throws {
        let directory = "/tmp/dy-overlap-event-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(atPath: directory) }
        let item = OverlapProject.Item(id: UUID(), name: "task", directory: directory)
        let physical = OverlapGit.physicalPath(directory)
        XCTAssertEqual(physical, "/private" + directory)
        let report = OverlapReport(
            project: .init(id: UUID(), directory: directory, items: [item]),
            baseName: "main", baseOID: "base",
            inputs: [item.id: .init(directory: physical, head: "head", paths: ["deleted"])],
            unavailable: [], pairs: [], checkedAt: Date(),
            commonDirectory: nil, gitDirectories: [:]
        )
        XCTAssertEqual(report.affected(by: ["/private" + directory + "/deleted"]), [item.id])
    }

    func testParentGitOverridesCannotSelectAnotherIndexOrRepository() throws {
        try git(["commit", "-q", "--allow-empty", "-m", "root"])
        let guardScript = root.appendingPathComponent("check-env")
        let script = #"""
        #!/bin/sh
        [ -z "$GIT_INDEX_FILE$GIT_WORK_TREE$GIT_DIR$GIT_COMMON_DIR$GIT_CONFIG_COUNT" ] || exit 81
        [ "$GIT_OPTIONAL_LOCKS" = 0 ] && [ "$GIT_TERMINAL_PROMPT" = 0 ] || exit 82
        exec "$FIXTURE_GIT" "$@"
        """#
        try Data(script.utf8).write(to: guardScript)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: guardScript.path)
        let git = OverlapGit(gitPath: guardScript.path, environment: [
            "FIXTURE_GIT": gitPath, "GIT_INDEX_FILE": "/other/index", "GIT_DIR": "/other",
            "GIT_COMMON_DIR": "/other", "GIT_WORK_TREE": "/other", "GIT_CONFIG_COUNT": "2",
        ])
        let inventory = try git.inventory(at: repository.path)
        let files = try git.changedPaths(
            at: repository.path, head: inventory.baseOID, baseOID: inventory.baseOID,
            commonDirectory: inventory.commonDirectory
        )
        XCTAssertTrue(files.isEmpty)
    }

    func testIndependentEditsThenSharedFileAcrossHistoryIndexAndDisk() throws {
        let shared = "fitxer compartit.swift"
        let original = "nom antic à.txt"
        let renamed = "nom nou à.txt"
        let unusual = "-amb espais\nlínia\tü.txt"
        try write("one\ntwo\nthree\n", to: shared, in: repository)
        try write("*.ignored\n", to: ".gitignore", in: repository)
        for path in [original, "deleted", "staged", "dirty", "index old"] {
            try write(path, to: path, in: repository)
        }
        try git(["add", "."])
        try git(["commit", "-qm", "base"])
        let base = try git(["rev-parse", "HEAD"])
        let left = root.appendingPathComponent("feina d’àudio")
        let right = root.appendingPathComponent("other worktree")
        try git(["worktree", "add", "-q", "-b", "left", left.path])
        try git(["worktree", "add", "-q", "-b", "right", right.path])
        let alias = root.appendingPathComponent("alias")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: repository)
        let initial = try reader.inventory(at: alias.path)
        XCTAssertEqual(initial.baseName, "main")
        XCTAssertEqual(initial.baseOID, base)
        XCTAssertEqual(initial.heads, [canonical(repository): base, canonical(left): base, canonical(right): base])

        try write("left", to: "only left", in: left)
        try write("right", to: "only right", in: right)
        let first = try paths(in: left, using: initial)
        let second = try paths(in: right, using: initial)
        XCTAssertEqual(first, ["only left"])
        XCTAssertEqual(second, ["only right"])
        XCTAssertTrue(first.isDisjoint(with: second))

        // The two branches touch different lines of one file.
        try write("changed\ntwo\nthree\n", to: shared, in: left)
        try write("one\ntwo\nchanged\n", to: shared, in: right)
        try git(["mv", original, renamed], in: left)
        try git(["rm", "-q", "deleted"], in: left)
        try git(["add", "--", shared, "only left"], in: left)
        try git(["commit", "-qm", "left edits"], in: left)
        XCTAssertThrowsError(try paths(in: left, using: initial), "Reject a changed worktree HEAD")
        try git(["mv", "index old", "index new"], in: left)
        try write("index only", to: "staged", in: left)
        try git(["add", "--", "staged"], in: left)
        try write("unstaged", to: "dirty", in: left)
        try write("new", to: unusual, in: left)
        try write("ignored", to: "cache.ignored", in: left)

        let current = try reader.inventory(at: repository.path)
        XCTAssertEqual(current.heads[canonical(left)], try git(["rev-parse", "HEAD"], in: left))
        let pending: Set<String> = ["index old", "index new", "staged", "dirty", unusual]
        XCTAssertEqual(try paths(in: left, using: current, includeCommits: false), pending)
        let allLeft = try paths(in: left, using: current)
        let allRight = try paths(in: right, using: current)
        XCTAssertEqual(allLeft, pending.union([shared, "only left", original, renamed, "deleted"]))
        XCTAssertEqual(allRight, [shared, "only right"])
        XCTAssertEqual(allLeft.intersection(allRight), [shared])

        // Advancing main absorbs the committed overlap. The older right branch
        // must not gain the paths that changed only on main.
        try git(["merge", "--ff-only", "-q", "left"])
        let advanced = try reader.inventory(at: repository.path)
        XCTAssertNotEqual(advanced.baseOID, current.baseOID)
        XCTAssertEqual(advanced.baseOID, current.heads[canonical(left)])
        XCTAssertEqual(try paths(in: left, using: advanced), pending)
        XCTAssertEqual(try paths(in: right, using: advanced), allRight)
        XCTAssertTrue(pending.isDisjoint(with: allRight))
        try git(["restore", "--", shared], in: right)
        try FileManager.default.removeItem(at: right.appendingPathComponent("only right"))
        XCTAssertEqual(try paths(in: right, using: advanced), [])
    }

    func testMissingBaseRemoteDefaultUnrelatedHistoryAndWrongRepository() throws {
        try git(["commit", "--allow-empty", "-qm", "base"])
        let base = try git(["rev-parse", "HEAD"])
        try git(["branch", "-m", "topic"])
        XCTAssertThrowsError(try reader.inventory(at: repository.path))

        // A remote default can name a different commit and branch than local main.
        try git(["commit", "--allow-empty", "-qm", "topic tip"])
        try git(["branch", "main"])
        try git(["update-ref", "refs/remotes/origin/trunk", base])
        try git(["symbolic-ref", "refs/remotes/origin/HEAD", "refs/remotes/origin/trunk"])
        let inventory = try reader.inventory(at: repository.path)
        XCTAssertEqual(inventory.baseName, "origin/trunk")
        XCTAssertEqual(inventory.baseOID, base)
        XCTAssertNotNil(inventory.commonDirectory)
        let head = try XCTUnwrap(inventory.heads[canonical(repository)])
        let other = root.appendingPathComponent("independent clone")
        try git(["clone", "--local", "-q", repository.path, other.path], in: root)
        XCTAssertEqual(try git(["rev-parse", "HEAD"], in: other), head)
        XCTAssertThrowsError(try reader.changedPaths(
            at: other.path, head: head, baseOID: base, commonDirectory: inventory.commonDirectory
        ))

        try git(["switch", "--orphan", "unrelated"])
        try git(["commit", "--allow-empty", "-qm", "unrelated history"])
        let disconnected = try reader.inventory(at: repository.path)
        XCTAssertThrowsError(try paths(in: repository, using: disconnected))
        let unavailable = OverlapGit(gitPath: root.appendingPathComponent("missing-git").path)
        XCTAssertThrowsError(try unavailable.inventory(at: repository.path))
    }

    func testPathAndByteLimitsRejectOverflowInsteadOfReturningAPartialSet() throws {
        try write("fixture", to: "seed", in: repository)
        try git(["add", "seed"])
        try git(["commit", "-qm", "base"])
        let blob = try git(["rev-parse", "HEAD:seed"])
        /// Reuse one blob in the index without creating thousands of files.
        func stage(_ count: Int, name: (Int) -> String) throws {
            for start in stride(from: 0, to: count, by: 256) {
                let entries = (start ..< min(start + 256, count)).flatMap {
                    ["--cacheinfo", "100644,\(blob),\(name($0))"]
                }
                try git(["update-index", "--add"] + entries)
            }
        }

        try stage(OverlapGit.maximumPaths) { "path-\($0)" }
        let inventory = try reader.inventory(at: repository.path)
        XCTAssertEqual(try paths(in: repository, using: inventory).count, OverlapGit.maximumPaths)
        try write("one too many", to: "overflow", in: repository)
        XCTAssertThrowsError(try paths(in: repository, using: inventory))

        // Each "AD " record has a 252-byte path and a NUL. The last retained
        // record looks complete even when GitInspector's buffer is full.
        try FileManager.default.removeItem(at: repository.appendingPathComponent("overflow"))
        try git(["read-tree", "HEAD"])
        try stage(GitInspector.maximumOutputBytes / 256) { index in
            let suffix = String(index)
            return String(repeating: "x", count: 252 - suffix.count) + suffix
        }
        let output = try git(["status", "--porcelain=v1", "--no-renames", "-z"])
        XCTAssertEqual(output.utf8.count, GitInspector.maximumOutputBytes)
        XCTAssertTrue(output.hasSuffix("\0"))
        XCTAssertThrowsError(try paths(in: repository, using: inventory))
    }
}
