// ABOUTME: Verifies W3C Web Push (RFC 8291 aes128gcm + RFC 8292 VAPID), subscription storage, HTTP dispatch, and Companion push endpoints.

import CryptoKit
@testable import Dockyard
import FlyingFox
import XCTest

final class CompanionWebPushTests: XCTestCase {
    private var defaultsSuiteName: String!
    private var defaults: UserDefaults!

    private final class CapturedRequests: @unchecked Sendable {
        private let lock = NSLock()
        private var items: [URLRequest] = []
        func append(_ req: URLRequest) { lock.withLock { items.append(req) } }
        func all() -> [URLRequest] { lock.withLock { items } }
    }

    private func subscription(_ token: String, origin: String? = nil) -> WebPushSubscription {
        WebPushSubscription(
            endpoint: "https://web.push.apple.com/\(token)",
            p256dh: Base64URL.encode(P256.KeyAgreement.PrivateKey().publicKey.x963Representation),
            auth: Base64URL.encode(Data(repeating: 5, count: 16)),
            companionOrigin: origin
        )
    }

    override func setUp() {
        super.setUp()
        defaultsSuiteName = "dockyard.tests.webpush.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: defaultsSuiteName)!
        defaults.removePersistentDomain(forName: defaultsSuiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: defaultsSuiteName)
        defaults = nil
        defaultsSuiteName = nil
        super.tearDown()
    }

    func testRFC8291AppendixATestVectorExactMatch() throws {
        // Official IETF RFC 8291 Appendix A test vector
        let plaintext = Data("When I grow up, I want to be a watermelon".utf8)
        let uaPrivateRaw = try XCTUnwrap(Base64URL.decode("q1dXpw3UpT5VOmu_cf_v6ih07Aems3njxI-JWgLcM94"))
        let uaPrivate = try P256.KeyAgreement.PrivateKey(rawRepresentation: uaPrivateRaw)
        let uaPublicExpected = try XCTUnwrap(Base64URL.decode("BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4"))
        XCTAssertEqual(uaPrivate.publicKey.x963Representation, uaPublicExpected)

        let asPrivateRaw = try XCTUnwrap(Base64URL.decode("yfWPiYE-n46HLnH0KqZOF1fJJU3MYrct3AELtAQ-oRw"))
        let asPrivate = try P256.KeyAgreement.PrivateKey(rawRepresentation: asPrivateRaw)
        let authSecret = try XCTUnwrap(Base64URL.decode("BTBZMqHH6r4Tts7J_aSIgg"))
        let salt = try XCTUnwrap(Base64URL.decode("DGv6ra1nlYgDCS1FRnbzlw"))

        let encrypted = try WebPushCrypto.encryptPayload(
            plaintext,
            subscriberPublicKey: uaPublicExpected,
            subscriberAuthSecret: authSecret,
            ephemeralPrivateKey: asPrivate,
            salt: salt,
            recordSize: 4096
        )

        let expectedBody = try XCTUnwrap(Base64URL.decode(
            "DGv6ra1nlYgDCS1FRnbzlwAAEABBBP4z9KsN6nGRTbVYI_c7VJSPQTBtkgcy27mlmlMoZIIgDll6e3vCYLocInmYWAmS6TlzAC8wEqKK6PBru3jl7A_yl95bQpu6cVPTpK4Mqgkf1CXztLVBSt2Ks3oZwbuwXPXLWyouBWLVWGNWQexSgSxsj_Qulcy4a-fN"
        ))
        XCTAssertEqual(encrypted, expectedBody)

        let decrypted = try WebPushCrypto.decryptPayload(
            encrypted,
            subscriberPrivateKey: uaPrivate,
            subscriberAuthSecret: authSecret
        )
        XCTAssertEqual(decrypted, plaintext)
    }

    func testEncryptDecryptRoundTripWithFreshKeysAndNotificationJSON() throws {
        let subscriberPrivate = P256.KeyAgreement.PrivateKey()
        let authSecret = SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
        let payload = try JSONSerialization.data(withJSONObject: [
            "title": "Dockyard",
            "body": "Coding Agent finished in “notificacions”.",
            "workstreamId": UUID().uuidString.lowercased(),
            "kind": "completed",
            "url": "/#task/11111111-2222-4333-a444-000000000001",
        ])

        let encrypted = try WebPushCrypto.encryptPayload(
            payload,
            subscriberPublicKey: subscriberPrivate.publicKey.x963Representation,
            subscriberAuthSecret: authSecret
        )

        XCTAssertGreaterThan(encrypted.count, 86 + 16)
        let decrypted = try WebPushCrypto.decryptPayload(
            encrypted,
            subscriberPrivateKey: subscriberPrivate,
            subscriberAuthSecret: authSecret
        )
        XCTAssertEqual(decrypted, payload)
    }

    func testVAPIDAuthorizationHeaderSignsValidES256JWT() throws {
        let vapidPrivate = P256.Signing.PrivateKey()
        let endpoint = try XCTUnwrap(URL(string: "https://web.push.apple.com/QBSomeAppleEndpointToken"))
        let fixedNow = Date(timeIntervalSince1970: 1_800_000_000)

        let headerValue = try WebPushCrypto.makeVAPIDAuthorizationHeader(
            endpoint: endpoint,
            privateKey: vapidPrivate,
            now: fixedNow
        )

        XCTAssertTrue(headerValue.hasPrefix("vapid t="))
        let parts = headerValue.dropFirst("vapid ".count).components(separatedBy: ", ")
        XCTAssertEqual(parts.count, 2)
        let jwt = String(parts[0].dropFirst(2))
        let pubB64 = String(parts[1].dropFirst(2))

        XCTAssertEqual(Base64URL.decode(pubB64), vapidPrivate.publicKey.x963Representation)

        let segments = jwt.components(separatedBy: ".")
        XCTAssertEqual(segments.count, 3)

        let jwtHeaderData = try XCTUnwrap(Base64URL.decode(segments[0]))
        let jwtHeader = try JSONSerialization.jsonObject(with: jwtHeaderData) as? [String: String]
        XCTAssertEqual(jwtHeader?["alg"], "ES256")
        XCTAssertEqual(jwtHeader?["typ"], "JWT")

        let jwtPayloadData = try XCTUnwrap(Base64URL.decode(segments[1]))
        let jwtPayload = try JSONSerialization.jsonObject(with: jwtPayloadData) as? [String: Any]
        XCTAssertEqual(jwtPayload?["aud"] as? String, "https://web.push.apple.com")
        XCTAssertEqual(jwtPayload?["sub"] as? String, WebPushCrypto.defaultSubject)
        XCTAssertEqual(jwtPayload?["exp"] as? Int, Int(fixedNow.timeIntervalSince1970) + 12 * 3600)

        let sigData = try XCTUnwrap(Base64URL.decode(segments[2]))
        XCTAssertEqual(sigData.count, 64)
        let signature = try P256.Signing.ECDSASignature(rawRepresentation: sigData)
        let signingInput = Data("\(segments[0]).\(segments[1])".utf8)
        XCTAssertTrue(vapidPrivate.publicKey.isValidSignature(signature, for: signingInput))
    }

    func testStorePersistsVAPIDKeyValidatesAndDeduplicatesSubscriptions() {
        let key1 = CompanionWebPushStore.vapidPublicKeyBase64URL(defaults: defaults)
        let key2 = CompanionWebPushStore.vapidPublicKeyBase64URL(defaults: defaults)
        XCTAssertEqual(key1, key2)
        XCTAssertEqual(Base64URL.decode(key1)?.count, 65)

        let subscriberKey = P256.KeyAgreement.PrivateKey().publicKey.x963Representation
        let auth = SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }

        // Rejects insecure http endpoint
        let httpSub = WebPushSubscription(
            endpoint: "http://example.com/push",
            p256dh: Base64URL.encode(subscriberKey),
            auth: Base64URL.encode(auth)
        )
        XCTAssertNil(CompanionWebPushStore.upsert(httpSub, defaults: defaults))

        // Accepts valid https subscription and deduplicates updates by endpoint
        let validSub = WebPushSubscription(
            endpoint: "https://web.push.apple.com/token123",
            p256dh: Base64URL.encode(subscriberKey),
            auth: Base64URL.encode(auth),
            deviceLabel: "iPhone PWA"
        )
        XCTAssertEqual(CompanionWebPushStore.upsert(validSub, defaults: defaults)?.count, 1)
        XCTAssertEqual(CompanionWebPushStore.upsert(validSub, defaults: defaults)?.count, 1)
        XCTAssertTrue(CompanionWebPushStore.contains(endpoint: validSub.endpoint, defaults: defaults))

        CompanionWebPushStore.remove(endpoint: validSub.endpoint, defaults: defaults)
        XCTAssertTrue(CompanionWebPushStore.subscriptions(defaults: defaults).isEmpty)
    }

    @MainActor
    func testPushServiceDispatchesEncryptedRequestAndPrunes410ExpiredSubscriptions() async throws {
        let sub1Private = P256.KeyAgreement.PrivateKey()
        let sub1Auth = SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
        let sub2Private = P256.KeyAgreement.PrivateKey()
        let sub2Auth = SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }

        let activeEndpoint = "https://web.push.apple.com/active-device"
        let expiredEndpoint = "https://web.push.apple.com/expired-device"

        CompanionWebPushStore.upsert(
            WebPushSubscription(
                endpoint: activeEndpoint,
                p256dh: Base64URL.encode(sub1Private.publicKey.x963Representation),
                auth: Base64URL.encode(sub1Auth)
            ),
            defaults: defaults
        )
        CompanionWebPushStore.upsert(
            WebPushSubscription(
                endpoint: expiredEndpoint,
                p256dh: Base64URL.encode(sub2Private.publicKey.x963Representation),
                auth: Base64URL.encode(sub2Auth)
            ),
            defaults: defaults
        )

        let captured = CapturedRequests()

        let service = CompanionWebPushService(defaults: defaults) { request in
            captured.append(request)
            let status = (request.url?.absoluteString == expiredEndpoint) ? 410 : 201
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: status,
                httpVersion: "HTTP/1.1",
                headerFields: nil
            )!
            return (Data(), response)
        }

        let summary = await service.sendTestPush()
        XCTAssertEqual(summary.delivered, 1)
        XCTAssertEqual(summary.failed, 1)
        XCTAssertEqual(summary.removedExpired, 1)
        XCTAssertEqual(service.subscriptionCount, 1)
        XCTAssertTrue(CompanionWebPushStore.contains(endpoint: activeEndpoint, defaults: defaults))
        XCTAssertFalse(CompanionWebPushStore.contains(endpoint: expiredEndpoint, defaults: defaults))

        let activeRequest = try XCTUnwrap(captured.all().first(where: { $0.url?.absoluteString == activeEndpoint }))
        XCTAssertEqual(activeRequest.value(forHTTPHeaderField: "Content-Encoding"), "aes128gcm")
        XCTAssertEqual(activeRequest.value(forHTTPHeaderField: "Content-Type"), "application/octet-stream")
        XCTAssertEqual(activeRequest.value(forHTTPHeaderField: "Urgency"), "high")
        XCTAssertTrue(activeRequest.value(forHTTPHeaderField: "Authorization")?.hasPrefix("vapid t=") == true)

        let body = try XCTUnwrap(activeRequest.httpBody)
        let decrypted = try WebPushCrypto.decryptPayload(
            body,
            subscriberPrivateKey: sub1Private,
            subscriberAuthSecret: sub1Auth
        )
        let decodedJSON = try JSONSerialization.jsonObject(with: decrypted) as? [String: Any]
        XCTAssertEqual(decodedJSON?["kind"] as? String, "test")
        XCTAssertEqual(decodedJSON?["title"] as? String, AppConstants.appName)
    }

    func testPushEndpointsAuthValidationAndRoundTrip() async throws {
        let token = CompanionServer.currentToken()
        let subscriberKey = Base64URL.encode(P256.KeyAgreement.PrivateKey().publicKey.x963Representation)
        let auth = Base64URL.encode(SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) })
        let endpoint = "https://web.push.apple.com/test-\(UUID().uuidString)"

        // Unauthorized config rejected
        let unauthConfigReq = HTTPRequest(method: .GET, version: .http11, path: "/api/push/config", query: [], headers: [:], body: Data())
        XCTAssertEqual(CompanionServer.handlePushConfig(request: unauthConfigReq, defaults: defaults).statusCode, .unauthorized)

        // Authorized config returns VAPID public key
        let authConfigReq = HTTPRequest(
            method: .GET,
            version: .http11,
            path: "/api/push/config",
            query: [],
            headers: [.authorization: "Bearer \(token)"],
            body: Data()
        )
        let configRes = CompanionServer.handlePushConfig(request: authConfigReq, defaults: defaults)
        XCTAssertEqual(configRes.statusCode, .ok)
        let configData = try await configRes.bodyData
        let configJSON = try JSONSerialization.jsonObject(with: configData) as? [String: Any]
        XCTAssertEqual(configJSON?["subscriptionCount"] as? Int, 0)
        XCTAssertNotNil(configJSON?["vapidPublicKey"] as? String)

        // Subscribe valid device
        let subBody = try JSONSerialization.data(withJSONObject: [
            "endpoint": endpoint,
            "keys": ["p256dh": subscriberKey, "auth": auth],
            "deviceLabel": "iPhone PWA",
            "companionOrigin": "https://proxy.example.com",
        ])
        let subReq = HTTPRequest(
            method: .POST,
            version: .http11,
            path: "/api/push/subscribe",
            query: [],
            headers: [
                .authorization: "Bearer \(token)", .contentType: "application/json",
                HTTPHeader("Origin"): "https://companion.example.com:8443",
            ],
            body: subBody
        )
        let subRes = await CompanionServer.handlePushSubscribe(request: subReq, defaults: defaults)
        XCTAssertEqual(subRes.statusCode, .ok)
        let saved = CompanionWebPushStore.subscriptions(defaults: defaults)
        XCTAssertEqual(saved.count, 1)
        XCTAssertEqual(saved.first?.companionOrigin, "https://companion.example.com:8443")

        let proxied = HTTPRequest(
            method: .POST, version: .http11, path: "/api/push/subscribe", query: [],
            headers: [.authorization: "Bearer \(token)", .contentType: "application/json"], body: subBody
        )
        let proxyResponse = await CompanionServer.handlePushSubscribe(request: proxied, defaults: defaults)
        XCTAssertEqual(proxyResponse.statusCode, .ok)
        XCTAssertEqual(CompanionWebPushStore.subscriptions(defaults: defaults).first?.companionOrigin, "https://proxy.example.com")

        for phone in [endpoint, "https://web.push.apple.com/other"] {
            let req = HTTPRequest(
                method: .GET, version: .http11, path: "/api/push/config", query: [],
                headers: [.authorization: "Bearer \(token)", HTTPHeader("X-Dockyard-Push-Endpoint"): phone],
                body: Data()
            )
            let response = CompanionServer.handlePushConfig(request: req, defaults: defaults)
            XCTAssertEqual(response.headers[.cacheControl], "no-store")
            let data = try await response.bodyData
            let status = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            XCTAssertEqual(status?["subscribed"] as? Bool, phone == endpoint)
            XCTAssertFalse(String(decoding: data, as: UTF8.self).contains(endpoint))
        }

        // Unsubscribe removes device
        let unsubBody = try JSONSerialization.data(withJSONObject: ["endpoint": endpoint])
        let unsubReq = HTTPRequest(
            method: .POST,
            version: .http11,
            path: "/api/push/unsubscribe",
            query: [],
            headers: [.authorization: "Bearer \(token)", .contentType: "application/json"],
            body: unsubBody
        )
        let unsubRes = await CompanionServer.handlePushUnsubscribe(request: unsubReq, defaults: defaults)
        XCTAssertEqual(unsubRes.statusCode, .ok)
        XCTAssertTrue(CompanionWebPushStore.subscriptions(defaults: defaults).isEmpty)
    }

    func testVAPIDReuseIsScopedToOriginSigningKeyAndTime() async throws {
        let cache = WebPushAuthorizationCache()
        let key = P256.Signing.PrivateKey()
        let first = try XCTUnwrap(URL(string: "https://web.push.apple.com/first"))
        let second = try XCTUnwrap(URL(string: "https://web.push.apple.com:443/second"))
        let other = try XCTUnwrap(URL(string: "https://push.example.com/other"))
        let now = Date()
        let original = try await cache.header(for: first, privateKey: key, now: now)
        let reused = try await cache.header(for: second, privateKey: key, now: now.addingTimeInterval(3599))
        let differentOrigin = try await cache.header(for: other, privateKey: key, now: now)
        let differentKey = try await cache.header(for: first, privateKey: P256.Signing.PrivateKey(), now: now)
        let refreshed = try await cache.header(for: first, privateKey: key, now: now.addingTimeInterval(3600))
        XCTAssertEqual(reused, original)
        XCTAssertNotEqual(differentOrigin, original)
        XCTAssertNotEqual(differentKey, original)
        XCTAssertNotEqual(refreshed, original)
    }

    func testOnlyBareHTTPSOriginsCanBecomeNotificationDestinations() {
        for origin in ["http://phone.test", "https://user@phone.test", "https://phone.test/?token=dy_secret",
                       "https://phone.test/workstream", "https://phone.test/#task", "null", "//phone.test"] {
            XCTAssertNil(subscription("test", origin: origin).companionOrigin, origin)
        }
        XCTAssertEqual(subscription("test", origin: "https://PHONE.test:443/").companionOrigin, "https://phone.test")
        var invalidKey = subscription("invalid")
        invalidKey.p256dh = Base64URL.encode(Data(repeating: 4, count: 65))
        XCTAssertNil(CompanionWebPushStore.upsert(invalidKey, defaults: defaults))
    }

    func testTokenRotationRevokesPhonesButLateExpiryCannotRemoveRenewal() {
        let first = subscription("phone")
        CompanionWebPushStore.upsert(first, defaults: defaults)
        CompanionWebPushStore.updatePairingToken("old", defaults: defaults)
        XCTAssertEqual(CompanionWebPushStore.subscriptions(defaults: defaults), [first])
        let renewed = subscription("phone")
        CompanionWebPushStore.upsert(renewed, defaults: defaults)
        CompanionWebPushStore.remove(endpoint: first.endpoint, matching: first, defaults: defaults)
        CompanionWebPushStore.updatePairingToken("old", defaults: defaults)
        XCTAssertEqual(CompanionWebPushStore.subscriptions(defaults: defaults).first?.auth, renewed.auth)
        XCTAssertEqual(CompanionWebPushStore.subscriptions(defaults: defaults).first?.p256dh, renewed.p256dh)
        CompanionWebPushStore.updatePairingToken("new", defaults: defaults)
        XCTAssertTrue(CompanionWebPushStore.subscriptions(defaults: defaults).isEmpty)
    }

    @MainActor
    func testWorkstreamPushEncryptsBothIOSFormatsAndRespectsPauses() async throws {
        let phone = P256.KeyAgreement.PrivateKey()
        var sub = subscription("device", origin: "https://companion.example.com:8443")
        sub.p256dh = Base64URL.encode(phone.publicKey.x963Representation)
        CompanionWebPushStore.upsert(sub, defaults: defaults)
        let captured = CapturedRequests()
        let service = CompanionWebPushService(defaults: defaults) { request in
            captured.append(request)
            return (Data(), HTTPURLResponse(url: request.url!, statusCode: 201, httpVersion: nil, headerFields: nil)!)
        }
        let id = UUID()
        let body = String(repeating: "Atenció 🧑🏽‍💻", count: 1000)
        func send() async {
            await service.sendWorkstreamPush(title: "Dockyard", body: body, workstreamID: id, kind: .waiting)
        }
        defaults.set(false, forKey: CompanionServer.enabledStorageKey)
        await send()
        defaults.set(true, forKey: CompanionServer.enabledStorageKey)
        CompanionWebPushStore.setEnabled(false, defaults: defaults)
        await send()
        _ = await service.sendTestPush()
        XCTAssertTrue(captured.all().isEmpty)

        CompanionWebPushStore.setEnabled(true, defaults: defaults)
        for kind in [DesktopNotificationKind.completed, .terminal, .test] {
            await service.sendWorkstreamPush(title: "Dockyard", body: body, workstreamID: id, kind: kind)
        }
        await service.sendWorkstreamPush(title: "Dockyard", body: body, workstreamID: nil, kind: .waiting)
        DesktopNotificationPreferences.saveMutedWorkstreamIDs([id], in: defaults)
        await send()
        await service.sendWorkstreamPush(title: "Dockyard", body: body, workstreamID: id, kind: .error)
        XCTAssertTrue(captured.all().isEmpty, "A muted or routine event must not reach the sender")
        DesktopNotificationPreferences.saveMutedWorkstreamIDs([], in: defaults)
        await send()
        let req = try XCTUnwrap(captured.all().first)
        XCTAssertEqual(req.httpMethod, "POST")
        XCTAssertEqual(req.value(forHTTPHeaderField: "Urgency"), "high")
        XCTAssertEqual(req.value(forHTTPHeaderField: "TTL"), "3600")
        let encrypted = try XCTUnwrap(req.httpBody)
        XCTAssertLessThanOrEqual(encrypted.count, 4096)
        let decrypted = try WebPushCrypto.decryptPayload(
            encrypted, subscriberPrivateKey: phone, subscriberAuthSecret: try XCTUnwrap(sub.decodedAuthSecret)
        )
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: decrypted) as? [String: Any])
        let path = "/#task/\(id.uuidString.lowercased())"
        XCTAssertEqual(json["url"] as? String, path)
        XCTAssertEqual(json["workstreamId"] as? String, id.uuidString.lowercased())
        XCTAssertEqual(json["kind"] as? String, "waiting")
        XCTAssertEqual(json["web_push"] as? Int, 8030)
        let notification = try XCTUnwrap(json["notification"] as? [String: String])
        XCTAssertEqual(notification["navigate"], "https://companion.example.com:8443" + path)
        XCTAssertEqual(notification["title"], "Dockyard")
        XCTAssertEqual(notification["body"], json["body"] as? String)
        XCTAssertTrue(try XCTUnwrap(notification["body"]).hasSuffix("…"))
        XCTAssertEqual(notification["tag"], "dockyard-" + id.uuidString.lowercased())
    }

    @MainActor
    func testPhoneTestRequiresAuthenticationAndAnExplicitRegisteredTarget() async throws {
        let sub = subscription("target")
        CompanionWebPushStore.upsert(sub, defaults: defaults)
        CompanionWebPushStore.upsert(subscription("other"), defaults: defaults)
        let captured = CapturedRequests()
        let service = CompanionWebPushService(defaults: defaults) { request in
            captured.append(request)
            return (Data(), HTTPURLResponse(url: request.url!, statusCode: 201, httpVersion: nil, headerFields: nil)!)
        }
        func request(_ body: String, authenticated: Bool = true) async -> HTTPResponse {
            let req = HTTPRequest(
                method: .POST, version: .http11, path: "/api/push/test", query: [],
                headers: authenticated ? [.authorization: "Bearer \(CompanionServer.currentToken())"] : [:],
                body: Data(body.utf8)
            )
            return await CompanionServer.handlePushTest(request: req, service: service)
        }
        let valid = #"{"endpoint":"\#(sub.endpoint)"}"#
        let denied = await request(valid, authenticated: false)
        XCTAssertEqual(denied.statusCode, .unauthorized)
        for body in ["", "{}", "invalid", #"{"endpoint":" "}"#] {
            let response = await request(body)
            XCTAssertEqual(response.statusCode, .badRequest)
        }
        _ = await request(#"{"endpoint":"https://web.push.apple.com/unknown"}"#)
        XCTAssertTrue(captured.all().isEmpty)
        let response = await request(valid)
        let data = try await response.bodyData
        let result = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        XCTAssertEqual(result?["ok"] as? Bool, true)
        XCTAssertEqual(captured.all().compactMap { $0.url?.absoluteString }, [sub.endpoint])
    }

    @MainActor
    func testAppleKeyMismatchRequiresResubscriptionButTransientFailuresDoNot() async {
        for (code, reason, expired) in [(403, "BadJwtToken", false), (429, "TooManyRequests", false),
                                       (403, "VapidPkHashMismatch", true), (404, "BadPath", true)] {
            let sub = subscription("device")
            CompanionWebPushStore.upsert(sub, defaults: defaults)
            let service = CompanionWebPushService(defaults: defaults) { request in
                let data = Data(#"{"reason":"\#(reason)"}"#.utf8)
                return (data, HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!)
            }
            let summary = await service.sendTestPush(targetEndpoint: sub.endpoint)
            XCTAssertEqual(summary.removedExpired, expired ? 1 : 0)
            XCTAssertEqual(CompanionWebPushStore.contains(endpoint: sub.endpoint, defaults: defaults), !expired)
        }
    }
}
