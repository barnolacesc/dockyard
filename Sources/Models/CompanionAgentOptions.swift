// ABOUTME: Supplies installed Coding Agents and model choices to the paired Companion.
// ABOUTME: Only local model identifiers and labels leave the Mac, never provider configuration.

import Foundation

struct CompanionAgentOptions: Encodable, Sendable {
    struct Agent: Encodable, Sendable {
        let id: String
        let name: String
        let models: [Model]
    }

    struct Model: Encodable, Equatable, Sendable {
        let id: String
        let name: String
    }

    let defaultAgent: String
    let agents: [Agent]

    init(tools: ToolStatus, preferredAgent: String, codexCache: URL = defaultCodexCache) {
        defaultAgent = tools.resolvedCodingCLI(storedValue: preferredAgent).rawValue
        agents = CodingCLI.allCases.compactMap { cli in
            guard tools.status(for: cli).isInstalled else { return nil }
            let models: [Model]
            switch cli {
            case .claude:
                // The CLI resolves aliases against the user's plan and provider.
                models = ["Sonnet", "Opus", "Haiku"].map { Model(id: $0.lowercased(), name: "Claude " + $0) }
            case .codex:
                models = Self.codexModels(from: codexCache)
            case .agy, .opencode, .pi:
                // Provider-specific IDs can be entered without launching a CLI to enumerate them.
                models = []
            }
            return Agent(id: cli.rawValue, name: cli.displayName, models: models)
        }
    }

    private static var defaultCodexCache: URL {
        let root = ProcessInfo.processInfo.environment["CODEX_HOME"].flatMap { path in
            path.isEmpty ? nil : URL(fileURLWithPath: path, isDirectory: true)
        } ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")
        return root.appendingPathComponent("models_cache.json")
    }

    private static func codexModels(from file: URL) -> [Model] {
        struct Catalog: Decodable {
            struct Entry: Decodable {
                let slug: String
                let display_name: String?
                let visibility: String?
            }
            let models: [Entry]
        }
        let limit = 4 * 1024 * 1024
        guard let info = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              info.isRegularFile == true, let size = info.fileSize, size <= limit,
              let data = try? Data(contentsOf: file), data.count <= limit,
              let catalog = try? JSONDecoder().decode(Catalog.self, from: data)
        else { return [] }
        var seen = Set<String>()
        return catalog.models.compactMap { entry in
            guard entry.visibility == "list", CodingCLI.isValidModelID(entry.slug),
                  seen.insert(entry.slug).inserted else { return nil }
            let label = entry.display_name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return Model(id: entry.slug, name: label.isEmpty ? entry.slug : String(label.prefix(100)))
        }
    }
}
