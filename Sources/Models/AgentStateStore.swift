// ABOUTME: Observable singleton that watches agent-state directories
// ABOUTME: with kqueue. Mirrors the pattern used by PortDetector for run-state files.

import Combine
import Foundation

struct AgentStateUpdate: Equatable {
    let states: [UUID: AgentState]
    let snapshots: [UUID: AgentStateSnapshot]
    let decayedWorkstreamIDs: Set<UUID>
    let isInitialScan: Bool
}

final class AgentStateStore: ObservableObject, @unchecked Sendable {
    static let shared = AgentStateStore()
    private static let privateDirectoryPermissions = 0o700

    @Published private(set) var states: [UUID: AgentState] = [:]
    @Published private(set) var stateUpdatedAt: [UUID: Date] = [:]
    @Published private(set) var chromeActiveWorkstreamIDs = Set<UUID>()
    @Published private(set) var activeSubagentCounts: [UUID: Int] = [:]
    @Published private(set) var activeSubagentsByWorkstreamID: [UUID: [AgentSubagentSnapshot]] = [:]
    @Published private(set) var snapshots: [UUID: AgentStateSnapshot] = [:]
    private(set) var decayedWorkstreamIDs = Set<UUID>()
    private(set) var hasCompletedInitialScan = false

    let stateUpdates = PassthroughSubject<AgentStateUpdate, Never>()

    private let queue = DispatchQueue(label: "dockyard.agent-state-store")
    private var directorySource: DispatchSourceFileSystemObject?
    private var refreshTimer: DispatchSourceTimer?
    let directoryURL: URL

    init(directoryURL: URL = AgentStateFiles.directoryURL) {
        self.directoryURL = directoryURL
        start()
    }

    deinit {
        stop()
    }

    private func start() {
        attachDirectoryWatcher()
        attachRefreshTimer()
        refreshState()
    }

    private func stop() {
        directorySource?.cancel()
        directorySource = nil
        refreshTimer?.cancel()
        refreshTimer = nil
    }

    private func attachDirectoryWatcher() {
        guard directorySource == nil else { return }
        guard prepareStateDirectory() else { return }

        let directoryPath = directoryURL.path
        let descriptor = open(directoryPath, O_EVTONLY)
        guard descriptor >= 0 else { return }

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor,
            eventMask: [.attrib, .delete, .extend, .rename, .write],
            queue: queue
        )

        let handler: @Sendable () -> Void = { [weak self] in
            self?.handleDirectoryEvent()
        }
        source.setEventHandler(handler: handler)

        let cancelHandler: @Sendable () -> Void = {
            close(descriptor)
        }
        source.setCancelHandler(handler: cancelHandler)

        directorySource = source
        source.resume()
    }

    private func prepareStateDirectory() -> Bool {
        do {
            try FileManager.default.createDirectory(
                at: directoryURL,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: Self.privateDirectoryPermissions]
            )
            // Existing directories retain their previous mode after createDirectory.
            try FileManager.default.setAttributes(
                [.posixPermissions: Self.privateDirectoryPermissions],
                ofItemAtPath: directoryURL.path
            )
            return true
        } catch {
            return false
        }
    }

    private func handleDirectoryEvent() {
        guard let directorySource else { return }
        let event = directorySource.data
        if event.contains(.delete) || event.contains(.rename) {
            replaceDirectoryWatcher()
            return
        }
        refreshState()
    }

    private func replaceDirectoryWatcher() {
        directorySource?.cancel()
        directorySource = nil
        attachDirectoryWatcher()
        refreshState()
    }

    private func attachRefreshTimer() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 60, repeating: 60)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            if self.directorySource == nil {
                self.replaceDirectoryWatcher()
            } else {
                self.refreshState()
            }
        }
        refreshTimer = timer
        timer.resume()
    }

    func agentState(for workstreamID: UUID) -> AgentState? {
        states[workstreamID]
    }

    /// The workstream can be working solely because a child is active.
    /// A parent row needs independent, fresh evidence.
    func mainAgentState(for workstreamID: UUID, now: Date = Date()) -> AgentState? {
        guard let snapshot = snapshots[workstreamID],
              Self.decayedState(snapshot, now: now) == snapshot.state
        else { return nil }
        return snapshot.state
    }

    func stateUpdatedAt(for workstreamID: UUID) -> Date? {
        stateUpdatedAt[workstreamID]
    }

    func isChromeActive(for workstreamID: UUID) -> Bool {
        chromeActiveWorkstreamIDs.contains(workstreamID)
    }

    func activeSubagentCount(for workstreamID: UUID) -> Int {
        activeSubagentCounts[workstreamID, default: 0]
    }

    func activeSubagents(for workstreamID: UUID) -> [AgentSubagentSnapshot] {
        activeSubagentsByWorkstreamID[workstreamID, default: []]
    }

    func activeSubagents(for workstreamID: UUID, cli: CodingCLI, version: String?) -> [AgentSubagentSnapshot] {
        guard let active = activeSubagentsByWorkstreamID[workstreamID],
              let source = cli.capabilities.subagentHookSource(forVersion: version)
        else { return [] }
        return active.filter { snapshot in
            // Only Claude and Antigravity produced legacy snapshots.
            snapshot.source.map { $0 == source } ?? (source != .codex)
        }.sorted {
            // Surface requests even in the sidebar's four-row preview.
            $0.lastEventIsRequest && !$1.lastEventIsRequest
        }
    }

    /// Synchronous rescan of the directory. Tests call this directly so they
    /// do not depend on filesystem-event delivery timing.
    func refresh() {
        refreshState()
    }

    func refreshState() {
        let dirURL = directoryURL
        let next = Self.scanDirectory(at: dirURL, now: Date())
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let isInitialScan = !self.hasCompletedInitialScan
            self.hasCompletedInitialScan = true
            let didChangeStates = self.states != next.states
                || self.snapshots != next.snapshots
                || self.decayedWorkstreamIDs != next.decayedWorkstreamIDs
            if snapshots != next.snapshots {
                snapshots = next.snapshots
            }
            self.decayedWorkstreamIDs = next.decayedWorkstreamIDs
            if self.states != next.states {
                self.states = next.states
            }
            if self.stateUpdatedAt != next.stateUpdatedAt {
                self.stateUpdatedAt = next.stateUpdatedAt
            }
            if self.chromeActiveWorkstreamIDs != next.chromeActiveWorkstreamIDs {
                self.chromeActiveWorkstreamIDs = next.chromeActiveWorkstreamIDs
            }
            if self.activeSubagentCounts != next.activeSubagentCounts {
                self.activeSubagentCounts = next.activeSubagentCounts
            }
            if self.activeSubagentsByWorkstreamID != next.activeSubagentsByWorkstreamID {
                self.activeSubagentsByWorkstreamID = next.activeSubagentsByWorkstreamID
            }
            if isInitialScan || didChangeStates {
                self.stateUpdates.send(AgentStateUpdate(
                    states: next.states,
                    snapshots: next.snapshots,
                    decayedWorkstreamIDs: next.decayedWorkstreamIDs,
                    isInitialScan: isInitialScan
                ))
            }
        }
    }

    private struct ScannedState {
        var states: [UUID: AgentState] = [:]
        var snapshots: [UUID: AgentStateSnapshot] = [:]
        var decayedWorkstreamIDs = Set<UUID>()
        var stateUpdatedAt: [UUID: Date] = [:]
        var chromeActiveWorkstreamIDs = Set<UUID>()
        var activeSubagentCounts: [UUID: Int] = [:]
        var activeSubagentsByWorkstreamID: [UUID: [AgentSubagentSnapshot]] = [:]
    }

    private static func scanDirectory(at dirURL: URL, now: Date) -> ScannedState {
        guard let entries = try? FileManager.default.contentsOfDirectory(at: dirURL, includingPropertiesForKeys: nil) else {
            return ScannedState()
        }
        var result = ScannedState()
        for url in entries where url.pathExtension == "json" {
            if AgentSubagentFiles.isSubagentFile(url) {
                guard let snapshot = AgentSubagentFiles.load(from: url),
                      RunStateStore.isProcessRunning(pid: snapshot.pid)
                else {
                    continue
                }
                result.activeSubagentsByWorkstreamID[snapshot.workstreamID, default: []].append(snapshot)
                continue
            }
            let basename = url.deletingPathExtension().lastPathComponent
            guard let id = UUID(uuidString: basename) else { continue }
            guard let snapshot = Self.loadValidated(from: url) else { continue }
            let effectiveState = Self.decayedState(snapshot, now: now)
            result.states[id] = effectiveState
            result.snapshots[id] = snapshot
            result.stateUpdatedAt[id] = snapshot.updatedAt
            if effectiveState != snapshot.state {
                result.decayedWorkstreamIDs.insert(id)
            }
            if snapshot.chromeActive {
                result.chromeActiveWorkstreamIDs.insert(id)
            }
        }
        for (workstreamID, children) in result.activeSubagentsByWorkstreamID {
            // A previous launch may still be alive when the workstream is
            // reopened. Only group hooks written by the same client process.
            let parentPID = result.snapshots[workstreamID]?.pid
            let current = children.filter { parentPID == nil || $0.pid == parentPID }.sorted {
                if $0.agentType == $1.agentType {
                    return $0.agentID < $1.agentID
                }
                return $0.agentType < $1.agentType
            }
            guard let newest = current.map(\.updatedAt).max() else {
                result.activeSubagentsByWorkstreamID.removeValue(forKey: workstreamID)
                continue
            }
            result.activeSubagentsByWorkstreamID[workstreamID] = current
            result.activeSubagentCounts[workstreamID] = current.count
            if result.states[workstreamID] != .waiting {
                result.states[workstreamID] = .working
                result.decayedWorkstreamIDs.remove(workstreamID)
            }
            result.stateUpdatedAt[workstreamID] = max(result.stateUpdatedAt[workstreamID] ?? newest, newest)
        }
        return result
    }

    static func decayedState(_ snapshot: AgentStateSnapshot, now: Date) -> AgentState {
        let age = now.timeIntervalSince(snapshot.updatedAt)
        switch snapshot.state {
        case .working where age > 30 * 60:
            return .idle
        case .waiting where age > 2 * 60 * 60:
            return .idle
        case .working, .waiting, .idle:
            return snapshot.state
        }
    }

    private static func loadValidated(from url: URL) -> AgentStateSnapshot? {
        guard let snapshot = AgentStateFiles.load(from: url) else { return nil }
        if RunStateStore.isProcessRunning(pid: snapshot.pid) {
            return snapshot
        }
        return nil
    }
}
