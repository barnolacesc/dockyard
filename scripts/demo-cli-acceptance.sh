#!/usr/bin/env bash
# ABOUTME: Reproducible isolated acceptance demo for the Dockyard `dy` CLI (Section 2 scenario).
# ABOUTME: Runs against temporary git repos, temporary UserDefaults, and an isolated tmux socket.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$REPO_ROOT"

echo "==> Running isolated Dockyard CLI acceptance scenario (4 visible + 6 orphan -> 2 visible + 4 orphan)"
echo "    Uses temporary git repos, isolated UserDefaults, and an exclusive test tmux socket."
echo "    Does NOT touch your running Dockyard app, your real tmux server, or /usr/local/bin/dy."
echo ""

RUN_CMD=(
  xcodebuild
  -project Dockyard.xcodeproj
  -scheme DockyardTests
  -configuration Debug
  -derivedDataPath build/debug/derived
  -clonedSourcePackagesDirPath "$HOME/Library/Caches/dockyard/spm"
  -skipPackagePluginValidation
  -only-testing:DockyardTests/CLIAcceptanceAndCoordinationTests/testSection2AcceptanceScenarioEndToEnd
  test
)

if [ -x "$HOME/.local/bin/mac-torn" ]; then
  exec "$HOME/.local/bin/mac-torn" --serial -- "${RUN_CMD[@]}"
else
  exec "${RUN_CMD[@]}"
fi
