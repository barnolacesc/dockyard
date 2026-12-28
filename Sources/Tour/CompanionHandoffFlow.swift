// ABOUTME: A passive Mobile Companion walkthrough. These steps never open a session or change its state.

import Foundation

enum CompanionHandoffFlow {
    static let id = "companion-handoff"

    @MainActor
    static func make() -> TourFlow {
        TourFlow(id: id, steps: [
            TourStep(
                id: "request",
                anchor: nil,
                titleKey: "Request temporary control",
                bodyKey: "Open the task’s Agent Browser in Mobile Companion. With a fresh screenshot, tap Request control. The agent keeps control until you approve.",
                advance: .manual
            ),
            TourStep(
                id: "approve",
                anchor: .workspaceTabBar,
                titleKey: "Check the code on your Mac",
                bodyKey: "On the Mac, check the project, workstream and port. If you trust the page and the six characters match your phone, choose Allow control.",
                advance: .manual
            ),
            TourStep(
                id: "return",
                anchor: nil,
                titleKey: "Hand the browser back",
                bodyKey: "Refresh before each scroll or supported tap. When you finish, choose Return to agent on either device. The same browser tab stays open.",
                advance: .manual
            ),
        ])
    }
}
