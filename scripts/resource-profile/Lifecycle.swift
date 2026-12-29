// ABOUTME: Isolated Ghostty cache and workstream switch probe launched by lifecycle.py.

import AppKit
import Darwin
@testable import Dockyard
import SwiftUI

private enum Failure: Error {
    case fixture, display, engine, mounted, memory, launch, ready, exited, activated
}

private let panelSize = NSSize(width: 800, height: 600)

private struct Selection: View {
    let view: TerminalView?

    var body: some View {
        if let view {
            TerminalSurfaceHost(size: panelSize, focus: .onAttach, resolve: { view })
                .id(view.surfaceID)
                .frame(width: panelSize.width, height: panelSize.height)
        } else {
            Color.clear
        }
    }
}

private struct Measurement: Encodable {
    let readyNS, shutdownNS, idleNS, cpuNS, footprintBytes, residentBytes: UInt64
    let switchesNS: [UInt64]
    let pressure: [String]
    let backingScale: CGFloat
}

private func now() -> UInt64 {
    clock_gettime_nsec_np(CLOCK_MONOTONIC)
}

private func memory() throws -> task_vm_info_data_t {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size)
    let status = withUnsafeMutablePointer(to: &info) { buffer in
        buffer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
        }
    }
    guard status == KERN_SUCCESS, info.phys_footprint > 0 else { throw Failure.memory }
    return info
}

@main @MainActor
private enum Lifecycle {
    private static var engine: ghostty_app_t?

    static func main() {
        do {
            let args = CommandLine.arguments
            guard args.count == 2, let count = Int(args[1]), [0, 1, 3, 10, 20].contains(count),
                  FileManager.default.fileExists(atPath: ".lifecycle-fixture")
            else { throw Failure.fixture }
            let result = try run(count)
            try FileHandle.standardOutput.write(JSONEncoder().encode(result))
        } catch {
            FileHandle.standardError.write(Data("Lifecycle probe failed: \(error)\n".utf8))
            exit(1)
        }
    }

    /// Ghostty calls the C entry points on worker threads. Only ticking needs the main actor.
    private nonisolated static func callbacks() -> ghostty_runtime_config_s {
        ghostty_runtime_config_s(
            userdata: nil, supports_selection_clipboard: false,
            wakeup_cb: { _ in
                DispatchQueue.main.async {
                    if let engine = Lifecycle.engine { ghostty_app_tick(engine) }
                }
            },
            action_cb: { _, _, _ in false }, read_clipboard_cb: { _, _, _ in false },
            confirm_read_clipboard_cb: { _, _, _, _ in }, write_clipboard_cb: { _, _, _, _, _ in },
            close_surface_cb: nil
        )
    }

    private static func run(_ count: Int) throws -> Measurement {
        NSApplication.shared.setActivationPolicy(.accessory)
        guard !NSScreen.screens.isEmpty else { throw Failure.display }
        let pressure = SystemMetricsCollector.systemMemoryPressure().level
        guard ghostty_init(UInt(CommandLine.argc), CommandLine.unsafeArgv) == GHOSTTY_SUCCESS,
              let config = ghostty_config_new()
        else { throw Failure.engine }
        defer { ghostty_config_free(config) }
        // Use built-in defaults only. Suppress actions, clipboard and notifications.
        ghostty_config_finalize(config)
        var runtime = callbacks()
        guard let app = ghostty_app_new(&runtime, config) else { throw Failure.engine }
        engine = app
        defer {
            engine = nil
            ghostty_app_free(app)
        }

        let cache = TerminalSurfaceCache()
        let rows = (0 ..< count).map { _ in (id: UUID(), workstream: UUID()) }
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: panelSize),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: Selection(view: nil))
        host.sizingOptions = []
        panel.contentView = host
        host.layoutSubtreeIfNeeded()
        defer {
            panel.contentView = nil
            for row in rows {
                cache.removeSurface(for: row.id)
            }
            panel.close()
        }

        func select(_ index: Int, creating: Bool) throws {
            let row = rows[index]
            guard creating || cache.hasSurface(for: row.id) else { throw Failure.mounted }
            // Ghostty uses exec -l. Start the script as a non-login shell with no inherited environment.
            let view = cache.surface(
                for: row.id, workstreamID: row.workstream, app: app,
                workingDirectory: FileManager.default.currentDirectoryPath,
                command: "/usr/bin/env -i /bin/sh ./.lifecycle-fixture \(index)", waitAfterCommand: false
            )
            guard let surface = view.surface, !ghostty_surface_process_exited(surface) else { throw Failure.launch }
            cache.updateOcclusion(visibleSurfaceIDs: [row.id])
            host.rootView = Selection(view: view)
            host.layoutSubtreeIfNeeded()
            let deadline = now() + 2_000_000_000
            while view.window !== panel || panel.firstResponder !== view || view.bounds.size != panelSize {
                guard now() < deadline else { throw Failure.mounted }
                _ = RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.001))
            }
        }

        for index in rows.indices {
            try select(index, creating: true)
        }
        let deadline = now() + 2_000_000_000
        while !rows.indices.allSatisfy({ FileManager.default.fileExists(atPath: "ready-\($0)") }) {
            guard now() < deadline else { throw Failure.ready }
            _ = RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.001))
        }
        let readyNS = now()
        var switches: [UInt64] = []
        if count > 1 {
            for index in 0 ..< 20 {
                let start = now()
                try select(index % count, creating: false)
                switches.append(now() - start)
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
            }
        }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.5))
        let start = now()
        let cpu = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 1))
        let cpuNS = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID) - cpu
        let idleNS = now() - start
        let info = try memory()
        guard !NSApp.isActive else { throw Failure.activated }
        guard TerminalView.surfaceRegistry.values.filter({ $0.window === panel }).count == min(count, 1)
        else { throw Failure.mounted }
        guard rows.allSatisfy({ cache.hasSurface(for: $0.id) }),
              TerminalView.surfaceRegistry.count == count,
              TerminalView.surfaceRegistry.keys.allSatisfy({ !ghostty_surface_process_exited($0) })
        else { throw Failure.exited }
        let levels = [pressure, SystemMetricsCollector.systemMemoryPressure().level]
        return Measurement(
            readyNS: readyNS, shutdownNS: now(), idleNS: idleNS, cpuNS: cpuNS,
            footprintBytes: info.phys_footprint, residentBytes: info.resident_size, switchesNS: switches,
            pressure: levels, backingScale: panel.backingScaleFactor
        )
    }
}
