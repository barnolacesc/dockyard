# Terminal Spawning Architecture

How Dockyard spawns terminals, delivers commands to Ghostty, and manages
the coding agent, setup scripts, and run scripts in both tmux and non-tmux modes.

## How Ghostty Receives a Command

`TerminalView` (Sources/Terminal/TerminalView.swift) creates a
`ghostty_surface_config_s` struct via the C API and sets three key fields:

- `config.command` -- the shell command string Ghostty will spawn
- `config.working_directory` -- the worktree path
- `config.env_vars` / `config.env_var_count` -- environment variables

It then calls `ghostty_surface_new(app, &cfg)` to create the terminal surface.
The command is passed as raw shell syntax; Ghostty's platform layer handles
execution.

## Environment Variables

`WorkstreamEnvironment.variables()` (Sources/Models/WorkstreamEnvironment.swift)
builds the environment injected into every workstream terminal:

| Variable | Value |
|----------|-------|
| `DY_PROJECT` | Project name |
| `DY_WORKSTREAM` | Workstream name |
| `DY_PROJECT_DIR` | Project root directory |
| `DY_WORKTREE_DIR` | Worktree / working directory |
| `DY_PORT` | Port number derived from working directory |
| `DY_DEFAULT_BRANCH` | Default branch (main, master, etc.) |
| `CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS` | `1` if agent teams flag is on |

For non-tmux terminal tabs, `TMUX` and `TMUX_PANE` are explicitly cleared to
prevent session inheritance from a parent tmux.

## The Three Terminal Types

### 1. Coding Agent (`.agent` tab)

`CodingCLICommandBuilder.buildAgentCommand()` constructs the command:

- Claude: `claude --resume <sessionID>` (or `--session-id` for a fresh session)
- Claude: `--teammate-mode tmux` if tmux mode is enabled
- Claude: `--permission-mode bypassPermissions` when dangerous permissions are enabled
- Claude: `--allow-dangerously-skip-permissions` otherwise, so users can switch modes in the live session
- Codex: `codex resume --last` (or fresh `codex`) with `-C <dir>`
- Codex: `--dangerously-bypass-approvals-and-sandbox` when dangerous permissions are enabled
- Codex: explicit `--sandbox <mode> --ask-for-approval on-request` otherwise
- `CommandBuilder.withFallback()` provides graceful fallback from resume to fresh

### 2. Setup Script

Loaded from `.dockyard.json` via `ScriptConfig.load()`. Wrapped as:

```
shell -lic 'setup-command; printf "\nSetup completed in this terminal.\n"'
```

Preloaded before the UI is visible via `preloadSurfaces()`.

### 3. Run Script

Also from `.dockyard.json`. Only starts when the user clicks "Start".

If the dy-run launcher is available, the command is wrapped as:

```
dy-run --workstream-id <uuid> -- shell -lic 'command'
```

The launcher `exec`s the user's command (preserving PID and PTY) while forking a
monitor child that polls for listening TCP ports via `proc_*` APIs and writes
state to `~/Library/Caches/dockyard/run-state/<workstream-id>.json`.

## Tmux Mode vs Non-Tmux Mode

### Non-tmux

The command goes straight to Ghostty. The terminal dies with the surface.

### Tmux

`TmuxSession.wrapCommand()` (Sources/Models/TmuxSession.swift) wraps everything:

```
shell -lc "exec sh -c '
  (tmux -L dockyard start-server;
   tmux -L dockyard source-file /path/to/tmux.conf;
   tmux -L dockyard set-hook -gu pane-died);
  exec tmux -L dockyard new-session -A -s <session> [-e VAR=VAL ...] <command>
'"
```

Key details:

- **Dedicated socket** `-L dockyard` isolates from the user's tmux.
- Codex and Antigravity use `dockyard/<workstream-uuid>/codex` and
  `dockyard/<workstream-uuid>/agy`. Other providers use
  `dockyard/<project>/<workstream>/agent`. Dockyard also records
  `DY_WORKSTREAM_ID` and `DY_CODING_CLI` in the tmux agent session so a
  rename or a change of provider can be checked during reconnection.
- **`new-session -A`** attaches to an existing session if present, providing
  persistence across app restarts.
- **Env vars** are passed via `-e` flags on the tmux command.
- **Config**: no status bar, no prefix key, mouse passthrough,
  `remain-on-exit on`, 50k line scrollback.

## Full Wrapping Chain

Worst case for a run script with tmux (3 layers):

```
User clicks "Start"
  -> runScriptCommand():
       "dy-run --workstream-id UUID -- shell -lic '...'"
  -> TmuxSession.wrapCommand():
       "shell -lc 'exec sh -c ...tmux new-session...'"
  -> TerminalView(command: finalCommand)
  -> ghostty_surface_config.command = finalCommand
  -> Ghostty spawns shell
```

## Surface Lifecycle

Surfaces are cached by UUID in `TerminalSurfaceCache`. IDs are deterministic:

| Type | Surface ID |
|------|------------|
| Agent | workstreamID directly |
| Setup | `derived(workstreamID, "env-setup-0")` |
| Run | `derived(workstreamID, "env-run-{generation}")` |
| Terminal tabs | `derived(workstreamID, "terminal-{count}")` |
| Project terminal | `derived(projectID, "project-root-terminal")` |
| Floating tab | A UUID saved with the panel's tab order |

Run script generation increments on restart, forcing a new surface. Agent
surfaces auto-respawn on close. Terminal tabs close and remove themselves.

## Reconnecting after an app restart

When Tmux Mode is enabled, startup tool detection reads the live panes on the
app's dedicated tmux socket. Dockyard matches each session to an open
workstream and its configured provider, then creates a hidden terminal client
for it. The selected project and tabs stay in place. Background connections
use an attach-only command that checks the pane PID and session ID on the
server. They never run setup scripts, launch a provider, or send an initial
prompt. A workstream with no matching session stays unloaded until visited.
Dead panes, ambiguous identities, run scripts and sessions for archived
workstreams are skipped. The normal launch path still handles a workstream
opened explicitly.

Floating tabs persist their surface IDs, display order and selection. Each
project remembers whether its root terminal is open and whether Overview
is selected. With Tmux Mode on, these shells use the separate
`dockyard-terminals` socket and `terminal-tmux.conf` with `remain-on-exit`
off. A normal shell exit closes the tab. Closing a tab explicitly ends only
its matching session. Minimizing the panel or quitting the app leaves the
shell running.

On launch, Dockyard attaches only saved terminals with a matching session
name, surface marker and live pane. It never starts a missing shell in the
background. A visible tab can start a fresh shell if its process has ended.
Workstream terminal tabs and scripts keep their existing lifecycle.

When no display is active at terminal startup, Dockyard loads a bundled
Ghostty override for that launch to avoid requiring a Core Video display
link. The user's Ghostty configuration stays unchanged.

The source updater checks live sessions again before restarting. It warns if
a protected terminal or Coding Agent lacks a verified tmux session, or if an
unprotected terminal has a job that needs confirmation. Cancelling leaves the
running app in place.
Restarting macOS or stopping the tmux server ends those sessions.

## Workstream Creation to Running Terminal

1. User clicks "+" in sidebar -> `addWorkstream()` creates git worktree,
   generates name, creates `Workstream` model.
2. `ContentView` sets selection to the new workstream, renders
   `TerminalContainerView`.
3. `TerminalContainerView.onAppear` loads `ScriptConfig`, builds the claude
   command, computes env vars, restores or initializes tabs.
4. `preloadSurfaces()` creates `TerminalView` instances for agent and setup
   (if configured) before the UI is visible.
5. `SingleTerminalView` (NSViewControllerRepresentable bridge) adds the
   `TerminalView` as a subview, constrains it to fill, and optionally makes
   it first responder.
6. Ghostty renders to the view's CALayer and processes input events forwarded
   by `TerminalView`.

## Key Files

| File | Role |
|------|------|
| `Sources/Terminal/TerminalApp.swift` | Ghostty app lifecycle, runtime callbacks |
| `Sources/Terminal/TerminalView.swift` | NSView hosting Ghostty surface, input handling |
| `Sources/Views/Workspace/TerminalContainerView.swift` | Tab management, surface cache, command building |
| `Sources/Models/CommandBuilder.swift` | Shell command escaping and construction |
| `Sources/Models/TmuxSession.swift` | Tmux session naming, command wrapping, config |
| `Sources/Models/ScriptConfig.swift` | Loads setup/run/teardown from .dockyard.json |
| `Sources/Views/Workspace/EnvironmentTabView.swift` | UI for setup/run scripts, launch logic |
| `Sources/Models/RunLauncher.swift` | dy-run binary discovery and command wrapping |
| `Sources/Launcher/main.swift` | Port monitor implementation |
| `Sources/Models/WorkstreamEnvironment.swift` | Environment variable injection |
