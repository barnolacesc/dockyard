// ABOUTME: Hand-curated What's New content per release, newest first.
// ABOUTME: Authoring rule: every user-facing feature adds an entry to the release being cut.

import Foundation

enum WhatsNewCatalog {
    /// Newest first. The version string must match the release that ships it
    /// (release-please owns version numbers; adjust when the release PR is cut).
    static let releases: [WhatsNewRelease] = [
        WhatsNewRelease(version: "0.3.0", entries: [
            WhatsNewEntry(
                symbol: "terminal.fill",
                titleKey: "Local Agent Coordination CLI (`dy`)",
                bodyKey: "Inspect projects, workstreams, resources, and orphan tmux sessions from the terminal, safely preview and close idle workstreams while keeping files intact, message agents, and coordinate cooperative pauses over a private local socket."
            ),
            WhatsNewEntry(
                symbol: "bolt.horizontal.fill",
                titleKey: "Mobile Companion Quick Prompts",
                bodyKey: "Send frequent commands like Continue, TL;DR, Recap, or ELI5 in one tap from the Mobile Companion bar, long-press to draft, or customize your own synced presets."
            ),
            WhatsNewEntry(
                symbol: "bell.badge.fill",
                titleKey: "Reliable Desktop Workstream Notifications",
                bodyKey: "Get desktop alerts whenever a workstream needs input, finishes a turn, or hits an error — with automatic floating banner fallback, Dock badge and bounce, and a dedicated Notifications settings section with a Test button."
            ),
            WhatsNewEntry(
                symbol: "gauge.with.needle.fill",
                titleKey: "Mobile Model Usage Limits",
                bodyKey: "View real-time remaining 5-hour and weekly quota percentages for contracted models in the Mobile Companion header."
            ),
            WhatsNewEntry(
                symbol: "iphone.gen3",
                titleKey: "Mobile Companion PWA",
                bodyKey: "Monitor agents, stream raw terminal output, and unblock tasks from your phone over local Wi-Fi or Tailscale without cloud dependencies."
            ),
            WhatsNewEntry(
                symbol: "network",
                titleKey: "Custom Domain for Mobile Companion",
                bodyKey: "Configure custom domains, reverse proxies, or VPN URLs for the Mobile Companion with automatic QR pairing."
            ),
            WhatsNewEntry(
                symbol: "camera.fill",
                titleKey: "Mobile Image Upload & Paste",
                bodyKey: "Upload photos or paste screenshots from your phone directly into the Coding Agent prompt via the Mobile Companion."
            ),
            WhatsNewEntry(
                symbol: "tray.full.fill",
                titleKey: "Mobile Workstream Drawer",
                bodyKey: "Create new workstreams with automatic naming or archive finished ones directly from the Mobile Companion."
            ),
            WhatsNewEntry(
                symbol: "magnifyingglass",
                titleKey: "Settings Search Filter",
                bodyKey: "Quickly locate settings across all sections with instant, case-insensitive keyword filtering."
            ),
            WhatsNewEntry(
                symbol: "text.bubble",
                titleKey: "Issue Tasks Ready to Start",
                bodyKey: "Workstreams created from GitHub issues pass the task directly to your Coding Agent. Failed launches keep the task available for retry."
            ),
            WhatsNewEntry(
                symbol: "globe.badge.chevron.backward",
                titleKey: "Agent-Controlled Browser",
                bodyKey: "Open a Chromium browser the Coding Agent can inspect and control while the regular in-app browser remains yours."
            ),
            WhatsNewEntry(
                symbol: "terminal",
                titleKey: "Persistent Floating Global Terminal",
                bodyKey: "Access a floating terminal from anywhere in Dockyard, independent of your active project or workstream."
            ),
            WhatsNewEntry(
                symbol: "sparkles",
                titleKey: "Coding Agent Provider Icons",
                bodyKey: "Identify your active agent at a glance with provider icons for Claude, OpenAI Codex, Antigravity, and OpenCode in the sidebar and tabs."
            ),
            WhatsNewEntry(
                symbol: "iphone",
                titleKey: "Mobile View in Browser",
                bodyKey: "Toggle between desktop and mobile viewport and user-agent in the in-app browser with a single click."
            ),
            WhatsNewEntry(
                symbol: "terminal.fill",
                titleKey: "Pi Coding Agent Support",
                bodyKey: "Run Pi (@earendil-works/pi-coding-agent) in the Agent tab as a first-class coding agent."
            ),
        ]),
        WhatsNewRelease(version: "0.2.11", entries: [
            WhatsNewEntry(
                symbol: "checklist",
                titleKey: "Follow worktree cleanup",
                bodyKey: "See which worktree Dockyard is pruning. The list updates as it goes and explains any worktrees or branches Git keeps."
            ),
            WhatsNewEntry(
                symbol: "bell.badge",
                titleKey: "Go straight to the terminal that sent an alert",
                bodyKey: "Click a notification to return to the exact tab in a workstream, project, or floating window. Terminal alerts are silent by default."
            ),
            WhatsNewEntry(
                symbol: "pencil",
                titleKey: "Rename floating terminal tabs",
                bodyKey: "Double-click a tab or choose Rename Tab from its menu. Dockyard remembers the name after a restart and shows it in notifications."
            ),
            WhatsNewEntry(
                symbol: "globe.badge.chevron.backward",
                titleKey: "Let agents open their own browser",
                bodyKey: "Ask your agent to check a local page. Dockyard opens or reuses the workstream’s Agent Browser in the background so you can keep typing."
            ),
        ]),
        WhatsNewRelease(version: "0.2.10", entries: [
            WhatsNewEntry(
                symbol: "square.on.square",
                titleKey: "Find shared files before review",
                bodyKey: "Compare active workstreams in the project overview. See which files they both changed, open either task or mute a pair.",
                tourFlowID: SharedFilesFlow.id
            ),
            WhatsNewEntry(
                symbol: "rectangle.on.rectangle",
                titleKey: "Smoother floating terminal",
                bodyKey: "Drag the floating terminal more smoothly and hide it without bringing the main Dockyard window to the front."
            ),
            WhatsNewEntry(
                symbol: "gauge.with.needle",
                titleKey: "Faster resource checks",
                bodyKey: "The dy resources command skips unnecessary Git checks, even when your project has many inactive worktrees."
            ),
            WhatsNewEntry(
                symbol: "iphone",
                titleKey: "Reliable focus on iPhone",
                bodyKey: "In Mobile Companion, the side menu and quick prompts now focus the close button as they open."
            ),
        ]),
        WhatsNewRelease(version: "0.2.9", entries: [
            WhatsNewEntry(
                symbol: "arrow.down.circle",
                titleKey: "Compact update notices",
                bodyKey: "Install updates in the background. Before you restart Dockyard, expand the notice to see what will reopen and which sessions can reconnect."
            ),
            WhatsNewEntry(
                symbol: "arrow.triangle.2.circlepath",
                titleKey: "Keep agents and terminals running during updates",
                bodyKey: "Turn on Tmux Mode before opening a Coding Agent, project terminal or floating tab. Dockyard reconnects to these sessions after an update, even when the floating terminal is minimized."
            ),
            WhatsNewEntry(
                symbol: "bell.slash",
                titleKey: "Pick up a task on your phone",
                bodyKey: "Reopen your last view in Mobile Companion, mark a task as read or unread, and mute alerts for just that workstream.",
                tourFlowID: CompanionContinuityFlow.id
            ),
            WhatsNewEntry(
                symbol: "iphone.radiowaves.left.and.right",
                titleKey: "Workstream alerts on iPhone",
                bodyKey: "Add the HTTPS Companion to your Home Screen and tap the bell to enable alerts. Tap a notification to open its workstream."
            ),
            WhatsNewEntry(
                symbol: "rectangle.on.rectangle",
                titleKey: "Floating Attention bar",
                bodyKey: "Browse with your usual logins and extensions. The floating bar lets you see and answer waiting agents without leaving the browser.",
                tourFlowID: AttentionBrowserFlow.id
            ),
            WhatsNewEntry(
                symbol: "wifi.exclamationmark",
                titleKey: "Help when Companion loses its connection",
                bodyKey: "Open connection help to check pairing, Tailscale or a custom address. If you lose the connection, Companion labels the last confirmed state and keeps your draft."
            ),
            WhatsNewEntry(
                symbol: "textformat.size",
                titleKey: "More readable mobile terminals",
                bodyKey: "Open a terminal directly from the inbox, adjust text size and line wrapping, and use the arrow keys above the iPhone keyboard."
            ),
            WhatsNewEntry(
                symbol: "hand.tap",
                titleKey: "Request browser control from your phone",
                bodyKey: "Request control of a local Agent Browser on your phone. Approve on the Mac, then scroll or tap supported controls and hand the browser back.",
                tourFlowID: CompanionHandoffFlow.id
            ),
            WhatsNewEntry(
                symbol: "globe",
                titleKey: "View the agent’s browser on your phone",
                bodyKey: "Open a task in Mobile Companion to see a timestamped screenshot of the agent’s local site and recent navigation. Your regular browser tabs stay private.",
                tourFlowID: CompanionBrowserFlow.id
            ),
            WhatsNewEntry(
                symbol: "terminal",
                titleKey: "Terminal and model choices on iPhone",
                bodyKey: "Open a workstream in Terminal, check its latest commands or choose an agent and model when creating a workstream."
            ),
            WhatsNewEntry(
                symbol: "terminal",
                titleKey: "Project Terminal in Sidebar",
                bodyKey: "See open project terminals directly under each project in the sidebar, with automatic provider icons when running Claude Code, Codex, Antigravity, OpenCode, or Pi."
            ),
            WhatsNewEntry(
                symbol: "rectangle.stack",
                titleKey: "Open Tabs in Sidebar",
                bodyKey: "See open terminals, editors, browsers, and agent browsers directly under each workstream in the sidebar, and click any tab to jump straight to it."
            ),
            WhatsNewEntry(
                symbol: "person.2",
                titleKey: "See what subagents are doing",
                bodyKey: "Click the count on the Agent tab to see each active subagent’s role, latest event and time."
            ),
            WhatsNewEntry(
                symbol: "sidebar.left",
                titleKey: "More Room in the Sidebar",
                bodyKey: "Projects start at the top of the sidebar. Hover over a project for actions or click a PR number to open it on GitHub. Attention and the sidebar width control are now at the bottom."
            ),
            WhatsNewEntry(
                symbol: "chart.bar.fill",
                titleKey: "Usage Meter Icons",
                bodyKey: "The sidebar shows which provider’s usage you’re viewing, even when the sidebar is collapsed. Use the arrows in the expanded sidebar to switch providers."
            ),
            WhatsNewEntry(
                symbol: "lock.shield.fill",
                titleKey: "macOS Permissions & Stable Local Signing",
                bodyKey: "Check your build’s signature and review macOS permissions in Settings. Source builds can reuse a local signing identity to reduce repeated prompts."
            ),
        ]),
        WhatsNewRelease(version: "0.2.6", entries: [
            WhatsNewEntry(
                symbol: "face.smiling",
                titleKey: "Project Icons and Emojis",
                bodyKey: "Assign custom icons or emojis to projects for quick recognition in the minimized sidebar rail, project overview, and sidebar."
            ),
            WhatsNewEntry(
                symbol: "point.3.connected.trianglepath.dotted",
                titleKey: "Subagents in Sidebar and Tabs",
                bodyKey: "See active subagents invoked across your workspaces directly in the sidebar and on the Agent tab."
            ),
            WhatsNewEntry(
                symbol: "globe",
                titleKey: "Enhanced In-App Browser",
                bodyKey: "Logins and cache now persist across browser tabs and restarts. Choose whether links open in-app, in your external browser, or prompt you each time."
            ),
            WhatsNewEntry(
                symbol: "sparkles",
                titleKey: "Antigravity CLI Support",
                bodyKey: "Run Antigravity CLI (agy) in the Agent tab as a first-class coding agent."
            ),
            WhatsNewEntry(
                symbol: "arrow.triangle.2.circlepath.circle.fill",
                titleKey: "Reliable Background Updates",
                bodyKey: "Dockyard now installs source updates without interrupting your work, confirms when they are ready, and shows the changelog after restart."
            ),
            WhatsNewEntry(
                symbol: "cup.and.saucer.fill",
                titleKey: "Caffeinate Mode",
                bodyKey: "Keep your Mac awake whenever Dockyard is open or only while a Coding Agent is actively working."
            ),
            WhatsNewEntry(
                symbol: "checkmark.circle",
                titleKey: "Pull Request Checks",
                bodyKey: "See CI progress on workstreams, inspect check details, and open PR status labels directly on GitHub."
            ),
            WhatsNewEntry(
                symbol: "link.badge.plus",
                titleKey: "Create Workstreams Your Way",
                bodyKey: "Choose a workstream name and Coding Agent, or start directly from a GitHub issue with its task already loaded."
            ),
            WhatsNewEntry(
                symbol: "arrow.triangle.branch",
                titleKey: "Auto-Rename for More Agents",
                bodyKey: "Codex and OpenCode now rename a new workstream branch from your first task, just like Claude Code."
            ),
            WhatsNewEntry(
                symbol: "rectangle.bottomthird.inset.filled",
                titleKey: "Passive Notices",
                bodyKey: "Script reviews and source updates now appear as dismissible notices instead of interrupting your work."
            ),
            WhatsNewEntry(
                symbol: "terminal",
                titleKey: "Project Terminal",
                bodyKey: "Open a persistent terminal at the project root directly from the project row."
            ),
            WhatsNewEntry(
                symbol: "mic.fill",
                titleKey: "Mac Dictation in Terminals",
                bodyKey: "Press your Mac's Dictation key to speak in Agent and Terminal tabs, just like in standalone Ghostty."
            ),
            WhatsNewEntry(
                symbol: "arrow.triangle.branch",
                titleKey: "Branch from a Workstream",
                bodyKey: "Start a new workstream from any existing workstream branch while keeping the default one-click path."
            ),
            WhatsNewEntry(
                symbol: "paintpalette.fill",
                titleKey: "Project Colors",
                bodyKey: "Assign colors from a project's shortcut menu to make busy sidebars easier to scan."
            ),
            WhatsNewEntry(
                symbol: "rectangle.3.group.bubble.fill",
                titleKey: "Dockyard Overview",
                bodyKey: "See workstreams that need you, active Coding Agents, reviews, and ideas in one place."
            ),
            WhatsNewEntry(
                symbol: "bolt.fill",
                titleKey: "Power Features",
                bodyKey: "Discover Dockyard's keyboard-first tools, usage meters, tmux persistence, and safe workstream cleanup in a passive tour.",
                tourFlowID: PowerFeaturesFlow.id
            ),
            WhatsNewEntry(
                symbol: "rectangle.3.group",
                titleKey: "Workspace Tabs Tour",
                bodyKey: "Learn how to open and switch terminals, browsers, and editors without leaving the keyboard.",
                tourFlowID: WorkspaceTabsFlow.id
            ),
            WhatsNewEntry(
                symbol: "sparkles",
                titleKey: "Interactive Tour",
                bodyKey: "A guided tour walks you through projects, workstreams, and the Coding Agent. Restart it anytime from the Help menu.",
                tourFlowID: GettingStartedFlow.id
            ),
            WhatsNewEntry(
                symbol: "megaphone",
                titleKey: "What's New Panel",
                bodyKey: "After each update, the highlights show up right here."
            ),
        ]),
    ]
}
