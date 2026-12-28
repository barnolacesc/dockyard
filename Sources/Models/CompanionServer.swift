// ABOUTME: Embedded HTTP and WebSocket server for the Dockyard Mobile Companion PWA.
// ABOUTME: Exposes fleet status, live terminal mirror, and remote steering actions.

import Combine
import FlyingFox
import Foundation

final class CompanionServer: ObservableObject, @unchecked Sendable {
    static let shared = CompanionServer()

    static let defaultPort: Int = 7890
    static let tokenStorageKey = "dockyard.companionToken"
    static let portStorageKey = "dockyard.companionPort"
    static let enabledStorageKey = "dockyard.companionEnabled"
    static let customURLStorageKey = "dockyard.companionCustomURL"

    struct ConfigFile: Codable {
        var customURL: String?
        var port: Int?
        var token: String?
    }

    struct DeliveryRecord: Equatable {
        let deliveredAt: Date
    }

    enum DeliveryFailureReason: String {
        case workstreamNotFound = "workstream_not_found"
        case sessionOffline = "session_offline"
        case deliveryFailed = "delivery_failed"
        case emptyInput = "empty_input"
    }

    struct DeliveryOutcome: Equatable {
        let delivered: Bool
        let duplicate: Bool
        let deliveredAt: Date?
        let reason: DeliveryFailureReason?
        let errorMessage: String?
    }

    struct ActivityExcerpt: Equatable {
        let lines: [String]
        let summaryLine: String?
        let hasApprovalPrompt: Bool
    }

    enum ActivityMilestoneKind: String, Equatable {
        case prompt
        case error
        case success
        case edit
        case command
        case progress
    }

    struct ActivityMilestone: Equatable {
        let kind: ActivityMilestoneKind
        let title: String
        let detail: String?
        let groupedCount: Int
    }

    struct ActivityTimeline: Equatable {
        let milestones: [ActivityMilestone]
        let totalCleanLines: Int
        let groupedNoiseCount: Int
    }

    struct WorkstreamOutcomeSnapshot {
        let branch: String
        let baseBranch: String
        let commitsAhead: Int
        let uncommittedCount: Int
        let hasUnpushedCommits: Bool
        let recentCommits: [GitOperations.RecentCommit]
        let changedFiles: [UncommittedFileChange]
        let githubBranchURL: String?
        let pr: GitHubPR?
        let requiredChecks: [GitHubCheck]?
        let listeningPorts: [Int]
    }

    final class DeliveryLedger: @unchecked Sendable {
        static let maxEntries = 256
        static let ttl: TimeInterval = 600

        private let lock = NSLock()
        private var records: [String: DeliveryRecord] = [:]

        static func normalizeClientMessageID(_ raw: String?) -> String? {
            guard let raw else { return nil }
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed.utf8.count <= 128 else { return nil }
            guard trimmed.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) else {
                return nil
            }
            return trimmed
        }

        private static func key(workstreamID: UUID, clientMessageID: String) -> String {
            "\(workstreamID.uuidString.lowercased()):\(clientMessageID)"
        }

        func lookup(workstreamID: UUID, clientMessageID: String, now: Date = Date()) -> DeliveryRecord? {
            let entryKey = Self.key(workstreamID: workstreamID, clientMessageID: clientMessageID)
            lock.lock()
            defer { lock.unlock() }
            guard let record = records[entryKey] else { return nil }
            if now.timeIntervalSince(record.deliveredAt) > Self.ttl {
                records.removeValue(forKey: entryKey)
                return nil
            }
            return record
        }

        func record(workstreamID: UUID, clientMessageID: String, deliveredAt: Date = Date()) {
            let entryKey = Self.key(workstreamID: workstreamID, clientMessageID: clientMessageID)
            lock.lock()
            defer { lock.unlock() }
            records[entryKey] = DeliveryRecord(deliveredAt: deliveredAt)
            if records.count > Self.maxEntries {
                let cutoff = deliveredAt.addingTimeInterval(-Self.ttl)
                records = records.filter { $0.value.deliveredAt >= cutoff }
            }
            if records.count > Self.maxEntries {
                let sortedKeys = records.sorted { $0.value.deliveredAt < $1.value.deliveredAt }.map(\.key)
                let excess = records.count - Self.maxEntries
                for key in sortedKeys.prefix(excess) {
                    records.removeValue(forKey: key)
                }
            }
        }

        func reset() {
            lock.lock()
            records.removeAll()
            lock.unlock()
        }
    }

    struct PairingCodeSnapshot: Equatable {
        let code: String
        let expiresAt: Date
        let lockedUntil: Date?

        var formattedCode: String {
            guard code.count == PairingCodeStore.codeLength else { return code }
            let split = code.index(code.startIndex, offsetBy: 3)
            return "\(code[..<split]) \(code[split...])"
        }
    }

    enum PairingRedeemResult: Equatable {
        case matched
        case invalidFormat
        case invalidOrExpired(remainingAttempts: Int)
        case rateLimited(retryAfterSeconds: Int)
    }

    final class PairingCodeStore: @unchecked Sendable {
        static let codeLength = 6
        static let defaultTTL: TimeInterval = 300
        static let maxFailedAttempts = 5
        static let lockoutDuration: TimeInterval = 30

        private let lock = NSLock()
        private let ttl: TimeInterval
        private let maxFailedAttempts: Int
        private let lockoutDuration: TimeInterval
        private let codeGenerator: @Sendable () -> String

        private var activeCode: String?
        private var expiresAt: Date?
        private var failedAttempts: Int = 0
        private var lockedUntil: Date?

        init(
            ttl: TimeInterval = defaultTTL,
            maxFailedAttempts: Int = maxFailedAttempts,
            lockoutDuration: TimeInterval = lockoutDuration,
            codeGenerator: @escaping @Sendable () -> String = PairingCodeStore.generateSixDigitCode
        ) {
            self.ttl = ttl
            self.maxFailedAttempts = maxFailedAttempts
            self.lockoutDuration = lockoutDuration
            self.codeGenerator = codeGenerator
        }

        static func generateSixDigitCode() -> String {
            String(format: "%06d", Int.random(in: 0 ..< 1_000_000))
        }

        static func normalizeCode(_ raw: String?) -> String? {
            guard let raw else { return nil }
            let stripped = raw.unicodeScalars.filter { scalar in
                !CharacterSet.whitespacesAndNewlines.contains(scalar) && scalar != "-"
            }
            let normalized = String(String.UnicodeScalarView(stripped))
            guard normalized.count == codeLength,
                  normalized.unicodeScalars.allSatisfy({ $0.value >= 48 && $0.value <= 57 })
            else {
                return nil
            }
            return normalized
        }

        private static func constantTimeEquals(_ lhs: String, _ rhs: String) -> Bool {
            let a = Array(lhs.utf8)
            let b = Array(rhs.utf8)
            guard a.count == b.count else { return false }
            var diff: UInt8 = 0
            for idx in 0 ..< a.count {
                diff |= a[idx] ^ b[idx]
            }
            return diff == 0
        }

        @discardableResult
        func currentOrRefresh(now: Date = Date()) -> PairingCodeSnapshot {
            lock.lock()
            defer { lock.unlock() }
            if let lockedUntil, now >= lockedUntil {
                self.lockedUntil = nil
                failedAttempts = 0
            }
            if let code = activeCode, let expiresAt, now < expiresAt {
                return PairingCodeSnapshot(code: code, expiresAt: expiresAt, lockedUntil: lockedUntil)
            }
            return issueLocked(now: now)
        }

        @discardableResult
        func rotate(now: Date = Date()) -> PairingCodeSnapshot {
            lock.lock()
            defer { lock.unlock() }
            failedAttempts = 0
            lockedUntil = nil
            return issueLocked(now: now)
        }

        func clear() {
            lock.lock()
            activeCode = nil
            expiresAt = nil
            failedAttempts = 0
            lockedUntil = nil
            lock.unlock()
        }

        func redeem(_ rawCode: String?, now: Date = Date()) -> (result: PairingRedeemResult, nextSnapshot: PairingCodeSnapshot?) {
            guard let candidate = Self.normalizeCode(rawCode) else {
                return (.invalidFormat, nil)
            }

            lock.lock()
            defer { lock.unlock() }

            if let lockedUntil {
                if now < lockedUntil {
                    let retryAfter = max(1, Int(ceil(lockedUntil.timeIntervalSince(now))))
                    return (.rateLimited(retryAfterSeconds: retryAfter), nil)
                }
                self.lockedUntil = nil
                failedAttempts = 0
            }

            guard let expected = activeCode, let expiresAt, now < expiresAt else {
                return (.invalidOrExpired(remainingAttempts: max(0, maxFailedAttempts - failedAttempts)), nil)
            }

            if Self.constantTimeEquals(candidate, expected) {
                failedAttempts = 0
                lockedUntil = nil
                let next = issueLocked(now: now)
                return (.matched, next)
            }

            failedAttempts += 1
            if failedAttempts >= maxFailedAttempts {
                let until = now.addingTimeInterval(lockoutDuration)
                lockedUntil = until
                let next = issueLocked(now: now)
                let retryAfter = max(1, Int(ceil(lockoutDuration)))
                return (.rateLimited(retryAfterSeconds: retryAfter), next)
            }

            return (.invalidOrExpired(remainingAttempts: maxFailedAttempts - failedAttempts), nil)
        }

        private func issueLocked(now: Date) -> PairingCodeSnapshot {
            var next = codeGenerator()
            if let prev = activeCode, next == prev {
                next = codeGenerator()
            }
            let exp = now.addingTimeInterval(ttl)
            activeCode = next
            expiresAt = exp
            return PairingCodeSnapshot(code: next, expiresAt: exp, lockedUntil: lockedUntil)
        }
    }

    static let sharedDeliveryLedger = DeliveryLedger()
    static let sharedPairingCodes = PairingCodeStore()

    @Published private(set) var isRunning: Bool = false
    @Published private(set) var connectedClientsCount: Int = 0
    @Published private(set) var localIP: String?
    @Published private(set) var tailscaleIP: String?
    @Published private(set) var currentPort: Int = defaultPort
    @Published private(set) var pairingCode: String = ""
    @Published private(set) var pairingCodeExpiresAt: Date?

    private var server: HTTPServer?
    private var serverTask: Task<Void, Never>?
    private var netService: NetService?
    private var cancellables = Set<AnyCancellable>()
    @MainActor private weak var attachedAppEnvironment: AppEnvironment?

    static let browserPreview = CompanionBrowserPreview(source: browserSource)

    @MainActor
    static func browserSource(_ id: UUID) throws -> AgentBrowserSource {
        try BrowserBridge.agentBrowserSource(for: id, executable: shared.attachedAppEnvironment?.toolStatus.terminalBrowser.path)
    }

    @MainActor
    func attachAppEnvironment(_ environment: AppEnvironment) {
        attachedAppEnvironment = environment
    }

    private static let clientsLock = NSLock()
    private nonisolated(unsafe) static var clientContinuations: [UUID: AsyncStream<WSMessage>.Continuation] = [:]

    init() {
        let fileConfig = Self.loadConfigFile()
        var port = UserDefaults.standard.integer(forKey: Self.portStorageKey)
        if port <= 0 {
            if let filePort = fileConfig?.port, filePort > 0, filePort <= 65535 {
                port = filePort
            } else {
                port = Self.defaultPort
            }
        }
        currentPort = port
        CompanionWebPushStore.updatePairingToken(lastObservedToken)
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                setupStateObservation()
            }
        } else {
            Task { @MainActor in
                self.setupStateObservation()
            }
        }
        if UserDefaults.standard.bool(forKey: Self.enabledStorageKey) {
            start()
        }
    }

    deinit {
        stop()
    }

    // MARK: - Token & URLs

    private var lastObservedToken: String = currentToken()

    var token: String {
        Self.currentToken()
    }

    var configFileToken: String? {
        Self.loadConfigFile()?.token?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func currentToken() -> String {
        if let env = ProcessInfo.processInfo.environment["DOCKYARD_COMPANION_TOKEN"]?.trimmingCharacters(in: .whitespacesAndNewlines), !env.isEmpty {
            return env
        }
        if let fileToken = loadConfigFile()?.token?.trimmingCharacters(in: .whitespacesAndNewlines), !fileToken.isEmpty {
            return fileToken
        }
        if let existing = UserDefaults.standard.string(forKey: tokenStorageKey)?.trimmingCharacters(in: .whitespacesAndNewlines), !existing.isEmpty {
            return existing
        }
        let newToken = generateToken()
        UserDefaults.standard.set(newToken, forKey: tokenStorageKey)
        return newToken
    }

    func setCustomToken(_ token: String) {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            rotateToken()
        } else {
            UserDefaults.standard.set(trimmed, forKey: Self.tokenStorageKey)
            Self.disconnectAllClients()
            let nextPairing = isRunning ? Self.sharedPairingCodes.rotate() : nil
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.connectedClientsCount = 0
                if let nextPairing {
                    self.pairingCode = nextPairing.code
                    self.pairingCodeExpiresAt = nextPairing.expiresAt
                }
                self.objectWillChange.send()
            }
        }
    }

    func rotateToken() {
        let newToken = Self.generateToken()
        UserDefaults.standard.set(newToken, forKey: Self.tokenStorageKey)
        Self.disconnectAllClients()
        let nextPairing = isRunning ? Self.sharedPairingCodes.rotate() : nil
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.connectedClientsCount = 0
            if let nextPairing {
                self.pairingCode = nextPairing.code
                self.pairingCodeExpiresAt = nextPairing.expiresAt
            }
            self.objectWillChange.send()
        }
    }

    var formattedPairingCode: String {
        guard pairingCode.count == PairingCodeStore.codeLength else { return pairingCode }
        let split = pairingCode.index(pairingCode.startIndex, offsetBy: 3)
        return "\(pairingCode[..<split]) \(pairingCode[split...])"
    }

    @discardableResult
    func ensureActivePairingCode(now: Date = Date()) -> PairingCodeSnapshot {
        let snapshot = Self.sharedPairingCodes.currentOrRefresh(now: now)
        publishPairingSnapshot(snapshot)
        return snapshot
    }

    @discardableResult
    func rotatePairingCode(now: Date = Date()) -> PairingCodeSnapshot {
        let snapshot = Self.sharedPairingCodes.rotate(now: now)
        publishPairingSnapshot(snapshot)
        return snapshot
    }

    private func publishPairingSnapshot(_ snapshot: PairingCodeSnapshot) {
        let apply = { [weak self] in
            guard let self else { return }
            self.pairingCode = snapshot.code
            self.pairingCodeExpiresAt = snapshot.expiresAt
        }
        if Thread.isMainThread {
            apply()
        } else {
            DispatchQueue.main.async(execute: apply)
        }
    }

    private static func generateToken() -> String {
        "dy_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    }

    static func loadConfigFile() -> ConfigFile? {
        let primaryURL = AppConstants.configDirectory.appendingPathComponent("companion.json")
        let fallbackURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".dockyard")
            .appendingPathComponent("companion.json")

        let targetURL: URL
        if FileManager.default.fileExists(atPath: primaryURL.path) {
            targetURL = primaryURL
        } else if FileManager.default.fileExists(atPath: fallbackURL.path) {
            targetURL = fallbackURL
        } else {
            return nil
        }

        guard let data = try? Data(contentsOf: targetURL) else { return nil }
        return try? JSONDecoder().decode(ConfigFile.self, from: data)
    }

    var configFileCustomURL: String? {
        Self.loadConfigFile()?.customURL?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var customBaseURLString: String? {
        if let env = ProcessInfo.processInfo.environment["DOCKYARD_COMPANION_URL"]?.trimmingCharacters(in: .whitespacesAndNewlines), !env.isEmpty {
            return env
        }
        if let stored = UserDefaults.standard.string(forKey: Self.customURLStorageKey)?.trimmingCharacters(in: .whitespacesAndNewlines), !stored.isEmpty {
            return stored
        }
        if let fileConfig = configFileCustomURL, !fileConfig.isEmpty {
            return fileConfig
        }
        return nil
    }

    static func formatPairingURL(base: String, token: String) -> URL? {
        var trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if !trimmed.lowercased().hasPrefix("http://"), !trimmed.lowercased().hasPrefix("https://") {
            trimmed = "https://" + trimmed
        }

        guard var components = URLComponents(string: trimmed) else { return nil }

        if components.path.isEmpty {
            components.path = "/"
        }

        var queryItems = components.queryItems?.filter { $0.name != "token" } ?? []
        queryItems.append(URLQueryItem(name: "token", value: token))
        components.queryItems = queryItems

        return components.url
    }

    var customURL: URL? {
        guard let base = customBaseURLString else { return nil }
        return Self.formatPairingURL(base: base, token: token)
    }

    var localURL: URL? {
        guard let ip = localIP ?? Self.resolveLocalIP() else { return nil }
        return URL(string: "http://\(ip):\(currentPort)/?token=\(token)")
    }

    var tailscaleURL: URL? {
        guard let ip = tailscaleIP ?? Self.resolveTailscaleIP() else { return nil }
        return URL(string: "http://\(ip):\(currentPort)/?token=\(token)")
    }

    var bestPairingURL: URL? {
        customURL ?? tailscaleURL ?? localURL
    }

    // MARK: - Lifecycle

    func start(port: Int? = nil) {
        guard !isRunning else { return }

        let targetPort = port ?? currentPort
        currentPort = targetPort
        UserDefaults.standard.set(targetPort, forKey: Self.portStorageKey)
        UserDefaults.standard.set(true, forKey: Self.enabledStorageKey)
        UserDefaults.standard.set(true, forKey: "dockyard.tmuxMode")

        localIP = Self.resolveLocalIP()
        tailscaleIP = Self.resolveTailscaleIP()

        let server = HTTPServer(port: UInt16(targetPort))
        self.server = server

        serverTask = Task { [server] in
            do {
                try await Self.runConfiguredServer(server)
            } catch {
                if !(error is CancellationError) {
                    NSLog("[Dockyard] Companion server error: \(error.localizedDescription)")
                }
            }
            DispatchQueue.main.async {
                // A stopped listener may finish after a replacement has started.
                guard CompanionServer.shared.server === server else { return }
                Self.revokeBrowserControl()
                CompanionServer.shared.isRunning = false
            }
        }

        publishBonjour(port: targetPort)
        rotatePairingCode()
        isRunning = true

        Task { @MainActor in
            AgyUsageStore.shared.refresh()
            CodexUsageStore.shared.refresh()
            ClaudeUsageStore.shared.refresh()
        }
    }

    func stop() {
        UserDefaults.standard.set(false, forKey: Self.enabledStorageKey)
        stopBonjour()
        Self.disconnectAllClients()
        Self.sharedPairingCodes.clear()

        if let server {
            Task {
                await server.stop()
            }
            self.server = nil
        }

        serverTask?.cancel()
        serverTask = nil
        isRunning = false
        connectedClientsCount = 0
        pairingCode = ""
        pairingCodeExpiresAt = nil
    }

    // MARK: - Route Configuration

    /// A reconnect can be the first request. Listening before the last route
    /// is installed makes a valid request look like an unknown endpoint.
    static func runConfiguredServer(_ server: HTTPServer) async throws {
        func configureRoutes() async {
            // Static PWA Files
            await server.appendRoute("GET /") { request in
                handleIndexHTML(request)
            }
            await server.appendRoute("GET /index.html") { request in
                handleIndexHTML(request)
            }
            await server.appendRoute("GET /manifest.json") { _ in
                serveStaticFile(named: "manifest", extension: "json", contentType: "application/manifest+json")
            }
            await server.appendRoute("GET /app.js") { _ in
                serveStaticFile(named: "app", extension: "js", contentType: "application/javascript; charset=utf-8")
            }
            await server.appendRoute("GET /continuity.js") { _ in
                serveStaticFile(named: "continuity", extension: "js", contentType: "application/javascript; charset=utf-8")
            }
            await server.appendRoute("GET /app.css") { _ in
                serveStaticFile(named: "app", extension: "css", contentType: "text/css; charset=utf-8")
            }
            await server.appendRoute("GET /browser-preview.js") { _ in
                serveStaticFile(named: "browser-preview", extension: "js", contentType: "application/javascript; charset=utf-8")
            }
            await server.appendRoute("GET /browser-preview.css") { _ in
                serveStaticFile(named: "browser-preview", extension: "css", contentType: "text/css; charset=utf-8")
            }
            await server.appendRoute("GET /browser-control.js") { _ in
                serveStaticFile(named: "browser-control", extension: "js", contentType: "application/javascript; charset=utf-8")
            }
            await server.appendRoute("GET /browser-control.css") { _ in
                serveStaticFile(named: "browser-control", extension: "css", contentType: "text/css; charset=utf-8")
            }
            await server.appendRoute("GET /icon-512.png") { _ in
                serveStaticFile(named: "icon-512", extension: "png", contentType: "image/png")
            }
            await server.appendRoute("GET /icon-192.png") { _ in
                serveStaticFile(named: "icon-192", extension: "png", contentType: "image/png")
            }
            await server.appendRoute("GET /apple-touch-icon.png") { _ in
                serveStaticFile(named: "icon-512", extension: "png", contentType: "image/png")
            }
            await server.appendRoute("GET /sw.js") { _ in
                guard let data = loadStaticFileData(named: "sw", extension: "js") else {
                    return HTTPResponse(statusCode: .notFound)
                }
                return HTTPResponse(
                    statusCode: .ok,
                    headers: [
                        .contentType: "application/javascript; charset=utf-8",
                        .cacheControl: "no-cache",
                        HTTPHeader("Service-Worker-Allowed"): "/",
                    ],
                    body: data
                )
            }

            // REST API
            await server.appendRoute("POST /api/pair") { request in
                await handlePairWithCode(request: request)
            }

            await server.appendRoute("GET /api/agents") { request in
                guard isAuthorized(request) else { return HTTPResponse(statusCode: .unauthorized) }
                let tools = await MainActor.run { Self.shared.attachedAppEnvironment?.toolStatus ?? ToolStatus() }
                let options = CompanionAgentOptions(
                    tools: tools, preferredAgent: UserDefaults.standard.string(forKey: "dockyard.codingCLI") ?? ""
                )
                let data = try JSONEncoder().encode(options)
                return HTTPResponse(
                    statusCode: .ok, headers: [.contentType: "application/json; charset=utf-8", .cacheControl: "no-store"], body: data
                )
            }

            await server.appendRoute("GET /api/status") { request in
                guard isAuthorized(request) else {
                    return HTTPResponse(statusCode: .unauthorized, headers: [.contentType: "application/json"], body: Data("{\"error\":\"unauthorized\"}".utf8))
                }
                let data = await MainActor.run { buildStatusJSON() }
                return HTTPResponse(statusCode: .ok, headers: [.contentType: "application/json; charset=utf-8", .cacheControl: "no-store"], body: data)
            }

            await server.appendRoute("POST /api/usage/refresh") { request in
                guard isAuthorized(request) else {
                    return HTTPResponse(statusCode: .unauthorized, headers: [.contentType: "application/json"], body: Data("{\"error\":\"unauthorized\"}".utf8))
                }
                await MainActor.run {
                    AgyUsageStore.shared.refresh(force: true)
                    CodexUsageStore.shared.refresh(force: true)
                    ClaudeUsageStore.shared.refresh(force: true)
                }
                return HTTPResponse(statusCode: .ok, headers: [.contentType: "application/json; charset=utf-8"], body: Data("{\"ok\":true}".utf8))
            }

            await server.appendRoute("GET /api/workstreams/:id/terminal") { request in
                guard isAuthorized(request) else {
                    return HTTPResponse(statusCode: .unauthorized)
                }
                guard let idStr = request.routeParameters["id"], let id = UUID(uuidString: idStr) else {
                    return HTTPResponse(statusCode: .badRequest)
                }
                let lines = Int(request.query["lines"] ?? "") ?? 150
                let joinWrappedLines = request.query["join"] == "1"
                // A cleared pane is still connected. Only a failed capture needs a fallback.
                let captured = captureWorkstreamTerminal(workstreamID: id, lines: lines, joinWrappedLines: joinWrappedLines)
                let text = captured ?? terminalUnavailableMessage(
                    tmuxInstalled: (CommandLineTools.path(for: "tmux") ?? defaultTmuxPath()) != nil,
                    tmuxEnabled: UserDefaults.standard.bool(forKey: "dockyard.tmuxMode")
                )
                return HTTPResponse(statusCode: .ok, headers: [.contentType: "text/plain; charset=utf-8"], body: Data(text.utf8))
            }

            await server.appendRoute("GET /api/workstreams/:id/activity") { request in
                await handleWorkstreamActivity(request: request)
            }

            await server.appendRoute("PUT /api/workstreams/:id/inbox") { request in
                await handleWorkstreamInbox(request: request)
            }

            await server.appendRoute("GET /api/workstreams/:id/browser-preview") { request in
                await handleBrowserPreview(request: request, control: BrowserBridge.browserControl)
            }

            await server.appendRoute("POST /api/workstreams/:id/browser-control") { request in
                await handleBrowserControl(
                    request: request, control: BrowserBridge.browserControl, customBaseURL: shared.customBaseURLString
                )
            }

            await server.appendRoute("POST /api/workstreams/:id/input") { request in
                await handleWorkstreamInput(request: request)
            }

            await server.appendRoute("POST /api/workstreams/:id/approve") { request in
                await handleWorkstreamQuickAction(request: request, action: .approve)
            }

            await server.appendRoute("POST /api/workstreams/:id/deny") { request in
                await handleWorkstreamQuickAction(request: request, action: .deny)
            }

            await server.appendRoute("POST /api/workstreams/:id/interrupt") { request in
                await handleWorkstreamQuickAction(request: request, action: .interrupt)
            }

            await server.appendRoute("POST /api/workstreams/:id/image") { request in
                await handleUploadImage(request: request)
            }

            await server.appendRoute("POST /api/projects/:id/workstreams") { request in
                guard isAuthorized(request) else {
                    return HTTPResponse(statusCode: .unauthorized, headers: [.contentType: "application/json"], body: Data("{\"error\":\"unauthorized\"}".utf8))
                }
                guard let idStr = request.routeParameters["id"], let projectID = UUID(uuidString: idStr) else {
                    return HTTPResponse(statusCode: .badRequest, headers: [.contentType: "application/json"], body: Data("{\"error\":\"invalid project ID\"}".utf8))
                }
                var projects = ProjectStore.load()
                guard let projectIndex = projects.firstIndex(where: { $0.id == projectID }) else {
                    return HTTPResponse(statusCode: .notFound, headers: [.contentType: "application/json"], body: Data("{\"error\":\"project not found\"}".utf8))
                }
                let project = projects[projectIndex]

                struct CreateWorkstreamPayload: Codable {
                    let name: String?
                    let baseBranch: String?
                    let codingCLI: String?
                    let model: String?
                    let bypassPermissions: Bool?
                }
                // Validate before creating a worktree. A model always belongs to an explicit agent.
                guard let body = try? await request.bodyData,
                      let payload = try? JSONDecoder().decode(CreateWorkstreamPayload.self, from: body.isEmpty ? Data("{}".utf8) : body),
                      payload.codingCLI.map({ CodingCLI(rawValue: $0) != nil || $0 == "gemini" }) ?? true,
                      payload.model.map({ payload.codingCLI != nil && CodingCLI.isValidModelID($0) }) ?? true
                else {
                    let message = NSLocalizedString("Choose a valid Coding Agent and model.", comment: "")
                    return HTTPResponse(
                        statusCode: .badRequest, headers: [.contentType: "application/json; charset=utf-8"],
                        body: try JSONEncoder().encode(["error": message])
                    )
                }

                let existingNames = Set(project.workstreams.map(\.name))
                let workstreamName: String
                if let requested = payload.name?.trimmingCharacters(in: .whitespacesAndNewlines), !requested.isEmpty {
                    workstreamName = requested
                } else {
                    workstreamName = NameGenerator.generate(avoiding: existingNames)
                }

                let branchPrefix = UserDefaults.standard.string(forKey: "dockyard.branchPrefix") ?? "dy"
                let symlinkEnv = (UserDefaults.standard.object(forKey: "dockyard.symlinkEnv") as? Bool) ?? true

                let worktreePath = await Task.detached(priority: .userInitiated) {
                    GitOperations.createWorktree(
                        projectPath: project.directory,
                        projectName: project.name,
                        workstreamName: workstreamName,
                        branchPrefix: branchPrefix,
                        symlinkEnv: symlinkEnv,
                        baseBranch: payload.baseBranch
                    )
                }.value

                guard let worktreePath else {
                    return HTTPResponse(statusCode: .internalServerError, headers: [.contentType: "application/json"], body: Data("{\"error\":\"failed to create worktree\"}".utf8))
                }

                let defaultBypass = UserDefaults.standard.bool(forKey: "dockyard.bypassPermissions") || UserDefaults.standard.bool(forKey: "dockyard.defaultBypassPermissions")
                let defaultCLIRaw = UserDefaults.standard.string(forKey: "dockyard.codingCLI")
                let effectiveBypass = payload.bypassPermissions ?? defaultBypass
                let effectiveCLI = payload.codingCLI ?? ((defaultCLIRaw?.isEmpty == false) ? defaultCLIRaw : nil)

                let newWorkstream = Workstream(
                    name: workstreamName,
                    worktreePath: worktreePath,
                    bypassPermissions: effectiveBypass,
                    codingCLI: effectiveCLI,
                    agentModel: payload.model
                )
                projects[projectIndex].workstreams.append(newWorkstream)
                ProjectStore.save(projects)

                CompanionServer.shared.broadcastCurrentSnapshot()

                DispatchQueue.main.async {
                    NotificationCenter.default.post(
                        name: .workstreamCreated,
                        object: nil,
                        userInfo: ["projectID": projectID, "workstream": newWorkstream]
                    )
                    NotificationCenter.default.post(
                        name: .workstreamWorktreeReady,
                        object: nil,
                        userInfo: ["workstreamID": newWorkstream.id, "worktreePath": worktreePath]
                    )
                }

                let branch = GitOperations.currentBranch(at: worktreePath) ?? (branchPrefix.isEmpty ? workstreamName : "\(branchPrefix)/\(workstreamName)")

                struct ResponsePayload: Codable {
                    struct WSInfo: Codable {
                        let id: String
                        let name: String
                        let branch: String
                        let codingCLI: String?
                        let model: String?
                    }

                    let ok: Bool
                    let workstream: WSInfo
                }

                let responseObj = ResponsePayload(
                    ok: true,
                    workstream: .init(
                        id: newWorkstream.id.uuidString.lowercased(),
                        name: workstreamName,
                        branch: branch,
                        codingCLI: effectiveCLI,
                        model: payload.model
                    )
                )

                let responseData = (try? JSONEncoder().encode(responseObj)) ?? Data("{\"ok\":true}".utf8)
                return HTTPResponse(statusCode: .ok, headers: [.contentType: "application/json; charset=utf-8"], body: responseData)
            }

            await server.appendRoute("POST /api/workstreams/:id/close") { request in
                guard isAuthorized(request) else {
                    return HTTPResponse(statusCode: .unauthorized, headers: [.contentType: "application/json"], body: Data("{\"error\":\"unauthorized\"}".utf8))
                }
                guard let idStr = request.routeParameters["id"], let wsID = UUID(uuidString: idStr) else {
                    return HTTPResponse(statusCode: .badRequest, headers: [.contentType: "application/json"], body: Data("{\"error\":\"invalid workstream ID\"}".utf8))
                }
                let removed = await MainActor.run {
                    let tmuxPath = CommandLineTools.path(for: "tmux") ?? defaultTmuxPath()
                    return LiveDockyardRuntimeBridge.shared.removeWorkstream(wsID, tmuxPath: tmuxPath)
                }
                guard removed else {
                    return HTTPResponse(statusCode: .notFound, headers: [.contentType: "application/json"], body: Data("{\"error\":\"workstream not found\"}".utf8))
                }

                return HTTPResponse(statusCode: .ok, headers: [.contentType: "application/json; charset=utf-8"], body: Data("{\"ok\":true}".utf8))
            }

            await server.appendRoute("GET /api/quick-prompts") { request in
                guard isAuthorized(request) else {
                    return HTTPResponse(statusCode: .unauthorized, headers: [.contentType: "application/json"], body: Data("{\"error\":\"unauthorized\"}".utf8))
                }
                let payload: [String: Any] = ["prompts": CompanionQuickPromptStore.serializedList()]
                let data = (try? JSONSerialization.data(withJSONObject: payload)) ?? Data("{\"prompts\":[]}".utf8)
                return HTTPResponse(statusCode: .ok, headers: [.contentType: "application/json; charset=utf-8"], body: data)
            }

            await server.appendRoute("PUT /api/quick-prompts") { request in
                await handleSaveQuickPrompts(request: request)
            }

            await server.appendRoute("POST /api/quick-prompts/reset") { request in
                guard isAuthorized(request) else {
                    return HTTPResponse(statusCode: .unauthorized, headers: [.contentType: "application/json"], body: Data("{\"error\":\"unauthorized\"}".utf8))
                }
                let restored = CompanionQuickPromptStore.resetToDefaults()
                CompanionServer.shared.broadcastCurrentSnapshot()
                let payload: [String: Any] = [
                    "ok": true,
                    "prompts": restored.map { $0.toDictionary() },
                ]
                let data = (try? JSONSerialization.data(withJSONObject: payload)) ?? Data("{\"ok\":true,\"prompts\":[]}".utf8)
                return HTTPResponse(statusCode: .ok, headers: [.contentType: "application/json; charset=utf-8"], body: data)
            }

            // Web Push Notifications API
            await server.appendRoute("GET /api/push/config") { request in
                handlePushConfig(request: request)
            }
            await server.appendRoute("POST /api/push/subscribe") { request in
                await handlePushSubscribe(request: request)
            }
            await server.appendRoute("POST /api/push/unsubscribe") { request in
                await handlePushUnsubscribe(request: request)
            }
            await server.appendRoute("POST /api/push/test") { request in
                await handlePushTest(request: request)
            }

            // WebSocket
            let wsHTTPHandler = WebSocketHTTPHandler(handler: MessageFrameWSHandler(handler: CompanionWSMessageHandler()))
            await server.appendRoute("GET /ws") { request in
                guard isAuthorized(request) else {
                    return HTTPResponse(statusCode: .unauthorized)
                }
                return try await wsHTTPHandler.handleRequest(request)
            }
        }

        try Task.checkCancellation()
        await configureRoutes()
        try Task.checkCancellation()
        try await server.run()
    }

    // MARK: - Handlers

    @MainActor
    static func handleWorkstreamInbox(
        request: HTTPRequest,
        notifier: AgentAttentionNotifier = .shared,
        tokenProvider: () -> String = currentToken
    ) async -> HTTPResponse {
        let headers: HTTPHeaders = [.contentType: "application/json; charset=utf-8", .cacheControl: "no-store"]
        guard isAuthorized(request, token: tokenProvider()) else {
            return HTTPResponse(statusCode: .unauthorized, headers: headers)
        }
        guard let id = extractWorkstreamID(from: request, suffix: "inbox"),
              let body = try? await request.bodyData, body.count <= 512,
              let change = try? JSONDecoder().decode(CompanionInboxChange.self, from: body)
        else { return HTTPResponse(statusCode: .badRequest, headers: headers) }

        // The pairing token or the live turn may have changed while reading the body.
        guard isAuthorized(request, token: tokenProvider()) else {
            return HTTPResponse(statusCode: .unauthorized, headers: headers)
        }
        guard let item = notifier.updateInbox(change, for: id) else {
            return HTTPResponse(statusCode: .notFound, headers: headers)
        }
        let data = try? JSONSerialization.data(withJSONObject: item.dictionary)
        if case let .unread(_, turn) = change, item.turn != turn {
            return HTTPResponse(statusCode: .conflict, headers: headers, body: data ?? Data())
        }
        return HTTPResponse(statusCode: .ok, headers: headers, body: data ?? Data())
    }

    static func handleSaveQuickPrompts(request: HTTPRequest, defaults: UserDefaults = .standard) async -> HTTPResponse {
        guard isAuthorized(request) else {
            return HTTPResponse(
                statusCode: .unauthorized,
                headers: [.contentType: "application/json"],
                body: Data("{\"error\":\"unauthorized\"}".utf8)
            )
        }

        struct IncomingPrompt: Codable {
            let id: String?
            let title: String
            let prompt: String
            let icon: String?
        }

        struct IncomingPayload: Codable {
            let prompts: [IncomingPrompt]
        }

        guard let body = try? await request.bodyData,
              let decoded = try? JSONDecoder().decode(IncomingPayload.self, from: body)
        else {
            return HTTPResponse(
                statusCode: .badRequest,
                headers: [.contentType: "application/json"],
                body: Data("{\"error\":\"invalid quick prompts payload\"}".utf8)
            )
        }

        let mapped = decoded.prompts.map { item in
            CompanionQuickPrompt(
                id: item.id.flatMap(UUID.init(uuidString:)) ?? UUID(),
                title: item.title,
                prompt: item.prompt,
                icon: item.icon ?? CompanionQuickPromptIcon.message.rawValue
            )
        }
        let saved = CompanionQuickPromptStore.save(mapped, defaults: defaults)
        CompanionServer.shared.broadcastCurrentSnapshot()

        let responsePayload: [String: Any] = [
            "ok": true,
            "prompts": saved.map { $0.toDictionary() },
        ]
        let data = (try? JSONSerialization.data(withJSONObject: responsePayload)) ?? Data("{\"ok\":true,\"prompts\":[]}".utf8)
        return HTTPResponse(
            statusCode: .ok,
            headers: [.contentType: "application/json; charset=utf-8"],
            body: data
        )
    }

    static func handlePushConfig(request: HTTPRequest, defaults: UserDefaults = .standard) -> HTTPResponse {
        guard isAuthorized(request) else {
            return HTTPResponse(
                statusCode: .unauthorized,
                headers: [.contentType: "application/json"],
                body: Data("{\"error\":\"unauthorized\"}".utf8)
            )
        }
        let subs = CompanionWebPushStore.subscriptions(defaults: defaults)
        // Keep the push capability out of reverse proxy URL logs. Older clients
        // can still check a specific endpoint through the query parameter.
        let endpoint = request.headers[HTTPHeader("X-Dockyard-Push-Endpoint")] ?? request.query["endpoint"]
        let payload: [String: Any] = [
            "vapidPublicKey": CompanionWebPushStore.vapidPublicKeyBase64URL(defaults: defaults),
            "subscriptionCount": subs.count,
            "enabled": CompanionWebPushStore.isEnabled(defaults: defaults),
            "subscribed": subs.contains { $0.endpoint == endpoint },
        ]
        let data = (try? JSONSerialization.data(withJSONObject: payload)) ?? Data("{}".utf8)
        return HTTPResponse(
            statusCode: .ok,
            headers: [.contentType: "application/json; charset=utf-8", .cacheControl: "no-store"],
            body: data
        )
    }

    static func handlePushSubscribe(request: HTTPRequest, defaults: UserDefaults = .standard) async -> HTTPResponse {
        guard isAuthorized(request) else {
            return HTTPResponse(
                statusCode: .unauthorized,
                headers: [.contentType: "application/json"],
                body: Data("{\"error\":\"unauthorized\"}".utf8)
            )
        }

        struct SubscribeKeys: Codable {
            let p256dh: String
            let auth: String
        }
        struct SubscribePayload: Codable {
            let endpoint: String
            let keys: SubscribeKeys
            let deviceLabel: String?
            let companionOrigin: String?
        }

        guard let body = try? await request.bodyData,
              let decoded = try? JSONDecoder().decode(SubscribePayload.self, from: body)
        else {
            return HTTPResponse(
                statusCode: .badRequest,
                headers: [.contentType: "application/json"],
                body: Data("{\"error\":\"invalid subscription payload\"}".utf8)
            )
        }

        // A pairing may have changed while we read the body.
        let token = currentToken()
        guard isAuthorized(request, token: token) else {
            return HTTPResponse(statusCode: .unauthorized)
        }
        if defaults === UserDefaults.standard {
            CompanionWebPushStore.updatePairingToken(token)
        }
        let sub = WebPushSubscription(
            endpoint: decoded.endpoint.trimmingCharacters(in: .whitespacesAndNewlines),
            p256dh: decoded.keys.p256dh.trimmingCharacters(in: .whitespacesAndNewlines),
            auth: decoded.keys.auth.trimmingCharacters(in: .whitespacesAndNewlines),
            deviceLabel: decoded.deviceLabel?.trimmingCharacters(in: .whitespacesAndNewlines),
            // Some HTTPS reverse proxies omit Origin. Store only a bare HTTPS origin.
            companionOrigin: request.headers[HTTPHeader("Origin")] ?? decoded.companionOrigin
        )
        guard let updated = CompanionWebPushStore.upsert(sub, defaults: defaults) else {
            return HTTPResponse(
                statusCode: .badRequest,
                headers: [.contentType: "application/json"],
                body: Data("{\"error\":\"subscription endpoint or keys are invalid\"}".utf8)
            )
        }

        let responsePayload: [String: Any] = [
            "ok": true,
            "subscriptionCount": updated.count,
            "enabled": CompanionWebPushStore.isEnabled(defaults: defaults),
        ]
        let data = (try? JSONSerialization.data(withJSONObject: responsePayload)) ?? Data("{\"ok\":true}".utf8)
        return HTTPResponse(statusCode: .ok, headers: [.contentType: "application/json; charset=utf-8"], body: data)
    }

    static func handlePushUnsubscribe(request: HTTPRequest, defaults: UserDefaults = .standard) async -> HTTPResponse {
        guard isAuthorized(request) else {
            return HTTPResponse(
                statusCode: .unauthorized,
                headers: [.contentType: "application/json"],
                body: Data("{\"error\":\"unauthorized\"}".utf8)
            )
        }

        struct UnsubscribePayload: Codable {
            let endpoint: String
        }
        guard let body = try? await request.bodyData,
              let decoded = try? JSONDecoder().decode(UnsubscribePayload.self, from: body),
              !decoded.endpoint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            return HTTPResponse(
                statusCode: .badRequest,
                headers: [.contentType: "application/json"],
                body: Data("{\"error\":\"invalid unsubscribe payload\"}".utf8)
            )
        }

        let updated = CompanionWebPushStore.remove(
            endpoint: decoded.endpoint.trimmingCharacters(in: .whitespacesAndNewlines),
            defaults: defaults
        )
        let responsePayload: [String: Any] = [
            "ok": true,
            "subscriptionCount": updated.count,
        ]
        let data = (try? JSONSerialization.data(withJSONObject: responsePayload)) ?? Data("{\"ok\":true}".utf8)
        return HTTPResponse(statusCode: .ok, headers: [.contentType: "application/json; charset=utf-8"], body: data)
    }

    @MainActor
    static func handlePushTest(request: HTTPRequest, service: CompanionWebPushService = .shared) async -> HTTPResponse {
        guard isAuthorized(request) else {
            return HTTPResponse(
                statusCode: .unauthorized,
                headers: [.contentType: "application/json"],
                body: Data("{\"error\":\"unauthorized\"}".utf8)
            )
        }

        struct TestPayload: Decodable {
            let endpoint: String
        }
        guard let body = try? await request.bodyData,
              let decoded = try? JSONDecoder().decode(TestPayload.self, from: body),
              !decoded.endpoint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            return HTTPResponse(
                statusCode: .badRequest,
                headers: [.contentType: "application/json"],
                body: Data("{\"error\":\"missing push endpoint\"}".utf8)
            )
        }
        let summary = await service.sendTestPush(targetEndpoint: decoded.endpoint)

        var responsePayload: [String: Any] = [
            "ok": summary.delivered > 0,
            "delivered": summary.delivered,
            "failed": summary.failed,
            "removedExpired": summary.removedExpired,
        ]
        if let err = summary.lastError {
            responsePayload["error"] = err
        }
        let data = (try? JSONSerialization.data(withJSONObject: responsePayload)) ?? Data("{\"ok\":false}".utf8)
        return HTTPResponse(statusCode: .ok, headers: [.contentType: "application/json; charset=utf-8"], body: data)
    }

    private static let uuidRegex: NSRegularExpression = try! NSRegularExpression(pattern: "^[0-9A-Fa-f\\-]{36}$")

    static func handlePairWithCode(
        request: HTTPRequest,
        store: PairingCodeStore = sharedPairingCodes,
        tokenProvider: () -> String = currentToken,
        now: Date = Date(),
        onRotated: ((PairingCodeSnapshot) -> Void)? = nil
    ) async -> HTTPResponse {
        struct PairRequestPayload: Codable {
            let code: String?
        }

        let body = try? await request.bodyData
        let payload = body.flatMap { try? JSONDecoder().decode(PairRequestPayload.self, from: $0) }
        let (result, nextSnapshot) = store.redeem(payload?.code, now: now)

        if let nextSnapshot {
            if let onRotated {
                onRotated(nextSnapshot)
            } else {
                CompanionServer.shared.publishPairingSnapshot(nextSnapshot)
            }
        }

        let baseHeaders: HTTPHeaders = [
            .contentType: "application/json; charset=utf-8",
            .cacheControl: "no-store",
        ]

        switch result {
        case .matched:
            let token = tokenProvider()
            var headers = baseHeaders
            headers[.setCookie] = "dockyard_token=\(token); Path=/; SameSite=Lax; Max-Age=31536000"
            let responsePayload: [String: Any] = [
                "ok": true,
                "token": token,
            ]
            let data = (try? JSONSerialization.data(withJSONObject: responsePayload)) ?? Data("{\"ok\":true}".utf8)
            return HTTPResponse(statusCode: .ok, headers: headers, body: data)

        case .invalidFormat:
            let responsePayload: [String: Any] = [
                "ok": false,
                "reason": "invalid_format",
                "error": "Enter the 6-digit pairing code shown in Dockyard on your Mac.",
            ]
            let data = (try? JSONSerialization.data(withJSONObject: responsePayload)) ?? Data("{\"ok\":false}".utf8)
            return HTTPResponse(statusCode: .badRequest, headers: baseHeaders, body: data)

        case let .invalidOrExpired(remainingAttempts):
            let responsePayload: [String: Any] = [
                "ok": false,
                "reason": "invalid_code",
                "remainingAttempts": remainingAttempts,
                "error": "Code did not match or expired. Check Dockyard on your Mac.",
            ]
            let data = (try? JSONSerialization.data(withJSONObject: responsePayload)) ?? Data("{\"ok\":false}".utf8)
            return HTTPResponse(statusCode: .unauthorized, headers: baseHeaders, body: data)

        case let .rateLimited(retryAfterSeconds):
            var headers = baseHeaders
            headers[HTTPHeader("Retry-After")] = String(retryAfterSeconds)
            let responsePayload: [String: Any] = [
                "ok": false,
                "reason": "rate_limited",
                "retryAfter": retryAfterSeconds,
                "error": "Too many failed attempts. Wait \(retryAfterSeconds)s and check Dockyard for a new code.",
            ]
            let data = (try? JSONSerialization.data(withJSONObject: responsePayload)) ?? Data("{\"ok\":false}".utf8)
            return HTTPResponse(statusCode: .tooManyRequests, headers: headers, body: data)
        }
    }

    static func handleUploadImage(request: HTTPRequest) async -> HTTPResponse {
        guard isAuthorized(request) else {
            return HTTPResponse(
                statusCode: .unauthorized,
                headers: [.contentType: "application/json"],
                body: Data("{\"error\":\"unauthorized\"}".utf8)
            )
        }

        let routeID = request.routeParameters["id"]
        let pathComponents = request.path.split(separator: "/")
        let fallbackID = (pathComponents.count == 4 && pathComponents[0] == "api" && pathComponents[1] == "workstreams" && pathComponents[3] == "image") ? String(pathComponents[2]) : nil
        guard let idStr = routeID ?? fallbackID else {
            return HTTPResponse(
                statusCode: .badRequest,
                headers: [.contentType: "application/json"],
                body: Data("{\"error\":\"missing workstream id\"}".utf8)
            )
        }

        let range = NSRange(location: 0, length: idStr.utf16.count)
        guard uuidRegex.firstMatch(in: idStr, options: [], range: range) != nil,
              let id = UUID(uuidString: idStr)
        else {
            return HTTPResponse(
                statusCode: .badRequest,
                headers: [.contentType: "application/json"],
                body: Data("{\"error\":\"invalid workstream id\"}".utf8)
            )
        }

        let projects = ProjectStore.load()
        let workstreamExists = projects.contains { project in
            project.workstreams.contains { $0.id == id }
        }
        guard workstreamExists else {
            return HTTPResponse(
                statusCode: .notFound,
                headers: [.contentType: "application/json"],
                body: Data("{\"error\":\"workstream not found\"}".utf8)
            )
        }

        guard let body = try? await request.bodyData, !body.isEmpty else {
            return HTTPResponse(
                statusCode: .badRequest,
                headers: [.contentType: "application/json"],
                body: Data("{\"error\":\"unsupported image type / bad payload\"}".utf8)
            )
        }

        let contentType = request.headers[.contentType] ?? ""
        guard let (imageData, ext) = extractImage(from: body, contentType: contentType) else {
            return HTTPResponse(
                statusCode: .badRequest,
                headers: [.contentType: "application/json"],
                body: Data("{\"error\":\"unsupported image type / bad payload\"}".utf8)
            )
        }

        let uploadsDir = AppConstants.uploadsDirectory.appendingPathComponent(id.uuidString.lowercased())
        do {
            try FileManager.default.createDirectory(
                at: uploadsDir,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: uploadsDir.path)

            let timestamp = Int(Date().timeIntervalSince1970)
            let shortUUID = String(UUID().uuidString.prefix(8)).lowercased()
            let filename = "\(timestamp)_\(shortUUID).\(ext)"
            let destinationURL = uploadsDir.appendingPathComponent(filename)
            try imageData.write(to: destinationURL)

            let responsePayload: [String: Any] = [
                "ok": true,
                "path": destinationURL.path,
            ]
            let json = try JSONSerialization.data(withJSONObject: responsePayload)
            return HTTPResponse(
                statusCode: .ok,
                headers: [.contentType: "application/json"],
                body: json
            )
        } catch {
            return HTTPResponse(
                statusCode: .internalServerError,
                headers: [.contentType: "application/json"],
                body: Data("{\"error\":\"failed to save image\"}".utf8)
            )
        }
    }

    static func extractImage(from data: Data, contentType: String) -> (data: Data, ext: String)? {
        guard !data.isEmpty else { return nil }

        let trimmedType = contentType.trimmingCharacters(in: .whitespaces)
        if trimmedType.lowercased().hasPrefix("multipart/form-data") {
            guard let boundary = extractBoundary(from: trimmedType) else { return nil }
            return parseMultipartImageData(data: data, boundary: boundary)
        }

        let mime = trimmedType.components(separatedBy: ";").first?.trimmingCharacters(in: .whitespaces).lowercased() ?? ""
        var ext: String?
        switch mime {
        case "image/png":
            ext = "png"
        case "image/jpeg", "image/jpg":
            ext = "jpg"
        case "image/webp":
            ext = "webp"
        case "image/gif":
            ext = "gif"
        default:
            ext = detectImageExtension(from: data)
        }

        guard let ext, data.count >= 4 else { return nil }
        return (data, ext)
    }

    static func extractBoundary(from contentType: String) -> String? {
        let components = contentType.components(separatedBy: ";")
        for component in components {
            let trimmed = component.trimmingCharacters(in: .whitespaces)
            if trimmed.lowercased().hasPrefix("boundary=") {
                var val = String(trimmed.dropFirst("boundary=".count))
                if val.hasPrefix("\""), val.hasSuffix("\""), val.count >= 2 {
                    val = String(val.dropFirst().dropLast())
                }
                return val
            }
        }
        return nil
    }

    static func parseMultipartImageData(data: Data, boundary: String) -> (data: Data, ext: String)? {
        let delimiter = Data(("--" + boundary).utf8)
        var ranges: [Range<Data.Index>] = []
        var searchStart = data.startIndex

        while searchStart < data.endIndex,
              let found = data.range(of: delimiter, options: [], in: searchStart ..< data.endIndex)
        {
            ranges.append(found)
            searchStart = found.upperBound
        }

        guard ranges.count >= 2 else { return nil }

        let headerSeparators = [
            Data("\r\n\r\n".utf8),
            Data("\n\n".utf8),
        ]

        for i in 0 ..< (ranges.count - 1) {
            let partStart = ranges[i].upperBound
            let partEnd = ranges[i + 1].lowerBound
            guard partStart < partEnd else { continue }

            let partData = data[partStart ..< partEnd]

            var headerSeparatorRange: Range<Data.Index>?
            for sep in headerSeparators {
                if let found = partData.range(of: sep) {
                    headerSeparatorRange = found
                    break
                }
            }

            guard let headerRange = headerSeparatorRange else { continue }
            let headerBytes = partData[partData.startIndex ..< headerRange.lowerBound]
            var bodyBytes = partData[headerRange.upperBound ..< partData.endIndex]

            if bodyBytes.suffix(2) == Data("\r\n".utf8) {
                bodyBytes = bodyBytes.dropLast(2)
            } else if bodyBytes.suffix(1) == Data("\n".utf8) {
                bodyBytes = bodyBytes.dropLast(1)
            }

            guard !bodyBytes.isEmpty else { continue }

            let headersString = String(decoding: headerBytes, as: UTF8.self).lowercased()
            var ext: String?

            if headersString.contains("content-type: image/png") || headersString.contains(".png") {
                ext = "png"
            } else if headersString.contains("content-type: image/jpeg") || headersString.contains("content-type: image/jpg") || headersString.contains(".jpg") || headersString.contains(".jpeg") {
                ext = "jpg"
            } else if headersString.contains("content-type: image/webp") || headersString.contains(".webp") {
                ext = "webp"
            } else if headersString.contains("content-type: image/gif") || headersString.contains(".gif") {
                ext = "gif"
            } else {
                ext = detectImageExtension(from: Data(bodyBytes))
            }

            if let ext, bodyBytes.count >= 4 {
                return (Data(bodyBytes), ext)
            }
        }

        return nil
    }

    static func detectImageExtension(from data: Data) -> String? {
        if data.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) {
            return "png"
        }
        if data.starts(with: [0xFF, 0xD8, 0xFF]) {
            return "jpg"
        }
        if data.starts(with: [0x47, 0x49, 0x46, 0x38]) {
            return "gif"
        }
        if data.count >= 12,
           data.prefix(4) == Data([0x52, 0x49, 0x46, 0x46]),
           data[data.index(data.startIndex, offsetBy: 8) ..< data.index(data.startIndex, offsetBy: 12)] == Data([0x57, 0x45, 0x42, 0x50])
        {
            return "webp"
        }
        return nil
    }

    /// Localizes the Companion using the Mac's language and the web-specific strings table.
    static func localizedCompanionIndex(_ html: String, language: String) -> String {
        guard language == "ca",
              let url = Bundle.main.url(forResource: "MobileCompanion", withExtension: "strings", subdirectory: nil, localization: language),
              let data = try? Data(contentsOf: url),
              let strings = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String],
              let json = try? JSONEncoder().encode(strings)
        else { return html }

        let payload = String(decoding: json, as: UTF8.self).replacingOccurrences(of: "<", with: "\\u003c")
        return html
            .replacingOccurrences(of: "<html lang=\"en\">", with: "<html lang=\"ca\">")
            .replacingOccurrences(of: "</head>", with: "  <script>window.DOCKYARD_STRINGS = \(payload);</script>\n</head>")
    }

    private static func handleIndexHTML(_ request: HTTPRequest) -> HTTPResponse {
        var headers: HTTPHeaders = [
            .contentType: "text/html; charset=utf-8",
            .cacheControl: "no-cache",
        ]

        let token = currentToken()
        if let queryToken = request.query["token"], queryToken == token {
            headers[.setCookie] = "dockyard_token=\(token); Path=/; SameSite=Lax; Max-Age=31536000"
        }

        guard let body = loadStaticFileData(named: "index", extension: "html"),
              var htmlString = String(data: body, encoding: .utf8)
        else {
            return HTTPResponse(statusCode: .ok, headers: headers, body: Data("<!DOCTYPE html><html><body>Dockyard</body></html>".utf8))
        }

        htmlString = localizedCompanionIndex(htmlString, language: Bundle.main.preferredLocalizations.first ?? "en")
        if isAuthorized(request) {
            htmlString = htmlString.replacingOccurrences(
                of: "</head>",
                with: "  <script>window.DOCKYARD_AUTH_TOKEN = \"\(token)\";</script>\n</head>"
            )
        }

        return HTTPResponse(statusCode: .ok, headers: headers, body: Data(htmlString.utf8))
    }

    private static func serveStaticFile(named name: String, extension ext: String, contentType: String) -> HTTPResponse {
        guard let data = loadStaticFileData(named: name, extension: ext) else {
            return HTTPResponse(statusCode: .notFound)
        }
        return HTTPResponse(
            statusCode: .ok,
            headers: [
                .contentType: contentType,
                .cacheControl: "no-cache",
            ],
            body: data
        )
    }

    private static func loadStaticFileData(named name: String, extension ext: String) -> Data? {
        if let bundleURL = Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "Web") {
            if let data = try? Data(contentsOf: bundleURL) {
                return data
            }
        }
        // Fallback to relative path from project repository during dev
        let candidate = URL(fileURLWithPath: "Resources/Web/\(name).\(ext)")
        return try? Data(contentsOf: candidate)
    }

    static func isAuthorized(_ request: HTTPRequest, token: String = currentToken()) -> Bool {
        if let q = request.query["token"], q == token { return true }
        if let auth = request.headers[.authorization], auth == "Bearer \(token)" { return true }
        if let cookie = request.headers[.cookie], cookie.contains("dockyard_token=\(token)") { return true }
        return false
    }

    // MARK: - State Serialization

    @MainActor
    static func buildModelUsageList() -> [[String: Any]] {
        var list: [[String: Any]] = []

        // 1. Antigravity CLI (Gemini models)
        if let agyReport = AgyUsageStore.shared.report, !agyReport.isEmpty {
            var dict: [String: Any] = [
                "provider": "agy",
                "name": "Antigravity",
            ]
            var hasValues = false
            if let fiveHour = agyReport.fiveHour {
                dict["fiveHourRemaining"] = fiveHour.remainingPercent
                hasValues = true
                if let reset = fiveHour.resetsAt {
                    dict["resetsAt5h"] = ISO8601DateFormatter().string(from: reset)
                }
            }
            if let week = agyReport.week {
                dict["weeklyRemaining"] = week.remainingPercent
                hasValues = true
                if let reset = week.resetsAt {
                    dict["resetsAtWeekly"] = ISO8601DateFormatter().string(from: reset)
                }
            }
            if hasValues {
                list.append(dict)
            }
        }

        // 2. OpenAI Codex
        if let codexReport = CodexUsageStore.shared.report, !codexReport.isEmpty {
            var dict: [String: Any] = [
                "provider": "codex",
                "name": "OpenAI",
            ]
            var hasValues = false
            if let fiveHour = codexReport.fiveHour {
                dict["fiveHourRemaining"] = max(0, min(100, 100 - fiveHour.usedPercent))
                hasValues = true
                if let reset = fiveHour.resetsAt {
                    dict["resetsAt5h"] = ISO8601DateFormatter().string(from: reset)
                }
            }
            if let week = codexReport.week {
                dict["weeklyRemaining"] = max(0, min(100, 100 - week.usedPercent))
                hasValues = true
                if let reset = week.resetsAt {
                    dict["resetsAtWeekly"] = ISO8601DateFormatter().string(from: reset)
                }
            }
            if hasValues {
                list.append(dict)
            }
        }

        // 3. Claude Code (only if quota percentage report is available)
        if let claudeReport = ClaudeUsageStore.shared.report, !claudeReport.isEmpty {
            var dict: [String: Any] = [
                "provider": "claude",
                "name": "Claude",
            ]
            var hasValues = false
            if let session = claudeReport.session {
                dict["fiveHourRemaining"] = max(0, min(100, 100 - session.percentUsed))
                hasValues = true
                if let resetText = session.resetText {
                    dict["resetsAt5h"] = resetText
                }
            }
            if let week = claudeReport.week {
                dict["weeklyRemaining"] = max(0, min(100, 100 - week.percentUsed))
                hasValues = true
                if let resetText = week.resetText {
                    dict["resetsAtWeekly"] = resetText
                }
            }
            if hasValues {
                list.append(dict)
            }
        }

        return list
    }

    enum QuickAction: String {
        case approve
        case deny
        case interrupt
    }

    private struct InputRequestPayload: Codable {
        let text: String?
        let pressEnter: Bool?
        let clientMessageId: String?
    }

    private struct ActionRequestPayload: Codable {
        let clientMessageId: String?
    }

    private static let idempotencyHeader = HTTPHeader("X-Idempotency-Key")

    static func extractWorkstreamID(from request: HTTPRequest, suffix: String) -> UUID? {
        if let routeID = request.routeParameters["id"], let uuid = UUID(uuidString: routeID) {
            return uuid
        }
        let parts = request.path.split(separator: "/")
        if parts.count == 4, parts[0] == "api", parts[1] == "workstreams", parts[3] == suffix {
            return UUID(uuidString: String(parts[2]))
        }
        return nil
    }

    static func handleWorkstreamActivity(request: HTTPRequest) async -> HTTPResponse {
        guard isAuthorized(request) else {
            return HTTPResponse(
                statusCode: .unauthorized,
                headers: [.contentType: "application/json"],
                body: Data("{\"error\":\"unauthorized\"}".utf8)
            )
        }
        guard let id = extractWorkstreamID(from: request, suffix: "activity") else {
            return HTTPResponse(
                statusCode: .badRequest,
                headers: [.contentType: "application/json"],
                body: Data("{\"error\":\"invalid workstream id\"}".utf8)
            )
        }

        let projects = ProjectStore.load()
        var matchedPair: (project: Project, workstream: Workstream)?
        for project in projects {
            if let ws = project.workstreams.first(where: { $0.id == id }) {
                matchedPair = (project, ws)
                break
            }
        }
        guard let (project, workstream) = matchedPair else {
            return HTTPResponse(
                statusCode: .notFound,
                headers: [.contentType: "application/json"],
                body: Data("{\"error\":\"workstream not found\"}".utf8)
            )
        }

        let maxLines = max(1, min(30, Int(request.query["lines"] ?? "") ?? 14))
        let maxEvents = max(1, min(20, Int(request.query["events"] ?? "") ?? 10))
        let now = Date()
        let captured = captureWorkstreamTerminal(workstreamID: id, lines: 120, joinWrappedLines: true)
        let cleaned = cleanTerminalLines(from: captured ?? "")
        let excerpt = extractActivityExcerpt(from: cleaned, maxLines: maxLines)
        let timeline = extractActivityTimeline(from: cleaned, maxEvents: maxEvents)
        let milestoneDicts: [[String: Any]] = timeline.milestones.map { item in
            var dict: [String: Any] = [
                "kind": item.kind.rawValue,
                "title": item.title,
                "groupedCount": item.groupedCount,
            ]
            if let detail = item.detail {
                dict["detail"] = detail
            }
            return dict
        }

        var payload: [String: Any] = [
            "workstreamId": id.uuidString.lowercased(),
            "capturedAt": ISO8601DateFormatter().string(from: now),
            "tmuxActive": captured != nil,
            "lines": excerpt.lines,
            "recentCommands": recentCommands(in: cleaned),
            "milestones": milestoneDicts,
            "totalCleanLines": timeline.totalCleanLines,
            "groupedNoiseCount": timeline.groupedNoiseCount,
            "hasApprovalPrompt": excerpt.hasApprovalPrompt,
        ]
        if captured == nil { payload["reason"] = "session_offline" }
        if let summaryLine = excerpt.summaryLine { payload["summaryLine"] = summaryLine }

        // Keep the original API response for older phones. The inbox and collapsed
        // Commands view need only the pane, so avoid running Git for those polls.
        if request.query["details"] != "0" {
            let details = await activityDetails(for: workstream, in: project, now: now)
            payload["outcome"] = details.outcome
            payload["providerDetail"] = details.provider
        }
        let data = (try? JSONSerialization.data(withJSONObject: payload)) ?? Data("{}".utf8)
        return HTTPResponse(
            statusCode: .ok, headers: [.contentType: "application/json; charset=utf-8", .cacheControl: "no-store"], body: data
        )
    }

    private static func activityDetails(
        for workstream: Workstream, in project: Project, now: Date
    ) async -> (outcome: [String: Any], provider: [String: Any]) {
        let workDir = workstream.workingDirectory(projectDirectory: project.directory)

        let defaultAgentRaw = UserDefaults.standard.string(forKey: "dockyard.codingCLI") ?? ""
        let cli = resolveCodingCLI(workstreamRaw: workstream.codingCLI, globalRaw: defaultAgentRaw)
        let caps = cli.capabilities

        let cachedBranch = await MainActor.run {
            CompanionServer.shared.attachedAppEnvironment?.branchName(for: workstream.worktreePath)
        }
        let resolvedBranch: String
        if let cachedBranch, !cachedBranch.isEmpty {
            resolvedBranch = cachedBranch
        } else {
            resolvedBranch = await Task.detached(priority: .utility) {
                GitOperations.currentBranch(at: workDir) ?? workstream.name
            }.value
        }

        let (subagentSnapshots, cachedPR, requiredChecks, githubBranchURL) = await MainActor.run {
            let env = CompanionServer.shared.attachedAppEnvironment
            let subs = caps.reportsSubagentState ? AgentStateStore.shared.activeSubagents(for: workstream.id) : []
            let pr = env?.githubPR(for: project.directory, branch: resolvedBranch)
            let reqChecks = pr.flatMap { env?.requiredChecks(for: $0) }
            let ghURL = env?.githubURL(for: project.directory, branch: resolvedBranch)?.absoluteString
            return (subs, pr, reqChecks, ghURL)
        }

        let outcomeSnapshot = await Task.detached(priority: .utility) {
            collectWorkstreamOutcome(
                workstream: workstream,
                projectDirectory: project.directory,
                cachedPR: cachedPR,
                requiredChecks: requiredChecks,
                githubBranchURL: githubBranchURL
            )
        }.value

        return (
            buildOutcomeDict(from: outcomeSnapshot, now: now),
            buildProviderDetailDict(cli: cli, subagents: subagentSnapshots)
        )
    }

    static func handleWorkstreamInput(request: HTTPRequest) async -> HTTPResponse {
        guard isAuthorized(request) else {
            return HTTPResponse(
                statusCode: .unauthorized,
                headers: [.contentType: "application/json"],
                body: Data("{\"ok\":false,\"delivered\":false,\"error\":\"unauthorized\"}".utf8)
            )
        }
        guard let id = extractWorkstreamID(from: request, suffix: "input") else {
            return HTTPResponse(
                statusCode: .badRequest,
                headers: [.contentType: "application/json"],
                body: Data("{\"ok\":false,\"delivered\":false,\"error\":\"invalid workstream id\"}".utf8)
            )
        }

        let body = try? await request.bodyData
        let payload = body.flatMap { try? JSONDecoder().decode(InputRequestPayload.self, from: $0) }
        let text = payload?.text ?? ""
        let pressEnter = payload?.pressEnter ?? true
        let clientMessageID = payload?.clientMessageId ?? request.headers[idempotencyHeader]

        if text.isEmpty, !pressEnter {
            return deliveryHTTPResponse(for: DeliveryOutcome(
                delivered: false,
                duplicate: false,
                deliveredAt: nil,
                reason: .emptyInput,
                errorMessage: "Message cannot be empty"
            ))
        }

        let outcome = performIdempotentDelivery(
            workstreamID: id,
            clientMessageID: clientMessageID,
            send: { tmuxPath, sessionName in
                TmuxSession.sendKeys(tmuxPath: tmuxPath, sessionName: sessionName, text: text, pressEnter: pressEnter)
            }
        )
        return deliveryHTTPResponse(for: outcome)
    }

    static func handleWorkstreamQuickAction(request: HTTPRequest, action: QuickAction) async -> HTTPResponse {
        guard isAuthorized(request) else {
            return HTTPResponse(
                statusCode: .unauthorized,
                headers: [.contentType: "application/json"],
                body: Data("{\"ok\":false,\"delivered\":false,\"error\":\"unauthorized\"}".utf8)
            )
        }
        guard let id = extractWorkstreamID(from: request, suffix: action.rawValue) else {
            return HTTPResponse(
                statusCode: .badRequest,
                headers: [.contentType: "application/json"],
                body: Data("{\"ok\":false,\"delivered\":false,\"error\":\"invalid workstream id\"}".utf8)
            )
        }

        let body = try? await request.bodyData
        let payload = body.flatMap { try? JSONDecoder().decode(ActionRequestPayload.self, from: $0) }
        let clientMessageID = payload?.clientMessageId ?? request.headers[idempotencyHeader]

        let outcome = performIdempotentDelivery(
            workstreamID: id,
            clientMessageID: clientMessageID,
            send: { tmuxPath, sessionName in
                switch action {
                case .approve:
                    TmuxSession.sendKeys(tmuxPath: tmuxPath, sessionName: sessionName, text: "y", pressEnter: true)
                case .deny:
                    TmuxSession.sendKeys(tmuxPath: tmuxPath, sessionName: sessionName, text: "n", pressEnter: true)
                case .interrupt:
                    TmuxSession.sendInterrupt(tmuxPath: tmuxPath, sessionName: sessionName)
                }
            }
        )
        return deliveryHTTPResponse(for: outcome)
    }

    static func performIdempotentDelivery(
        workstreamID: UUID,
        clientMessageID: String?,
        ledger: DeliveryLedger = sharedDeliveryLedger,
        workstreamExists: (UUID) -> Bool = { id in
            ProjectStore.load().contains { $0.workstreams.contains { $0.id == id } }
        },
        resolveSession: (UUID) -> (tmuxPath: String, sessionName: String)? = { resolveTmuxSession(for: $0) },
        send: (String, String) -> Bool,
        now: () -> Date = Date.init
    ) -> DeliveryOutcome {
        let normalizedID = DeliveryLedger.normalizeClientMessageID(clientMessageID)
        let currentTime = now()

        if let normalizedID, let existing = ledger.lookup(workstreamID: workstreamID, clientMessageID: normalizedID, now: currentTime) {
            return DeliveryOutcome(
                delivered: true,
                duplicate: true,
                deliveredAt: existing.deliveredAt,
                reason: nil,
                errorMessage: nil
            )
        }

        guard workstreamExists(workstreamID) else {
            return DeliveryOutcome(
                delivered: false,
                duplicate: false,
                deliveredAt: nil,
                reason: .workstreamNotFound,
                errorMessage: "Workstream not found"
            )
        }

        guard let (tmuxPath, sessionName) = resolveSession(workstreamID) else {
            return DeliveryOutcome(
                delivered: false,
                duplicate: false,
                deliveredAt: nil,
                reason: .sessionOffline,
                errorMessage: "Agent session is offline or not attached to tmux"
            )
        }

        guard send(tmuxPath, sessionName) else {
            return DeliveryOutcome(
                delivered: false,
                duplicate: false,
                deliveredAt: nil,
                reason: .deliveryFailed,
                errorMessage: "Failed to deliver input to the agent session"
            )
        }

        let deliveredAt = now()
        if let normalizedID {
            ledger.record(workstreamID: workstreamID, clientMessageID: normalizedID, deliveredAt: deliveredAt)
        }
        return DeliveryOutcome(
            delivered: true,
            duplicate: false,
            deliveredAt: deliveredAt,
            reason: nil,
            errorMessage: nil
        )
    }

    static func deliveryHTTPResponse(for outcome: DeliveryOutcome) -> HTTPResponse {
        var payload: [String: Any] = [
            "ok": outcome.delivered,
            "delivered": outcome.delivered,
            "duplicate": outcome.duplicate,
        ]
        if let deliveredAt = outcome.deliveredAt {
            payload["deliveredAt"] = ISO8601DateFormatter().string(from: deliveredAt)
        }
        if let reason = outcome.reason {
            payload["reason"] = reason.rawValue
        }
        if let errorMessage = outcome.errorMessage {
            payload["error"] = errorMessage
        }

        let statusCode: HTTPStatusCode
        if outcome.delivered {
            statusCode = .ok
        } else {
            switch outcome.reason {
            case .workstreamNotFound:
                statusCode = .notFound
            case .sessionOffline:
                statusCode = .conflict
            case .deliveryFailed:
                statusCode = .badGateway
            case .emptyInput, nil:
                statusCode = .badRequest
            }
        }

        let body = (try? JSONSerialization.data(withJSONObject: payload)) ?? Data("{\"ok\":false}".utf8)
        return HTTPResponse(statusCode: statusCode, headers: [.contentType: "application/json; charset=utf-8"], body: body)
    }

    // MARK: - Activity Excerpt Extraction

    private static let ansiOSCRegex = try! NSRegularExpression(pattern: "\\x1B\\][^\\x07\\x1B]*(?:\\x07|\\x1B\\\\)")
    private static let ansiCSIRegex = try! NSRegularExpression(pattern: "\\x1B\\[[0-?]*[ -/]*[@-~]")
    private static let ansiTwoByteRegex = try! NSRegularExpression(pattern: "\\x1B[@-Z\\\\-_]")

    static func stripANSI(_ input: String) -> String {
        var text = input.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        for regex in [ansiOSCRegex, ansiCSIRegex, ansiTwoByteRegex] {
            let range = NSRange(text.startIndex ..< text.endIndex, in: text)
            text = regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: "")
        }
        return text
    }

    static func extractActivityExcerpt(from rawPane: String, maxLines: Int = 14) -> ActivityExcerpt {
        extractActivityExcerpt(from: cleanTerminalLines(from: rawPane), maxLines: maxLines)
    }

    private static func extractActivityExcerpt(from cleaned: [String], maxLines: Int) -> ActivityExcerpt {
        let boundedMax = max(1, min(maxLines, 30))
        let tail = Array(cleaned.suffix(boundedMax))
        let approvalCheckLines = Array(tail.suffix(8))
        let hasApprovalPrompt = approvalCheckLines.contains(where: matchesApprovalPrompt)

        let summaryCandidate = tail.reversed().first { line in
            line.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.count >= 4
        } ?? tail.last

        let summaryLine = summaryCandidate.map { truncatePreview($0, maxLength: 180) }
        return ActivityExcerpt(lines: tail, summaryLine: summaryLine, hasApprovalPrompt: hasApprovalPrompt)
    }

    private static let boxAndNoiseScalars = CharacterSet(
        charactersIn: "─━═_-—┄┈=|│┃┌┐└┘├┤┬┴┼╭╮╯╰+*#·•⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏⣾⣽⣻⢿⡿⣟⣯⣷❯>$%›▶▸ "
    )

    private static func isTerminalNoiseLine(_ trimmed: String) -> Bool {
        if trimmed.unicodeScalars.allSatisfy({ boxAndNoiseScalars.contains($0) }) {
            return true
        }
        return false
    }

    private static let approvalPromptPatterns: [String] = [
        "(y/n)",
        "[y/n]",
        "(yes/no)",
        "[yes/no]",
        "do you want to proceed",
        "do you want to allow",
        "allow this",
        "approve this",
        "approve command",
        "yes, allow",
        "press y to",
        "allow once",
        "allow always",
    ]

    private static func matchesApprovalPrompt(_ line: String) -> Bool {
        let lower = line.lowercased()
        return approvalPromptPatterns.contains { lower.contains($0) }
    }

    private static func truncatePreview(_ text: String, maxLength: Int) -> String {
        guard text.count > maxLength else { return text }
        let idx = text.index(text.startIndex, offsetBy: max(1, maxLength - 1))
        return String(text[..<idx]).trimmingCharacters(in: .whitespaces) + "…"
    }

    // MARK: - Activity Timeline & Outcome Summary (P0.3)

    private static func cleanTerminalLines(from rawPane: String) -> [String] {
        let stripped = stripANSI(rawPane)
        let rawLines = stripped.components(separatedBy: "\n")
        var cleaned: [String] = []
        cleaned.reserveCapacity(min(rawLines.count, 128))

        for rawLine in rawLines {
            let normalized = rawLine
                .replacingOccurrences(of: "\t", with: "  ")
                .unicodeScalars
                .filter { $0 == "\n" || !CharacterSet.controlCharacters.contains($0) }
                .map(String.init)
                .joined()
                .trimmingCharacters(in: .whitespaces)

            guard !normalized.isEmpty else { continue }
            if isTerminalNoiseLine(normalized) { continue }
            if cleaned.last == normalized { continue }
            cleaned.append(normalized)
        }
        return cleaned
    }

    private static let errorPatterns: [String] = [
        "error:", "fatal:", "test failed", "build failed", "failed (", "assertion failed",
        "command exited with code", "traceback", "exception:", "✗", "❌", "panic:",
    ]

    private static let successPatterns: [String] = [
        "✓", "✔", "✅", "build succeeded", "test succeeded", "tests passed", "all tests passed",
        "0 failures", "passed (", "created pull request", "pushed to", "committed", "completed successfully",
    ]

    private static let editPrefixes: [String] = [
        "edit ", "edited ", "write ", "wrote ", "update ", "updated ", "create ", "created ",
        "modified ", "patched ", "deleted ", "read ", "reading ", "writing ", "editing ",
        "applied ", "made 1 replacement", "made ",
    ]

    private static let commandPrefixes: [String] = [
        "$ ", "bash:", "bash ", "run ", "running ", "git ", "swift ", "xcodebuild",
        "npm ", "pnpm ", "bun ", "yarn ", "pytest", "python3 ", "node ", "cargo ", "go test",
        "gh ", "./scripts/",
    ]

    /// Keep separate commands in reverse order. The timeline groups similar events and
    /// may discard commands entirely, so read the captured pane before grouping.
    static func recentCommands(in pane: String, limit: Int = 8) -> [String] {
        recentCommands(in: cleanTerminalLines(from: pane), limit: limit)
    }

    private static func recentCommands(in cleaned: [String], limit: Int = 8) -> [String] {
        guard limit > 0 else { return [] }
        let edges = CharacterSet(charactersIn: " •●⏺│┃")
        var commands: [String] = []
        for line in cleaned.reversed() {
            let text = line.trimmingCharacters(in: edges)
            let command: String
            if text.hasPrefix("Ran "), text != line {
                // In Codex this is a bulleted tool entry. Plain "Ran 10 tests" is output.
                command = String(text.dropFirst(4))
            } else if let prefix = ["$ ", "% "].first(where: { text.hasPrefix($0) }) {
                command = String(text.dropFirst(prefix.count))
            } else if text.hasPrefix("Bash("), text.hasSuffix(")") {
                command = String(text.dropFirst(5).dropLast())
            } else {
                continue
            }
            let trimmed = command.trimmingCharacters(in: .whitespaces)
            let preview = truncatePreview(trimmed, maxLength: 360)
            guard !preview.isEmpty, commands.last != preview else { continue }
            commands.append(preview)
            if commands.count >= min(12, limit) { break }
        }
        return commands
    }

    static func classifyMilestoneLine(_ line: String, isNearTail: Bool) -> ActivityMilestoneKind {
        if matchesApprovalPrompt(line) {
            return .prompt
        }
        let lower = line.lowercased()
        if isNearTail, line.hasSuffix("?"), line.count >= 12 {
            return .prompt
        }
        if errorPatterns.contains(where: { lower.contains($0) }) {
            // Avoid classifying "0 failures" or "exit code 0" as error
            if lower.contains("0 failures") || lower.contains("exit code 0") || lower.contains("exited with code 0") {
                return .success
            }
            return .error
        }
        if successPatterns.contains(where: { lower.contains($0) }) {
            return .success
        }
        if editPrefixes.contains(where: { lower.hasPrefix($0) }) {
            return .edit
        }
        if commandPrefixes.contains(where: { lower.hasPrefix($0) }) {
            return .command
        }
        return .progress
    }

    static func extractActivityTimeline(from rawPane: String, maxEvents: Int = 10) -> ActivityTimeline {
        extractActivityTimeline(from: cleanTerminalLines(from: rawPane), maxEvents: maxEvents)
    }

    private static func extractActivityTimeline(from cleaned: [String], maxEvents: Int) -> ActivityTimeline {
        guard !cleaned.isEmpty else {
            return ActivityTimeline(milestones: [], totalCleanLines: 0, groupedNoiseCount: 0)
        }

        let tailCutoff = max(0, cleaned.count - 6)
        var milestones: [ActivityMilestone] = []
        var groupedNoiseCount = 0

        for (index, line) in cleaned.enumerated() {
            let alphaCount = line.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.count
            guard alphaCount >= 4 else {
                groupedNoiseCount += 1
                continue
            }

            let kind = classifyMilestoneLine(line, isNearTail: index >= tailCutoff)
            let headline = truncatePreview(line, maxLength: 140)

            // Group consecutive noisy/intermediate events (progress, command, edit)
            let canGroup = (kind == .progress || kind == .command || kind == .edit)
            if canGroup, let last = milestones.last, last.kind == kind {
                let nextCount = last.groupedCount + 1
                let detailText = truncatePreview(last.detail ?? last.title, maxLength: 160)
                milestones[milestones.count - 1] = ActivityMilestone(
                    kind: kind,
                    title: headline,
                    detail: detailText == headline ? nil : detailText,
                    groupedCount: nextCount
                )
                groupedNoiseCount += 1
            } else {
                milestones.append(ActivityMilestone(
                    kind: kind,
                    title: headline,
                    detail: nil,
                    groupedCount: 1
                ))
            }
        }

        let boundedMax = max(1, min(maxEvents, 20))
        let visible = Array(milestones.suffix(boundedMax))
        return ActivityTimeline(
            milestones: visible,
            totalCleanLines: cleaned.count,
            groupedNoiseCount: groupedNoiseCount
        )
    }

    static func buildProviderDetailDict(cli: CodingCLI, subagents: [AgentSubagentSnapshot]) -> [String: Any] {
        let caps = cli.capabilities
        let isoFormatter = ISO8601DateFormatter()
        let verifiedSubs: [[String: Any]] = caps.reportsSubagentState ? subagents.map { sub in
            [
                "id": sub.agentID,
                "type": sub.agentType,
                "updatedAt": isoFormatter.string(from: sub.updatedAt),
            ]
        } : []

        return [
            "codingCLI": cli.rawValue,
            "codingCLIName": cli.displayName,
            "stateReporting": caps.reportsMainAgentState ? "hooks" : "unavailable",
            "subagentReporting": caps.reportsSubagentState ? "verified" : "unavailable",
            "subagents": verifiedSubs,
        ]
    }

    static func prSummaryDict(
        from pr: GitHubPR,
        requiredChecks: [GitHubCheck]? = nil,
        now: Date = Date()
    ) -> [String: Any] {
        let effectiveChecks = requiredChecks ?? pr.checks
        let summary = GitHubCheck.summary(effectiveChecks)
        let passedCount = effectiveChecks?.filter { $0.state == .passed }.count ?? 0
        let failedCount = effectiveChecks?.filter { $0.state == .failed || $0.state == .cancelled }.count ?? 0
        let pendingCount = effectiveChecks?.filter { $0.state == .pending }.count ?? 0
        let totalCount = effectiveChecks?.count ?? 0

        let reviewStatusStr: String
        switch pr.reviewStatus {
        case .draft: reviewStatusStr = "draft"
        case .changesRequested: reviewStatusStr = "changes_requested"
        case .awaitingReview: reviewStatusStr = "awaiting_review"
        case .approved: reviewStatusStr = "approved"
        case .none: reviewStatusStr = "none"
        }

        return [
            "number": pr.number,
            "title": pr.title,
            "state": pr.state,
            "url": pr.url,
            "isDraft": pr.isDraft,
            "hasConflicts": pr.hasConflicts,
            "reviewStatus": reviewStatusStr,
            "checksSummary": summary.rawValue,
            "checksPassed": passedCount,
            "checksFailed": failedCount,
            "checksPending": pendingCount,
            "checksTotal": totalCount,
            "checksStale": pr.checksAreStale(at: now),
        ]
    }

    static func collectWorkstreamOutcome(
        workstream: Workstream,
        projectDirectory: String,
        cachedPR: GitHubPR?,
        requiredChecks: [GitHubCheck]?,
        githubBranchURL: String?
    ) -> WorkstreamOutcomeSnapshot {
        let workDir = workstream.workingDirectory(projectDirectory: projectDirectory)
        let branch = GitOperations.currentBranch(at: workDir) ?? workstream.name
        let baseBranch = GitOperations.defaultBranch(at: projectDirectory)
        let commitsAhead = GitOperations.commitsAhead(at: workDir, projectPath: projectDirectory)
        let changedFiles = GitOperations.uncommittedFileChanges(at: workDir)
        let hasUnpushed = GitOperations.hasUnpushedCommits(at: workDir)
        let recentCommits = commitsAhead > 0
            ? GitOperations.recentBranchCommits(at: workDir, baseBranch: baseBranch, limit: 5)
            : []
        let runSnapshot = RunStateStore.loadValidated(for: workstream.id)
        let ports = runSnapshot?.detectedPorts ?? []

        return WorkstreamOutcomeSnapshot(
            branch: branch,
            baseBranch: baseBranch,
            commitsAhead: commitsAhead,
            uncommittedCount: changedFiles.count,
            hasUnpushedCommits: hasUnpushed,
            recentCommits: recentCommits,
            changedFiles: changedFiles,
            githubBranchURL: githubBranchURL,
            pr: cachedPR,
            requiredChecks: requiredChecks,
            listeningPorts: ports
        )
    }

    static func buildOutcomeDict(from snapshot: WorkstreamOutcomeSnapshot, now: Date = Date()) -> [String: Any] {
        let isoFormatter = ISO8601DateFormatter()
        let maxListedFiles = 12
        let listedFiles: [[String: Any]] = snapshot.changedFiles.prefix(maxListedFiles).map { change in
            [
                "path": change.path,
                "status": change.status == .untracked ? "untracked" : "modified",
            ]
        }
        let commitDicts: [[String: Any]] = snapshot.recentCommits.map { commit in
            var dict: [String: Any] = [
                "hash": commit.shortHash,
                "subject": commit.subject,
            ]
            if let authoredAt = commit.authoredAt {
                dict["authoredAt"] = isoFormatter.string(from: authoredAt)
            }
            return dict
        }

        var dict: [String: Any] = [
            "branch": snapshot.branch,
            "baseBranch": snapshot.baseBranch,
            "commitsAhead": snapshot.commitsAhead,
            "uncommittedCount": snapshot.uncommittedCount,
            "hasUnpushedCommits": snapshot.hasUnpushedCommits,
            "recentCommits": commitDicts,
            "changedFiles": listedFiles,
            "changedFilesTruncated": snapshot.changedFiles.count > maxListedFiles,
            "listeningPorts": snapshot.listeningPorts,
        ]
        if let branchURL = snapshot.githubBranchURL {
            dict["githubBranchUrl"] = branchURL
        }
        if let pr = snapshot.pr {
            dict["pr"] = prSummaryDict(from: pr, requiredChecks: snapshot.requiredChecks, now: now)
        }
        return dict
    }

    static func resolveCodingCLI(workstreamRaw: String?, globalRaw: String) -> CodingCLI {
        let effective = effectiveCodingCLIRaw(workstream: workstreamRaw, global: globalRaw)
        let normalized = effective == "gemini" ? CodingCLI.agy.rawValue : effective
        if let cli = CodingCLI(rawValue: normalized), !normalized.isEmpty {
            return cli
        }
        return .claude
    }

    static func resolveAgentStateString(
        liveState: AgentState?,
        capabilities: CodingAgentCapabilities,
        tmuxActive: Bool
    ) -> String {
        if let liveState {
            return liveState.rawValue
        }
        if !tmuxActive {
            return "offline"
        }
        if !capabilities.reportsMainAgentState {
            return "unknown"
        }
        return "idle"
    }

    static func firstLinePreview(_ raw: String?, maxLength: Int = 180) -> String? {
        guard let raw else { return nil }
        for line in raw.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return truncatePreview(trimmed, maxLength: maxLength)
            }
        }
        return nil
    }

    private static func fastTmuxPath() -> String? {
        defaultTmuxPath() ?? CommandLineTools.path(for: "tmux")
    }

    private static func activeTmuxSessionSet() -> (tmuxPath: String?, sessions: Set<String>) {
        guard let tmuxPath = fastTmuxPath() else {
            return (nil, [])
        }
        return (tmuxPath, Set(TmuxSession.listSessions(tmuxPath: tmuxPath)))
    }

    static func matchTmuxSessionName(
        for workstream: Workstream,
        projectName: String,
        activeSessions: Set<String>
    ) -> String? {
        guard !activeSessions.isEmpty else { return nil }

        let codexSession = TmuxSession.codexSessionName(workstreamID: workstream.id)
        if activeSessions.contains(codexSession) {
            return codexSession
        }

        let agySession = TmuxSession.agySessionName(workstreamID: workstream.id)
        if activeSessions.contains(agySession) {
            return agySession
        }

        let agentSession = TmuxSession.sessionName(project: projectName, workstream: workstream.name, role: "agent")
        if activeSessions.contains(agentSession) {
            return agentSession
        }

        let idPrefix = workstream.id.uuidString.lowercased()
        let wsSanitized = TmuxSession.sanitize(workstream.name)
        return activeSessions.first {
            $0.contains(idPrefix) || ($0.contains(wsSanitized) && $0.hasSuffix("/agent"))
        }
    }

    @MainActor
    static func buildStatusJSON() -> Data {
        let (tmuxPath, activeSessions) = activeTmuxSessionSet()
        let projects = ProjectStore.load()
        var inbox: [UUID: CompanionInboxItem] = [:]
        for project in projects {
            for ws in project.workstreams {
                inbox[ws.id] = AgentAttentionNotifier.shared.inboxItem(for: ws.id)
            }
        }
        let env = CompanionServer.shared.attachedAppEnvironment
        var prByWorkstreamID: [UUID: [String: Any]] = [:]
        var gitSummaryByWorkstreamID: [UUID: [String: Any]] = [:]

        if let env {
            let now = Date()
            for p in projects {
                for ws in p.workstreams {
                    let workDir = ws.workingDirectory(projectDirectory: p.directory)
                    let branch = env.branchName(for: ws.worktreePath) ?? ws.name
                    if let pr = env.githubPR(for: p.directory, branch: branch) {
                        prByWorkstreamID[ws.id] = prSummaryDict(
                            from: pr,
                            requiredChecks: env.requiredChecks(for: pr),
                            now: now
                        )
                    }
                    let wt = env.worktreeState(for: workDir)
                    if wt.commitsAhead > 0 || wt.uncommittedCount > 0 || wt.hasUnpushedCommits {
                        gitSummaryByWorkstreamID[ws.id] = [
                            "commitsAhead": wt.commitsAhead,
                            "uncommittedCount": wt.uncommittedCount,
                            "hasUnpushedCommits": wt.hasUnpushedCommits,
                        ]
                    }
                }
            }
        }

        return buildStatusJSON(
            projects: projects,
            agentStates: AgentStateStore.shared.states,
            stateUpdatedAt: AgentStateStore.shared.stateUpdatedAt,
            activeSubagentsByWorkstreamID: AgentStateStore.shared.activeSubagentsByWorkstreamID,
            chromeActives: AgentStateStore.shared.chromeActiveWorkstreamIDs,
            activeTmuxSessions: activeSessions,
            tmuxInstalled: tmuxPath != nil,
            tmuxEnabled: UserDefaults.standard.bool(forKey: "dockyard.tmuxMode"),
            defaultAgentRaw: UserDefaults.standard.string(forKey: "dockyard.codingCLI") ?? "",
            defaultBypass: UserDefaults.standard.bool(forKey: "dockyard.bypassPermissions") || UserDefaults.standard.bool(forKey: "dockyard.defaultBypassPermissions"),
            modelUsage: buildModelUsageList(),
            prByWorkstreamID: prByWorkstreamID,
            gitSummaryByWorkstreamID: gitSummaryByWorkstreamID,
            activeWorkstreamID: SidebarSelection.loadSaved()?.workstreamID,
            inbox: inbox,
            now: Date()
        )
    }

    static func buildStatusJSON(
        projects: [Project],
        agentStates: [UUID: AgentState],
        stateUpdatedAt: [UUID: Date],
        activeSubagentsByWorkstreamID: [UUID: [AgentSubagentSnapshot]],
        chromeActives: Set<UUID>,
        activeTmuxSessions: Set<String>,
        tmuxInstalled: Bool,
        tmuxEnabled: Bool,
        defaultAgentRaw: String,
        defaultBypass: Bool,
        modelUsage: [[String: Any]],
        prByWorkstreamID: [UUID: [String: Any]] = [:],
        gitSummaryByWorkstreamID: [UUID: [String: Any]] = [:],
        activeWorkstreamID: UUID? = nil,
        inbox: [UUID: CompanionInboxItem] = [:],
        now: Date = Date()
    ) -> Data {
        let isoFormatter = ISO8601DateFormatter()
        var projectDicts: [[String: Any]] = []

        for p in projects {
            var wsDicts: [[String: Any]] = []
            for ws in p.workstreams {
                let workDir = ws.workingDirectory(projectDirectory: p.directory)
                let branch = GitOperations.currentBranch(at: workDir) ?? ws.name
                let cli = resolveCodingCLI(workstreamRaw: ws.codingCLI, globalRaw: defaultAgentRaw)
                let caps = cli.capabilities
                let liveState = agentStates[ws.id]
                let tmuxActive = matchTmuxSessionName(for: ws, projectName: p.name, activeSessions: activeTmuxSessions) != nil
                let stateStr = resolveAgentStateString(liveState: liveState, capabilities: caps, tmuxActive: tmuxActive)
                let subagentSnapshots = caps.reportsSubagentState ? (activeSubagentsByWorkstreamID[ws.id] ?? []) : []
                let subagentDicts: [[String: Any]] = subagentSnapshots.map { sub in
                    [
                        "id": sub.agentID,
                        "type": sub.agentType,
                        "updatedAt": isoFormatter.string(from: sub.updatedAt),
                    ]
                }
                let chrome = chromeActives.contains(ws.id)
                let runSnapshot = RunStateStore.loadValidated(for: ws.id)
                let ports = runSnapshot?.detectedPorts ?? []

                var wsDict: [String: Any] = [
                    "id": ws.id.uuidString.lowercased(),
                    "name": ws.name,
                    "branch": branch,
                    "stage": ws.stage.rawValue,
                    "lastAccessedAt": isoFormatter.string(from: ws.lastAccessedAt),
                    "codingCLI": cli.rawValue,
                    "codingCLIName": cli.displayName,
                    "bypassPermissions": ws.bypassPermissions,
                    "capabilities": [
                        "reportsMainAgentState": caps.reportsMainAgentState,
                        "reportsSubagentState": caps.reportsSubagentState,
                        "supportsLivePermissionControl": caps.supportsLivePermissionControl,
                    ],
                    "hasLiveAgent": liveState != nil,
                    "tmuxActive": tmuxActive,
                    "agentState": stateStr,
                    "activeSubagents": subagentSnapshots.count,
                    "subagents": subagentDicts,
                    "chromeActive": chrome,
                    "listeningPorts": ports,
                ]
                if let model = ws.agentModel { wsDict["model"] = model }
                if let item = inbox[ws.id] { wsDict["inbox"] = item.dictionary }
                if let updatedAt = stateUpdatedAt[ws.id] {
                    wsDict["agentStateUpdatedAt"] = isoFormatter.string(from: updatedAt)
                }
                if let taskDescription = TaskDescriptionReader.read(for: workDir) {
                    wsDict["taskDescription"] = taskDescription
                }
                if let promptPreview = firstLinePreview(ws.initialAgentPrompt) {
                    wsDict["initialPromptPreview"] = promptPreview
                }
                if let prDict = prByWorkstreamID[ws.id] {
                    wsDict["pr"] = prDict
                }
                if let gitDict = gitSummaryByWorkstreamID[ws.id] {
                    wsDict["gitSummary"] = gitDict
                }
                wsDicts.append(wsDict)
            }

            var projDict: [String: Any] = [
                "id": p.id.uuidString.lowercased(),
                "name": p.name,
                "directory": p.directory,
                "workstreams": wsDicts,
            ]
            if let icon = p.displayIcon {
                projDict["icon"] = icon
            }
            if let color = p.color?.rawValue {
                projDict["color"] = color
            }
            projectDicts.append(projDict)
        }

        let hostDict: [String: Any] = [
            "name": Host.current().localizedName ?? ProcessInfo.processInfo.hostName,
            "version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.2.7",
            "defaultAgent": defaultAgentRaw,
            "defaultBypass": defaultBypass,
            "tmuxInstalled": tmuxInstalled,
            "tmuxEnabled": tmuxEnabled,
        ]

        let pushDict: [String: Any] = [
            "vapidPublicKey": CompanionWebPushStore.vapidPublicKeyBase64URL(),
            "subscriptionCount": CompanionWebPushStore.subscriptions().count,
            "enabled": CompanionWebPushStore.isEnabled(),
        ]

        var fullPayload: [String: Any] = [
            "type": "snapshot",
            "generatedAt": isoFormatter.string(from: now),
            "host": hostDict,
            "projects": projectDicts,
            "modelUsage": modelUsage,
            "quickPrompts": CompanionQuickPromptStore.serializedList(),
            "push": pushDict,
        ]
        if let activeWorkstreamID, projects.contains(where: { $0.workstreams.contains(where: { $0.id == activeWorkstreamID }) }) {
            fullPayload["activeWorkstreamId"] = activeWorkstreamID.uuidString.lowercased()
        }

        return (try? JSONSerialization.data(withJSONObject: fullPayload)) ?? Data("{}".utf8)
    }

    // MARK: - Tmux Actions

    private static func resolveTmuxSession(for workstreamID: UUID) -> (tmuxPath: String, sessionName: String)? {
        let (tmuxPath, activeSessions) = activeTmuxSessionSet()
        guard let tmuxPath, !activeSessions.isEmpty else {
            return nil
        }

        let projects = ProjectStore.load()
        for p in projects {
            for ws in p.workstreams where ws.id == workstreamID {
                if let matched = matchTmuxSessionName(for: ws, projectName: p.name, activeSessions: activeSessions) {
                    return (tmuxPath, matched)
                }
            }
        }
        return nil
    }

    private static func defaultTmuxPath() -> String? {
        let candidates = ["/opt/homebrew/bin/tmux", "/usr/local/bin/tmux", "/usr/bin/tmux"]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    static func terminalUnavailableMessage(tmuxInstalled: Bool, tmuxEnabled: Bool) -> String {
        let title: String
        let detail: String
        if !tmuxInstalled {
            title = NSLocalizedString("tmux is missing", tableName: "MobileCompanion", comment: "")
            detail = NSLocalizedString("Install tmux on your Mac to see live output.", tableName: "MobileCompanion", comment: "") + "\n\nbrew install tmux"
        } else if !tmuxEnabled {
            title = NSLocalizedString("Persistent sessions are off", tableName: "MobileCompanion", comment: "")
            detail = NSLocalizedString("Turn on tmux in Dockyard settings on your Mac, then reopen this workstream.", tableName: "MobileCompanion", comment: "")
        } else {
            title = NSLocalizedString("Session offline", tableName: "MobileCompanion", comment: "")
            detail = NSLocalizedString("Open this workstream in Dockyard on your Mac to reconnect.", tableName: "MobileCompanion", comment: "")
        }
        return "\u{001B}[1;33m● \(title)\u{001B}[0m\n\n\(detail)\n"
    }

    private static func captureWorkstreamTerminal(workstreamID: UUID, lines: Int, joinWrappedLines: Bool = false) -> String? {
        guard let (tmuxPath, sessionName) = resolveTmuxSession(for: workstreamID) else {
            return nil
        }
        return TmuxSession.capturePane(tmuxPath: tmuxPath, sessionName: sessionName, lines: lines, joinWrappedLines: joinWrappedLines)
    }

    @discardableResult
    private static func sendWorkstreamInput(workstreamID: UUID, text: String, pressEnter: Bool) -> Bool {
        guard let (tmuxPath, sessionName) = resolveTmuxSession(for: workstreamID) else {
            return false
        }
        return TmuxSession.sendKeys(tmuxPath: tmuxPath, sessionName: sessionName, text: text, pressEnter: pressEnter)
    }

    @discardableResult
    private static func sendWorkstreamInterrupt(workstreamID: UUID) -> Bool {
        guard let (tmuxPath, sessionName) = resolveTmuxSession(for: workstreamID) else {
            return false
        }
        return TmuxSession.sendInterrupt(tmuxPath: tmuxPath, sessionName: sessionName)
    }

    // MARK: - WebSockets & State Observation

    @MainActor
    private func setupStateObservation() {
        AgentStateStore.shared.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.broadcastCurrentSnapshot()
            }
            .store(in: &cancellables)

        // Heartbeat snapshot broadcast every 1.5 seconds if clients are connected
        Timer.publish(every: 1.5, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                guard let self, self.connectedClientsCount > 0 else { return }
                self.broadcastCurrentSnapshot()
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                let current = Self.currentToken()
                if current != self.lastObservedToken {
                    self.lastObservedToken = current
                    CompanionWebPushStore.updatePairingToken(current)
                    Self.disconnectAllClients()
                    self.connectedClientsCount = 0
                }
                self.objectWillChange.send()
            }
            .store(in: &cancellables)

        AgyUsageStore.shared.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.broadcastCurrentSnapshot()
            }
            .store(in: &cancellables)

        CodexUsageStore.shared.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.broadcastCurrentSnapshot()
            }
            .store(in: &cancellables)

        ClaudeUsageStore.shared.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.broadcastCurrentSnapshot()
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .companionQuickPromptsChanged)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.broadcastCurrentSnapshot()
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .companionPushStateChanged)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.broadcastCurrentSnapshot()
            }
            .store(in: &cancellables)
    }

    static func registerWSClient(id: UUID, continuation: AsyncStream<WSMessage>.Continuation) {
        clientsLock.lock()
        clientContinuations[id] = continuation
        let count = clientContinuations.count
        clientsLock.unlock()

        Task { @MainActor in
            CompanionServer.shared.connectedClientsCount = count
            let initialData = buildStatusJSON()
            if let jsonStr = String(data: initialData, encoding: .utf8) {
                continuation.yield(.text(jsonStr))
            }
        }
    }

    static func unregisterWSClient(id: UUID) {
        clientsLock.lock()
        clientContinuations.removeValue(forKey: id)
        let count = clientContinuations.count
        clientsLock.unlock()

        DispatchQueue.main.async {
            CompanionServer.shared.connectedClientsCount = count
        }
    }

    private static func disconnectAllClients() {
        revokeBrowserControl()
        clientsLock.lock()
        for (_, continuation) in clientContinuations {
            continuation.finish()
        }
        clientContinuations.removeAll()
        clientsLock.unlock()
    }

    private static func activeContinuations() -> [AsyncStream<WSMessage>.Continuation] {
        clientsLock.withLock {
            Array(clientContinuations.values)
        }
    }

    func broadcastCurrentSnapshot() {
        Task { @MainActor in
            let data = Self.buildStatusJSON()
            guard let str = String(data: data, encoding: .utf8) else { return }

            let active = Self.activeContinuations()
            for c in active {
                c.yield(.text(str))
            }
        }
    }

    // MARK: - Bonjour & Network Discovery

    private func publishBonjour(port: Int) {
        stopBonjour()
        let service = NetService(
            domain: "local.",
            type: "_dockyard._tcp.",
            name: Host.current().localizedName ?? "Dockyard",
            port: Int32(port)
        )
        service.publish()
        netService = service
    }

    private func stopBonjour() {
        netService?.stop()
        netService = nil
    }

    private static func resolveLocalIP() -> String? {
        var address: String?
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        for ptr in sequence(first: firstAddr, next: { $0.pointee.ifa_next }) {
            let interface = ptr.pointee
            let addrFamily = interface.ifa_addr.pointee.sa_family
            let name = String(cString: interface.ifa_name)

            if addrFamily == UInt8(AF_INET) {
                if name == "en0" || name == "en1" {
                    var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    getnameinfo(interface.ifa_addr, socklen_t(interface.ifa_addr.pointee.sa_len),
                                &hostname, socklen_t(hostname.count),
                                nil, 0, NI_NUMERICHOST)
                    address = hostname.withUnsafeBufferPointer { ptr in
                        ptr.baseAddress.map { String(cString: $0) }
                    }
                    if address != nil { break }
                }
            }
        }
        return address
    }

    private static func resolveTailscaleIP() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        for ptr in sequence(first: firstAddr, next: { $0.pointee.ifa_next }) {
            let interface = ptr.pointee
            let addrFamily = interface.ifa_addr.pointee.sa_family
            let name = String(cString: interface.ifa_name)

            if addrFamily == UInt8(AF_INET) {
                var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                getnameinfo(interface.ifa_addr, socklen_t(interface.ifa_addr.pointee.sa_len),
                            &hostname, socklen_t(hostname.count),
                            nil, 0, NI_NUMERICHOST)
                let ip = hostname.withUnsafeBufferPointer { ptr in
                    ptr.baseAddress.map { String(cString: $0) }
                } ?? ""
                // Tailscale CGNAT range is 100.64.0.0/10 (100.64.0.0 – 100.127.255.255)
                if ip.hasPrefix("100.") || name.contains("tailscale") {
                    return ip
                }
            }
        }
        return nil
    }
}

// MARK: - CompanionWSMessageHandler

private struct CompanionWSMessageHandler: WSMessageHandler, @unchecked Sendable {
    func makeMessages(for client: AsyncStream<WSMessage>) async throws -> AsyncStream<WSMessage> {
        let clientID = UUID()

        return AsyncStream<WSMessage> { continuation in
            CompanionServer.registerWSClient(id: clientID, continuation: continuation)

            continuation.onTermination = { @Sendable _ in
                CompanionServer.unregisterWSClient(id: clientID)
            }

            Task {
                for await message in client {
                    // Handle client incoming ping/messages
                    if case let .text(text) = message {
                        if text == "ping" {
                            continuation.yield(.text("pong"))
                        }
                    }
                }
            }
        }
    }
}
