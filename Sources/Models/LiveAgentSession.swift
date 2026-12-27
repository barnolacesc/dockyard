// ABOUTME: Read-only discovery of live Dockyard Coding Agent tmux sessions.
// ABOUTME: Matches verified UUID and legacy agent sessions while rejecting dead, unrelated, or ambiguous panes.

import Foundation

struct LiveAgentSession: Equatable, Sendable {
    let workstreamID: UUID
    let name: String
    let sessionID: String
    let paneID: String
    let panePID: Int32
    var projectDirectory: String = ""
    var workingDirectory: String = ""
    var provider: String = ""

    /// One metadata query for all projects. Never capture the pane or read the agent's prompt.
    private static let format = [
        "#{session_name}", "#{session_id}", "#{pane_dead}", "#{pane_pid}", "#{pane_id}",
        "#{DY_WORKSTREAM_ID}", "#{DY_PROJECT_DIR}", "#{DY_WORKTREE_DIR}", "#{DY_CODING_CLI}",
    ].joined(separator: "\t")

    static func discover(
        tmuxPath: String, socket: String = AppConstants.appID, timeout: TimeInterval = 2
    ) -> [UUID: LiveAgentSession] {
        guard timeout.isFinite, timeout > 0, !socket.isEmpty, !socket.contains("/"),
              FileManager.default.isExecutableFile(atPath: tmuxPath),
              let output = TmuxInspector.runTmux(
                  tmuxPath: tmuxPath, args: ["-L", socket, "list-panes", "-a", "-F", format], timeout: timeout
              )
        else { return [:] }
        return parse(output, socket: socket)
    }

    static func parse(_ output: String, socket: String = AppConstants.appID) -> [UUID: LiveAgentSession] {
        // If the bounded reader hit its cap we may be missing contradictory rows.
        guard output.utf8.count < TmuxInspector.maximumOutputBytes else { return [:] }
        var sessions: [String: LiveAgentSession] = [:]
        var conflicts = Set<String>()
        for line in output.split(whereSeparator: \.isNewline) {
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard fields.count == 9, fields[2] == "0",
                  isNumericID(fields[1], prefix: "$"), isNumericID(fields[4], prefix: "%"),
                  let pid = Int32(fields[3]), pid > 0 else { continue }
            let name = fields[0], sessionID = fields[1]
            guard name.hasPrefix(socket + "/") else { continue }
            let identity = TmuxInspector.parseSessionName(name, socketPrefix: socket)
            let envID = UUID(uuidString: fields[5])
            let id: UUID
            switch identity.format {
            case "uuid_codex", "uuid_agy":
                guard let uuid = identity.workstreamUUID, fields[5].isEmpty || envID == uuid else {
                    conflicts.insert(sessionID)
                    continue
                }
                id = uuid
            case "legacy_agent":
                guard let envID, identity.projectSlug?.isEmpty == false, identity.workstreamSlug?.isEmpty == false else {
                    conflicts.insert(sessionID)
                    continue
                }
                id = envID
            default:
                continue
            }
            // Multiple panes in the same session need just one client.
            if let existing = sessions[sessionID] {
                if existing.workstreamID != id || existing.name != name { conflicts.insert(sessionID) }
                continue
            }
            sessions[sessionID] = LiveAgentSession(
                workstreamID: id, name: name, sessionID: sessionID, paneID: fields[4], panePID: pid,
                projectDirectory: fields[6], workingDirectory: fields[7], provider: fields[8]
            )
        }
        let candidates = sessions.values.filter { !conflicts.contains($0.sessionID) }
        return Dictionary(grouping: candidates, by: \.workstreamID).compactMapValues { $0.count == 1 ? $0.first : nil }
    }

    private static func isNumericID(_ value: String, prefix: Character) -> Bool {
        value.first == prefix && value.count > 1 && value.dropFirst().allSatisfy { $0.isASCII && $0.isNumber }
    }
}
