// ABOUTME: Tests for CommandBuilder shell command composition and quoting.
// ABOUTME: Validates escaping of special characters, spaces, quotes, and nested commands.

@testable import Dockyard
import XCTest

final class CommandBuilderTests: XCTestCase {
    // MARK: - Basic command building

    func testSimpleCommand() {
        var cmd = CommandBuilder("/usr/bin/claude")
        cmd.flag("--verbose")
        cmd.arg("run")
        XCTAssertEqual(cmd.command, "/usr/bin/claude --verbose run")
    }

    func testOptionWithSimpleValue() {
        var cmd = CommandBuilder("claude")
        cmd.option("--name", "my-workstream")
        XCTAssertEqual(cmd.command, "claude --name my-workstream")
    }

    func testOptionWithSpaces() {
        var cmd = CommandBuilder("claude")
        cmd.option("--name", "my workstream")
        XCTAssertEqual(cmd.command, "claude --name 'my workstream'")
    }

    func testWorkstreamModelSurvivesFreshLaunchResumeAndInitialPrompt() {
        let hooks = AgentHookInvocation(
            generatedConfigURL: nil, commandConfigOverrides: [], commandFlags: [], sessionHelperPath: "/tmp/dy-agent-state"
        )
        for cli in CodingCLI.allCases {
            let launch = CodingCLICommandBuilder.buildAgentCommand(
                cli: cli, cliPath: cli.rawValue, workingDirectory: "/tmp/worktree",
                projectName: "Project", workstreamName: "task", workstreamID: UUID(),
                tmuxPath: nil, useTmux: false, bypassPermissions: false, allowOutsideWorktree: true,
                autoRenameBranch: false, envVars: [:], supportsSessionName: false, hookInvocation: hooks,
                initialPrompt: "Read README", model: "provider/model:v1"
            )
            let count = [.claude, .codex, .agy].contains(cli) ? 2 : 1
            XCTAssertGreaterThanOrEqual(launch.intermediateCommands.count, count)
            for command in launch.intermediateCommands.prefix(count) {
                XCTAssertEqual(command.components(separatedBy: "--model provider/model:v1").count, 2, command)
            }
            // With an initial prompt the no-prompt continuation also needs the same model.
            XCTAssertGreaterThanOrEqual(launch.finalCommand.components(separatedBy: "--model provider/model:v1").count, 3, cli.rawValue)
        }
    }

    func testWorkstreamModelIsOptionalAndCannotAddShellArguments() {
        var command = CommandBuilder("agent")
        command.selectModel(nil)
        for invalid in ["", "-v", "--help", "x --help", "x;id", "$(id)", "x\n", String(repeating: "a", count: 161)] {
            XCTAssertFalse(CodingCLI.isValidModelID(invalid))
            command.selectModel(invalid)
        }
        XCTAssertEqual(command.command, "agent")
        command.selectModel("foo-bar_1.2+large@latest")
        XCTAssertEqual(command.command, "agent --model foo-bar_1.2+large@latest")
    }

    func testWorkstreamModelPersistsWithItsAgentAndIsClearedWhenSwitching() throws {
        let original = Workstream(name: "task", codingCLI: "claude", agentModel: "sonnet")
        let data = try JSONEncoder().encode(original)
        var saved = try JSONDecoder().decode(Workstream.self, from: data)
        XCTAssertEqual(saved.agentModel, "sonnet")
        saved.codingCLI = "claude"
        XCTAssertEqual(saved.agentModel, "sonnet")
        saved.codingCLI = "codex"
        XCTAssertNil(saved.agentModel)
        let legacy = try JSONEncoder().encode(saved)
        XCTAssertFalse(String(decoding: legacy, as: UTF8.self).contains("agentModel"))
        XCTAssertNil(try JSONDecoder().decode(Workstream.self, from: legacy).agentModel)
    }

    // MARK: - shellQuote edge cases

    func testQuoteEmpty() {
        XCTAssertEqual(CommandBuilder.shellQuote(""), "''")
    }

    func testQuoteSimplePath() {
        XCTAssertEqual(CommandBuilder.shellQuote("/usr/local/bin/claude"), "/usr/local/bin/claude")
    }

    func testQuoteHomePath() {
        XCTAssertEqual(CommandBuilder.shellQuote("~/repos/my-app"), "~/repos/my-app")
    }

    func testQuotePathWithSpaces() {
        XCTAssertEqual(CommandBuilder.shellQuote("/Users/test/my app"), "'/Users/test/my app'")
    }

    func testQuoteSingleQuotes() {
        XCTAssertEqual(CommandBuilder.shellQuote("it's"), "'it'\\''s'")
    }

    func testQuoteDoubleQuotes() {
        XCTAssertEqual(CommandBuilder.shellQuote("say \"hello\""), "'say \"hello\"'")
    }

    func testQuoteBackticks() {
        XCTAssertEqual(CommandBuilder.shellQuote("run `cmd`"), "'run `cmd`'")
    }

    func testQuoteDollarSign() {
        XCTAssertEqual(CommandBuilder.shellQuote("$HOME/bin"), "'$HOME/bin'")
    }

    func testQuoteParentheses() {
        XCTAssertEqual(CommandBuilder.shellQuote("(echo hi)"), "'(echo hi)'")
    }

    func testQuoteSemicolon() {
        XCTAssertEqual(CommandBuilder.shellQuote("cmd1; cmd2"), "'cmd1; cmd2'")
    }

    func testQuotePipe() {
        XCTAssertEqual(CommandBuilder.shellQuote("cmd | grep"), "'cmd | grep'")
    }

    func testQuoteAtSign() {
        XCTAssertEqual(CommandBuilder.shellQuote("user@host"), "user@host")
    }

    func testQuotePlusSign() {
        XCTAssertEqual(CommandBuilder.shellQuote("c++"), "c++")
    }

    func testQuoteEquals() {
        XCTAssertEqual(CommandBuilder.shellQuote("FOO=bar"), "FOO=bar")
    }

    func testQuoteUUID() {
        XCTAssertEqual(CommandBuilder.shellQuote("a1b2c3d4-e5f6-7890-abcd-ef1234567890"), "a1b2c3d4-e5f6-7890-abcd-ef1234567890")
    }

    func testQuoteMultipleSingleQuotes() {
        let input = "it's a 'test'"
        let result = CommandBuilder.shellQuote(input)
        XCTAssertEqual(result, "'it'\\''s a '\\''test'\\'''")
    }

    // MARK: - withFallback

    func testWithFallbackBasic() {
        let result = CommandBuilder.withFallback("cmd1", "cmd2", shell: "/bin/zsh")
        XCTAssertTrue(result.hasPrefix("/bin/zsh -lic "), "Should use interactive login shell")
        XCTAssertTrue(result.contains("exec sh -c"), "Should use sh for POSIX syntax")
        XCTAssertFalse(result.contains("2>"), "Stderr should not be redirected")
        XCTAssertTrue(result.contains("cmd1 || cmd2"), "Should have fallback with ||")
    }

    func testWithFallbackMessage() {
        let result = CommandBuilder.withFallback("cmd1", "cmd2", message: "Retrying...", shell: "/bin/zsh")
        XCTAssertTrue(result.contains("echo"), "Should contain echo for message")
        XCTAssertTrue(result.contains("Retrying..."), "Should contain user message")
        XCTAssertTrue(result.contains("cmd2"), "Should contain fallback command")
        XCTAssertTrue(result.contains("|| ("), "Should have fallback group with message")
    }

    func testWithFallbackMessageWithSpecialChars() {
        let result = CommandBuilder.withFallback("cmd1", "cmd2", message: "it's failing", shell: "/bin/zsh")
        XCTAssertTrue(result.contains("echo"), "Should contain echo")
        XCTAssertTrue(result.hasPrefix("/bin/zsh -lic "), "Should use interactive login shell")
        XCTAssertTrue(result.contains("exec sh -c"), "Should use sh for POSIX syntax")
    }

    func testWithFallbackNestedQuotes() {
        var cmd1 = CommandBuilder("claude")
        cmd1.option("--name", "my workstream")

        var cmd2 = CommandBuilder("claude")
        cmd2.option("--session-id", "abc-123")

        let result = CommandBuilder.withFallback(cmd1.command, cmd2.command, shell: "/bin/zsh")
        XCTAssertTrue(result.hasPrefix("/bin/zsh -lic '"))
        XCTAssertTrue(result.contains("exec sh -c"))
        XCTAssertTrue(result.contains("--name"))
        XCTAssertTrue(result.contains("--session-id"))
    }

    // MARK: - shellQuote forShell (Fish-safe quoting)

    func testShellQuoteForPosixShellUsesSingleQuotes() {
        let result = CommandBuilder.shellQuote("it's a test", forShell: "/bin/zsh")
        XCTAssertEqual(result, "'it'\\''s a test'")
    }

    func testShellQuoteForFishUsesDoubleQuotes() {
        let result = CommandBuilder.shellQuote("it's a test", forShell: "/opt/homebrew/bin/fish")
        XCTAssertTrue(result.hasPrefix("\""), "Fish quoting should use double quotes")
        XCTAssertTrue(result.hasSuffix("\""), "Fish quoting should use double quotes")
        XCTAssertTrue(result.contains("it's a test"), "Single quotes should pass through in double-quoted strings")
    }

    func testShellQuoteForFishEscapesDollarSign() {
        let result = CommandBuilder.shellQuote("echo $HOME", forShell: "/usr/local/bin/fish")
        XCTAssertTrue(result.contains("\\$HOME"), "Dollar signs must be escaped for Fish double quotes")
    }

    func testShellQuoteForFishEscapesBackslash() {
        let result = CommandBuilder.shellQuote("path\\to", forShell: "/opt/homebrew/bin/fish")
        XCTAssertTrue(result.contains("\\\\"), "Backslashes must be escaped for Fish double quotes")
    }

    func testShellQuoteForFishEscapesDoubleQuotes() {
        let result = CommandBuilder.shellQuote("say \"hello\"", forShell: "/opt/homebrew/bin/fish")
        XCTAssertTrue(result.contains("\\\"hello\\\""), "Double quotes must be escaped for Fish")
    }

    func testShellQuoteForFishEscapesBackticks() {
        let result = CommandBuilder.shellQuote("run `cmd`", forShell: "/opt/homebrew/bin/fish")
        XCTAssertTrue(result.contains("\\`cmd\\`"), "Backticks must be escaped for Fish")
    }

    func testShellQuoteForFishSimpleStringStaysUnquoted() {
        let result = CommandBuilder.shellQuote("/usr/bin/test", forShell: "/opt/homebrew/bin/fish")
        XCTAssertEqual(result, "/usr/bin/test", "Simple strings need no quoting even for Fish")
    }

    func testWithFallbackFish() {
        let result = CommandBuilder.withFallback("cmd1", "cmd2", shell: "/opt/homebrew/bin/fish")
        XCTAssertTrue(result.hasPrefix("/opt/homebrew/bin/fish -lic \""), "Fish withFallback should use double quotes")
        XCTAssertTrue(result.contains("exec sh -c"), "Should still use sh for POSIX syntax")
        XCTAssertTrue(result.contains("cmd1 || cmd2"))
    }

    func testResolvedUserShellPrefersExecutableEnvironmentShell() {
        let shell = CommandBuilder.resolvedUserShell(
            environment: ["SHELL": "/opt/homebrew/bin/fish"],
            isExecutable: { $0 == "/opt/homebrew/bin/fish" }
        )

        XCTAssertEqual(shell, "/opt/homebrew/bin/fish")
    }

    func testResolvedUserShellFallsBackWhenEnvironmentShellIsInvalid() {
        let shell = CommandBuilder.resolvedUserShell(
            environment: ["SHELL": "/usr/bin/zsh"],
            isExecutable: { $0 == "/bin/zsh" }
        )

        XCTAssertEqual(shell, "/bin/zsh")
    }

    func testResolvedUserShellFallsBackToBashWhenZshUnavailable() {
        let shell = CommandBuilder.resolvedUserShell(
            environment: [:],
            isExecutable: { $0 == "/bin/bash" }
        )

        XCTAssertEqual(shell, "/bin/bash")
    }

    // MARK: - Shell syntax validation (integration tests)

    // These tests invoke real shell binaries to verify generated commands parse correctly.
    // Ghostty passes commands to /bin/sh -c, so that's what we simulate here.

    private func assertShellCanParse(_ command: String, file: StaticString = #filePath, line: UInt = #line) throws {
        // Replace -lic with -nc: keeps -c (command string) but adds -n (no-execute/syntax-only)
        let syntaxCheck = command
            .replacingOccurrences(of: " -lic ", with: " -nc ")
            .replacingOccurrences(of: "/bin/sh -c ", with: "/bin/sh -n -c ")

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", syntaxCheck]
        let errPipe = Pipe()
        process.standardError = errPipe
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()

        if process.terminationStatus != 0 {
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            let errMsg = String(data: errData, encoding: .utf8) ?? "(no stderr)"
            XCTFail("Shell failed to parse command (exit \(process.terminationStatus)): \(errMsg)", file: file, line: line)
        }
    }

    private func fallbackCommand(shell: String) -> String {
        var cmd1 = CommandBuilder("claude")
        cmd1.option("--name", "my workstream")
        var cmd2 = CommandBuilder("claude")
        cmd2.option("--session-id", "abc-123")
        return CommandBuilder.withFallback(
            cmd1.command, cmd2.command,
            message: "it's retrying",
            shell: shell
        )
    }

    func testWithFallbackParsesInZsh() throws {
        try assertShellCanParse(fallbackCommand(shell: "/bin/zsh"))
    }

    func testWithFallbackParsesInBash() throws {
        try assertShellCanParse(fallbackCommand(shell: "/bin/bash"))
    }

    func testWithFallbackParsesInFish() throws {
        let fishPath = "/opt/homebrew/bin/fish"
        guard FileManager.default.fileExists(atPath: fishPath) else {
            throw XCTSkip("Fish not installed at \(fishPath)")
        }
        try assertShellCanParse(fallbackCommand(shell: fishPath))
    }

    // MARK: - Real-world command patterns

    func testClaudeResumeCommand() {
        var cmd = CommandBuilder("/opt/homebrew/bin/claude")
        cmd.option("--resume", "a1b2c3d4")
        cmd.option("--name", "deploy-auth-fix")
        cmd.flag("--dangerously-skip-permissions")
        XCTAssertEqual(cmd.command, "/opt/homebrew/bin/claude --resume a1b2c3d4 --name deploy-auth-fix --dangerously-skip-permissions")
    }

    func testClaudeWithSystemPrompt() {
        var cmd = CommandBuilder("claude")
        cmd.option("--append-system-prompt", "Rename the branch using `git branch -m <name>`.")
        let result = cmd.command
        XCTAssertTrue(result.contains("--append-system-prompt"))
        // Backticks and angle brackets should be quoted
        XCTAssertTrue(result.contains("'"))
    }

    func testTerminalBrowserLaunchCommandQuotesExecutableAndURL() {
        XCTAssertEqual(
            terminalBrowserLaunchCommand(
                path: "/Applications/Terminal Browser/bin/terminal-browser",
                url: "http://localhost:43210/path?q=hello world"
            ),
            "'/Applications/Terminal Browser/bin/terminal-browser' open 'http://localhost:43210/path?q=hello world'"
        )
    }

    func testTerminalBrowserPromptUsesOnlyVerifiedSelectors() {
        let prompt = SystemPrompts.terminalBrowserPrompt(
            executablePath: "/opt/homebrew/bin/terminal-browser", cliPath: nil
        )

        XCTAssertTrue(prompt.contains("dy agent-browser open --json"))
        XCTAssertFalse(prompt.contains("ls --all"))
        XCTAssertTrue(prompt.contains("data.browserKey"))
        XCTAssertTrue(prompt.contains("data.tabId"))
        XCTAssertTrue(prompt.contains("--browser <key> --tab <id>"))
        XCTAssertFalse(prompt.contains("localhost:"))
        XCTAssertTrue(prompt.contains("phone"))
        XCTAssertTrue(prompt.contains("request approval for just that command or stop"))
        XCTAssertTrue(prompt.contains("manually"))
        let action = "/usr/bin/env -u GHOSTTY_RESOURCES_DIR -u TERM_PROGRAM TERM=xterm-256color /opt/homebrew/bin/terminal-browser action --browser <key> --tab <id>"
        XCTAssertTrue(prompt.contains("\(action) -- <command>"))
        XCTAssertTrue(prompt.contains("\(action) done"))
    }

    func testTerminalBrowserUsesTheBundledCLIWithoutAnInstalledLauncher() {
        let helper = "/Applications/Dockyard Debug.app/Contents/Helpers/dy-cli"
        let prompt = SystemPrompts.terminalBrowserPrompt(
            executablePath: "/opt/homebrew/bin/terminal-browser", cliPath: helper
        )

        XCTAssertTrue(prompt.contains("'\(helper)' agent-browser open --json"))
        XCTAssertFalse(prompt.contains("dy agent-browser open --json"))
        XCTAssertEqual(prompt.components(separatedBy: "agent-browser open --json").count - 1, 1)
    }

    func testClaudeAgentCommandIncludesTerminalBrowserContextOnce() {
        let command = CodingCLICommandBuilder.buildAgentCommand(
            cli: .claude,
            cliPath: "/usr/local/bin/claude",
            workingDirectory: "/tmp/worktree",
            projectName: "dockyard",
            workstreamName: "agent-browser",
            workstreamID: UUID(),
            tmuxPath: nil,
            useTmux: false,
            bypassPermissions: false,
            allowOutsideWorktree: false,
            autoRenameBranch: true,
            envVars: [:],
            supportsSessionName: false,
            terminalBrowserPath: "/opt/homebrew/bin/terminal-browser"
        )

        XCTAssertEqual(command.intermediateCommands.count, 3)
        for candidate in command.intermediateCommands.prefix(2) {
            XCTAssertEqual(candidate.components(separatedBy: "agent-browser open --json").count - 1, 1)
            XCTAssertFalse(candidate.contains("ls --all"))
            XCTAssertEqual(candidate.components(separatedBy: "DOCKYARD AGENT BROWSER").count - 1, 1)
            XCTAssertEqual(candidate.components(separatedBy: "--append-system-prompt").count - 1, 1)
        }
    }

    func testCodexAgentCommandComposesTerminalBrowserAndRenameInstructionsOnce() {
        let command = CodingCLICommandBuilder.buildAgentCommand(
            cli: .codex,
            cliPath: "/usr/local/bin/codex",
            workingDirectory: "/tmp/worktree",
            projectName: "dockyard",
            workstreamName: "agent-browser",
            workstreamID: UUID(),
            tmuxPath: nil,
            useTmux: false,
            bypassPermissions: false,
            allowOutsideWorktree: false,
            autoRenameBranch: true,
            envVars: [:],
            supportsSessionName: false,
            terminalBrowserPath: "/opt/homebrew/bin/terminal-browser"
        )

        for candidate in command.intermediateCommands.prefix(2) {
            XCTAssertEqual(candidate.components(separatedBy: "developer_instructions=").count - 1, 1)
            XCTAssertEqual(candidate.components(separatedBy: "agent-browser open --json").count - 1, 1)
            XCTAssertFalse(candidate.contains("ls --all"))
            XCTAssertEqual(candidate.components(separatedBy: "DOCKYARD AGENT BROWSER").count - 1, 1)
            XCTAssertEqual(candidate.components(separatedBy: "AUTO_RENAME").count - 1, 0)
            XCTAssertTrue(candidate.contains("git branch -m"))
        }
    }

    func testResolvedCodingCLIPrefersStoredValue() {
        var status = ToolStatus()
        status.claude = .found("/usr/local/bin/claude")
        status.codex = .found("/usr/local/bin/codex")

        XCTAssertEqual(status.resolvedCodingCLI(storedValue: "codex"), .codex)
    }

    func testResolvedCodingCLIAutoSelectsCodexWhenClaudeMissing() {
        var status = ToolStatus()
        status.codex = .found("/usr/local/bin/codex")

        XCTAssertEqual(status.resolvedCodingCLI(storedValue: ""), .codex)
    }

    func testEffectiveCodingCLIRawUsesWorkstreamOverride() {
        XCTAssertEqual(effectiveCodingCLIRaw(workstream: "codex", global: "claude"), "codex")
    }

    func testEffectiveCodingCLIRawFallsBackToGlobalForNilOverride() {
        XCTAssertEqual(effectiveCodingCLIRaw(workstream: nil, global: "claude"), "claude")
    }

    func testEffectiveCodingCLIRawFallsBackToGlobalForEmptyOverride() {
        XCTAssertEqual(effectiveCodingCLIRaw(workstream: "", global: "opencode"), "opencode")
    }

    func testWorkstreamOverrideWinsBeforeResolvingCodingCLI() {
        var status = ToolStatus()
        status.claude = .found("/usr/local/bin/claude")
        status.codex = .found("/usr/local/bin/codex")

        let effective = effectiveCodingCLIRaw(workstream: "codex", global: "claude")

        XCTAssertEqual(status.resolvedCodingCLI(storedValue: effective), .codex)
    }

    func testNilWorkstreamOverrideResolvesToGlobalCodingCLI() {
        var status = ToolStatus()
        status.claude = .found("/usr/local/bin/claude")
        status.opencode = .found("/usr/local/bin/opencode")

        let effective = effectiveCodingCLIRaw(workstream: nil, global: "opencode")

        XCTAssertEqual(status.resolvedCodingCLI(storedValue: effective), .opencode)
    }

    func testOpenCodeCapabilitiesMatchGenericLaunchContract() {
        let status = ToolStatus()

        XCTAssertFalse(CodingCLI.opencode.supportsAgentTeams)
        XCTAssertTrue(CodingCLI.opencode.supportsAutoRenameBranch)
        XCTAssertFalse(status.supportsSessionName(for: .opencode))
    }

    func testBuildOpenCodeAgentCommandLaunchesWithoutUnverifiedFlags() {
        let command = CodingCLICommandBuilder.buildAgentCommand(
            cli: .opencode,
            cliPath: "/opt/homebrew/bin/opencode",
            workingDirectory: "/tmp/dockyard worktree",
            projectName: "dockyard",
            workstreamName: "opencode-contract",
            workstreamID: UUID(),
            tmuxPath: nil,
            useTmux: false,
            bypassPermissions: true,
            allowOutsideWorktree: false,
            autoRenameBranch: false,
            envVars: ["DY_WORKTREE_DIR": "/tmp/dockyard worktree"],
            supportsSessionName: false,
            hookInvocation: nil
        )

        XCTAssertEqual(command.finalCommand, "/opt/homebrew/bin/opencode")
        XCTAssertEqual(command.intermediateCommands, ["/opt/homebrew/bin/opencode"])
    }

    func testBuildOpenCodeAgentCommandWrapsWithTmuxPersistence() {
        let command = CodingCLICommandBuilder.buildAgentCommand(
            cli: .opencode,
            cliPath: "/opt/homebrew/bin/opencode",
            workingDirectory: "/tmp/worktree",
            projectName: "dockyard",
            workstreamName: "opencode-contract",
            workstreamID: UUID(),
            tmuxPath: "/opt/homebrew/bin/tmux",
            useTmux: true,
            bypassPermissions: false,
            allowOutsideWorktree: false,
            autoRenameBranch: false,
            envVars: ["DY_WORKSTREAM": "opencode-contract"],
            supportsSessionName: false,
            hookInvocation: nil
        )

        XCTAssertEqual(command.intermediateCommands.first, "/opt/homebrew/bin/opencode")
        XCTAssertEqual(command.finalCommand, command.intermediateCommands.last)
        XCTAssertEqual(command.intermediateCommands.count, 2)
        XCTAssertTrue(command.finalCommand.contains("/opt/homebrew/bin/tmux -L"))
        XCTAssertTrue(command.finalCommand.contains("new-session -A -s"))
        let sessionName = TmuxSession.sessionName(
            project: "dockyard",
            workstream: "opencode-contract",
            role: "agent"
        )
        XCTAssertTrue(command.finalCommand.contains(sessionName))
        XCTAssertTrue(command.finalCommand.contains("-e \"DY_WORKSTREAM=opencode-contract\""))
        XCTAssertTrue(command.finalCommand.contains("-e \"DY_CODING_CLI=opencode\""))
        XCTAssertTrue(command.finalCommand.contains("/opt/homebrew/bin/opencode"))
        XCTAssertTrue(command.finalCommand.contains("set-hook pane-died"))
    }

    func testPiCapabilitiesMatchGenericLaunchContract() {
        let status = ToolStatus()

        XCTAssertFalse(CodingCLI.pi.supportsAgentTeams)
        XCTAssertFalse(CodingCLI.pi.supportsAutoRenameBranch)
        XCTAssertFalse(status.supportsSessionName(for: .pi))
    }

    func testBuildPiAgentCommandLaunchesWithoutUnverifiedFlags() {
        let command = CodingCLICommandBuilder.buildAgentCommand(
            cli: .pi,
            cliPath: "/opt/homebrew/bin/pi",
            workingDirectory: "/tmp/dockyard worktree",
            projectName: "dockyard",
            workstreamName: "pi-contract",
            workstreamID: UUID(),
            tmuxPath: nil,
            useTmux: false,
            bypassPermissions: true,
            allowOutsideWorktree: false,
            autoRenameBranch: false,
            envVars: ["DY_WORKTREE_DIR": "/tmp/dockyard worktree"],
            supportsSessionName: false,
            hookInvocation: nil
        )

        XCTAssertEqual(command.finalCommand, "/opt/homebrew/bin/pi")
        XCTAssertEqual(command.intermediateCommands, ["/opt/homebrew/bin/pi"])
    }

    func testBuildPiAgentCommandWrapsWithTmuxPersistence() {
        let command = CodingCLICommandBuilder.buildAgentCommand(
            cli: .pi,
            cliPath: "/opt/homebrew/bin/pi",
            workingDirectory: "/tmp/worktree",
            projectName: "dockyard",
            workstreamName: "pi-contract",
            workstreamID: UUID(),
            tmuxPath: "/opt/homebrew/bin/tmux",
            useTmux: true,
            bypassPermissions: false,
            allowOutsideWorktree: false,
            autoRenameBranch: false,
            envVars: ["DY_WORKSTREAM": "pi-contract"],
            supportsSessionName: false,
            hookInvocation: nil
        )

        XCTAssertEqual(command.intermediateCommands.first, "/opt/homebrew/bin/pi")
        XCTAssertEqual(command.finalCommand, command.intermediateCommands.last)
        XCTAssertEqual(command.intermediateCommands.count, 2)
        XCTAssertTrue(command.finalCommand.contains("/opt/homebrew/bin/tmux -L"))
        XCTAssertTrue(command.finalCommand.contains("new-session -A -s"))
        let sessionName = TmuxSession.sessionName(
            project: "dockyard",
            workstream: "pi-contract",
            role: "agent"
        )
        XCTAssertTrue(command.finalCommand.contains(sessionName))
        XCTAssertTrue(command.finalCommand.contains("-e \"DY_WORKSTREAM=pi-contract\""))
        XCTAssertTrue(command.finalCommand.contains("/opt/homebrew/bin/pi"))
        XCTAssertTrue(command.finalCommand.contains("set-hook pane-died"))
    }

    func testUnknownEffectiveCodingCLIUsesAutoDetectChain() {
        var status = ToolStatus()
        status.agy = .found("/usr/local/bin/agy")
        status.codex = .found("/usr/local/bin/codex")

        XCTAssertEqual(status.resolvedCodingCLI(storedValue: "unknown"), .agy)
        XCTAssertEqual(status.resolvedCodingCLI(storedValue: ""), .agy)
    }

    func testLegacyGeminiStoredValueMigratesToAgy() {
        var status = ToolStatus()
        status.agy = .found("/usr/local/bin/agy")
        status.codex = .found("/usr/local/bin/codex")

        XCTAssertEqual(status.resolvedCodingCLI(storedValue: "gemini"), .agy)
    }

    func testBuildAgyAgentCommandLaunchesWithoutUnverifiedFlags() {
        let command = CodingCLICommandBuilder.buildAgentCommand(
            cli: .agy,
            cliPath: "/usr/local/bin/agy",
            workingDirectory: "/tmp/dockyard worktree",
            projectName: "dockyard",
            workstreamName: "agy-contract",
            workstreamID: UUID(),
            tmuxPath: nil,
            useTmux: false,
            bypassPermissions: false,
            allowOutsideWorktree: false,
            autoRenameBranch: false,
            envVars: [:],
            supportsSessionName: false
        )
        XCTAssertEqual(command.intermediateCommands.count, 1)
        XCTAssertEqual(command.intermediateCommands[0], "/usr/local/bin/agy")
        XCTAssertEqual(command.finalCommand, "/usr/local/bin/agy")
        XCTAssertFalse(command.finalCommand.contains("--dangerously-skip-permissions"))
        XCTAssertFalse(command.finalCommand.contains("--continue"))
    }

    func testBuildAgentCommandForAgyWithBypassPermissions() {
        let command = CodingCLICommandBuilder.buildAgentCommand(
            cli: .agy,
            cliPath: "/usr/local/bin/agy",
            workingDirectory: "/tmp/dockyard worktree",
            projectName: "dockyard",
            workstreamName: "agy-contract",
            workstreamID: UUID(),
            tmuxPath: nil,
            useTmux: false,
            bypassPermissions: true,
            allowOutsideWorktree: false,
            autoRenameBranch: false,
            envVars: [:],
            supportsSessionName: false
        )
        XCTAssertEqual(command.intermediateCommands.count, 1)
        XCTAssertEqual(command.intermediateCommands[0], "/usr/local/bin/agy --dangerously-skip-permissions")
        XCTAssertEqual(command.finalCommand, "/usr/local/bin/agy --dangerously-skip-permissions")
        XCTAssertTrue(command.finalCommand.contains("--dangerously-skip-permissions"))
        XCTAssertFalse(command.finalCommand.contains("--continue"))
    }

    func testBuildAgentCommandForAgyExistingWorkspaceResumesByExactID() {
        let command = CodingCLICommandBuilder.buildAgyAgentCommand(
            cliPath: "/usr/local/bin/agy",
            workingDirectory: "/tmp/dockyard worktree",
            bypassPermissions: false,
            existingConversationID: .some("conv-abc-123")
        )
        XCTAssertEqual(command.intermediateCommands.count, 3)
        XCTAssertEqual(command.intermediateCommands[0], "/usr/local/bin/agy --resume conv-abc-123")
        XCTAssertEqual(command.intermediateCommands[1], "/usr/local/bin/agy")
        XCTAssertTrue(command.finalCommand.contains("/usr/local/bin/agy --resume conv-abc-123"))
        XCTAssertTrue(command.finalCommand.contains("/usr/local/bin/agy"))
        XCTAssertFalse(command.finalCommand.contains("--continue"))
    }

    func testBuildAgentCommandForAgyExistingWorkspaceResumesWithBypassPermissions() {
        let command = CodingCLICommandBuilder.buildAgyAgentCommand(
            cliPath: "/usr/local/bin/agy",
            workingDirectory: "/tmp/dockyard worktree",
            bypassPermissions: true,
            existingConversationID: .some("conv-abc-123")
        )
        XCTAssertEqual(command.intermediateCommands.count, 3)
        XCTAssertEqual(command.intermediateCommands[0], "/usr/local/bin/agy --resume conv-abc-123 --dangerously-skip-permissions")
        XCTAssertEqual(command.intermediateCommands[1], "/usr/local/bin/agy --dangerously-skip-permissions")
        XCTAssertTrue(command.finalCommand.contains("--dangerously-skip-permissions"))
        XCTAssertFalse(command.finalCommand.contains("--continue"))
    }

    func testBuildAgentCommandForAgyWithHelperUsesDynamicResolverAndUUIDTmuxSession() throws {
        let workstreamID = try XCTUnwrap(UUID(uuidString: "12345678-1234-1234-1234-123456789abc"))
        let hookInvocation = AgentHookInvocation(
            generatedConfigURL: nil,
            commandConfigOverrides: [],
            commandFlags: [],
            sessionHelperPath: "/Applications/Dockyard.app/Contents/Helpers/dy-agent-state"
        )
        let command = CodingCLICommandBuilder.buildAgentCommand(
            cli: .agy,
            cliPath: "/usr/local/bin/agy",
            workingDirectory: "/tmp/dockyard worktree",
            projectName: "dockyard",
            workstreamName: "scroll",
            workstreamID: workstreamID,
            tmuxPath: "/opt/homebrew/bin/tmux",
            useTmux: true,
            bypassPermissions: true,
            allowOutsideWorktree: false,
            autoRenameBranch: false,
            envVars: [:],
            supportsSessionName: false,
            hookInvocation: hookInvocation
        )

        XCTAssertTrue(command.finalCommand.contains("--agy-resolve"))
        XCTAssertTrue(command.finalCommand.contains("--resume"))
        XCTAssertFalse(command.finalCommand.contains("--continue"))
        XCTAssertTrue(command.finalCommand.contains(TmuxSession.agySessionName(workstreamID: workstreamID)))
    }

    func testHasExistingAgyConversationReturnsFalseWhenDBMissing() {
        let missingDBPath = "/tmp/non_existent_path_to_db_\(UUID().uuidString)/conversation_summaries.db"
        XCTAssertFalse(
            CodingCLICommandBuilder.hasExistingAgyConversation(
                workingDirectory: "/tmp/some-worktree",
                dbPath: missingDBPath
            )
        )
    }

    func testBuildCodexAgentCommandBypassUsesDangerousFullAccessFlag() throws {
        let workstreamID = try XCTUnwrap(UUID(uuidString: "12345678-1234-1234-1234-123456789abc"))
        let command = CodingCLICommandBuilder.buildAgentCommand(
            cli: .codex,
            cliPath: "/usr/local/bin/codex",
            workingDirectory: "/tmp/worktree",
            projectName: "dockyard",
            workstreamName: "switch-cli",
            workstreamID: workstreamID,
            tmuxPath: nil,
            useTmux: false,
            bypassPermissions: true,
            allowOutsideWorktree: false,
            autoRenameBranch: false,
            envVars: [:],
            supportsSessionName: false
        )

        XCTAssertEqual(
            command.intermediateCommands[0],
            "/usr/local/bin/codex --no-daemon -C /tmp/worktree --dangerously-bypass-approvals-and-sandbox"
        )
        XCTAssertFalse(command.intermediateCommands[0].contains("--sandbox"))
        XCTAssertFalse(command.intermediateCommands[0].contains("--ask-for-approval"))
        XCTAssertFalse(command.finalCommand.contains("resume"))
        XCTAssertFalse(command.finalCommand.contains("--last"))
    }

    func testBuildCodexAgentCommandWithoutBypassUsesPromptedWorkspaceSandbox() throws {
        let workstreamID = try XCTUnwrap(UUID(uuidString: "12345678-1234-1234-1234-123456789abc"))
        let command = CodingCLICommandBuilder.buildAgentCommand(
            cli: .codex,
            cliPath: "/usr/local/bin/codex",
            workingDirectory: "/tmp/worktree",
            projectName: "dockyard",
            workstreamName: "switch-cli",
            workstreamID: workstreamID,
            tmuxPath: nil,
            useTmux: false,
            bypassPermissions: false,
            allowOutsideWorktree: false,
            autoRenameBranch: false,
            envVars: [:],
            supportsSessionName: false
        )

        XCTAssertEqual(
            command.intermediateCommands[0],
            "/usr/local/bin/codex --no-daemon -C /tmp/worktree --sandbox workspace-write --ask-for-approval on-request"
        )
    }

    func testBuildCodexAgentCommandAddsAutoRenameDeveloperInstructions() {
        let command = CodingCLICommandBuilder.buildAgentCommand(
            cli: .codex,
            cliPath: "/usr/local/bin/codex",
            workingDirectory: "/tmp/worktree",
            projectName: "dockyard",
            workstreamName: "rename-task",
            workstreamID: UUID(),
            tmuxPath: nil,
            useTmux: false,
            bypassPermissions: false,
            allowOutsideWorktree: false,
            autoRenameBranch: true,
            envVars: [:],
            supportsSessionName: false
        )

        for builtCommand in command.intermediateCommands.prefix(2) {
            XCTAssertTrue(builtCommand.contains("--config 'developer_instructions=\"You are working inside Dockyard"), "got: \(builtCommand)")
            XCTAssertTrue(builtCommand.contains("git branch -m <type>/<description>"), "got: \(builtCommand)")
            XCTAssertTrue(builtCommand.contains("refactor/english-and-catalan-only"), "got: \(builtCommand)")
            XCTAssertTrue(builtCommand.contains("Remove Other Languages"), "got: \(builtCommand)")
        }
    }

    func testBuildCodexAgentCommandWithoutBypassCanAllowOutsideWorktreeWithPrompts() throws {
        let workstreamID = try XCTUnwrap(UUID(uuidString: "12345678-1234-1234-1234-123456789abc"))
        let command = CodingCLICommandBuilder.buildAgentCommand(
            cli: .codex,
            cliPath: "/usr/local/bin/codex",
            workingDirectory: "/tmp/worktree",
            projectName: "dockyard",
            workstreamName: "switch-cli",
            workstreamID: workstreamID,
            tmuxPath: nil,
            useTmux: false,
            bypassPermissions: false,
            allowOutsideWorktree: true,
            autoRenameBranch: false,
            envVars: [:],
            supportsSessionName: false
        )

        XCTAssertTrue(command.intermediateCommands[0].contains("--sandbox danger-full-access"))
        XCTAssertTrue(command.intermediateCommands[0].contains("--ask-for-approval on-request"))
        XCTAssertFalse(command.intermediateCommands[0].contains("--dangerously-bypass-approvals-and-sandbox"))
    }

    func testBuildClaudeAgentCommandWithoutBypassAllowsLiveDangerousModeSwitch() throws {
        let id = try XCTUnwrap(UUID(uuidString: "12345678-1234-1234-1234-123456789abc"))
        let command = CodingCLICommandBuilder.buildAgentCommand(
            cli: .claude,
            cliPath: "/usr/local/bin/claude",
            workingDirectory: "/tmp/worktree",
            projectName: "demo",
            workstreamName: "ws",
            workstreamID: id,
            tmuxPath: nil,
            useTmux: false,
            bypassPermissions: false,
            allowOutsideWorktree: true,
            autoRenameBranch: false,
            envVars: [:],
            supportsSessionName: true,
            hookInvocation: nil
        )

        XCTAssertTrue(command.intermediateCommands[0].contains("--allow-dangerously-skip-permissions"))
        XCTAssertTrue(command.intermediateCommands[1].contains("--allow-dangerously-skip-permissions"))
        XCTAssertFalse(command.intermediateCommands[0].contains("--permission-mode bypassPermissions"))
    }

    func testBuildClaudeAgentCommandBypassStartsInBypassPermissionMode() throws {
        let id = try XCTUnwrap(UUID(uuidString: "12345678-1234-1234-1234-123456789abc"))
        let command = CodingCLICommandBuilder.buildAgentCommand(
            cli: .claude,
            cliPath: "/usr/local/bin/claude",
            workingDirectory: "/tmp/worktree",
            projectName: "demo",
            workstreamName: "ws",
            workstreamID: id,
            tmuxPath: nil,
            useTmux: false,
            bypassPermissions: true,
            allowOutsideWorktree: true,
            autoRenameBranch: false,
            envVars: [:],
            supportsSessionName: true,
            hookInvocation: nil
        )

        XCTAssertTrue(command.intermediateCommands[0].contains("--permission-mode bypassPermissions"))
        XCTAssertTrue(command.intermediateCommands[1].contains("--permission-mode bypassPermissions"))
        XCTAssertFalse(command.intermediateCommands[0].contains("--allow-dangerously-skip-permissions"))
        XCTAssertFalse(command.intermediateCommands[0].contains("--dangerously-skip-permissions"))
    }

    func testBuildClaudeAgentCommandUsesSessionNameForNameFlag() throws {
        let id = try XCTUnwrap(UUID(uuidString: "12345678-1234-1234-1234-123456789abc"))
        let command = CodingCLICommandBuilder.buildAgentCommand(
            cli: .claude,
            cliPath: "/usr/local/bin/claude",
            workingDirectory: "/tmp/worktree",
            projectName: "demo",
            workstreamName: "ws",
            sessionName: "fix-login-timeout",
            workstreamID: id,
            tmuxPath: "/opt/homebrew/bin/tmux",
            useTmux: true,
            bypassPermissions: false,
            allowOutsideWorktree: true,
            autoRenameBranch: false,
            envVars: [:],
            supportsSessionName: true,
            hookInvocation: nil
        )

        XCTAssertTrue(command.intermediateCommands[0].contains("--name fix-login-timeout"))
        XCTAssertTrue(command.intermediateCommands[1].contains("--name fix-login-timeout"))
        XCTAssertFalse(command.intermediateCommands[0].contains("--name ws"))
        // The tmux session must keep the stable workstream name so respawns
        // reattach instead of creating a new session after a branch rename.
        let tmuxSession = TmuxSession.sessionName(project: "demo", workstream: "ws", role: "agent")
        XCTAssertTrue(command.finalCommand.contains(tmuxSession))
    }

    func testBuildClaudeAgentCommandDefaultsSessionNameToWorkstreamName() throws {
        let id = try XCTUnwrap(UUID(uuidString: "12345678-1234-1234-1234-123456789abc"))
        let command = CodingCLICommandBuilder.buildAgentCommand(
            cli: .claude,
            cliPath: "/usr/local/bin/claude",
            workingDirectory: "/tmp/worktree",
            projectName: "demo",
            workstreamName: "ws",
            workstreamID: id,
            tmuxPath: nil,
            useTmux: false,
            bypassPermissions: false,
            allowOutsideWorktree: true,
            autoRenameBranch: false,
            envVars: [:],
            supportsSessionName: true,
            hookInvocation: nil
        )

        XCTAssertTrue(command.intermediateCommands[0].contains("--name ws"))
        XCTAssertTrue(command.intermediateCommands[1].contains("--name ws"))
    }

    func testBuildClaudeAgentCommandIncludesSettingsFlag() {
        let id = UUID()
        let settingsURL = URL(fileURLWithPath: "/tmp/dockyard-test/settings.json")
        let hookInvocation = AgentHookInvocation(
            generatedConfigURL: settingsURL,
            commandConfigOverrides: [],
            commandFlags: []
        )
        let command = CodingCLICommandBuilder.buildAgentCommand(
            cli: .claude,
            cliPath: "/usr/local/bin/claude",
            workingDirectory: "/tmp/worktree",
            projectName: "demo",
            workstreamName: "ws",
            workstreamID: id,
            tmuxPath: nil,
            useTmux: false,
            bypassPermissions: false,
            allowOutsideWorktree: true,
            autoRenameBranch: false,
            envVars: [:],
            supportsSessionName: true,
            hookInvocation: hookInvocation
        )
        XCTAssertTrue(command.finalCommand.contains("--settings /tmp/dockyard-test/settings.json"),
                      "expected --settings flag in command, got: \(command.finalCommand)")
    }

    func testBuildClaudeAgentCommandWithoutSettingsHasNoFlag() {
        let id = UUID()
        let command = CodingCLICommandBuilder.buildAgentCommand(
            cli: .claude,
            cliPath: "/usr/local/bin/claude",
            workingDirectory: "/tmp/worktree",
            projectName: "demo",
            workstreamName: "ws",
            workstreamID: id,
            tmuxPath: nil,
            useTmux: false,
            bypassPermissions: false,
            allowOutsideWorktree: true,
            autoRenameBranch: false,
            envVars: [:],
            supportsSessionName: true,
            hookInvocation: nil
        )
        XCTAssertFalse(command.finalCommand.contains("--settings"),
                       "expected no --settings flag, got: \(command.finalCommand)")
    }

    func testBuildCodexAgentCommandIncludesHookConfigOverrides() throws {
        let workstreamID = try XCTUnwrap(UUID(uuidString: "12345678-1234-1234-1234-123456789abc"))
        let hookInvocation = AgentHookInvocation(
            generatedConfigURL: nil,
            commandConfigOverrides: [
                #"hooks.UserPromptSubmit=[{hooks=[{type="command",command="true",timeout=10}]}]"#,
                #"hooks.PermissionRequest=[{hooks=[{type="command",command="true",timeout=10}]}]"#,
                #"hooks.Stop=[{hooks=[{type="command",command="true",timeout=10}]}]"#,
            ],
            commandFlags: ["--dangerously-bypass-hook-trust"]
        )

        let command = CodingCLICommandBuilder.buildAgentCommand(
            cli: .codex,
            cliPath: "/usr/local/bin/codex",
            workingDirectory: "/tmp/worktree",
            projectName: "dockyard",
            workstreamName: "switch-cli",
            workstreamID: workstreamID,
            tmuxPath: nil,
            useTmux: false,
            bypassPermissions: true,
            allowOutsideWorktree: false,
            autoRenameBranch: false,
            envVars: [:],
            supportsSessionName: false,
            hookInvocation: hookInvocation
        )

        for builtCommand in command.intermediateCommands.prefix(2) {
            XCTAssertTrue(builtCommand.contains("--config 'hooks.UserPromptSubmit="), "got: \(builtCommand)")
            XCTAssertTrue(builtCommand.contains("--config 'hooks.PermissionRequest="), "got: \(builtCommand)")
            XCTAssertTrue(builtCommand.contains("--config 'hooks.Stop="), "got: \(builtCommand)")
            XCTAssertTrue(builtCommand.contains("--dangerously-bypass-hook-trust"), "got: \(builtCommand)")
            XCTAssertTrue(builtCommand.contains("--dangerously-bypass-approvals-and-sandbox"), "got: \(builtCommand)")
            XCTAssertFalse(builtCommand.contains("--sandbox"), "got: \(builtCommand)")
            XCTAssertFalse(builtCommand.contains("--ask-for-approval"), "got: \(builtCommand)")
        }
    }

    func testBuildCodexAgentCommandWithoutHooksHasNoTrustBypassFlag() throws {
        let workstreamID = try XCTUnwrap(UUID(uuidString: "12345678-1234-1234-1234-123456789abc"))
        let command = CodingCLICommandBuilder.buildAgentCommand(
            cli: .codex,
            cliPath: "/usr/local/bin/codex",
            workingDirectory: "/tmp/worktree",
            projectName: "dockyard",
            workstreamName: "switch-cli",
            workstreamID: workstreamID,
            tmuxPath: nil,
            useTmux: false,
            bypassPermissions: false,
            allowOutsideWorktree: false,
            autoRenameBranch: false,
            envVars: [:],
            supportsSessionName: false,
            hookInvocation: nil
        )

        XCTAssertFalse(command.intermediateCommands[0].contains("--dangerously-bypass-hook-trust"))
        XCTAssertFalse(command.intermediateCommands[0].contains("--config"))
    }

    func testBuildClaudeAgentCommandWithInitialPromptAppendsQuotedArgument() throws {
        let workstreamID = try XCTUnwrap(UUID(uuidString: "12345678-1234-1234-1234-123456789abc"))
        let prompt = "Implement GitHub issue #42: Fix \"auth\" & 'login'\n\nSource: https://github.com/test/repo/issues/42\n\nHandle $PATH & `cmd`."
        let command = CodingCLICommandBuilder.buildAgentCommand(
            cli: .claude,
            cliPath: "/usr/local/bin/claude",
            workingDirectory: "/tmp/worktree",
            projectName: "dockyard",
            workstreamName: "issue-42",
            workstreamID: workstreamID,
            tmuxPath: nil,
            useTmux: false,
            bypassPermissions: false,
            allowOutsideWorktree: false,
            autoRenameBranch: false,
            envVars: [:],
            supportsSessionName: false,
            initialPrompt: prompt
        )

        let expectedQuoted = CommandBuilder.shellQuote(prompt)
        XCTAssertTrue(command.intermediateCommands[0].hasSuffix(" " + expectedQuoted))
        XCTAssertTrue(command.finalCommand.contains("Implement GitHub issue #42"))
        try assertShellCanParse(command.finalCommand)
    }

    func testBuildCodexAgentCommandWithInitialPromptAppendsQuotedArgument() throws {
        let workstreamID = try XCTUnwrap(UUID(uuidString: "12345678-1234-1234-1234-123456789abc"))
        let prompt = "Implement GitHub issue #42: Fix \"auth\" & 'login'\n\nSource: https://github.com/test/repo/issues/42"
        let command = CodingCLICommandBuilder.buildAgentCommand(
            cli: .codex,
            cliPath: "/usr/local/bin/codex",
            workingDirectory: "/tmp/worktree",
            projectName: "dockyard",
            workstreamName: "issue-42",
            workstreamID: workstreamID,
            tmuxPath: nil,
            useTmux: false,
            bypassPermissions: false,
            allowOutsideWorktree: false,
            autoRenameBranch: false,
            envVars: [:],
            supportsSessionName: false,
            initialPrompt: prompt
        )

        let expectedQuoted = CommandBuilder.shellQuote(prompt)
        XCTAssertTrue(command.intermediateCommands[0].hasSuffix(" " + expectedQuoted))
        XCTAssertTrue(command.finalCommand.contains("Implement GitHub issue #42"))
        try assertShellCanParse(command.finalCommand)
    }

    func testBuildAgyAgentCommandFreshWorkspaceWithInitialPromptUsesInteractiveFlag() throws {
        let workstreamID = try XCTUnwrap(UUID(uuidString: "12345678-1234-1234-1234-123456789abc"))
        let prompt = "Implement GitHub issue #42: Fix crash"
        let command = CodingCLICommandBuilder.buildAgentCommand(
            cli: .agy,
            cliPath: "/usr/local/bin/agy",
            workingDirectory: "/tmp/non_existent_agy_dir_\(UUID().uuidString)",
            projectName: "dockyard",
            workstreamName: "issue-42",
            workstreamID: workstreamID,
            tmuxPath: nil,
            useTmux: false,
            bypassPermissions: false,
            allowOutsideWorktree: false,
            autoRenameBranch: false,
            envVars: [:],
            supportsSessionName: false,
            initialPrompt: prompt
        )

        let expectedQuoted = CommandBuilder.shellQuote(prompt)
        XCTAssertEqual(command.intermediateCommands.count, 1)
        XCTAssertTrue(command.intermediateCommands[0].contains("--prompt-interactive \(expectedQuoted)"))
        XCTAssertTrue(command.finalCommand.contains("--prompt-interactive"))
        try assertShellCanParse(command.finalCommand)
    }

    func testBuildAgyAgentCommandResumingWithInitialPromptPassesInteractiveFlag() throws {
        let prompt = "Implement GitHub issue #42: Fix crash"
        let command = CodingCLICommandBuilder.buildAgyAgentCommand(
            cliPath: "/usr/local/bin/agy",
            workingDirectory: "/tmp/dockyard worktree",
            bypassPermissions: false,
            existingConversationID: .some("conv-issue-42"),
            initialPrompt: prompt
        )

        let expectedQuoted = CommandBuilder.shellQuote(prompt)
        XCTAssertEqual(command.intermediateCommands.count, 3)
        XCTAssertTrue(command.intermediateCommands[0].contains("--resume conv-issue-42 --prompt-interactive \(expectedQuoted)"))
        XCTAssertTrue(command.intermediateCommands[1].contains("/usr/local/bin/agy --prompt-interactive \(expectedQuoted)"))
        XCTAssertFalse(command.finalCommand.contains("--continue"))
        XCTAssertTrue(command.finalCommand.contains("--prompt-interactive"))
        XCTAssertTrue(command.finalCommand.contains("Implement GitHub issue #42: Fix crash"))
        try assertShellCanParse(command.finalCommand)
    }

    func testBuildOpenCodeAgentCommandWithInitialPromptPassesPromptFlag() throws {
        let workstreamID = try XCTUnwrap(UUID(uuidString: "12345678-1234-1234-1234-123456789abc"))
        let prompt = "Implement GitHub issue #42: Fix crash"
        let command = CodingCLICommandBuilder.buildAgentCommand(
            cli: .opencode,
            cliPath: "/opt/homebrew/bin/opencode",
            workingDirectory: "/tmp/worktree",
            projectName: "dockyard",
            workstreamName: "issue-42",
            workstreamID: workstreamID,
            tmuxPath: nil,
            useTmux: false,
            bypassPermissions: false,
            allowOutsideWorktree: false,
            autoRenameBranch: false,
            envVars: [:],
            supportsSessionName: false,
            initialPrompt: prompt
        )

        let expectedQuoted = CommandBuilder.shellQuote(prompt)
        XCTAssertEqual(command.intermediateCommands.count, 1)
        XCTAssertEqual(command.intermediateCommands[0], "/opt/homebrew/bin/opencode --prompt \(expectedQuoted)")
        XCTAssertTrue(command.finalCommand.contains("/opt/homebrew/bin/opencode --prompt"))
        try assertShellCanParse(command.finalCommand)
    }

    func testBuildPiAgentCommandWithInitialPromptPassesPositionalArg() throws {
        let workstreamID = try XCTUnwrap(UUID(uuidString: "12345678-1234-1234-1234-123456789abc"))
        let prompt = "Implement GitHub issue #42: Fix crash"
        let command = CodingCLICommandBuilder.buildAgentCommand(
            cli: .pi,
            cliPath: "/opt/homebrew/bin/pi",
            workingDirectory: "/tmp/worktree",
            projectName: "dockyard",
            workstreamName: "issue-42",
            workstreamID: workstreamID,
            tmuxPath: nil,
            useTmux: false,
            bypassPermissions: false,
            allowOutsideWorktree: false,
            autoRenameBranch: false,
            envVars: [:],
            supportsSessionName: false,
            initialPrompt: prompt
        )

        let expectedQuoted = CommandBuilder.shellQuote(prompt)
        XCTAssertEqual(command.intermediateCommands.count, 1)
        XCTAssertEqual(command.intermediateCommands[0], "/opt/homebrew/bin/pi \(expectedQuoted)")
        XCTAssertTrue(command.finalCommand.contains("/opt/homebrew/bin/pi"))
        try assertShellCanParse(command.finalCommand)
    }

    func testBuildAgentCommandsWithEmptyOrWhitespacePromptIgnorePrompt() throws {
        let workstreamID = try XCTUnwrap(UUID(uuidString: "12345678-1234-1234-1234-123456789abc"))
        for cli in CodingCLI.allCases {
            let command = CodingCLICommandBuilder.buildAgentCommand(
                cli: cli,
                cliPath: "/usr/local/bin/\(cli.rawValue)",
                workingDirectory: "/tmp/non_existent_\(UUID().uuidString)",
                projectName: "dockyard",
                workstreamName: "issue-empty",
                workstreamID: workstreamID,
                tmuxPath: nil,
                useTmux: false,
                bypassPermissions: false,
                allowOutsideWorktree: false,
                autoRenameBranch: false,
                envVars: [:],
                supportsSessionName: false,
                initialPrompt: "   \n\t  "
            )

            XCTAssertFalse(command.finalCommand.contains("--prompt"))
            XCTAssertFalse(command.finalCommand.contains("issue-empty'"))
        }
    }
}
