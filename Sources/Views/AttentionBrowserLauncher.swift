// ABOUTME: Opens the user's regular browser alongside the floating Attention bar.
// ABOUTME: Launch Services chooses the profile. Dockyard never reads browser data.

import SwiftUI

enum AttentionBrowserDestination {
    case current, youtube, x

    var url: URL? {
        switch self {
        case .current: nil
        case .youtube: URL(string: "https://www.youtube.com/")
        case .x: URL(string: "https://x.com/")
        }
    }

    /// Opening the application without a URL keeps the current browser tab.
    @MainActor
    func open(in applicationURL: URL) async throws {
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = false
        if let url {
            _ = try await NSWorkspace.shared.open([url], withApplicationAt: applicationURL, configuration: config)
        } else {
            _ = try await NSWorkspace.shared.openApplication(at: applicationURL, configuration: config)
        }
    }
}

struct AttentionBrowserLauncher: View {
    let waiting: [AttentionWorkstream]
    @EnvironmentObject private var surfaceCache: TerminalSurfaceCache
    @EnvironmentObject private var appEnv: AppEnvironment
    @ObservedObject private var panel = AttentionPanelController.shared
    @AppStorage("dockyard.attentionBrowser") private var preferredBrowser = ""
    @State private var systemBrowser: AppInfo?
    @State private var launchFailed = false

    static func browser(
        preferredID: String, installed: [AppInfo], system: AppInfo?
    ) -> AppInfo? {
        if let preferred = installed.first(where: { $0.bundleID == preferredID }) { return preferred }
        guard let system else { return installed.first }
        return installed.first { $0.bundleID == system.bundleID } ?? system
    }

    var body: some View {
        HStack(spacing: 8) {
            Button {
                if panel.isPresented { panel.dismiss() } else { showBar() }
            } label: {
                Label(panel.isPresented ? "Hide floating bar" : "Floating bar",
                      systemImage: panel.isPresented ? "rectangle.on.rectangle.slash" : "rectangle.on.rectangle")
            }
            .help("Keep waiting agents above other apps")
            .tourAnchor(.attentionBar)

            if let browser = Self.browser(preferredID: preferredBrowser, installed: appEnv.installedBrowsers, system: systemBrowser) {
                Menu {
                    Button("YouTube") { open(.youtube, in: browser) }
                    Button("X") { open(.x, in: browser) }
                    Divider()
                    Menu("Browser") {
                        Picker("Browser", selection: $preferredBrowser) {
                            Text("System Default").tag("")
                            ForEach(appEnv.installedBrowsers) { app in
                                Text(verbatim: app.name).tag(app.bundleID)
                            }
                        }
                        .pickerStyle(.inline)
                    }
                } label: {
                    HStack(spacing: 5) {
                        if let icon = browser.icon {
                            Image(nsImage: icon)
                                .resizable()
                                .frame(width: 20, height: 20)
                        }
                        Text("Open \(browser.name)")
                    }
                } primaryAction: {
                    open(.current, in: browser)
                }
                .fixedSize()
                .help("Open the browser with the floating Attention bar")
                .tourAnchor(.attentionBrowser)
            }
        }
        .controlSize(.large)
        .onAppear {
            if let url = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com/")!),
               let id = Bundle(url: url)?.bundleIdentifier
            {
                systemBrowser = AppInfo(name: url.deletingPathExtension().lastPathComponent, bundleID: id)
            }
        }
        .alert("Couldn’t open the browser", isPresented: $launchFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Choose another browser from the menu or open your browser directly. The floating bar will stay available.")
        }
    }

    private func showBar() {
        panel.show(waiting, cache: surfaceCache)
    }

    private func open(_ destination: AttentionBrowserDestination, in browser: AppInfo) {
        showBar()
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: browser.bundleID) else {
            launchFailed = true
            return
        }
        Task {
            do {
                try await destination.open(in: appURL)
            } catch {
                launchFailed = true
            }
        }
    }
}
