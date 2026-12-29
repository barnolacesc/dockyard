// ABOUTME: Native libproc-based CPU, RSS, listening-port, macOS memory pressure, and mac-torn collector.
// ABOUTME: Samples the process table once per query to avoid double-counting and scale to many workstreams.

import Darwin
import Foundation

struct ProcessSnapshotEntry: Sendable {
    let pid: Int32
    let ppid: Int32
    let name: String
    let rssBytes: UInt64
    let cpuTimeNs: UInt64
    let startedAt: Date?
}

struct ProcessTableSample: Sendable {
    let sampleIntervalMs: Int
    let entriesByPID: [Int32: ProcessSnapshotEntry]
    let childrenByPPID: [Int32: [Int32]]
    let cpuPercentByPID: [Int32: Double]
    let listeningPortsByPID: [Int32: [Int]]
}

enum SystemMetricsCollector {
    static let defaultSampleIntervalMs = 150
    private static let idleShellNames: Set<String> = [
        "sh", "zsh", "bash", "fish", "dash", "tcsh", "csh", "login", "-zsh", "-bash", "-sh", "-fish",
    ]
    private static let agentBinaryNames: Set<String> = [
        "claude", "codex", "agy", "opencode", "pi", "tmux", "dy-run", "dy-agent-state",
    ]
    private static let editorProcessNames: Set<String> = [
        "nvim", "vim", "vi", "emacs", "nano", "hx", "helix", "micro",
    ]

    static func sampleProcessTable(
        sampleIntervalMs: Int = defaultSampleIntervalMs,
        portInspectionRootPIDs: [Int32] = []
    ) -> ProcessTableSample {
        let clampedMs = max(0, min(sampleIntervalMs, 1000))
        let first = snapshotProcesses()
        let t0 = DispatchTime.now().uptimeNanoseconds

        let second: [Int32: ProcessSnapshotEntry]
        let elapsedNs: UInt64
        if clampedMs > 0 {
            Thread.sleep(forTimeInterval: TimeInterval(clampedMs) / 1000.0)
            second = snapshotProcesses()
            elapsedNs = max(1, DispatchTime.now().uptimeNanoseconds - t0)
        } else {
            second = first
            elapsedNs = 1
        }

        var children: [Int32: [Int32]] = [:]
        var cpuByPID: [Int32: Double] = [:]

        for (pid, entry) in second {
            children[entry.ppid, default: []].append(pid)
            if clampedMs > 0, let prev = first[pid], entry.cpuTimeNs >= prev.cpuTimeNs {
                let deltaCPU = Double(entry.cpuTimeNs - prev.cpuTimeNs)
                let pct = (deltaCPU / Double(elapsedNs)) * 100.0
                cpuByPID[pid] = (pct * 10.0).rounded() / 10.0
            }
        }

        let preliminary = ProcessTableSample(
            sampleIntervalMs: clampedMs,
            entriesByPID: second,
            childrenByPPID: children,
            cpuPercentByPID: cpuByPID,
            listeningPortsByPID: [:]
        )

        var portsByPID: [Int32: [Int]] = [:]
        if !portInspectionRootPIDs.isEmpty {
            let pidsToCheck = Set(descendants(of: portInspectionRootPIDs, in: preliminary))
            for pid in pidsToCheck where second[pid] != nil {
                let ports = listeningTCPPorts(for: pid)
                if !ports.isEmpty {
                    portsByPID[pid] = ports
                }
            }
        }

        return ProcessTableSample(
            sampleIntervalMs: clampedMs,
            entriesByPID: second,
            childrenByPPID: children,
            cpuPercentByPID: cpuByPID,
            listeningPortsByPID: portsByPID
        )
    }

    static func descendants(of rootPIDs: [Int32], in sample: ProcessTableSample) -> [Int32] {
        var visited = Set<Int32>()
        var queue = rootPIDs.filter { $0 > 1 && sample.entriesByPID[$0] != nil }
        var result: [Int32] = []

        while !queue.isEmpty {
            let pid = queue.removeFirst()
            guard !visited.contains(pid) else { continue }
            visited.insert(pid)
            result.append(pid)
            if let kids = sample.childrenByPPID[pid] {
                for kid in kids where !visited.contains(kid) {
                    queue.append(kid)
                }
            }
        }
        return result
    }

    static func ancestorPIDs(of pid: Int32, in sample: ProcessTableSample) -> Set<Int32> {
        var result = Set<Int32>()
        var current = pid
        var hops = 0
        while current > 1, hops < 64 {
            result.insert(current)
            guard let entry = sample.entriesByPID[current], entry.ppid != current else { break }
            current = entry.ppid
            hops += 1
        }
        return result
    }

    static func attributeResources(
        rootPIDs: [Int32],
        agentPID: Int32? = nil,
        runStatePorts: [Int],
        runStatePID: Int32?,
        sample: ProcessTableSample,
        claimedPIDs: inout Set<Int32>,
        hasIncompleteRoots: Bool = false
    ) -> CLIWorkstreamResources {
        var allRoots = rootPIDs
        if let runStatePID, runStatePID > 1 {
            allRoots.append(runStatePID)
        }
        let treePIDs = descendants(of: allRoots, in: sample)

        var processes: [CLIAttributedProcess] = []
        var totalRSS: UInt64 = 0
        var totalCPU: Double = 0
        var hasCPU = false
        var activeServices: [CLIActiveService] = []
        var portSet = Set<Int>()
        var skippedAlreadyClaimed = false

        for pid in treePIDs {
            if claimedPIDs.contains(pid) {
                skippedAlreadyClaimed = true
                continue
            }
            guard let entry = sample.entriesByPID[pid] else { continue }
            claimedPIDs.insert(pid)

            let cpu = sample.cpuPercentByPID[pid]
            if let cpu {
                totalCPU += cpu
                hasCPU = true
            }
            totalRSS += entry.rssBytes

            let ports = sample.listeningPortsByPID[pid] ?? []
            for port in ports {
                portSet.insert(port)
                activeServices.append(CLIActiveService(
                    port: port,
                    pid: pid,
                    processName: entry.name,
                    source: "libproc"
                ))
            }

            let isRootShellOnly = rootPIDs.contains(pid) && idleShellNames.contains(entry.name.lowercased())
            let isKnownAgentPID = (agentPID != nil && pid == agentPID)
            let category = classifyProcessCategory(
                name: entry.name,
                hasListeningPorts: !ports.isEmpty,
                isRootShell: isRootShellOnly,
                isKnownAgentPID: isKnownAgentPID
            )
            let isUseful = (!ports.isEmpty) || isUsefulProcess(name: entry.name, category: category)

            processes.append(CLIAttributedProcess(
                pid: pid,
                ppid: entry.ppid,
                name: entry.name,
                category: category,
                cpuPercent: cpu,
                rssBytes: entry.rssBytes,
                startedAt: entry.startedAt,
                isUsefulWork: isUseful
            ))
        }

        for port in runStatePorts where !portSet.contains(port) {
            portSet.insert(port)
            activeServices.append(CLIActiveService(
                port: port,
                pid: runStatePID,
                processName: runStatePID.flatMap { sample.entriesByPID[$0]?.name },
                source: "dy-run"
            ))
        }

        let isPartial = hasIncompleteRoots || skippedAlreadyClaimed || (rootPIDs.isEmpty && runStatePID == nil)
        let partialReason: String?
        if rootPIDs.isEmpty && runStatePID == nil {
            partialReason = "no_attributed_root_processes"
        } else if skippedAlreadyClaimed {
            partialReason = "shared_descendants_excluded_from_double_count"
        } else if hasIncompleteRoots {
            partialReason = "non_tmux_terminal_tabs_may_not_be_tracked"
        } else {
            partialReason = nil
        }

        let roundedCPU = hasCPU ? (totalCPU * 10.0).rounded() / 10.0 : nil
        return CLIWorkstreamResources(
            cpuPercent: roundedCPU,
            cpuScale: "single_core_100",
            sampleIntervalMs: sample.sampleIntervalMs,
            rssBytes: totalRSS,
            processCount: processes.count,
            processes: processes.sorted { $0.rssBytes > $1.rssBytes },
            listeningPorts: portSet.sorted(),
            activeServices: activeServices.sorted { $0.port < $1.port },
            isPartialEstimate: isPartial,
            partialReason: partialReason
        )
    }

    static func isEditorProcessName(_ name: String) -> Bool {
        editorProcessNames.contains(name.lowercased())
    }

    private static func classifyProcessCategory(name: String, hasListeningPorts: Bool, isRootShell: Bool, isKnownAgentPID: Bool = false) -> String {
        let lower = name.lowercased()
        if hasListeningPorts { return "server" }
        if isKnownAgentPID { return "agent" }
        if editorProcessNames.contains(lower) { return "editor" }
        if agentBinaryNames.contains(lower) { return "agent" }
        if isRootShell || idleShellNames.contains(lower) { return "shell" }
        return "worker"
    }

    private static func isUsefulProcess(name: String, category: String) -> Bool {
        switch category {
        case "server", "editor":
            return true
        case "shell", "agent":
            return false
        default:
            let lower = name.lowercased()
            // Ignore harmless utility/sleep helpers unless explicitly listening on a port
            if ["cat", "tail", "tee", "less", "more", "caffeinate", "ssh-agent"].contains(lower) {
                return false
            }
            return true
        }
    }

    // MARK: - System Memory Pressure

    static func systemMemoryPressure(now: Date = Date()) -> CLISystemMemoryPressure {
        var totalMem: UInt64 = 0
        var memSize = MemoryLayout<UInt64>.size
        _ = sysctlbyname("hw.memsize", &totalMem, &memSize, nil, 0)

        var pressureRaw: Int32 = 1
        var pressureSize = MemoryLayout<Int32>.size
        let pressureOK = sysctlbyname("kern.memorystatus_vm_pressure_level", &pressureRaw, &pressureSize, nil, 0) == 0
        let level: String
        if pressureOK {
            switch pressureRaw {
            case 1: level = "normal"
            case 2: level = "warning"
            case 4: level = "critical"
            default: level = "unknown(\(pressureRaw))"
            }
        } else {
            level = "unknown"
        }

        var usedBytes: UInt64?
        var vmStats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &vmStats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, intPtr, &count)
            }
        }
        if kr == KERN_SUCCESS {
            var hostPageSize: vm_size_t = 0
            host_page_size(mach_host_self(), &hostPageSize)
            let pageSize = UInt64(hostPageSize > 0 ? hostPageSize : vm_size_t(getpagesize()))
            let active = UInt64(vmStats.active_count)
            let wired = UInt64(vmStats.wire_count)
            let compressed = UInt64(vmStats.compressor_page_count)
            usedBytes = (active + wired + compressed) * pageSize
        }

        var swap = xsw_usage()
        var swapSize = MemoryLayout<xsw_usage>.size
        let swapOK = sysctlbyname("vm.swapusage", &swap, &swapSize, nil, 0) == 0

        return CLISystemMemoryPressure(
            level: level,
            totalBytes: totalMem,
            usedBytes: usedBytes,
            swapUsedBytes: swapOK ? swap.xsu_used : nil,
            swapTotalBytes: swapOK ? swap.xsu_total : nil,
            sampledAt: now
        )
    }

    // MARK: - Optional mac-torn Status (Read-Only)

    static func readMacTornStatus(
        executablePath: String? = nil,
        now: Date = Date(),
        timeout: TimeInterval = 1
    ) -> CLIMacTornStatus? {
        let candidate = executablePath
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin/mac-torn").path
        guard FileManager.default.isExecutableFile(atPath: candidate) else {
            return nil
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: candidate)
        process.arguments = ["status"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        let exitSem = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exitSem.signal() }

        do {
            try process.run()
        } catch {
            return CLIMacTornStatus(available: false, summary: nil, queueDepth: nil, isHeld: nil, sampledAt: now)
        }

        if exitSem.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            return CLIMacTornStatus(available: true, summary: "timeout", queueDepth: nil, isHeld: nil, sampledAt: now)
        }

        guard process.terminationStatus == 0,
              let data = try? pipe.fileHandleForReading.readToEnd(),
              let raw = String(data: data, encoding: .utf8)
        else {
            return CLIMacTornStatus(available: true, summary: nil, queueDepth: nil, isHeld: nil, sampledAt: now)
        }

        let lines = raw.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let firstLine = lines.first
        let queueDepth = lines.filter { $0.hasPrefix("cua ") || $0.hasPrefix("queue ") }.count
        let isHeld = lines.contains { $0.lowercased().contains("hold") || $0.lowercased().contains("retingut") }
        return CLIMacTornStatus(
            available: true,
            summary: firstLine,
            queueDepth: queueDepth,
            isHeld: isHeld,
            sampledAt: now
        )
    }

    // MARK: - Low-level libproc helpers

    private static func snapshotProcesses() -> [Int32: ProcessSnapshotEntry] {
        let byteCount = proc_listallpids(nil, 0)
        guard byteCount > 0 else { return [:] }
        let capacity = Int(byteCount) + 64
        var pids = [Int32](repeating: 0, count: capacity)
        let actualCount = pids.withUnsafeMutableBytes { buf in
            proc_listallpids(buf.baseAddress, Int32(buf.count))
        }
        guard actualCount > 0 else { return [:] }

        var result: [Int32: ProcessSnapshotEntry] = [:]
        result.reserveCapacity(Int(actualCount))

        let bsdSize = Int32(MemoryLayout<proc_bsdinfo>.size)
        let taskSize = Int32(MemoryLayout<proc_taskinfo>.size)

        for pid in pids.prefix(Int(actualCount)) where pid > 0 {
            var bsd = proc_bsdinfo()
            let gotBSD = withUnsafeMutablePointer(to: &bsd) { ptr in
                proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, ptr, bsdSize)
            }
            guard gotBSD == bsdSize else { continue }

            let name = withUnsafeBytes(of: bsd.pbi_comm) { raw -> String in
                let bytes = raw.prefix { $0 != 0 }
                return String(decoding: bytes, as: UTF8.self)
            }
            let startedAt = Date(
                timeIntervalSince1970: TimeInterval(bsd.pbi_start_tvsec) + TimeInterval(bsd.pbi_start_tvusec) / 1_000_000.0
            )

            var task = proc_taskinfo()
            let gotTask = withUnsafeMutablePointer(to: &task) { ptr in
                proc_pidinfo(pid, PROC_PIDTASKINFO, 0, ptr, taskSize)
            }
            let rssBytes: UInt64 = (gotTask == taskSize) ? task.pti_resident_size : 0
            let cpuNs: UInt64 = (gotTask == taskSize) ? (task.pti_total_user &+ task.pti_total_system) : 0

            result[pid] = ProcessSnapshotEntry(
                pid: pid,
                ppid: Int32(bsd.pbi_ppid),
                name: name,
                rssBytes: rssBytes,
                cpuTimeNs: cpuNs,
                startedAt: startedAt
            )
        }
        return result
    }

    static func listeningTCPPorts(for pid: Int32) -> [Int] {
        let bufferSize = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard bufferSize > 0 else { return [] }
        let fdSize = MemoryLayout<proc_fdinfo>.size
        let count = Int(bufferSize) / fdSize
        var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: count)
        let actualSize = fds.withUnsafeMutableBytes { buf in
            proc_pidinfo(pid, PROC_PIDLISTFDS, 0, buf.baseAddress, bufferSize)
        }
        guard actualSize > 0 else { return [] }

        let actualCount = Int(actualSize) / fdSize
        var ports = Set<Int>()
        let sockSize = Int32(MemoryLayout<socket_fdinfo>.size)

        for i in 0 ..< actualCount {
            let fdInfo = fds[i]
            guard fdInfo.proc_fdtype == PROX_FDTYPE_SOCKET else { continue }
            var sockInfo = socket_fdinfo()
            let got = withUnsafeMutablePointer(to: &sockInfo) { ptr in
                proc_pidfdinfo(pid, fdInfo.proc_fd, PROC_PIDFDSOCKETINFO, ptr, sockSize)
            }
            guard got == sockSize else { continue }
            let proto = sockInfo.psi.soi_kind
            guard proto == SOCKINFO_TCP else { continue }
            let state = sockInfo.psi.soi_proto.pri_tcp.tcpsi_state
            guard state == TSI_S_LISTEN else { continue }
            let localPortRaw = sockInfo.psi.soi_proto.pri_tcp.tcpsi_ini.insi_lport
            let port = Int(UInt16(bigEndian: UInt16(truncatingIfNeeded: localPortRaw)))
            if port > 0 {
                ports.insert(port)
            }
        }
        return ports.sorted()
    }
}
