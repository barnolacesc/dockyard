// ABOUTME: Verifies Coding Agent state transitions produce notification events.
// ABOUTME: Keeps notification semantics independent from filesystem observation.

@testable import Dockyard
import XCTest

@MainActor
final class AgentActivityTests: XCTestCase {
    func testMapsAgentStateTransitionsToActivityKinds() {
        let startedID = UUID()
        let waitingID = UUID()
        let completedID = UUID()
        let inactiveID = UUID()
        let removedIdleID = UUID()
        let unchangedID = UUID()
        let date = Date(timeIntervalSince1970: 1_800_000_000)

        let events = AgentActivityStore.transitions(
            from: [
                waitingID: .working,
                completedID: .working,
                inactiveID: .waiting,
                removedIdleID: .idle,
                unchangedID: .working,
            ],
            to: [
                startedID: .working,
                waitingID: .waiting,
                completedID: .idle,
                unchangedID: .working,
            ],
            at: date
        )

        let kinds = Dictionary(uniqueKeysWithValues: events.map { ($0.workstreamID, $0.kind) })
        XCTAssertEqual(kinds[startedID], .started)
        XCTAssertEqual(kinds[waitingID], .waiting)
        XCTAssertEqual(kinds[completedID], .completed)
        XCTAssertEqual(kinds[inactiveID], .inactive)
        XCTAssertNil(kinds[removedIdleID])
        XCTAssertNil(kinds[unchangedID])
        XCTAssertEqual(events.map(\.occurredAt), Array(repeating: date, count: 4))
    }

    func testTransitionsPreservePreviousStateReasonAndDecayFlag() {
        let completedID = UUID()
        let decayedID = UUID()
        let waitingID = UUID()
        let date = Date(timeIntervalSince1970: 1_800_000_100)

        let snapshots: [UUID: AgentStateSnapshot] = [
            completedID: AgentStateSnapshot(state: .idle, updatedAt: date, pid: 100, reason: AgentStateReason.error),
            decayedID: AgentStateSnapshot(state: .working, updatedAt: date.addingTimeInterval(-3600), pid: 101),
            waitingID: AgentStateSnapshot(state: .waiting, updatedAt: date, pid: 102, reason: AgentStateReason.permissionPrompt),
        ]

        let events = AgentActivityStore.transitions(
            from: [
                completedID: .working,
                decayedID: .working,
                waitingID: .working,
            ],
            to: [
                completedID: .idle,
                decayedID: .idle,
                waitingID: .waiting,
            ],
            snapshots: snapshots,
            decayedWorkstreamIDs: [decayedID],
            at: date
        )

        let byID = Dictionary(uniqueKeysWithValues: events.map { ($0.workstreamID, $0) })
        XCTAssertEqual(byID[completedID]?.kind, .completed)
        XCTAssertEqual(byID[completedID]?.previousState, .working)
        XCTAssertEqual(byID[completedID]?.reason, AgentStateReason.error)
        XCTAssertEqual(byID[completedID]?.isDecayed, false)

        XCTAssertEqual(byID[decayedID]?.kind, .completed)
        XCTAssertEqual(byID[decayedID]?.isDecayed, true)

        XCTAssertEqual(byID[waitingID]?.kind, .waiting)
        XCTAssertEqual(byID[waitingID]?.previousState, .working)
        XCTAssertEqual(byID[waitingID]?.reason, AgentStateReason.permissionPrompt)
    }

    func testInitialScanHydratesBaselineWithoutPostingEvents() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("dockyard-activity-hydration-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let stateStore = AgentStateStore(directoryURL: tempDir)
        let activityStore = AgentActivityStore(agentStateStore: stateStore)
        let wsID = UUID()

        var received: [[AgentActivityEvent]] = []
        let observer = NotificationCenter.default.addObserver(
            forName: .agentActivityEventsAdded,
            object: nil,
            queue: .main
        ) { notification in
            if let events = notification.object as? [AgentActivityEvent] {
                received.append(events)
            }
        }
        defer { NotificationCenter.default.removeObserver(observer) }

        // Initial hydration should establish baseline without emitting events.
        activityStore.ingest(
            update: AgentStateUpdate(
                states: [wsID: .waiting],
                snapshots: [:],
                decayedWorkstreamIDs: [],
                isInitialScan: true
            )
        )
        XCTAssertTrue(received.isEmpty)

        // Subsequent live transition from waiting -> working -> idle should emit.
        activityStore.ingest(
            update: AgentStateUpdate(
                states: [wsID: .working],
                snapshots: [:],
                decayedWorkstreamIDs: [],
                isInitialScan: false
            )
        )
        activityStore.ingest(
            update: AgentStateUpdate(
                states: [wsID: .idle],
                snapshots: [:],
                decayedWorkstreamIDs: [],
                isInitialScan: false
            )
        )
        XCTAssertEqual(received.count, 2)
        XCTAssertEqual(received.last?.first?.kind, .completed)
        XCTAssertEqual(received.last?.first?.previousState, .working)
    }
}
