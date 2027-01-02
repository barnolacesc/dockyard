// ABOUTME: `dy-cli` executable bundled inside Dockyard.app/Contents/Helpers/dy-cli.
// ABOUTME: Parses CLI commands, communicates with Dockyard over its private Unix socket, and renders JSON/JSONL/text.

import Darwin
import Foundation

// MARK: - Signal handling for clean Ctrl+C watch exit

private nonisolated(unsafe) var gStopRequested: sig_atomic_t = 0

private func handleTerminationSignal(_: Int32) {
    gStopRequested = 1
}

private func isStopRequested() -> Bool {
    gStopRequested != 0
}

// MARK: - Output Helpers

private func writeStdout(_ text: String) {
    FileHandle.standardOutput.write(Data(text.utf8))
}

private func writeStderr(_ text: String) {
    FileHandle.standardError.write(Data(text.utf8))
}

private func emitJSON<T: Codable & Sendable>(_ envelope: CLIEnvelope<T>, exitCode: CLIExitCode) -> Never {
    let encoder = CLIJSONCoding.makeEncoder(prettyPrinted: false)
    if let data = try? encoder.encode(envelope),
       let text = String(data: data, encoding: .utf8)
    {
        writeStdout(text + "\n")
    } else {
        writeStdout("{\"schemaVersion\":1,\"ok\":false,\"data\":null,\"warnings\":[],\"error\":{\"code\":\"internal_error\",\"message\":\"Failed to encode JSON output\",\"retryable\":false}}\n")
    }
    exit(exitCode.rawValue)
}

private func emitError(_ error: CLIErrorPayload, json: Bool, warnings: [CLIWarning] = []) -> Never {
    if json {
        emitJSON(CLIEnvelope<CLIEmptyData>(ok: false, data: nil, warnings: warnings, error: error), exitCode: error.code.exitCode)
    } else {
        writeStderr("Error [\(error.code.rawValue)]: \(error.message)\n")
        if let reasons = error.reasons, !reasons.isEmpty {
            writeStderr("Reasons: \(reasons.joined(separator: ", "))\n")
        }
        if let candidates = error.candidates, !candidates.isEmpty {
            writeStderr("Candidates:\n")
            for c in candidates {
                let proj = c.projectName.map { " [\($0)]" } ?? ""
                let dir = c.directory.map { " (\($0))" } ?? ""
                writeStderr("  - \(c.id)  \(c.name)\(proj)\(dir)\n")
            }
        }
        if let hint = error.hint, !hint.isEmpty {
            writeStderr("Hint: \(hint)\n")
        }
        exit(error.code.exitCode.rawValue)
    }
}

// MARK: - Caller Context

private func buildCallerContext() -> CLICallerContext {
    let env = ProcessInfo.processInfo.environment
    var tmuxSession: String?
    if let tmuxEnv = env["TMUX"], !tmuxEnv.isEmpty {
        // Resolve current session name only if attached to a tmux server
        let tmuxBin = findExecutable("tmux")
        if let tmuxBin {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: tmuxBin)
            p.arguments = ["display-message", "-p", "#S"]
            let pipe = Pipe()
            p.standardOutput = pipe
            p.standardError = FileHandle.nullDevice
            if (try? p.run()) != nil {
                p.waitUntilExit()
                if p.terminationStatus == 0,
                   let data = try? pipe.fileHandleForReading.readToEnd(),
                   let str = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !str.isEmpty
                {
                    tmuxSession = str
                }
            }
        }
    }

    return CLICallerContext(
        clientVersion: "\(AppConstants.version) (\(AppCommit.hash))",
        protocolVersion: CLISchema.protocolVersion,
        pid: getpid(),
        workstreamId: env["DY_WORKSTREAM_ID"],
        projectDir: env["DY_PROJECT_DIR"],
        worktreeDir: env["DY_WORKTREE_DIR"],
        tmuxSession: tmuxSession,
        workingDirectory: FileManager.default.currentDirectoryPath
    )
}

private func findExecutable(_ name: String) -> String? {
    let envPath = ProcessInfo.processInfo.environment["PATH"] ?? ""
    for dir in envPath.split(separator: ":") {
        let candidate = URL(fileURLWithPath: String(dir)).appendingPathComponent(name).path
        if FileManager.default.isExecutableFile(atPath: candidate) {
            return candidate
        }
    }
    for fallback in ["/opt/homebrew/bin/\(name)", "/usr/local/bin/\(name)", "/usr/bin/\(name)"] {
        if FileManager.default.isExecutableFile(atPath: fallback) {
            return fallback
        }
    }
    return nil
}

// MARK: - Directory Opening (Legacy + Explicit `open` / `--`)

private func openDirectory(_ rawPath: String) -> Never {
    let expanded = NSString(string: rawPath).expandingTildeInPath
    let candidateURL: URL
    if expanded.hasPrefix("/") {
        candidateURL = URL(fileURLWithPath: expanded).standardizedFileURL
    } else {
        candidateURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent(expanded)
            .standardizedFileURL
    }

    var isDir: ObjCBool = false
    guard FileManager.default.fileExists(atPath: candidateURL.path, isDirectory: &isDir), isDir.boolValue else {
        writeStderr("Error: directory '\(rawPath)' not found\n")
        exit(CLIExitCode.invalidArguments.rawValue)
    }

    let resolvedPath = candidateURL.resolvingSymlinksInPath().path

    // Percent-encode path segments safely (spaces, accents, #, ?, %, &)
    var components = URLComponents()
    components.scheme = AppConstants.urlScheme
    components.host = ""
    components.path = resolvedPath
    guard let url = components.url else {
        writeStderr("Error: could not construct URL for '\(resolvedPath)'\n")
        exit(CLIExitCode.invalidArguments.rawValue)
    }

    if ProcessInfo.processInfo.environment["DY_DRY_OPEN"] == "1" {
        writeStdout(url.absoluteString + "\n")
        exit(0)
    }

    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    process.arguments = [url.absoluteString]
    do {
        try process.run()
        process.waitUntilExit()
        exit(process.terminationStatus)
    } catch {
        writeStderr("Error: failed to invoke open: \(error.localizedDescription)\n")
        exit(CLIExitCode.internalError.rawValue)
    }
}

// MARK: - Local Doctor Fallback (when Dockyard app is closed)

private func runLocalDoctor(json: Bool, socketPath: String, appError: String?) -> Never {
    let env = ProcessInfo.processInfo.environment
    let tmuxPath = env["DY_TMUX_PATH_OVERRIDE"] ?? findExecutable("tmux")
    let effectiveTmux = (tmuxPath?.isEmpty == false) ? tmuxPath : nil
    var tmuxVersion: String?
    if let effectiveTmux {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: effectiveTmux)
        p.arguments = ["-V"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        if (try? p.run()) != nil {
            p.waitUntilExit()
            if p.terminationStatus == 0, let d = try? pipe.fileHandleForReading.readToEnd() {
                tmuxVersion = String(data: d, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
    }

    let launcherPath = env["DY_LAUNCHER_PATH"] ?? "/usr/local/bin/dy"
    let inspection = CLILauncherTemplate.inspect(atPath: launcherPath, urlScheme: AppConstants.urlScheme)

    let macTornPath = env["DY_MAC_TORN_PATH"] ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin/mac-torn").path
    let macTorn: CLIMacTornStatus?
    if FileManager.default.isExecutableFile(atPath: macTornPath) {
        macTorn = CLIMacTornStatus(available: true, summary: "installed", queueDepth: nil, isHeld: nil, sampledAt: Date())
    } else {
        macTorn = nil
    }

    var actions = [
        "Open Dockyard to enable local management commands: open -a \"\(AppConstants.appName)\"",
    ]
    if effectiveTmux == nil {
        actions.append("Install tmux (brew install tmux) for persistent sessions and agent messaging.")
    }
    if inspection.status != .current {
        actions.append("Run 'dy --install' to install or migrate the unified launcher.")
    }

    let data = CLIDoctorData(
        clientVersion: "\(AppConstants.version) (\(AppCommit.hash))",
        appVersion: nil,
        appRunning: false,
        protocolVersion: CLISchema.protocolVersion,
        appProtocolVersion: nil,
        protocolCompatible: false,
        socketPath: socketPath,
        socketReachable: false,
        tmuxAvailable: effectiveTmux != nil,
        tmuxPath: effectiveTmux,
        tmuxVersion: tmuxVersion,
        tmuxSocket: AppConstants.appID,
        companionRunning: nil,
        controlMode: nil,
        permissions: CLIPermissionSummary(
            canRead: false,
            canControl: false,
            callerWorkstreamId: env["DY_WORKSTREAM_ID"],
            projectScope: "unavailable",
            denialReason: appError ?? "Dockyard app is not running."
        ),
        capabilities: [],
        launcherStatus: inspection.status.rawValue,
        launcherPath: launcherPath,
        macTorn: macTorn,
        actions: actions
    )

    if json {
        emitJSON(CLIEnvelope(ok: true, data: data, warnings: [
            CLIWarning(code: "app_unavailable", message: "Dockyard app is not running; showing local diagnostics only."),
        ]), exitCode: .ok)
    } else {
        printDoctorText(data)
        exit(0)
    }
}

// MARK: - RPC Execution

private func sendRPC(_ request: CLIRPCRequest, json: Bool, timeoutSeconds: TimeInterval = CLISchema.defaultRequestTimeoutSeconds) -> CLIRPCResponse {
    let socketPath = CLISocketPaths.defaultSocketPath()
    let client = CLIUnixSocketClient(socketPath: socketPath, timeoutSeconds: timeoutSeconds)
    do {
        return try client.send(request)
    } catch let error as CLITransportError {
        switch error {
        case .appUnavailable:
            emitError(CLIErrorPayload(
                code: .appUnavailable,
                message: "Dockyard is not running or its local control socket is unavailable.",
                hint: "Start Dockyard first: open -a \"\(AppConstants.appName)\"",
                retryable: true
            ), json: json)
        case let .permissionDenied(msg):
            emitError(CLIErrorPayload(
                code: .permissionDenied,
                message: msg,
                hint: "Verify Dockyard is running under your user account."
            ), json: json)
        case .timeout:
            emitError(CLIErrorPayload(
                code: .timeout,
                message: "Timed out waiting for Dockyard to respond.",
                hint: "Check Dockyard responsiveness or increase timeout.",
                retryable: true
            ), json: json)
        default:
            emitError(CLIErrorPayload(
                code: .internalError,
                message: "Local IPC transport error: \(error)",
                retryable: true
            ), json: json)
        }
    } catch {
        emitError(CLIErrorPayload(
            code: .internalError,
            message: "Unexpected error communicating with Dockyard: \(error.localizedDescription)"
        ), json: json)
    }
}

// MARK: - Formatting (Human Text)

private func formatBytes(_ bytes: UInt64) -> String {
    if bytes >= 1024 * 1024 * 1024 {
        return String(format: "%.1fG", Double(bytes) / (1024.0 * 1024.0 * 1024.0))
    }
    if bytes >= 1024 * 1024 {
        return String(format: "%.0fM", Double(bytes) / (1024.0 * 1024.0))
    }
    if bytes >= 1024 {
        return String(format: "%.0fK", Double(bytes) / 1024.0)
    }
    return "\(bytes)B"
}

private func formatDuration(_ seconds: Int?) -> String {
    guard let s = seconds else { return "-" }
    if s < 60 { return "\(s)s" }
    if s < 3600 { return "\(s / 60)m" }
    return "\(s / 3600)h\((s % 3600) / 60)m"
}

private func printDoctorText(_ d: CLIDoctorData) {
    writeStdout("Dockyard CLI Doctor\n")
    writeStdout("  clientVersion:      \(d.clientVersion)\n")
    writeStdout("  appRunning:         \(d.appRunning)\n")
    writeStdout("  appVersion:         \(d.appVersion ?? "-")\n")
    writeStdout("  protocolCompatible: \(d.protocolCompatible) (client v\(d.protocolVersion), app \(d.appProtocolVersion.map { "v\($0)" } ?? "-"))\n")
    writeStdout("  socket:             \(d.socketPath) (\(d.socketReachable ? "reachable" : "unreachable"))\n")
    writeStdout("  tmux:               \(d.tmuxAvailable ? (d.tmuxVersion ?? "available") : "missing") (socket: \(d.tmuxSocket))\n")
    if let comp = d.companionRunning {
        writeStdout("  mobileCompanion:    \(comp ? "running" : "off")\n")
    }
    writeStdout("  controlMode:        \(d.controlMode?.rawValue ?? "-") (read=\(d.permissions.canRead), control=\(d.permissions.canControl))\n")
    writeStdout("  launcher:           \(d.launcherStatus) (\(d.launcherPath))\n")
    if let mt = d.macTorn {
        writeStdout("  mac-torn:           \(mt.summary ?? (mt.available ? "available" : "unavailable"))\n")
    }
    if !d.actions.isEmpty {
        writeStdout("Actions:\n")
        for a in d.actions {
            writeStdout("  - \(a)\n")
        }
    }
}

private func printWorkstreamTable(_ data: CLIWorkstreamListData) {
    if data.workstreams.isEmpty {
        writeStdout("No workstreams found.\n")
    } else {
        writeStdout("ID                                    AGENT    STATE       AGE    CPU    RSS    PORTS   BRANCH                   PR        CLOSE     NEXT / TITLE\n")
        for ws in data.workstreams {
            let id = ws.identity.workstreamId
            let agent = ws.identity.provider.padding(toLength: 7, withPad: " ", startingAt: 0)
            let stateLabel = ws.activity.decayed ? "\(ws.activity.observedState)*" : ws.activity.observedState
            let state = stateLabel.padding(toLength: 10, withPad: " ", startingAt: 0)
            let age = formatDuration(ws.activity.ageSeconds).padding(toLength: 5, withPad: " ", startingAt: 0)
            let cpu = (ws.resources.cpuPercent.map { String(format: "%.1f%%", $0) } ?? "-").padding(toLength: 6, withPad: " ", startingAt: 0)
            let rss = formatBytes(ws.resources.rssBytes).padding(toLength: 6, withPad: " ", startingAt: 0)
            let ports = (ws.resources.listeningPorts.isEmpty ? "-" : ws.resources.listeningPorts.map(String.init).joined(separator: ",")).padding(toLength: 7, withPad: " ", startingAt: 0)
            let branch = (ws.identity.branch ?? "-").prefix(23).padding(toLength: 23, withPad: " ", startingAt: 0)
            let prStr: String
            if let pr = ws.pr {
                prStr = "#\(pr.number)(\(pr.checksSummary.prefix(4)))"
            } else {
                prStr = "-"
            }
            let prCol = prStr.padding(toLength: 9, withPad: " ", startingAt: 0)
            let closeCol = ws.closeEvaluation.decision.rawValue.padding(toLength: 8, withPad: " ", startingAt: 0)
            let next = ws.activity.nextStep ?? "-"
            writeStdout("\(id)  \(agent)  \(state)  \(age)  \(cpu)  \(rss)  \(ports)  \(branch)  \(prCol)  \(closeCol)  \(next) | \(ws.identity.uiTitle)\n")
        }
    }

    if !data.orphanSessions.isEmpty {
        writeStdout("\nOrphan tmux sessions (\(data.orphanSessions.count)):\n")
        for s in data.orphanSessions {
            let owner = s.projectName ?? "unknown"
            let reasons = s.closeEvaluation.reasons.isEmpty ? "-" : s.closeEvaluation.reasons.joined(separator: ",")
            writeStdout("  \(s.sessionId)  owner=\(owner)(\(s.ownershipConfidence.rawValue))  close=\(s.closeEvaluation.decision.rawValue)  reasons=\(reasons)\n")
        }
    }

    if !data.orphanWorktrees.isEmpty {
        writeStdout("\nUnregistered git worktrees on disk (\(data.orphanWorktrees.count), not tmux sessions):\n")
        for wt in data.orphanWorktrees {
            writeStdout("  \(wt.projectName)  branch=\(wt.branch ?? "-")  dirty=\(wt.isDirty)  path=\(wt.path)\n")
        }
    }
}

/// A helper executable does not always get its enclosing app's main bundle.
private func cliResources() -> Bundle {
    guard let helpers = Bundle.main.executableURL?.deletingLastPathComponent(), helpers.lastPathComponent == "Helpers" else {
        return .main
    }
    return Bundle(url: helpers.deletingLastPathComponent().deletingLastPathComponent()) ?? .main
}

private func printHelp() {
    let text = """
    Usage:
      dy [directory]                     Open a directory in Dockyard (default: current directory)
      dy open <directory>                Explicitly open a directory (avoids subcommand collisions)
      dy -- <directory>                  Explicitly open a directory
      dy --install [--target <path>]     Install/migrate the unified `dy` launcher
      dy --version                       Show CLI version
      dy --help                          Show this help

    Management commands:
      dy doctor [--json]
      dy agent-browser open --json       \(NSLocalizedString("Open or reuse this workstream’s Agent Browser in the background", bundle: cliResources(), comment: "Agent Browser CLI help"))
                                         \(NSLocalizedString("Requires Full Control. Retry if status is starting.", bundle: cliResources(), comment: "Agent Browser CLI help"))
                                         \(NSLocalizedString("Only created and reused return browserKey and tabId.", bundle: cliResources(), comment: "Agent Browser CLI help"))
      dy project list [--json]
      dy workstream list [--project <id|name|path>] [--include-orphans] [--sample-ms <ms>] [--json]
      dy workstream status <id|name|path> [--project <filter>] [--json]
      dy workstream close <ws-id> [--if-idle] [--keep-worktree] [--dry-run] [--expect-revision <rev>] [--allow-untracked <path>...] [--request-id <id>] [--json]
      dy workstream message <ws-id> [<text> | --stdin] [--request-id <id>] [--json]
      dy workstream pause <ws-id> [--after-current] [--reason <text>] [--request-id <id>] [--json]
      dy workstream resume <ws-id> [--request-id <id>] [--json]
      dy resources [--project <id|name|path>] [--sample-ms <ms>] [--json]
      dy sessions list [--project <id|name|path>] [--orphans] [--json]
      dy sessions close <session-id> [--if-idle] [--dry-run] [--expect-revision <rev>] [--allow-untracked <path>...] [--request-id <id>] [--json]
      dy watch [--project <id|name|path>] [--since-seq <n>] [--jsonl]
      dy operation status <operation-id> [--json]
    """
    writeStdout(text + "\n")
}

// MARK: - Argument Parsing Helpers

private struct ParsedFlags {
    var json = false
    var jsonl = false
    var includeOrphans = false
    var orphansOnly = false
    var ifIdle: Bool?
    var keepWorktree: Bool?
    var dryRun = false
    var stdinFlag = false
    var afterCurrent = false
    var project: String?
    var expectRevision: String?
    var allowUntracked: [String] = []
    var requestId: String?
    var reason: String?
    var targetPath: String?
    var sampleMs: Int?
    var sinceSeq: UInt64?
    var positionals: [String] = []
}

private func parseFlags(_ args: [String], jsonOnError: Bool) -> ParsedFlags {
    var flags = ParsedFlags()
    var i = 0
    while i < args.count {
        let arg = args[i]
        switch arg {
        case "--json":
            flags.json = true
        case "--jsonl":
            flags.jsonl = true
        case "--include-orphans":
            flags.includeOrphans = true
        case "--orphans":
            flags.orphansOnly = true
        case "--if-idle":
            flags.ifIdle = true
        case "--no-if-idle":
            flags.ifIdle = false
        case "--keep-worktree":
            flags.keepWorktree = true
        case "--no-keep-worktree", "--purge":
            flags.keepWorktree = false
        case "--dry-run":
            flags.dryRun = true
        case "--stdin":
            flags.stdinFlag = true
        case "--after-current":
            flags.afterCurrent = true
        case "--project":
            i += 1
            guard i < args.count else {
                emitError(CLIErrorPayload(code: .invalidArguments, message: "--project requires a value."), json: flags.json || jsonOnError)
            }
            flags.project = args[i]
        case "--expect-revision":
            i += 1
            guard i < args.count else {
                emitError(CLIErrorPayload(code: .invalidArguments, message: "--expect-revision requires a value."), json: flags.json || jsonOnError)
            }
            flags.expectRevision = args[i]
        case "--allow-untracked":
            i += 1
            guard i < args.count else {
                emitError(CLIErrorPayload(code: .invalidArguments, message: "--allow-untracked requires a file path."), json: flags.json || jsonOnError)
            }
            flags.allowUntracked.append(args[i])
        case "--request-id":
            i += 1
            guard i < args.count else {
                emitError(CLIErrorPayload(code: .invalidArguments, message: "--request-id requires a value."), json: flags.json || jsonOnError)
            }
            flags.requestId = args[i]
        case "--reason":
            i += 1
            guard i < args.count else {
                emitError(CLIErrorPayload(code: .invalidArguments, message: "--reason requires a value."), json: flags.json || jsonOnError)
            }
            flags.reason = args[i]
        case "--target":
            i += 1
            guard i < args.count else {
                emitError(CLIErrorPayload(code: .invalidArguments, message: "--target requires a path."), json: flags.json || jsonOnError)
            }
            flags.targetPath = args[i]
        case "--sample-ms":
            i += 1
            guard i < args.count, let ms = Int(args[i]), ms >= 0 else {
                emitError(CLIErrorPayload(code: .invalidArguments, message: "--sample-ms requires a non-negative integer."), json: flags.json || jsonOnError)
            }
            flags.sampleMs = ms
        case "--since-seq":
            i += 1
            guard i < args.count, let seq = UInt64(args[i]) else {
                emitError(CLIErrorPayload(code: .invalidArguments, message: "--since-seq requires a non-negative integer."), json: flags.json || jsonOnError)
            }
            flags.sinceSeq = seq
        case "--help", "-h":
            printHelp()
            exit(0)
        default:
            if arg.hasPrefix("-") {
                emitError(CLIErrorPayload(code: .invalidArguments, message: "Unknown option '\(arg)'."), json: flags.json || jsonOnError)
            }
            flags.positionals.append(arg)
        }
        i += 1
    }
    return flags
}

// MARK: - Main Entrypoint

let rawArgs = Array(CommandLine.arguments.dropFirst())
let wantsJSONEarly = rawArgs.contains("--json")

if rawArgs.isEmpty {
    openDirectory(".")
}

let first = rawArgs[0]
let rest = Array(rawArgs.dropFirst())

switch first {
case "--help", "-h", "help":
    printHelp()
    exit(0)

case "--version", "-V":
    if wantsJSONEarly {
        struct VersionData: Codable, Sendable {
            let version: String
            let commit: String
            let protocolVersion: Int
            let schemaVersion: Int
        }
        emitJSON(CLIEnvelope(
            ok: true,
            data: VersionData(
                version: AppConstants.version,
                commit: AppCommit.hash,
                protocolVersion: CLISchema.protocolVersion,
                schemaVersion: CLISchema.schemaVersion
            )
        ), exitCode: .ok)
    } else {
        writeStdout("dy \(AppConstants.version) (\(AppCommit.hash)) protocol/v\(CLISchema.protocolVersion)\n")
        exit(0)
    }

case "--install":
    let flags = parseFlags(rest, jsonOnError: wantsJSONEarly)
    let dest = flags.targetPath ?? "/usr/local/bin/dy"
    do {
        try CLILauncherTemplate.installRegularLauncher(
            to: dest,
            urlScheme: AppConstants.urlScheme,
            appName: AppConstants.appName
        )
        if flags.json {
            struct InstallData: Codable, Sendable {
                let installed: Bool
                let path: String
                let status: String
            }
            emitJSON(CLIEnvelope(ok: true, data: InstallData(installed: true, path: dest, status: CLILauncherStatus.current.rawValue)), exitCode: .ok)
        } else {
            writeStdout("Installed dy launcher to \(dest)\n")
            exit(0)
        }
    } catch {
        // Fallback via sudo install if permission denied on /usr/local/bin
        let nsErr = error as NSError
        if nsErr.domain == NSPOSIXErrorDomain, nsErr.code == Int(EACCES) || nsErr.code == Int(EPERM) {
            let tmpPath = NSTemporaryDirectory() + "dy-launcher-\(UUID().uuidString)"
            defer { try? FileManager.default.removeItem(atPath: tmpPath) }
            do {
                try CLILauncherTemplate.installRegularLauncher(
                    to: tmpPath,
                    urlScheme: AppConstants.urlScheme,
                    appName: AppConstants.appName
                )
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
                p.arguments = ["install", "-m", "755", tmpPath, dest]
                try p.run()
                p.waitUntilExit()
                if p.terminationStatus == 0 {
                    writeStdout("Installed dy launcher to \(dest)\n")
                    exit(0)
                }
            } catch {}
        }
        emitError(CLIErrorPayload(
            code: .permissionDenied,
            message: "Failed to install dy launcher to \(dest): \(error.localizedDescription)",
            hint: "Specify a writable path with --target or install from Dockyard Settings > Environment."
        ), json: flags.json)
    }

case "open", "--":
    guard let dir = rest.first, !dir.isEmpty else {
        emitError(CLIErrorPayload(code: .invalidArguments, message: "Usage: dy \(first) <directory>"), json: wantsJSONEarly)
    }
    openDirectory(dir)

case "agent-browser":
    if rest == ["--help"] || rest == ["open", "--help"] {
        printHelp()
        exit(0)
    }
    guard rest == ["open", "--json"] else {
        emitError(CLIErrorPayload(
            code: .invalidArguments,
            message: NSLocalizedString("Usage: dy agent-browser open --json", bundle: cliResources(), comment: "Agent Browser CLI error")
        ), json: wantsJSONEarly)
    }
    // No target, URL or client-side tmux lookup. Dockyard identifies the socket peer.
    let caller = CLICallerContext(
        clientVersion: AppConstants.version, pid: getpid(),
        workstreamId: ProcessInfo.processInfo.environment["DY_WORKSTREAM_ID"]
    )
    let response = sendRPC(CLIRPCRequest(method: .agentBrowserOpen, caller: caller), json: true)
    guard response.ok, let data = response.agentBrowser else {
        emitError(response.error ?? CLIErrorPayload(
            code: .internalError,
            message: NSLocalizedString("Missing Agent Browser result.", bundle: cliResources(), comment: "Agent Browser CLI error")
        ), json: true)
    }
    emitJSON(CLIEnvelope(ok: true, data: data), exitCode: .ok)

case "doctor":
    let flags = parseFlags(rest, jsonOnError: wantsJSONEarly)
    let socketPath = CLISocketPaths.defaultSocketPath()
    let client = CLIUnixSocketClient(socketPath: socketPath, timeoutSeconds: 5.0)
    let req = CLIRPCRequest(method: .doctor, caller: buildCallerContext())
    do {
        let resp = try client.send(req)
        if let doctor = resp.doctor {
            if flags.json {
                emitJSON(CLIEnvelope(ok: resp.ok, data: doctor, warnings: resp.warnings, error: resp.error), exitCode: CLIExitCode(rawValue: resp.exitCode) ?? .ok)
            } else {
                printDoctorText(doctor)
                exit(resp.exitCode)
            }
        } else if let err = resp.error {
            emitError(err, json: flags.json, warnings: resp.warnings)
        } else {
            runLocalDoctor(json: flags.json, socketPath: socketPath, appError: "Empty response from Dockyard.")
        }
    } catch {
        runLocalDoctor(json: flags.json, socketPath: socketPath, appError: "\(error)")
    }

case "project":
    guard let sub = rest.first else {
        emitError(CLIErrorPayload(code: .invalidArguments, message: "Usage: dy project list [--json]"), json: wantsJSONEarly)
    }
    let flags = parseFlags(Array(rest.dropFirst()), jsonOnError: wantsJSONEarly)
    guard sub == "list" else {
        emitError(CLIErrorPayload(code: .invalidArguments, message: "Unknown project subcommand '\(sub)'. Expected 'list'."), json: flags.json)
    }
    let resp = sendRPC(CLIRPCRequest(method: .projectList, caller: buildCallerContext()), json: flags.json)
    if let err = resp.error {
        emitError(err, json: flags.json, warnings: resp.warnings)
    }
    guard let list = resp.projectList else {
        emitError(CLIErrorPayload(code: .internalError, message: "Missing project list data."), json: flags.json)
    }
    if flags.json {
        emitJSON(CLIEnvelope(ok: true, data: list, warnings: resp.warnings), exitCode: .ok)
    } else {
        for p in list.projects {
            writeStdout("\(p.id)  \(p.name)  workstreams=\(p.workstreamCount)  dir=\(p.directory)\n")
        }
        exit(0)
    }

case "workstream":
    guard let sub = rest.first else {
        emitError(CLIErrorPayload(code: .invalidArguments, message: "Usage: dy workstream <list|status|close|message|pause|resume> ..."), json: wantsJSONEarly)
    }
    let subArgs = Array(rest.dropFirst())
    let flags = parseFlags(subArgs, jsonOnError: wantsJSONEarly)

    switch sub {
    case "list":
        let req = CLIRPCRequest(
            method: .workstreamList,
            caller: buildCallerContext(),
            projectFilter: flags.project,
            includeOrphans: flags.includeOrphans,
            sampleMs: flags.sampleMs
        )
        let resp = sendRPC(req, json: flags.json)
        if let err = resp.error { emitError(err, json: flags.json, warnings: resp.warnings) }
        guard let data = resp.workstreamList else {
            emitError(CLIErrorPayload(code: .internalError, message: "Missing workstream list data."), json: flags.json)
        }
        if flags.json {
            emitJSON(CLIEnvelope(ok: true, data: data, warnings: resp.warnings), exitCode: .ok)
        } else {
            printWorkstreamTable(data)
            exit(0)
        }

    case "status":
        guard let target = flags.positionals.first else {
            emitError(CLIErrorPayload(code: .invalidArguments, message: "Usage: dy workstream status <id|name|path> [--project <filter>] [--json]"), json: flags.json)
        }
        let req = CLIRPCRequest(
            method: .workstreamStatus,
            caller: buildCallerContext(),
            projectFilter: flags.project,
            target: target,
            sampleMs: flags.sampleMs
        )
        let resp = sendRPC(req, json: flags.json)
        if let err = resp.error { emitError(err, json: flags.json, warnings: resp.warnings) }
        guard let ws = resp.workstreamStatus else {
            emitError(CLIErrorPayload(code: .internalError, message: "Missing workstream status data."), json: flags.json)
        }
        if flags.json {
            emitJSON(CLIEnvelope(ok: true, data: ws, warnings: resp.warnings), exitCode: .ok)
        } else {
            writeStdout("Workstream: \(ws.identity.uiTitle) (\(ws.identity.workstreamId))\n")
            writeStdout("  project:    \(ws.identity.projectName) (\(ws.identity.projectId))\n")
            writeStdout("  internal:   \(ws.identity.internalName)\n")
            writeStdout("  directory:  \(ws.identity.workingDirectory)\n")
            writeStdout("  branch:     \(ws.identity.branch ?? "-") (upstream: \(ws.git.upstream ?? "-"), remoteRefs: \(ws.git.publishedRemoteRefs.joined(separator: ",")))\n")
            writeStdout("  provider:   \(ws.identity.provider) (\(ws.identity.capabilities.stateReportingStrategy))\n")
            writeStdout("  activity:   \(ws.activity.observedState) (raw=\(ws.activity.rawHookState ?? "-"), decayed=\(ws.activity.decayed), source=\(ws.activity.source))\n")
            writeStdout("  resources:  cpu=\(ws.resources.cpuPercent.map { String(format: "%.1f%%", $0) } ?? "-") rss=\(formatBytes(ws.resources.rssBytes)) ports=\(ws.resources.listeningPorts)\n")
            writeStdout("  git:        staged=\(ws.git.stagedFiles.count) modified=\(ws.git.modifiedFiles.count) untracked=\(ws.git.untrackedFiles.count) unpushed=\(ws.git.unpushedCommits.map(String.init) ?? "unknown")\n")
            writeStdout("  close:      \(ws.closeEvaluation.decision.rawValue) reasons=\(ws.closeEvaluation.reasons.joined(separator: ",")) rev=\(ws.closeEvaluation.revision)\n")
            exit(0)
        }

    case "close":
        guard let target = flags.positionals.first else {
            emitError(CLIErrorPayload(code: .invalidArguments, message: "Usage: dy workstream close <ws-id> [--if-idle] [--keep-worktree] [--dry-run] [--expect-revision <rev>] [--json]"), json: flags.json)
        }
        let req = CLIRPCRequest(
            method: .workstreamClose,
            caller: buildCallerContext(),
            target: target,
            ifIdle: flags.ifIdle ?? true,
            keepWorktree: flags.keepWorktree ?? true,
            dryRun: flags.dryRun,
            expectRevision: flags.expectRevision,
            allowUntracked: flags.allowUntracked.isEmpty ? nil : flags.allowUntracked,
            requestId: flags.requestId,
            sampleMs: flags.sampleMs
        )
        let resp = sendRPC(req, json: flags.json)
        let exitCode = CLIExitCode(rawValue: resp.exitCode) ?? (resp.ok ? .ok : .internalError)
        if flags.json {
            emitJSON(CLIEnvelope(ok: resp.ok, data: resp.closeResult, warnings: resp.warnings, error: resp.error), exitCode: exitCode)
        } else {
            if let r = resp.closeResult {
                writeStdout("workstreamId=\(r.workstreamId ?? target) dryRun=\(r.dryRun) decision=\(r.decision.rawValue) wouldClose=\(r.wouldClose) closed=\(r.closed) preservesWorktree=\(r.preservesWorktree) revision=\(r.revision)\n")
                if !r.reasons.isEmpty {
                    writeStdout("reasons: \(r.reasons.joined(separator: ", "))\n")
                }
            }
            if let err = resp.error {
                writeStderr("Error [\(err.code.rawValue)]: \(err.message)\n")
            }
            exit(exitCode.rawValue)
        }

    case "message":
        guard let target = flags.positionals.first else {
            emitError(CLIErrorPayload(code: .invalidArguments, message: "Usage: dy workstream message <ws-id> [<text> | --stdin] [--request-id <id>] [--json]"), json: flags.json)
        }
        let messageText: String
        if flags.stdinFlag {
            let stdinData = FileHandle.standardInput.readDataToEndOfFile()
            guard stdinData.count <= CLISchema.maxMessageBytes,
                  let decoded = String(data: stdinData, encoding: .utf8)
            else {
                emitError(CLIErrorPayload(code: .invalidArguments, message: "Invalid or oversized stdin message."), json: flags.json)
            }
            messageText = decoded.hasSuffix("\n") ? String(decoded.dropLast()) : decoded
        } else if flags.positionals.count >= 2 {
            messageText = flags.positionals.dropFirst().joined(separator: " ")
        } else {
            emitError(CLIErrorPayload(code: .invalidArguments, message: "Provide message text as argument or via --stdin."), json: flags.json)
        }
        let req = CLIRPCRequest(
            method: .workstreamMessage,
            caller: buildCallerContext(),
            target: target,
            requestId: flags.requestId,
            messageText: messageText
        )
        let resp = sendRPC(req, json: flags.json)
        let exitCode = CLIExitCode(rawValue: resp.exitCode) ?? (resp.ok ? .ok : .internalError)
        if flags.json {
            emitJSON(CLIEnvelope(ok: resp.ok, data: resp.messageResult, warnings: resp.warnings, error: resp.error), exitCode: exitCode)
        } else if let err = resp.error {
            emitError(err, json: false, warnings: resp.warnings)
        } else if let r = resp.messageResult {
            writeStdout("delivered=\(r.delivered) duplicate=\(r.duplicate) status=\(r.deliveryStatus) requestId=\(r.requestId) operationId=\(r.operationId)\n")
            exit(0)
        } else {
            exit(exitCode.rawValue)
        }

    case "pause":
        guard let target = flags.positionals.first else {
            emitError(CLIErrorPayload(code: .invalidArguments, message: "Usage: dy workstream pause <ws-id> [--after-current] [--reason <text>] [--json]"), json: flags.json)
        }
        let req = CLIRPCRequest(
            method: .workstreamPause,
            caller: buildCallerContext(),
            target: target,
            requestId: flags.requestId,
            pauseMode: flags.afterCurrent ? "after_current" : "after_current",
            reason: flags.reason
        )
        let resp = sendRPC(req, json: flags.json)
        let exitCode = CLIExitCode(rawValue: resp.exitCode) ?? (resp.ok ? .ok : .internalError)
        if flags.json {
            emitJSON(CLIEnvelope(ok: resp.ok, data: resp.pauseResult, warnings: resp.warnings, error: resp.error), exitCode: exitCode)
        } else if let err = resp.error {
            emitError(err, json: false, warnings: resp.warnings)
        } else if let r = resp.pauseResult {
            writeStdout("workstreamId=\(r.workstreamId) pauseState=\(r.pause.state.rawValue) delivery=\(r.pause.advisoryDelivery ?? "-")\n\(r.deliveryNote)\n")
            exit(0)
        } else {
            exit(exitCode.rawValue)
        }

    case "resume":
        guard let target = flags.positionals.first else {
            emitError(CLIErrorPayload(code: .invalidArguments, message: "Usage: dy workstream resume <ws-id> [--json]"), json: flags.json)
        }
        let req = CLIRPCRequest(
            method: .workstreamResume,
            caller: buildCallerContext(),
            target: target,
            requestId: flags.requestId
        )
        let resp = sendRPC(req, json: flags.json)
        let exitCode = CLIExitCode(rawValue: resp.exitCode) ?? (resp.ok ? .ok : .internalError)
        if flags.json {
            emitJSON(CLIEnvelope(ok: resp.ok, data: resp.pauseResult, warnings: resp.warnings, error: resp.error), exitCode: exitCode)
        } else if let err = resp.error {
            emitError(err, json: false, warnings: resp.warnings)
        } else if let r = resp.pauseResult {
            writeStdout("workstreamId=\(r.workstreamId) pauseState=\(r.pause.state.rawValue)\n\(r.deliveryNote)\n")
            exit(0)
        } else {
            exit(exitCode.rawValue)
        }

    default:
        emitError(CLIErrorPayload(code: .invalidArguments, message: "Unknown workstream subcommand '\(sub)'."), json: flags.json)
    }

case "resources":
    let flags = parseFlags(rest, jsonOnError: wantsJSONEarly)
    let req = CLIRPCRequest(
        method: .resources,
        caller: buildCallerContext(),
        projectFilter: flags.project,
        sampleMs: flags.sampleMs
    )
    let resp = sendRPC(req, json: flags.json)
    if let err = resp.error { emitError(err, json: flags.json, warnings: resp.warnings) }
    guard let data = resp.resources else {
        emitError(CLIErrorPayload(code: .internalError, message: "Missing resources data."), json: flags.json)
    }
    if flags.json {
        emitJSON(CLIEnvelope(ok: true, data: data, warnings: resp.warnings), exitCode: .ok)
    } else {
        writeStdout("Mac memory pressure: \(data.systemMemory.level) (swap: \(formatBytes(data.systemMemory.swapUsedBytes ?? 0)))\n")
        if let mt = data.macTorn {
            writeStdout("mac-torn: \(mt.summary ?? "available")\n")
        }
        writeStdout("CPU scale: \(data.cpuScale) (sample: \(data.sampleIntervalMs)ms)\n")
        for e in data.entries {
            let cpu = e.resources.cpuPercent.map { String(format: "%.1f%%", $0) } ?? "-"
            writeStdout("  [\(e.targetKind)] \(e.label)  cpu=\(cpu)  rss=\(formatBytes(e.resources.rssBytes))  procs=\(e.resources.processCount)  ports=\(e.resources.listeningPorts)\n")
        }
        exit(0)
    }

case "sessions":
    guard let sub = rest.first else {
        emitError(CLIErrorPayload(code: .invalidArguments, message: "Usage: dy sessions <list|close> ..."), json: wantsJSONEarly)
    }
    let flags = parseFlags(Array(rest.dropFirst()), jsonOnError: wantsJSONEarly)
    switch sub {
    case "list":
        let req = CLIRPCRequest(
            method: .sessionsList,
            caller: buildCallerContext(),
            projectFilter: flags.project,
            orphansOnly: flags.orphansOnly,
            sampleMs: flags.sampleMs
        )
        let resp = sendRPC(req, json: flags.json)
        if let err = resp.error { emitError(err, json: flags.json, warnings: resp.warnings) }
        guard let data = resp.sessionsList else {
            emitError(CLIErrorPayload(code: .internalError, message: "Missing sessions list data."), json: flags.json)
        }
        if flags.json {
            emitJSON(CLIEnvelope(ok: true, data: data, warnings: resp.warnings), exitCode: .ok)
        } else {
            for s in data.sessions {
                let kind = s.isOrphan ? "orphan" : "managed"
                let decision = s.closeEvaluation?.decision.rawValue ?? "-"
                writeStdout("\(s.sessionId)  [\(kind)]  owner=\(s.projectName ?? "unknown")(\(s.ownershipConfidence.rawValue))  close=\(decision)\n")
            }
            exit(0)
        }

    case "close":
        guard let target = flags.positionals.first else {
            emitError(CLIErrorPayload(code: .invalidArguments, message: "Usage: dy sessions close <session-id> [--if-idle] [--dry-run] [--expect-revision <rev>] [--json]"), json: flags.json)
        }
        let req = CLIRPCRequest(
            method: .sessionsClose,
            caller: buildCallerContext(),
            target: target,
            ifIdle: flags.ifIdle ?? true,
            dryRun: flags.dryRun,
            expectRevision: flags.expectRevision,
            allowUntracked: flags.allowUntracked.isEmpty ? nil : flags.allowUntracked,
            requestId: flags.requestId,
            sampleMs: flags.sampleMs
        )
        let resp = sendRPC(req, json: flags.json)
        let exitCode = CLIExitCode(rawValue: resp.exitCode) ?? (resp.ok ? .ok : .internalError)
        if flags.json {
            emitJSON(CLIEnvelope(ok: resp.ok, data: resp.closeResult, warnings: resp.warnings, error: resp.error), exitCode: exitCode)
        } else {
            if let r = resp.closeResult {
                writeStdout("sessionId=\(r.sessionId ?? target) dryRun=\(r.dryRun) decision=\(r.decision.rawValue) wouldClose=\(r.wouldClose) closed=\(r.closed) revision=\(r.revision)\n")
                if !r.reasons.isEmpty {
                    writeStdout("reasons: \(r.reasons.joined(separator: ", "))\n")
                }
            }
            if let err = resp.error {
                writeStderr("Error [\(err.code.rawValue)]: \(err.message)\n")
            }
            exit(exitCode.rawValue)
        }

    default:
        emitError(CLIErrorPayload(code: .invalidArguments, message: "Unknown sessions subcommand '\(sub)'."), json: flags.json)
    }

case "watch":
    let flags = parseFlags(rest, jsonOnError: wantsJSONEarly || rest.contains("--jsonl"))
    signal(SIGINT, handleTerminationSignal)
    signal(SIGTERM, handleTerminationSignal)

    let socketPath = CLISocketPaths.defaultSocketPath()
    let client = CLIUnixSocketClient(socketPath: socketPath, timeoutSeconds: 5.0)
    let encoder = CLIJSONCoding.makeEncoder(prettyPrinted: false)
    var lastSeq: UInt64 = flags.sinceSeq ?? 0
    var connectedOnce = false

    while !isStopRequested() {
        let req = CLIRPCRequest(
            method: .watch,
            caller: buildCallerContext(),
            projectFilter: flags.project,
            sampleMs: flags.sampleMs,
            sinceSequence: lastSeq > 0 ? lastSeq : nil
        )
        do {
            try client.streamWatch(request: req, shouldStop: isStopRequested) { event in
                connectedOnce = true
                lastSeq = max(lastSeq, event.sequence)
                if flags.jsonl || flags.json {
                    if let d = try? encoder.encode(event), let s = String(data: d, encoding: .utf8) {
                        writeStdout(s + "\n")
                    }
                } else {
                    writeStdout("[\(event.sequence)] \(event.type) ws=\(event.workstreamId ?? "-") session=\(event.sessionId ?? "-")\n")
                }
            }
            if isStopRequested() { break }
            // Reconnect briefly if server dropped mid-stream
            Thread.sleep(forTimeInterval: 0.5)
        } catch let error as CLITransportError {
            if isStopRequested() { break }
            if !connectedOnce {
                switch error {
                case .appUnavailable:
                    emitError(CLIErrorPayload(
                        code: .appUnavailable,
                        message: "Dockyard is not running or its local control socket is unavailable.",
                        hint: "Start Dockyard first: open -a \"\(AppConstants.appName)\"",
                        retryable: true
                    ), json: flags.json || flags.jsonl)
                default:
                    emitError(CLIErrorPayload(code: .internalError, message: "Watch stream error: \(error)"), json: flags.json || flags.jsonl)
                }
            }
            // Retry reconnection while user keeps watch open
            Thread.sleep(forTimeInterval: 0.5)
        } catch {
            if isStopRequested() { break }
            Thread.sleep(forTimeInterval: 0.5)
        }
    }
    exit(0)

case "operation":
    guard let sub = rest.first, sub == "status" else {
        emitError(CLIErrorPayload(code: .invalidArguments, message: "Usage: dy operation status <operation-id> [--json]"), json: wantsJSONEarly)
    }
    let flags = parseFlags(Array(rest.dropFirst()), jsonOnError: wantsJSONEarly)
    guard let opID = flags.positionals.first else {
        emitError(CLIErrorPayload(code: .invalidArguments, message: "Missing operation ID."), json: flags.json)
    }
    let req = CLIRPCRequest(method: .operationStatus, caller: buildCallerContext(), target: opID)
    let resp = sendRPC(req, json: flags.json)
    if let err = resp.error { emitError(err, json: flags.json, warnings: resp.warnings) }
    guard let rec = resp.operationRecord else {
        emitError(CLIErrorPayload(code: .internalError, message: "Missing operation record."), json: flags.json)
    }
    if flags.json {
        emitJSON(CLIEnvelope(ok: true, data: rec, warnings: resp.warnings), exitCode: .ok)
    } else {
        writeStdout("operationId=\(rec.operationId) kind=\(rec.kind) target=\(rec.targetId) status=\(rec.status)\n")
        exit(0)
    }

default:
    // Positional directory opening (e.g. `dy .`, `dy ~/repos/app`, `dy "My Dir"`)
    if first.hasPrefix("-") {
        emitError(CLIErrorPayload(code: .invalidArguments, message: "Unknown option '\(first)'. Run 'dy --help'."), json: wantsJSONEarly)
    }
    openDirectory(first)
}
