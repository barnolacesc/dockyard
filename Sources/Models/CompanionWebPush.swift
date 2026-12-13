// ABOUTME: Standards-compliant W3C Web Push (RFC 8292 VAPID + RFC 8291 aes128gcm) implementation using CryptoKit.
// ABOUTME: Enables self-hosted iOS 16.4+ PWA and browser push notifications directly from Dockyard Mac with zero cloud dependencies.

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

    /// Generates an RFC 8292 `Authorization: vapid t=<jwt>, k=<pub>` header for the push endpoint's origin.
    static func makeVAPIDAuthorizationHeader(
        endpoint: URL,
        privateKey: P256.Signing.PrivateKey,
        subject: String = defaultSubject,
        now: Date = Date(),
        ttlSeconds: TimeInterval = 12 * 3600
    ) throws -> String {
        guard let scheme = endpoint.scheme?.lowercased(),
              scheme == "https",
              let host = endpoint.host, !host.isEmpty
        else {
            throw WebPushCryptoError.invalidEndpointURL
        }

        let audience: String
        if let port = endpoint.port, port != 443 {
            audience = "\(scheme)://\(host):\(port)"
        } else {
            audience = "\(scheme)://\(host)"
        }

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

// MARK: - Subscription Model & Store

struct WebPushSubscription: Codable, Identifiable, Equatable, Sendable {
    var id: String
    var endpoint: String
    var p256dh: String
    var auth: String
    var deviceLabel: String?
    var createdAt: Date
    var lastUsedAt: Date

    init(
        endpoint: String,
        p256dh: String,
        auth: String,
        deviceLabel: String? = nil,
        createdAt: Date = Date(),
        lastUsedAt: Date = Date()
    ) {
        self.id = Base64URL.encode(Data(SHA256.hash(data: Data(endpoint.utf8)).prefix(12)))
        self.endpoint = endpoint
        self.p256dh = p256dh
        self.auth = auth
        self.deviceLabel = deviceLabel
        self.createdAt = createdAt
        self.lastUsedAt = lastUsedAt
    }

    var endpointURL: URL? {
        guard let url = URL(string: endpoint),
              let scheme = url.scheme?.lowercased(),
              scheme == "https",
              let host = url.host, !host.isEmpty
        else {
            return nil
        }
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
        lock.withLock {
            guard let data = defaults.data(forKey: subscriptionsStorageKey),
                  let decoded = try? JSONDecoder().decode([WebPushSubscription].self, from: data)
            else {
                return []
            }
            return decoded.filter(\.isValid)
        }
    }

    @discardableResult
    static func upsert(_ subscription: WebPushSubscription, defaults: UserDefaults = .standard) -> [WebPushSubscription]? {
        guard subscription.isValid else { return nil }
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
    static func remove(endpoint: String, defaults: UserDefaults = .standard) -> [WebPushSubscription] {
        let updated: [WebPushSubscription] = lock.withLock {
            var list = loadUnlocked(defaults: defaults)
            list.removeAll { $0.endpoint == endpoint }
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

struct WebPushDispatchSummary: Equatable, Sendable {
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

    /// Sends a Web Push notification for a workstream event if mobile push is enabled and devices are subscribed.
    func sendWorkstreamPush(
        title: String,
        body: String,
        workstreamID: UUID?,
        kind: DesktopNotificationKind,
        tag: String? = nil
    ) {
        guard !isRunningXCTest() || defaults != .standard else { return }
        guard CompanionWebPushStore.isEnabled(defaults: defaults) else { return }
        let subs = CompanionWebPushStore.subscriptions(defaults: defaults)
        guard !subs.isEmpty else { return }

        let urgency = (kind == .waiting || kind == .error) ? "high" : "normal"
        let urlPath = workstreamID.map { "/#task-\($0.uuidString.lowercased())" } ?? "/"
        var payloadDict: [String: Any] = [
            "title": title,
            "body": body,
            "kind": kindString(kind),
            "url": urlPath,
            "tag": tag ?? workstreamID.map { "dockyard-\($0.uuidString.lowercased())" } ?? "dockyard-alert",
        ]
        if let workstreamID {
            payloadDict["workstreamId"] = workstreamID.uuidString.lowercased()
        }

        guard let payloadData = try? JSONSerialization.data(withJSONObject: payloadDict) else { return }
        let privateKey = CompanionWebPushStore.loadOrCreateVAPIDPrivateKey(defaults: defaults)
        let sender = httpSender

        Task { @MainActor [weak self] in
            let (_, expiredEndpoints) = await Task.detached(priority: .utility) {
                await Self.dispatch(
                    payloadData: payloadData,
                    subscriptions: subs,
                    privateKey: privateKey,
                    urgency: urgency,
                    ttl: 3600,
                    httpSender: sender
                )
            }.value
            guard let self else { return }
            for endpoint in expiredEndpoints {
                CompanionWebPushStore.remove(endpoint: endpoint, defaults: self.defaults)
            }
            if !expiredEndpoints.isEmpty {
                self.refreshSubscriptionCount()
            }
        }
    }

    /// Sends a test push notification to a specific endpoint (or all subscribed devices) and returns the delivery summary.
    func sendTestPush(targetEndpoint: String? = nil) async -> WebPushDispatchSummary {
        var subs = CompanionWebPushStore.subscriptions(defaults: defaults)
        if let targetEndpoint, !targetEndpoint.isEmpty {
            subs = subs.filter { $0.endpoint == targetEndpoint }
        }
        guard !subs.isEmpty else {
            let empty = WebPushDispatchSummary(delivered: 0, failed: 0, removedExpired: 0, lastError: "No subscribed devices found.")
            lastTestSummary = empty
            return empty
        }

        let payloadDict: [String: Any] = [
            "title": AppConstants.appName,
            "body": NSLocalizedString("Mobile push notifications are working for your workstreams.", comment: "Test mobile push body"),
            "kind": "test",
            "url": "/",
            "tag": "dockyard-test",
        ]
        guard let payloadData = try? JSONSerialization.data(withJSONObject: payloadDict) else {
            let err = WebPushDispatchSummary(delivered: 0, failed: subs.count, removedExpired: 0, lastError: "Failed to encode payload.")
            lastTestSummary = err
            return err
        }

        let privateKey = CompanionWebPushStore.loadOrCreateVAPIDPrivateKey(defaults: defaults)
        let sender = httpSender
        let (summary, expiredEndpoints) = await Task.detached(priority: .userInitiated) {
            await Self.dispatch(
                payloadData: payloadData,
                subscriptions: subs,
                privateKey: privateKey,
                urgency: "high",
                ttl: 300,
                httpSender: sender
            )
        }.value

        for endpoint in expiredEndpoints {
            CompanionWebPushStore.remove(endpoint: endpoint, defaults: defaults)
        }
        refreshSubscriptionCount()
        lastTestSummary = summary
        return summary
    }

    private nonisolated static func dispatch(
        payloadData: Data,
        subscriptions: [WebPushSubscription],
        privateKey: P256.Signing.PrivateKey,
        urgency: String,
        ttl: Int,
        httpSender: @escaping WebPushHTTPSender
    ) async -> (WebPushDispatchSummary, [String]) {
        var delivered = 0
        var failed = 0
        var expiredEndpoints: [String] = []
        var lastError: String?

        for sub in subscriptions {
            guard let url = sub.endpointURL,
                  let pubKey = sub.decodedPublicKey,
                  let auth = sub.decodedAuthSecret
            else {
                failed += 1
                lastError = "Invalid subscription."
                continue
            }

            do {
                let encryptedBody = try WebPushCrypto.encryptPayload(
                    payloadData,
                    subscriberPublicKey: pubKey,
                    subscriberAuthSecret: auth
                )
                let authHeader = try WebPushCrypto.makeVAPIDAuthorizationHeader(
                    endpoint: url,
                    privateKey: privateKey
                )

                var request = URLRequest(url: url)
                request.httpMethod = "POST"
                request.timeoutInterval = 15
                request.httpBody = encryptedBody
                request.setValue("aes128gcm", forHTTPHeaderField: "Content-Encoding")
                request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
                request.setValue(String(ttl), forHTTPHeaderField: "TTL")
                request.setValue(urgency, forHTTPHeaderField: "Urgency")
                request.setValue(authHeader, forHTTPHeaderField: "Authorization")

                let (responseData, httpResponse) = try await httpSender(request)
                let code = httpResponse.statusCode

                if (200 ... 299).contains(code) {
                    delivered += 1
                } else if code == 404 || code == 410 {
                    expiredEndpoints.append(sub.endpoint)
                    failed += 1
                    lastError = "Subscription expired (HTTP \(code)) and was removed."
                    logger.info("Removed expired mobile push subscription (HTTP \(code, privacy: .public))")
                } else {
                    failed += 1
                    let snippet = String(data: responseData.prefix(200), encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    lastError = snippet.isEmpty ? "Push service returned HTTP \(code)." : "HTTP \(code): \(snippet)"
                    logger.warning("Mobile push failed with HTTP \(code, privacy: .public): \(snippet, privacy: .public)")
                }
            } catch {
                failed += 1
                lastError = error.localizedDescription
                logger.warning("Mobile push error: \(error.localizedDescription, privacy: .public)")
            }
        }

        let summary = WebPushDispatchSummary(
            delivered: delivered,
            failed: failed,
            removedExpired: expiredEndpoints.count,
            lastError: lastError
        )
        return (summary, expiredEndpoints)
    }

    private func kindString(_ kind: DesktopNotificationKind) -> String {
        switch kind {
        case .waiting: "waiting"
        case .completed: "completed"
        case .error: "error"
        case .terminal: "terminal"
        case .test: "test"
        }
    }
}

extension Notification.Name {
    static let companionPushStateChanged = Notification.Name("dockyard.companionPushStateChanged")
}
