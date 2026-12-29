// Compiled into the disposable profiling host only. No inputs or CLI payloads are logged.
import Foundation

final class ResourceTrace: @unchecked Sendable {
    @TaskLocal static var current: ResourceTrace?

    static let watchers = DispatchGroup()

    static func drain() -> Bool {
        watchers.wait(timeout: .now() + 90) == .success
    }

    private let kind: String
    private let stream: String
    private let lock = NSLock()
    private let start = DispatchTime.now().uptimeNanoseconds
    private var last: UInt64
    private var phases: [String: UInt64] = [:]
    private var launches: [String: Int] = [:]
    private var sharedGit = false
    private var gitOutcomes: [String: Int] = [:]

    init(_ kind: String, stream: String = "") {
        self.kind = kind
        self.stream = stream
        last = start
    }

    static func launched(_ command: String) {
        guard let trace = current else { return }
        trace.lock.withLock { trace.launches[command, default: 0] += 1 }
    }

    // Only fixed outcome names. Never copy a path, branch, Git output or command arguments.
    static func observed(_ outcome: String) {
        guard let trace = current else { return }
        trace.lock.withLock { trace.gitOutcomes[outcome, default: 0] += 1 }
    }

    static func joined() {
        guard let trace = current else { return }
        trace.lock.withLock { trace.sharedGit = true }
    }

    static func mark(_ phase: String) {
        guard let trace = current else { return }
        trace.lock.withLock {
            let time = DispatchTime.now().uptimeNanoseconds
            trace.phases[phase, default: 0] += time - trace.last
            trace.last = time
        }
    }

    func finish() {
        let data = lock.withLock {
            try? JSONSerialization.data(withJSONObject: [
                "kind": kind, "stream": stream, "phasesNs": phases, "launches": launches,
                "gitOutcomes": gitOutcomes, "sharedGit": sharedGit,
                "startNs": start, "stopNs": last,
            ])
        }
        if let data { FileHandle.standardOutput.write(data + Data([10])) }
    }
}
