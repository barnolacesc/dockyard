// An isolated host for the production dy control server. Never start the Dockyard UI.
import Darwin
@testable import Dockyard
import Foundation

private struct Fixture: Decodable {
    let ids: [UUID]
    let socket: String
    let tmuxPath: String
    let gitPath: String
    let queuePath: String
}

@MainActor
private final class FixtureBridge: DockyardRuntimeBridge {
    let project: Project

    init(root: URL, ids: [UUID]) {
        let streams = ids.enumerated().map { index, id in
            Workstream(
                name: "work-\(index)",
                worktreePath: root.appendingPathComponent("tree-\(index)").path,
                codingCLI: "codex",
                id: id
            )
        }
        project = Project(name: "sample", directory: root.appendingPathComponent("repo").path, workstreams: streams)
    }

    func currentProjects() -> [Project] {
        [project]
    }

    func removeWorkstream(_: UUID, tmuxPath _: String?) -> Bool {
        false
    }

    func cachedPR(projectDirectory _: String, branch _: String) -> LivePRCacheSnapshot? {
        nil
    }

    func cachedBranchName(worktreePath _: String?) -> String? {
        nil
    }

    func cachedTaskDescription(worktreePath _: String?) -> String? {
        nil
    }

    func companionIsRunning() -> Bool {
        false
    }

    func defaultCodingCLIRaw() -> String {
        "codex"
    }
}

@main
private enum ProfileServer {
    private static func counters() throws {
        func cpu(_ who: Int32) throws -> Int64 {
            var value = rusage()
            guard getrusage(who, &value) == 0 else { throw CocoaError(.fileReadUnknown) }
            let seconds = Int64(value.ru_utime.tv_sec) + Int64(value.ru_stime.tv_sec)
            return seconds * 1_000_000 + Int64(value.ru_utime.tv_usec) + Int64(value.ru_stime.tv_usec)
        }

        var task = proc_taskinfo()
        let size = Int32(MemoryLayout<proc_taskinfo>.size)
        guard proc_pidinfo(getpid(), PROC_PIDTASKINFO, 0, &task, size) == size else {
            throw CocoaError(.fileReadUnknown)
        }
        let row: [String: Any] = try [
            "kind": "stats", "timeNs": DispatchTime.now().uptimeNanoseconds,
            "serverUs": cpu(RUSAGE_SELF), "childrenUs": cpu(RUSAGE_CHILDREN),
            "rss": task.pti_resident_size,
        ]
        let data = try JSONSerialization.data(withJSONObject: row)
        FileHandle.standardOutput.write(data + Data([10]))
    }

    @MainActor
    static func main() async throws {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let socket = root.appendingPathComponent("profile.sock").path
        let env = ProcessInfo.processInfo.environment
        guard root.lastPathComponent.hasPrefix("dy-r80-"),
              env["DY_CONTROL_SOCKET"] == socket,
              env["TMUX_TMPDIR"] == root.path,
              env["HOME"] == root.path
        else { throw CocoaError(.fileReadNoPermission) }

        let fixture = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: root.appendingPathComponent("fixture.json")))
        guard fixture.socket.hasPrefix("r80-") else { throw CocoaError(.fileReadCorruptFile) }
        let bridge = FixtureBridge(root: root, ids: fixture.ids)
        let defaults = UserDefaults(suiteName: fixture.socket)!
        // Registration is process-local. Even removing a persistent domain can
        // leave an empty preferences file in the user's Library on macOS.
        defaults.register(defaults: [CLIAccessPolicy.modeStorageKey: CLIControlMode.readOnly.rawValue])
        let policy = CLIAccessPolicy(defaults: defaults, configDirectory: root)
        guard policy.effectiveMode == .readOnly else { throw CocoaError(.fileReadNoPermission) }
        let controller = DockyardCLIController(
            configuration: .init(
                socketPath: socket,
                tmuxSocket: fixture.socket,
                tmuxPathOverride: fixture.tmuxPath,
                gitPathOverride: fixture.gitPath,
                macTornPathOverride: fixture.queuePath,
                agentStateDirectory: root.appendingPathComponent("agents"),
                runStateDirectory: root.appendingPathComponent("runs")
            ),
            policy: policy,
            pauseStore: CLIPauseStore(directoryURL: root.appendingPathComponent("pause")),
            bridgeProvider: { bridge }
        )
        let server = CLIControlServer(socketPath: socket, controller: controller)
        try server.start()
        FileHandle.standardOutput.write(Data("{\"kind\":\"ready\"}\n".utf8))
        try await Task.detached {
            // Closing the parent's pipe ends this host, even if the driver was interrupted.
            while readLine() == "stats" {
                try counters()
            }
        }.value
        server.stop()
        guard await Task.detached(operation: { ResourceTrace.drain() }).value else {
            throw CocoaError(.fileReadUnknown)
        }
    }
}
