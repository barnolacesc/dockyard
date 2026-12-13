// ABOUTME: Agent lifecycle state model and on-disk snapshot format.
// ABOUTME: Written by the dy-agent-state helper, read by AgentStateStore.

import Darwin
import Foundation

/// The lifecycle state of a workstream's Coding Agent.
enum AgentState: String, Codable, Equatable {
    /// Agent is processing a turn (most recent hook was UserPromptSubmit).
    case working
    /// Agent is blocked waiting for the user (most recent hook was Notification).
    case waiting
    /// Agent's turn ended (most recent hook was Stop) or process is dead.
    case idle
}

/// Well-known lifecycle reasons attached to agent state snapshots.
enum AgentStateReason {
    static let userCanceled = "user_canceled"
    static let error = "error"
    static let permissionPrompt = "permission_prompt"
    static let elicitationDialog = "elicitation_dialog"
    static let idlePrompt = "idle_prompt"
    static let authSuccess = "auth_success"
}

/// Bounded lifecycle metadata extracted from Coding Agent hook stdin payloads.
struct AgentStateHookMetadata: Equatable {
    let reason: String?
    let effectiveState: AgentState?
    let shouldRemoveSubagents: Bool
    let shouldSkipStateUpdate: Bool

    static func parse(data: Data?, requestedState: AgentState?) -> AgentStateHookMetadata {
        let defaultRemoveSubagents = (requestedState == .idle)
        guard let data,
              !data.isEmpty,
              data.count <= AgentSubagentHookInput.maximumInputBytes,
              let jsonObject = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            return AgentStateHookMetadata(
                reason: nil,
                effectiveState: requestedState,
                shouldRemoveSubagents: defaultRemoveSubagents,
                shouldSkipStateUpdate: false
            )
        }

        switch requestedState {
        case .idle:
            let fullyIdle = (jsonObject["fullyIdle"] as? Bool) ?? true
            var reason: String?
            if let terminationReason = (jsonObject["terminationReason"] as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .uppercased(),
                !terminationReason.isEmpty
            {
                switch terminationReason {
                case "USER_CANCELED":
                    reason = AgentStateReason.userCanceled
                case "ERROR":
                    reason = AgentStateReason.error
                default:
                    reason = nil
                }
            }
            if reason == nil,
               let errorText = (jsonObject["error"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !errorText.isEmpty
            {
                reason = AgentStateReason.error
            }
            // When an agent pauses a turn while background tasks or subagents are still active
            // (e.g., Antigravity CLI Stop hook with fullyIdle: false), keep the workstream in .working
            // so it stays in "In progress" instead of dropping into "Ideas & ready".
            let keepWorking = !fullyIdle && reason == nil
            return AgentStateHookMetadata(
                reason: reason,
                effectiveState: keepWorking ? .working : .idle,
                shouldRemoveSubagents: fullyIdle,
                shouldSkipStateUpdate: false
            )

        case .waiting:
            let rawType = ((jsonObject["notification_type"] as? String)
                ?? (jsonObject["notificationType"] as? String))?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            switch rawType {
            case AgentStateReason.permissionPrompt:
                return AgentStateHookMetadata(
                    reason: AgentStateReason.permissionPrompt,
                    effectiveState: .waiting,
                    shouldRemoveSubagents: false,
                    shouldSkipStateUpdate: false
                )
            case AgentStateReason.elicitationDialog:
                return AgentStateHookMetadata(
                    reason: AgentStateReason.elicitationDialog,
                    effectiveState: .waiting,
                    shouldRemoveSubagents: false,
                    shouldSkipStateUpdate: false
                )
            case AgentStateReason.idlePrompt:
                return AgentStateHookMetadata(
                    reason: AgentStateReason.idlePrompt,
                    effectiveState: .waiting,
                    shouldRemoveSubagents: false,
                    shouldSkipStateUpdate: false
                )
            case AgentStateReason.authSuccess:
                return AgentStateHookMetadata(
                    reason: AgentStateReason.authSuccess,
                    effectiveState: .waiting,
                    shouldRemoveSubagents: false,
                    shouldSkipStateUpdate: true
                )
            default:
                return AgentStateHookMetadata(
                    reason: nil,
                    effectiveState: .waiting,
                    shouldRemoveSubagents: false,
                    shouldSkipStateUpdate: false
                )
            }

        case .working, nil:
            return AgentStateHookMetadata(
                reason: nil,
                effectiveState: requestedState,
                shouldRemoveSubagents: false,
                shouldSkipStateUpdate: false
            )
        }
    }
}

/// On-disk snapshot written by `dy-agent-state` and read by `AgentStateStore`.
struct AgentStateSnapshot: Codable, Equatable {
    let state: AgentState
    let updatedAt: Date
    let pid: Int32
    /// True only while the agent has a Claude in Chrome MCP tool call in flight.
    let chromeActive: Bool
    /// Optional normalized hook reason (e.g., "user_canceled", "error", "permission_prompt").
    let reason: String?

    init(
        state: AgentState,
        updatedAt: Date,
        pid: Int32,
        chromeActive: Bool = false,
        reason: String? = nil
    ) {
        self.state = state
        self.updatedAt = updatedAt
        self.pid = pid
        self.chromeActive = chromeActive
        self.reason = reason
    }

    private enum CodingKeys: String, CodingKey {
        case state
        case updatedAt
        case pid
        case chromeActive
        case reason
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        state = try container.decode(AgentState.self, forKey: .state)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        pid = try container.decode(Int32.self, forKey: .pid)
        // State files written before Chrome activity tracking did not contain this key.
        chromeActive = try container.decodeIfPresent(Bool.self, forKey: .chromeActive) ?? false
        reason = try container.decodeIfPresent(String.self, forKey: .reason)
    }
}

/// The bounded lifecycle payload Claude Code sends to SubagentStart and
/// SubagentStop command hooks. No transcript or assistant content is retained.
struct AgentSubagentHookInput: Codable, Equatable {
    // SubagentStop can include the final assistant message. Keep the payload
    // bounded without rejecting normal long-form agent results.
    static let maximumInputBytes = 1024 * 1024
    static let maximumFieldBytes = 128

    let agentID: String
    let agentType: String

    private enum CodingKeys: String, CodingKey {
        case agentID = "agent_id"
        case agentType = "agent_type"
    }

    static func decodeValidated(from data: Data) -> AgentSubagentHookInput? {
        decodeAllValidated(from: data).first
    }

    static func decodeAllValidated(from data: Data) -> [AgentSubagentHookInput] {
        guard !data.isEmpty, data.count <= maximumInputBytes else { return [] }

        // 1. Direct format (Claude Code: {"agent_id": "...", "agent_type": "..."})
        if let input = try? JSONDecoder().decode(AgentSubagentHookInput.self, from: data),
           isValidField(input.agentID),
           isValidField(input.agentType)
        {
            return [input]
        }

        // 2. Tool-call format (Antigravity CLI: {"toolCall": ...})
        guard let jsonObject = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return []
        }

        if let error = jsonObject["error"] as? String, !error.isEmpty {
            return []
        }

        if let toolCall = jsonObject["toolCall"] as? [String: Any],
           let name = toolCall["name"] as? String,
           let args = toolCall["args"] as? [String: Any]
        {
            if name == "invoke_subagent" {
                var subagentsList = (args["Subagents"] as? [[String: Any]])
                    ?? (args["subagents"] as? [[String: Any]])
                    ?? []
                if subagentsList.isEmpty {
                    let singleKeys = ["TypeName", "typeName", "type_name", "Role", "role", "Prompt", "prompt"]
                    if singleKeys.contains(where: { args[$0] != nil }) {
                        subagentsList = [args]
                    }
                }
                let toolCallID = (toolCall["id"] as? String).flatMap { isValidField($0) ? $0 : nil }
                let returnedIDs = extractConversationIDs(from: jsonObject)
                var results: [AgentSubagentHookInput] = []
                for (index, subagent) in subagentsList.enumerated() {
                    let role = (subagent["Role"] as? String) ?? (subagent["role"] as? String)
                    let typeName = (subagent["TypeName"] as? String)
                        ?? (subagent["typeName"] as? String)
                        ?? (subagent["type_name"] as? String)
                        ?? (subagent["type"] as? String)
                    let resolvedType = role ?? typeName ?? "Subagent"
                    guard isValidField(resolvedType) else { continue }

                    let returnedID = index < returnedIDs.count ? returnedIDs[index] : nil
                    let explicitID = (subagent["agentID"] as? String)
                        ?? (subagent["agentId"] as? String)
                        ?? (subagent["agent_id"] as? String)
                    let convID = (subagent["conversationId"] as? String)
                        ?? (subagent["conversation_id"] as? String)
                    let callFallbackID = toolCallID
                        .map { subagentsList.count == 1 ? $0 : "\($0)-\(index + 1)" }
                        .flatMap { isValidField($0) ? $0 : nil }
                    let fallbackID = callFallbackID ?? "\(typeName ?? "subagent")-\(index + 1)"
                    let idField = explicitID ?? convID ?? returnedID ?? fallbackID
                    guard isValidField(idField) else { continue }

                    results.append(AgentSubagentHookInput(agentID: idField, agentType: resolvedType))
                }
                return results
            } else if name == "manage_subagents" {
                let action = (args["Action"] as? String) ?? (args["action"] as? String)
                if action == "kill_all" {
                    return [AgentSubagentHookInput(agentID: "*", agentType: "all")]
                }
                if let ids = (args["ConversationIds"] as? [String]) ?? (args["conversationIds"] as? [String]) {
                    return ids.compactMap { id in
                        isValidField(id) ? AgentSubagentHookInput(agentID: id, agentType: "Subagent") : nil
                    }
                }
            }
        }

        return []
    }

    private static func extractConversationIDs(from jsonObject: [String: Any]) -> [String] {
        guard let result = jsonObject["result"] else { return [] }
        return extractIDs(from: result)
    }

    private static func extractIDs(from obj: Any) -> [String] {
        if let str = obj as? String {
            if let data = str.data(using: .utf8),
               let json = try? JSONSerialization.jsonObject(with: data) {
                let fromJSON = extractIDs(from: json)
                if !fromJSON.isEmpty {
                    return fromJSON
                }
            }
            let pattern = #"[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}"#
            if let regex = try? NSRegularExpression(pattern: pattern) {
                let range = NSRange(str.startIndex..<str.endIndex, in: str)
                let matches = regex.matches(in: str, range: range)
                let uuids = matches.compactMap { match -> String? in
                    guard let r = Range(match.range, in: str) else { return nil }
                    let matched = String(str[r])
                    return isValidField(matched) ? matched : nil
                }
                if !uuids.isEmpty {
                    return uuids
                }
            }
        } else if let dict = obj as? [String: Any] {
            let candidateKeys = ["conversationId", "conversationID", "conversation_id", "agentID", "agentId", "agent_id"]
            for key in candidateKeys {
                if let id = dict[key] as? String, isValidField(id) {
                    return [id]
                }
            }
            for key in ["subagents", "Subagents", "items", "results"] {
                if let list = dict[key] as? [Any] {
                    let fromList = list.flatMap { extractIDs(from: $0) }
                    if !fromList.isEmpty {
                        return fromList
                    }
                }
            }
        } else if let arr = obj as? [Any] {
            let fromArr = arr.flatMap { extractIDs(from: $0) }
            if !fromArr.isEmpty {
                return fromArr
            }
        }
        return []
    }

    private static func isValidField(_ value: String) -> Bool {
        let bytes = value.utf8.count
        guard bytes > 0, bytes <= maximumFieldBytes else { return false }
        return value.unicodeScalars.allSatisfy {
            !CharacterSet.controlCharacters.contains($0)
        }
    }
}

/// One active Claude Code subagent. Separate files avoid lost updates when
/// multiple lifecycle hooks run concurrently.
struct AgentSubagentSnapshot: Codable, Equatable {
    let workstreamID: UUID
    let agentID: String
    let agentType: String
    let updatedAt: Date
    let pid: Int32
}

enum AgentSubagentFiles {
    private static let suffix = ".subagent.json"

    static func isSubagentFile(_ url: URL) -> Bool {
        url.lastPathComponent.hasSuffix(suffix)
    }

    static func fileURL(
        for workstreamID: UUID,
        agentID: String,
        directoryURL: URL = AgentStateFiles.directoryURL
    ) -> URL? {
        guard agentID.utf8.count > 0,
              agentID.utf8.count <= AgentSubagentHookInput.maximumFieldBytes
        else {
            return nil
        }
        let encodedID = Data(agentID.utf8)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        let filename = "\(workstreamID.uuidString.lowercased())--\(encodedID)\(suffix)"
        return directoryURL.appendingPathComponent(filename)
    }

    static func load(from url: URL) -> AgentSubagentSnapshot? {
        guard isSubagentFile(url),
              let data = AgentStateFiles.readBoundedSnapshotData(from: url),
              let snapshot = try? decoder.decode(AgentSubagentSnapshot.self, from: data),
              let canonicalURL = fileURL(
                  for: snapshot.workstreamID,
                  agentID: snapshot.agentID,
                  directoryURL: url.deletingLastPathComponent()
              ),
              canonicalURL.standardizedFileURL == url.standardizedFileURL
        else {
            return nil
        }
        return snapshot
    }

    static func write(
        _ snapshot: AgentSubagentSnapshot,
        directoryURL: URL = AgentStateFiles.directoryURL
    ) throws {
        guard let url = fileURL(
            for: snapshot.workstreamID,
            agentID: snapshot.agentID,
            directoryURL: directoryURL
        ) else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        let data = try encoder.encode(snapshot)
        try FilePersistence.writeAtomically(data, to: url)
    }

    static func remove(
        workstreamID: UUID,
        agentID: String,
        directoryURL: URL = AgentStateFiles.directoryURL
    ) throws {
        guard let url = fileURL(
            for: workstreamID,
            agentID: agentID,
            directoryURL: directoryURL
        ) else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try FileManager.default.removeItem(at: url)
    }

    static func removeAll(
        for workstreamID: UUID,
        directoryURL: URL = AgentStateFiles.directoryURL
    ) {
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: nil
        ) else {
            return
        }
        let prefix = "\(workstreamID.uuidString.lowercased())--"
        for url in entries where url.lastPathComponent.hasPrefix(prefix) && isSubagentFile(url) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}

/// Static helpers for the on-disk state files. The observable singleton that
/// watches the directory and publishes changes is `AgentStateStore` (added in
/// the next task).
enum AgentStateFiles {
    static let maximumSnapshotBytes = 1_048_576

    static var directoryURL: URL {
        AppConstants.cacheDirectory.appendingPathComponent("agent-state", isDirectory: true)
    }

    static func fileURL(for workstreamID: UUID) -> URL {
        directoryURL.appendingPathComponent("\(workstreamID.uuidString.lowercased()).json")
    }

    static func load(for workstreamID: UUID) -> AgentStateSnapshot? {
        load(from: fileURL(for: workstreamID))
    }

    static func load(from url: URL) -> AgentStateSnapshot? {
        guard let data = readBoundedSnapshotData(from: url) else { return nil }
        return try? decoder.decode(AgentStateSnapshot.self, from: data)
    }

    /// Returns the snapshot only if the recorded pid is still alive. Stale files
    /// are returned as nil (the indicator shows `unknown`, i.e. no dot).
    static func loadValidated(for workstreamID: UUID) -> AgentStateSnapshot? {
        guard let snapshot = load(for: workstreamID),
              RunStateStore.isProcessRunning(pid: snapshot.pid)
        else {
            return nil
        }
        return snapshot
    }

    static func write(_ snapshot: AgentStateSnapshot, for workstreamID: UUID) throws {
        let data = try encoder.encode(snapshot)
        try FilePersistence.writeAtomically(data, to: fileURL(for: workstreamID))
    }

    static func remove(for workstreamID: UUID) {
        try? FileManager.default.removeItem(at: fileURL(for: workstreamID))
        AgentSubagentFiles.removeAll(for: workstreamID)
    }

    static func readBoundedSnapshotData(from url: URL) -> Data? {
        let descriptor = open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard descriptor >= 0 else { return nil }
        defer { close(descriptor) }

        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0,
              (metadata.st_mode & S_IFMT) == S_IFREG,
              metadata.st_size >= 0,
              metadata.st_size <= off_t(maximumSnapshotBytes)
        else {
            return nil
        }

        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: false)
        var data = Data()
        data.reserveCapacity(Int(metadata.st_size))

        do {
            while data.count <= maximumSnapshotBytes {
                let remaining = maximumSnapshotBytes + 1 - data.count
                let chunkSize = min(64 * 1024, remaining)
                guard chunkSize > 0 else { break }
                guard let chunk = try handle.read(upToCount: chunkSize), !chunk.isEmpty else { break }
                data.append(chunk)
            }
        } catch {
            return nil
        }

        guard data.count <= maximumSnapshotBytes else { return nil }
        return data
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}
