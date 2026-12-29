#!/bin/bash
# Build the profiling host separately. No app is installed, activated or restarted.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
out="$root/build/resource-profile"
src="$out/source"
products="$out/derived/Build/Products/Debug"
mac="$products/Dockyard Debug.app/Contents/MacOS"
spm="$HOME/Library/Caches/dockyard/spm"
queue="$HOME/.local/bin/mac-torn"

single_worker() {
    local limits=(--serial)
    if [ "$1" = xcrun ]; then
        # A single small host source linking an existing dylib.
        limits=(--estimate-mib 960)
    fi
    if [ -x "$queue" ]; then
        "$queue" "${limits[@]}" -- "$@"
    else
        "$@"
    fi
}

build_driver() {
    local module="$1" binary="$2"
    single_worker xcrun swiftc -j 1 -swift-version 6 -parse-as-library -Xcc -Wno-incomplete-umbrella \
        -target "$(uname -m)-apple-macosx14.0" -I "$products" \
        -F "$products" -F "$products/PackageFrameworks" \
        -I "$spm/checkouts/swift-cmark/src/include" -I "$spm/checkouts/swift-cmark/extensions/include" \
        -I "$src/ghostty/include" -import-objc-header "$src/Resources/Dockyard-Bridging-Header.h" \
        -Xlinker -rpath -Xlinker "$mac" -Xlinker -rpath -Xlinker "$products" \
        -Xlinker -rpath -Xlinker "$products/PackageFrameworks" \
        "$here/$module.swift" "$mac/Dockyard Debug.debug.dylib" -o "$out/$binary"
}

case "${1:-all}" in
    all|app)
        cd "$root"
        python3 -B "$here/instrument.py"
        cd "$src"
        bash scripts/gen-appcommit.sh
        xcodegen generate
        single_worker xcodebuild -jobs 1 -quiet -project Dockyard.xcodeproj \
            -scheme Dockyard -configuration Debug -destination "platform=macOS,arch=$(uname -m)" \
            -derivedDataPath "$out/derived" -clonedSourcePackagesDirPath "$spm" \
            -skipPackagePluginValidation CODE_SIGN_IDENTITY=- DY_HELPER_TIMESTAMP=--timestamp=none \
            ENABLE_TESTABILITY=YES ONLY_ACTIVE_ARCH=YES build
        test -x "$mac/../Helpers/dy-cli"
        test -f "$mac/Dockyard Debug.debug.dylib"
        if [ "${1:-all}" = app ]; then exit 0; fi
        build_driver Server server
        build_driver Lifecycle lifecycle
        ;;
    server) build_driver Server server ;;
    lifecycle) build_driver Lifecycle lifecycle ;;
    *) echo "Usage: $0 [all|app|server|lifecycle]" >&2; exit 2 ;;
esac
