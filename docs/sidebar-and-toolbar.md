# Sidebar and toolbar — reference

This reference covers the expanded sidebar and the workspace toolbar, including where their data comes from and how the controls behave.

## Expanded sidebar

The project list starts directly below the window toolbar. The Attention button and the arrow for switching between the list and the compact rail are at the bottom in both modes. The Attention badge counts workstreams waiting for input and unread completions. It turns green when only completions remain. In the expanded sidebar, click the tray to see the overview or the count to jump directly to the next workstream needing attention. The bell opens desktop notification settings and recent alerts.

`SidebarProjectRow` and `SidebarWorkstreamRow` in `Sources/Views/ProjectSidebar.swift` use the native sidebar list for selection and reordering. Project names can use two lines. Projects with identical names show their parent directories, or their full paths if their directory names differ. Hover over a name to read the full path or branch.

Project actions appear on hover when the complete name fits beside them. In narrow rows, the primary action takes the place of the project icon. Right-click a project to reach all three actions at any width. Hovering over a workstream reveals its remove button in the disclosure column.

`SidebarRowDetails` keeps PR controls below the title in both workstream rows and Open PRs. When a branch or project name needs more room, the controls move to their own line. The numbered badge opens the PR on GitHub, the warning triangle opens a conflicting PR, and the checks button shows CI details.

### Inputs

| Field | Source | Refresh trigger |
| --- | --- | --- |
| `name` | `Workstream.name` (UserDefaults via `ProjectStore`) | persisted; no refresh |
| `branchName` | `AppEnvironment.branchNameCache[path]` | `refreshPathValidity` (15s timer) |
| `isPathValid` | `AppEnvironment.pathValidityCache[path]` — `FileManager.fileExists` | `refreshPathValidity` (15s timer) |
| `taskDescription` | `AppEnvironment.taskDescriptionCache[path]` — reads `<worktree>/.dockyard-state/description` | `refreshPathValidity` (15s timer) |
| `prTitle`, `prState` | `AppEnvironment.githubBranchPRCache["<dir>\|<branch>"]` | `refreshAllBranchPRs` (throttled to 30s) |
| `hasActivePort` | `AppEnvironment.activePortCache: Set<UUID>` — reads `RunStateStore.loadValidated(for:).detectedPorts` (written by the `dy-run` helper) | `refreshPathValidity` (15s timer) |
| `agentState`, `isChromeActive`, `activeSubagents` | `AgentStateStore` | Agent state file changes and periodic refresh |
| `openTabs` | `TerminalSurfaceCache.openTabsByWorkstream` (seeded from `WorkspaceTabSnapshotStore`) | Tab open/close/reorder, title/URL updates, background terminal exit |
| `openTerminal` (project row) | `openProjectTerminalIDs` + `TerminalSurfaceCache.projectTerminalTitles` / `projectTerminalAgents` | Project terminal open/close, title/activity updates, periodic process tree scan (`KERN_PROCARGS2`) |

### Headline

The row uses the first available value in this order.

1. PR title
2. Task description
3. Workstream name

The Coding Agent writes `taskDescription` to `<worktree>/.dockyard-state/description` when the auto-rename prompt is active. The tooltip keeps this description available even when a PR title takes precedence.

### Subtitle

A valid worktree shows the branch with the PR title or task description, falling back to the workstream name if the branch is unknown. When the workstream name is already the title, the row shows the branch only if it differs. Short branches and change counts share the title line when both fit and no PR or stage badge needs space. Active subagents and open non-agent workspace tabs (terminals, editors, embedded browsers, and agent browsers) get separate indented sub-rows; clicking an open tab selects the workstream and activates that tab.

### Visual signals

| Element | Meaning |
| --- | --- |
| Pulsing green dot on the left | The Coding Agent is working. |
| Blue dot and blue text | The agent is waiting for input. Selected rows use the system selection text color. |
| Gray dot | The agent is idle. |
| Green checkmark | The workstream finished while you were away and has an unread response. |
| Crossed-out bell | Notifications are muted for the workstream. |
| Dot on a collapsed project | A workstream needs input (blue) or is working (green). Waiting takes priority across the project. |
| Orange triangle and strikethrough | The worktree path is invalid. |
| Small green dot after the title | The run script is listening on a TCP port. |
| Globe | Claude in Chrome is active. |
| `±N` next to the branch | Number of uncommitted changes. |
| Pin in a status badge | The workstream stage was set manually. |

## Subagents on the Agent tab

Click the count to see all active subagents in the current workstream. The
sidebar shows up to four. The identifier distinguishes concurrent subagents
with the same role. The time is when Dockyard received the latest event.
An input or approval request describes that event, which may already have
been answered. The view keeps no message text or activity history.

- [Claude Code](https://code.claude.com/docs/en/hooks#subagentstart) and
  [Codex](https://developers.openai.com/codex/hooks/#subagentstart) report
  starts and stops by `agent_id`. Dockyard enables the additional Codex hooks
  for detected stable versions from 0.180.0, whose local command schemas
  include both events. Unknown and earlier versions keep the main hooks.
  Child requests and prompt submissions cannot replace the main session.
- [Antigravity CLI](https://antigravity.google/docs/hooks/?tab=cli) reports
  successful `invoke_subagent` calls. Without a returned child ID, the row
  uses the tool call ID and the position in a batch. It can only show the
  invocation until a matching stop, `kill_all` or a fully idle parent stop.
  Only identified child events can update individual rows.
- OpenCode and Pi have no subagent hooks in Dockyard. A missing hook or
  an unidentifiable invocation produces no new row.

The workstream stays active while a live child is reported. A waiting parent
keeps priority. The separate Coding Agent row uses only the parent's own
fresh status. A child stop removes its own row, a fully idle parent stop
clears the workstream, and the status store ignores dead processes.

## Top-right toolbar

`TerminalContainerView.swift:837-863` adds a `ToolbarItemGroup(placement: .primaryAction)` whenever a workstream tab is the active tab. Two items appear there.

### GitHub icon button

`Button { NSWorkspace.shared.open(githubURL) }` where `githubURL` is built by `AppEnvironment.githubURL(for:branch:)` from the `origin` remote (origin is preferred over upstream so forks open against the user's own fork). Opens `https://github.com/<owner>/<repo>/tree/<branch>` in the system browser. Hidden when the repo has no GitHub remote.

### `GitHubActionMenu` — the split-button that morphs

A SwiftUI `Menu` whose primary action label changes based on repo state, with secondary actions tucked into the chevron. Defined in `TerminalContainerView.swift:1413-1611`.

#### Primary-action decision tree

(`primaryAction` computed property, line 1438-1463)

| PR state | Worktree state | Primary label |
| --- | --- | --- |
| `MERGED` | any | _(hidden)_ |
| `OPEN` | uncommitted changes | **Commit** |
| `OPEN` | clean + unpushed + has remote | **Push** |
| `OPEN` | clean (and not unpushed) | **Open #N** _(opens the PR in browser)_ |
| _no PR_ | has remote + has branch commits | **Create PR** |
| _no PR_ | uncommitted changes | **Commit** |
| _no PR_ | clean + unpushed + has remote | **Push** |
| none of the above | | _(hidden)_ |

#### Secondary menu

`secondaryActions` (line 1466-1485) lists every action that currently applies, then removes whichever is already shown as primary. So if Commit is primary, the chevron menu might contain Push, Create PR, Open #N, Close PR.

#### What each action does (`QuickActionRunner.swift`)

| Action | Implementation |
| --- | --- |
| **Commit** | Runs the configured Coding CLI with the prompt: _"Stage and commit all changes in the working tree with a good commit message based on the changes. Do not push."_ |
| **Push** | `GitOperations.pushCurrentBranch(at:)` → `git push -u origin HEAD`. No LLM. |
| **Create PR** | Runs the Coding CLI with the prompt: _"Create a pull request for the current changes. Write a clear title and description based on what we've been working on."_ |
| **Close PR** | `gh pr close <branch> --comment 'Closed from Dockyard'`. No LLM. |
| **Open #N** | Pure browser link: `NSWorkspace.shared.open(pr.url)`. |

LLM quick actions are sent to the live Agent tab, so they run under whatever permission mode the current Coding Agent session is using:

- **Commit:** inserts the commit prompt into the Agent tab.
- **Create PR:** inserts the pull-request prompt into the Agent tab.
- **Close PR:** still runs `gh pr close`; it does not use the Coding Agent.

#### Disabled states (`disabledReason`, line 1505-1518)

- LLM actions (Commit, Create PR) require the Coding CLI to be installed.
- Close PR requires `gh` to be installed.

#### Visual states during execution

- Idle → action label + SF Symbol icon
- Running → `ProgressView()` (mini)
- Succeeded → label with a green `checkmark.circle.fill`
- Failed → label with a red `xmark.circle.fill`

Both terminal states auto-revert to idle after 3 seconds (`QuickActionRunner.scheduleDismiss`).

#### Post-action refresh

`startWorkspace` wires `quickActionRunner.onSuccess` (`TerminalContainerView.swift:1218-1228`):

1. Always refresh worktree state immediately (so the menu re-evaluates).
2. If the action was `closePR`: clear the cached branch PR.
3. If the action was `createPR` or `closePR`: call `refreshGitHubInfo` so the new PR state appears.

## Sidebar usage meter

The usage meter shows the selected provider's icon beside its name, or above the percentages on the compact rail. The arrows cycle the meter independently of the active Coding Agent. For example, switching to Codex shows the OpenAI icon even if the current workstream runs Claude Code.

Current and weekly usage share a row when there is enough room. A narrow sidebar stacks the two windows. When a provider has no data and another one is available, the expanded sidebar keeps the switcher visible.

## Refresh cadence — the whole picture

A single 15-second timer in `ContentView.swift:468-474` drives the sidebar's freshness:

```
Timer.publish(every: 15)
  ├─ refreshAllRepoInfo(projects)      // 10s for recent (<5 min), 60s otherwise
  ├─ refreshPathValidity(projects)     // paths, branches, task descs, ports, github remote
  ├─ refreshAllBranchPRs(projects)     // throttled to 30s; one `gh pr list` per project, limit 100
  ├─ fetchOrigin(projects)             // throttled to 2 min per project; `git fetch`
  └─ syncWorkstreamNamesFromBranches   // if user renamed a branch outside Dockyard
```

`refreshWorktreeState(for:projectDirectory:)` is separate and fresher — throttled to 5s per worktree path, called on:

- `startWorkspace` (workspace first opens)
- Workspace `onAppear`
- Active tab change (`onChange(of: activeTab)`)
- `.terminalActivity` notification (any keystroke in any terminal of the workspace)
- After any successful quick action

`refreshGitHubInfo(for:branch:)` is on-demand only — called from `WorkstreamInfoView.onAppear`, `ProjectOverviewView`, and after a successful Create/Close PR.

### Consequence

The sidebar's PR badge can be up to **30 seconds stale** in the typical case, and up to **45 seconds** worst case (waiting for the next 15s timer tick that also crosses the 30s throttle).

The active workstream's toolbar menu is much fresher — worktree state refreshes every 5 seconds and immediately after any action, so the primary-action label keeps up with what the user is doing.
