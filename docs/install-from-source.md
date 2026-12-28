# Installing Dockyard from Source

If your organization restricts DMG installs, you can clone the public
repository and build locally. Updates use the same clone and toolchain.

## Prerequisites

| Tool | Used for | Install |
| --- | --- | --- |
| Xcode 16+ (macOS 14+) | Building the app | App Store / developer.apple.com |
| XcodeGen | Generating the Xcode project from `project.yml` | `brew install xcodegen` |
| Zig (version noted in `ghostty/build.zig.zon`) | Building the Ghostty terminal engine | `brew install zig` |

## Build and install

```bash
git clone --recurse-submodules https://github.com/barnolacesc/dockyard.git
cd dockyard

# Build the Ghostty terminal engine (once per submodule update)
cd ghostty && zig build && cd ..

# Build a release configuration, copy Dockyard.app into /Applications, and launch it
./scripts/dev.sh install
```

`dev.sh` handles `xcodegen generate` automatically.

## Optional code signing for local builds

An ad hoc build can prompt again for macOS permissions after you rebuild.
Using the same signing identity and bundle identifier helps macOS recognize
an update. See [Apple’s explanation of designated requirements](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements).

If you want a local signing identity, review `scripts/setup-local-signing.sh`
and run the following from the repository root. The first command creates
a private key and a self-signed **Dockyard Local** certificate in your login
keychain and asks macOS to trust it for code signing. The second command
rebuilds and replaces the local app in `/Applications`.

```bash
./scripts/dev.sh setup-signing
./scripts/dev.sh install
```

Debug and local release builds use **Dockyard Local** when available.
Set `DY_LOCAL_SIGN_IDENTITY` to select an existing identity or `-` for ad hoc
signing. The setup command never runs automatically.

Use **Settings → System Permissions** to check signing, Accessibility and an
estimate of Full Disk Access. The latter checks whether macOS permits opening
the user’s privacy database and closes it without reading its contents.
Review Automation and Developer Tools in [System Settings](https://support.apple.com/guide/mac-help/change-privacy-security-settings-on-mac-mchl211c911f/mac).
Grant only the access you need. macOS and other apps may still request approval.

## Updates

Dockyard checks your clone’s remote for releases or new commits on `main`,
depending on the release channel in Settings. Select the notice title to
show details. **Install in Background** runs `scripts/self-update.sh` while
you work. **Restart to Apply** becomes available when the build succeeds.
**Later** hides the notice and leaves the action in the sidebar.

After restarting, Dockyard restores the saved project or workstream selection,
tabs and floating panel state, including minimized panels. Split views close.
With Tmux Mode enabled, Coding Agents, project terminals and floating tabs
can reconnect to [verified live sessions](terminal-spawning.md#reconnecting-after-an-app-restart).
Workstream terminal tabs reopen without their processes. Save your work
before restarting. If Dockyard detects jobs at risk, you can cancel the restart.

To update manually instead:

```bash
git pull --ff-only
./scripts/dev.sh install
```

## What a security review should know

- Source installs never contact the Sparkle appcast; the only network
  activity the app initiates is the `git fetch` described above.
  See [PRIVACY.md](../PRIVACY.md).
- No telemetry or crash reporting exists in the codebase.
- Repo-provided scripts require explicit user approval before running;
  see [THREAT_MODEL.md](../THREAT_MODEL.md).
- Review the release entitlements at `Resources/dy.entitlements` — three
  entries, each commented with its justification.
