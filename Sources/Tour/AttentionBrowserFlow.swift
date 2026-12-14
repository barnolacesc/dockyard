// ABOUTME: Introduces the floating Attention bar without visiting a site or interacting with an agent.

import Foundation

enum AttentionBrowserFlow {
    static let id = "floating-attention"

    static func make() -> TourFlow {
        TourFlow(id: id, steps: [
            TourStep(
                id: "browse",
                anchor: .attentionBrowser,
                titleKey: "Use your own browser",
                bodyKey: "Open your regular browser with the floating bar. Use the menu to open YouTube or X, or choose another browser.",
                advance: .manual
            ),
            TourStep(
                id: "reply",
                anchor: .attentionBar,
                titleKey: "Reply from any app",
                bodyKey: "Show just the bar to stay in the app of your choice. Drag it into place and select a waiting agent to reply. The preview closes when the agent resumes.",
                advance: .manual
            ),
        ])
    }
}
