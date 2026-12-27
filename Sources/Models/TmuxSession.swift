// ABOUTME: Tmux session naming and command wrapping for persistent sessions.
// ABOUTME: Sessions survive app restarts but not system restarts.

import Darwin
import Foundation

enum TmuxSession {
    static let maximumConfigBytes = 64 * 1024
    private static let privateDirectoryPermissions = 0o700
    private static let privateFilePermissions = 0o600

    /// Path to the tmux stderr log file in the cache directory.
    static var stderrLogPath: String {
        stderrLogURL(in: AppConstants.cacheDirectory).path
    }

    /// Build a deterministic session name from project, workstream, and role.
    static func sessionName(project: String, workstream: String, role: String) -> String {
        "\(AppConstants.appID)/\(sanitize(project))/\(sanitize(workstream))/\(role)"
    }

    static func codexSessionName(workstreamID: UUID) -> String {
        "\(AppConstants.appID)/\(workstreamID.uuidString.lowercased())/codex"
    }

    static func agySessionName(workstreamID: UUID) -> String {
        "\(AppConstants.appID)/\(workstreamID.uuidString.lowercased())/agy"
    }

    static func agentSessionName(cli: CodingCLI, workstreamID: UUID, project: String, workstream: String) -> String {
        switch cli {
        case .codex: codexSessionName(workstreamID: workstreamID)
        case .agy: agySessionName(workstreamID: workstreamID)
        case .claude, .opencode, .pi: sessionName(project: project, workstream: workstream, role: "agent")
        }
    }

    /// Config strips all UI chrome (status bar, prefix key, keybindings) so tmux is
    /// invisible inside Dockyard, which manages the terminal directly.
    /// Sessions are still accessible from external terminals via:
    ///   tmux -L dockyard list-sessions
    ///   tmux -L dockyard attach-session -t <name>
    static var configContents: String {
        configContents(remainOnExit: true)
    }

    private static func configContents(remainOnExit: Bool) -> String {
        """
        # Managed by \(AppConstants.appID). Do not edit.
        # Makes tmux act as a transparent session persistence wrapper.
        set -g status off
        set -g prefix None
        unbind-key -q -a
        set -g mouse on
        set -g mode-keys emacs
        set -s set-clipboard on
        set -s copy-command "pbcopy"
        set -g history-limit 50000
        set -g escape-time 0
        set -g allow-passthrough on
        set -g extended-keys on
        set -g default-terminal "xterm-256color"
        set -s -u terminal-features
        set -s terminal-features[0] "xterm*:clipboard:ccolour:cstyle:focus:title"
        set -s terminal-features[1] "screen*:title"
        set -s terminal-features[2] "rxvt*:ignorefkeys"
        set -s terminal-features[3] "*:extkeys"
        set -s -u terminal-overrides
        set -s terminal-overrides[0] "linux*:AX@"
        set -g alternate-screen on
        set -g aggressive-resize on
        set -g window-size latest
        set -g remain-on-exit \(remainOnExit ? "on" : "off")
        set -g remain-on-exit-format ""
        # Scroll tmux's history buffer at 1 line per Ghostty scroll event,
        # without trapping empty panes in copy-mode.
        bind-key -T root WheelUpPane if-shell -F "#{||:#{alternate_on},#{pane_in_mode},#{mouse_any_flag}}" { send-keys -M } { if-shell -F "#{>:#{history_size},0}" { copy-mode -e ; send-keys -X -N 1 scroll-up } }
        bind-key -T copy-mode WheelUpPane select-pane \\; send-keys -X -N 1 scroll-up
        bind-key -T copy-mode WheelDownPane select-pane \\; send-keys -X -N 1 scroll-down
        bind-key -T copy-mode-vi WheelUpPane select-pane \\; send-keys -X -N 1 scroll-up
        bind-key -T copy-mode-vi WheelDownPane select-pane \\; send-keys -X -N 1 scroll-down
        # Keep tmux invisible by suppressing its right-click context menu unless
        # the inner application requested mouse events.
        bind-key -T root MouseDown3Pane if-shell -F "#{mouse_any_flag}" { send-keys -M }
        unbind-key -q -T root M-MouseDown3Pane
        """
    }

    /// Path to the minimal tmux config that makes tmux invisible.
    static func configPath(in cacheDirectory: URL = AppConstants.cacheDirectory, remainOnExit: Bool = true) -> String {
        let url = cacheDirectory.appendingPathComponent(remainOnExit ? "tmux.conf" : "terminal-tmux.conf")
        let contents = configContents(remainOnExit: remainOnExit)
        // Write config if missing or outdated
        let fm = FileManager.default
        try? fm.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        if readCachedConfig(at: url) == contents {
            return url.path
        }
        try? contents.write(to: url, atomically: true, encoding: .utf8)
        return url.path
    }

    static func isNumericID(_ value: String, prefix: Character) -> Bool {
        value.first == prefix && value.count > 1 && value.dropFirst().allSatisfy { $0.isASCII && $0.isNumber }
    }

    /// Validate the observed pane again on the server. An attach must never create a new job.
    static func attachCommand(tmuxPath: String, socket: String, sessionID: String, paneID: String, panePID: Int32) -> String {
        let samePane = "#{&&:#{==:#{pane_pid},\(panePID)},#{==:#{session_id},\(sessionID)}}"
        let alive = "#{&&:#{==:#{pane_dead},0},\(samePane)}"
        let attach = "attach-session -E -t \(CommandBuilder.shellQuote(sessionID))"
        let args = [tmuxPath, "-u", "-L", socket, "if-shell", "-F", "-t", paneID, alive, attach]
        return args.map(CommandBuilder.shellQuote).joined(separator: " ")
    }

    static func readCachedConfig(
        at url: URL,
        afterMetadataRead: () -> Void = {}
    ) -> String? {
        let descriptor = open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard descriptor >= 0 else { return nil }
        defer { close(descriptor) }

        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0,
              (metadata.st_mode & S_IFMT) == S_IFREG,
              metadata.st_size >= 0,
              metadata.st_size <= off_t(maximumConfigBytes)
        else {
            return nil
        }

        afterMetadataRead()

        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: false)
        var data = Data()
        data.reserveCapacity(Int(metadata.st_size))

        do {
            while data.count <= maximumConfigBytes {
                let remaining = maximumConfigBytes + 1 - data.count
                let chunkSize = min(64 * 1024, remaining)
                guard chunkSize > 0 else { break }
                guard let chunk = try handle.read(upToCount: chunkSize), !chunk.isEmpty else { break }
                data.append(chunk)
            }
        } catch {
            return nil
        }

        guard data.count <= maximumConfigBytes else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Wrap a command to run inside a tmux session.
    /// Uses `new-session -A` which creates if missing, attaches if existing.
    /// Tmux is configured to be invisible: no status bar, no prefix key,
    /// mouse passthrough for scrolling.
    /// Dedicated socket name so we don't interfere with the user's tmux.
    private static let socketName = AppConstants.appID

    static func wrapCommand(
        tmuxPath: String,
        sessionName: String,
        command: String?,
        environmentVars: [String: String] = [:],
        respawnOnExit: Bool = false,
        shell: String = CommandBuilder.userShell,
        cacheDirectory: URL = AppConstants.cacheDirectory
    ) -> String {
        try? prepareDiagnosticState(in: cacheDirectory)

        let socket = shellEscape(socketName)
        let configPath = configPath(in: cacheDirectory)
        let conf = shellEscape(configPath)
        let escaped = shellEscape(sessionName)

        let envFlags = environmentVars.map { "-e \"\($0.key)=\(doubleQuoteEscape($0.value))\"" }.joined(separator: " ")

        // Build the tmux new-session command
        var tmuxCmd = "\(tmuxPath) -L \(socket) -f \(conf) new-session -A -s \(escaped)"
        if !envFlags.isEmpty {
            tmuxCmd += " \(envFlags)"
        }
        if let command {
            // Command is already shell-quoted by the caller (runScriptCommand/scriptCommand)
            tmuxCmd += " \(command)"
        }
        if respawnOnExit {
            tmuxCmd += " \\; set-hook pane-died 'respawn-pane'"
        }

        // Use login shell for proper PATH, with inner sh for POSIX syntax.
        // Both the sh -c argument and the outer login shell argument use
        // Fish-aware quoting when Fish is the shell.
        let setup = serverSetupCommand(
            tmuxPath: tmuxPath,
            configPath: configPath,
            stderrLogPath: stderrLogURL(in: cacheDirectory).path
        )
        let innerCmd = "\(setup); exec \(tmuxCmd)"
        let shArgQuote = CommandBuilder.isFish(shell)
            ? CommandBuilder.shellQuote(innerCmd, forShell: shell)
            : shellEscape(innerCmd)
        let shCmd = "exec sh -c \(shArgQuote)"
        return "\(shell) -lic \(CommandBuilder.shellQuote(shCmd, forShell: shell))"
    }

    /// Kill a tmux session by name.
    static func killSession(tmuxPath: String, sessionName: String, socket: String = AppConstants.appID) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tmuxPath)
        process.arguments = ["-L", socket, "kill-session", "-t", "=\(sessionName)"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            // A missing tmux executable cannot own a running session.
        }
    }

    /// Check if a session exists on the tmux socket.
    static func sessionExists(tmuxPath: String, sessionName: String, socket: String = socketName) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tmuxPath)
        process.arguments = ["-L", socket, "has-session", "-t", sessionName]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }

    /// Ensure a tmux session exists on the tmux socket, creating a detached session if it doesn't.
    static func ensureSession(tmuxPath: String, sessionName: String, workingDirectory: String? = nil, socket: String = socketName) {
        if sessionExists(tmuxPath: tmuxPath, sessionName: sessionName, socket: socket) {
            return
        }
        let conf = configPath()
        var args = ["-L", socket]
        if FileManager.default.fileExists(atPath: conf) {
            args += ["-f", conf]
        }
        args += ["new-session", "-d", "-s", sessionName]
        if let workingDirectory {
            args += ["-c", workingDirectory]
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tmuxPath)
        process.arguments = args
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
        } catch {}
    }

    /// List active session names on the tmux socket.
    static func listSessions(tmuxPath: String, socket: String = socketName) -> [String] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tmuxPath)
        process.arguments = ["-L", socket, "list-sessions", "-F", "#{session_name}"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0,
                  let output = String(data: data, encoding: .utf8)
            else {
                return []
            }
            return output.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
        } catch {
            return []
        }
    }

    /// Kill the agent tmux session for a workstream.
    static func killWorkstreamSessions(tmuxPath: String, project: String, workstream: String, workstreamID: UUID? = nil) {
        if let workstreamID {
            killSession(tmuxPath: tmuxPath, sessionName: codexSessionName(workstreamID: workstreamID))
            killSession(tmuxPath: tmuxPath, sessionName: agySessionName(workstreamID: workstreamID))
        }
        let agentSession = sessionName(project: project, workstream: workstream, role: "agent")
        killSession(tmuxPath: tmuxPath, sessionName: agentSession)
    }

    /// Capture the visible lines and scrollback buffer of a tmux pane, preserving ANSI escapes.
    static func capturePane(tmuxPath: String, sessionName: String, lines: Int = 120, joinWrappedLines: Bool = false, socket: String = socketName) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tmuxPath)
        // Only tmux knows which line breaks came from the desktop pane's width.
        let flags = joinWrappedLines ? ["-e", "-p", "-J"] : ["-e", "-p"]
        process.arguments = ["-L", socket, "capture-pane"] + flags + ["-t", sessionName, "-S", "-\(max(10, lines))"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return nil }
            return String(data: data, encoding: .utf8)
        } catch {
            return nil
        }
    }

    /// Send keys or text to a tmux session pane. Returns true only when tmux exits with status 0.
    @discardableResult
    static func sendKeys(tmuxPath: String, sessionName: String, text: String, pressEnter: Bool = true, socket: String = socketName) -> Bool {
        if !text.isEmpty {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: tmuxPath)
            // A mobile reply can start with a dash, for example a Markdown list.
            process.arguments = ["-L", socket, "send-keys", "-t", sessionName, "-l", "--", text]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            do {
                try process.run()
                process.waitUntilExit()
                guard process.terminationStatus == 0 else { return false }
            } catch {
                return false
            }
        }
        if pressEnter {
            let enterProcess = Process()
            enterProcess.executableURL = URL(fileURLWithPath: tmuxPath)
            enterProcess.arguments = ["-L", socket, "send-keys", "-t", sessionName, "Enter"]
            enterProcess.standardOutput = FileHandle.nullDevice
            enterProcess.standardError = FileHandle.nullDevice
            do {
                try enterProcess.run()
                enterProcess.waitUntilExit()
                guard enterProcess.terminationStatus == 0 else { return false }
            } catch {
                return false
            }
        }
        return true
    }

    /// Send a control interrupt (Ctrl+C) to a tmux session pane. Returns true only when tmux exits with status 0.
    @discardableResult
    static func sendInterrupt(tmuxPath: String, sessionName: String, socket: String = socketName) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tmuxPath)
        process.arguments = ["-L", socket, "send-keys", "-t", sessionName, "C-c"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }

    static func sanitize(_ name: String) -> String {
        name.replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: ".", with: "-")
            .replacingOccurrences(of: " ", with: "-")
    }

    private static func shellEscape(_ str: String) -> String {
        "'\(str.replacingOccurrences(of: "'", with: "'\\''"))'"
    }

    /// Escape a string for safe embedding inside double quotes in a shell command.
    private static func doubleQuoteEscape(_ str: String) -> String {
        str.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "$", with: "\\$")
            .replacingOccurrences(of: "`", with: "\\`")
    }

    static func prepareDiagnosticState(
        in cacheDirectory: URL,
        fileManager: FileManager = .default
    ) throws {
        try fileManager.createDirectory(
            at: cacheDirectory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: privateDirectoryPermissions]
        )
        try fileManager.setAttributes(
            [.posixPermissions: privateDirectoryPermissions],
            ofItemAtPath: cacheDirectory.path
        )

        let logURL = stderrLogURL(in: cacheDirectory)
        if !fileManager.fileExists(atPath: logURL.path) {
            _ = fileManager.createFile(
                atPath: logURL.path,
                contents: nil,
                attributes: [.posixPermissions: privateFilePermissions]
            )
        }
        try fileManager.setAttributes(
            [.posixPermissions: privateFilePermissions],
            ofItemAtPath: logURL.path
        )
    }

    private static func stderrLogURL(in cacheDirectory: URL) -> URL {
        cacheDirectory.appendingPathComponent("tmux-stderr.log")
    }

    private static func serverSetupCommand(
        tmuxPath: String,
        configPath: String,
        stderrLogPath: String
    ) -> String {
        let socket = shellEscape(socketName)
        let conf = shellEscape(configPath)
        let logFile = shellEscape(stderrLogPath)
        let startServer = "\(tmuxPath) -L \(socket) -f \(conf) start-server 2>>\(logFile) || true"
        let sourceFile = "\(tmuxPath) -L \(socket) source-file \(conf) 2>>\(logFile)"
        return "\(startServer); \(sourceFile)"
    }
}
