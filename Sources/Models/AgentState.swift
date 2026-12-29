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
        let fields = data.flatMap(AgentSubagentHookInput.fields) ?? [:]
        return parse(fields: fields, requestedState: requestedState)
    }

    static func parse(fields jsonObject: [String: Any], requestedState: AgentState?) -> AgentStateHookMetadata {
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

/// A lifecycle hook can identify an agent, or just an invocation (Antigravity).
/// Only retain its bounded identifier and role.
struct AgentSubagentHookInput: Equatable {
    // SubagentStop can include the final assistant message. Keep the payload
    // bounded without rejecting normal long-form agent results.
    static let maximumInputBytes = 1024 * 1024
    static let maximumFieldBytes = 128

    let agentID: String
    let agentType: String

    static func decodeValidated(from data: Data) -> AgentSubagentHookInput? {
        decodeAllValidated(from: data).first
    }

    static func decodeAllValidated(from data: Data) -> [AgentSubagentHookInput] {
        guard let fields = fields(from: data) else { return [] }
        return decodeAllValidated(fields: fields)
    }

    static func fields(from data: Data) -> [String: Any]? {
        guard !data.isEmpty, data.count <= maximumInputBytes else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    static func decodeAllValidated(fields jsonObject: [String: Any]) -> [AgentSubagentHookInput] {
        if let error = jsonObject["error"], !(error is NSNull), error as? String != "" {
            return []
        }

        if let id = jsonObject["agent_id"] as? String {
            guard isValidID(id),
                  let type = jsonObject["agent_type"] as? String, isValidField(type)
            else { return [] }
            return [AgentSubagentHookInput(agentID: id, agentType: type)]
        }

        // Antigravity PostToolUse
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
                let toolCallID = (toolCall["id"] as? String).flatMap { isValidID($0) ? $0 : nil }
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

                    // A partial result cannot be mapped to roles by position.
                    let returnedID = returnedIDs.count == subagentsList.count ? returnedIDs[index] : nil
                    let explicitID = (subagent["agentID"] as? String)
                        ?? (subagent["agentId"] as? String)
                        ?? (subagent["agent_id"] as? String)
                    let convID = (subagent["conversationId"] as? String)
                        ?? (subagent["conversation_id"] as? String)
                    let callFallbackID = toolCallID
                        .map { subagentsList.count == 1 ? $0 : "\($0)-\(index + 1)" }
                        .flatMap { isValidField($0) ? $0 : nil }
                    guard let idField = explicitID ?? convID ?? returnedID ?? callFallbackID,
                          isValidID(idField),
                          idField != jsonObject["conversationId"] as? String,
                          idField != jsonObject["rootConversationId"] as? String
                    else { continue }

                    results.append(AgentSubagentHookInput(agentID: idField, agentType: resolvedType))
                }
                return results
            } else if name == "manage_subagents" {
                let action = (args["Action"] as? String) ?? (args["action"] as? String)
                if action == "kill_all" {
                    return [AgentSubagentHookInput(agentID: "*", agentType: "all")]
                }
                if action == "kill", let ids = (args["ConversationIds"] as? [String]) ?? (args["conversationIds"] as? [String]) {
                    return ids.compactMap { id in
                        isValidID(id) ? AgentSubagentHookInput(agentID: id, agentType: "Subagent") : nil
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
            let pattern = #"(?i)\bconversation ID:\s*([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\b"#
            if let regex = try? NSRegularExpression(pattern: pattern) {
                let range = NSRange(str.startIndex..<str.endIndex, in: str)
                let matches = regex.matches(in: str, range: range)
                let uuids = matches.compactMap { match -> String? in
                    guard let r = Range(match.range(at: 1), in: str) else { return nil }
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

    static func isValidID(_ value: String) -> Bool {
        value != "*" && isValidField(value)
    }

    static func isValidField(_ value: String) -> Bool {
        let bytes = value.utf8.count
        guard bytes > 0, bytes <= maximumFieldBytes,
              !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return false }
        return value.unicodeScalars.allSatisfy {
            !CharacterSet.controlCharacters.contains($0) && !CharacterSet.newlines.contains($0)
        }
    }
}

enum AgentSubagentSource: String, Codable {
    case claude, codex, agy
}

/// The last observed event. A request does not prove that the user hasn't
/// already answered it, and an invocation is not a progress estimate.
enum AgentSubagentActivity: String, Codable {
    case started, invoked, working, requestedApproval, requestedInput
}

enum AgentSubagentEvent: String {
    case start, stop
}

/// Resolve the actor before applying a state change or recording a Codex
/// session. A child hook can share the parent's session_id and directory.
enum AgentHookAction: Equatable {
    case main(AgentStateHookMetadata)
    case start([AgentSubagentHookInput], AgentSubagentSource)
    case update(String, AgentSubagentActivity)
    case stop([String])
    case stopAll
    case ignore

    static func resolve(
        data: Data,
        requestedState: AgentState?,
        subagentEvent: AgentSubagentEvent? = nil,
        codexSubagent: Bool = false
    ) -> AgentHookAction {
        // A legacy invocation without stdin can still set the main state.
        // Never reinterpret malformed or oversized input as a parent event.
        guard let fields = data.isEmpty ? [:] : AgentSubagentHookInput.fields(from: data) else { return .ignore }
        let event = fields["hook_event_name"] as? String
        let metadata = AgentStateHookMetadata.parse(fields: fields, requestedState: requestedState)
        if metadata.shouldSkipStateUpdate { return .ignore }

        if fields["agent_id"] != nil || event == "SubagentStart" || event == "SubagentStop" {
            guard let id = fields["agent_id"] as? String,
                  AgentSubagentHookInput.isValidID(id),
                  id != fields["session_id"] as? String
            else { return .ignore }
            switch (subagentEvent, event) {
            case (.start, "SubagentStart"):
                let inputs = AgentSubagentHookInput.decodeAllValidated(fields: fields)
                guard !inputs.isEmpty else { return .ignore }
                return .start(inputs, codexSubagent ? .codex : .claude)
            case (.stop, "SubagentStop"):
                // Stop is keyed by ID even if the client omits the role.
                return .stop([id])
            case (nil, "PermissionRequest") where requestedState == .waiting:
                return .update(id, .requestedApproval)
            case (nil, "Notification") where requestedState == .waiting:
                switch metadata.reason {
                case AgentStateReason.permissionPrompt: return .update(id, .requestedApproval)
                case AgentStateReason.elicitationDialog, AgentStateReason.idlePrompt: return .update(id, .requestedInput)
                default: return .ignore
                }
            case (nil, "UserPromptSubmit") where requestedState == .working:
                return .update(id, .working)
            default:
                return .ignore
            }
        }

        // Antigravity emits the same invocation/tool/Stop hooks in children.
        // A nested invocation must never clear the entire workstream.
        if let root = fields["rootConversationId"] {
            guard let rootID = root as? String, AgentSubagentHookInput.isValidID(rootID),
                  let id = fields["conversationId"] as? String, AgentSubagentHookInput.isValidID(id)
            else { return .ignore }
            if id != rootID {
                guard subagentEvent == nil else { return .ignore }
                switch requestedState {
                case .idle: return metadata.shouldRemoveSubagents ? .stop([id]) : .ignore
                case .waiting: return .update(id, .requestedInput)
                case .working: return .update(id, .working)
                case nil: return .ignore
                }
            }
        }

        let tool = fields["toolCall"] as? [String: Any]
        let name = tool?["name"] as? String
        if let subagentEvent {
            guard !codexSubagent,
                  name == (subagentEvent == .start ? "invoke_subagent" : "manage_subagents")
            else { return .ignore }
            let inputs = AgentSubagentHookInput.decodeAllValidated(fields: fields)
            guard !inputs.isEmpty else { return .ignore }
            if subagentEvent == .start { return .start(inputs, .agy) }
            return inputs.first?.agentID == "*" ? .stopAll : .stop(inputs.map(\.agentID))
        }
        // The Antigravity PostToolUse wildcard also matches the lifecycle
        // hooks above. Its second invocation must not replace a waiting parent.
        if name == "invoke_subagent" || name == "manage_subagents" { return .ignore }
        return .main(metadata)
    }

    func apply(
        for workstreamID: UUID,
        pid: Int32,
        chromeActive: Bool? = nil,
        now: Date = Date(),
        directoryURL: URL = AgentStateFiles.directoryURL
    ) throws {
        switch self {
        case .ignore: return
        case let .main(metadata):
            let url = AgentStateFiles.fileURL(for: workstreamID, directoryURL: directoryURL)
            let existing = AgentStateFiles.load(from: url)
            let snapshot = AgentStateSnapshot(
                state: metadata.effectiveState ?? existing?.state ?? .idle,
                updatedAt: now,
                pid: pid,
                chromeActive: chromeActive ?? existing?.chromeActive ?? false,
                reason: metadata.effectiveState == nil ? existing?.reason : metadata.reason
            )
            try AgentStateFiles.write(snapshot, for: workstreamID, directoryURL: directoryURL)
            if metadata.shouldRemoveSubagents {
                AgentSubagentFiles.removeAll(for: workstreamID, directoryURL: directoryURL)
            }
        case let .start(inputs, source):
            for input in inputs {
                let snapshot = AgentSubagentSnapshot(
                    workstreamID: workstreamID, agentID: input.agentID, agentType: input.agentType,
                    updatedAt: now, pid: pid, source: source, activity: source == .agy ? .invoked : .started
                )
                try AgentSubagentFiles.write(snapshot, directoryURL: directoryURL)
            }
        case let .update(id, activity):
            try AgentSubagentFiles.update(
                activity, for: workstreamID, agentID: id, pid: pid, now: now, directoryURL: directoryURL
            )
        case let .stop(ids):
            for id in ids {
                try AgentSubagentFiles.remove(workstreamID: workstreamID, agentID: id, pid: pid, directoryURL: directoryURL)
            }
        case .stopAll:
            AgentSubagentFiles.removeAll(for: workstreamID, directoryURL: directoryURL)
        }
    }
}

/// One active subagent per file. Older files only recorded its start.
struct AgentSubagentSnapshot: Codable, Equatable {
    let workstreamID: UUID
    let agentID: String
    let agentType: String
    var updatedAt: Date
    let pid: Int32
    var source: AgentSubagentSource?
    var activity: AgentSubagentActivity?

    var lastEventIsRequest: Bool {
        activity == .requestedApproval || activity == .requestedInput
    }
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
        guard AgentSubagentHookInput.isValidID(agentID) else { return nil }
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
              snapshot.pid > 1,
              AgentSubagentHookInput.isValidField(snapshot.agentType),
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

    /// Hooks run in separate processes. Lock the stable directory, since a
    /// snapshot's inode changes on replacement. Readers still see atomic files.
    private static func withMutationLock(
        in directoryURL: URL,
        createDirectory: Bool = false,
        _ body: () throws -> Void
    ) throws {
        if createDirectory {
            try FilePersistence.preparePrivateDirectory(at: directoryURL)
        }
        let flags = O_RDONLY | O_CLOEXEC | O_DIRECTORY | O_NOFOLLOW | O_EXLOCK
        var descriptor: Int32
        repeat {
            descriptor = open(directoryURL.path, flags)
        } while descriptor < 0 && errno == EINTR
        guard descriptor >= 0 else {
            if !createDirectory, errno == ENOENT { return }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        defer { close(descriptor) }
        try body()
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
        try withMutationLock(in: directoryURL, createDirectory: true) {
            try FilePersistence.writeAtomically(data, to: url)
        }
    }

    static func update(
        _ activity: AgentSubagentActivity,
        for workstreamID: UUID,
        agentID: String,
        pid: Int32,
        now: Date,
        directoryURL: URL
    ) throws {
        guard let url = fileURL(for: workstreamID, agentID: agentID, directoryURL: directoryURL) else { return }
        try withMutationLock(in: directoryURL) {
            guard var snapshot = load(from: url), snapshot.pid == pid, snapshot.updatedAt <= now else { return }
            snapshot.activity = activity
            snapshot.updatedAt = now

            // An external cache cleanup can still remove a file without taking the lock.
            let temporary = directoryURL.appendingPathComponent(".\(UUID().uuidString).tmp")
            try FilePersistence.writeAtomically(encoder.encode(snapshot), to: temporary)
            defer { unlink(temporary.path) }
            if renamex_np(temporary.path, url.path, UInt32(RENAME_SWAP)) != 0, errno != ENOENT {
                throw CocoaError(.fileWriteUnknown)
            }
        }
    }

    static func remove(
        workstreamID: UUID,
        agentID: String,
        pid: Int32? = nil,
        directoryURL: URL = AgentStateFiles.directoryURL
    ) throws {
        guard let url = fileURL(
            for: workstreamID,
            agentID: agentID,
            directoryURL: directoryURL
        ) else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        try withMutationLock(in: directoryURL) {
            if let pid, load(from: url)?.pid != pid { return }
            if unlink(url.path) != 0, errno != ENOENT {
                throw CocoaError(.fileWriteUnknown)
            }
        }
    }

    static func removeAll(
        for workstreamID: UUID,
        directoryURL: URL = AgentStateFiles.directoryURL
    ) {
        try? withMutationLock(in: directoryURL) {
            let entries = try FileManager.default.contentsOfDirectory(at: directoryURL, includingPropertiesForKeys: nil)
            let prefix = "\(workstreamID.uuidString.lowercased())--"
            for url in entries where url.lastPathComponent.hasPrefix(prefix) && isSubagentFile(url) {
                try? FileManager.default.removeItem(at: url)
            }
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

    static func fileURL(for workstreamID: UUID, directoryURL: URL = AgentStateFiles.directoryURL) -> URL {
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

    static func write(
        _ snapshot: AgentStateSnapshot,
        for workstreamID: UUID,
        directoryURL: URL = AgentStateFiles.directoryURL
    ) throws {
        let data = try encoder.encode(snapshot)
        try FilePersistence.writeAtomically(data, to: fileURL(for: workstreamID, directoryURL: directoryURL))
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
