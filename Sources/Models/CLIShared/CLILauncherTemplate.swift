// ABOUTME: Single source of truth for generating, validating, and migrating the `dy` CLI launcher.
// ABOUTME: Unifies Resources/Scripts/dy, SettingsView.installCLI(), and CLIInstallationValidator.

import Darwin
import Foundation

public enum CLILauncherStatus: String, Codable, Equatable, Sendable {
    case current
    case legacyScript = "legacy_script"
    case legacySymlink = "legacy_symlink"
    case notInstalled = "not_installed"
    case invalid
}

public struct CLILauncherInspection: Equatable, Sendable {
    public let status: CLILauncherStatus
    public let path: String
    public let detail: String

    public init(status: CLILauncherStatus, path: String, detail: String) {
        self.status = status
        self.path = path
        self.detail = detail
    }
}

public enum CLILauncherTemplate {
    public static let marker = "dockyard-cli-launcher-v2"
    public static let maximumScriptBytes = 64 * 1024

    static func render(
        urlScheme: String = AppConstants.urlScheme,
        bundleIdentifier: String = defaultBundleIdentifier(for: AppConstants.urlScheme),
        appName: String = AppConstants.appName
    ) -> String {
        let escapedScheme = singleQuoteEscape(urlScheme)
        let escapedBundleID = singleQuoteEscape(bundleIdentifier)
        let escapedAppName = singleQuoteEscape(appName)

        return """
        #!/bin/bash
        # ABOUTME: Unified CLI launcher for Dockyard (\(marker)).
        # ABOUTME: Delegates to the bundled dy-cli helper across app updates and moves.

        set -e

        DY_LAUNCHER_MARKER="\(marker)"
        DY_URL_SCHEME='\(escapedScheme)'
        DY_BUNDLE_ID='\(escapedBundleID)'
        DY_APP_NAME='\(escapedAppName)'

        resolve_dy_cli() {
          if [ -n "${DY_CLI_BIN:-}" ] && [ -x "$DY_CLI_BIN" ]; then
            printf '%s\n' "$DY_CLI_BIN"
            return 0
          fi

          if [ -n "${DY_APP_BUNDLE:-}" ] && [ -x "$DY_APP_BUNDLE/Contents/Helpers/dy-cli" ]; then
            printf '%s\n' "$DY_APP_BUNDLE/Contents/Helpers/dy-cli"
            return 0
          fi

          local script_dir
          script_dir="$(cd "$(dirname "$0")" 2>/dev/null && pwd || true)"
          if [ -n "$script_dir" ] && [ -x "$script_dir/../Helpers/dy-cli" ]; then
            printf '%s\n' "$script_dir/../Helpers/dy-cli"
            return 0
          fi

          local candidate
          for candidate in \
            "/Applications/${DY_APP_NAME}.app/Contents/Helpers/dy-cli" \
            "$HOME/Applications/${DY_APP_NAME}.app/Contents/Helpers/dy-cli" \
            "/Applications/Dockyard.app/Contents/Helpers/dy-cli" \
            "$HOME/Applications/Dockyard.app/Contents/Helpers/dy-cli"
          do
            if [ -x "$candidate" ]; then
              printf '%s\n' "$candidate"
              return 0
            fi
          done

          if command -v mdfind >/dev/null 2>&1; then
            local app_path
            app_path="$(mdfind "kMDItemCFBundleIdentifier == '${DY_BUNDLE_ID}'" 2>/dev/null | head -n 1 || true)"
            if [ -n "$app_path" ] && [ -x "$app_path/Contents/Helpers/dy-cli" ]; then
              printf '%s\n' "$app_path/Contents/Helpers/dy-cli"
              return 0
            fi
          fi

          return 1
        }

        install_launcher() {
          local target="/usr/local/bin/dy"
          shift || true
          while [ "$#" -gt 0 ]; do
            case "$1" in
              --target)
                shift
                if [ -z "${1:-}" ]; then
                  echo "Error: --target requires a path" >&2
                  exit 2
                fi
                target="$1"
                ;;
              *)
                echo "Error: unknown option '$1' for --install" >&2
                exit 2
                ;;
            esac
            shift || true
          done

          local source_path
          source_path="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
          local tmp_file
          tmp_file="$(mktemp "${TMPDIR:-/tmp}/dy-launcher.XXXXXX")"
          trap 'rm -f "$tmp_file"' EXIT
          cp -f "$source_path" "$tmp_file"
          chmod 755 "$tmp_file"

          local target_dir
          target_dir="$(dirname "$target")"
          if [ -w "$target_dir" ] || { [ ! -e "$target_dir" ] && [ -w "$(dirname "$target_dir")" ]; }; then
            mkdir -p "$target_dir"
            rm -f "$target"
            install -m 755 "$tmp_file" "$target"
          else
            sudo mkdir -p "$target_dir"
            sudo rm -f "$target"
            sudo install -m 755 "$tmp_file" "$target"
          fi
          echo "Installed dy launcher to $target"
        }

        if [ "${1:-}" = "--install" ]; then
          if CLI_BIN="$(resolve_dy_cli)"; then
            exec "$CLI_BIN" "$@"
          fi
          install_launcher "$@"
          exit 0
        fi

        if CLI_BIN="$(resolve_dy_cli)"; then
          exec "$CLI_BIN" "$@"
        fi

        # Fallback when dy-cli is not installed alongside the launcher:
        # keep basic directory opening working via the URL scheme.
        case "${1:-}" in
          --help|-h)
            echo "Usage: dy [directory] | dy open <directory> | dy -- <directory>"
            echo "Dockyard app helper (dy-cli) was not found. Open or reinstall ${DY_APP_NAME}.app."
            exit 0
            ;;
          --version|-V)
            echo "dy launcher (${DY_LAUNCHER_MARKER}, dy-cli not found)"
            exit 0
            ;;
          open|--)
            shift
            ;;
          doctor|project|workstream|agent-browser|resources|sessions|watch|operation)
            echo "Error: Dockyard CLI helper (dy-cli) not found. Install or move ${DY_APP_NAME}.app to /Applications." >&2
            exit 9
            ;;
        esac

        DIR="${1:-.}"
        RESOLVED="$(cd "$DIR" 2>/dev/null && pwd)"
        if [ -z "$RESOLVED" ]; then
          echo "Error: directory '$DIR' not found" >&2
          exit 2
        fi
        ENCODED="$(python3 -c 'import sys, urllib.parse; print(urllib.parse.quote(sys.argv[1], safe="/"))' "$RESOLVED" 2>/dev/null || printf '%s' "$RESOLVED")"
        open "${DY_URL_SCHEME}://${ENCODED}"
        """
    }

    public static func defaultBundleIdentifier(for urlScheme: String) -> String {
        urlScheme == "dockyard-debug" ? "com.barnolacesc.dockyard.debug" : "com.barnolacesc.dockyard"
    }

    static func installRegularLauncher(
        to destinationPath: String,
        urlScheme: String = AppConstants.urlScheme,
        bundleIdentifier: String? = nil,
        appName: String = AppConstants.appName,
        fileManager: FileManager = .default
    ) throws {
        let script = render(
            urlScheme: urlScheme,
            bundleIdentifier: bundleIdentifier ?? defaultBundleIdentifier(for: urlScheme),
            appName: appName
        )
        let destURL = URL(fileURLWithPath: destinationPath)
        let parentDir = destURL.deletingLastPathComponent()
        try fileManager.createDirectory(at: parentDir, withIntermediateDirectories: true)

        let tmpURL = parentDir.appendingPathComponent(".dy-install-\(UUID().uuidString)")
        try Data(script.utf8).write(to: tmpURL, options: .atomic)
        defer { try? fileManager.removeItem(at: tmpURL) }
        guard Darwin.chmod(tmpURL.path, 0o755) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }

        // Remove any legacy symlink or stale file before atomic replace so symlinks are never followed.
        var st = stat()
        if lstat(destinationPath, &st) == 0 {
            if (st.st_mode & S_IFMT) == S_IFLNK {
                try fileManager.removeItem(atPath: destinationPath)
            }
        }
        guard Darwin.rename(tmpURL.path, destinationPath) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
    }

    static func inspect(
        atPath path: String,
        urlScheme: String = AppConstants.urlScheme,
        fileManager: FileManager = .default
    ) -> CLILauncherInspection {
        var st = stat()
        guard lstat(path, &st) == 0 else {
            return CLILauncherInspection(status: .notInstalled, path: path, detail: "Not installed")
        }

        let fileType = st.st_mode & S_IFMT
        if fileType == S_IFLNK {
            return CLILauncherInspection(
                status: .legacySymlink,
                path: path,
                detail: "Installed as a legacy symbolic link; reinstall to migrate to the unified launcher."
            )
        }

        guard fileType == S_IFREG else {
            return CLILauncherInspection(status: .invalid, path: path, detail: "Path is not a regular file.")
        }

        guard fileManager.isExecutableFile(atPath: path) else {
            return CLILauncherInspection(status: .invalid, path: path, detail: "File is not executable.")
        }

        let descriptor = open(path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard descriptor >= 0 else {
            return CLILauncherInspection(status: .invalid, path: path, detail: "Cannot open launcher file.")
        }
        defer { close(descriptor) }

        var fMetadata = stat()
        guard fstat(descriptor, &fMetadata) == 0,
              (fMetadata.st_mode & S_IFMT) == S_IFREG,
              fMetadata.st_size >= 0,
              fMetadata.st_size <= off_t(maximumScriptBytes)
        else {
            return CLILauncherInspection(status: .invalid, path: path, detail: "Launcher exceeds maximum size or is invalid.")
        }

        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: false)
        var data = Data()
        data.reserveCapacity(Int(fMetadata.st_size))
        do {
            while data.count <= maximumScriptBytes {
                let remaining = maximumScriptBytes + 1 - data.count
                let chunkSize = min(64 * 1024, remaining)
                guard chunkSize > 0 else { break }
                guard let chunk = try handle.read(upToCount: chunkSize), !chunk.isEmpty else { break }
                data.append(chunk)
            }
        } catch {
            return CLILauncherInspection(status: .invalid, path: path, detail: "Cannot read launcher file.")
        }

        guard data.count <= maximumScriptBytes,
              let contents = String(data: data, encoding: .utf8)
        else {
            return CLILauncherInspection(status: .invalid, path: path, detail: "Launcher is not valid UTF-8.")
        }

        if contents.contains(marker), contents.contains(urlScheme) {
            return CLILauncherInspection(status: .current, path: path, detail: "Unified launcher v2 installed.")
        }
        if contents.contains(urlScheme) {
            return CLILauncherInspection(
                status: .legacyScript,
                path: path,
                detail: "Legacy Dockyard launcher script; reinstall to enable full CLI commands."
            )
        }
        return CLILauncherInspection(status: .invalid, path: path, detail: "Unrelated executable at \(path).")
    }

    private static func singleQuoteEscape(_ value: String) -> String {
        value.replacingOccurrences(of: "'", with: "'\\''")
    }
}
