// ABOUTME: Local consent and immediate take-back for the paired phone's Agent Browser.
// ABOUTME: Visible across workstreams so a background tab never hides a pending request.

import AppKit
import SwiftUI

struct CompanionBrowserControlBar: View {
    let projects: [Project]
    @ObservedObject private var control = BrowserBridge.browserControl
    @State private var staleRequest = false

    var body: some View {
        VStack(spacing: 0) {
            if staleRequest {
                HStack {
                    Text("The browser or request changed. Ask the phone to refresh.")
                    Spacer()
                    Button("Dismiss") { staleRequest = false }
                }
                .padding(12)
                Divider()
            }
            if control.notices.count > 1 {
                ScrollView { requests }.frame(maxHeight: 224)
            } else {
                requests
            }
        }
        .background(.bar)
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.willSleepNotification)) { _ in
            control.invalidateAll()
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.sessionDidResignActiveNotification)) { _ in
            control.invalidateAll()
        }
    }

    private var requests: some View {
        ForEach(control.notices.values.sorted { $0.expiresAt < $1.expiresAt }) { notice in
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "iphone")
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        details(notice)
                            .frame(minWidth: 320, idealWidth: 380, maxWidth: .infinity, alignment: .leading)
                        actions(notice).fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        details(notice)
                        actions(notice).frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }
            }
            .padding(12)
            Divider()
        }
    }

    private func details(_ notice: CompanionBrowserControl.Notice) -> some View {
        let name = name(for: notice.workstreamID)
        return VStack(alignment: .leading, spacing: 4) {
            if notice.remaining == nil {
                Text("Phone requesting control · Agent in control").font(.headline)
            } else {
                Text("Phone in control of Agent Browser").font(.headline)
            }
            Text(verbatim: name)
                .font(.subheadline)
                .lineLimit(2)
                .truncationMode(.middle)
                .help(name)
            // These are the values the user must compare before granting control.
            Text(verbatim: "localhost:\(notice.port) · \(notice.code)")
                .font(.system(.subheadline, design: .monospaced).weight(.medium))
                .fixedSize(horizontal: true, vertical: false)
            if let remaining = notice.remaining {
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    let seconds = max(0, ContinuousClock.now.duration(to: notice.expiresAt).components.seconds)
                    Text(String(
                        format: NSLocalizedString("%lld actions left · %lld s", comment: "Phone browser limits"),
                        Int64(remaining), seconds
                    ))
                    .monospacedDigit()
                }
            } else {
                Text("Match the code on the phone. Allow scrolling and limited taps for up to 2 minutes or 20 actions.")
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("External tools can still interact with this tab.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func actions(_ notice: CompanionBrowserControl.Notice) -> some View {
        HStack(spacing: 12) {
            if notice.remaining == nil {
                Button("Deny") { decide(.deny, notice) }
                Button("Allow control") { decide(.approve, notice) }
                    .buttonStyle(.borderedProminent)
            } else {
                Button("Return to agent") { decide(.reclaim, notice) }
                    .buttonStyle(.borderedProminent)
            }
        }
    }

    private func name(for id: UUID) -> String {
        for project in projects {
            if let workstream = project.workstreams.first(where: { $0.id == id }) {
                return project.name + " / " + workstream.name
            }
        }
        return id.uuidString
    }

    private func decide(_ decision: CompanionBrowserControl.Machine.MacDecision, _ notice: CompanionBrowserControl.Notice) {
        staleRequest = false
        Task {
            do {
                try await control.decide(decision, notice: notice)
            } catch {
                staleRequest = true
            }
        }
    }
}

struct AgentBrowserOwnerLabel: View {
    let workstreamID: UUID
    @ObservedObject private var control = BrowserBridge.browserControl

    var body: some View {
        if control.notices[workstreamID] == nil {
            Label("Agent in control", systemImage: "cursorarrow")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .background(.bar)
        }
    }
}
