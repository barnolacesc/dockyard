// ABOUTME: Tracks project-level terminal identity, sidebar presentation, and running Coding Agent detection.
// ABOUTME: Inspects descendant process trees via Darwin sysctl so project terminals show provider icons.

import Darwin
import Foundation

enum ProjectTerminal {
    static let surfaceIDEnvVar = "DOCKYARD_SURFACE_ID"

    static func surfaceID(for projectID: UUID) -> UUID {
        derivedUUID(from: projectID, salt: "project-root-terminal")
    }
}

struct SidebarProjectTerminal: Equatable, Sendable {
    let projectID: UUID
    let surfaceID: UUID
    let detectedCLI: CodingCLI?
    let terminalTitle: String?
    let isActive: Bool

    var displayTitle: String {
        if let cli = detectedCLI {
            return cli.displayName
        }
        if let trimmed = terminalTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty {
            return trimmed
        }
        return NSLocalizedString("Terminal", comment: "Sidebar open project terminal fallback label")
    }

    var tooltipDetail: String? {
        guard let cli = detectedCLI,
              let trimmed = terminalTitle?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty,
              trimmed.caseInsensitiveCompare(cli.displayName) != .orderedSame
        else {
            return nil
        }
        return trimmed
    }
}

struct ProcessCommandInfo: Equatable, Sendable {
    let execPath: String
    let arguments: [String]
    let surfaceID: UUID?
}

enum TerminalAgentDetector {
    private static let maximumArgCount: Int32 = 4096
    private static let runtimeLaunchers: Set<String> = [
        "node", "bun", "deno", "npx", "bunx", "python", "python3",
    ]
    private static let envOptionsWithValue: Set<String> = [
        "-u", "-P", "-C", "-S",
    ]
    private static let runtimeOptionsWithValue: Set<String> = [
        "-r", "--require", "--import", "--loader", "-m", "-p", "--package",
    ]

    /// Parses a Darwin `KERN_PROCARGS2` buffer, keeping only the terminal marker from the environment.
    static func parseProcArgs2(_ data: Data) -> ProcessCommandInfo? {
        let bytes = [UInt8](data)
        guard bytes.count >= MemoryLayout<Int32>.size else { return nil }

        let argc = Int32(bytes[0])
            | (Int32(bytes[1]) << 8)
            | (Int32(bytes[2]) << 16)
            | (Int32(bytes[3]) << 24)
        guard argc >= 0, argc <= maximumArgCount else { return nil }

        var cursor = MemoryLayout<Int32>.size
        guard let execPath = readCString(in: bytes, cursor: &cursor), !execPath.isEmpty else {
            return nil
        }

        // Skip NUL padding between exec_path and argv[0].
        while cursor < bytes.count, bytes[cursor] == 0 {
            cursor += 1
        }

        var arguments: [String] = []
        arguments.reserveCapacity(Int(argc))
        for _ in 0 ..< Int(argc) {
            guard let arg = readCString(in: bytes, cursor: &cursor) else {
                return nil
            }
            arguments.append(arg)
        }

        let marker = (ProjectTerminal.surfaceIDEnvVar + "=").utf8
        var surfaceID: UUID?
        while cursor < bytes.count, bytes[cursor] != 0,
              let end = bytes[cursor...].firstIndex(of: 0)
        {
            let entry = bytes[cursor ..< end]
            if entry.starts(with: marker) {
                surfaceID = UUID(uuidString: String(decoding: entry.dropFirst(marker.count), as: UTF8.self))
                break
            }
            cursor = end + 1
        }

        return ProcessCommandInfo(execPath: execPath, arguments: arguments, surfaceID: surfaceID)
    }

    /// Identifies a supported Coding Agent CLI from a process's executable path and arguments.
    static func detectCodingCLI(execPath: String, arguments: [String]) -> CodingCLI? {
        if let firstArg = arguments.first, let cli = cliFromToken(firstArg) {
            return cli
        }
        if let cli = cliFromToken(execPath) {
            return cli
        }

        let argv0Base = arguments.first.map(normalizedBaseName)
        let execBase = normalizedBaseName(execPath)
        let launcherName: String?
        if argv0Base == "env" || execBase == "env" {
            launcherName = "env"
        } else if let argv0Base, runtimeLaunchers.contains(argv0Base) {
            launcherName = argv0Base
        } else if runtimeLaunchers.contains(execBase) {
            launcherName = execBase
        } else {
            launcherName = nil
        }

        guard let launcherName else { return nil }

        let remaining = Array(arguments.dropFirst())
        if launcherName == "env" {
            return detectFromEnvArguments(remaining)
        }
        return detectFromRuntimeArguments(remaining)
    }

    /// Scans descendant processes under `rootPID` and maps matching `DOCKYARD_SURFACE_ID`
    /// values to the deepest detected Coding Agent running in each terminal surface.
    static func detectAgentsBySurfaceID(
        targetSurfaceIDs: Set<UUID>, rootPID: Int32 = getpid(), terminalPIDs: Set<Int32> = []
    ) -> [UUID: CodingCLI] {
        guard !targetSurfaceIDs.isEmpty else { return [:] }

        let processes = listAllProcesses()
        guard !processes.isEmpty else { return [:] }

        var childrenByPPID: [Int32: [Int32]] = [:]
        for proc in processes {
            let pid = proc.kp_proc.p_pid
            let ppid = proc.kp_eproc.e_ppid
            guard pid > 1, pid != ppid else { continue }
            childrenByPPID[ppid, default: []].append(pid)
        }

        // BFS from rootPID crosses root-owned `/usr/bin/login` wrappers spawned by Ghostty
        // and visits descendants in increasing depth so deeper agent processes override wrappers.
        // A tmux pane is a child of the server, which outlives the original app process.
        // Only include verified project shells and still require their surface ID marker.
        var queue = (childrenByPPID[rootPID] ?? []) + terminalPIDs
        var visited: Set<Int32> = [rootPID]
        var cursor = 0
        var result: [UUID: CodingCLI] = [:]

        while cursor < queue.count {
            let pid = queue[cursor]
            cursor += 1
            guard visited.insert(pid).inserted else { continue }

            if let children = childrenByPPID[pid] {
                queue.append(contentsOf: children)
            }

            guard let info = commandInfo(pid: pid),
                  let surfaceID = info.surfaceID,
                  targetSurfaceIDs.contains(surfaceID)
            else {
                continue
            }

            if let cli = detectCodingCLI(execPath: info.execPath, arguments: info.arguments) {
                result[surfaceID] = cli
            }
        }

        return result
    }

    private static func readCString(in bytes: [UInt8], cursor: inout Int) -> String? {
        guard cursor < bytes.count else { return nil }
        guard let nulIndex = bytes[cursor...].firstIndex(of: 0) else { return nil }
        let slice = bytes[cursor ..< nulIndex]
        cursor = nulIndex + 1
        return String(bytes: slice, encoding: .utf8)
    }

    private static func normalizedBaseName(_ token: String) -> String {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        var base = URL(fileURLWithPath: trimmed).lastPathComponent.lowercased()
        if base.hasPrefix("-") {
            base.removeFirst()
        }
        return base
    }

    private static func cliFromToken(_ token: String) -> CodingCLI? {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let lower = trimmed.lowercased()
        let base = normalizedBaseName(trimmed)

        if base == "claude" || base == "claude.js" || lower.contains("/claude/versions/") || lower.contains("@anthropic-ai/claude-code") {
            return .claude
        }
        if base == "codex" || base == "codex.js" || (lower.contains("@openai/codex") && !base.contains("host")) {
            return .codex
        }
        if base == "agy" || base == "agy.js" || base == "antigravity" || base == "antigravity-cli" {
            return .agy
        }
        if base == "opencode" || base == "opencode.js" {
            return .opencode
        }
        if base == "pi" || base == "pi.js" || base == "pi.mjs" || lower.contains("/pi-coding-agent/") || lower.contains("pi-coding-agent") {
            return .pi
        }
        return nil
    }

    private static func detectFromEnvArguments(_ args: [String]) -> CodingCLI? {
        var index = 0
        while index < args.count {
            let arg = args[index]
            if arg == "--" {
                index += 1
                break
            }
            if arg.hasPrefix("-") && arg.count > 1 {
                if envOptionsWithValue.contains(arg) {
                    index += 2
                } else {
                    index += 1
                }
                continue
            }
            if arg.contains("="), !arg.hasPrefix("/") {
                index += 1
                continue
            }
            break
        }

        guard index < args.count else { return nil }
        let commandToken = args[index]
        if let cli = cliFromToken(commandToken) {
            return cli
        }
        let commandBase = normalizedBaseName(commandToken)
        if runtimeLaunchers.contains(commandBase) {
            return detectFromRuntimeArguments(Array(args[(index + 1)...]))
        }
        return nil
    }

    private static func detectFromRuntimeArguments(_ args: [String]) -> CodingCLI? {
        var index = 0
        while index < args.count {
            let arg = args[index]
            if arg == "--" {
                index += 1
                if index < args.count {
                    return cliFromToken(args[index])
                }
                return nil
            }
            if arg.hasPrefix("-") && arg.count > 1 {
                if runtimeOptionsWithValue.contains(arg) {
                    index += 2
                } else {
                    index += 1
                }
                continue
            }
            return cliFromToken(arg)
        }
        return nil
    }

    static func listAllProcesses() -> [kinfo_proc] {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0]
        for _ in 0 ..< 3 {
            var byteSize = 0
            guard sysctl(&mib, UInt32(mib.count), nil, &byteSize, nil, 0) == 0, byteSize > 0 else {
                return []
            }
            let stride = MemoryLayout<kinfo_proc>.stride
            // Leave headroom in case processes spawn between the size query and the read.
            let capacity = (byteSize / stride) + 32
            var buffer = [kinfo_proc](repeating: kinfo_proc(), count: capacity)
            var actualSize = capacity * stride
            let status = buffer.withUnsafeMutableBytes { ptr in
                sysctl(&mib, UInt32(mib.count), ptr.baseAddress, &actualSize, nil, 0)
            }
            if status == 0 {
                return Array(buffer.prefix(actualSize / stride))
            }
            if errno != ENOMEM {
                return []
            }
        }
        return []
    }

    static func commandInfo(pid: Int32) -> ProcessCommandInfo? {
        readProcArgs2(pid: pid).flatMap(parseProcArgs2)
    }

    private static func readProcArgs2(pid: Int32) -> Data? {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var byteSize = 0
        guard sysctl(&mib, UInt32(mib.count), nil, &byteSize, nil, 0) == 0, byteSize > 0 else {
            return nil
        }
        var data = Data(count: byteSize)
        var actualSize = byteSize
        let status = data.withUnsafeMutableBytes { ptr in
            sysctl(&mib, UInt32(mib.count), ptr.baseAddress, &actualSize, nil, 0)
        }
        guard status == 0, actualSize > 0 else {
            return nil
        }
        data.count = actualSize
        return data
    }
}
