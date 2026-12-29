// ABOUTME: Join equivalent live Git inspections without retaining a completed snapshot.
// ABOUTME: Process samples, ownership resolution and control actions stay per request.

import Foundation

actor CLIInFlightReads<Key: Hashable & Sendable, Value: Sendable> {
    private struct Entry {
        let started: ContinuousClock.Instant
        let task: Task<Value, Never>
    }

    private var entries: [Key: Entry] = [:]
    private let joinWindow: Duration

    init(joinWindow: Duration = .milliseconds(250)) {
        self.joinWindow = joinWindow
    }

    func begin(key: Key, operation: @escaping @Sendable () async -> Value) -> Task<Value, Never> {
        let now = ContinuousClock.now
        if let entry = entries[key], now - entry.started < joinWindow {
            return entry.task
        }

        let task = Task {
            let value = await operation()
            // An older request may finish after a new inspection for the same key started.
            if entries[key]?.started == now {
                entries[key] = nil
            }
            return value
        }
        entries[key] = Entry(started: now, task: task)
        return task
    }
}
