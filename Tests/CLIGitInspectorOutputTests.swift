// ABOUTME: Exercises GitInspector's bounded stdout handling with isolated local commands.

@testable import Dockyard
import XCTest

final class CLIGitInspectorOutputTests: XCTestCase {
    private func fakeGit(
        _ script: String,
        timeout: TimeInterval = GitInspector.defaultTimeoutSeconds
    ) throws -> @Sendable ([String]) -> String? {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        let executable = directory.appendingPathComponent("git")
        try Data("#!/bin/sh\nset -eu\n\(script)\n".utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        return { arguments in
            GitInspector.runGit(gitPath: executable.path, args: arguments, in: directory.path, timeout: timeout)
        }
    }

    func testConcurrentInspectionsEachReceiveTheirCompleteRevision() throws {
        // The inspector prepends "-C <directory>" to every argument list.
        let run = try fakeGit(#"printf '%s\n' "$5""#)
        DispatchQueue.concurrentPerform(iterations: 16) { index in
            let revision = String(format: "%040d", index)
            XCTAssertEqual(run(["rev-parse", "--verify", revision]), revision + "\n")
        }
    }

    func testDrainsMoreThanPipeCapacityWhileRetainingOnlyTheBoundedPrefix() throws {
        let run = try fakeGit(#"""
        printf 'prefix\000'
        exec /usr/bin/head -c "$3" /dev/zero
        """#)
        let output = try XCTUnwrap(run([String(GitInspector.maximumOutputBytes * 2)]))
        XCTAssertTrue(output.hasPrefix("prefix\0"))
        XCTAssertEqual(output.utf8.count, GitInspector.maximumOutputBytes)
    }

    func testEmptySuccessIsDistinctFromNonzeroExitWithOutput() throws {
        let run = try fakeGit(#"""
        if [ "$3" = empty ]; then exit 0; fi
        printf 'ignored\n'
        exit 1
        """#)
        XCTAssertEqual(run(["empty"]), "")
        XCTAssertNil(run(["failure"]))
    }

    func testTimeoutDiscardsPartialOutputWhetherOrNotStdoutClosed() throws {
        let run = try fakeGit(#"""
        printf 'partial'
        if [ "$3" = closed ]; then exec 1>&-; fi
        exec /bin/sleep 10
        """#, timeout: 0.1)
        XCTAssertNil(run(["open"]))
        XCTAssertNil(run(["closed"]))
    }
}
