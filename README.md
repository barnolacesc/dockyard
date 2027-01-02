<p align="center">
  <img src="https://raw.githubusercontent.com/barnolacesc/dockyard/main/Resources/Assets.xcassets/AppIcon.appiconset/icon_256x256.png" width="128" height="128" alt="Dockyard">
</p>

<h1 align="center">Dockyard</h1>

<p align="center">
  <strong>AI-powered development workspace for macOS</strong><br>
  Git worktrees, coding agent sessions, and dev servers in a single native app.
</p>

<p align="center">
  <a href="https://dockyard.barnola.net">Website</a> &middot;
  <a href="https://github.com/barnolacesc/dockyard/releases/latest">Download</a>
</p>

<p align="center">
  <img src="https://img.shields.io/github/license/barnolacesc/dockyard?color=5B2333" alt="License">
  <img src="https://img.shields.io/github/stars/barnolacesc/dockyard?color=5B2333" alt="Stars">
</p>

---

## Get Started

### Install

```bash
brew install --cask barnolacesc/tap/dockyard
```

Or [download the latest release](https://github.com/barnolacesc/dockyard/releases/latest). Upgrade later with `brew upgrade --cask dockyard`.

Homebrew also installs the `dy` command-line tool. If you installed via DMG, install the CLI from Settings > Environment.

On corporate or locked-down machines, Dockyard can be built and updated entirely from source — no DMG required. See [docs/install-from-source.md](docs/install-from-source.md). Security review material: [SECURITY.md](SECURITY.md), [PRIVACY.md](PRIVACY.md), [THREAT_MODEL.md](THREAT_MODEL.md), [docs/vendor-risk.md](docs/vendor-risk.md).

### Use it

1. **Open Dockyard** and add a project by clicking the `+` button in the sidebar, then selecting a repository directory.
2. **Create a workstream** with `Cmd+N`. Dockyard sets up a git worktree and launches your selected coding CLI automatically.
3. **Start building.** Add terminals (`Cmd+T`), browsers (`Cmd+B`), editors (`Cmd+O`), or configure [run scripts](#script-configuration) to auto-detect your dev server.
4. **Ship it.** Archive the workstream with `Cmd+Shift+W` when the branch is merged; teardown scripts run automatically.

---

## What is Dockyard?

Dockyard is a native macOS app built on [Ghostty](https://ghostty.org)'s GPU-rendered terminal. It manages multiple parallel development tasks, each in its own git worktree with a dedicated coding agent, terminal, and browser.

**One project, many workstreams, all at native speed.**

### Features

- **Git Worktrees** &mdash; Each workstream gets its own branch and worktree. Switch between tasks without stashing. In **Project Overview → Git Worktrees**, follow cleanup as it runs and see why a worktree or local branch was kept.
- **[Shared files](docs/shared-files.md)** &mdash; In Project Overview, choose **Compare workstreams** to find shared paths before review. Open either task or mute a pair while the overlap stays the same.
- **Selectable Coding CLI** &mdash; Run Claude Code, Codex, OpenCode, Antigravity CLI, or Pi in the Agent tab. Capabilities vary by CLI as documented below.
- **Tmux Persistence** &mdash; Coding Agents, floating tabs and project terminals can keep running while Dockyard restarts.
- **Setup & Run Scripts** &mdash; Configure setup, run, and teardown scripts per project via `.dockyard.json`. Environment tab with split-pane terminals, Start/Rerun (⌘⇧⏎).
- **Embedded Browser** &mdash; WKWebView tab with automatic port detection. The browser navigates to the port your run script opens.
- **Floating Attention Bar** &mdash; Use your regular browser and reply to waiting agents from a movable bar above it.
- **[Mobile Companion](https://dockyard.barnola.net/docs/#mobile-companion)** &mdash; Resume a workstream on your phone. Tap an alert to open the task that needs input or stopped with an error.
- **Agent Browser** &mdash; Optional [Terminal Browser](https://terminal-browser.com/) tab that gives Claude Code or Codex a visible Chromium browser it can inspect and control. Install it separately with `brew install terminal-browser`; Dockyard never downloads or upgrades it automatically.
- **Code Editor** &mdash; Launches your configured terminal editor (such as `nvim .`) directly in a native GPU-rendered terminal tab with ⌘O.
- **Mac Dictation** &mdash; Press the Mac's Dictation key (F5/microphone) in Agent and Terminal tabs, just like in standalone Ghostty.
- **GitHub Integration** &mdash; Repo info, open PRs, and branch PR status via the `gh` CLI.
- **Dynamic Tabs** &mdash; Open as many terminals, browsers, and editors as you need. Close with Cmd+W or Ctrl+D.
- **Update Notifications** &mdash; Checks for new versions and shows a badge in the sidebar.
- **Keyboard-first** &mdash; Every action has a shortcut. Cmd+1-9 for tabs, Cmd+Return for agent, Cmd+T for terminal, Cmd+B for browser, Cmd+O for editor.

### Coding CLI support

Dockyard launches each detected CLI in the workstream directory. Tmux
persistence is provided by Dockyard's dedicated tmux session and does not imply
that the CLI itself supports resume after that session exits.

| Capability | Claude Code | Codex | OpenCode | Antigravity CLI | Pi |
|---|---:|---:|---:|---:|---:|
| Direct launch in a workstream | Yes | Yes | Yes | Yes | Yes |
| Model override from Mobile Companion | Yes | Yes | Yes | Yes | Yes |
| Dockyard tmux persistence | Yes | Yes | Yes | Yes | Yes |
| CLI session resume after tmux exits | Yes | Yes | No | No | No |
| Dockyard agent-status hooks | Yes | Yes | No | Yes | No |
| Subagent details on the Agent tab | Yes | 0.180.0+ | No | Yes | No |
| Dangerous permission bypass | Yes | Yes | No | No | No |
| Automatic branch rename | Yes | Yes | Yes | No | No |
| Agent Teams | Yes | No | No | No | No |

On your phone, tap an active workstream to open **Terminal**. **Commands** shows the latest commands Dockyard can identify in the terminal output, newest first. Expand **Changes and activity** for Git details and the full timeline.

On first use, Companion opens the workstream selected on the Mac. Later it restores your last phone view, including an explicit return to the inbox. A notification link takes priority. If its workstream has closed, you return to the inbox. Text drafts stay on the phone by workstream. After sleep or a lost connection, check the last confirmed update and review any unconfirmed send before retrying. Companion never resends it automatically.

When creating a workstream, keep the Mac defaults or choose an installed Coding Agent and a model. Companion offers local Codex model suggestions and Claude aliases. For any agent, you can enter a model ID supported by that CLI. The choice applies only to that workstream, including future launches.

OpenCode support uses its per-launch configuration to supply Dockyard's
auto-rename instructions; it does not change the project's own OpenCode files.
Dockyard otherwise starts the detected `opencode` executable directly and can
keep that process alive through tmux, but it does not add OpenCode-specific
resume, hook, or permission-bypass flags.

Click the **subagent count on the Agent tab** to see each active subagent's
role, hook identifier, latest reported event and time. A question bubble
marks a request for input or approval as the latest event. It can remain
visible until another hook arrives. When no subagents have been reported,
the count stays hidden. Dockyard uses [lifecycle hooks](docs/sidebar-and-toolbar.md#subagents-on-the-agent-tab)
for this view and never opens conversation transcripts.

### iPhone notifications

1. Enable **Settings → Mobile Companion** on the Mac. Use a private HTTPS reverse proxy or [Tailscale Serve](https://tailscale.com/docs/reference/tailscale-cli/serve) to forward the site's root to the Companion (default `http://127.0.0.1:7890`). Set **Custom Base URL** to that HTTPS address. The setting changes the QR code and links, so the proxy must already be running.
2. On [iOS 16.4 or later](https://webkit.org/blog/13878/web-push-for-web-apps-on-ios-and-ipados/), scan the HTTPS QR code in Safari, choose **Share → Add to Home Screen**, and keep **Open as Web App** enabled if offered. Open Dockyard from that icon. Enter the Mac's pairing code if prompted.
3. Tap the inbox bell, choose **Enable Push**, allow notifications, then **Send Test**. Check Notification Center. To test with the phone locked, use **Send Test Push** on the Mac.

Keep Dockyard running and Mobile Companion enabled. The Mac sends encrypted Web Push messages through Apple's push service even when the phone app is closed. Agent alerts respect muted workstreams and are independent of desktop banners. When you are watching the agent on the Mac, alerts pause until the Mac has been idle for 45 seconds. Changing the pairing token or clearing subscriptions requires enabling push again on each phone.

The phone alerts you when the agent needs input or encounters an error. Routine progress, completions and terminal alerts stay quiet on the phone. Use **…** in the inbox or open **Commands** to mark a workstream read or unread, or mute it on both devices. The Mac saves these choices. Reading a request leaves it waiting for your decision.

### Floating Attention Bar

In **Attention**, choose **Open Brave** (or your browser's name) to bring
your usual browser to the front with a floating bar above it. This keeps
your browser profile, signed-in accounts, and extensions in the browser.
The arrow next to the button offers YouTube and X shortcuts and a browser
picker. The picker only affects Attention and defaults to the system browser.

Choose **Floating bar** on its own if you already have the right window
open or want to use another app. Drag the handle to move it. The bar shows
only workstreams whose Coding Agent is waiting for input. Use the count
to see the complete list.

Select a workstream to read its live terminal, type a reply, or choose an
option. The preview collapses when the agent resumes. **Open workstream**
returns to Dockyard and can reconnect an unattached terminal. Closing the
bar or leaving Attention does not close any browser windows.

### Agent Browser

Start your local preview and ask the Coding Agent to check a page. With
Terminal Browser installed and [Full control](docs/cli.md#enabling-or-revoking-control)
enabled, the agent can open its workstream’s **Agent Browser** in
the background. You can keep typing in the current tab. Repeat requests
reuse the same verified browser.

Dockyard supplies instructions to Claude Code and Codex. Other agents can
use the same [local command](docs/cli.md#open-the-agent-browser) from
their own workstream.

```sh
dy agent-browser open --json
```

You can still click the globe with a chevron to open the tab yourself.
The regular Browser button (`Cmd+B`) opens your separate WKWebView preview.
Install the optional tool with `brew install terminal-browser`. Dockyard
leaves installation, updates and shutdown to you.

On a paired phone, open a task and tap **Browser** to preview the agent’s original
local tab. For [limited control](docs/companion-browser-preview.md#temporary-phone-control),
tap **Request control**, compare the code and approve on the Mac. Refresh before
each scroll or tap. Choose **Return to agent** on either device to finish.
Regular WKWebView tabs stay on the Mac.

### Command-Line Interface (`dy`)

Dockyard bundles a `dy` CLI (`Contents/Helpers/dy-cli` via a unified `/usr/local/bin/dy` launcher) for both humans and local coordinator agents. Install or migrate it from **Settings > Environment** or by running `dy --install`.

- **Open directories** (backwards compatible): `dy`, `dy .`, `dy <directory>`, `dy open <directory>`, `dy -- <directory>`.
- **Inspect workstreams, resources, and orphan tmux sessions**:
  ```bash
  dy doctor --json
  dy project list --json
  dy workstream list --project my-app --include-orphans --json
  dy resources --project my-app --json
  ```
- **Safely preview and close idle targets** (preserves worktrees, local files, branches, and PRs; never purges):
  ```bash
  dy workstream close "$WS_ID" --if-idle --keep-worktree --dry-run --json
  dy workstream close "$WS_ID" --if-idle --keep-worktree --expect-revision "$REV" --json
  dy sessions close "$SESSION_ID" --if-idle --dry-run --json
  ```
- **Coordinate agents** (idempotent messaging, cooperative pause/resume, and JSONL watch):
  ```bash
  printf '%s\n' 'Finish the current turn and yield.' | dy workstream message "$WS_ID" --stdin --request-id "$REQ_ID" --json
  dy workstream pause "$WS_ID" --after-current --reason "Memory pressure" --json
  dy workstream resume "$WS_ID" --json
  dy watch --project my-app --jsonl
  ```

Control happens over a private same-user Unix domain socket (`0600`) with Mobile Companion off and read/control permission separation configurable in **Settings > Environment**. See [docs/cli.md](docs/cli.md) for the full command reference, exit codes, permissions policy, and per-provider limitations.

### Tmux Mode

Enable **Tmux Mode** in Settings before opening a Coding Agent, a project terminal or a floating terminal tab. When an update is ready, click **Restart Now**. Dockyard reconnects to those running sessions across all projects, including background terminals and minimized floating tabs. It remembers the tab order and selection without replaying commands.

Dockyard asks before restarting if it finds an unprotected agent, an unverified session or a busy terminal outside tmux. Extra terminal tabs inside a workstream reopen without their processes. Closing a project or floating terminal tab ends its session. Removing or purging a workstream stops its agent. Restarting your Mac ends tmux sessions.

The tmux config strips all UI chrome (status bar, prefix key, keybindings) since Dockyard manages the terminal directly. Sessions are still fully accessible from any external terminal:

```bash
# List Coding Agents, then floating and project terminals
tmux -L dockyard list-sessions
tmux -L dockyard-terminals list-sessions

# Attach to a session
tmux -L dockyard attach-session -t <session-name>
```

Note that because keybindings are removed, you will need to detach with `tmux -L dockyard detach-client` from another terminal, or use the standard `kill-session` command.

### Terminal alerts and floating tab names

In **Settings → Notifications**, turn on **Terminal and floating window alerts** to see alerts from background terminals. Click a notification or banner to return to the tab that sent it. A dot marks tabs with unread alerts, including on the minimized floating window. Dockyard groups bursts of alerts from the same tab for three seconds.

Terminal alerts are silent by default. To hear them, enable both **Play notification sound** and **Play sound for terminal alerts**. Coding Agent notifications keep their existing sound settings.

Double-click a floating tab or choose **Rename Tab** from its context menu. Press Return to save, Escape to cancel, or clear the name to restore the default. Dockyard remembers custom names across restarts and uses them in notifications.

A shell can send a terminal bell or an OSC 9 or OSC 777 notification. Tmux forwards the bell directly. For a message, use tmux passthrough inside a tmux pane. This example sends a single message from a background tab.

```sh
if [ -n "${TMUX:-}" ]; then
  printf '\033Ptmux;\033\033]777;notify;Build;Finished\033\033\\\033\\'
else
  printf '\033]777;notify;Build;Finished\033\\'
fi
```

### Script Configuration

Add a `.dockyard.json` to your project root to automate your workstream lifecycle. All fields are optional.

```json
{
  "setup": "npm install",
  "run": "PORT=$DY_PORT npm run dev",
  "teardown": "docker-compose down"
}
```

| Hook | When it runs | Example use case |
|---|---|---|
| `setup` | Once, when a workstream is created | Install deps, copy .env, run build steps |
| `run` | On demand via the Environment tab | Start dev server, docker-compose up |
| `teardown` | When a workstream is archived | docker-compose down, clean temp files |

Scripts run in the workstream directory using your login shell. The `run` script is wrapped in the `dy-run` launcher for automatic port detection.

### Environment Variables

Every workstream terminal has access to:

| Variable | Description |
|---|---|
| `DY_PROJECT` | Project name |
| `DY_WORKSTREAM` | Workstream name |
| `DY_PROJECT_DIR` | Main repository path |
| `DY_WORKTREE_DIR` | Worktree path for this workstream |
| `DY_PORT` | Deterministic port (40001-49999) |

### Keyboard Shortcuts

#### Global

| Shortcut | Action |
|---|---|
| `Cmd+N` | New workstream, or add existing project |
| `Cmd+Shift+N` | New project directory |
| `Cmd+,` | Settings |
| `Cmd+/` | Help |
| `Cmd+Option+S` | Toggle sidebar |
| `Cmd+Option+.` | Toggle sidebar width |

#### Workstream

| Shortcut | Action |
|---|---|
| `Cmd+1` | Coding Agent |
| `Cmd+2-9` | Switch tab |
| `Cmd+I` | Workstream Info |
| `Cmd+Shift+[` / `]` | Cycle tabs |
| `Cmd+Return` | Focus Coding Agent |
| `Cmd+Shift+Return` | Split Agent pane |
| `Cmd+E` | Environment |
| `Cmd+T` | New Terminal |
| `Cmd+Shift+T` | Split Terminal pane |
| `Cmd+B` | New Browser |
| `Cmd+Shift+B` | Split Browser pane |
| `Cmd+Shift+D` | Toggle split orientation (horizontal/vertical) |
| `Cmd+O` | New Editor |
| `Cmd+W` | Close tab |
| `Cmd+Shift+W` | Archive workstream |
| `Cmd+R` | Reload browser |
| `Cmd+Shift+R` | Hard reload browser (bypass cache) |
| `Cmd+L` | Address bar (browser) |
| `Cmd+Shift+M` | Toggle mobile view (browser) |

#### Navigation

| Shortcut | Action |
|---|---|
| `Cmd+[` / `]` | Cycle workstreams (current project) |
| `Ctrl+Tab` / `Ctrl+Shift+Tab` | Cycle workstreams (globally) |
| `Cmd+Shift+A` | Jump to next workstream needing attention |
| `Cmd+Up` / `Down` | Cycle projects |
| `Cmd+0` | Back to project |

#### External Apps

| Shortcut | Action |
|---|---|
| `Cmd+Option+B` | Open in external browser |
| `Cmd+Option+T` | Open in external terminal |

### Supported Languages

English and Catalan.

---

## Development

Requires: Xcode, [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`), [Zig](https://ziglang.org) (`brew install zig`).

```bash
# First time: build the Ghostty terminal engine
cd ghostty && zig build -Demit-xcframework=true -Dxcframework-target=universal -Doptimize=ReleaseFast && cd ..

# Build
./scripts/dev.sh build

# Build and run
./scripts/dev.sh br

# Kill and relaunch
./scripts/dev.sh run

# Run with a specific directory
./scripts/dev.sh run ~/repos/myproject

# Run tests
./scripts/dev.sh test

# Clean
./scripts/dev.sh clean

# Release (sign, notarize, DMG)
./scripts/release.sh 0.1.0
```

See [CLAUDE.md](CLAUDE.md) for development workflow, architecture, and conventions.

### Website

The website lives in `website/` and is built with [Hugo](https://gohugo.io) + [Tailwind CSS](https://tailwindcss.com).

```bash
cd website && bun install && bun run dev
```

### Localization

All strings are localized. To add a language:

1. Copy `Localization/en.lproj` to `Localization/xx.lproj`
2. Translate all values in `Localizable.strings`
3. Add the path to `project.yml` and run `xcodegen generate`

## Credits

Dockyard is built on the shoulders of these projects:

- **[Ghostty](https://ghostty.org)** — GPU-accelerated terminal engine (Metal-rendered via libghostty)
- **[Claude Code](https://docs.anthropic.com/en/docs/claude-code/overview)** — AI coding agent by Anthropic
- **[Codex CLI](https://developers.openai.com/codex)** — AI coding agent by OpenAI
- **[tmux](https://github.com/tmux/tmux/wiki)** — Terminal multiplexer for session persistence
- **[XcodeGen](https://github.com/yonaskolb/XcodeGen)** — Xcode project generation from `project.yml`
- **[cmark-gfm](https://github.com/github/cmark-gfm)** — GitHub Flavored Markdown rendering (via [swift-cmark](https://github.com/swiftlang/swift-cmark))
- **[Hugo](https://gohugo.io)** + **[Tailwind CSS](https://tailwindcss.com)** — Website

Dockyard began as a fork of [FactoryFloor](https://github.com/alltuner/factoryfloor) by David Poblador i Garcia and has since diverged into an independent project.

## Support the project

If Dockyard helped you ship faster, automate your workflow, or experiment with coding agents:

⭐ **Star the repo** — it helps others find the project.

🐛 **Report issues and contribute** — bug reports, translations, and PRs are all welcome.

## License

[MIT](LICENSE)

---

<p align="center">
  Built by <a href="https://github.com/barnolacesc">barnolacesc</a>.
</p>
