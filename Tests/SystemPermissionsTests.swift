// ABOUTME: Unit tests for macOS system permissions probing, code signing classification, and Settings actions.
// ABOUTME: Verifies Full Disk Access heuristics, signing identity stability, and System Settings deep-links.

@testable import Dockyard
import Security
import XCTest

final class SystemPermissionsTests: XCTestCase {
    func testClassifySigningInfoDetectsAdHocSignature() {
        let status = SystemPermissionsProbe.classifySigningInfo(
            flags: SecCodeSignatureFlags.adhoc.rawValue | SecCodeSignatureFlags.runtime.rawValue,
            certificateCommonName: nil,
            hasIdentifier: true
        )
        XCTAssertEqual(status, .adHoc)
        XCTAssertFalse(status.isStable)
    }

    func testClassifySigningInfoDetectsAdHocEvenWhenNameProvided() {
        let status = SystemPermissionsProbe.classifySigningInfo(
            flags: SecCodeSignatureFlags.adhoc.rawValue,
            certificateCommonName: "Should Be Ignored",
            hasIdentifier: true
        )
        XCTAssertEqual(status, .adHoc)
        XCTAssertFalse(status.isStable)
    }

    func testClassifySigningInfoDetectsSignedCertificate() {
        let status = SystemPermissionsProbe.classifySigningInfo(
            flags: SecCodeSignatureFlags.runtime.rawValue,
            certificateCommonName: "Dockyard Local",
            hasIdentifier: true
        )
        XCTAssertEqual(status, .signed(identity: "Dockyard Local"))
        XCTAssertTrue(status.isStable)
    }

    func testClassifySigningInfoDetectsUnsignedWhenNoIdentifierOrCert() {
        let status = SystemPermissionsProbe.classifySigningInfo(
            flags: nil,
            certificateCommonName: nil,
            hasIdentifier: false
        )
        XCTAssertEqual(status, .unsigned)
        XCTAssertFalse(status.isStable)
    }

    func testClassifySigningInfoTreatsBlankCertWithIdentifierAsAdHoc() {
        let status = SystemPermissionsProbe.classifySigningInfo(
            flags: 0,
            certificateCommonName: "   ",
            hasIdentifier: true
        )
        XCTAssertEqual(status, .adHoc)
    }

    func testEvaluateFullDiskAccessReturnsGrantedOnFirstReadablePath() {
        let status = SystemPermissionsProbe.evaluateFullDiskAccess(
            paths: ["/missing", "/readable", "/denied"]
        ) { path in
            switch path {
            case "/missing": return .missing
            case "/readable": return .readable
            case "/denied": return .denied
            default: return .otherError
            }
        }
        XCTAssertEqual(status, .granted)
    }

    func testEvaluateFullDiskAccessReturnsNotGrantedOnDeniedPath() {
        let status = SystemPermissionsProbe.evaluateFullDiskAccess(
            paths: ["/missing", "/denied", "/readable"]
        ) { path in
            switch path {
            case "/missing": return .missing
            case "/denied": return .denied
            case "/readable": return .readable
            default: return .otherError
            }
        }
        XCTAssertEqual(status, .notGranted)
    }

    func testEvaluateFullDiskAccessReturnsUnknownWhenAllPathsMissing() {
        let status = SystemPermissionsProbe.evaluateFullDiskAccess(
            paths: ["/a", "/b"]
        ) { _ in .missing }
        XCTAssertEqual(status, .unknown)
    }

    func testDefaultFullDiskAccessProbePathsAvoidPromptingUserFolders() {
        let paths = SystemPermissionsProbe.defaultFullDiskAccessProbePaths(homeDirectory: "/Users/test")
        XCTAssertFalse(paths.isEmpty)
        for path in paths {
            XCTAssertFalse(path.contains("/Desktop"), "Probe must not touch Desktop")
            XCTAssertFalse(path.contains("/Documents"), "Probe must not touch Documents")
            XCTAssertFalse(path.contains("/Downloads"), "Probe must not touch Downloads")
        }
    }

    func testSystemSettingsURLsMatchExpectedPrivacyAnchors() {
        XCTAssertEqual(
            SystemPermissionKind.fullDiskAccess.systemSettingsURL.absoluteString,
            "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"
        )
        XCTAssertEqual(
            SystemPermissionKind.accessibility.systemSettingsURL.absoluteString,
            "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        )
        XCTAssertEqual(
            SystemPermissionKind.automation.systemSettingsURL.absoluteString,
            "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation"
        )
        XCTAssertEqual(
            SystemPermissionKind.developerTools.systemSettingsURL.absoluteString,
            "x-apple.systempreferences:com.apple.preference.security?Privacy_DevTools"
        )
    }

    @MainActor
    func testMonitorOpenAccessibilityPromptsOnlyWhenNotGranted() {
        var openedURLs: [URL] = []
        var promptCount = 0

        let monitor = SystemPermissionsMonitor(
            initialSnapshot: SystemPermissionsSnapshot(
                signingStatus: .adHoc,
                fullDiskAccess: .notGranted,
                accessibility: .notGranted
            ),
            capture: {
                SystemPermissionsSnapshot(
                    signingStatus: .signed(identity: "Dockyard Local"),
                    fullDiskAccess: .granted,
                    accessibility: .granted
                )
            },
            openURL: { openedURLs.append($0) },
            promptAccessibility: { promptCount += 1 },
            revealBundle: {}
        )

        monitor.openSystemSettings(for: .accessibility)
        XCTAssertEqual(promptCount, 1)
        XCTAssertEqual(openedURLs.last, SystemPermissionKind.accessibility.systemSettingsURL)

        monitor.refreshSynchronously()
        XCTAssertEqual(monitor.snapshot.signingStatus, .signed(identity: "Dockyard Local"))
        XCTAssertEqual(monitor.snapshot.fullDiskAccess, .granted)
        XCTAssertEqual(monitor.snapshot.accessibility, .granted)

        monitor.openSystemSettings(for: .accessibility)
        XCTAssertEqual(promptCount, 1, "Should not prompt again once Accessibility is already granted")
        XCTAssertEqual(openedURLs.count, 2)
    }

    @MainActor
    func testMonitorOpenFullDiskAccessDoesNotTriggerAccessibilityPrompt() {
        var openedURLs: [URL] = []
        var promptCount = 0
        var revealCount = 0

        let monitor = SystemPermissionsMonitor(
            openURL: { openedURLs.append($0) },
            promptAccessibility: { promptCount += 1 },
            revealBundle: { revealCount += 1 }
        )

        monitor.openSystemSettings(for: .fullDiskAccess)
        XCTAssertEqual(promptCount, 0)
        XCTAssertEqual(openedURLs, [SystemPermissionKind.fullDiskAccess.systemSettingsURL])

        monitor.revealAppInFinder()
        XCTAssertEqual(revealCount, 1)
    }
}
