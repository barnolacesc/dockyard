// ABOUTME: Reconnects to live Coding Agent panes without running a provider or replaying input.
// ABOUTME: Only sessions belonging to an open workstream and its selected provider are eligible.

import Foundation

struct AgentReconnection: Equatable, Sendable {
    let session: LiveAgentSession
    let workingDirectory: String

    static func plan(
        projects: [Project],
        sessions: [UUID: LiveAgentSession],
        tools: ToolStatus,
        globalCLI: String,
        directoryExists: (String) -> Bool = {
            var isDirectory: ObjCBool = false
            return FileManager.default.fileExists(atPath: $0, isDirectory: &isDirectory) && isDirectory.boolValue
        }
    ) -> [AgentReconnection] {
        guard !sessions.isEmpty else { return [] }
        var result: [AgentReconnection] = []
        for project in projects {
            for workstream in project.workstreams {
                guard let session = sessions[workstream.id], session.workstreamID == workstream.id,
                      let directory = workstream.worktreePath, !directory.isEmpty,
                      directoryExists(directory) else { continue }
                let cli = tools.resolvedCodingCLI(storedValue: effectiveCodingCLIRaw(
                    workstream: workstream.codingCLI, global: globalCLI
                ))
                guard session.provider.isEmpty || session.provider == cli.rawValue,
                      matches(session.workingDirectory, directory),
                      matches(session.projectDirectory, project.directory) else { continue }
                let expectedName = TmuxSession.agentSessionName(
                    cli: cli, workstreamID: workstream.id, project: project.name, workstream: workstream.name
                )
                // Legacy names can predate a rename. Only accept that case with an
                // exact ID from the environment and both original directories.
                let renamed = expectedName.hasSuffix("/agent") && session.name.hasSuffix("/agent")
                    && !session.workingDirectory.isEmpty && !session.projectDirectory.isEmpty
                guard session.name == expectedName || renamed else { continue }
                result.append(AgentReconnection(session: session, workingDirectory: directory))
            }
        }
        return result
    }

    private static func matches(_ reported: String, _ expected: String) -> Bool {
        reported.isEmpty || reported == expected || TmuxInspector.canonicalPath(reported) == TmuxInspector.canonicalPath(expected)
    }

    /// Ask the server to check the original pane again immediately before attaching.
    /// A vanished or recreated target must never start a fresh agent in the background.
    func attachCommand(tmuxPath: String, socket: String = AppConstants.appID) -> String {
        let samePane = "#{&&:#{==:#{pane_pid},\(session.panePID)},#{==:#{session_id},\(session.sessionID)}}"
        let alive = "#{&&:#{==:#{pane_dead},0},\(samePane)}"
        let attach = "attach-session -E -t \(CommandBuilder.shellQuote(session.sessionID))"
        let args = [tmuxPath, "-u", "-L", socket, "if-shell", "-F", "-t", session.paneID, alive, attach]
        return args.map(CommandBuilder.shellQuote).joined(separator: " ")
    }
}
