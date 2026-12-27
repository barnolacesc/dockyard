// ABOUTME: Probes macOS privacy permissions and bundle code-signing stability.
// ABOUTME: Provides deep-links to System Settings and refreshes live permission status.

import AppKit
import ApplicationServices
import Combine
import Darwin
import Foundation
import Security

enum CodeSigningStatus: Equatable, Sendable {
    case signed(identity: String)
    case adHoc
    case unsigned
    case unknown

    var isStable: Bool {
        if case .signed = self {
            return true
        }
        return false
    }
}

enum SystemPermissionStatus: Equatable, Sendable {
    case granted
    case notGranted
    case manageInSystemSettings
    case unknown
}

enum SystemPermissionKind: String, CaseIterable, Identifiable, Sendable {
    case fullDiskAccess
    case accessibility
    case automation
    case developerTools

    var id: String {
        rawValue
    }

    var systemSettingsURL: URL {
        switch self {
        case .fullDiskAccess:
            return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!
        case .accessibility:
            return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        case .automation:
            return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!
        case .developerTools:
            return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_DevTools")!
        }
    }
}

struct SystemPermissionsSnapshot: Equatable, Sendable {
    var signingStatus: CodeSigningStatus = .unknown
    var fullDiskAccess: SystemPermissionStatus = .unknown
    var accessibility: SystemPermissionStatus = .unknown
    var automation: SystemPermissionStatus = .manageInSystemSettings
    var developerTools: SystemPermissionStatus = .manageInSystemSettings

    func status(for kind: SystemPermissionKind) -> SystemPermissionStatus {
        switch kind {
        case .fullDiskAccess:
            return fullDiskAccess
        case .accessibility:
            return accessibility
        case .automation:
            return automation
        case .developerTools:
            return developerTools
        }
    }
}

enum SystemPermissionsProbe {
    static let localSigningCommand = "./scripts/dev.sh setup-signing"

    enum FileReadProbeResult: Equatable, Sendable {
        case readable
        case denied
        case missing
        case otherError
    }

    /// Files protected by macOS Full Disk Access that fail silently with EPERM/EACCES
    /// (without triggering a folder-level TCC prompt like Desktop/Documents/Downloads).
    static func defaultFullDiskAccessProbePaths(homeDirectory: String = NSHomeDirectory()) -> [String] {
        [
            "\(homeDirectory)/Library/Application Support/com.apple.TCC/TCC.db",
            "\(homeDirectory)/Library/Safari/CloudTabs.db",
            "\(homeDirectory)/Library/Safari/Bookmarks.plist",
            "\(homeDirectory)/Library/Preferences/com.apple.mail-shared.plist",
            "\(homeDirectory)/Library/Messages/chat.db",
        ]
    }

    static func evaluateFullDiskAccess(
        paths: [String],
        probe: (String) -> FileReadProbeResult = probeFileReadability
    ) -> SystemPermissionStatus {
        for path in paths {
            switch probe(path) {
            case .readable:
                return .granted
            case .denied:
                return .notGranted
            case .missing, .otherError:
                continue
            }
        }
        return .unknown
    }

    static func probeFileReadability(atPath path: String) -> FileReadProbeResult {
        let fd = Darwin.open(path, O_RDONLY | O_NONBLOCK)
        if fd >= 0 {
            Darwin.close(fd)
            return .readable
        }
        switch errno {
        case EPERM, EACCES:
            return .denied
        case ENOENT, ENOTDIR:
            return .missing
        default:
            return .otherError
        }
    }

    static func checkFullDiskAccess(homeDirectory: String = NSHomeDirectory()) -> SystemPermissionStatus {
        evaluateFullDiskAccess(paths: defaultFullDiskAccessProbePaths(homeDirectory: homeDirectory))
    }

    static func checkAccessibility() -> SystemPermissionStatus {
        AXIsProcessTrusted() ? .granted : .notGranted
    }

    static func classifySigningInfo(
        flags: UInt32?,
        certificateCommonName: String?,
        hasIdentifier: Bool
    ) -> CodeSigningStatus {
        if let flags, SecCodeSignatureFlags(rawValue: flags).contains(.adhoc) {
            return .adHoc
        }
        if let name = certificateCommonName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            return .signed(identity: name)
        }
        if !hasIdentifier {
            return .unsigned
        }
        return .adHoc
    }

    static func checkCodeSigning(bundleURL: URL = Bundle.main.bundleURL) -> CodeSigningStatus {
        var staticCode: SecStaticCode?
        let createStatus = SecStaticCodeCreateWithPath(bundleURL as CFURL, [], &staticCode)
        guard createStatus == errSecSuccess, let staticCode else {
            return .unknown
        }

        var infoCF: CFDictionary?
        let infoFlags = SecCSFlags(rawValue: kSecCSSigningInformation)
        let copyStatus = SecCodeCopySigningInformation(staticCode, infoFlags, &infoCF)
        guard copyStatus == errSecSuccess else {
            return copyStatus == errSecCSUnsigned ? .unsigned : .unknown
        }
        guard let info = infoCF as? [String: Any] else {
            return .unknown
        }

        let codeFlags = (info[kSecCodeInfoFlags as String] as? NSNumber)?.uint32Value
        let identifier = info[kSecCodeInfoIdentifier as String] as? String
        var commonName: String?
        if let certificates = info[kSecCodeInfoCertificates as String] as? [SecCertificate],
           let leaf = certificates.first
        {
            var cfName: CFString?
            if SecCertificateCopyCommonName(leaf, &cfName) == errSecSuccess, let cfName {
                commonName = cfName as String
            }
        }

        return classifySigningInfo(
            flags: codeFlags,
            certificateCommonName: commonName,
            hasIdentifier: identifier != nil
        )
    }

    static func captureSnapshot(
        bundleURL: URL = Bundle.main.bundleURL,
        homeDirectory: String = NSHomeDirectory()
    ) -> SystemPermissionsSnapshot {
        SystemPermissionsSnapshot(
            signingStatus: checkCodeSigning(bundleURL: bundleURL),
            fullDiskAccess: checkFullDiskAccess(homeDirectory: homeDirectory),
            accessibility: checkAccessibility(),
            automation: .manageInSystemSettings,
            developerTools: .manageInSystemSettings
        )
    }

    static func promptAccessibilityTrust() {
        let options = ["AXTrustedCheckOptionPrompt" as CFString: kCFBooleanTrue as Any] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }
}

@MainActor
final class SystemPermissionsMonitor: ObservableObject {
    @Published private(set) var snapshot: SystemPermissionsSnapshot
    @Published private(set) var isRefreshing: Bool = false

    private let capture: @Sendable () -> SystemPermissionsSnapshot
    private let openURL: (URL) -> Void
    private let promptAccessibility: () -> Void
    private let revealBundle: () -> Void
    private var refreshTask: Task<Void, Never>?

    init(
        initialSnapshot: SystemPermissionsSnapshot = SystemPermissionsSnapshot(),
        capture: @escaping @Sendable () -> SystemPermissionsSnapshot = { SystemPermissionsProbe.captureSnapshot() },
        openURL: @escaping (URL) -> Void = { NSWorkspace.shared.open($0) },
        promptAccessibility: @escaping () -> Void = { SystemPermissionsProbe.promptAccessibilityTrust() },
        revealBundle: @escaping () -> Void = {
            NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
        }
    ) {
        snapshot = initialSnapshot
        self.capture = capture
        self.openURL = openURL
        self.promptAccessibility = promptAccessibility
        self.revealBundle = revealBundle
    }

    deinit {
        refreshTask?.cancel()
    }

    func refresh() {
        refreshTask?.cancel()
        isRefreshing = true
        let capture = self.capture
        refreshTask = Task {
            let nextSnapshot = await Task.detached(priority: .userInitiated) {
                capture()
            }.value
            guard !Task.isCancelled else { return }
            snapshot = nextSnapshot
            isRefreshing = false
        }
    }

    func refreshSynchronously() {
        refreshTask?.cancel()
        snapshot = capture()
        isRefreshing = false
    }

    func openSystemSettings(for kind: SystemPermissionKind) {
        if kind == .accessibility, snapshot.accessibility != .granted {
            promptAccessibility()
        }
        openURL(kind.systemSettingsURL)
    }

    func revealAppInFinder() {
        revealBundle()
    }
}
