// ABOUTME: Unit tests for CompanionServer and Mobile Companion PWA bridge.
// ABOUTME: Tests authentication token rotation, status JSON generation, and client connections.

@testable import Dockyard
import FlyingFox
import FlyingSocks
import XCTest

final class CompanionOptionsTests: XCTestCase {
    func testRecentCommandsOnlyIncludesRecognizableTerminalEntries() {
        let pane = """
        $ \u{1B}[32mgit status\u{1B}[0m
        git status should show your changes
        ⏺ Bash(swift test)
        Ran 10 tests in 0.02s
        % npm test
        • Ran git log -1
          └ abc123 initial commit
        • Ran git log -1
        """
        XCTAssertEqual(CompanionServer.recentCommands(in: pane), ["git log -1", "npm test", "swift test", "git status"])
        XCTAssertEqual(CompanionServer.recentCommands(in: pane, limit: 2), ["git log -1", "npm test"])
        XCTAssertTrue(CompanionServer.recentCommands(in: pane, limit: 0).isEmpty)
        XCTAssertTrue(CompanionServer.recentCommands(in: "Build succeeded\n❯ What next?\n────").isEmpty)
        let long = CompanionServer.recentCommands(in: "$ " + String(repeating: "a", count: 500))
        XCTAssertEqual(long.first?.count, 360)
        XCTAssertEqual(long.first?.last, "…")
    }

    func testAgentCatalogOnlyExposesInstalledToolsAndListedModelLabels() throws {
        let cache = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: cache) }
        let catalog = """
        {"models":[
          {"slug":"model-a","display_name":"Model A","visibility":"list","instructions":"private"},
          {"slug":"model-a","visibility":"list"},
          {"slug":"hidden","visibility":"hide"},
          {"slug":"unlisted"},
          {"slug":"--flag","visibility":"list"},
          {"slug":"model-b","display_name":"  ","visibility":"list"}
        ]}
        """
        try Data(catalog.utf8).write(to: cache)
        var tools = ToolStatus()
        tools.codex = .found("/private/bin/codex")
        tools.claude = .found("/private/bin/claude")
        tools.pi = .found("/private/bin/pi")
        let options = CompanionAgentOptions(tools: tools, preferredAgent: "codex", codexCache: cache)
        XCTAssertEqual(options.defaultAgent, "codex")
        XCTAssertEqual(Set(options.agents.map(\.id)), ["codex", "claude", "pi"])
        let codex = try XCTUnwrap(options.agents.first { $0.id == "codex" })
        XCTAssertEqual(codex.models, [.init(id: "model-a", name: "Model A"), .init(id: "model-b", name: "model-b")])
        XCTAssertEqual(options.agents.first { $0.id == "claude" }?.models.map(\.id), ["sonnet", "opus", "haiku"])
        XCTAssertEqual(options.agents.first { $0.id == "pi" }?.models, [])
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(options), as: UTF8.self).contains("private"))
        try Data("invalid".utf8).write(to: cache)
        let fallback = CompanionAgentOptions(tools: tools, preferredAgent: "", codexCache: cache)
        XCTAssertEqual(fallback.defaultAgent, "claude")
        XCTAssertEqual(fallback.agents.first { $0.id == "codex" }?.models, [])
    }
}

final class CompanionServerTests: XCTestCase {
    func testUnavailableTerminalExplainsTheNextStepWithoutAFixedWidthBox() {
        let missing = CompanionServer.terminalUnavailableMessage(tmuxInstalled: false, tmuxEnabled: false)
        let disabled = CompanionServer.terminalUnavailableMessage(tmuxInstalled: true, tmuxEnabled: false)
        let detached = CompanionServer.terminalUnavailableMessage(tmuxInstalled: true, tmuxEnabled: true)
        XCTAssertTrue(missing.contains("brew install tmux"))
        XCTAssertFalse(disabled.contains("brew install tmux"))
        XCTAssertTrue(disabled.contains("tmux"))
        XCTAssertFalse(detached.contains("─"))
        XCTAssertTrue(detached.contains("Dockyard"))
        XCTAssertNotEqual(disabled, detached)
    }

    func testCompanionIndexUsesBundledWebStringsWithoutChangingTheEnglishFallback() throws {
        let page = #"<html lang="en"><head></head><body>Dockyard</body></html>"#
        XCTAssertEqual(CompanionServer.localizedCompanionIndex(page, language: "en"), page)
        let localized = CompanionServer.localizedCompanionIndex(page, language: "ca")
        XCTAssertTrue(localized.contains(#"<html lang="ca">"#))
        let start = try XCTUnwrap(localized.range(of: "window.DOCKYARD_STRINGS = ")?.upperBound)
        let end = try XCTUnwrap(localized.range(of: ";</script>")?.lowerBound)
        let json = String(localized[start ..< end])
        XCTAssertFalse(json.contains("<"))
        let labels = try JSONDecoder().decode([String: String].self, from: Data(json.utf8))
        XCTAssertEqual(labels["Open terminal"], "Obre el terminal")
        XCTAssertEqual(labels["Latest"], "Ves al final")
        XCTAssertEqual(labels["Commands"], "Ordres")
        XCTAssertEqual(labels["Custom model…"], "Un altre model…")
        XCTAssertNil(labels["New Project"], "Keep desktop-only translations out of the web page")
    }

    func testTokenGenerationAndRotation() {
        let server = CompanionServer.shared
        let initialToken = server.token
        XCTAssertFalse(initialToken.isEmpty)
        XCTAssertTrue(initialToken.hasPrefix("dy_"), "Companion token should have 'dy_' prefix")
        XCTAssertEqual(initialToken.count, 35, "Companion token should be 'dy_' + 32 hex characters")

        server.rotateToken()
        let newToken = server.token
        XCTAssertFalse(newToken.isEmpty)
        XCTAssertTrue(newToken.hasPrefix("dy_"))
        XCTAssertEqual(newToken.count, 35)
        XCTAssertNotEqual(initialToken, newToken, "Token rotation should produce a new token")
    }

    func testURLConstructionWithToken() {
        let server = CompanionServer.shared
        if let localURL = server.localURL {
            XCTAssertEqual(localURL.scheme, "http")
            XCTAssertEqual(localURL.port, server.currentPort)
            let components = URLComponents(url: localURL, resolvingAgainstBaseURL: false)
            let tokenQuery = components?.queryItems?.first(where: { $0.name == "token" })?.value
            XCTAssertEqual(tokenQuery, server.token)
        }

        if let tailscaleURL = server.tailscaleURL {
            XCTAssertEqual(tailscaleURL.scheme, "http")
            XCTAssertEqual(tailscaleURL.port, server.currentPort)
            let components = URLComponents(url: tailscaleURL, resolvingAgainstBaseURL: false)
            let tokenQuery = components?.queryItems?.first(where: { $0.name == "token" })?.value
            XCTAssertEqual(tokenQuery, server.token)
        }
    }

    func testFormatPairingURL() {
        let dummyToken = "dy_abc123"

        // Standard HTTPS without trailing slash
        let url1 = CompanionServer.formatPairingURL(base: "https://companion.example.com", token: dummyToken)
        XCTAssertEqual(url1?.absoluteString, "https://companion.example.com/?token=dy_abc123")

        // Standard HTTPS with trailing slash
        let url2 = CompanionServer.formatPairingURL(base: "https://companion.example.com/", token: dummyToken)
        XCTAssertEqual(url2?.absoluteString, "https://companion.example.com/?token=dy_abc123")

        // Missing scheme defaults to https
        let url3 = CompanionServer.formatPairingURL(base: "companion.example.com", token: dummyToken)
        XCTAssertEqual(url3?.absoluteString, "https://companion.example.com/?token=dy_abc123")

        // Custom HTTP with port and subpath
        let url4 = CompanionServer.formatPairingURL(base: "http://192.168.1.50:8080/app", token: dummyToken)
        XCTAssertEqual(url4?.absoluteString, "http://192.168.1.50:8080/app?token=dy_abc123")

        // Empty and whitespace strings return nil
        XCTAssertNil(CompanionServer.formatPairingURL(base: "", token: dummyToken))
        XCTAssertNil(CompanionServer.formatPairingURL(base: "   \n\t  ", token: dummyToken))
    }

    func testCustomURLTakesPrecedenceInBestPairingURL() {
        let server = CompanionServer.shared
        let originalStored = UserDefaults.standard.string(forKey: CompanionServer.customURLStorageKey)
        defer {
            if let original = originalStored {
                UserDefaults.standard.set(original, forKey: CompanionServer.customURLStorageKey)
            } else {
                UserDefaults.standard.removeObject(forKey: CompanionServer.customURLStorageKey)
            }
        }

        UserDefaults.standard.set("https://custom-phone-companion.example.com", forKey: CompanionServer.customURLStorageKey)
        XCTAssertNotNil(server.customURL)
        XCTAssertEqual(server.customURL?.host, "custom-phone-companion.example.com")
        XCTAssertEqual(server.bestPairingURL, server.customURL)

        UserDefaults.standard.removeObject(forKey: CompanionServer.customURLStorageKey)
        if server.configFileCustomURL == nil {
            XCTAssertNil(server.customURL)
            XCTAssertEqual(server.bestPairingURL, server.tailscaleURL ?? server.localURL)
        }
    }

    func testConfigFileCodable() throws {
        let config = CompanionServer.ConfigFile(customURL: "https://companion.example.com", port: 9876, token: "my-secret-token")
        let data = try JSONEncoder().encode(config)
        let decoded = try JSONDecoder().decode(CompanionServer.ConfigFile.self, from: data)
        XCTAssertEqual(decoded.customURL, "https://companion.example.com")
        XCTAssertEqual(decoded.port, 9876)
        XCTAssertEqual(decoded.token, "my-secret-token")
    }

    func testSetCustomToken() {
        let server = CompanionServer.shared
        let originalToken = UserDefaults.standard.string(forKey: CompanionServer.tokenStorageKey)
        defer {
            if let original = originalToken {
                UserDefaults.standard.set(original, forKey: CompanionServer.tokenStorageKey)
            } else {
                UserDefaults.standard.removeObject(forKey: CompanionServer.tokenStorageKey)
            }
        }

        server.setCustomToken("custom-pass-1234")
        XCTAssertEqual(UserDefaults.standard.string(forKey: CompanionServer.tokenStorageKey), "custom-pass-1234")
    }

    @MainActor
    func testBuildStatusJSON() throws {
        let data = CompanionServer.buildStatusJSON()
        XCTAssertFalse(data.isEmpty)

        let json = try JSONSerialization.jsonObject(with: data, options: []) as? [String: Any]
        XCTAssertNotNil(json)
        XCTAssertEqual(json?["type"] as? String, "snapshot")
        let host = json?["host"] as? [String: Any]
        XCTAssertNotNil(host)
        XCTAssertNotNil(host?["name"])
        XCTAssertNotNil(host?["defaultAgent"])
        XCTAssertNotNil(host?["defaultBypass"])
        XCTAssertNotNil(json?["projects"])
        XCTAssertNotNil(json?["modelUsage"])
    }

    @MainActor
    func testBuildModelUsageList() {
        let list = CompanionServer.buildModelUsageList()
        // list should be an array (may be empty if no probe reports yet, but must be valid)
        for item in list {
            XCTAssertNotNil(item["provider"])
            XCTAssertNotNil(item["name"])
            let fiveHour = item["fiveHourRemaining"] as? Int
            let weekly = item["weeklyRemaining"] as? Int
            if let fiveHour {
                XCTAssertTrue(fiveHour >= 0 && fiveHour <= 100, "5-hour remaining must be between 0 and 100")
            }
            if let weekly {
                XCTAssertTrue(weekly >= 0 && weekly <= 100, "Weekly remaining must be between 0 and 100")
            }
        }
    }

    @MainActor
    func testWSClientRegistrationLifecycle() async throws {
        let server = CompanionServer.shared
        let initialCount = server.connectedClientsCount
        let clientID = UUID()

        let (stream, continuation) = AsyncStream<FlyingFox.WSMessage>.makeStream()
        _ = stream // keep alive

        CompanionServer.registerWSClient(id: clientID, continuation: continuation)

        for _ in 0 ..< 20 {
            if server.connectedClientsCount == initialCount + 1 { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(server.connectedClientsCount, initialCount + 1)

        CompanionServer.unregisterWSClient(id: clientID)

        for _ in 0 ..< 20 {
            if server.connectedClientsCount == initialCount { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(server.connectedClientsCount, initialCount)
    }

    func testTmuxCaptureNonExistentSessionGraceful() {
        let result = TmuxSession.capturePane(
            tmuxPath: "/usr/bin/false",
            sessionName: "nonexistent-dockyard-session-\(UUID().uuidString)",
            lines: 50,
            socket: "dockyard-test"
        )
        XCTAssertNil(result, "Capturing non-existent session should return nil without throwing")
    }

    func testTmuxSendKeysNonExistentSessionGraceful() {
        // Should not crash or throw
        TmuxSession.sendKeys(
            tmuxPath: "/usr/bin/false",
            sessionName: "nonexistent-dockyard-session-\(UUID().uuidString)",
            text: "echo hello",
            pressEnter: true,
            socket: "dockyard-test"
        )

        TmuxSession.sendInterrupt(
            tmuxPath: "/usr/bin/false",
            sessionName: "nonexistent-dockyard-session-\(UUID().uuidString)",
            socket: "dockyard-test"
        )
    }

    func testTmuxListSessionsAndSanitize() {
        XCTAssertEqual(TmuxSession.sanitize("my project:test.1"), "my-project-test-1")
        let sessions = TmuxSession.listSessions(tmuxPath: "/usr/bin/false", socket: "nonexistent-socket")
        XCTAssertTrue(sessions.isEmpty)
    }

    // MARK: - Image Upload Tests

    func testImageUploadUnauthorized() async {
        let request = HTTPRequest(
            method: .POST,
            version: .http11,
            path: "/api/workstreams/\(UUID().uuidString)/image",
            query: [],
            headers: [:],
            body: Data("test".utf8)
        )

        let response = await CompanionServer.handleUploadImage(request: request)
        XCTAssertEqual(response.statusCode, HTTPStatusCode.unauthorized)
    }

    func testImageUploadInvalidWorkstreamUUID() async {
        let server = CompanionServer.shared
        let request = HTTPRequest(
            method: .POST,
            version: .http11,
            path: "/api/workstreams/invalid-not-a-uuid/image",
            query: [],
            headers: [
                .authorization: "Bearer \(server.token)",
                .contentType: "image/png",
            ],
            body: Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00])
        )

        let response = await CompanionServer.handleUploadImage(request: request)
        XCTAssertEqual(response.statusCode, HTTPStatusCode.badRequest)
    }

    func testImageUploadWorkstreamNotFound() async {
        let server = CompanionServer.shared
        let nonExistentID = UUID().uuidString
        let request = HTTPRequest(
            method: .POST,
            version: .http11,
            path: "/api/workstreams/\(nonExistentID)/image",
            query: [],
            headers: [
                .authorization: "Bearer \(server.token)",
                .contentType: "image/png",
            ],
            body: Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00])
        )

        let response = await CompanionServer.handleUploadImage(request: request)
        XCTAssertEqual(response.statusCode, HTTPStatusCode.notFound)
    }

    func testImageUploadUnsupportedContentType() async {
        let server = CompanionServer.shared
        let workstreamID = UUID()
        let project = Project(name: "TestProject", directory: "/tmp", workstreams: [
            Workstream(name: "ws1", id: workstreamID),
        ])
        let originalProjects = ProjectStore.load()
        ProjectStore.save([project])
        defer { ProjectStore.save(originalProjects) }

        let request = HTTPRequest(
            method: .POST,
            version: .http11,
            path: "/api/workstreams/\(workstreamID.uuidString)/image",
            query: [],
            headers: [
                .authorization: "Bearer \(server.token)",
                .contentType: "text/plain",
            ],
            body: Data("plain text not an image".utf8)
        )

        let response = await CompanionServer.handleUploadImage(request: request)
        XCTAssertEqual(response.statusCode, HTTPStatusCode.badRequest)
    }

    func testImageUploadEmptyBody() async {
        let server = CompanionServer.shared
        let workstreamID = UUID()
        let project = Project(name: "TestProject", directory: "/tmp", workstreams: [
            Workstream(name: "ws1", id: workstreamID),
        ])
        let originalProjects = ProjectStore.load()
        ProjectStore.save([project])
        defer { ProjectStore.save(originalProjects) }

        let request = HTTPRequest(
            method: .POST,
            version: .http11,
            path: "/api/workstreams/\(workstreamID.uuidString)/image",
            query: [],
            headers: [
                .authorization: "Bearer \(server.token)",
                .contentType: "image/png",
            ],
            body: Data()
        )

        let response = await CompanionServer.handleUploadImage(request: request)
        XCTAssertEqual(response.statusCode, HTTPStatusCode.badRequest)
    }

    func testImageUploadRawBinarySuccessAndPermissions() async throws {
        let server = CompanionServer.shared
        let workstreamID = UUID()
        let project = Project(name: "TestProject", directory: "/tmp", workstreams: [
            Workstream(name: "ws1", id: workstreamID),
        ])
        let originalProjects = ProjectStore.load()
        ProjectStore.save([project])
        defer { ProjectStore.save(originalProjects) }

        let uploadDir = AppConstants.uploadsDirectory.appendingPathComponent(workstreamID.uuidString.lowercased())
        defer {
            try? FileManager.default.removeItem(at: uploadDir)
        }

        let pngBytes = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52])
        let request = HTTPRequest(
            method: .POST,
            version: .http11,
            path: "/api/workstreams/\(workstreamID.uuidString)/image",
            query: [],
            headers: [
                .authorization: "Bearer \(server.token)",
                .contentType: "image/png",
            ],
            body: pngBytes
        )

        let response = await CompanionServer.handleUploadImage(request: request)
        XCTAssertEqual(response.statusCode, HTTPStatusCode.ok)

        let responseData = try await response.bodyData
        let json = try JSONSerialization.jsonObject(with: responseData, options: []) as? [String: Any]
        let okVal = json?["ok"] as? Bool
        XCTAssertEqual(okVal, true)
        let pathVal = json?["path"] as? String
        let filePath = try XCTUnwrap(pathVal)
        XCTAssertTrue(filePath.hasSuffix(".png"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: filePath))

        let savedData = try Data(contentsOf: URL(fileURLWithPath: filePath))
        XCTAssertEqual(savedData, pngBytes)

        // Check directory permissions are 0o700
        let dirAttributes = try FileManager.default.attributesOfItem(atPath: uploadDir.path)
        let posixPerms = dirAttributes[.posixPermissions] as? NSNumber
        XCTAssertEqual(posixPerms?.intValue, 0o700)
    }

    func testImageUploadMultipartFormDataSuccess() async throws {
        let server = CompanionServer.shared
        let workstreamID = UUID()
        let project = Project(name: "TestProject", directory: "/tmp", workstreams: [
            Workstream(name: "ws1", id: workstreamID),
        ])
        let originalProjects = ProjectStore.load()
        ProjectStore.save([project])
        defer { ProjectStore.save(originalProjects) }

        let uploadDir = AppConstants.uploadsDirectory.appendingPathComponent(workstreamID.uuidString.lowercased())
        defer {
            try? FileManager.default.removeItem(at: uploadDir)
        }

        let boundary = "----TestBoundary987654321"
        let jpegBytes = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46, 0x49, 0x46])

        var multipartData = Data()
        multipartData.append(Data("--\(boundary)\r\n".utf8))
        multipartData.append(Data("Content-Disposition: form-data; name=\"image\"; filename=\"photo.jpeg\"\r\n".utf8))
        multipartData.append(Data("Content-Type: image/jpeg\r\n\r\n".utf8))
        multipartData.append(jpegBytes)
        multipartData.append(Data("\r\n--\(boundary)--\r\n".utf8))

        let request = HTTPRequest(
            method: .POST,
            version: .http11,
            path: "/api/workstreams/\(workstreamID.uuidString)/image",
            query: [],
            headers: [
                .authorization: "Bearer \(server.token)",
                .contentType: "multipart/form-data; boundary=\(boundary)",
            ],
            body: multipartData
        )

        let response = await CompanionServer.handleUploadImage(request: request)
        XCTAssertEqual(response.statusCode, HTTPStatusCode.ok)

        let responseData = try await response.bodyData
        let json = try JSONSerialization.jsonObject(with: responseData, options: []) as? [String: Any]
        let okVal = json?["ok"] as? Bool
        XCTAssertEqual(okVal, true)
        let pathVal = json?["path"] as? String
        let filePath = try XCTUnwrap(pathVal)
        XCTAssertTrue(filePath.hasSuffix(".jpg"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: filePath))

        let savedData = try Data(contentsOf: URL(fileURLWithPath: filePath))
        XCTAssertEqual(savedData, jpegBytes)
    }

    func testExtractImageFormats() {
        let pngBytes = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00])
        let jpegBytes = Data([0xFF, 0xD8, 0xFF, 0x00, 0x00])
        let gifBytes = Data([0x47, 0x49, 0x46, 0x38, 0x39, 0x61, 0x00])
        var webpBytes = Data([0x52, 0x49, 0x46, 0x46, 0x00, 0x00, 0x00, 0x00])
        webpBytes.append(Data([0x57, 0x45, 0x42, 0x50, 0x00, 0x00]))

        XCTAssertEqual(CompanionServer.extractImage(from: pngBytes, contentType: "image/png")?.ext, "png")
        XCTAssertEqual(CompanionServer.extractImage(from: jpegBytes, contentType: "image/jpeg")?.ext, "jpg")
        XCTAssertEqual(CompanionServer.extractImage(from: gifBytes, contentType: "image/gif")?.ext, "gif")
        XCTAssertEqual(CompanionServer.extractImage(from: webpBytes, contentType: "image/webp")?.ext, "webp")

        // Fallback detection without explicit mime
        XCTAssertEqual(CompanionServer.extractImage(from: pngBytes, contentType: "application/octet-stream")?.ext, "png")
        XCTAssertEqual(CompanionServer.extractImage(from: jpegBytes, contentType: "")?.ext, "jpg")
        XCTAssertEqual(CompanionServer.extractImage(from: gifBytes, contentType: "application/octet-stream")?.ext, "gif")
        XCTAssertEqual(CompanionServer.extractImage(from: webpBytes, contentType: "")?.ext, "webp")

        // Boundary extraction
        XCTAssertEqual(CompanionServer.extractBoundary(from: "multipart/form-data; boundary=my-boundary"), "my-boundary")
        XCTAssertEqual(CompanionServer.extractBoundary(from: "multipart/form-data; boundary=\"quoted-boundary\""), "quoted-boundary")
        XCTAssertNil(CompanionServer.extractBoundary(from: "image/png"))
    }

    // MARK: - Workstream REST Endpoint Tests

    private var originalProjects: [Project] = []
    private var testTempDir: URL?
    private var testProjectName: String?

    override func setUp() {
        super.setUp()
        originalProjects = ProjectStore.load()
    }

    override func tearDown() {
        ProjectStore.save(originalProjects)
        if let dir = testTempDir {
            try? FileManager.default.removeItem(at: dir)
            testTempDir = nil
        }
        if let name = testProjectName {
            let worktreesProjectDir = AppConstants.worktreesDirectory.appendingPathComponent(name)
            try? FileManager.default.removeItem(at: worktreesProjectDir)
            testProjectName = nil
        }
        super.tearDown()
    }

    @discardableResult
    private func git(_ args: [String], in dir: URL) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.currentDirectoryURL = dir
        process.arguments = args
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return nil }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            return nil
        }
    }

    private func createTestRepo() throws -> (URL, String) {
        let uniqueID = UUID().uuidString.prefix(8)
        let projectName = "TestProject-\(uniqueID)"
        testProjectName = projectName
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("companion-tests-\(uniqueID)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        testTempDir = tempDir
        let repoDir = tempDir.appendingPathComponent("main-repo")
        try FileManager.default.createDirectory(at: repoDir, withIntermediateDirectories: true)
        git(["init", "-b", "main"], in: repoDir)
        git(["-c", "user.email=test@dockyard.app", "-c", "user.name=DockyardTest",
             "commit", "--allow-empty", "-m", "initial commit"], in: repoDir)
        return (repoDir, projectName)
    }

    private func withTestServer(operation: (URL, String) async throws -> Void) async throws {
        let server = try HTTPServer(address: .inet(ip4: "127.0.0.1", port: 0))
        let task = Task {
            try await CompanionServer.runConfiguredServer(server)
        }
        do {
            try await server.waitUntilListening()
            guard case let .ip4(host, port) = await server.listeningAddress else {
                throw URLError(.cannotConnectToHost)
            }
            let baseURL = try XCTUnwrap(URL(string: "http://\(host):\(port)"))
            try await operation(baseURL, CompanionServer.currentToken())
        } catch {
            await server.stop()
            task.cancel()
            throw error
        }
        await server.stop()
        task.cancel()
    }

    func testFirstRequestCanReachTheLastRegisteredRoute() async throws {
        try await withTestServer { baseURL, _ in
            // The final route must enforce authentication immediately, even
            // before a client has requested the index or a status snapshot.
            let session = URLSession(configuration: .ephemeral)
            defer { session.invalidateAndCancel() }
            let (_, response) = try await session.data(from: baseURL.appendingPathComponent("ws"))
            XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 401)
        }
    }

    func testHomeScreenManifestAndPushWorkerAreAvailableBeforePairing() async throws {
        try await withTestServer { baseURL, token in
            let (manifestData, manifestResponse) = try await URLSession.shared.data(from: baseURL.appendingPathComponent("manifest.json"))
            XCTAssertEqual(manifestResponse.mimeType, "application/manifest+json")
            let manifest = try XCTUnwrap(JSONSerialization.jsonObject(with: manifestData) as? [String: Any])
            XCTAssertEqual(manifest["id"] as? String, "/")
            XCTAssertEqual(manifest["start_url"] as? String, "/")
            XCTAssertEqual(manifest["scope"] as? String, "/")
            XCTAssertEqual(manifest["display"] as? String, "standalone")
            let (script, response) = try await URLSession.shared.data(from: baseURL.appendingPathComponent("sw.js"))
            let http = try XCTUnwrap(response as? HTTPURLResponse)
            XCTAssertEqual(http.statusCode, 200)
            XCTAssertEqual(http.mimeType, "application/javascript")
            XCTAssertEqual(http.value(forHTTPHeaderField: "Service-Worker-Allowed"), "/")
            XCTAssertEqual(http.value(forHTTPHeaderField: "Cache-Control"), "no-cache")
            XCTAssertTrue(String(decoding: script, as: UTF8.self).contains("notificationclick"))
            XCTAssertFalse(String(decoding: script, as: UTF8.self).contains(token))
            let (continuity, client) = try await URLSession.shared.data(from: baseURL.appendingPathComponent("continuity.js"))
            XCTAssertEqual(client.mimeType, "application/javascript")
            XCTAssertTrue(String(decoding: continuity, as: UTF8.self).contains("DockyardContinuity"))
            XCTAssertFalse(String(decoding: continuity, as: UTF8.self).contains(token))
        }
    }

    func testCreateWorkstreamEndpointAuthValidation() async throws {
        try await withTestServer { baseURL, _ in
            let projectID = UUID()
            let endpoint = baseURL.appendingPathComponent("api/projects/\(projectID)/workstreams")

            // 1. Missing Authorization header
            var req = URLRequest(url: endpoint)
            req.httpMethod = "POST"
            let (_, res1) = try await URLSession.shared.data(for: req)
            let http1 = try XCTUnwrap(res1 as? HTTPURLResponse)
            XCTAssertEqual(http1.statusCode, 401)

            // 2. Invalid Bearer token
            var req2 = URLRequest(url: endpoint)
            req2.httpMethod = "POST"
            req2.setValue("Bearer invalid_token", forHTTPHeaderField: "Authorization")
            let (_, res2) = try await URLSession.shared.data(for: req2)
            let http2 = try XCTUnwrap(res2 as? HTTPURLResponse)
            XCTAssertEqual(http2.statusCode, 401)
        }
    }

    func testAgentCatalogRequiresPairingAndIsNotCached() async throws {
        try await withTestServer { baseURL, token in
            var request = URLRequest(url: baseURL.appendingPathComponent("api/agents"))
            let (_, unauthorized) = try await URLSession.shared.data(for: request)
            XCTAssertEqual((unauthorized as? HTTPURLResponse)?.statusCode, 401)
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let (body, response) = try await URLSession.shared.data(for: request)
            let http = try XCTUnwrap(response as? HTTPURLResponse)
            XCTAssertEqual(http.statusCode, 200)
            XCTAssertEqual(http.value(forHTTPHeaderField: "Cache-Control"), "no-store")
            let catalog = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
            XCTAssertNotNil(catalog["agents"] as? [[String: Any]])
            XCTAssertNotNil(catalog["defaultAgent"] as? String)
        }
    }

    func testHomeScreenUsesTheMacAppIcon() async throws {
        try await withTestServer { baseURL, _ in
            let (data, _) = try await URLSession.shared.data(from: baseURL.appendingPathComponent("manifest.json"))
            let manifest = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            let icons = try XCTUnwrap(manifest["icons"] as? [[String: String]])
            XCTAssertEqual(icons.compactMap { $0["src"] }, ["/icon-192.png", "/icon-512.png"])
            let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            let macIcon = try Data(contentsOf: source.appendingPathComponent("Resources/Assets.xcassets/AppIcon.appiconset/icon_512x512.png"))
            for path in ["apple-touch-icon.png", "icon-512.png"] {
                let (icon, response) = try await URLSession.shared.data(from: baseURL.appendingPathComponent(path))
                XCTAssertEqual(response.mimeType, "image/png")
                XCTAssertEqual(icon, macIcon)
            }
        }
    }

    func testCreateWorkstreamEndpointValidationFailures() async throws {
        try await withTestServer { baseURL, token in
            // 1. Invalid UUID
            let invalidEndpoint = baseURL.appendingPathComponent("api/projects/not-a-valid-uuid/workstreams")
            var req1 = URLRequest(url: invalidEndpoint)
            req1.httpMethod = "POST"
            req1.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let (_, res1) = try await URLSession.shared.data(for: req1)
            let http1 = try XCTUnwrap(res1 as? HTTPURLResponse)
            XCTAssertEqual(http1.statusCode, 400)

            // 2. Non-existent Project UUID
            let nonExistentEndpoint = baseURL.appendingPathComponent("api/projects/\(UUID())/workstreams")
            var req2 = URLRequest(url: nonExistentEndpoint)
            req2.httpMethod = "POST"
            req2.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let (_, res2) = try await URLSession.shared.data(for: req2)
            let http2 = try XCTUnwrap(res2 as? HTTPURLResponse)
            XCTAssertEqual(http2.statusCode, 404)
        }
    }

    func testCreateWorkstreamEndpointSuccess() async throws {
        let (repoDir, projectName) = try createTestRepo()
        let project = Project(name: projectName, directory: repoDir.path)
        ProjectStore.save([project])

        try await withTestServer { baseURL, token in
            let endpoint = baseURL.appendingPathComponent("api/projects/\(project.id)/workstreams")

            // Reject invalid overrides before creating a worktree or touching the project list.
            for payload in [
                #"{"model":"unbound"}"#,
                #"{"codingCLI":"unknown","model":"small"}"#,
                #"{"codingCLI":"codex","model":"--help"}"#,
                #"{"codingCLI":"claude","model":"sonnet; echo surprise"}"#,
                #"{"codingCLI":"pi","model":123}"#,
            ] {
                var invalid = URLRequest(url: endpoint)
                invalid.httpMethod = "POST"
                invalid.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                invalid.httpBody = Data(payload.utf8)
                let (_, response) = try await URLSession.shared.data(for: invalid)
                XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 400)
            }
            XCTAssertEqual(ProjectStore.load().first?.workstreams.count, 0)

            // 1. Create with explicit name in payload
            var req = URLRequest(url: endpoint)
            req.httpMethod = "POST"
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: ["name": "feature-auth"])

            let (data1, res1) = try await URLSession.shared.data(for: req)
            let http1 = try XCTUnwrap(res1 as? HTTPURLResponse)
            XCTAssertEqual(http1.statusCode, 200)

            let json1 = try JSONSerialization.jsonObject(with: data1, options: []) as? [String: Any]
            XCTAssertEqual(json1?["ok"] as? Bool, true)
            let ws1 = try XCTUnwrap(json1?["workstream"] as? [String: Any])
            XCTAssertEqual(ws1["name"] as? String, "feature-auth")
            let branch1 = try XCTUnwrap(ws1["branch"] as? String)
            XCTAssertTrue(branch1.contains("feature-auth"))

            // Verify persisted in ProjectStore
            var updatedProjects = ProjectStore.load()
            let savedProject1 = try XCTUnwrap(updatedProjects.first(where: { $0.id == project.id }))
            XCTAssertEqual(savedProject1.workstreams.count, 1)
            XCTAssertEqual(savedProject1.workstreams.first?.name, "feature-auth")

            // 2. Create without name (generates memorable name)
            var req2 = URLRequest(url: endpoint)
            req2.httpMethod = "POST"
            req2.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req2.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req2.httpBody = try JSONSerialization.data(withJSONObject: [:])

            let (data2, res2) = try await URLSession.shared.data(for: req2)
            let http2 = try XCTUnwrap(res2 as? HTTPURLResponse)
            XCTAssertEqual(http2.statusCode, 200)

            let json2 = try JSONSerialization.jsonObject(with: data2, options: []) as? [String: Any]
            XCTAssertEqual(json2?["ok"] as? Bool, true)
            let ws2 = try XCTUnwrap(json2?["workstream"] as? [String: Any])
            let generatedName = try XCTUnwrap(ws2["name"] as? String)
            XCTAssertFalse(generatedName.isEmpty)
            XCTAssertNotEqual(generatedName, "feature-auth")

            updatedProjects = ProjectStore.load()
            let savedProject2 = try XCTUnwrap(updatedProjects.first(where: { $0.id == project.id }))
            XCTAssertEqual(savedProject2.workstreams.count, 2)

            // 3. Create with explicit codingCLI and bypassPermissions
            var req3 = URLRequest(url: endpoint)
            req3.httpMethod = "POST"
            req3.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req3.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req3.httpBody = try JSONSerialization.data(withJSONObject: [
                "name": "feature-yolo",
                "codingCLI": "agy",
                "model": "provider/model:v1",
                "bypassPermissions": true,
            ])

            let (data3, res3) = try await URLSession.shared.data(for: req3)
            let http3 = try XCTUnwrap(res3 as? HTTPURLResponse)
            XCTAssertEqual(http3.statusCode, 200)

            updatedProjects = ProjectStore.load()
            let savedProject3 = try XCTUnwrap(updatedProjects.first(where: { $0.id == project.id }))
            XCTAssertEqual(savedProject3.workstreams.count, 3)
            let ws3 = try XCTUnwrap(savedProject3.workstreams.first(where: { $0.name == "feature-yolo" }))
            XCTAssertEqual(ws3.codingCLI, "agy")
            XCTAssertEqual(ws3.agentModel, "provider/model:v1")
            let created = try XCTUnwrap(JSONSerialization.jsonObject(with: data3) as? [String: Any])
            let returned = try XCTUnwrap(created["workstream"] as? [String: Any])
            XCTAssertEqual(returned["codingCLI"] as? String, "agy")
            XCTAssertEqual(returned["model"] as? String, "provider/model:v1")
            XCTAssertTrue(ws3.bypassPermissions)

            // 4. Create inheriting default codingCLI and bypassPermissions from settings
            UserDefaults.standard.set("codex", forKey: "dockyard.codingCLI")
            UserDefaults.standard.set(true, forKey: "dockyard.bypassPermissions")
            defer {
                UserDefaults.standard.removeObject(forKey: "dockyard.codingCLI")
                UserDefaults.standard.removeObject(forKey: "dockyard.bypassPermissions")
            }

            var req4 = URLRequest(url: endpoint)
            req4.httpMethod = "POST"
            req4.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req4.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req4.httpBody = try JSONSerialization.data(withJSONObject: [
                "name": "feature-inherited",
            ])

            let (data4, res4) = try await URLSession.shared.data(for: req4)
            let http4 = try XCTUnwrap(res4 as? HTTPURLResponse)
            XCTAssertEqual(http4.statusCode, 200)

            updatedProjects = ProjectStore.load()
            let savedProject4 = try XCTUnwrap(updatedProjects.first(where: { $0.id == project.id }))
            XCTAssertEqual(savedProject4.workstreams.count, 4)
            let ws4 = try XCTUnwrap(savedProject4.workstreams.first(where: { $0.name == "feature-inherited" }))
            XCTAssertEqual(ws4.codingCLI, "codex")
            XCTAssertNil(ws4.agentModel)
            XCTAssertTrue(ws4.bypassPermissions)
        }
    }

    func testCloseWorkstreamEndpointAuthAndValidation() async throws {
        try await withTestServer { baseURL, token in
            let wsID = UUID()
            let endpoint = baseURL.appendingPathComponent("api/workstreams/\(wsID)/close")

            // 1. Missing Authorization header
            var req1 = URLRequest(url: endpoint)
            req1.httpMethod = "POST"
            let (_, res1) = try await URLSession.shared.data(for: req1)
            let http1 = try XCTUnwrap(res1 as? HTTPURLResponse)
            XCTAssertEqual(http1.statusCode, 401)

            // 2. Invalid Bearer token
            var req2 = URLRequest(url: endpoint)
            req2.httpMethod = "POST"
            req2.setValue("Bearer bad_token", forHTTPHeaderField: "Authorization")
            let (_, res2) = try await URLSession.shared.data(for: req2)
            let http2 = try XCTUnwrap(res2 as? HTTPURLResponse)
            XCTAssertEqual(http2.statusCode, 401)

            // 3. Invalid UUID
            let invalidEndpoint = baseURL.appendingPathComponent("api/workstreams/invalid-uuid/close")
            var req3 = URLRequest(url: invalidEndpoint)
            req3.httpMethod = "POST"
            req3.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let (_, res3) = try await URLSession.shared.data(for: req3)
            let http3 = try XCTUnwrap(res3 as? HTTPURLResponse)
            XCTAssertEqual(http3.statusCode, 400)

            // 4. Non-existent workstream UUID
            let (_, res4) = try await URLSession.shared.data(for: {
                var r = URLRequest(url: endpoint)
                r.httpMethod = "POST"
                r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                return r
            }())
            let http4 = try XCTUnwrap(res4 as? HTTPURLResponse)
            XCTAssertEqual(http4.statusCode, 404)
        }
    }

    func testCloseWorkstreamEndpointSuccess() async throws {
        let ws1 = Workstream(name: "active-stream-1")
        let ws2 = Workstream(name: "active-stream-2")
        var project = Project(name: "TestProject", directory: "/tmp/fake-dir")
        project.workstreams = [ws1, ws2]
        ProjectStore.save([project])

        try await withTestServer { baseURL, token in
            let endpoint = baseURL.appendingPathComponent("api/workstreams/\(ws1.id)/close")

            var req = URLRequest(url: endpoint)
            req.httpMethod = "POST"
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

            let (data, res) = try await URLSession.shared.data(for: req)
            let http = try XCTUnwrap(res as? HTTPURLResponse)
            XCTAssertEqual(http.statusCode, 200)

            let json = try JSONSerialization.jsonObject(with: data, options: []) as? [String: Any]
            XCTAssertEqual(json?["ok"] as? Bool, true)

            // Verify ws1 is removed, ws2 remains
            let updatedProjects = ProjectStore.load()
            let savedProject = try XCTUnwrap(updatedProjects.first(where: { $0.id == project.id }))
            XCTAssertEqual(savedProject.workstreams.count, 1)
            XCTAssertEqual(savedProject.workstreams.first?.id, ws2.id)
        }
    }

    func testUsageRefreshEndpoint() async throws {
        try await withTestServer { baseURL, token in
            let endpoint = baseURL.appendingPathComponent("api/usage/refresh")

            var req = URLRequest(url: endpoint)
            req.httpMethod = "POST"
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

            let (data, res) = try await URLSession.shared.data(for: req)
            let http = try XCTUnwrap(res as? HTTPURLResponse)
            XCTAssertEqual(http.statusCode, 200)

            let json = try JSONSerialization.jsonObject(with: data, options: []) as? [String: Any]
            XCTAssertEqual(json?["ok"] as? Bool, true)
        }
    }

    func testModelUsageRemainingPercentagesCalculations() {
        // Codex reports used percent, so remaining percent is (100 - usedPercent) clamped between 0 and 100
        let codexFullUsage = CodexUsageReport.Window(usedPercent: 100, resetsAt: nil, windowMinutes: 300)
        let codexZeroUsage = CodexUsageReport.Window(usedPercent: 0, resetsAt: nil, windowMinutes: 300)
        let codexPartialUsage = CodexUsageReport.Window(usedPercent: 95, resetsAt: nil, windowMinutes: 300)

        XCTAssertEqual(max(0, min(100, 100 - codexFullUsage.usedPercent)), 0)
        XCTAssertEqual(max(0, min(100, 100 - codexZeroUsage.usedPercent)), 100)
        XCTAssertEqual(max(0, min(100, 100 - codexPartialUsage.usedPercent)), 5)

        // Antigravity report directly provides remainingPercent
        let agyWindow = AgyUsageReport.Window(usedPercent: 4, remainingPercent: 96, resetsAt: nil)
        XCTAssertEqual(agyWindow.remainingPercent, 96)
        XCTAssertEqual(agyWindow.usedPercent, 4)

        // Claude report provides percentUsed, so remaining is 100 - percentUsed
        let claudeWindow = ClaudeUsageReport.Window(percentUsed: 15, resetText: "5h")
        XCTAssertEqual(max(0, min(100, 100 - claudeWindow.percentUsed)), 85)
    }

    // MARK: - Quick Prompts Tests

    func testQuickPromptStoreDefaultsSanitizationAndPersistence() throws {
        let suiteName = "dockyard.tests.quick-prompts.\(UUID().uuidString)"
        let testDefaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { testDefaults.removePersistentDomain(forName: suiteName) }

        let defaultsList = CompanionQuickPromptStore.load(defaults: testDefaults)
        let titles = defaultsList.map(\.title)
        XCTAssertTrue(titles.contains("Continue"))
        XCTAssertTrue(titles.contains("TL;DR"))
        XCTAssertTrue(titles.contains("Recap"))
        XCTAssertTrue(titles.contains("ELI5"))

        let duplicateID = UUID()
        let saved = CompanionQuickPromptStore.save([
            CompanionQuickPrompt(id: duplicateID, title: "  My\nPrompt  ", prompt: "  Do the thing  ", icon: "unknown-icon"),
            CompanionQuickPrompt(id: duplicateID, title: "Second", prompt: "Check status", icon: "zap"),
            CompanionQuickPrompt(title: "   ", prompt: "Should be dropped"),
            CompanionQuickPrompt(title: "No body", prompt: "   "),
        ], defaults: testDefaults)

        XCTAssertEqual(saved.count, 2)
        XCTAssertEqual(saved[0].title, "My Prompt")
        XCTAssertEqual(saved[0].prompt, "Do the thing")
        XCTAssertEqual(saved[0].icon, CompanionQuickPromptIcon.message.rawValue)
        XCTAssertEqual(saved[1].title, "Second")
        XCTAssertEqual(saved[1].icon, CompanionQuickPromptIcon.zap.rawValue)
        XCTAssertNotEqual(saved[0].id, saved[1].id)

        let reloaded = CompanionQuickPromptStore.load(defaults: testDefaults)
        XCTAssertEqual(reloaded, saved)

        let restored = CompanionQuickPromptStore.resetToDefaults(defaults: testDefaults)
        XCTAssertEqual(restored, CompanionQuickPromptStore.defaultPrompts)
        XCTAssertEqual(CompanionQuickPromptStore.load(defaults: testDefaults), CompanionQuickPromptStore.defaultPrompts)
    }

    @MainActor
    func testBuildStatusJSONIncludesQuickPrompts() throws {
        let data = CompanionServer.buildStatusJSON()
        let json = try JSONSerialization.jsonObject(with: data, options: []) as? [String: Any]
        let quickPrompts = try XCTUnwrap(json?["quickPrompts"] as? [[String: Any]])
        XCTAssertFalse(quickPrompts.isEmpty)
        XCTAssertNotNil(quickPrompts.first?["title"])
        XCTAssertNotNil(quickPrompts.first?["prompt"])
        XCTAssertNotNil(quickPrompts.first?["icon"])
    }

    func testQuickPromptsEndpointsAuthValidationAndRoundTrip() async throws {
        let originalData = UserDefaults.standard.data(forKey: CompanionQuickPromptStore.storageKey)
        defer {
            if let originalData {
                UserDefaults.standard.set(originalData, forKey: CompanionQuickPromptStore.storageKey)
            } else {
                UserDefaults.standard.removeObject(forKey: CompanionQuickPromptStore.storageKey)
            }
        }

        try await withTestServer { baseURL, token in
            let endpoint = baseURL.appendingPathComponent("api/quick-prompts")
            let resetEndpoint = baseURL.appendingPathComponent("api/quick-prompts/reset")

            // 1. Unauthorized GET & PUT
            let (_, resUnauthGet) = try await URLSession.shared.data(from: endpoint)
            XCTAssertEqual((resUnauthGet as? HTTPURLResponse)?.statusCode, 401)

            var unauthPut = URLRequest(url: endpoint)
            unauthPut.httpMethod = "PUT"
            unauthPut.httpBody = Data("{\"prompts\":[]}".utf8)
            let (_, resUnauthPut) = try await URLSession.shared.data(for: unauthPut)
            XCTAssertEqual((resUnauthPut as? HTTPURLResponse)?.statusCode, 401)

            // 2. Invalid JSON body returns 400
            var badPut = URLRequest(url: endpoint)
            badPut.httpMethod = "PUT"
            badPut.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            badPut.setValue("application/json", forHTTPHeaderField: "Content-Type")
            badPut.httpBody = Data("not-json".utf8)
            let (_, resBadPut) = try await URLSession.shared.data(for: badPut)
            XCTAssertEqual((resBadPut as? HTTPURLResponse)?.statusCode, 400)

            // 3. Valid PUT saves and GET returns updated prompts
            var validPut = URLRequest(url: endpoint)
            validPut.httpMethod = "PUT"
            validPut.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            validPut.setValue("application/json", forHTTPHeaderField: "Content-Type")
            validPut.httpBody = try JSONSerialization.data(withJSONObject: [
                "prompts": [
                    ["title": "Continua", "prompt": "Continua on ho havies deixat.", "icon": "play"],
                    ["title": "ELI5", "prompt": "Explica-m'ho com si tingués 5 anys.", "icon": "sparkles"],
                ],
            ])
            let (putData, putRes) = try await URLSession.shared.data(for: validPut)
            XCTAssertEqual((putRes as? HTTPURLResponse)?.statusCode, 200)
            let putJSON = try JSONSerialization.jsonObject(with: putData, options: []) as? [String: Any]
            XCTAssertEqual(putJSON?["ok"] as? Bool, true)
            let savedPrompts = try XCTUnwrap(putJSON?["prompts"] as? [[String: Any]])
            XCTAssertEqual(savedPrompts.count, 2)
            XCTAssertEqual(savedPrompts[0]["title"] as? String, "Continua")
            XCTAssertEqual(savedPrompts[1]["title"] as? String, "ELI5")

            var authGet = URLRequest(url: endpoint)
            authGet.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let (getData, getRes) = try await URLSession.shared.data(for: authGet)
            XCTAssertEqual((getRes as? HTTPURLResponse)?.statusCode, 200)
            let getJSON = try JSONSerialization.jsonObject(with: getData, options: []) as? [String: Any]
            let fetchedPrompts = try XCTUnwrap(getJSON?["prompts"] as? [[String: Any]])
            XCTAssertEqual(fetchedPrompts.count, 2)

            // 4. POST reset restores defaults
            var resetReq = URLRequest(url: resetEndpoint)
            resetReq.httpMethod = "POST"
            resetReq.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let (resetData, resetRes) = try await URLSession.shared.data(for: resetReq)
            XCTAssertEqual((resetRes as? HTTPURLResponse)?.statusCode, 200)
            let resetJSON = try JSONSerialization.jsonObject(with: resetData, options: []) as? [String: Any]
            let restoredPrompts = try XCTUnwrap(resetJSON?["prompts"] as? [[String: Any]])
            XCTAssertEqual(restoredPrompts.count, CompanionQuickPromptStore.defaultPrompts.count)
        }
    }

    // MARK: - Task-First Companion Status, Excerpt & Idempotent Delivery Tests

    func testTmuxSendKeysAndInterruptReturnFalseOnFailure() {
        let sendResult = TmuxSession.sendKeys(
            tmuxPath: "/usr/bin/false",
            sessionName: "nonexistent-session",
            text: "hello",
            pressEnter: true,
            socket: "dockyard-test"
        )
        XCTAssertFalse(sendResult)

        let interruptResult = TmuxSession.sendInterrupt(
            tmuxPath: "/usr/bin/false",
            sessionName: "nonexistent-session",
            socket: "dockyard-test"
        )
        XCTAssertFalse(interruptResult)
    }

    func testMatchTmuxSessionNameMatchesAgySessionByWorkstreamID() {
        let agyWS = Workstream(name: "scroll-fix", codingCLI: CodingCLI.agy.rawValue)
        let agySession = TmuxSession.agySessionName(workstreamID: agyWS.id)
        let matched = CompanionServer.matchTmuxSessionName(
            for: agyWS,
            projectName: "Dockyard",
            activeSessions: [agySession]
        )
        XCTAssertEqual(matched, agySession)
    }

    func testBuildStatusJSONIncludesTruthfulStateCapabilitiesAndMetadata() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("companion-status-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let claudeDir = tempDir.appendingPathComponent("ws-claude")
        let stateDir = claudeDir.appendingPathComponent(".dockyard-state")
        try FileManager.default.createDirectory(at: stateDir, withIntermediateDirectories: true)
        try "Fix OAuth redirect race on Safari".write(
            to: stateDir.appendingPathComponent("description"),
            atomically: true,
            encoding: .utf8
        )

        let claudeWS = Workstream(name: "oauth-fix", worktreePath: claudeDir.path, codingCLI: "claude")
        let codexWS = Workstream(name: "codex-task", worktreePath: tempDir.path, codingCLI: "codex", agentModel: "model-a")
        let opencodeWS = Workstream(name: "opencode-task", worktreePath: tempDir.path, codingCLI: "opencode")
        let offlineWS = Workstream(name: "offline-task", worktreePath: tempDir.path, codingCLI: "claude")

        let project = Project(
            name: "Dockyard",
            directory: tempDir.path,
            workstreams: [claudeWS, codexWS, opencodeWS, offlineWS],
            color: .blue,
            icon: "⚓️"
        )

        let now = Date(timeIntervalSince1970: 1_790_000_000)
        let activeSessions: Set<String> = [
            TmuxSession.sessionName(project: "Dockyard", workstream: "oauth-fix", role: "agent"),
            TmuxSession.codexSessionName(workstreamID: codexWS.id),
            TmuxSession.sessionName(project: "Dockyard", workstream: "opencode-task", role: "agent"),
        ]

        let data = CompanionServer.buildStatusJSON(
            projects: [project],
            agentStates: [
                claudeWS.id: .waiting,
                codexWS.id: .working,
            ],
            stateUpdatedAt: [
                claudeWS.id: now.addingTimeInterval(-45),
                codexWS.id: now.addingTimeInterval(-5),
            ],
            activeSubagentsByWorkstreamID: [
                claudeWS.id: [
                    AgentSubagentSnapshot(
                        workstreamID: claudeWS.id,
                        agentID: "sub-1",
                        agentType: "Explore",
                        updatedAt: now.addingTimeInterval(-10),
                        pid: Int32(getpid())
                    ),
                ],
                // Codex does not report subagent state; stray entries must not be exposed as verified helpers.
                codexWS.id: [
                    AgentSubagentSnapshot(
                        workstreamID: codexWS.id,
                        agentID: "sub-2",
                        agentType: "Helper",
                        updatedAt: now,
                        pid: Int32(getpid())
                    ),
                ],
            ],
            chromeActives: [claudeWS.id],
            activeTmuxSessions: activeSessions,
            tmuxInstalled: true,
            tmuxEnabled: true,
            defaultAgentRaw: "claude",
            defaultBypass: false,
            modelUsage: [],
            activeWorkstreamID: codexWS.id,
            inbox: [claudeWS.id: .init(turn: "waiting:1", unread: false, muted: true, failed: false)],
            now: now
        )

        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["type"] as? String, "snapshot")
        XCTAssertEqual(json["activeWorkstreamId"] as? String, codexWS.id.uuidString.lowercased())
        XCTAssertNotNil(json["generatedAt"] as? String)

        let host = try XCTUnwrap(json["host"] as? [String: Any])
        XCTAssertEqual(host["tmuxInstalled"] as? Bool, true)
        XCTAssertEqual(host["tmuxEnabled"] as? Bool, true)

        let projectsJSON = try XCTUnwrap(json["projects"] as? [[String: Any]])
        XCTAssertEqual(projectsJSON.count, 1)
        XCTAssertEqual(projectsJSON[0]["icon"] as? String, "⚓️")
        XCTAssertEqual(projectsJSON[0]["color"] as? String, "blue")

        let workstreams = try XCTUnwrap(projectsJSON[0]["workstreams"] as? [[String: Any]])
        let byID = Dictionary(uniqueKeysWithValues: workstreams.compactMap { dict -> (String, [String: Any])? in
            guard let id = dict["id"] as? String else { return nil }
            return (id, dict)
        })

        // 1. Claude waiting with verified subagent and task description
        let claudeJSON = try XCTUnwrap(byID[claudeWS.id.uuidString.lowercased()])
        let inbox = try XCTUnwrap(claudeJSON["inbox"] as? [String: Any])
        XCTAssertEqual(inbox["turn"] as? String, "waiting:1")
        XCTAssertEqual(inbox["unread"] as? Bool, false)
        XCTAssertEqual(inbox["muted"] as? Bool, true)
        XCTAssertEqual(claudeJSON["agentState"] as? String, "waiting")
        XCTAssertEqual(claudeJSON["hasLiveAgent"] as? Bool, true)
        XCTAssertEqual(claudeJSON["tmuxActive"] as? Bool, true)
        XCTAssertEqual(claudeJSON["codingCLI"] as? String, "claude")
        XCTAssertEqual(claudeJSON["taskDescription"] as? String, "Fix OAuth redirect race on Safari")
        XCTAssertNotNil(claudeJSON["agentStateUpdatedAt"] as? String)
        XCTAssertEqual(claudeJSON["activeSubagents"] as? Int, 1)
        let claudeSubs = try XCTUnwrap(claudeJSON["subagents"] as? [[String: Any]])
        XCTAssertEqual(claudeSubs.count, 1)
        XCTAssertEqual(claudeSubs[0]["type"] as? String, "Explore")
        let claudeCaps = try XCTUnwrap(claudeJSON["capabilities"] as? [String: Any])
        XCTAssertEqual(claudeCaps["supportsLivePermissionControl"] as? Bool, true)
        XCTAssertEqual(claudeCaps["reportsSubagentState"] as? Bool, true)

        // 2. Codex working: subagents suppressed because provider capability is false
        let codexJSON = try XCTUnwrap(byID[codexWS.id.uuidString.lowercased()])
        XCTAssertEqual(codexJSON["agentState"] as? String, "working")
        XCTAssertEqual(codexJSON["model"] as? String, "model-a")
        XCTAssertNil(claudeJSON["model"])
        XCTAssertEqual(codexJSON["activeSubagents"] as? Int, 0)
        let codexSubs = try XCTUnwrap(codexJSON["subagents"] as? [[String: Any]])
        XCTAssertTrue(codexSubs.isEmpty)
        let codexCaps = try XCTUnwrap(codexJSON["capabilities"] as? [String: Any])
        XCTAssertEqual(codexCaps["reportsSubagentState"] as? Bool, false)

        // 3. OpenCode active in tmux without hooks -> truthful "unknown"
        let opencodeJSON = try XCTUnwrap(byID[opencodeWS.id.uuidString.lowercased()])
        XCTAssertEqual(opencodeJSON["agentState"] as? String, "unknown")
        XCTAssertEqual(opencodeJSON["hasLiveAgent"] as? Bool, false)
        XCTAssertEqual(opencodeJSON["tmuxActive"] as? Bool, true)
        let opencodeCaps = try XCTUnwrap(opencodeJSON["capabilities"] as? [String: Any])
        XCTAssertEqual(opencodeCaps["reportsMainAgentState"] as? Bool, false)
        XCTAssertEqual(opencodeCaps["supportsLivePermissionControl"] as? Bool, false)

        // 4. Offline Claude workstream without tmux -> truthful "offline"
        let offlineJSON = try XCTUnwrap(byID[offlineWS.id.uuidString.lowercased()])
        XCTAssertEqual(offlineJSON["agentState"] as? String, "offline")
        XCTAssertEqual(offlineJSON["hasLiveAgent"] as? Bool, false)
        XCTAssertEqual(offlineJSON["tmuxActive"] as? Bool, false)
    }

    func testExtractActivityExcerptStripsANSIAndDetectsApprovalPrompt() {
        let rawPane = """
        \u{001B}[36m──────────────────────────────\u{001B}[0m
        \u{001B}[1;32m✓\u{001B}[0m Ran swift test (18 passed)
        \u{001B}[1;32m✓\u{001B}[0m Ran swift test (18 passed)
        ⠋
        ❯
        \u{001B}[33mBash command: git push origin feat/companion\u{001B}[0m
        Do you want to proceed? (y/n)
        """

        let excerpt = CompanionServer.extractActivityExcerpt(from: rawPane, maxLines: 10)
        XCTAssertEqual(excerpt.lines, [
            "✓ Ran swift test (18 passed)",
            "Bash command: git push origin feat/companion",
            "Do you want to proceed? (y/n)",
        ])
        XCTAssertEqual(excerpt.summaryLine, "Do you want to proceed? (y/n)")
        XCTAssertTrue(excerpt.hasApprovalPrompt)

        let normalPane = "Building target Dockyard...\nCompile complete in 2.4s"
        let normalExcerpt = CompanionServer.extractActivityExcerpt(from: normalPane, maxLines: 1)
        XCTAssertEqual(normalExcerpt.lines, ["Compile complete in 2.4s"])
        XCTAssertEqual(normalExcerpt.summaryLine, "Compile complete in 2.4s")
        XCTAssertFalse(normalExcerpt.hasApprovalPrompt)
    }

    func testPerformIdempotentDeliveryDeduplicatesAndHandlesFailures() {
        let ledger = CompanionServer.DeliveryLedger()
        let wsID = UUID()
        var sendCount = 0
        let fixedNow = Date(timeIntervalSince1970: 1_790_000_000)

        // 1. First delivery sends once
        let first = CompanionServer.performIdempotentDelivery(
            workstreamID: wsID,
            clientMessageID: "msg-retry-1",
            ledger: ledger,
            workstreamExists: { _ in true },
            resolveSession: { _ in ("/opt/homebrew/bin/tmux", "session-1") },
            send: { _, _ in
                sendCount += 1
                return true
            },
            now: { fixedNow }
        )
        XCTAssertTrue(first.delivered)
        XCTAssertFalse(first.duplicate)
        XCTAssertEqual(sendCount, 1)

        // 2. Retrying the exact same clientMessageID returns duplicate without sending again
        let retry = CompanionServer.performIdempotentDelivery(
            workstreamID: wsID,
            clientMessageID: "msg-retry-1",
            ledger: ledger,
            workstreamExists: { _ in true },
            resolveSession: { _ in ("/opt/homebrew/bin/tmux", "session-1") },
            send: { _, _ in
                sendCount += 1
                return true
            },
            now: { fixedNow.addingTimeInterval(5) }
        )
        XCTAssertTrue(retry.delivered)
        XCTAssertTrue(retry.duplicate)
        XCTAssertEqual(sendCount, 1, "Idempotent retry must not resend keystrokes to tmux")

        // 3. Offline session fails honestly and does NOT pollute ledger
        let offline = CompanionServer.performIdempotentDelivery(
            workstreamID: wsID,
            clientMessageID: "msg-offline-1",
            ledger: ledger,
            workstreamExists: { _ in true },
            resolveSession: { _ in nil },
            send: { _, _ in
                sendCount += 1
                return true
            },
            now: { fixedNow }
        )
        XCTAssertFalse(offline.delivered)
        XCTAssertEqual(offline.reason, .sessionOffline)
        XCTAssertEqual(CompanionServer.deliveryHTTPResponse(for: offline).statusCode, .conflict)

        // 4. Retrying msg-offline-1 once back online delivers cleanly
        let recovered = CompanionServer.performIdempotentDelivery(
            workstreamID: wsID,
            clientMessageID: "msg-offline-1",
            ledger: ledger,
            workstreamExists: { _ in true },
            resolveSession: { _ in ("/opt/homebrew/bin/tmux", "session-1") },
            send: { _, _ in
                sendCount += 1
                return true
            },
            now: { fixedNow.addingTimeInterval(10) }
        )
        XCTAssertTrue(recovered.delivered)
        XCTAssertFalse(recovered.duplicate)
        XCTAssertEqual(sendCount, 2)

        // 5. Failed tmux send returns 502 deliveryFailed
        let failed = CompanionServer.performIdempotentDelivery(
            workstreamID: wsID,
            clientMessageID: "msg-fail-1",
            ledger: ledger,
            workstreamExists: { _ in true },
            resolveSession: { _ in ("/opt/homebrew/bin/tmux", "session-1") },
            send: { _, _ in false },
            now: { fixedNow }
        )
        XCTAssertFalse(failed.delivered)
        XCTAssertEqual(failed.reason, .deliveryFailed)
        XCTAssertEqual(CompanionServer.deliveryHTTPResponse(for: failed).statusCode, .badGateway)

        // 6. Missing workstream returns 404
        let missing = CompanionServer.performIdempotentDelivery(
            workstreamID: UUID(),
            clientMessageID: "msg-missing-1",
            ledger: ledger,
            workstreamExists: { _ in false },
            resolveSession: { _ in nil },
            send: { _, _ in true },
            now: { fixedNow }
        )
        XCTAssertFalse(missing.delivered)
        XCTAssertEqual(missing.reason, .workstreamNotFound)
        XCTAssertEqual(CompanionServer.deliveryHTTPResponse(for: missing).statusCode, .notFound)
    }

    func testActivityAndOfflineInputEndpointsOverHTTP() async throws {
        let ws = Workstream(name: "offline-http-test")
        let project = Project(name: "TestProject", directory: "/tmp/fake-dir", workstreams: [ws])
        ProjectStore.save([project])

        try await withTestServer { baseURL, token in
            // 1. Unauthorized activity request -> 401
            let activityURL = baseURL.appendingPathComponent("api/workstreams/\(ws.id.uuidString.lowercased())/activity")
            let (_, unauthRes) = try await URLSession.shared.data(for: URLRequest(url: activityURL))
            XCTAssertEqual((unauthRes as? HTTPURLResponse)?.statusCode, 401)

            // 2. Authorized activity request for offline workstream -> 200 with tmuxActive: false
            var actReq = URLRequest(url: activityURL)
            actReq.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let (actData, actRes) = try await URLSession.shared.data(for: actReq)
            XCTAssertEqual((actRes as? HTTPURLResponse)?.statusCode, 200)
            let actJSON = try XCTUnwrap(try JSONSerialization.jsonObject(with: actData) as? [String: Any])
            XCTAssertEqual(actJSON["tmuxActive"] as? Bool, false)
            XCTAssertEqual(actJSON["reason"] as? String, "session_offline")
            XCTAssertEqual((actJSON["lines"] as? [String])?.isEmpty, true)
            XCTAssertNotNil(actJSON["milestones"] as? [[String: Any]])
            XCTAssertNotNil(actJSON["outcome"] as? [String: Any])
            XCTAssertNotNil(actJSON["providerDetail"] as? [String: Any])

            var compact = actReq
            compact.url = activityURL.appending(queryItems: [URLQueryItem(name: "details", value: "0")])
            let (compactData, compactResponse) = try await URLSession.shared.data(for: compact)
            XCTAssertEqual((compactResponse as? HTTPURLResponse)?.value(forHTTPHeaderField: "Cache-Control"), "no-store")
            let preview = try XCTUnwrap(JSONSerialization.jsonObject(with: compactData) as? [String: Any])
            XCTAssertEqual(preview["recentCommands"] as? [String], [])
            XCTAssertEqual(preview["reason"] as? String, "session_offline")
            XCTAssertNil(preview["outcome"])
            XCTAssertNil(preview["providerDetail"])

            // 3. POST /input on offline workstream -> 409 session_offline
            let inputURL = baseURL.appendingPathComponent("api/workstreams/\(ws.id.uuidString.lowercased())/input")
            var inputReq = URLRequest(url: inputURL)
            inputReq.httpMethod = "POST"
            inputReq.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            inputReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
            inputReq.httpBody = try JSONSerialization.data(withJSONObject: [
                "text": "continue please",
                "pressEnter": true,
                "clientMessageId": "test-msg-409",
            ])
            let (inputData, inputRes) = try await URLSession.shared.data(for: inputReq)
            XCTAssertEqual((inputRes as? HTTPURLResponse)?.statusCode, 409)
            let inputJSON = try XCTUnwrap(try JSONSerialization.jsonObject(with: inputData) as? [String: Any])
            XCTAssertEqual(inputJSON["ok"] as? Bool, false)
            XCTAssertEqual(inputJSON["delivered"] as? Bool, false)
            XCTAssertEqual(inputJSON["reason"] as? String, "session_offline")

            // 4. Empty input without Enter -> 400 empty_input
            var emptyReq = URLRequest(url: inputURL)
            emptyReq.httpMethod = "POST"
            emptyReq.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            emptyReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
            emptyReq.httpBody = try JSONSerialization.data(withJSONObject: [
                "text": "",
                "pressEnter": false,
            ])
            let (_, emptyRes) = try await URLSession.shared.data(for: emptyReq)
            XCTAssertEqual((emptyRes as? HTTPURLResponse)?.statusCode, 400)
        }
    }

    // MARK: - P0.3 Activity Timeline & Outcome Summary Tests

    func testExtractActivityTimelineGroupsNoiseAndPreservesHighSignalEvents() {
        let rawPane = """
        ────────────────────────
        Analyzing companion server architecture
        Checking WorkstreamOutcomeSnapshot types
        Verifying WebSocket broadcast paths
        Edited Sources/Models/CompanionServer.swift
        Updated Resources/Web/app.js
        $ swift test --filter CompanionServerTests
        Executed 24 tests, with 0 failures (0 unexpected)
        error: missing localization key in ca.lproj
        ✓ Fixed localization parity check
        Do you want to proceed with git push? (y/n)
        """

        let timeline = CompanionServer.extractActivityTimeline(from: rawPane, maxEvents: 10)
        XCTAssertGreaterThan(timeline.groupedNoiseCount, 0)
        XCTAssertEqual(timeline.milestones.map(\.kind), [
            .progress,
            .edit,
            .command,
            .success,
            .error,
            .success,
            .prompt,
        ])
        XCTAssertEqual(timeline.milestones[0].groupedCount, 3)
        XCTAssertEqual(timeline.milestones[1].groupedCount, 2)
        XCTAssertEqual(timeline.milestones[3].title, "Executed 24 tests, with 0 failures (0 unexpected)")
        XCTAssertEqual(timeline.milestones[4].kind, .error)
        XCTAssertEqual(timeline.milestones[6].kind, .prompt)
    }

    func testBuildProviderDetailTruthfullyReportsCapabilities() {
        let sub = AgentSubagentSnapshot(
            workstreamID: UUID(),
            agentID: "sub-1",
            agentType: "Codebase Researcher",
            updatedAt: Date(),
            pid: Int32(getpid())
        )

        let claudeDetail = CompanionServer.buildProviderDetailDict(cli: .claude, subagents: [sub])
        XCTAssertEqual(claudeDetail["stateReporting"] as? String, "hooks")
        XCTAssertEqual(claudeDetail["subagentReporting"] as? String, "verified")
        XCTAssertEqual((claudeDetail["subagents"] as? [[String: Any]])?.count, 1)

        let codexDetail = CompanionServer.buildProviderDetailDict(cli: .codex, subagents: [sub])
        XCTAssertEqual(codexDetail["stateReporting"] as? String, "hooks")
        XCTAssertEqual(codexDetail["subagentReporting"] as? String, "unavailable")
        XCTAssertEqual((codexDetail["subagents"] as? [[String: Any]])?.count, 0)

        let opencodeDetail = CompanionServer.buildProviderDetailDict(cli: .opencode, subagents: [sub])
        XCTAssertEqual(opencodeDetail["stateReporting"] as? String, "unavailable")
        XCTAssertEqual(opencodeDetail["subagentReporting"] as? String, "unavailable")
        XCTAssertEqual((opencodeDetail["subagents"] as? [[String: Any]])?.count, 0)
    }

    func testBuildOutcomeDictCapsChangedFilesAndSummarizesPRChecks() throws {
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        let pr = GitHubPR(
            number: 297,
            title: "feat(companion): task-first inbox",
            state: "OPEN",
            branch: "dy/whole",
            url: "https://github.com/barnolacesc/dockyard/pull/297",
            checks: [
                GitHubCheck(name: "build-and-test", state: .passed, link: ""),
                GitHubCheck(name: "CodeQL", state: .passed, link: ""),
            ],
            isDraft: false,
            reviewDecision: "REVIEW_REQUIRED",
            mergeStateStatus: "CLEAN",
            mergeable: "MERGEABLE",
            fetchedAt: now.addingTimeInterval(-20)
        )

        let files = (1 ... 15).map { idx in
            UncommittedFileChange(path: "Sources/File\(idx).swift", status: idx == 15 ? .untracked : .modified)
        }
        let snapshot = CompanionServer.WorkstreamOutcomeSnapshot(
            branch: "dy/whole",
            baseBranch: "main",
            commitsAhead: 2,
            uncommittedCount: files.count,
            hasUnpushedCommits: true,
            recentCommits: [
                GitOperations.RecentCommit(shortHash: "4beea27", subject: "feat(companion): add task-first inbox", authoredAt: now),
            ],
            changedFiles: files,
            githubBranchURL: "https://github.com/barnolacesc/dockyard/tree/dy/whole",
            pr: pr,
            requiredChecks: nil,
            listeningPorts: [7890]
        )

        let dict = CompanionServer.buildOutcomeDict(from: snapshot, now: now)
        XCTAssertEqual(dict["commitsAhead"] as? Int, 2)
        XCTAssertEqual(dict["uncommittedCount"] as? Int, 15)
        XCTAssertEqual(dict["changedFilesTruncated"] as? Bool, true)
        XCTAssertEqual((dict["changedFiles"] as? [[String: Any]])?.count, 12)
        XCTAssertEqual((dict["recentCommits"] as? [[String: Any]])?.count, 1)
        XCTAssertEqual(dict["githubBranchUrl"] as? String, "https://github.com/barnolacesc/dockyard/tree/dy/whole")

        let prDict = try XCTUnwrap(dict["pr"] as? [String: Any])
        XCTAssertEqual(prDict["number"] as? Int, 297)
        XCTAssertEqual(prDict["checksSummary"] as? String, "passed")
        XCTAssertEqual(prDict["checksPassed"] as? Int, 2)
        XCTAssertEqual(prDict["checksTotal"] as? Int, 2)
        XCTAssertEqual(prDict["checksStale"] as? Bool, false)
    }

    func testRecentBranchCommitsReturnsCommitsAheadAndRejectsFlagInjection() throws {
        let (repoDir, _) = try createTestRepo()
        git(["checkout", "-b", "feat/outcome-test"], in: repoDir)
        git(["-c", "user.email=test@dockyard.app", "-c", "user.name=DockyardTest",
             "commit", "--allow-empty", "-m", "first feature commit"], in: repoDir)
        git(["-c", "user.email=test@dockyard.app", "-c", "user.name=DockyardTest",
             "commit", "--allow-empty", "-m", "second feature commit"], in: repoDir)

        let commits = GitOperations.recentBranchCommits(at: repoDir.path, baseBranch: "main", limit: 5)
        XCTAssertEqual(commits.count, 2)
        XCTAssertEqual(commits[0].subject, "second feature commit")
        XCTAssertEqual(commits[1].subject, "first feature commit")
        XCTAssertFalse(commits[0].shortHash.isEmpty)

        // Flag-like base branch rejected safely
        XCTAssertTrue(GitOperations.recentBranchCommits(at: repoDir.path, baseBranch: "--all", limit: 5).isEmpty)
    }

    func testPairingCodeStoreGeneratesFormatsAndRedeemsOnce() {
        let codes = LockedBox(["482917", "105392"])
        let store = CompanionServer.PairingCodeStore(
            ttl: 300,
            maxFailedAttempts: 5,
            lockoutDuration: 30,
            codeGenerator: { codes.popFirst() ?? "999999" }
        )

        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        let first = store.currentOrRefresh(now: t0)
        XCTAssertEqual(first.code, "482917")
        XCTAssertEqual(first.formattedCode, "482 917")

        // Rejects bad formats without consuming attempts
        let badFormat = store.redeem("48291", now: t0)
        XCTAssertEqual(badFormat.result, .invalidFormat)
        let alphaFormat = store.redeem("482abc", now: t0)
        XCTAssertEqual(alphaFormat.result, .invalidFormat)

        // Accepts spaced code and immediately rotates single-use code
        let matched = store.redeem("482 917", now: t0.addingTimeInterval(10))
        XCTAssertEqual(matched.result, .matched)
        XCTAssertEqual(matched.nextSnapshot?.code, "105392")

        // Replaying the redeemed code fails immediately
        let replay = store.redeem("482917", now: t0.addingTimeInterval(11))
        XCTAssertEqual(replay.result, .invalidOrExpired(remainingAttempts: 4))
    }

    func testPairingCodeStoreExpiresAndRateLimits() {
        let codes = LockedBox(["111222", "333444", "555666"])
        let store = CompanionServer.PairingCodeStore(
            ttl: 60,
            maxFailedAttempts: 3,
            lockoutDuration: 30,
            codeGenerator: { codes.popFirst() ?? "777888" }
        )

        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        _ = store.currentOrRefresh(now: t0)

        // Expired code fails until refreshed
        let expired = store.redeem("111222", now: t0.addingTimeInterval(61))
        XCTAssertEqual(expired.result, .invalidOrExpired(remainingAttempts: 3))

        let refreshed = store.currentOrRefresh(now: t0.addingTimeInterval(61))
        XCTAssertEqual(refreshed.code, "333444")

        // 3 wrong attempts trigger rate limit and rotate to a fresh code
        let t1 = t0.addingTimeInterval(65)
        XCTAssertEqual(store.redeem("000001", now: t1).result, .invalidOrExpired(remainingAttempts: 2))
        XCTAssertEqual(store.redeem("000002", now: t1).result, .invalidOrExpired(remainingAttempts: 1))
        let locked = store.redeem("000003", now: t1)
        XCTAssertEqual(locked.result, .rateLimited(retryAfterSeconds: 30))
        XCTAssertEqual(locked.nextSnapshot?.code, "555666")

        // Even the newly rotated code is blocked during lockout
        let duringLockout = store.redeem("555666", now: t1.addingTimeInterval(10))
        XCTAssertEqual(duringLockout.result, .rateLimited(retryAfterSeconds: 20))

        // After lockout expires, the rotated code succeeds
        let afterLockout = store.redeem("555 666", now: t1.addingTimeInterval(31))
        XCTAssertEqual(afterLockout.result, .matched)
    }

    func testHandlePairWithCodeHTTPResponses() async throws {
        let codes = LockedBox(["654321", "987654", "112233"])
        let store = CompanionServer.PairingCodeStore(
            ttl: 300,
            maxFailedAttempts: 2,
            lockoutDuration: 30,
            codeGenerator: { codes.popFirst() ?? "445566" }
        )
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        _ = store.currentOrRefresh(now: now)

        func makePairRequest(_ jsonBody: String) -> HTTPRequest {
            HTTPRequest(
                method: .POST,
                version: .http11,
                path: "/api/pair",
                query: [],
                headers: [.contentType: "application/json"],
                body: Data(jsonBody.utf8)
            )
        }

        // 1. Invalid format -> 400
        let badResp = await CompanionServer.handlePairWithCode(
            request: makePairRequest("{\"code\":\"123\"}"),
            store: store,
            tokenProvider: { "dy_testtoken1234567890abcdef12345678" },
            now: now,
            onRotated: { _ in }
        )
        XCTAssertEqual(badResp.statusCode, .badRequest)
        XCTAssertEqual(badResp.headers[.cacheControl], "no-store")

        // 2. Valid code -> 200 + token + Set-Cookie + rotated
        let rotatedBox = LockedBox<CompanionServer.PairingCodeSnapshot>([])
        let okResp = await CompanionServer.handlePairWithCode(
            request: makePairRequest("{\"code\":\"654 321\"}"),
            store: store,
            tokenProvider: { "dy_testtoken1234567890abcdef12345678" },
            now: now,
            onRotated: { rotatedBox.append($0) }
        )
        XCTAssertEqual(okResp.statusCode, .ok)
        XCTAssertEqual(okResp.headers[.cacheControl], "no-store")
        XCTAssertTrue(okResp.headers[.setCookie]?.contains("dockyard_token=dy_testtoken1234567890abcdef12345678") == true)
        let okBody = try await okResp.bodyData
        let okJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: okBody) as? [String: Any])
        XCTAssertEqual(okJSON["ok"] as? Bool, true)
        XCTAssertEqual(okJSON["token"] as? String, "dy_testtoken1234567890abcdef12345678")
        XCTAssertEqual(rotatedBox.popFirst()?.code, "987654")

        // 3. Wrong code -> 401, then second wrong code -> 429 with Retry-After
        let wrong1 = await CompanionServer.handlePairWithCode(
            request: makePairRequest("{\"code\":\"000000\"}"),
            store: store,
            tokenProvider: { "dy_testtoken1234567890abcdef12345678" },
            now: now,
            onRotated: { _ in }
        )
        XCTAssertEqual(wrong1.statusCode, .unauthorized)

        let wrong2 = await CompanionServer.handlePairWithCode(
            request: makePairRequest("{\"code\":\"000001\"}"),
            store: store,
            tokenProvider: { "dy_testtoken1234567890abcdef12345678" },
            now: now,
            onRotated: { _ in }
        )
        XCTAssertEqual(wrong2.statusCode, .tooManyRequests)
        XCTAssertEqual(wrong2.headers[HTTPHeader("Retry-After")], "30")
    }
}

private final class LockedBox<Element>: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [Element]

    init(_ values: [Element]) {
        self.values = values
    }

    func append(_ value: Element) {
        lock.lock()
        values.append(value)
        lock.unlock()
    }

    func popFirst() -> Element? {
        lock.lock()
        defer { lock.unlock() }
        guard !values.isEmpty else { return nil }
        return values.removeFirst()
    }
}
