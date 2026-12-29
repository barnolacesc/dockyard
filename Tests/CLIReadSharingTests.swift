// ABOUTME: In-flight Git read boundaries, watch history isolation and optional status deadlines.

@testable import Dockyard
import XCTest

final class CLIReadSharingTests: XCTestCase {
    func testOnlyMatchingConcurrentReadsJoinAndCompletedWorkIsNeverReused() async {
        let reads = CLIInFlightReads<String, Int>(joinWindow: .seconds(60))
        let (gate, continuation) = AsyncStream<Void>.makeStream()
        defer { continuation.finish() }
        let first = await reads.begin(key: "first") {
            for await _ in gate {}
            return 1
        }
        let shared = await reads.begin(key: "first") { 2 }
        let separate = await reads.begin(key: "second") { 3 }
        XCTAssertEqual(first, shared)
        XCTAssertNotEqual(first, separate)
        continuation.finish()
        let result = await shared.value
        XCTAssertEqual(result, 1)
        let fresh = await reads.begin(key: "first") { 4 }
        let newResult = await fresh.value
        XCTAssertEqual(newResult, 4)
    }

    func testAStalledInspectionCannotExtendItsJoinWindow() async {
        let reads = CLIInFlightReads<String, Int>(joinWindow: .zero)
        let (gate, continuation) = AsyncStream<Void>.makeStream()
        defer { continuation.finish() }
        let first = await reads.begin(key: "same") {
            for await _ in gate {}
            return 1
        }
        let fresh = await reads.begin(key: "same") { 2 }
        XCTAssertNotEqual(first, fresh)
        continuation.finish()
        let freshValue = await fresh.value
        let firstValue = await first.value
        XCTAssertEqual(freshValue, 2)
        XCTAssertEqual(firstValue, 1)
    }

    func testIdleSocketDetectsFullDisconnectAndAllowsHalfClose() {
        var sockets = [Int32](repeating: -1, count: 2)
        guard socketpair(AF_UNIX, SOCK_STREAM, 0, &sockets) == 0 else { return XCTFail("Could not open socket pair") }
        defer { Darwin.close(sockets[0]) }
        XCTAssertFalse(CLIControlServer.watchDisconnected(sockets[0]))
        XCTAssertEqual(Darwin.shutdown(sockets[1], SHUT_WR), 0)
        XCTAssertFalse(CLIControlServer.watchDisconnected(sockets[0]))
        XCTAssertEqual(Darwin.close(sockets[1]), 0)
        XCTAssertTrue(CLIControlServer.watchDisconnected(sockets[0]))
    }

    func testCursorFromBroaderAuthorizationRequiresResynchronization() async {
        let hub = CLIWatchHub()
        let request = CLIRPCRequest(method: .watch, caller: CLICallerContext(clientVersion: "test", pid: getpid()))
        let all = CLIWatchScope(request: request, allowedProjectIDs: nil)
        let restricted = CLIWatchScope(request: request, allowedProjectIDs: ["one"])
        let cursor = await hub.record(scope: all) { CLIWatchEvent(sequence: $0, type: "snapshot") }
        _ = await hub.record(scope: all) { CLIWatchEvent(sequence: $0, type: "workstream_changed") }
        let result = await hub.events(since: cursor.sequence, scope: restricted)
        XCTAssertTrue(result.needsResync)
        XCTAssertTrue(result.events.isEmpty)
    }

    func testOptionalQueueStatusHandlesFastAndSlowProviders() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let helper = directory.appendingPathComponent("mac-torn")
        try Data("#!/bin/sh\nexec /bin/sleep 4\n".utf8).write(to: helper)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: helper.path)

        let bridge = await MainActor.run { MockRuntimeBridge() }
        func resources(using executable: String) async throws -> CLIMacTornStatus {
            let defaults = try XCTUnwrap(UserDefaults(suiteName: UUID().uuidString))
            let controller = DockyardCLIController(
                configuration: .init(tmuxPathOverride: "", gitPathOverride: "", macTornPathOverride: executable),
                policy: CLIAccessPolicy(defaults: defaults, configDirectory: directory),
                bridgeProvider: { bridge }
            )
            let response = await controller.handle(CLIRPCRequest(
                method: .resources, caller: CLICallerContext(clientVersion: "test", pid: getpid()), sampleMs: 0
            ))
            XCTAssertTrue(response.ok)
            return try XCTUnwrap(response.resources?.macTorn)
        }

        // A system binary avoids first-execution checks on newly created scripts.
        // Echo responds immediately with the argument passed to the queue helper.
        let quick = try await resources(using: "/bin/echo")
        XCTAssertEqual(quick.summary, "status")
        XCTAssertEqual(quick.queueDepth, 0)
        XCTAssertEqual(quick.isHeld, false)
        let slow = try await resources(using: helper.path)
        XCTAssertEqual(slow.summary, "timeout")
        XCTAssertNil(slow.queueDepth)
        XCTAssertNil(slow.isHeld)
    }
}
