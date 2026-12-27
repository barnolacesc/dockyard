// ABOUTME: Messaging deduplication with conflict detection, cooperative pause store, and operation ledger.
// ABOUTME: Keeps messaging safe (no shell/approval/draft clobbering) and cooperative pause non-destructive.

import CryptoKit
import Foundation

// MARK: - Message Ledger (Idempotency + Conflict Detection)

struct CLIMessageLedgerEntry: Equatable, Sendable {
    let operationId: String
    let workstreamID: UUID
    let requestID: String
    let contentHash: String
    let deliveredAt: Date
    let targetSession: String
    let byteCount: Int
}

enum CLIMessageLedgerLookup: Equatable, Sendable {
    case miss
    case duplicate(CLIMessageLedgerEntry)
    case conflict(existingOperationId: String)
}

final class CLIMessageLedger: @unchecked Sendable {
    static let maxEntries = 512
    static let ttl: TimeInterval = 3600

    private let lock = NSLock()
    private var entries: [String: CLIMessageLedgerEntry] = [:]

    init() {}

    static func contentHash(_ text: String) -> String {
        let digest = SHA256.hash(data: Data(text.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func key(workstreamID: UUID, requestID: String) -> String {
        "\(workstreamID.uuidString.lowercased()):\(requestID)"
    }

    func lookup(workstreamID: UUID, requestID: String, text: String, now: Date = Date()) -> CLIMessageLedgerLookup {
        let entryKey = Self.key(workstreamID: workstreamID, requestID: requestID)
        let hash = Self.contentHash(text)
        lock.lock()
        defer { lock.unlock() }
        guard let existing = entries[entryKey] else { return .miss }
        if now.timeIntervalSince(existing.deliveredAt) > Self.ttl {
            entries.removeValue(forKey: entryKey)
            return .miss
        }
        if existing.contentHash == hash {
            return .duplicate(existing)
        }
        return .conflict(existingOperationId: existing.operationId)
    }

    func record(_ entry: CLIMessageLedgerEntry) {
        let entryKey = Self.key(workstreamID: entry.workstreamID, requestID: entry.requestID)
        lock.lock()
        defer { lock.unlock() }
        entries[entryKey] = entry
        if entries.count > Self.maxEntries {
            let cutoff = entry.deliveredAt.addingTimeInterval(-Self.ttl)
            entries = entries.filter { $0.value.deliveredAt >= cutoff }
        }
        if entries.count > Self.maxEntries {
            let sortedKeys = entries.sorted { $0.value.deliveredAt < $1.value.deliveredAt }.map(\.key)
            for k in sortedKeys.prefix(entries.count - Self.maxEntries) {
                entries.removeValue(forKey: k)
            }
        }
    }

    func reset() {
        lock.withLock { entries.removeAll() }
    }
}

// MARK: - Safe Message Target Guard

enum MessageTargetSafety: Equatable, Sendable {
    case safe
    case unsupported(reason: String, message: String)
    case busy(reason: String, message: String)
}

enum MessageSafetyChecker {
    private static let shellCommands: Set<String> = [
        "sh", "zsh", "bash", "fish", "dash", "tcsh", "csh", "login",
    ]
    private static let editorCommands: Set<String> = [
        "nvim", "vim", "vi", "emacs", "nano", "hx", "helix", "less", "more",
    ]

    static func evaluate(
        session: InspectedTmuxSession?,
        agentState: AgentState?,
        rawHookReason: String?,
        capturedPaneText: String?
    ) -> MessageTargetSafety {
        guard let session else {
            return .unsupported(
                reason: "session_offline",
                message: "No active Dockyard tmux agent session is attached to this workstream."
            )
        }

        guard let activePane = session.panes.first(where: { !$0.isDead }) else {
            return .unsupported(
                reason: "pane_dead",
                message: "The tmux pane for this workstream is no longer running."
            )
        }

        let cmd = activePane.currentCommand.lowercased()
        if shellCommands.contains(cmd) {
            return .unsupported(
                reason: "target_is_shell",
                message: "Refusing to send an agent message to an interactive shell (\(activePane.currentCommand))."
            )
        }
        if editorCommands.contains(cmd) {
            return .unsupported(
                reason: "target_is_editor",
                message: "Refusing to send an agent message to an editor (\(activePane.currentCommand))."
            )
        }

        if rawHookReason == AgentStateReason.permissionPrompt || rawHookReason == AgentStateReason.elicitationDialog {
            return .busy(
                reason: "approval_prompt_active",
                message: "Agent is currently waiting on an approval or elicitation prompt; refusing to inject text."
            )
        }

        if agentState == .waiting {
            return .busy(
                reason: "agent_waiting_for_user",
                message: "Agent is waiting for an explicit user answer; refusing to inject an automated message."
            )
        }

        if let capturedPaneText {
            let excerpt = CompanionServer.extractActivityExcerpt(from: capturedPaneText, maxLines: 16)
            if excerpt.hasApprovalPrompt {
                return .busy(
                    reason: "approval_prompt_active",
                    message: "Detected an approval prompt in the terminal; refusing to inject text."
                )
            }
            if hasUnsentUserDraft(in: capturedPaneText) {
                return .busy(
                    reason: "user_typing_detected",
                    message: "Detected unsent text in the agent input prompt; refusing to overwrite user input."
                )
            }
        }

        return .safe
    }

    /// Conservative check for unsent user draft text on the last prompt line (e.g. `❯ draft text` or `> draft text`).
    static func hasUnsentUserDraft(in rawPane: String) -> Bool {
        let stripped = CompanionServer.stripANSI(rawPane)
        let lines = stripped.components(separatedBy: .newlines)
        guard let lastNonEmpty = lines.reversed().first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else {
            return false
        }
        let trimmed = lastNonEmpty.trimmingCharacters(in: .whitespaces)
        let promptMarkers = ["❯ ", "› ", "> "]
        for marker in promptMarkers where trimmed.hasPrefix(marker) {
            let remainder = String(trimmed.dropFirst(marker.count)).trimmingCharacters(in: .whitespaces)
            // Ignore known placeholder hints shown by CLIs when empty
            let lower = remainder.lowercased()
            if remainder.isEmpty { return false }
            if lower.hasPrefix("try \"") || lower.hasPrefix("ask ") || lower.hasPrefix("type ") || lower.hasPrefix("send a message") {
                return false
            }
            return true
        }
        return false
    }
}

// MARK: - Cooperative Pause Store

struct CLIPauseRecord: Codable, Equatable, Sendable {
    let workstreamID: UUID
    var state: CLIPauseState
    var mode: String
    var reason: String?
    var requestedAt: Date
    var acknowledgedAt: Date?
    var advisoryDelivery: String
    var requestId: String?

    func toInfo() -> CLIPauseInfo {
        CLIPauseInfo(
            state: state,
            mode: mode,
            reason: reason,
            requestedAt: requestedAt,
            acknowledgedAt: acknowledgedAt,
            advisoryDelivery: advisoryDelivery
        )
    }
}

final class CLIPauseStore: @unchecked Sendable {
    private let lock = NSLock()
    private let directoryURL: URL
    private var records: [UUID: CLIPauseRecord] = [:]

    init(directoryURL: URL = AppConstants.cacheDirectory.appendingPathComponent("cli-pause", isDirectory: true)) {
        self.directoryURL = directoryURL
        loadExisting()
    }

    func info(for workstreamID: UUID, currentAgentState: AgentState?, decayed: Bool) -> CLIPauseInfo {
        lock.lock()
        defer { lock.unlock() }
        guard var record = records[workstreamID] else {
            return CLIPauseInfo(state: .none)
        }
        // Auto-confirm pause_requested -> paused when the agent cleanly reaches non-decayed idle after request.
        if record.state == .pauseRequested,
           currentAgentState == .idle,
           !decayed
        {
            record.state = .paused
            record.acknowledgedAt = record.acknowledgedAt ?? Date()
            records[workstreamID] = record
            persistLocked(record)
        }
        return record.toInfo()
    }

    func requestPause(
        workstreamID: UUID,
        mode: String = "after_current",
        reason: String?,
        requestId: String?,
        advisoryDelivery: String,
        isAlreadyCleanIdle: Bool,
        worktreePath: String?,
        now: Date = Date()
    ) -> CLIPauseInfo {
        let initialState: CLIPauseState = isAlreadyCleanIdle ? .paused : .pauseRequested
        let record = CLIPauseRecord(
            workstreamID: workstreamID,
            state: initialState,
            mode: mode,
            reason: reason,
            requestedAt: now,
            acknowledgedAt: isAlreadyCleanIdle ? now : nil,
            advisoryDelivery: advisoryDelivery,
            requestId: requestId
        )
        lock.withLock {
            records[workstreamID] = record
            persistLocked(record)
        }
        writeWorktreeMarker(record, worktreePath: worktreePath)
        return record.toInfo()
    }

    func acknowledgePause(workstreamID: UUID, worktreePath: String?, now: Date = Date()) -> CLIPauseInfo {
        var updated: CLIPauseRecord?
        lock.withLock {
            guard var record = records[workstreamID] else { return }
            record.state = .paused
            record.acknowledgedAt = now
            records[workstreamID] = record
            persistLocked(record)
            updated = record
        }
        if let updated {
            writeWorktreeMarker(updated, worktreePath: worktreePath)
            return updated.toInfo()
        }
        return CLIPauseInfo(state: .none)
    }

    func resume(workstreamID: UUID, worktreePath: String?) -> (wasPaused: Bool, info: CLIPauseInfo) {
        let previous = lock.withLock { () -> CLIPauseRecord? in
            let prev = records.removeValue(forKey: workstreamID)
            try? FileManager.default.removeItem(at: fileURL(for: workstreamID))
            return prev
        }
        removeWorktreeMarker(worktreePath: worktreePath)
        return (previous != nil && previous?.state != CLIPauseState.none, CLIPauseInfo(state: .none))
    }

    func remove(workstreamID: UUID) {
        lock.withLock {
            records.removeValue(forKey: workstreamID)
            try? FileManager.default.removeItem(at: fileURL(for: workstreamID))
        }
    }

    private func fileURL(for workstreamID: UUID) -> URL {
        directoryURL.appendingPathComponent("\(workstreamID.uuidString.lowercased()).json")
    }

    private func persistLocked(_ record: CLIPauseRecord) {
        guard let data = try? CLIJSONCoding.makeEncoder(prettyPrinted: true).encode(record) else { return }
        try? FilePersistence.writeAtomically(data, to: fileURL(for: record.workstreamID))
    }

    private func writeWorktreeMarker(_ record: CLIPauseRecord, worktreePath: String?) {
        guard let worktreePath, FileManager.default.fileExists(atPath: worktreePath) else { return }
        let stateDir = URL(fileURLWithPath: worktreePath).appendingPathComponent(".dockyard-state", isDirectory: true)
        let markerURL = stateDir.appendingPathComponent("pause.json")
        guard let data = try? CLIJSONCoding.makeEncoder(prettyPrinted: true).encode(record) else { return }
        try? FilePersistence.writeAtomically(data, to: markerURL)
    }

    private func removeWorktreeMarker(worktreePath: String?) {
        guard let worktreePath else { return }
        let markerURL = URL(fileURLWithPath: worktreePath)
            .appendingPathComponent(".dockyard-state/pause.json")
        try? FileManager.default.removeItem(at: markerURL)
    }

    private func loadExisting() {
        guard let entries = try? FileManager.default.contentsOfDirectory(at: directoryURL, includingPropertiesForKeys: nil) else {
            return
        }
        let decoder = CLIJSONCoding.makeDecoder()
        for url in entries where url.pathExtension == "json" {
            guard let data = AgentStateFiles.readBoundedSnapshotData(from: url),
                  let record = try? decoder.decode(CLIPauseRecord.self, from: data)
            else { continue }
            records[record.workstreamID] = record
        }
    }
}

// MARK: - Operation Result Ledger (Post-disconnect Queryability)

final class CLIOperationLedger: @unchecked Sendable {
    static let maxEntries = 512
    static let ttl: TimeInterval = 3600

    private let lock = NSLock()
    private var byOperationID: [String: CLIOperationRecord] = [:]
    private var byRequestKey: [String: String] = [:]

    init() {}

    func record(_ op: CLIOperationRecord) {
        lock.lock()
        defer { lock.unlock() }
        byOperationID[op.operationId] = op
        if let reqID = op.requestId, !reqID.isEmpty {
            byRequestKey["\(op.kind):\(op.targetId):\(reqID)"] = op.operationId
        }
        pruneLocked(now: op.recordedAt)
    }

    func lookup(operationID: String, now: Date = Date()) -> CLIOperationRecord? {
        lock.lock()
        defer { lock.unlock() }
        guard let rec = byOperationID[operationID] else { return nil }
        if now.timeIntervalSince(rec.recordedAt) > Self.ttl {
            byOperationID.removeValue(forKey: operationID)
            return nil
        }
        return rec
    }

    func lookup(kind: String, targetId: String, requestId: String, now: Date = Date()) -> CLIOperationRecord? {
        lock.lock()
        defer { lock.unlock() }
        guard let opID = byRequestKey["\(kind):\(targetId):\(requestId)"],
              let rec = byOperationID[opID]
        else { return nil }
        if now.timeIntervalSince(rec.recordedAt) > Self.ttl {
            byOperationID.removeValue(forKey: opID)
            byRequestKey.removeValue(forKey: "\(kind):\(targetId):\(requestId)")
            return nil
        }
        return rec
    }

    private func pruneLocked(now: Date) {
        guard byOperationID.count > Self.maxEntries else { return }
        let cutoff = now.addingTimeInterval(-Self.ttl)
        byOperationID = byOperationID.filter { $0.value.recordedAt >= cutoff }
        if byOperationID.count > Self.maxEntries {
            let sorted = byOperationID.sorted { $0.value.recordedAt < $1.value.recordedAt }.map(\.key)
            for k in sorted.prefix(byOperationID.count - Self.maxEntries) {
                byOperationID.removeValue(forKey: k)
            }
        }
        let validIDs = Set(byOperationID.keys)
        byRequestKey = byRequestKey.filter { validIDs.contains($0.value) }
    }
}
