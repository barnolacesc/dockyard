# Dockyard CLI (`dy`) Reference

`dy` lets both humans and local coordinator agents inspect Dockyard projects, workstreams, resource usage, and orphan tmux sessions, safely close idle targets while preserving files and branches, send idempotent messages, coordinate cooperative pauses, and stream live state changes.

---

## Architecture & Security

- **App-owned state over a private Unix domain socket**: Dockyard runs `CLIControlServer` inside the app on `~/Library/Caches/<appID>/cli-control.sock` (`0600` socket inside a `0700` directory; override with `DY_CONTROL_SOCKET` for isolated tests).
- **Why Unix domain socket instead of XPC**: It works identically across DMG, Homebrew, Debug, and source builds without LaunchAgent registration or code-signing entitlement coupling, opens zero network ports, works with Mobile Companion disabled, and supports streaming JSONL for `dy watch`.
- **Peer validation**: Every connection is authenticated via kernel peer credentials (`getpeereid` verifies `euid == geteuid()`, and `LOCAL_PEERPID` identifies the caller PID).
- **No direct preference writes, no GUI scripting**: `dy-cli` never edits `UserDefaults` directly and never drives the UI with AppleScript/accessibility clicks. Mutations execute through Dockyard's shared domain services (`WorkstreamArchiver.remove`, `LiveDockyardRuntimeBridge`, `CompanionServer.shared.broadcastCurrentSnapshot`).
- **Privacy by default**: Inventories and diagnostics never include transcripts, initial prompts, terminal captures, arbitrary environment variables, full command arguments, or Companion tokens.

### Permissions: Separating Read vs Control

Dockyard separates **read** operations (`doctor`, `project list`, `workstream list/status`, `resources`, `sessions list`, `watch`, `close --dry-run`, `operation status`) from **control** operations (`agent-browser open`, `workstream close`, `sessions close`, `workstream message`, `workstream pause`, `workstream resume`).

| Mode | Read & Dry-Run | Control (Agent Browser / Close / Message / Pause / Resume) |
|---|---|---|
| `full` (default) | Allowed | Allowed (subject to self-protection and policy filters) |
| `read_only` | Allowed | Denied (`permission_denied`, exit `7`) |
| `disabled` | Denied (`permission_denied`, exit `7`) | Denied (`permission_denied`, exit `7`) |

#### Enabling or revoking control

1. **In Dockyard GUI**: Open **Settings → Environment → Local CLI control** and choose **Full control**, **Read-only**, or **Disabled**, or click **Revoke Control** to immediately drop to `read_only`.
2. **Via policy file** (`~/.config/dockyard/cli-policy.json`, takes precedence over UserDefaults):

```json
{
  "mode": "full",
  "allowedProjectIds": ["00000000-0000-4000-8000-000000000001"],
  "allowedControllerWorkstreamIds": ["00000000-0000-4000-8000-000000000099"],
  "blockedControllerWorkstreamIds": [],
  "respectWorktreeRestriction": true
}
```

- **Self-protection**: Even in `full` mode, a coordinator agent running inside a Dockyard workstream (`DY_WORKSTREAM_ID`) or tmux session can never close its own workstream or its own tmux session.
- **Workstream access restriction**: When `respectWorktreeRestriction` is `true`, restricted workstreams (without `bypassPermissions`, `allowOutsideWorktree`, or explicit inclusion in `allowedControllerWorkstreamIds`) cannot control other workstreams.

---

## Installation & Migration

Both **Settings → Environment → Install 'dy' command** and `dy --install` install the **exact same regular executable launcher** (`# dockyard-cli-launcher-v2`) to `/usr/local/bin/dy` (customizable via `--target <path>`).

- **Upgrade & move resilience**: The launcher dynamically locates `Contents/Helpers/dy-cli` across `/Applications/Dockyard.app`, `~/Applications/Dockyard.app`, `DY_APP_BUNDLE`, and Spotlight bundle lookup (`com.barnolacesc.dockyard`), so upgrading or moving `Dockyard.app` does not break `/usr/local/bin/dy`.
- **Legacy migration**: Old symbolic links (`legacy_symlink`) and v1 launcher scripts (`legacy_script`) are detected by `dy doctor --json` and Settings, and cleanly replaced with the regular v2 launcher without modifying old symlink targets.

---

## Commands

### Directory Opening (Backwards Compatible)

```sh
dy                                # Open current directory
dy .                              # Open current directory
dy ~/repos/my-app                 # Open a directory
dy open ./workstream              # Explicit open (avoids subcommand name collision)
dy -- "./My Dir #1? (revisió)"    # Explicit open with spaces, accents, reserved chars
dy --install                      # Install/migrate unified launcher to /usr/local/bin/dy
dy --version                      # Print version (works when app is closed)
dy --help                         # Print usage (works when app is closed)
```

### Diagnostics & Discovery

```sh
dy doctor --json
dy project list --json
dy workstream list --project trailtrace-next
dy workstream list --project trailtrace-next --include-orphans --json
dy workstream status "$WS_ID" --json
dy resources --project trailtrace-next --json
dy sessions list --project trailtrace-next --orphans --json
```

- Without `--project`, `workstream list`, `resources`, and `sessions list` inventory all authorized projects.
- Read queries accept UUID, canonical path, or unambiguous name. Ambiguous names return `ambiguous_target` (exit `4`) with `error.candidates`.
- `--include-orphans` separates `workstreams`, `orphanSessions` (live tmux sessions on Dockyard's own socket not attached to a visible workstream), and `orphanWorktrees` (git worktrees on disk with neither a UI row nor a tmux session).

For isolated timings of `dy resources --sample-ms 100` and simultaneous `dy watch` clients, see [Profiling resource queries](resource-profile.md).

### Open the Agent Browser

Start the local preview, then run this command inside the workstream that
owns it. Claude Code and Codex receive these instructions when Dockyard
detects Terminal Browser. They use the bundled CLI directly, even when the
`dy` launcher is missing. Antigravity, OpenCode and Pi can use the same
command through the launcher.

```sh
dy agent-browser open --json
```

This requires **Full control** and an allowed project and workstream.
Dockyard checks which live terminal or agent pane the caller belongs to.
The command accepts no workstream, URL or tab selector. It uses the current
preview port or the workstream’s assigned port. The tab opens in the
background and stays visible in the workstream’s tab list.

| Result | Next step |
|---|---|
| `ok=true`, `data.status=created` or `reused` | Read `data.browserKey` and `data.tabId` for the verified original tab. |
| `ok=true`, `data.status=starting` | Wait briefly and retry the same command a few times. Stop if the browser stays unavailable. |
| `permission_denied` | Check the calling terminal and local CLI policy. |
| `blocked`, `ambiguous_target` or `state_changed` | Stop. Wait for the phone to return control or ask the user to check the original preview. |
| `unsupported` or `app_unavailable` | Check Terminal Browser availability and the Dockyard connection. The user can also open an Agent Browser with the globe button. |

Use the returned values as `$key` and `$tab`. Start with a snapshot.
Before each further action, repeat the check and stop if either value
changes or verification fails. Clear the automation indicator when done.
The prefix applies only to these commands. It keeps Terminal Browser from
looking for a standalone Ghostty window when Dockyard embeds the terminal.

```sh
/usr/bin/env -u GHOSTTY_RESOURCES_DIR -u TERM_PROGRAM TERM=xterm-256color \
  terminal-browser action --browser "$key" --tab "$tab" -- snapshot
/usr/bin/env -u GHOSTTY_RESOURCES_DIR -u TERM_PROGRAM TERM=xterm-256color \
  terminal-browser action --browser "$key" --tab "$tab" done
```

The agent’s sandbox may restrict the local socket or Terminal Browser’s
pane checks. Request approval for the specific command or stop. Leave the
sandbox and project permissions unchanged.

Never pick a target from a global list or a port match. Another workstream
can have the same URL. Keep the regular `Cmd+B` preview and other browser
windows under the user’s control.

### Safe Closing (Preview → Verify → Apply)

`--if-idle` and `--keep-worktree` are enabled by default. The CLI **only** performs non-destructive removal (`WorkstreamArchiver.remove`) and **never** runs `purge`, `teardown`, `tmux kill-server`, branch deletion, file deletion, or PR edits.

```sh
# 1. Preview close plan (does not mutate anything)
PLAN=$(dy workstream close "$WS_ID" --if-idle --keep-worktree --dry-run --json)
REV=$(printf '%s' "$PLAN" | jq -r '.data.revision')

# 2. Apply close bound to the exact plan revision and a client request ID
dy workstream close "$WS_ID" \
  --if-idle --keep-worktree \
  --expect-revision "$REV" \
  --request-id "close-$WS_ID-1" \
  --json

# 3. Preview and close an eligible orphan tmux session
dy sessions close "$SESSION_ID" --if-idle --dry-run --json
dy sessions close "$SESSION_ID" --if-idle --expect-revision "$SESS_REV" --json

# 4. If a response is lost after a mutating command, query its recorded outcome
dy operation status "$OP_ID" --json
```

- **Untracked file exceptions**: High-confidence generated files such as `default.profraw` appear as a `generated_untracked_files` warning (never hidden or deleted). Real untracked files block closing (`uncommitted_changes`) unless explicitly accepted via `--allow-untracked <exact-path>` **together with** `--expect-revision <rev>`.
- **Different remote branch name**: `unpushedCommits` checks both `@{upstream}` and `git for-each-ref --contains HEAD refs/remotes/`, so commits published to a remote branch with a different name than the local branch are accurately recognized as published (`unpushedCommits: 0`, listed in `publishedRemoteRefs`).

### Messaging, Cooperative Pause, and Watch

```sh
# Send a multiline UTF-8 message with idempotency key
printf '%s\n' 'Acaba la tanda en curs i avisa quan puguis cedir el torn.' |
  dy workstream message "$WS_ID" --stdin --request-id "$REQUEST_ID" --json

# Request cooperative pause after the current turn (never sends Ctrl+C or SIGSTOP)
dy workstream pause "$WS_ID" --after-current --reason "Pressió de memòria" --json

# Clear cooperative pause when ready to resume
dy workstream resume "$WS_ID" --json

# Stream initial snapshot + incremental diffs as JSON Lines (Ctrl+C exits cleanly)
dy watch --project trailtrace-next --jsonl
```

- **Message deduplication & conflict**: Reusing `(workstreamId, requestId)` with identical text returns `duplicate: true`; reusing it with different text returns `conflict` (exit `6`).
- **Delivery honesty**: `deliveryStatus` reports `"delivered_to_terminal"` (distinct from `"acknowledged_by_agent"`). Messaging refuses plain shells (`unsupported`, exit `8`), active approval/permission prompts (`busy`, exit `6`), and unsent user drafts (`busy`, exit `6`).
- **Cooperative pause states**: `pause_requested` means the request is recorded (and written to `.dockyard-state/pause.json`, plus an advisory notice if safe) while the agent finishes its current step; it transitions to `paused` only upon a clean non-decayed turn stop or explicit acknowledgement.

---

## JSON Envelope, Exit Codes & Error Codes

In `--json` mode, `dy` always writes **one** valid JSON document to `stdout` (including on errors), with UTC ISO 8601 timestamps, `schemaVersion: 1`, and no ANSI escape codes or prompts.

```json
{
  "schemaVersion": 1,
  "ok": true,
  "data": { "...": "..." },
  "warnings": [],
  "error": null
}
```

### Exit Codes

| Exit Code | Error Code(s) | Meaning |
|---:|---|---|
| `0` | — | Success (including `--dry-run` previews that report `decision: "blocked"` or `"unknown"`) |
| `1` | `internal_error` | Unexpected internal error |
| `2` | `invalid_arguments` | Bad flags, missing arguments, or non-UUID target on a mutating command |
| `3` | `not_found` | Project, workstream, session, or operation ID not found |
| `4` | `ambiguous_target` | Ambiguous name; inspect `error.candidates` |
| `5` | `blocked`, `managed_by_workstream` | Close refused due to blockers/unknown state, or session owned by a registered workstream |
| `6` | `state_changed`, `busy`, `conflict` | Revision changed since preview, concurrent op in flight, approval/draft active, or `requestId` payload mismatch |
| `7` | `permission_denied` | Control disabled (`read_only`/`disabled`), unauthorized project/caller, or self-target protection |
| `8` | `unsupported`, `protocol_incompatible` | Operation unsupported on target (e.g. messaging a plain shell, `--no-keep-worktree`, tmux absent) |
| `9` | `app_unavailable` | Dockyard app is not running (run `open -a Dockyard`) |
| `10` | `timeout` | Local IPC request timed out |
| `11` | `partial_result` | Workstream/session closed, but lingering processes remained (`data.lingeringPids`) |

---

## Provider Capabilities & Explicit Limitations

| Provider | Main Agent State | Subagent State | Safe Messaging (tmux) | Close Eligibility Confidence | Known Limitations |
|---|---|---|---|---|---|
| **Claude Code** (`claude`) | Hooks (`working`/`waiting`/`idle`) | Verified hooks | Yes (when tmux active) | High when fresh non-decayed `idle` hook | Decayed hooks (>30m working / >2h waiting) downgrade to `unknown` (`state_decayed_to_idle`); messaging reports `delivered_to_terminal`, not agent ACK |
| **OpenAI Codex** (`codex`) | Hooks (`working`/`waiting`/`idle`) | Unavailable in `dy` | Yes (when tmux active) | High when fresh non-decayed `idle` hook | The [Agent tab](sidebar-and-toolbar.md#subagents-on-the-agent-tab) uses version-dependent subagent hooks |
| **Antigravity CLI** (`agy`) | Hooks (`working`/`waiting`/`idle`) | Verified hooks | Yes (when tmux active) | High when fresh non-decayed `idle` hook | Live permission control is unavailable |
| **OpenCode** (`opencode`) | Unavailable | Unavailable | Yes (when tmux active) | `unknown` (`provider_no_hooks`) while live | No lifecycle hooks; CLI never treats low CPU as proof of completion |
| **Pi** (`pi`) | Unavailable | Unavailable | Yes (when tmux active) | `unknown` (`provider_no_hooks`) while live | No lifecycle hooks; CLI never treats low CPU as proof of completion |

### Additional Explicit Limitations

- **Non-tmux terminal tabs**: Processes spawned in Ghostty tabs outside Dockyard's tmux server and outside `dy-run` cannot always be attributed reliably; `resources.isPartialEstimate` is set to `true` with `partialReason` whenever attribution may be incomplete.
- **ETA**: Because coding agents do not expose explicit completion estimates, `activity.eta` is always `null`.
- **Cooperative pause**: Dockyard records `.dockyard-state/pause.json` and optionally sends an advisory prompt when safe, but third-party agent CLIs do not natively block new tool calls until they check that marker or finish the active turn. `pauseState` explicitly stays `pause_requested` until a clean turn boundary is observed.
- **GitHub PR data**: Read from Dockyard's local in-memory cache to avoid per-row API storms; `pr.fetchedAt` and `pr.checksStale` expose freshness explicitly.
- **`mac-torn`**: Reported read-only when `~/.local/bin/mac-torn` is executable; `dy` never calls `mac-torn hold` or `mac-torn resume`.

---

## Coordinator Agent Consumption Example

```sh
# 1. Inspect project fleet and orphan sessions
STATE=$(dy workstream list --project trailtrace-next --include-orphans --json)

# 2. List workstreams needing human intervention
printf '%s' "$STATE" | jq -r '.data.workstreams[] | select(.activity.needsHumanAttention) | "\(.identity.workstreamId) \(.identity.uiTitle) (\(.activity.waitingReason // .activity.observedState))"'

# 3. Preview all eligible workstreams before closing
for ID in $(printf '%s' "$STATE" | jq -r '.data.workstreams[] | select(.closeEvaluation.decision == "eligible") | .identity.workstreamId'); do
  dy workstream close "$ID" --if-idle --keep-worktree --dry-run --json
done
```
