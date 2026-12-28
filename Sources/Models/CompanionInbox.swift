// ABOUTME: Shares per-workstream read state between the Mac and paired Companions.
// ABOUTME: A receipt refers to the main agent's turn, never to a poll or a subagent update.

import Foundation

struct CompanionInboxTurn: Equatable {
    let state: AgentState?
    let key: String
    let failed: Bool

    init(state: AgentState?, snapshot: AgentStateSnapshot?) {
        self.state = state
        failed = state == .idle && snapshot?.state == .idle && snapshot?.reason == AgentStateReason.error
        let kind = failed ? "error" : state?.rawValue ?? "inactive"
        // The aggregate stateUpdatedAt also advances for helper activity. Only
        // the primary hook can introduce a different question or finished turn.
        if let snapshot, state == .waiting || state == .idle {
            key = "\(kind):\(snapshot.updatedAt.timeIntervalSince1970)"
        } else {
            key = kind
        }
    }

    var needsAttention: Bool {
        state == .waiting || failed
    }
}

struct CompanionInboxItem: Equatable {
    let turn: String
    let unread: Bool
    let muted: Bool
    let failed: Bool

    var dictionary: [String: Any] {
        ["turn": turn, "unread": unread, "muted": muted, "failed": failed]
    }
}

/// Absolute values make retries idempotent. A read receipt for a previous
/// question must never acknowledge a new one, even for the same workstream.
enum CompanionInboxChange: Decodable, Equatable {
    case mute(Bool)
    case unread(Bool, turn: String)

    private enum CodingKeys: String, CodingKey { case muted, unread, turn }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        if values.contains(.muted), !values.contains(.unread), !values.contains(.turn) {
            self = try .mute(values.decode(Bool.self, forKey: .muted))
        } else if !values.contains(.muted) {
            let turn = try values.decode(String.self, forKey: .turn)
            guard !turn.isEmpty, turn.utf8.count <= 80 else {
                throw DecodingError.dataCorruptedError(forKey: .turn, in: values, debugDescription: "Invalid turn")
            }
            self = try .unread(values.decode(Bool.self, forKey: .unread), turn: turn)
        } else {
            throw DecodingError.dataCorruptedError(forKey: .muted, in: values, debugDescription: "Expected one change")
        }
    }
}

/// One marker at most per workstream. No activity history, prompt or terminal
/// content is stored. Waiting remains actionable even after the question is read.
struct WorkstreamReadState {
    private static let storageKey = "dockyard.workstreamReadState.v1"
    private let defaults: UserDefaults

    enum Marker: Codable, Equatable {
        case seen(String)
        case unread
        case completed(Date)

        var completedAt: Date? {
            if case let .completed(date) = self { return date }
            return nil
        }
    }

    private var markers: [UUID: Marker]

    init(defaults: UserDefaults) {
        self.defaults = defaults
        markers = SidebarPersistence.decode([UUID: Marker].self, forKey: Self.storageKey, defaults: defaults) ?? [:]
    }

    var unreadCompletions: Set<UUID> {
        Set(markers.compactMap { $0.value.completedAt == nil ? nil : $0.key })
    }

    func completedAt(_ id: UUID) -> Date? {
        markers[id]?.completedAt
    }

    func isUnread(_ id: UUID, turn: CompanionInboxTurn) -> Bool {
        switch markers[id] {
        case let .seen(key): turn.needsAttention && key != turn.key
        case .unread: turn.state == .working || turn.needsAttention
        case .completed: true
        case nil: turn.needsAttention
        }
    }

    mutating func set(_ marker: Marker?, for id: UUID) {
        guard markers[id] != marker else { return }
        markers[id] = marker
        save()
    }

    mutating func markCompletedRead(_ ids: Set<UUID>, turnForID: (UUID) -> CompanionInboxTurn) {
        guard !ids.isEmpty else { return }
        for id in ids {
            let turn = turnForID(id)
            markers[id] = turn.failed ? .seen(turn.key) : nil
        }
        save()
    }

    /// The initial agent scan emits no lifecycle events. Drop old completions
    /// when a new turn started while Dockyard was closed.
    mutating func reconcile(with states: [UUID: AgentState], existingIDs: Set<UUID>) {
        let before = markers.count
        markers = markers.filter { id, marker in
            existingIDs.contains(id) && !(states[id] == .working && marker.completedAt != nil)
        }
        if markers.count != before { save() }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(markers) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }
}
