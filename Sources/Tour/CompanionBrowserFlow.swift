// ABOUTME: A passive Mobile Companion walkthrough. These steps never open a session or change its state.

import Foundation

enum CompanionBrowserFlow {
    static let id = "companion-browser"

    @MainActor
    static func make() -> TourFlow {
        TourFlow(id: id, steps: [
            TourStep(
                id: "launch",
                anchor: .workspaceTabBar,
                titleKey: "Open one Agent Browser on your Mac",
                bodyKey: "Start your local site, then choose New Agent Browser in this workstream. Keep the original Chromium tab selected.",
                advance: .manual
            ),
            TourStep(
                id: "view",
                anchor: nil,
                titleKey: "Check the same task on your phone",
                bodyKey: "In Mobile Companion, tap Browser to request a screenshot. Tap Refresh for a new one. Your regular Browser tabs stay on the Mac.",
                advance: .manual
            ),
            TourStep(
                id: "refresh",
                anchor: nil,
                titleKey: "Check the capture time",
                bodyKey: "Recent navigation appears below the image. If the connection drops, reconnect and refresh before relying on the preview.",
                advance: .manual
            ),
        ])
    }
}
