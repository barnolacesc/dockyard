// ABOUTME: dy-agent-state helper. Invoked by coding agent lifecycle hooks to
// ABOUTME: write JSON state at ~/Library/Caches/dockyard/agent-state/<wsID>.json.

import Darwin
import Foundation

let arguments = CommandLine.arguments

func usage() -> Never {
    FileHandle.standardError.write(Data("usage: dy-agent-state --workstream-id <uuid> [--state <working|waiting|idle>] [--chrome-active <true|false>] [--subagent-event <start|stop> [--codex-subagent]]\n".utf8))
    exit(2)
}

func value(for flag: String) -> String? {
    guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
    return arguments[index + 1]
}

func readBoundedStandardInput(maximumBytes: Int) throws -> Data? {
    var data = Data()
    while data.count <= maximumBytes {
        let remaining = maximumBytes + 1 - data.count
        let chunk = try FileHandle.standardInput.read(upToCount: min(64 * 1024, remaining)) ?? Data()
        if chunk.isEmpty {
            return data
        }
        data.append(chunk)
    }
    return nil
}

guard let idString = value(for: "--workstream-id"),
      let id = UUID(uuidString: idString)
else {
    usage()
}

let codexConfigDirectory = value(for: "--codex-config-directory").map { URL(fileURLWithPath: $0) } ?? AppConstants.configDirectory
if arguments.contains("--codex-register-process") {
    do {
        try CodexSession.registerOwnedProcess(pid: getppid(), for: id, directory: codexConfigDirectory)
        exit(0)
    } catch { exit(1) }
}

if arguments.contains("--agy-resolve") {
    guard let workingDirectory = value(for: "--working-directory") else { usage() }
    let dbPath = value(for: "--agy-db-path")
    if let conversationID = AgySession.latestConversationID(for: workingDirectory, dbPath: dbPath) {
        FileHandle.standardOutput.write(Data(conversationID.utf8))
    }
    exit(0)
}

if arguments.contains("--codex-resolve") || arguments.contains("--codex-clear") {
    guard let workingDirectory = value(for: "--working-directory") else { usage() }
    if arguments.contains("--codex-clear") {
        CodexSession.remove(for: id, directory: codexConfigDirectory)
    } else if let session = CodexSession.load(for: id, workingDirectory: workingDirectory, directory: codexConfigDirectory) {
        FileHandle.standardOutput.write(Data(session.threadID.uuidString.lowercased().utf8))
    }
    exit(0)
}

let requestedState: AgentState?
if let stateString = value(for: "--state") {
    guard let state = AgentState(rawValue: stateString) else { usage() }
    requestedState = state
} else {
    requestedState = nil
}

let requestedChromeActive: Bool?
if let chromeActiveString = value(for: "--chrome-active") {
    guard let chromeActive = Bool(chromeActiveString) else { usage() }
    requestedChromeActive = chromeActive
} else {
    requestedChromeActive = nil
}

let requestedSubagentEvent: AgentSubagentEvent?
if let eventString = value(for: "--subagent-event") {
    guard let event = AgentSubagentEvent(rawValue: eventString) else { usage() }
    requestedSubagentEvent = event
} else {
    requestedSubagentEvent = nil
}

let recordCodex = arguments.contains("--codex-record")
let codexSubagent = arguments.contains("--codex-subagent")
guard requestedState != nil || requestedChromeActive != nil || requestedSubagentEvent != nil || recordCodex,
      requestedSubagentEvent == nil || (requestedState == nil && requestedChromeActive == nil && !recordCodex),
      !codexSubagent || requestedSubagentEvent != nil
else { usage() }

/// A status observer must not block or continue a turn. In particular, exit
/// status 2 on SubagentStop would ask the client to keep the child running.
func finish(waiting: Bool = false) -> Never {
    let output = waiting ? "{\"decision\": \"allow\"}\n" : "{}\n"
    FileHandle.standardOutput.write(Data(output.utf8))
    exit(0)
}

do {
    // All hook types can carry actor metadata. Read once before a child
    // UserPromptSubmit could write the parent's resume ID or prompt receipt.
    guard let data = isatty(STDIN_FILENO) == 1 ? Data() : try readBoundedStandardInput(
        maximumBytes: AgentSubagentHookInput.maximumInputBytes
    ) else { finish() }
    let action = AgentHookAction.resolve(
        data: data, requestedState: requestedState,
        subagentEvent: requestedSubagentEvent, codexSubagent: codexSubagent
    )
    if case .main = action, recordCodex {
        guard let workingDirectory = value(for: "--working-directory") else { usage() }
        try CodexSession.recordHook(data, for: id, workingDirectory: workingDirectory, directory: codexConfigDirectory)
        if requestedState == nil { finish() }
    }

    // The helper exits immediately. Only the invoking agent's PID is useful
    // to the store for checking whether a snapshot is still live.
    try action.apply(for: id, pid: getppid(), chromeActive: requestedChromeActive)
    if case .main = action { finish(waiting: requestedState == .waiting) }
    finish()
} catch {
    FileHandle.standardError.write(Data("dy-agent-state: write failed: \(error.localizedDescription)\n".utf8))
    exit(1)
}
