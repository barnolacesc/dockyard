# Installing Dockyard from Source

The recommended path for corporate machines where DMG installs are
restricted: you clone the public repository, build locally, and every update
is a visible `git pull` + rebuild. The chain of custody is your git remote
plus your own toolchain — no downloaded binaries involved (the app you run is
signed by your local build, not distributed).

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

Dockyard detects that it was built from a source checkout and periodically
runs `git fetch` against *your* clone's remote. When new commits exist on
`main`, the sidebar shows an update button; clicking it opens Terminal.app
and visibly runs `scripts/self-update.sh`, which does `git merge --ff-only
origin/main` and rebuilds into /Applications. Nothing updates silently.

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
