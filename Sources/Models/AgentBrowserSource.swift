// ABOUTME: Binds a read-only browser request to Dockyard's live Agent Browser surface.
// ABOUTME: Terminal Browser shares a Chromium process across workstreams. A URL alone cannot identify a tab.

import CryptoKit
import Darwin
import Foundation

extension BrowserBridge {
    /// The persisted BrowserBridge.State belongs to the human's WKWebView.
    /// Never read it (or create a view) to satisfy an Agent Browser request.
    static func agentBrowserSource(for workstreamID: UUID, executable: String?) throws -> AgentBrowserSource {
        guard LiveDockyardRuntimeBridge.shared.currentProjects().contains(where: { project in
            project.workstreams.contains { $0.id == workstreamID }
        }) else { throw BrowserPreviewError.workstreamMissing }

        let cache = TerminalSurfaceCache.shared
        let tabs = cache?.restoreTabSnapshot(for: workstreamID)?.tabs ?? []
        return try AgentBrowserSource.selectSurface(for: workstreamID, executable: executable, tabs: tabs) {
            cache?.isLiveBrowserSurface($0, in: workstreamID) == true
        }
    }
}

/// A surface can be replaced under the same saved tab UUID. Pin the launch
/// and expected preview as well as the tab while waiting for Chromium.
struct AgentBrowserSurface: Equatable {
    let source: AgentBrowserSource
    let createdAt: Date
    let previewPort: Int
}

struct AgentBrowserSource: Equatable {
    let workstreamID: UUID
    let surfaceID: UUID
    let executable: String

    static func selectSurface(
        for workstreamID: UUID, executable: String?, tabs: [WorkspaceTab], isLive: (UUID) -> Bool
    ) throws -> Self {
        guard let executable else { throw BrowserPreviewError.notInstalled }
        let surfaces = tabs.compactMap { tab -> UUID? in
            guard case let .agentBrowser(id) = tab, isLive(id) else { return nil }
            return id
        }
        guard let surfaceID = surfaces.first else {
            for case .browser in tabs {
                throw BrowserPreviewError.embeddedOnly
            }
            throw BrowserPreviewError.notOpen
        }
        guard surfaces.count == 1 else { throw BrowserPreviewError.ambiguous }
        return AgentBrowserSource(workstreamID: workstreamID, surfaceID: surfaceID, executable: executable)
    }

    /// The foreground 'open' client owns the PTY. The registry PID is the shared
    /// daemon, which may have inherited the environment of a different tab.
    struct Client: Equatable {
        let pid: Int32
        let tty: String
        let startedAt: Date
        let previewPort: Int
    }

    /// Validate the OS-reported executable before requesting argv and the
    /// surface marker, including when a stale registry PID has been reused.
    private static func browserCommand(pid: Int32, binary: String) -> ProcessCommandInfo? {
        // Darwin's PROC_PIDPATHINFO_MAXSIZE macro isn't imported into Swift.
        var path = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = path.withUnsafeMutableBytes { proc_pidpath(pid, $0.baseAddress, UInt32($0.count)) }
        guard length > 0, path.prefix(while: { $0 != 0 }).elementsEqual(binary.utf8),
              let command = TerminalAgentDetector.commandInfo(pid: pid), command.execPath == binary
        else { return nil }
        return command
    }

    func launchPort(_ command: ProcessCommandInfo, script: String) -> Int? {
        guard command.surfaceID == surfaceID,
              command.arguments.dropLast().suffix(2).elementsEqual([script, "open"]),
              let initialURL = command.arguments.last else { return nil }
        return Self.localPort(initialURL)
    }

    private func liveClient(binary: String, script: String) throws -> Client {
        let processes = TerminalAgentDetector.listAllProcesses()
        let owner = getpid()
        let parents = Dictionary(processes.map { ($0.kp_proc.p_pid, $0.kp_eproc.e_ppid) }, uniquingKeysWith: { first, _ in first })
        let clients = processes.compactMap { process -> Client? in
            let pid = process.kp_proc.p_pid
            let info = process.kp_eproc
            guard info.e_tdev != -1, info.e_pgid == info.e_tpgid else { return nil }
            var parent = info.e_ppid
            for _ in 0 ..< 16 {
                if parent <= 1 || parent == owner { break }
                parent = parents[parent] ?? 0
            }
            guard parent == owner,
                  let command = Self.browserCommand(pid: pid, binary: binary),
                  let port = launchPort(command, script: script)
            else { return nil }
            var name = [CChar](repeating: 0, count: 64)
            guard devname_r(info.e_tdev, mode_t(S_IFCHR), &name, 64) != nil else { return nil }
            let tty = String(decoding: name.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            guard tty.hasPrefix("ttys"), let startedAt = RunStateStore.processStartDate(pid: pid) else { return nil }
            return Client(pid: pid, tty: "/dev/" + tty, startedAt: startedAt, previewPort: port)
        }
        guard clients.count == 1, let client = clients.first else { throw BrowserPreviewError.unverified }
        return client
    }

    /// Keep credentials, paths, query strings, fragments and even arbitrary
    /// hostnames out of the Companion payload. Only the launch port is shared.
    static func localPort(_ raw: String) -> Int? {
        guard raw.utf8.count <= 8192, let url = URLComponents(string: raw),
              let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = url.host?.lowercased(), ["localhost", "127.0.0.1", "[::1]"].contains(host),
              url.user == nil, url.password == nil, let port = url.port, (1 ... 65535).contains(port)
        else { return nil }
        return port
    }

    func resolve() throws -> AgentBrowserTarget {
        let root = URL(fileURLWithPath: executable).resolvingSymlinksInPath()
            .deletingLastPathComponent().deletingLastPathComponent()
        let binary = root.appendingPathComponent("electron/terminal-browser.app/Contents/MacOS/terminal-browser").path
        let client = try liveClient(binary: binary, script: root.appendingPathComponent("cli/dist/main.js").path)
        let database = TerminalBrowserRegistry.databaseURL(installRoot: root, dataHome: TerminalBrowserRegistry.dataHome)
        let instance = try TerminalBrowserRegistry.instance(for: client.tty, at: database)
        let target = try select(instance, client: client)
        guard let daemon = Self.browserCommand(pid: target.daemonPID, binary: binary),
              daemon.arguments.contains(root.appendingPathComponent("browser/dist/main.js").path),
              daemon.arguments.contains("--daemon"),
              SystemMetricsCollector.listeningTCPPorts(for: target.daemonPID).contains(target.debugPort)
        else { throw BrowserPreviewError.unverified }
        return target
    }

    func select(_ browser: TerminalBrowserRegistry.Instance, client: Client) throws -> AgentBrowserTarget {
        let keyPrefix = "\(browser.pid)-"
        guard browser.startedAt >= client.startedAt, browser.startedAt <= Date(),
              browser.pid > 1, (1024 ... 65535).contains(browser.debugPort),
              browser.debugPort != client.previewPort, browser.key.utf8.count <= 32, browser.key.hasPrefix(keyPrefix),
              let sequence = UInt32(browser.key.dropFirst(keyPrefix.count)), sequence > 0
        else { throw BrowserPreviewError.unverified }

        // Tab IDs start at 1 and are never reused within a Terminal Browser session.
        // Never follow a popup, the new active tab or a second tab at the same URL.
        let active = browser.tabs.filter(\.active)
        guard active.count == 1, let tab = active.first, tab.id == 1,
              browser.tabs.filter({ $0.id == 1 }).count == 1,
              let targetID = tab.targetId, targetID.utf8.count == 32, targetID.allSatisfy({ $0.isASCII && $0.isHexDigit }),
              browser.tabs.filter({ $0.targetId == targetID }).count == 1
        else { throw BrowserPreviewError.unverified }
        guard Self.localPort(tab.url) == client.previewPort else { throw BrowserPreviewError.outsidePreview }
        return AgentBrowserTarget(
            source: self, client: client, browserKey: browser.key, daemonPID: browser.pid,
            debugPort: browser.debugPort, tabID: tab.id, targetID: targetID,
            destination: AgentBrowserTarget.destinationID(tab.url)
        )
    }
}

/// Native session identity. Re-resolve and compare around every operation.
/// Deliberately not Codable. Neither CDP coordinates nor a control handle leave the Mac.
struct AgentBrowserTarget: Equatable {
    let source: AgentBrowserSource
    let client: AgentBrowserSource.Client
    let browserKey: String
    let daemonPID: Int32
    let debugPort: Int
    let tabID: Int
    let targetID: String

    /// Detect navigation even if the same tab, port and process remain active.
    /// The registry URL itself should never be part of a status response or log.
    private(set) var destination: Data?

    static func destinationID(_ url: String) -> Data {
        Data(SHA256.hash(data: Data(url.utf8)))
    }
}
