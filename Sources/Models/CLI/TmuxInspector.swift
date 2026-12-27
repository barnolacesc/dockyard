// ABOUTME: Strict inspector for Dockyard's dedicated tmux server socket.
// ABOUTME: Recognizes UUID (codex/agy) and legacy agent sessions, validates ownership, and prevents false matches.

import Darwin
import Foundation

struct InspectedTmuxSession: Equatable, Sendable {
    let sessionId: String
    let rawTmuxSessionID: String
    let sessionName: String
    let socket: String
    let format: String
    let role: String
    let parsedWorkstreamUUID: UUID?
    let parsedProjectSlug: String?
    let parsedWorkstreamSlug: String?
    let createdAt: Date?
    let lastActivityAt: Date?
    let attachedClients: Int
    let panes: [CLITmuxPaneSummary]
    let envWorkstreamID: UUID?
    let envProjectName: String?
    let envProjectDirectory: String?
    let envWorktreeDirectory: String?

    var primaryWorkingDirectory: String? {
        if let envWorktreeDirectory, !envWorktreeDirectory.isEmpty {
            return envWorktreeDirectory
        }
        return panes.first(where: { !$0.currentPath.isEmpty })?.currentPath
    }
}

struct TmuxClassificationResult: Sendable {
    let workstreamSessions: [UUID: InspectedTmuxSession]
    let orphanSessions: [InspectedTmuxSession]
    let allSessions: [InspectedTmuxSession]
}

enum TmuxInspector {
    static let defaultTimeoutSeconds: TimeInterval = 3.0
    static let maximumOutputBytes = 1024 * 1024

    static func inspectAllSessions(
        tmuxPath: String?,
        socket: String = AppConstants.appID,
        timeoutSeconds: TimeInterval = defaultTimeoutSeconds
    ) -> [InspectedTmuxSession] {
        guard let tmuxPath, FileManager.default.isExecutableFile(atPath: tmuxPath) else {
            return []
        }

        guard let sessionsRaw = runTmux(
            tmuxPath: tmuxPath,
            args: ["-L", socket, "list-sessions", "-F", "#{session_id}\t#{session_name}\t#{session_created}\t#{session_activity}\t#{session_attached}"],
            timeout: timeoutSeconds
        ) else {
            return []
        }

        let panesBySession = inspectAllPanes(tmuxPath: tmuxPath, socket: socket, timeout: timeoutSeconds)

        var sessions: [InspectedTmuxSession] = []
        for line in sessionsRaw.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let fields = trimmed.components(separatedBy: "\t")
            guard fields.count >= 5 else { continue }

            let rawID = fields[0]
            let name = fields[1]
            let createdEpoch = TimeInterval(fields[2])
            let activityEpoch = TimeInterval(fields[3])
            let attached = Int(fields[4]) ?? 0
            let createdAt = createdEpoch.map { Date(timeIntervalSince1970: $0) }
            let lastActivityAt = activityEpoch.map { Date(timeIntervalSince1970: $0) }
            let createdTag = createdEpoch.map { String(Int64($0)) } ?? "0"

            // Stable instance-bound session identifier: changes if a session with the same name is recreated.
            let stableSessionID = "\(socket):\(rawID):\(createdTag):\(name)"

            let parsed = parseSessionName(name, socketPrefix: socket)
            let env = readDockyardEnvironment(tmuxPath: tmuxPath, socket: socket, sessionName: name, timeout: timeoutSeconds)

            sessions.append(InspectedTmuxSession(
                sessionId: stableSessionID,
                rawTmuxSessionID: rawID,
                sessionName: name,
                socket: socket,
                format: parsed.format,
                role: parsed.role,
                parsedWorkstreamUUID: parsed.workstreamUUID,
                parsedProjectSlug: parsed.projectSlug,
                parsedWorkstreamSlug: parsed.workstreamSlug,
                createdAt: createdAt,
                lastActivityAt: lastActivityAt,
                attachedClients: attached,
                panes: panesBySession[name] ?? [],
                envWorkstreamID: env.workstreamID,
                envProjectName: env.projectName,
                envProjectDirectory: env.projectDirectory,
                envWorktreeDirectory: env.worktreeDirectory
            ))
        }

        return sessions.sorted { $0.sessionName < $1.sessionName }
    }

    static func classify(
        sessions: [InspectedTmuxSession],
        projects: [Project]
    ) -> TmuxClassificationResult {
        var byWorkstreamID: [UUID: (project: Project, workstream: Workstream)] = [:]
        for project in projects {
            for ws in project.workstreams {
                byWorkstreamID[ws.id] = (project, ws)
            }
        }

        var matched: [UUID: InspectedTmuxSession] = [:]
        var orphans: [InspectedTmuxSession] = []

        for session in sessions {
            if let wsID = strictWorkstreamMatch(for: session, projects: projects, byWorkstreamID: byWorkstreamID) {
                // Keep first exact UUID/env match if multiple exist
                if matched[wsID] == nil {
                    matched[wsID] = session
                } else {
                    orphans.append(session)
                }
            } else {
                orphans.append(session)
            }
        }

        return TmuxClassificationResult(
            workstreamSessions: matched,
            orphanSessions: orphans,
            allSessions: sessions
        )
    }

    /// Strict ownership matching for an orphan session against known projects.
    /// Rejects partial name matches and ambiguous ownership across projects.
    static func resolveOrphanOwnership(
        session: InspectedTmuxSession,
        projects: [Project],
        worktreePathsByProject: [UUID: Set<String>] = [:]
    ) -> (confidence: CLISessionOwnershipConfidence, project: Project?) {
        // 1. Exact DY_PROJECT_DIR match
        if let envProjectDir = session.envProjectDirectory, !envProjectDir.isEmpty {
            let canonicalEnv = canonicalPath(envProjectDir)
            let matches = projects.filter { canonicalPath($0.directory) == canonicalEnv }
            if matches.count == 1 {
                return (.verified, matches[0])
            }
            if matches.count > 1 {
                return (.unknown, nil)
            }
        }

        // 2. Canonical working directory inside a project's registered git worktrees or project directory
        let candidateDirs = ([session.envWorktreeDirectory].compactMap { $0 } + session.panes.map(\.currentPath))
            .filter { !$0.isEmpty }
            .map(canonicalPath)

        if !candidateDirs.isEmpty {
            var matchedProjects: [Project] = []
            for project in projects {
                let projectRoot = canonicalPath(project.directory)
                let knownWorktrees = worktreePathsByProject[project.id] ?? []
                let matchesProject = candidateDirs.contains { dir in
                    if dir == projectRoot || dir.hasPrefix(projectRoot + "/") {
                        return true
                    }
                    return knownWorktrees.contains { wt in
                        dir == wt || dir.hasPrefix(wt + "/")
                    }
                }
                if matchesProject {
                    matchedProjects.append(project)
                }
            }
            if matchedProjects.count == 1 {
                return (.verified, matchedProjects[0])
            }
            if matchedProjects.count > 1 {
                return (.unknown, nil)
            }
        }

        // 3. Never trust a bare legacy project slug alone if directory/env cannot corroborate it.
        return (.unknown, nil)
    }

    static func parseSessionName(
        _ name: String,
        socketPrefix: String = AppConstants.appID
    ) -> (format: String, role: String, workstreamUUID: UUID?, projectSlug: String?, workstreamSlug: String?) {
        let parts = name.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 3 else {
            return ("other", "unknown", nil, nil, nil)
        }
        // Accept current socket prefix or standard "dockyard"/"dockyard-debug" prefix
        let prefix = parts[0]
        let knownPrefix = (prefix == socketPrefix || prefix == "dockyard" || prefix == "dockyard-debug")
        guard knownPrefix else {
            return ("other", "unknown", nil, nil, nil)
        }

        // Format: <appID>/<uuid>/codex or <appID>/<uuid>/agy
        if parts.count == 3, let uuid = UUID(uuidString: parts[1]) {
            let role = parts[2]
            if role == "codex" {
                return ("uuid_codex", "codex", uuid, nil, nil)
            }
            if role == "agy" {
                return ("uuid_agy", "agy", uuid, nil, nil)
            }
            return ("uuid_other", role, uuid, nil, nil)
        }

        // Legacy format: <appID>/<project>/<workstream>/agent
        if parts.count == 4, parts[3] == "agent" {
            return ("legacy_agent", "agent", nil, parts[1], parts[2])
        }

        return ("other", parts.last ?? "unknown", nil, nil, nil)
    }

    private static func strictWorkstreamMatch(
        for session: InspectedTmuxSession,
        projects: [Project],
        byWorkstreamID: [UUID: (project: Project, workstream: Workstream)]
    ) -> UUID? {
        // 1. Exact UUID from session name (codex/agy format)
        if let uuid = session.parsedWorkstreamUUID, let pair = byWorkstreamID[uuid] {
            if isConsistentWithDirectory(session: session, project: pair.project, workstream: pair.workstream) {
                return uuid
            }
        }

        // 2. Exact DY_WORKSTREAM_ID from tmux session environment
        if let envUUID = session.envWorkstreamID, let pair = byWorkstreamID[envUUID] {
            if isConsistentWithDirectory(session: session, project: pair.project, workstream: pair.workstream) {
                return envUUID
            }
        }

        // 3. Legacy format <prefix>/<sanitizedProject>/<sanitizedWorkstream>/agent
        if session.format == "legacy_agent",
           let projSlug = session.parsedProjectSlug,
           let wsSlug = session.parsedWorkstreamSlug
        {
            var candidates: [(project: Project, workstream: Workstream)] = []
            for project in projects where TmuxSession.sanitize(project.name) == projSlug {
                for ws in project.workstreams where TmuxSession.sanitize(ws.name) == wsSlug {
                    candidates.append((project, ws))
                }
            }
            if candidates.count == 1 {
                let candidate = candidates[0]
                if isConsistentWithDirectory(session: session, project: candidate.project, workstream: candidate.workstream) {
                    return candidate.workstream.id
                }
            } else if candidates.count > 1 {
                // Disambiguate strictly by canonical working directory
                let dirMatches = candidates.filter {
                    matchesWorkingDirectoryExactly(session: session, project: $0.project, workstream: $0.workstream)
                }
                if dirMatches.count == 1 {
                    return dirMatches[0].workstream.id
                }
            }
        }

        return nil
    }

    private static func isConsistentWithDirectory(
        session: InspectedTmuxSession,
        project: Project,
        workstream: Workstream
    ) -> Bool {
        if let envProjDir = session.envProjectDirectory, !envProjDir.isEmpty {
            if canonicalPath(envProjDir) != canonicalPath(project.directory) {
                return false
            }
        }
        if let envWT = session.envWorktreeDirectory, !envWT.isEmpty {
            let expected = canonicalPath(workstream.workingDirectory(projectDirectory: project.directory))
            if canonicalPath(envWT) != expected {
                return false
            }
        }
        return true
    }

    private static func matchesWorkingDirectoryExactly(
        session: InspectedTmuxSession,
        project: Project,
        workstream: Workstream
    ) -> Bool {
        let expected = canonicalPath(workstream.workingDirectory(projectDirectory: project.directory))
        if let dir = session.primaryWorkingDirectory, !dir.isEmpty {
            return canonicalPath(dir) == expected
        }
        return false
    }

    static func canonicalPath(_ path: String) -> String {
        var normalized = URL(fileURLWithPath: path)
            .standardizedFileURL
            .resolvingSymlinksInPath()
            .path
        while normalized.count > 1, normalized.hasSuffix("/") {
            normalized.removeLast()
        }
        return normalized
    }

    private static func inspectAllPanes(
        tmuxPath: String,
        socket: String,
        timeout: TimeInterval
    ) -> [String: [CLITmuxPaneSummary]] {
        guard let output = runTmux(
            tmuxPath: tmuxPath,
            args: ["-L", socket, "list-panes", "-a", "-F", "#{session_name}\t#{window_index}\t#{pane_index}\t#{pane_pid}\t#{pane_current_command}\t#{pane_current_path}\t#{pane_dead}"],
            timeout: timeout
        ) else {
            return [:]
        }

        var map: [String: [CLITmuxPaneSummary]] = [:]
        for line in output.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let fields = trimmed.components(separatedBy: "\t")
            guard fields.count >= 7 else { continue }
            let sessionName = fields[0]
            let windowIdx = Int(fields[1]) ?? 0
            let paneIdx = Int(fields[2]) ?? 0
            let panePID = Int32(fields[3]) ?? 0
            let command = fields[4]
            let path = fields[5]
            let isDead = (fields[6] == "1")
            map[sessionName, default: []].append(CLITmuxPaneSummary(
                windowIndex: windowIdx,
                paneIndex: paneIdx,
                panePid: panePID,
                currentCommand: command,
                currentPath: path,
                isDead: isDead
            ))
        }
        return map
    }

    private struct DockyardTmuxEnv {
        var workstreamID: UUID?
        var projectName: String?
        var projectDirectory: String?
        var worktreeDirectory: String?
    }

    /// Reads ONLY Dockyard's own DY_* identity variables; never exposes arbitrary environment variables.
    private static func readDockyardEnvironment(
        tmuxPath: String,
        socket: String,
        sessionName: String,
        timeout: TimeInterval
    ) -> DockyardTmuxEnv {
        guard let output = runTmux(
            tmuxPath: tmuxPath,
            args: ["-L", socket, "show-environment", "-t", "=\(sessionName)"],
            timeout: timeout
        ) else {
            return DockyardTmuxEnv()
        }

        var env = DockyardTmuxEnv()
        for line in output.components(separatedBy: .newlines) {
            guard !line.isEmpty, !line.hasPrefix("-"),
                  let eqIdx = line.firstIndex(of: "=")
            else { continue }
            let key = String(line[..<eqIdx])
            let value = String(line[line.index(after: eqIdx)...])
            switch key {
            case "DY_WORKSTREAM_ID":
                env.workstreamID = UUID(uuidString: value)
            case "DY_PROJECT":
                env.projectName = value
            case "DY_PROJECT_DIR":
                env.projectDirectory = value
            case "DY_WORKTREE_DIR":
                env.worktreeDirectory = value
            default:
                break
            }
        }
        return env
    }

    @discardableResult
    static func killExactSession(
        tmuxPath: String,
        socket: String,
        sessionName: String,
        timeout: TimeInterval = defaultTimeoutSeconds
    ) -> Bool {
        runTmuxStatus(
            tmuxPath: tmuxPath,
            args: ["-L", socket, "kill-session", "-t", "=\(sessionName)"],
            timeout: timeout
        ) == 0
    }

    static func capturePaneText(
        tmuxPath: String,
        socket: String,
        sessionName: String,
        lines: Int = 80,
        timeout: TimeInterval = defaultTimeoutSeconds
    ) -> String? {
        runTmux(
            tmuxPath: tmuxPath,
            args: ["-L", socket, "capture-pane", "-p", "-t", "=\(sessionName):", "-S", "-\(max(10, lines))"],
            timeout: timeout
        )
    }

    /// Safely delivers text (including multiline UTF-8 with accents and special characters)
    /// via tmux load-buffer + paste-buffer (bracketed paste) + Enter, never interpolating into a shell.
    @discardableResult
    static func deliverText(
        tmuxPath: String,
        socket: String,
        sessionName: String,
        text: String,
        pressEnter: Bool = true,
        timeout: TimeInterval = defaultTimeoutSeconds
    ) -> Bool {
        let bufferName = "dy-msg-\(UUID().uuidString.prefix(8).lowercased())"
        let paneTarget = "=\(sessionName):"
        if !text.isEmpty {
            let loaded = runTmuxWithStdin(
                tmuxPath: tmuxPath,
                args: ["-L", socket, "load-buffer", "-b", bufferName, "-"],
                stdinData: Data(text.utf8),
                timeout: timeout
            )
            guard loaded == 0 else { return false }

            let pasted = runTmuxStatus(
                tmuxPath: tmuxPath,
                args: ["-L", socket, "paste-buffer", "-d", "-p", "-b", bufferName, "-t", paneTarget],
                timeout: timeout
            )
            guard pasted == 0 else {
                _ = runTmuxStatus(tmuxPath: tmuxPath, args: ["-L", socket, "delete-buffer", "-b", bufferName], timeout: 1.0)
                return false
            }
        }
        if pressEnter {
            let entered = runTmuxStatus(
                tmuxPath: tmuxPath,
                args: ["-L", socket, "send-keys", "-t", paneTarget, "Enter"],
                timeout: timeout
            )
            return entered == 0
        }
        return true
    }

    static func runTmux(
        tmuxPath: String,
        args: [String],
        timeout: TimeInterval = defaultTimeoutSeconds
    ) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tmuxPath)
        // Without UTF-8 output, tmux replaces tab delimiters and non-ASCII text with underscores.
        process.arguments = ["-u"] + args
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        let exitSem = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exitSem.signal() }

        do {
            try process.run()
        } catch {
            return nil
        }

        let collector = BoundedPipeReader(handle: pipe.fileHandleForReading, maxBytes: maximumOutputBytes)
        collector.start()

        if exitSem.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            _ = exitSem.wait(timeout: .now() + 0.25)
            if process.isRunning {
                Darwin.kill(process.processIdentifier, SIGKILL)
            }
            return nil
        }

        let data = collector.waitAndCollect(timeout: 0.5)
        guard process.terminationStatus == 0 else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func runTmuxStatus(
        tmuxPath: String,
        args: [String],
        timeout: TimeInterval
    ) -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tmuxPath)
        process.arguments = args
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice

        let exitSem = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exitSem.signal() }

        do {
            try process.run()
        } catch {
            return -1
        }

        if exitSem.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            _ = exitSem.wait(timeout: .now() + 0.25)
            if process.isRunning { Darwin.kill(process.processIdentifier, SIGKILL) }
            return -1
        }
        return process.terminationStatus
    }

    private static func runTmuxWithStdin(
        tmuxPath: String,
        args: [String],
        stdinData: Data,
        timeout: TimeInterval
    ) -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tmuxPath)
        process.arguments = args
        let inPipe = Pipe()
        process.standardInput = inPipe
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice

        let exitSem = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exitSem.signal() }

        do {
            try process.run()
        } catch {
            return -1
        }

        try? inPipe.fileHandleForWriting.write(contentsOf: stdinData)
        try? inPipe.fileHandleForWriting.close()

        if exitSem.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            _ = exitSem.wait(timeout: .now() + 0.25)
            if process.isRunning { Darwin.kill(process.processIdentifier, SIGKILL) }
            return -1
        }
        return process.terminationStatus
    }

    private final class BoundedPipeReader: @unchecked Sendable {
        private let handle: FileHandle
        private let maxBytes: Int
        private let lock = NSLock()
        private let done = DispatchSemaphore(value: 0)
        private var buffer = Data()

        init(handle: FileHandle, maxBytes: Int) {
            self.handle = handle
            self.maxBytes = maxBytes
        }

        func start() {
            DispatchQueue.global(qos: .utility).async { [self] in
                defer { done.signal() }
                while let chunk = try? handle.read(upToCount: 16 * 1024), !chunk.isEmpty {
                    lock.lock()
                    if buffer.count < maxBytes {
                        buffer.append(chunk.prefix(maxBytes - buffer.count))
                    }
                    lock.unlock()
                }
            }
        }

        func waitAndCollect(timeout: TimeInterval) -> Data {
            _ = done.wait(timeout: .now() + timeout)
            return lock.withLock { buffer }
        }
    }
}
