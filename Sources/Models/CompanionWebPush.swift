// ABOUTME: Standards-compliant W3C Web Push (RFC 8292 VAPID + RFC 8291 aes128gcm) implementation using CryptoKit.
// ABOUTME: Sends encrypted Companion alerts from the Mac through the device's Web Push provider.

import CryptoKit
import Foundation
import os

// MARK: - Base64URL Helpers

enum Base64URL {
    static func encode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func decode(_ string: String) -> Data? {
        var base64 = string
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = base64.count % 4
        if remainder == 1 { return nil }
        if remainder > 0 {
            base64.append(String(repeating: "=", count: 4 - remainder))
        }
        return Data(base64Encoded: base64)
    }
}

// MARK: - RFC 8291 & RFC 8292 Web Push Cryptography

enum WebPushCryptoError: Error, LocalizedError, Equatable {
    case invalidEndpointURL
    case invalidSubscriberPublicKey
    case invalidAuthSecret
    case invalidSaltLength
    case invalidVAPIDKey
    case payloadTooLarge

    var errorDescription: String? {
        switch self {
        case .invalidEndpointURL: "Invalid push subscription endpoint URL."
        case .invalidSubscriberPublicKey: "Invalid subscriber P-256 public key."
        case .invalidAuthSecret: "Invalid subscriber auth secret."
        case .invalidSaltLength: "Salt must be 16 bytes."
        case .invalidVAPIDKey: "Invalid VAPID private key."
        case .payloadTooLarge: "Push notification payload exceeds Web Push record size."
        }
    }
}

enum WebPushCrypto {
    static let defaultSubject = "mailto:notifications@dockyard.barnola.net"
    static let defaultRecordSize: UInt32 = 4096
    private static let maxPlaintextBytes = 3800

    /// Returns the 65-byte uncompressed SEC1 P-256 public key (0x04 || X || Y) encoded as Base64URL.
    static func publicKeyBase64URL(for privateKey: P256.Signing.PrivateKey) -> String {
        Base64URL.encode(privateKey.publicKey.x963Representation)
    }

    static func origin(of endpoint: URL) throws -> String {
        guard let scheme = endpoint.scheme?.lowercased(),
              scheme == "https",
              let host = endpoint.host?.lowercased(), !host.isEmpty,
              endpoint.user == nil, endpoint.password == nil, endpoint.fragment == nil
        else {
            throw WebPushCryptoError.invalidEndpointURL
        }
        if let port = endpoint.port, port != 443 {
            return "\(scheme)://\(host):\(port)"
        }
        return "\(scheme)://\(host)"
    }

    /// Generates an RFC 8292 `Authorization: vapid t=<jwt>, k=<pub>` header for the push endpoint's origin.
    static func makeVAPIDAuthorizationHeader(
        endpoint: URL,
        privateKey: P256.Signing.PrivateKey,
        subject: String = defaultSubject,
        now: Date = Date(),
        ttlSeconds: TimeInterval = 12 * 3600
    ) throws -> String {
        let audience = try origin(of: endpoint)
        let exp = Int(now.timeIntervalSince1970 + ttlSeconds)

        let headerJSON = Data("{\"typ\":\"JWT\",\"alg\":\"ES256\"}".utf8)
        let payloadObject: [String: Any] = [
            "aud": audience,
            "exp": exp,
            "sub": subject,
        ]
        let payloadJSON = try JSONSerialization.data(withJSONObject: payloadObject, options: [.sortedKeys])

        let signingInput = "\(Base64URL.encode(headerJSON)).\(Base64URL.encode(payloadJSON))"
        let signature = try privateKey.signature(for: Data(signingInput.utf8))
        // JWS ES256 requires raw 64-byte IEEE P1363 (r || s), which CryptoKit returns as rawRepresentation.
        let jwt = "\(signingInput).\(Base64URL.encode(signature.rawRepresentation))"
        let publicKeyB64 = publicKeyBase64URL(for: privateKey)
        return "vapid t=\(jwt), k=\(publicKeyB64)"
    }

    /// Encrypts a Web Push payload using RFC 8291 (`aes128gcm` content coding, RFC 8188).
    /// Returns the binary HTTP body ready to POST with `Content-Encoding: aes128gcm`.
    static func encryptPayload(
        _ plaintext: Data,
        subscriberPublicKey: Data,
        subscriberAuthSecret: Data,
        ephemeralPrivateKey: P256.KeyAgreement.PrivateKey = P256.KeyAgreement.PrivateKey(),
        salt: Data? = nil,
        recordSize: UInt32 = defaultRecordSize
    ) throws -> Data {
        guard plaintext.count <= maxPlaintextBytes else {
            throw WebPushCryptoError.payloadTooLarge
        }
        guard subscriberPublicKey.count == 65,
              subscriberPublicKey.first == 0x04,
              let uaPublicKey = try? P256.KeyAgreement.PublicKey(x963Representation: subscriberPublicKey)
        else {
            throw WebPushCryptoError.invalidSubscriberPublicKey
        }
        guard subscriberAuthSecret.count == 16 else {
            throw WebPushCryptoError.invalidAuthSecret
        }

        let resolvedSalt: Data
        if let salt {
            guard salt.count == 16 else { throw WebPushCryptoError.invalidSaltLength }
            resolvedSalt = salt
        } else {
            resolvedSalt = SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
        }

        let asPublicBytes = ephemeralPrivateKey.publicKey.x963Representation
        let sharedSecret = try ephemeralPrivateKey.sharedSecretFromKeyAgreement(with: uaPublicKey)
        let ecdhSecret = sharedSecret.withUnsafeBytes { Data($0) }

        // Step 1 (RFC 8291 §3.3): IKM = HKDF-SHA256(salt=auth_secret, ikm=ecdh_secret, info="WebPush: info\0" || ua_public || as_public, L=32)
        var keyInfo = Data("WebPush: info".utf8)
        keyInfo.append(0x00)
        keyInfo.append(subscriberPublicKey)
        keyInfo.append(asPublicBytes)

        let ikm = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: ecdhSecret),
            salt: subscriberAuthSecret,
            info: keyInfo,
            outputByteCount: 32
        )

        // Step 2 (RFC 8291 §3.4 / RFC 8188): Derive CEK (16 bytes) and NONCE (12 bytes)
        var cekInfo = Data("Content-Encoding: aes128gcm".utf8)
        cekInfo.append(0x00)
        let cek = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: ikm,
            salt: resolvedSalt,
            info: cekInfo,
            outputByteCount: 16
        )

        var nonceInfo = Data("Content-Encoding: nonce".utf8)
        nonceInfo.append(0x00)
        let nonceKey = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: ikm,
            salt: resolvedSalt,
            info: nonceInfo,
            outputByteCount: 12
        )
        let nonceData = nonceKey.withUnsafeBytes { Data($0) }
        let nonce = try AES.GCM.Nonce(data: nonceData)

        // Step 3 (RFC 8188): Single final record -> plaintext || 0x02
        var paddedPlaintext = Data()
        paddedPlaintext.reserveCapacity(plaintext.count + 1)
        paddedPlaintext.append(plaintext)
        paddedPlaintext.append(0x02)

        let sealed = try AES.GCM.seal(paddedPlaintext, using: cek, nonce: nonce)

        // Step 4 (RFC 8188): Header = salt(16) || rs(4 BE) || idlen(1) || as_public(65)
        var body = Data()
        body.reserveCapacity(86 + sealed.ciphertext.count + sealed.tag.count)
        body.append(resolvedSalt)
        var rsBE = recordSize.bigEndian
        withUnsafeBytes(of: &rsBE) { body.append(contentsOf: $0) }
        body.append(UInt8(asPublicBytes.count))
        body.append(asPublicBytes)
        body.append(sealed.ciphertext)
        body.append(sealed.tag)

        return body
    }

    /// Decrypts an RFC 8291 `aes128gcm` payload given the subscriber's private key and auth secret.
    /// Used in tests to verify end-to-end cryptographic compatibility.
    static func decryptPayload(
        _ encryptedBody: Data,
        subscriberPrivateKey: P256.KeyAgreement.PrivateKey,
        subscriberAuthSecret: Data
    ) throws -> Data {
        guard encryptedBody.count > 86 + 16 else {
            throw WebPushCryptoError.invalidSubscriberPublicKey
        }
        let salt = encryptedBody[0 ..< 16]
        let idLen = Int(encryptedBody[20])
        guard idLen == 65, encryptedBody.count > 21 + idLen + 16 else {
            throw WebPushCryptoError.invalidSubscriberPublicKey
        }
        let asPublicBytes = Data(encryptedBody[21 ..< (21 + idLen)])
        let asPublicKey = try P256.KeyAgreement.PublicKey(x963Representation: asPublicBytes)
        let uaPublicBytes = subscriberPrivateKey.publicKey.x963Representation

        let sharedSecret = try subscriberPrivateKey.sharedSecretFromKeyAgreement(with: asPublicKey)
        let ecdhSecret = sharedSecret.withUnsafeBytes { Data($0) }

        var keyInfo = Data("WebPush: info".utf8)
        keyInfo.append(0x00)
        keyInfo.append(uaPublicBytes)
        keyInfo.append(asPublicBytes)

        let ikm = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: ecdhSecret),
            salt: subscriberAuthSecret,
            info: keyInfo,
            outputByteCount: 32
        )

        var cekInfo = Data("Content-Encoding: aes128gcm".utf8)
        cekInfo.append(0x00)
        let cek = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: ikm,
            salt: Data(salt),
            info: cekInfo,
            outputByteCount: 16
        )

        var nonceInfo = Data("Content-Encoding: nonce".utf8)
        nonceInfo.append(0x00)
        let nonceKey = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: ikm,
            salt: Data(salt),
            info: nonceInfo,
            outputByteCount: 12
        )
        let nonce = try AES.GCM.Nonce(data: nonceKey.withUnsafeBytes { Data($0) })

        let ciphertextStart = 21 + idLen
        let tagStart = encryptedBody.count - 16
        let ciphertext = encryptedBody[ciphertextStart ..< tagStart]
        let tag = encryptedBody[tagStart ..< encryptedBody.count]
        let sealedBox = try AES.GCM.SealedBox(nonce: nonce, ciphertext: ciphertext, tag: tag)
        let padded = try AES.GCM.open(sealedBox, using: cek)

        // Strip trailing 0x00 padding and the 0x02 delimiter byte
        var end = padded.count
        while end > 0, padded[end - 1] == 0x00 {
            end -= 1
        }
        guard end > 0, padded[end - 1] == 0x02 else {
            throw WebPushCryptoError.invalidSubscriberPublicKey
        }
        return Data(padded[0 ..< (end - 1)])
    }
}

/// Apple asks senders to reuse a VAPID token for at least an hour. Each
/// token is scoped to the push service origin and the Mac's signing key.
actor WebPushAuthorizationCache {
    private var headers: [String: (value: String, createdAt: Date)] = [:]

    func header(for url: URL, privateKey: P256.Signing.PrivateKey, now: Date = Date()) throws -> String {
        let key = try WebPushCrypto.origin(of: url) + " " + WebPushCrypto.publicKeyBase64URL(for: privateKey)
        if let entry = headers[key], (0 ..< 3600).contains(now.timeIntervalSince(entry.createdAt)) {
            return entry.value
        }
        let value = try WebPushCrypto.makeVAPIDAuthorizationHeader(endpoint: url, privateKey: privateKey, now: now)
        headers = headers.filter { now.timeIntervalSince($0.value.createdAt) < 3600 }
        headers[key] = (value, now)
        return value
    }
}

// MARK: - Subscription Model & Store

struct WebPushSubscription: Codable, Identifiable, Equatable, Sendable {
    var id: String
    var endpoint: String
    var p256dh: String
    var auth: String
    var deviceLabel: String?
    // Older subscriptions predate Declarative Web Push and use the service worker.
    var companionOrigin: String?
    var createdAt: Date
    var lastUsedAt: Date

    init(
        endpoint: String,
        p256dh: String,
        auth: String,
        deviceLabel: String? = nil,
        companionOrigin: String? = nil,
        createdAt: Date = Date(),
        lastUsedAt: Date = Date()
    ) {
        self.id = Base64URL.encode(Data(SHA256.hash(data: Data(endpoint.utf8)).prefix(12)))
        self.endpoint = endpoint
        self.p256dh = p256dh
        self.auth = auth
        self.deviceLabel = deviceLabel
        self.companionOrigin = Self.httpsOrigin(companionOrigin)
        self.createdAt = createdAt
        self.lastUsedAt = lastUsedAt
    }

    /// Use the web app's origin, never the push provider or a pairing URL containing a token.
    static func httpsOrigin(_ value: String?) -> String? {
        guard let value, value.utf8.count <= 300,
              let url = URL(string: value), url.path.isEmpty || url.path == "/",
              url.query == nil
        else { return nil }
        return try? WebPushCrypto.origin(of: url)
    }

    var endpointURL: URL? {
        guard let url = URL(string: endpoint), (try? WebPushCrypto.origin(of: url)) != nil else { return nil }
        return url
    }

    var decodedPublicKey: Data? {
        guard let data = Base64URL.decode(p256dh), data.count == 65, data.first == 0x04 else {
            return nil
        }
        return data
    }

    var decodedAuthSecret: Data? {
        guard let data = Base64URL.decode(auth), data.count == 16 else {
            return nil
        }
        return data
    }

    var isValid: Bool {
        endpointURL != nil && decodedPublicKey != nil && decodedAuthSecret != nil
    }
}

enum CompanionWebPushStore {
    static let vapidPrivateKeyStorageKey = "dockyard.companionVapidPrivateKey"
    static let subscriptionsStorageKey = "dockyard.companionPushSubscriptions"
    private static let pairingFingerprintKey = "dockyard.companionPushPairingFingerprint"
    static let enabledStorageKey = "dockyard.companionPushEnabled"
    static let maxSubscriptions = 20

    private static let lock = NSLock()

    static func isEnabled(defaults: UserDefaults = .standard) -> Bool {
        if defaults.object(forKey: enabledStorageKey) == nil {
            return true
        }
        return defaults.bool(forKey: enabledStorageKey)
    }

    static func setEnabled(_ enabled: Bool, defaults: UserDefaults = .standard) {
        defaults.set(enabled, forKey: enabledStorageKey)
        NotificationCenter.default.post(name: .companionPushStateChanged, object: nil)
    }

    /// Resetting the pairing token must also disconnect phones whose apps are closed.
    /// Remember a fingerprint so changes to companion.json across launches count too.
    static func updatePairingToken(_ token: String, defaults: UserDefaults = .standard) {
        // Server tests rotate the host app's token. Leave its actual phones alone.
        guard defaults !== UserDefaults.standard || !isRunningXCTest() else { return }
        let fingerprint = Base64URL.encode(Data(SHA256.hash(data: Data(token.utf8))))
        let revoked = lock.withLock {
            let old = defaults.string(forKey: pairingFingerprintKey)
            guard old != fingerprint else { return false }
            defaults.set(fingerprint, forKey: pairingFingerprintKey)
            guard old != nil else { return false } // Adopt pre-upgrade subscriptions.
            defaults.removeObject(forKey: subscriptionsStorageKey)
            return true
        }
        if revoked { NotificationCenter.default.post(name: .companionPushStateChanged, object: nil) }
    }

    static func loadOrCreateVAPIDPrivateKey(defaults: UserDefaults = .standard) -> P256.Signing.PrivateKey {
        lock.withLock {
            if let stored = defaults.string(forKey: vapidPrivateKeyStorageKey),
               let raw = Base64URL.decode(stored),
               let key = try? P256.Signing.PrivateKey(rawRepresentation: raw)
            {
                return key
            }
            let generated = P256.Signing.PrivateKey()
            defaults.set(Base64URL.encode(generated.rawRepresentation), forKey: vapidPrivateKeyStorageKey)
            return generated
        }
    }

    static func vapidPublicKeyBase64URL(defaults: UserDefaults = .standard) -> String {
        WebPushCrypto.publicKeyBase64URL(for: loadOrCreateVAPIDPrivateKey(defaults: defaults))
    }

    static func subscriptions(defaults: UserDefaults = .standard) -> [WebPushSubscription] {
        lock.withLock { loadUnlocked(defaults: defaults) }
    }

    @discardableResult
    static func upsert(_ subscription: WebPushSubscription, defaults: UserDefaults = .standard) -> [WebPushSubscription]? {
        guard subscription.isValid,
              let key = subscription.decodedPublicKey,
              (try? P256.KeyAgreement.PublicKey(x963Representation: key)) != nil
        else { return nil }
        let updated: [WebPushSubscription] = lock.withLock {
            var list = loadUnlocked(defaults: defaults)
            if let existingIndex = list.firstIndex(where: { $0.endpoint == subscription.endpoint }) {
                var merged = subscription
                merged.createdAt = list[existingIndex].createdAt
                list[existingIndex] = merged
            } else {
                list.insert(subscription, at: 0)
                if list.count > maxSubscriptions {
                    list = Array(list.prefix(maxSubscriptions))
                }
            }
            saveUnlocked(list, defaults: defaults)
            return list
        }
        NotificationCenter.default.post(name: .companionPushStateChanged, object: nil)
        return updated
    }

    @discardableResult
    static func remove(
        endpoint: String, matching subscription: WebPushSubscription? = nil, defaults: UserDefaults = .standard
    ) -> [WebPushSubscription] {
        let updated: [WebPushSubscription] = lock.withLock {
            var list = loadUnlocked(defaults: defaults)
            // A late 410 must not remove a registration renewed while the send was in flight.
            list.removeAll { $0.endpoint == endpoint && (subscription == nil || $0 == subscription) }
            saveUnlocked(list, defaults: defaults)
            return list
        }
        NotificationCenter.default.post(name: .companionPushStateChanged, object: nil)
        return updated
    }

    static func removeAll(defaults: UserDefaults = .standard) {
        lock.withLock {
            defaults.removeObject(forKey: subscriptionsStorageKey)
        }
        NotificationCenter.default.post(name: .companionPushStateChanged, object: nil)
    }

    static func contains(endpoint: String, defaults: UserDefaults = .standard) -> Bool {
        subscriptions(defaults: defaults).contains { $0.endpoint == endpoint }
    }

    private static func loadUnlocked(defaults: UserDefaults) -> [WebPushSubscription] {
        guard let data = defaults.data(forKey: subscriptionsStorageKey),
              let decoded = try? JSONDecoder().decode([WebPushSubscription].self, from: data)
        else {
            return []
        }
        return decoded.filter(\.isValid)
    }

    private static func saveUnlocked(_ list: [WebPushSubscription], defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(list) {
            defaults.set(data, forKey: subscriptionsStorageKey)
        }
    }
}

// MARK: - Push Delivery Service

private struct WebPushMessage: Sendable {
    let title: String
    let body: String
    let workstreamID: UUID?
    let kind: DesktopNotificationKind

    var urgency: String {
        switch kind {
        case .waiting, .error, .test: "high"
        case .completed, .terminal: "normal"
        }
    }

    func encoded(for subscription: WebPushSubscription) throws -> Data {
        let id = workstreamID?.uuidString.lowercased()
        let path = id.map { "/#task/\($0)" } ?? "/"
        let tag = id.map { "dockyard-\($0)" } ?? (kind == .test ? "dockyard-test" : "dockyard-alert")
        // Limit even pathological Unicode or terminal input to a single encrypted record.
        func preview(_ text: String, limit: Int) -> String {
            let prefix = text.unicodeScalars.prefix(limit)
            return prefix.endIndex == text.endIndex ? text : String(prefix) + "…"
        }
        let title = preview(self.title.isEmpty ? AppConstants.appName : self.title, limit: 80)
        let body = preview(self.body, limit: 180)
        // Keep the original fields for already-installed service workers. WebKit
        // 18.4+ can display and open the notification without running JavaScript.
        var payload: [String: Any] = [
            "title": title, "body": body, "tag": tag, "kind": kind.rawValue, "url": path,
        ]
        payload["workstreamId"] = id
        if let origin = WebPushSubscription.httpsOrigin(subscription.companionOrigin) {
            payload["web_push"] = 8030
            payload["notification"] = [
                "title": title, "body": body, "tag": tag, "navigate": origin + path,
            ]
        }
        return try JSONSerialization.data(withJSONObject: payload, options: [.withoutEscapingSlashes])
    }
}

struct WebPushDispatchSummary: Equatable, Sendable {
    // A successful HTTP response acknowledges acceptance, not lock-screen delivery.
    let delivered: Int
    let failed: Int
    let removedExpired: Int
    let lastError: String?
}

typealias WebPushHTTPSender = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)

@MainActor
final class CompanionWebPushService: ObservableObject {
    static let shared = CompanionWebPushService()
    private nonisolated static let logger = Logger(subsystem: AppConstants.appID, category: "companion-push")

    @Published private(set) var subscriptionCount: Int = 0
    @Published private(set) var lastTestSummary: WebPushDispatchSummary?

    private let defaults: UserDefaults
    private let httpSender: WebPushHTTPSender
    private let authorizations = WebPushAuthorizationCache()
    private nonisolated(unsafe) var changeObserver: NSObjectProtocol?

    init(
        defaults: UserDefaults = .standard,
        httpSender: @escaping WebPushHTTPSender = { request in
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw URLError(.badServerResponse)
            }
            return (data, http)
        }
    ) {
        self.defaults = defaults
        self.httpSender = httpSender
        self.subscriptionCount = CompanionWebPushStore.subscriptions(defaults: defaults).count

        changeObserver = NotificationCenter.default.addObserver(
            forName: .companionPushStateChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshSubscriptionCount()
            }
        }
    }

    deinit {
        if let changeObserver {
            NotificationCenter.default.removeObserver(changeObserver)
        }
    }

    func refreshSubscriptionCount() {
        subscriptionCount = CompanionWebPushStore.subscriptions(defaults: defaults).count
    }

    private func subscriptionsForDelivery() -> [WebPushSubscription] {
        if defaults === UserDefaults.standard {
            guard !isRunningXCTest() else { return [] }
            // A file-based token can change without a UserDefaults notification.
            CompanionWebPushStore.updatePairingToken(CompanionServer.currentToken())
        }
        return CompanionWebPushStore.subscriptions(defaults: defaults)
    }

    func sendWorkstreamPush(
        title: String,
        body: String,
        workstreamID: UUID?,
        kind: DesktopNotificationKind
    ) async {
        // The notifier schedules delivery asynchronously. Recheck mute in case
        // the workstream was silenced before this task got to run.
        guard let workstreamID, kind == .waiting || kind == .error,
              defaults.bool(forKey: CompanionServer.enabledStorageKey),
              CompanionWebPushStore.isEnabled(defaults: defaults),
              !DesktopNotificationPreferences.mutedWorkstreamIDs(in: defaults).contains(workstreamID)
        else { return }
        let subs = subscriptionsForDelivery()
        guard !subs.isEmpty else { return }
        let message = WebPushMessage(title: title, body: body, workstreamID: workstreamID, kind: kind)
        _ = await send(message, to: subs)
    }

    /// The Mac can test all devices. The phone endpoint always supplies a target.
    func sendTestPush(targetEndpoint: String? = nil) async -> WebPushDispatchSummary {
        let subs = subscriptionsForDelivery().filter { sub in
            targetEndpoint == nil || sub.endpoint == targetEndpoint
        }
        guard !subs.isEmpty, CompanionWebPushStore.isEnabled(defaults: defaults) else {
            let error = subs.isEmpty
                ? NSLocalizedString("No subscribed devices found.", comment: "")
                : NSLocalizedString("Mobile push notifications are paused.", comment: "")
            let summary = WebPushDispatchSummary(delivered: 0, failed: 0, removedExpired: 0, lastError: error)
            lastTestSummary = summary
            return summary
        }
        let message = WebPushMessage(
            title: AppConstants.appName,
            body: NSLocalizedString("Mobile push notifications are working for your workstreams.", comment: "Test mobile push body"),
            workstreamID: nil,
            kind: .test
        )
        let summary = await send(message, to: subs)
        lastTestSummary = summary
        return summary
    }

    private func send(_ message: WebPushMessage, to subscriptions: [WebPushSubscription]) async -> WebPushDispatchSummary {
        let (summary, expired) = await Self.dispatch(
            message: message,
            subscriptions: subscriptions,
            privateKey: CompanionWebPushStore.loadOrCreateVAPIDPrivateKey(defaults: defaults),
            authorizations: authorizations,
            httpSender: httpSender
        )
        for sub in expired {
            CompanionWebPushStore.remove(endpoint: sub.endpoint, matching: sub, defaults: defaults)
        }
        if !expired.isEmpty { refreshSubscriptionCount() }
        return summary
    }

    private nonisolated static func dispatch(
        message: WebPushMessage,
        subscriptions: [WebPushSubscription],
        privateKey: P256.Signing.PrivateKey,
        authorizations: WebPushAuthorizationCache,
        httpSender: @escaping WebPushHTTPSender
    ) async -> (WebPushDispatchSummary, [WebPushSubscription]) {
        var delivered = 0
        var failed = 0
        var expired: [WebPushSubscription] = []
        var lastError: String?

        for sub in subscriptions {
            guard let url = sub.endpointURL,
                  let pubKey = sub.decodedPublicKey,
                  let auth = sub.decodedAuthSecret
            else {
                failed += 1
                lastError = NSLocalizedString("Invalid push subscription.", comment: "")
                continue
            }

            do {
                let encryptedBody = try WebPushCrypto.encryptPayload(
                    message.encoded(for: sub),
                    subscriberPublicKey: pubKey,
                    subscriberAuthSecret: auth
                )
                let authHeader = try await authorizations.header(for: url, privateKey: privateKey)

                var request = URLRequest(url: url)
                request.httpMethod = "POST"
                request.timeoutInterval = 15
                request.httpBody = encryptedBody
                request.setValue("aes128gcm", forHTTPHeaderField: "Content-Encoding")
                request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
                request.setValue(message.kind == .test ? "300" : "3600", forHTTPHeaderField: "TTL")
                request.setValue(message.urgency, forHTTPHeaderField: "Urgency")
                request.setValue(authHeader, forHTTPHeaderField: "Authorization")

                let (responseData, httpResponse) = try await httpSender(request)
                let code = httpResponse.statusCode

                if (200 ... 299).contains(code) {
                    delivered += 1
                } else {
                    failed += 1
                    // A key mismatch is permanent for this subscription. Other 403s
                    // can be transient (e.g. clock skew), so keep those endpoints.
                    let reason = (try? JSONDecoder().decode([String: String].self, from: responseData))?["reason"]
                    if code == 404 || code == 410 || (code == 403 && reason == "VapidPkHashMismatch") {
                        expired.append(sub)
                        lastError = NSLocalizedString("Subscription expired. Enable notifications again on the device.", comment: "")
                    } else {
                        lastError = String(format: NSLocalizedString("Push service returned HTTP %d.", comment: ""), code)
                    }
                    logger.warning("Mobile push failed with HTTP \(code, privacy: .public)")
                }
            } catch {
                failed += 1
                lastError = NSLocalizedString("Could not send the notification. Check your connection and try again.", comment: "")
                logger.warning("Mobile push error: \(error.localizedDescription, privacy: .private)")
            }
        }

        let summary = WebPushDispatchSummary(
            delivered: delivered,
            failed: failed,
            removedExpired: expired.count,
            lastError: lastError
        )
        return (summary, expired)
    }
}

extension Notification.Name {
    static let companionPushStateChanged = Notification.Name("dockyard.companionPushStateChanged")
}
