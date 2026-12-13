// ABOUTME: Predefined and user-customizable quick prompts for the Mobile Companion PWA.
// ABOUTME: Persisted in UserDefaults and synced live between Dockyard Desktop Settings and connected phones.

import Foundation

/// Curated icon keys shared between the macOS Settings UI (SF Symbols) and the Mobile Companion PWA (inline SVGs).
enum CompanionQuickPromptIcon: String, CaseIterable, Identifiable, Codable, Sendable {
    case play
    case zap
    case list
    case sparkles
    case flask
    case diff
    case wrench
    case git
    case message

    var id: String { rawValue }

    var sfSymbolName: String {
        switch self {
        case .play: "play.fill"
        case .zap: "bolt.fill"
        case .list: "list.bullet.rectangle.portrait"
        case .sparkles: "sparkles"
        case .flask: "flask.fill"
        case .diff: "doc.text.magnifyingglass"
        case .wrench: "wrench.and.screwdriver.fill"
        case .git: "arrow.triangle.branch"
        case .message: "text.bubble.fill"
        }
    }

    static func normalized(_ raw: String?) -> CompanionQuickPromptIcon {
        guard let raw, let parsed = CompanionQuickPromptIcon(rawValue: raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) else {
            return .message
        }
        return parsed
    }
}

/// A single one-tap command/prompt preset shown in the Mobile Companion PWA.
struct CompanionQuickPrompt: Codable, Identifiable, Equatable, Sendable {
    var id: UUID
    var title: String
    var prompt: String
    var icon: String

    init(
        id: UUID = UUID(),
        title: String,
        prompt: String,
        icon: String = CompanionQuickPromptIcon.message.rawValue
    ) {
        self.id = id
        self.title = title
        self.prompt = prompt
        self.icon = CompanionQuickPromptIcon.normalized(icon).rawValue
    }

    var resolvedIcon: CompanionQuickPromptIcon {
        CompanionQuickPromptIcon.normalized(icon)
    }

    func toDictionary() -> [String: Any] {
        [
            "id": id.uuidString.lowercased(),
            "title": title,
            "prompt": prompt,
            "icon": resolvedIcon.rawValue,
        ]
    }
}

/// Persistence, validation, and default presets for Mobile Companion quick prompts.
enum CompanionQuickPromptStore {
    static let storageKey = "dockyard.companionQuickPrompts"
    static let maxPrompts = 30
    static let maxTitleLength = 40
    static let maxPromptLength = 2000

    /// Built-in high-frequency prompts ready out of the box on mobile.
    static let defaultPrompts: [CompanionQuickPrompt] = [
        CompanionQuickPrompt(
            id: UUID(uuidString: "9E6A4E10-2A3B-4B7C-8D11-000000000001")!,
            title: "Continue",
            prompt: "Continue.",
            icon: CompanionQuickPromptIcon.play.rawValue
        ),
        CompanionQuickPrompt(
            id: UUID(uuidString: "9E6A4E10-2A3B-4B7C-8D11-000000000002")!,
            title: "TL;DR",
            prompt: "Give me a concise TL;DR of what you just did and the current status in 3-5 bullet points.",
            icon: CompanionQuickPromptIcon.zap.rawValue
        ),
        CompanionQuickPrompt(
            id: UUID(uuidString: "9E6A4E10-2A3B-4B7C-8D11-000000000003")!,
            title: "Recap",
            prompt: "What are we working on? Give me a quick recap of what is done and what is next.",
            icon: CompanionQuickPromptIcon.list.rawValue
        ),
        CompanionQuickPrompt(
            id: UUID(uuidString: "9E6A4E10-2A3B-4B7C-8D11-000000000004")!,
            title: "ELI5",
            prompt: "Explain what you just changed or proposed like I'm five, avoiding jargon.",
            icon: CompanionQuickPromptIcon.sparkles.rawValue
        ),
        CompanionQuickPrompt(
            id: UUID(uuidString: "9E6A4E10-2A3B-4B7C-8D11-000000000005")!,
            title: "Run tests",
            prompt: "Run the relevant tests and summarize the results.",
            icon: CompanionQuickPromptIcon.flask.rawValue
        ),
        CompanionQuickPrompt(
            id: UUID(uuidString: "9E6A4E10-2A3B-4B7C-8D11-000000000006")!,
            title: "Review diff",
            prompt: "Summarize the git diff so far and highlight any risks or edge cases.",
            icon: CompanionQuickPromptIcon.diff.rawValue
        ),
        CompanionQuickPrompt(
            id: UUID(uuidString: "9E6A4E10-2A3B-4B7C-8D11-000000000007")!,
            title: "Fix errors",
            prompt: "Investigate the latest error or failure and fix it.",
            icon: CompanionQuickPromptIcon.wrench.rawValue
        ),
        CompanionQuickPrompt(
            id: UUID(uuidString: "9E6A4E10-2A3B-4B7C-8D11-000000000008")!,
            title: "Commit",
            prompt: "Stage and commit our current changes with a clear Conventional Commit message.",
            icon: CompanionQuickPromptIcon.git.rawValue
        ),
    ]

    static func load(defaults: UserDefaults = .standard) -> [CompanionQuickPrompt] {
        guard let data = defaults.data(forKey: storageKey) else {
            return defaultPrompts
        }
        guard let decoded = try? JSONDecoder().decode([CompanionQuickPrompt].self, from: data) else {
            return defaultPrompts
        }
        return decoded
    }

    @discardableResult
    static func save(_ prompts: [CompanionQuickPrompt], defaults: UserDefaults = .standard) -> [CompanionQuickPrompt] {
        let sanitized = sanitize(prompts)
        if let data = try? JSONEncoder().encode(sanitized) {
            defaults.set(data, forKey: storageKey)
        }
        NotificationCenter.default.post(name: .companionQuickPromptsChanged, object: nil)
        return sanitized
    }

    @discardableResult
    static func resetToDefaults(defaults: UserDefaults = .standard) -> [CompanionQuickPrompt] {
        defaults.removeObject(forKey: storageKey)
        NotificationCenter.default.post(name: .companionQuickPromptsChanged, object: nil)
        return defaultPrompts
    }

    static func sanitize(_ prompts: [CompanionQuickPrompt]) -> [CompanionQuickPrompt] {
        var seenIDs = Set<UUID>()
        var result: [CompanionQuickPrompt] = []
        result.reserveCapacity(min(prompts.count, maxPrompts))

        for item in prompts {
            let cleanTitle = item.title
                .replacingOccurrences(of: "\r\n", with: " ")
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanPrompt = item.prompt.trimmingCharacters(in: .whitespacesAndNewlines)

            guard !cleanTitle.isEmpty, !cleanPrompt.isEmpty else { continue }

            let clampedTitle = String(cleanTitle.prefix(maxTitleLength))
            let clampedPrompt = String(cleanPrompt.prefix(maxPromptLength))
            let uniqueID = seenIDs.contains(item.id) ? UUID() : item.id
            seenIDs.insert(uniqueID)

            result.append(
                CompanionQuickPrompt(
                    id: uniqueID,
                    title: clampedTitle,
                    prompt: clampedPrompt,
                    icon: CompanionQuickPromptIcon.normalized(item.icon).rawValue
                )
            )
            if result.count >= maxPrompts {
                break
            }
        }
        return result
    }

    static func serializedList(defaults: UserDefaults = .standard) -> [[String: Any]] {
        load(defaults: defaults).map { $0.toDictionary() }
    }
}

extension Notification.Name {
    static let companionQuickPromptsChanged = Notification.Name("dockyard.companionQuickPromptsChanged")
}
