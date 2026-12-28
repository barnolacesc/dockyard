// ABOUTME: A passive Mobile Companion walkthrough. These steps never open a session or change its state.

import Foundation

enum CompanionContinuityFlow {
    static let id = "companion-continuity"

    @MainActor
    static func make() -> TourFlow {
        TourFlow(id: id, steps: [
            TourStep(
                id: "resume",
                anchor: .selectedWorkstreamRow,
                titleKey: "Continue in the same workstream",
                bodyKey: "Select a workstream on the Mac. The first time you open Mobile Companion, it can pick up that task. Later visits restore your last view on the phone.",
                advance: .manual
            ),
            TourStep(
                id: "alerts",
                anchor: nil,
                titleKey: "Decide which alerts you want",
                bodyKey: "Open Commands on your phone to mute a workstream on both devices or mark it as read. Reading a request leaves it waiting for your answer.",
                advance: .manual
            ),
        ])
    }
}
