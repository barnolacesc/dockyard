// ABOUTME: Persistent project and floating shells, keyed by their saved terminal surface IDs.
// ABOUTME: These shells have normal exit semantics and never participate in agent respawn or cleanup.

import Foundation

struct TerminalSession: Equatable {
    static let socket = "\(AppConstants.appID)-terminals"
    let sessionID: String
    let paneID: String
    let panePID: Int32

    static func name(for id: UUID) -> String {
        "terminal-\(id.uuidString.lowercased())"
    }

    /// Only a visible tab may start a shell. Never attach by name to an unverified session.
    static func startCommand(
        for id: UUID, directory: String, tmuxPath: String, socket: String = socket,
        cacheDirectory: URL = AppConstants.cacheDirectory, shell: String = CommandBuilder.userShell
    ) -> String {
        let config = TmuxSession.configPath(in: cacheDirectory, remainOnExit: false)
        let args = [
            tmuxPath, "-u", "-L", socket, "-f", config, "new-session", "-s", name(for: id),
            "-c", directory, "-e", "\(ProjectTerminal.surfaceIDEnvVar)=\(id.uuidString)", shell, "-l",
        ]
        return args.map(CommandBuilder.shellQuote).joined(separator: " ")
    }

    func attachCommand(tmuxPath: String, socket: String = socket) -> String {
        TmuxSession.attachCommand(
            tmuxPath: tmuxPath, socket: socket, sessionID: sessionID, paneID: paneID, panePID: panePID
        )
    }

    static func discover(tmuxPath: String, socket: String = socket) -> [UUID: Self] {
        let format = [
            "#{session_name}", "#{\(ProjectTerminal.surfaceIDEnvVar)}", "#{session_id}",
            "#{pane_id}", "#{pane_pid}", "#{pane_dead}",
        ].joined(separator: "\t")
        guard let output = TmuxInspector.runTmux(
            tmuxPath: tmuxPath, args: ["-L", socket, "list-panes", "-a", "-F", format], timeout: 2
        ) else { return [:] }
        return parse(output)
    }

    static func parse(_ output: String) -> [UUID: Self] {
        guard output.utf8.count < TmuxInspector.maximumOutputBytes else { return [:] }
        var sessions: [UUID: Self] = [:]
        var ambiguous = Set<UUID>()
        for line in output.split(whereSeparator: \.isNewline) {
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard fields.count == 6, fields[5] == "0",
                  let id = UUID(uuidString: fields[1]), fields[0] == name(for: id),
                  TmuxSession.isNumericID(fields[2], prefix: "$"), TmuxSession.isNumericID(fields[3], prefix: "%"),
                  let pid = Int32(fields[4]), pid > 0 else { continue }
            if sessions[id] != nil { ambiguous.insert(id) }
            sessions[id] = Self(sessionID: fields[2], paneID: fields[3], panePID: pid)
        }
        return sessions.filter { !ambiguous.contains($0.key) }
    }

    /// Only an explicit tab close should end the shell. Check the marker in the same server request.
    static func close(_ id: UUID, tmuxPath: String, socket: String = socket) {
        let target = "=\(name(for: id))"
        let owned = "#{==:#{\(ProjectTerminal.surfaceIDEnvVar)},\(id.uuidString)}"
        _ = TmuxInspector.runTmux(
            tmuxPath: tmuxPath,
            args: ["-L", socket, "if-shell", "-F", "-t", "\(target):", owned, "kill-session -t \(target)"],
            timeout: 2
        )
    }
}
