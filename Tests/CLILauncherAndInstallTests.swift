// ABOUTME: Tests unified CLI launcher installation, migration from legacy scripts/symlinks,
// ABOUTME: app-bundle relocation resilience, special directory paths, and CLI JSON/exit-code contracts.

@testable import Dockyard
import XCTest

final class CLILauncherAndInstallTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("dockyard-cli-launcher-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
        try super.tearDownWithError()
    }

    private func builtDyCLIBinaryURL() -> URL? {
        let bundleURL = Bundle(for: type(of: self)).bundleURL
        let candidates = [
            bundleURL.deletingLastPathComponent().appendingPathComponent("dy-cli"),
            Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/dy-cli"),
            bundleURL.deletingLastPathComponent().appendingPathComponent("Dockyard Debug.app/Contents/Helpers/dy-cli"),
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    private func runExecutable(
        _ url: URL,
        args: [String],
        environment: [String: String] = [:],
        cwd: URL? = nil
    ) throws -> (exitCode: Int32, stdout: String, stderr: String) {
        let process = Process()
        process.executableURL = url
        process.arguments = args
        if let cwd {
            process.currentDirectoryURL = cwd
        }
        var env = ProcessInfo.processInfo.environment
        for (k, v) in environment {
            env[k] = v
        }
        process.environment = env

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        try process.run()
        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        return (
            process.terminationStatus,
            String(data: outData, encoding: .utf8) ?? "",
            String(data: errData, encoding: .utf8) ?? ""
        )
    }

    func testLegacyScriptAndSymlinkMigrationProducesCurrentRegularLauncher() throws {
        let legacyTarget = root.appendingPathComponent("old-dy-target")
        try Data("#!/bin/bash\nopen dockyard-debug://$1\n".utf8).write(to: legacyTarget)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: legacyTarget.path)

        let installPath = root.appendingPathComponent("bin/dy")
        try FileManager.default.createDirectory(at: installPath.deletingLastPathComponent(), withIntermediateDirectories: true)

        // 1. Legacy symlink is detected as .legacySymlink and rejected by isValidLauncher
        try FileManager.default.createSymbolicLink(at: installPath, withDestinationURL: legacyTarget)
        XCTAssertEqual(CLIInstallationValidator.inspectLauncher(atPath: installPath.path).status, .legacySymlink)
        XCTAssertFalse(CLIInstallationValidator.isValidLauncher(atPath: installPath.path))

        // 2. Migrating replaces symlink with regular unified launcher without mutating legacy target
        let originalTargetData = try Data(contentsOf: legacyTarget)
        try CLILauncherTemplate.installRegularLauncher(to: installPath.path)
        XCTAssertEqual(CLIInstallationValidator.inspectLauncher(atPath: installPath.path).status, .current)
        XCTAssertTrue(CLIInstallationValidator.isValidLauncher(atPath: installPath.path))
        XCTAssertTrue(CLIInstallationValidator.isCurrentLauncher(atPath: installPath.path))
        XCTAssertEqual(try Data(contentsOf: legacyTarget), originalTargetData)

        // 3. Legacy regular script (v1 from SettingsView) is detected as .legacyScript and upgraded
        let legacyV1 = root.appendingPathComponent("bin/dy-v1")
        try Data("#!/bin/bash\nopen \(AppConstants.urlScheme)://$1\n".utf8).write(to: legacyV1)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: legacyV1.path)
        XCTAssertEqual(CLIInstallationValidator.inspectLauncher(atPath: legacyV1.path).status, .legacyScript)
        XCTAssertTrue(CLIInstallationValidator.isValidLauncher(atPath: legacyV1.path))
        XCTAssertFalse(CLIInstallationValidator.isCurrentLauncher(atPath: legacyV1.path))

        try CLILauncherTemplate.installRegularLauncher(to: legacyV1.path)
        XCTAssertEqual(CLIInstallationValidator.inspectLauncher(atPath: legacyV1.path).status, .current)
    }

    func testUnifiedLauncherSurvivesAppBundleMoveAndUpgrade() throws {
        guard let dyCLI = builtDyCLIBinaryURL() else {
            throw XCTSkip("dy-cli helper binary not found in build output")
        }

        let launcher = root.appendingPathComponent("bin/dy")
        try CLILauncherTemplate.installRegularLauncher(to: launcher.path)

        // Place app bundle at location A
        let appA = root.appendingPathComponent("LocationA/Dockyard.app")
        let helpersA = appA.appendingPathComponent("Contents/Helpers", isDirectory: true)
        try FileManager.default.createDirectory(at: helpersA, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: dyCLI, to: helpersA.appendingPathComponent("dy-cli"))

        let resA = try runExecutable(launcher, args: ["--version", "--json"], environment: [
            "DY_APP_BUNDLE": appA.path,
            "DY_CLI_BIN": "",
        ])
        XCTAssertEqual(resA.exitCode, 0)
        let jsonA = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(resA.stdout.utf8)) as? [String: Any])
        XCTAssertEqual(jsonA["ok"] as? Bool, true)
        XCTAssertEqual(jsonA["schemaVersion"] as? Int, 1)

        // Move app bundle to location B (simulating upgrade or relocation)
        let appB = root.appendingPathComponent("LocationB/Dockyard.app")
        try FileManager.default.createDirectory(at: appB.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: appA, to: appB)

        let resB = try runExecutable(launcher, args: ["--version", "--json"], environment: [
            "DY_APP_BUNDLE": appB.path,
            "DY_CLI_BIN": "",
        ])
        XCTAssertEqual(resB.exitCode, 0)
        let jsonB = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(resB.stdout.utf8)) as? [String: Any])
        XCTAssertEqual(jsonB["ok"] as? Bool, true)
    }

    func testDirectoryOpeningWithSpecialCharsAndSubcommandCollisions() throws {
        guard let dyCLI = builtDyCLIBinaryURL() else {
            throw XCTSkip("dy-cli helper binary not found in build output")
        }

        let specialDirs = [
            "espais i accents — revisió càmping",
            "reserved#chars?a=1&b=2%20test",
            "workstream",
            "doctor",
        ]

        for name in specialDirs {
            let dir = root.appendingPathComponent(name, isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

            // Both `dy open <dir>` and `dy -- <dir>` must resolve cleanly without invoking subcommands
            let openRes = try runExecutable(dyCLI, args: ["open", dir.path], environment: ["DY_DRY_OPEN": "1"])
            XCTAssertEqual(openRes.exitCode, 0, "Failed dy open for \(name): \(openRes.stderr)")
            let url1 = try XCTUnwrap(URL(string: openRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)))
            XCTAssertEqual(url1.scheme, AppConstants.urlScheme)
            XCTAssertEqual(url1.path, dir.resolvingSymlinksInPath().path)

            let dashRes = try runExecutable(dyCLI, args: ["--", dir.path], environment: ["DY_DRY_OPEN": "1"])
            XCTAssertEqual(dashRes.exitCode, 0, "Failed dy -- for \(name): \(dashRes.stderr)")
            let url2 = try XCTUnwrap(URL(string: dashRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)))
            XCTAssertEqual(url2.path, dir.resolvingSymlinksInPath().path)
        }
    }

    func testHelpVersionInvalidArgsAndAppClosedJSONContract() throws {
        guard let dyCLI = builtDyCLIBinaryURL() else {
            throw XCTSkip("dy-cli helper binary not found in build output")
        }

        let missingSocket = "/tmp/dy-missing-\(UUID().uuidString.prefix(8)).sock"

        // --help works with app closed
        let help = try runExecutable(dyCLI, args: ["--help"], environment: ["DY_CONTROL_SOCKET": missingSocket])
        XCTAssertEqual(help.exitCode, 0)
        XCTAssertTrue(help.stdout.contains("dy workstream list"))
        XCTAssertTrue(help.stdout.contains("dy agent-browser open --json"))

        for extra in [[], ["--project", "test"], ["--target", "other"], ["http://localhost:9000"], ["--dry-run"]] {
            let browser = try runExecutable(
                dyCLI, args: ["agent-browser", "open"] + extra + ["--json"], environment: ["DY_CONTROL_SOCKET": missingSocket]
            )
            let result = try CLIJSONCoding.makeDecoder().decode(CLIEnvelope<CLIEmptyData>.self, from: Data(browser.stdout.utf8))
            XCTAssertEqual(browser.exitCode, extra.isEmpty ? CLIExitCode.appUnavailable.rawValue : CLIExitCode.invalidArguments.rawValue)
            XCTAssertFalse(result.ok)
            XCTAssertNil(result.data)
            XCTAssertEqual(result.error?.code, extra.isEmpty ? .appUnavailable : .invalidArguments)
        }

        // Invalid option emits valid JSON + exit code 2
        let bad = try runExecutable(dyCLI, args: ["workstream", "list", "--unknown-flag", "--json"], environment: ["DY_CONTROL_SOCKET": missingSocket])
        XCTAssertEqual(bad.exitCode, CLIExitCode.invalidArguments.rawValue)
        let badObj = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(bad.stdout.utf8)) as? [String: Any])
        XCTAssertEqual(badObj["ok"] as? Bool, false)
        XCTAssertEqual((badObj["error"] as? [String: Any])?["code"] as? String, "invalid_arguments")

        // App closed: doctor --json succeeds locally with actionable hint
        let doc = try runExecutable(dyCLI, args: ["doctor", "--json"], environment: [
            "DY_CONTROL_SOCKET": missingSocket,
            "DY_LAUNCHER_PATH": root.appendingPathComponent("nonexistent-dy").path,
        ])
        XCTAssertEqual(doc.exitCode, 0)
        let docObj = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(doc.stdout.utf8)) as? [String: Any])
        XCTAssertEqual(docObj["ok"] as? Bool, true)
        let docData = try XCTUnwrap(docObj["data"] as? [String: Any])
        XCTAssertEqual(docData["appRunning"] as? Bool, false)
        let actions = try XCTUnwrap(docData["actions"] as? [String])
        XCTAssertTrue(actions.contains(where: { $0.contains("open -a") }))

        // App closed: management command returns structured app_unavailable (exit 9)
        let list = try runExecutable(dyCLI, args: ["project", "list", "--json"], environment: ["DY_CONTROL_SOCKET": missingSocket])
        XCTAssertEqual(list.exitCode, CLIExitCode.appUnavailable.rawValue)
        let listObj = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(list.stdout.utf8)) as? [String: Any])
        XCTAssertEqual(listObj["ok"] as? Bool, false)
        XCTAssertEqual((listObj["error"] as? [String: Any])?["code"] as? String, "app_unavailable")
    }
}
