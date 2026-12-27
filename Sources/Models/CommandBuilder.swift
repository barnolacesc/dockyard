// ABOUTME: Builds shell command strings with proper escaping.
// ABOUTME: Replaces ad-hoc string concatenation for claude/tmux commands.

import Foundation

struct CommandBuilder {
    private var parts: [String] = []

    init(_ executable: String) {
        parts.append(executable)
    }

    mutating func arg(_ value: String) {
        parts.append(value)
    }

    mutating func flag(_ name: String) {
        parts.append(name)
    }

    mutating func option(_ name: String, _ value: String) {
        parts.append(name)
        parts.append(Self.shellQuote(value))
    }

    mutating func selectModel(_ model: String?) {
        guard let model, CodingCLI.isValidModelID(model) else { return }
        option("--model", model)
    }

    mutating func quotedArg(_ value: String) {
        parts.append(Self.shellQuote(value))
    }

    var command: String {
        parts.joined(separator: " ")
    }

    static func loginCommand(_ command: String, shell: String = userShell) -> String {
        let shCommand = "exec /bin/sh -c \(shellQuote(command, forShell: shell))"
        return "\(shell) -lic \(shellQuote(shCommand, forShell: shell))"
    }

    /// Wrap two commands in a fallback using the user's login shell for proper PATH.
    /// Uses two layers: the login shell loads profiles, then exec's sh for POSIX syntax.
    /// This is shell-agnostic (works with zsh, bash, fish) because only sh sees POSIX operators.
    static func withFallback(_ primary: String, _ fallback: String, message: String? = nil, shell: String = userShell) -> String {
        let fallbackCmd: String
        if let message {
            let escapedMessage = shellQuote(message)
            fallbackCmd = "(echo \(escapedMessage); \(fallback))"
        } else {
            fallbackCmd = fallback
        }
        let posixCmd = "\(primary) || \(fallbackCmd)"
        let shArgQuote = isFish(shell) ? fishQuote(posixCmd) : shellQuote(posixCmd)
        let shCmd = "exec sh -c \(shArgQuote)"
        return "\(shell) -lic \(shellQuote(shCmd, forShell: shell))"
    }

    static var userShell: String {
        resolvedUserShell()
    }

    static func resolvedUserShell(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        isExecutable: (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }
    ) -> String {
        if let shell = environment["SHELL"], !shell.isEmpty, isExecutable(shell) {
            return shell
        }

        for fallback in ["/bin/zsh", "/bin/bash", "/bin/sh"] where isExecutable(fallback) {
            return fallback
        }

        return "/bin/sh"
    }

    static func shellQuote(_ s: String) -> String {
        let simple = !s.isEmpty && s.allSatisfy {
            $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" || $0 == "." || $0 == "/" || $0 == ":" || $0 == "~" || $0 == "@" || $0 == "+" || $0 == "="
        }
        if simple { return s }
        return "'\(s.replacingOccurrences(of: "'", with: "'\\''"))'"
    }

    /// Quote a string for the given shell. Fish 4.0 can't parse POSIX '\'' escaping,
    /// so we use double quotes when Fish is the outer shell.
    static func shellQuote(_ s: String, forShell shell: String) -> String {
        let simple = !s.isEmpty && s.allSatisfy {
            $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" || $0 == "." || $0 == "/" || $0 == ":" || $0 == "~" || $0 == "@" || $0 == "+" || $0 == "="
        }
        if simple { return s }
        if isFish(shell) {
            return fishQuote(s)
        }
        return shellQuote(s)
    }

    static func isFish(_ shell: String) -> Bool {
        shell.hasSuffix("/fish") || shell == "fish"
    }

    private static func fishQuote(_ s: String) -> String {
        let escaped = s
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "$", with: "\\$")
            .replacingOccurrences(of: "`", with: "\\`")
            .replacingOccurrences(of: "(", with: "\\(")
            .replacingOccurrences(of: ")", with: "\\)")
        return "\"\(escaped)\""
    }
}

enum CodingCLI: String, CaseIterable, Identifiable {
    case claude
    case codex
    case opencode
    case agy
    case pi

    var id: String {
        rawValue
    }

    /// Allow provider/model IDs and reasoning suffixes, never a flag or an extra argument.
    static func isValidModelID(_ value: String) -> Bool {
        (1 ... 160).contains(value.utf8.count)
            && value.range(of: #"^[a-zA-Z0-9][a-zA-Z0-9._+/@:-]*\z"#, options: .regularExpression) != nil
    }

    var commandName: String {
        rawValue
    }

    var displayName: String {
        switch self {
        case .claude:
            return NSLocalizedString("Claude Code", comment: "")
        case .codex:
            return NSLocalizedString("Codex", comment: "")
        case .opencode:
            return NSLocalizedString("OpenCode", comment: "")
        case .agy:
            return NSLocalizedString("Antigravity CLI", comment: "")
        case .pi:
            return NSLocalizedString("Pi", comment: "")
        }
    }

    var installURL: URL {
        switch self {
        case .claude:
            return URL(string: "https://docs.anthropic.com/en/docs/claude-code/overview")!
        case .codex:
            return URL(string: "https://developers.openai.com/codex")!
        case .opencode:
            return URL(string: "https://github.com/opencode")!
        case .agy:
            return URL(string: "https://antigravity.google")!
        case .pi:
            return URL(string: "https://pi.dev")!
        }
    }

    var missingTitle: String {
        switch self {
        case .claude:
            return NSLocalizedString("Claude Code not found", comment: "")
        case .codex:
            return NSLocalizedString("Codex not found", comment: "")
        case .opencode:
            return NSLocalizedString("OpenCode not found", comment: "")
        case .agy:
            return NSLocalizedString("Antigravity CLI not found", comment: "")
        case .pi:
            return NSLocalizedString("Pi not found", comment: "")
        }
    }

    var missingDescription: String {
        switch self {
        case .claude:
            return NSLocalizedString("Install Claude Code to use the Coding Agent.", comment: "")
        case .codex:
            return NSLocalizedString("Install Codex to use the Coding Agent.", comment: "")
        case .opencode:
            return NSLocalizedString("Install OpenCode to use the Coding Agent.", comment: "")
        case .agy:
            return NSLocalizedString("Install Antigravity CLI to use the Coding Agent.", comment: "")
        case .pi:
            return NSLocalizedString("Install Pi to use the Coding Agent.", comment: "")
        }
    }

    var installLabel: String {
        switch self {
        case .claude:
            return NSLocalizedString("Install Claude Code", comment: "")
        case .codex:
            return NSLocalizedString("Install Codex", comment: "")
        case .opencode:
            return NSLocalizedString("Install OpenCode", comment: "")
        case .agy:
            return NSLocalizedString("Install Antigravity CLI", comment: "")
        case .pi:
            return NSLocalizedString("Install Pi", comment: "")
        }
    }
}

func effectiveCodingCLIRaw(workstream: String?, global: String) -> String {
    guard let workstream, !workstream.isEmpty else { return global }
    return workstream
}

extension ToolStatus {
    func status(for cli: CodingCLI) -> BinaryStatus {
        switch cli {
        case .claude:
            return claude
        case .codex:
            return codex
        case .opencode:
            return opencode
        case .agy:
            return agy
        case .pi:
            return pi
        }
    }

    func version(for cli: CodingCLI) -> String? {
        switch cli {
        case .claude:
            return claudeVersion
        case .codex:
            return codexVersion
        case .opencode:
            return opencodeVersion
        case .agy:
            return agyVersion
        case .pi:
            return piVersion
        }
    }

    func path(for cli: CodingCLI) -> String? {
        status(for: cli).path
    }

    func supportsSessionName(for cli: CodingCLI) -> Bool {
        switch cli {
        case .claude:
            return claudeSupportsSessionName
        case .codex, .opencode, .agy, .pi:
            return false
        }
    }

    func resolvedCodingCLI(storedValue: String) -> CodingCLI {
        let normalized = storedValue == "gemini" ? CodingCLI.agy.rawValue : storedValue
        if let selected = CodingCLI(rawValue: normalized), !normalized.isEmpty {
            return selected
        }
        if claude.isInstalled {
            return .claude
        }
        if opencode.isInstalled {
            return .opencode
        }
        if agy.isInstalled {
            return .agy
        }
        if codex.isInstalled {
            return .codex
        }
        if pi.isInstalled {
            return .pi
        }
        return .claude
    }
}

struct AgentLaunchCommand {
    let finalCommand: String
    let intermediateCommands: [String]
}

enum CodingCLICommandBuilder {
    static func buildAgentCommand(
        cli: CodingCLI,
        cliPath: String,
        workingDirectory: String,
        projectName: String,
        workstreamName: String,
        sessionName: String? = nil,
        workstreamID: UUID,
        tmuxPath: String?,
        useTmux: Bool,
        bypassPermissions: Bool,
        allowOutsideWorktree: Bool,
        autoRenameBranch: Bool,
        envVars: [String: String],
        supportsSessionName: Bool,
        hookInvocation: AgentHookInvocation? = nil,
        terminalBrowserPath: String? = nil,
        browserURL: String? = nil,
        initialPrompt: String? = nil,
        model: String? = nil
    ) -> AgentLaunchCommand {
        var command: AgentLaunchCommand
        switch cli.capabilities.commandStrategy {
        case .claude:
            command = buildClaudeAgentCommand(
                cliPath: cliPath,
                workingDirectory: workingDirectory,
                sessionName: sessionName ?? workstreamName,
                workstreamID: workstreamID,
                useTmux: useTmux,
                bypassPermissions: bypassPermissions,
                allowOutsideWorktree: allowOutsideWorktree,
                autoRenameBranch: autoRenameBranch,
                supportsSessionName: supportsSessionName,
                settingsPath: hookInvocation?.generatedConfigURL,
                terminalBrowserPath: terminalBrowserPath,
                browserURL: browserURL,
                initialPrompt: initialPrompt,
                model: model
            )
        case .codex:
            command = buildCodexAgentCommand(
                cliPath: cliPath,
                workingDirectory: workingDirectory,
                workstreamID: workstreamID,
                bypassPermissions: bypassPermissions,
                allowOutsideWorktree: allowOutsideWorktree,
                autoRenameBranch: autoRenameBranch,
                hookInvocation: hookInvocation,
                terminalBrowserPath: terminalBrowserPath,
                browserURL: browserURL,
                initialPrompt: initialPrompt,
                model: model
            )
        case .agy:
            command = buildAgyAgentCommand(
                cliPath: cliPath,
                workingDirectory: workingDirectory,
                workstreamID: workstreamID,
                bypassPermissions: bypassPermissions,
                hookInvocation: hookInvocation,
                initialPrompt: initialPrompt,
                model: model
            )
        case .generic:
            command = buildGenericAgentCommand(
                cli: cli,
                cliPath: cliPath,
                workingDirectory: workingDirectory,
                initialPrompt: initialPrompt,
                model: model
            )
        }

        if cli != .codex || hookInvocation?.sessionHelperPath == nil, let initialPrompt, !initialPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let continuation = buildAgentCommand(
                cli: cli,
                cliPath: cliPath,
                workingDirectory: workingDirectory,
                projectName: projectName,
                workstreamName: workstreamName,
                sessionName: sessionName,
                workstreamID: workstreamID,
                tmuxPath: nil,
                useTmux: useTmux,
                bypassPermissions: bypassPermissions,
                allowOutsideWorktree: allowOutsideWorktree,
                autoRenameBranch: autoRenameBranch,
                envVars: envVars,
                supportsSessionName: supportsSessionName,
                hookInvocation: hookInvocation,
                terminalBrowserPath: terminalBrowserPath,
                browserURL: browserURL,
                model: model
            )
            command = AgentLaunchCommand(
                finalCommand: AgentInitialPrompt.wrap(
                    command: command.finalCommand,
                    continuation: continuation.finalCommand,
                    receiptURL: AgentInitialPrompt.receiptURL(for: workstreamID)
                ),
                intermediateCommands: command.intermediateCommands
            )
        }

        if useTmux, cli.capabilities.supportsDockyardTmuxPersistence, let tmuxPath {
            let session: String
            switch cli {
            case .codex:
                session = TmuxSession.codexSessionName(workstreamID: workstreamID)
            case .agy:
                session = TmuxSession.agySessionName(workstreamID: workstreamID)
            default:
                session = TmuxSession.sessionName(project: projectName, workstream: workstreamName, role: "agent")
            }
            let wrapped = TmuxSession.wrapCommand(
                tmuxPath: tmuxPath,
                sessionName: session,
                command: command.finalCommand,
                environmentVars: envVars,
                respawnOnExit: true
            )
            return AgentLaunchCommand(
                finalCommand: wrapped,
                intermediateCommands: command.intermediateCommands + [wrapped]
            )
        }

        return command
    }

    private static func buildClaudeAgentCommand(
        cliPath: String,
        workingDirectory: String,
        sessionName: String,
        workstreamID: UUID,
        useTmux: Bool,
        bypassPermissions: Bool,
        allowOutsideWorktree: Bool,
        autoRenameBranch: Bool,
        supportsSessionName: Bool,
        settingsPath: URL?,
        terminalBrowserPath: String?,
        browserURL: String?,
        initialPrompt: String? = nil,
        model: String? = nil
    ) -> AgentLaunchCommand {
        let sessionID = workstreamID.uuidString.lowercased()

        var systemPromptParts: [String] = []
        if !allowOutsideWorktree {
            systemPromptParts.append(SystemPrompts.restrictToWorktreePrompt(worktreePath: workingDirectory))
        }
        if autoRenameBranch {
            systemPromptParts.append(SystemPrompts.autoRenameBranchPrompt)
        }
        if let terminalBrowserPath, let browserURL {
            systemPromptParts.append(SystemPrompts.terminalBrowserPrompt(
                executablePath: terminalBrowserPath,
                previewURL: browserURL
            ))
        }
        let combinedSystemPrompt = systemPromptParts.isEmpty ? nil : systemPromptParts.joined(separator: "\n\n")

        var resume = CommandBuilder(cliPath)
        resume.option("--resume", sessionID)
        resume.selectModel(model)
        if supportsSessionName {
            resume.option("--name", sessionName)
        }
        if useTmux {
            resume.flag("--teammate-mode")
            resume.arg("tmux")
        }
        applyClaudePermissionOptions(to: &resume, bypassPermissions: bypassPermissions)
        if let combinedSystemPrompt {
            resume.option("--append-system-prompt", combinedSystemPrompt)
        }
        if let settingsPath {
            resume.option("--settings", settingsPath.path)
        }

        var fresh = CommandBuilder(cliPath)
        fresh.selectModel(model)
        fresh.option("--session-id", sessionID)
        if supportsSessionName {
            fresh.option("--name", sessionName)
        }
        if useTmux {
            fresh.flag("--teammate-mode")
            fresh.arg("tmux")
        }
        applyClaudePermissionOptions(to: &fresh, bypassPermissions: bypassPermissions)
        if let combinedSystemPrompt {
            fresh.option("--append-system-prompt", combinedSystemPrompt)
        }
        if let settingsPath {
            fresh.option("--settings", settingsPath.path)
        }

        let normalizedPrompt = initialPrompt?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let normalizedPrompt, !normalizedPrompt.isEmpty {
            resume.quotedArg(normalizedPrompt)
            fresh.quotedArg(normalizedPrompt)
        }

        let finalCommand = CommandBuilder.withFallback(
            resume.command,
            fresh.command,
            message: NSLocalizedString("Starting new session...", comment: "")
        )
        return AgentLaunchCommand(
            finalCommand: finalCommand,
            intermediateCommands: [resume.command, fresh.command, finalCommand]
        )
    }

    private static func buildCodexAgentCommand(
        cliPath: String,
        workingDirectory: String,
        workstreamID: UUID,
        bypassPermissions: Bool,
        allowOutsideWorktree: Bool,
        autoRenameBranch: Bool,
        hookInvocation: AgentHookInvocation?,
        terminalBrowserPath: String?,
        browserURL: String?,
        initialPrompt: String? = nil,
        model: String? = nil
    ) -> AgentLaunchCommand {
        var resume = CommandBuilder(cliPath)
        resume.arg("resume")
        resume.arg("\"$dockyard_codex_thread\"")
        resume.flag("--no-daemon")
        resume.selectModel(model)
        applyCodexInteractiveOptions(
            to: &resume,
            workingDirectory: workingDirectory,
            bypassPermissions: bypassPermissions,
            allowOutsideWorktree: allowOutsideWorktree
        )
        applyCodexInstructions(
            to: &resume,
            autoRenameBranch: autoRenameBranch,
            terminalBrowserPath: terminalBrowserPath,
            browserURL: browserURL
        )
        applyCodexHookOptions(to: &resume, hookInvocation: hookInvocation)

        var fresh = CommandBuilder(cliPath)
        fresh.selectModel(model)
        fresh.flag("--no-daemon")
        applyCodexInteractiveOptions(
            to: &fresh,
            workingDirectory: workingDirectory,
            bypassPermissions: bypassPermissions,
            allowOutsideWorktree: allowOutsideWorktree
        )
        applyCodexInstructions(
            to: &fresh,
            autoRenameBranch: autoRenameBranch,
            terminalBrowserPath: terminalBrowserPath,
            browserURL: browserURL
        )
        applyCodexHookOptions(to: &fresh, hookInvocation: hookInvocation)

        guard let helperPath = hookInvocation?.sessionHelperPath else {
            if let prompt = initialPrompt?.trimmingCharacters(in: .whitespacesAndNewlines), !prompt.isEmpty {
                fresh.quotedArg(prompt)
            }
            return AgentLaunchCommand(finalCommand: CommandBuilder.loginCommand(fresh.command), intermediateCommands: [fresh.command])
        }
        let finalCommand = CodexSession.wrap(
            fresh: fresh.command, resume: resume.command, helperPath: helperPath,
            workstreamID: workstreamID, workingDirectory: workingDirectory, initialPrompt: initialPrompt
        )
        return AgentLaunchCommand(finalCommand: finalCommand, intermediateCommands: [resume.command, fresh.command])
    }

    /// Checks Antigravity CLI's SQLite metadata store (`conversation_summaries.db`) to determine
    /// if a top-level conversation exists whose primary workspace matches `workingDirectory` exactly.
    static func hasExistingAgyConversation(
        workingDirectory: String,
        dbPath: String? = nil
    ) -> Bool {
        AgySession.latestConversationID(for: workingDirectory, dbPath: dbPath) != nil
    }

    /// Builds the launch command for Antigravity CLI (`agy`).
    ///
    /// Never uses `agy --continue` (which can resume an unrelated conversation from `$HOME` or
    /// another workstream). Instead, resolves the exact conversation ID owned by `workingDirectory`
    /// and passes `agy --resume <conversation_id>`, falling back to a fresh session if none exists.
    static func buildAgyAgentCommand(
        cliPath: String,
        workingDirectory: String,
        workstreamID: UUID = UUID(),
        bypassPermissions: Bool,
        hookInvocation: AgentHookInvocation? = nil,
        existingConversationID: String?? = nil,
        initialPrompt: String? = nil,
        model: String? = nil
    ) -> AgentLaunchCommand {
        let normalizedPrompt = initialPrompt?.trimmingCharacters(in: .whitespacesAndNewlines)

        var fresh = CommandBuilder(cliPath)
        fresh.selectModel(model)
        applyAgyPermissionOptions(to: &fresh, bypassPermissions: bypassPermissions)
        if let normalizedPrompt, !normalizedPrompt.isEmpty {
            fresh.option("--prompt-interactive", normalizedPrompt)
        }

        if let helperPath = hookInvocation?.sessionHelperPath {
            var resume = CommandBuilder(cliPath)
            resume.flag("--resume")
            resume.arg("\"$dockyard_agy_conversation\"")
            resume.selectModel(model)
            applyAgyPermissionOptions(to: &resume, bypassPermissions: bypassPermissions)
            if let normalizedPrompt, !normalizedPrompt.isEmpty {
                resume.option("--prompt-interactive", normalizedPrompt)
            }

            let finalCommand = AgySession.wrap(
                fresh: fresh.command,
                resume: resume.command,
                helperPath: helperPath,
                workstreamID: workstreamID,
                workingDirectory: workingDirectory
            )
            return AgentLaunchCommand(
                finalCommand: finalCommand,
                intermediateCommands: [resume.command, fresh.command]
            )
        }

        let resolvedConversationID: String?
        if let existingConversationID {
            resolvedConversationID = existingConversationID
        } else {
            resolvedConversationID = AgySession.latestConversationID(for: workingDirectory)
        }

        if let conversationID = resolvedConversationID, AgySession.isValidConversationID(conversationID) {
            var resume = CommandBuilder(cliPath)
            resume.option("--resume", conversationID)
            resume.selectModel(model)
            applyAgyPermissionOptions(to: &resume, bypassPermissions: bypassPermissions)
            if let normalizedPrompt, !normalizedPrompt.isEmpty {
                resume.option("--prompt-interactive", normalizedPrompt)
            }

            let finalCommand = CommandBuilder.withFallback(
                resume.command,
                fresh.command,
                message: NSLocalizedString("Starting new session...", comment: "")
            )
            return AgentLaunchCommand(
                finalCommand: finalCommand,
                intermediateCommands: [resume.command, fresh.command, finalCommand]
            )
        } else {
            return AgentLaunchCommand(
                finalCommand: fresh.command,
                intermediateCommands: [fresh.command]
            )
        }
    }

    private static func applyAgyPermissionOptions(
        to command: inout CommandBuilder,
        bypassPermissions: Bool
    ) {
        if bypassPermissions {
            command.flag("--dangerously-skip-permissions")
        }
    }

    private static func buildGenericAgentCommand(
        cli: CodingCLI,
        cliPath: String,
        workingDirectory _: String,
        initialPrompt: String? = nil,
        model: String? = nil
    ) -> AgentLaunchCommand {
        var fresh = CommandBuilder(cliPath)
        fresh.selectModel(model)
        let normalizedPrompt = initialPrompt?.trimmingCharacters(in: .whitespacesAndNewlines)
        if cli == .opencode, let normalizedPrompt, !normalizedPrompt.isEmpty {
            fresh.option("--prompt", normalizedPrompt)
        } else if cli == .pi, let normalizedPrompt, !normalizedPrompt.isEmpty {
            fresh.quotedArg(normalizedPrompt)
        }

        return AgentLaunchCommand(
            finalCommand: fresh.command,
            intermediateCommands: [fresh.command]
        )
    }

    private static func applyCodexInteractiveOptions(
        to command: inout CommandBuilder,
        workingDirectory: String,
        bypassPermissions: Bool,
        allowOutsideWorktree: Bool
    ) {
        command.option("-C", workingDirectory)
        applyCodexPermissionOptions(
            to: &command,
            bypassPermissions: bypassPermissions,
            allowOutsideWorktree: allowOutsideWorktree
        )
    }

    private static func applyClaudePermissionOptions(
        to command: inout CommandBuilder,
        bypassPermissions: Bool
    ) {
        if bypassPermissions {
            command.option("--permission-mode", "bypassPermissions")
        } else {
            command.flag("--allow-dangerously-skip-permissions")
        }
    }

    private static func applyCodexPermissionOptions(
        to command: inout CommandBuilder,
        bypassPermissions: Bool,
        allowOutsideWorktree: Bool
    ) {
        if bypassPermissions {
            command.flag("--dangerously-bypass-approvals-and-sandbox")
        } else {
            command.option("--sandbox", allowOutsideWorktree ? "danger-full-access" : "workspace-write")
            command.option("--ask-for-approval", "on-request")
        }
    }

    private static func applyCodexHookOptions(
        to command: inout CommandBuilder,
        hookInvocation: AgentHookInvocation?
    ) {
        guard let hookInvocation else { return }

        for override in hookInvocation.commandConfigOverrides {
            command.option("--config", override)
        }
        for flag in hookInvocation.commandFlags {
            command.flag(flag)
        }
    }

    /// Codex accepts a per-invocation TOML configuration override. This keeps
    /// Dockyard's instructions scoped to its own agent session rather than
    /// changing the user's global Codex configuration.
    private static func applyCodexInstructions(
        to command: inout CommandBuilder,
        autoRenameBranch: Bool,
        terminalBrowserPath: String?,
        browserURL: String?
    ) {
        var instructions: [String] = []
        if autoRenameBranch {
            instructions.append(SystemPrompts.autoRenameBranchPrompt)
        }
        if let terminalBrowserPath, let browserURL {
            instructions.append(SystemPrompts.terminalBrowserPrompt(
                executablePath: terminalBrowserPath,
                previewURL: browserURL
            ))
        }
        guard !instructions.isEmpty else { return }
        command.option(
            "--config",
            "developer_instructions=\(tomlBasicString(instructions.joined(separator: "\n\n")))"
        )
    }

    private static func tomlBasicString(_ value: String) -> String {
        var escaped = ""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\\": escaped.append("\\\\")
            case "\"": escaped.append("\\\"")
            case "\n": escaped.append("\\n")
            case "\r": escaped.append("\\r")
            case "\t": escaped.append("\\t")
            default: escaped.append(String(scalar))
            }
        }
        return "\"\(escaped)\""
    }
}

extension CodexSession {
    static func wrap(fresh: String, resume: String, helperPath: String, workstreamID: UUID,
                     workingDirectory: String, initialPrompt: String?, directory: URL = AppConstants.configDirectory, shell: String = CommandBuilder.userShell) -> String
    {
        let quote: (String) -> String = { CommandBuilder.shellQuote($0) }
        let helper = "\(quote(helperPath)) --workstream-id \(workstreamID.uuidString.lowercased()) --working-directory \(quote(workingDirectory)) --codex-config-directory \(quote(directory.path))"
        let receipt = quote(AgentInitialPrompt.receiptURL(for: workstreamID, directory: directory).path)
        let stateDirectory = quote(fileURL(for: workstreamID, directory: directory).deletingLastPathComponent().path)
        let prompt = initialPrompt?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let script = """
        [ -d \(quote(workingDirectory)) ] || exit 1
        mkdir -p \(stateDirectory) || exit $?
        DOCKYARD_CODEX_START_RECEIPT=$(mktemp \(stateDirectory)/launch.XXXXXX) || exit $?
        export DOCKYARD_CODEX_START_RECEIPT
        trap 'rm -f "$DOCKYARD_CODEX_START_RECEIPT"' EXIT
        unset DOCKYARD_CODEX_INITIAL_PROMPT
        if [ ! -f \(receipt) ] && [ -n \(quote(prompt)) ]; then
          DOCKYARD_CODEX_INITIAL_PROMPT=\(quote(prompt))
          export DOCKYARD_CODEX_INITIAL_PROMPT
        fi
        dockyard_codex_thread=$(\(helper) --codex-resolve) || exit $?
        \(helper) --codex-register-process || exit $?
        dockyard_codex_run() {
          if [ -n "${DOCKYARD_CODEX_INITIAL_PROMPT:-}" ]; then
            "$@" "$DOCKYARD_CODEX_INITIAL_PROMPT"
          else
            "$@"
          fi
        }
        if [ -n "$dockyard_codex_thread" ]; then
          dockyard_codex_run \(resume)
          dockyard_codex_status=$?
          if [ "$dockyard_codex_status" -eq 0 ] || [ -s "$DOCKYARD_CODEX_START_RECEIPT" ]; then
            exit "$dockyard_codex_status"
          fi
          if [ "$dockyard_codex_status" -gt 128 ] || [ "$dockyard_codex_status" -eq 126 ] || [ "$dockyard_codex_status" -eq 127 ]; then
            exit "$dockyard_codex_status"
          fi
        fi
        dockyard_codex_run \(fresh)
        dockyard_fresh_status=$?
        if [ -n "$dockyard_codex_thread" ]; then
          if [ "$dockyard_fresh_status" -eq 0 ] && [ ! -s "$DOCKYARD_CODEX_START_RECEIPT" ]; then
            \(helper) --codex-clear || exit $?
          fi
        fi
        exit "$dockyard_fresh_status"
        """
        return CommandBuilder.loginCommand(script, shell: shell)
    }
}

extension AgySession {
    /// Wraps `agy` so that every launch (including detached tmux respawns) resolves the exact
    /// conversation owned by `workingDirectory` via `dy-agent-state --agy-resolve` and passes
    /// `--resume <id>`, falling back to a fresh session only if none exists or resume fails.
    static func wrap(
        fresh: String,
        resume: String,
        helperPath: String,
        workstreamID: UUID,
        workingDirectory: String,
        dbPath: String? = nil,
        shell: String = CommandBuilder.userShell
    ) -> String {
        let quote: (String) -> String = { CommandBuilder.shellQuote($0) }
        var helper = "\(quote(helperPath)) --workstream-id \(workstreamID.uuidString.lowercased()) --working-directory \(quote(workingDirectory))"
        if let dbPath {
            helper += " --agy-db-path \(quote(dbPath))"
        }
        let script = """
        [ -d \(quote(workingDirectory)) ] || exit 1
        dockyard_agy_conversation=$(\(helper) --agy-resolve) || exit $?
        if [ -n "$dockyard_agy_conversation" ]; then
          \(resume)
          dockyard_agy_status=$?
          if [ "$dockyard_agy_status" -eq 0 ] || [ "$dockyard_agy_status" -gt 128 ] || [ "$dockyard_agy_status" -eq 126 ] || [ "$dockyard_agy_status" -eq 127 ]; then
            exit "$dockyard_agy_status"
          fi
        fi
        \(fresh)
        """
        return CommandBuilder.loginCommand(script, shell: shell)
    }
}
