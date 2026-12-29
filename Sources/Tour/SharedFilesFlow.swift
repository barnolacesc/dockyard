// ABOUTME: A passive walkthrough. Starting this tour never inspects a repository or switches tasks.

import Foundation

enum SharedFilesFlow {
    static let id = "shared-files"

    static func make() -> TourFlow {
        TourFlow(id: id, steps: [
            TourStep(
                id: "compare", anchor: nil,
                titleKey: "Compare active workstreams",
                bodyKey: "Open a project with at least two active workstreams. Under Shared files, choose Compare workstreams to check changes in Git and on disk.",
                advance: .manual
            ),
            TourStep(
                id: "coordinate", anchor: nil,
                titleKey: "Decide what to review first",
                bodyKey: "Check the base branch and shared paths. Choose either task to open it. Edits to different lines can share a path without conflicting.",
                advance: .manual
            ),
            TourStep(
                id: "mute", anchor: nil,
                titleKey: "Set a pair aside",
                bodyKey: "Choose Mute pair to move it below the other matches. It returns when the shared paths or base change, or when Dockyard restarts.",
                advance: .manual
            ),
        ])
    }
}
