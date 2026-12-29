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

    func testOptionalQueueStatusHandlesFastAndSlowProviders() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let helper = directory.appendingPathComponent("mac-torn")
        func install(_ command: String) throws {
            try ("#!/bin/sh\n" + command + "\n").write(to: helper, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: helper.path)
        }
        try install("echo available")
        let quick = SystemMetricsCollector.readMacTornStatus(executablePath: helper.path, timeout: 0.2)
        XCTAssertEqual(quick?.summary, "available")
        try install("exec /bin/sleep 4")
        let slow = SystemMetricsCollector.readMacTornStatus(executablePath: helper.path, timeout: 0.2)
        XCTAssertEqual(slow?.summary, "timeout")
        XCTAssertNil(slow?.queueDepth)
        XCTAssertNil(slow?.isHeld)
    }
}
