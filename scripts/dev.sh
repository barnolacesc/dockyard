#!/usr/bin/env bash
# ABOUTME: Development convenience script for Dockyard.
# ABOUTME: Usage: ./scripts/dev.sh [build|run|test|clean|release|install|setup-signing]

set -e

PROJECT="Dockyard.xcodeproj"
SCHEME="Dockyard"
TEST_SCHEME="DockyardTests"
APP_NAME="Dockyard Debug"
BUILD_DIR="build/debug/derived"
APP_PATH="$BUILD_DIR/Build/Products/Debug/$APP_NAME.app"
SPM_CACHE="$HOME/Library/Caches/dockyard/spm"
BRANCH=$(git branch --show-current 2>/dev/null || echo "unknown")
GHOSTTY_RESOURCES="ghostty/zig-out/share"

ensure_ghostty_resources() {
  if [ ! -d "$GHOSTTY_RESOURCES/terminfo" ] || [ ! -d "$GHOSTTY_RESOURCES/ghostty" ]; then
    echo "error: Ghostty resources not found at $GHOSTTY_RESOURCES/"
    echo "       Build the xcframework first: cd ghostty && zig build"
    exit 1
  fi
}

# AppCommit.swift is a gitignored, generated source. It must exist before xcodegen
# validates project.yml's source paths (the Xcode prebuild that writes it runs too late).
ensure_appcommit() {
  bash scripts/gen-appcommit.sh
}

resolve_local_sign_identity() {
  if [ -n "${DY_LOCAL_SIGN_IDENTITY:-}" ]; then
    echo "$DY_LOCAL_SIGN_IDENTITY"
    return
  fi
  if security find-identity -v -p codesigning 2>/dev/null | grep -q '"Dockyard Local"'; then
    echo "Dockyard Local"
  else
    echo "-"
  fi
}

# Xcode passes a certificate hash to helper build phases. Decide whether to use
# the timestamp service here, while the local identity name is still available.
configure_local_signing() {
  LOCAL_SIGN_IDENTITY=$(resolve_local_sign_identity)
  LOCAL_CODESIGN_FLAGS="${1:-}"
  DY_HELPER_TIMESTAMP="--timestamp"
  case "$LOCAL_SIGN_IDENTITY" in
    "-"|"Dockyard Local")
      DY_HELPER_TIMESTAMP="--timestamp=none"
      LOCAL_CODESIGN_FLAGS="${LOCAL_CODESIGN_FLAGS:+$LOCAL_CODESIGN_FLAGS }--timestamp=none"
      ;;
  esac
}

case "${1:-build}" in
  setup-signing)
    bash scripts/setup-local-signing.sh
    ;;
  build)
    ensure_ghostty_resources
    ensure_appcommit
    [ -x "$(command -v xcodegen)" ] && xcodegen generate
    configure_local_signing
    xcodebuild -project "$PROJECT" -scheme "$SCHEME" -configuration Debug \
      -derivedDataPath "$BUILD_DIR" -clonedSourcePackagesDirPath "$SPM_CACHE" \
      -skipPackagePluginValidation \
      CODE_SIGN_IDENTITY="$LOCAL_SIGN_IDENTITY" \
      DY_HELPER_TIMESTAMP="$DY_HELPER_TIMESTAMP" \
      OTHER_CODE_SIGN_FLAGS="$LOCAL_CODESIGN_FLAGS" \
      CURRENT_PROJECT_VERSION="$(git rev-parse --short HEAD)" build
    ;;
  run)
    shift 2>/dev/null || true
    pkill -xf ".*/Contents/MacOS/Dockyard Debug" 2>/dev/null || true
    sleep 0.5

    # Try local dev build first, fall back to xcode default
    if [ -d "$APP_PATH" ]; then
        TARGET_APP="$APP_PATH"
    else
        LATEST_DERIVED=$(ls -td "$HOME/Library/Developer/Xcode/DerivedData"/Dockyard-*/Build/Products/Debug 2>/dev/null | head -n 1)
        if [ -n "$LATEST_DERIVED" ] && [ -d "$LATEST_DERIVED/Dockyard Debug.app" ]; then
            TARGET_APP="$LATEST_DERIVED/Dockyard Debug.app"
        else
            TARGET_APP="$APP_PATH"
        fi
    fi

    if [ -n "${1:-}" ]; then
      DIR=$(cd "$1" && pwd)
      open "$TARGET_APP" --args "$DIR"
    else
      open "$TARGET_APP"
    fi
    ;;
  br)
    shift 2>/dev/null || true
    ensure_ghostty_resources
    ensure_appcommit
    [ -x "$(command -v xcodegen)" ] && xcodegen generate
    configure_local_signing
    xcodebuild -project "$PROJECT" -scheme "$SCHEME" -configuration Debug \
      -derivedDataPath "$BUILD_DIR" -clonedSourcePackagesDirPath "$SPM_CACHE" \
      -skipPackagePluginValidation \
      CODE_SIGN_IDENTITY="$LOCAL_SIGN_IDENTITY" \
      DY_HELPER_TIMESTAMP="$DY_HELPER_TIMESTAMP" \
      OTHER_CODE_SIGN_FLAGS="$LOCAL_CODESIGN_FLAGS" \
      CURRENT_PROJECT_VERSION="$(git rev-parse --short HEAD)" build
    pkill -xf ".*/Contents/MacOS/$APP_NAME" 2>/dev/null || true
    sleep 0.5
    
    # Try local dev build first, fall back to xcode default
    if [ -d "$APP_PATH" ]; then
        TARGET_APP="$APP_PATH"
    else
        LATEST_DERIVED=$(ls -td "$HOME/Library/Developer/Xcode/DerivedData"/Dockyard-*/Build/Products/Debug 2>/dev/null | head -n 1)
        if [ -n "$LATEST_DERIVED" ] && [ -d "$LATEST_DERIVED/Dockyard Debug.app" ]; then
            TARGET_APP="$LATEST_DERIVED/Dockyard Debug.app"
        else
            TARGET_APP="$APP_PATH"
        fi
    fi
    
    if [ -n "${1:-}" ]; then
      DIR=$(cd "$1" && pwd)
      open "$TARGET_APP" --args "$DIR"
    else
      open "$TARGET_APP"
    fi
    ;;
  test)
    ensure_ghostty_resources
    ensure_appcommit
    xcodegen generate
    xcodebuild -project "$PROJECT" -scheme "$TEST_SCHEME" -configuration Debug \
      -derivedDataPath "$BUILD_DIR" -clonedSourcePackagesDirPath "$SPM_CACHE" \
      -skipPackagePluginValidation test
    ;;
  release)
    RELEASE_DIR="build/release-local/derived"
    COMMIT_HASH=$(git rev-parse --short HEAD 2>/dev/null || echo "dev")
    ensure_ghostty_resources
    ensure_appcommit
    xcodegen generate
    configure_local_signing "--options=runtime"
    xcodebuild -project "$PROJECT" -scheme "$SCHEME" -configuration Release \
      -derivedDataPath "$RELEASE_DIR" -clonedSourcePackagesDirPath "$SPM_CACHE" \
      -skipPackagePluginValidation \
      CURRENT_PROJECT_VERSION="$COMMIT_HASH" \
      MARKETING_VERSION="$COMMIT_HASH" \
      CODE_SIGN_IDENTITY="$LOCAL_SIGN_IDENTITY" \
      CODE_SIGN_STYLE=Manual \
      ENABLE_HARDENED_RUNTIME=YES \
      CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO \
      CODE_SIGN_ENTITLEMENTS=Resources/dy-local.entitlements \
      DY_HELPER_TIMESTAMP="$DY_HELPER_TIMESTAMP" \
      OTHER_CODE_SIGN_FLAGS="$LOCAL_CODESIGN_FLAGS" \
      build
    APP_BUNDLE="$RELEASE_DIR/Build/Products/Release/Dockyard.app"
    echo "==> Release build at: $APP_BUNDLE (signed with: $LOCAL_SIGN_IDENTITY)"
    if [ "${2:-}" = "--run" ]; then
      pkill -xf ".*/Contents/MacOS/Dockyard" 2>/dev/null || true
      sleep 0.5
      open "$RELEASE_DIR/Build/Products/Release/Dockyard.app"
    fi
    ;;
  install)
    # 1. Build a local release version
    "$0" release
    
    APP_BUNDLE="build/release-local/derived/Build/Products/Release/Dockyard.app"
    TARGET_DIR="/Applications/Dockyard.app"
    
    echo "==> Installing local build to $TARGET_DIR..."
    
    # 2. Kill the app if it's currently running
    pkill -xf ".*/Contents/MacOS/Dockyard" 2>/dev/null || true
    sleep 0.5
    
    # 3. Remove the old app and copy the new one over
    rm -rf "$TARGET_DIR"
    cp -R "$APP_BUNDLE" "/Applications/"
    
    # 4. Register with LaunchServices and force Spotlight reindexing
    touch "$TARGET_DIR"
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$TARGET_DIR" || true
    mdimport "$TARGET_DIR" || true
    
    echo "==> Installed successfully!"
    echo "==> Launching Dockyard..."
    open "$TARGET_DIR"
    ;;
  install-bg)
    # 1. Build a local release version
    "$0" release
    
    APP_BUNDLE="build/release-local/derived/Build/Products/Release/Dockyard.app"
    TARGET_DIR="/Applications/Dockyard.app"
    
    echo "==> Background installing local build to $TARGET_DIR..."
    
    # 2. We don't kill the app! Just remove the old bundle and replace it
    rm -rf "$TARGET_DIR"
    cp -R "$APP_BUNDLE" "/Applications/"
    
    # 3. Register with LaunchServices and force Spotlight reindexing
    touch "$TARGET_DIR"
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$TARGET_DIR" || true
    mdimport "$TARGET_DIR" || true
    
    echo "==> Installed successfully in background!"
    echo "==> Restart Dockyard when you're ready to use the new version."
    ;;
  clean)
    xcodebuild -project "$PROJECT" -scheme "$SCHEME" -configuration Debug clean 2>/dev/null || true
    rm -rf build/debug build/release-local "$SPM_CACHE"
    ;;
  *)
    echo "Usage: ./scripts/dev.sh [command] [directory]"
    echo ""
    echo "  build    Build (debug)"
    echo "  run      Kill and relaunch (optionally with a directory)"
    echo "  br       Build and run"
    echo "  test     Run tests"
    echo "  release  Build Release matching CI (hardened runtime)"
    echo "  release --run  Build and run Release"
    echo "  install  Build local release, install to /Applications, and run"
    echo "  setup-signing  Create a trusted 'Dockyard Local' code signing certificate in the login keychain"
    echo "  clean    Clean build artifacts"
    ;;
esac
