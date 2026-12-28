// ABOUTME: Exercises the actual Companion preview, HTTP handoff boundary and local Mac decisions.
// ABOUTME: Every identity, clock, surface and input sink belongs to the test. No live server or browser.

@testable import Dockyard
import FlyingFox
import os
import XCTest

@MainActor
final class CompanionBrowserControlTests: XCTestCase {
    private typealias Control = CompanionBrowserControl

    @MainActor
    private final class Fixture {
        let id = UUID()
        let surfaceID = UUID()
        let token = "test-credential"
        let target: AgentBrowserTarget
        let live: OSAllocatedUnfairLock<AgentBrowserTarget?>
        var auth: BrowserControlAuthorization
        var online = true
        var elapsed = Duration.zero
        var limits = Control.Machine.Limits()
        var beforeDispatch: (() async throws -> Void)?
        var dispatched: [AgentBrowserInput.Kind] = []
        var acknowledge = true
        var now: ContinuousClock.Instant {
            .now + elapsed
        }

        init() {
            auth = CompanionServer.browserAuthorization(token)
            target = AgentBrowserTarget(
                source: AgentBrowserSource(workstreamID: id, surfaceID: surfaceID, executable: "/test"),
                client: .init(pid: 123, tty: "/dev/ttys012", startedAt: .distantPast, previewPort: 44141),
                browserKey: "987-1", daemonPID: 987, debugPort: 60001, tabID: 1,
                targetID: "ABCDEF0123456789ABCDEF0123456789",
                destination: AgentBrowserTarget.destinationID("http://localhost:44141/private")
            )
            live = OSAllocatedUnfairLock(initialState: target)
        }

        lazy var control = Control(
            limits: limits, now: { [unowned self] in now }, automaticMonitoring: false,
            authorization: { [unowned self] in auth },
            resolve: { [live] _ in
                guard let target = live.withLock({ $0 }) else { throw BrowserPreviewError.changed }
                return target
            },
            prepare: { [unowned self] _, _, operation in
                try await prepare(operation.kind)
            },
            source: { [unowned self] id in
                guard online, id == self.id else { throw BrowserPreviewError.notOpen }
                return target.source
            }
        )

        func prepare(_ kind: AgentBrowserInput.Kind) async throws -> AgentBrowserInput.Prepared {
            let action = beforeDispatch
            beforeDispatch = nil
            try await action?()
            return { [unowned self] complete in
                dispatched.append(kind)
                complete(acknowledge)
            }
        }

        func proof(entry: Int = 1) -> AgentBrowserCapture.Proof {
            .init(
                entry: .init(id: entry, url: "http://localhost:44141/private", transitionType: "link"),
                digest: Data([2]), width: 800, height: 600
            )
        }

        func bind(client: UUID? = nil, entry: Int = 1, started: ContinuousClock.Instant? = nil) -> Control.Binding? {
            let frame = CompanionBrowserPreview.Frame(
                workstreamId: id.uuidString.lowercased(), capturedAt: Date(), expiresAt: Date().addingTimeInterval(30),
                port: 44141, milestones: [.link], jpeg: Data([1])
            )
            return control.bind(
                .init(frame: frame, target: target, proof: proof(entry: entry)), started: started ?? now,
                client: client, auth: auth
            )
        }

        func request() async throws -> UUID {
            let frame = try XCTUnwrap(bind()?.frameID)
            let pending = try await control.request(id, frameID: frame, auth: auth)
            return try XCTUnwrap(pending.clientID)
        }

        func grant() async throws -> UUID {
            let client = try await request()
            try await control.decide(.approve, notice: XCTUnwrap(control.notices[id]))
            return client
        }

        func scroll(_ client: UUID, _ frame: UUID) async throws -> Control.Status {
            try await control.perform(
                .init(kind: .scrollDown, x: nil, y: nil), in: id, frameID: frame, client: client, auth: auth
            )
        }

        func headers(body: Data) -> HTTPHeaders {
            [
                .authorization: "Bearer \(token)", .contentType: "application/json",
                HTTPHeader("Content-Length"): String(body.count), HTTPHeader("Origin"): "https://companion.test",
                HTTPHeader("Host"): "companion.test", HTTPHeader("Sec-Fetch-Site"): "same-origin",
                CompanionServer.browserControlHeader: "1",
            ]
        }

        func post(
            _ body: [String: Any], client: UUID? = nil, change: (inout HTTPHeaders) -> Void = { _ in }
        ) async throws -> HTTPResponse {
            let data = try JSONSerialization.data(withJSONObject: body)
            var headers = headers(body: data)
            if let client { headers[CompanionServer.browserClientHeader] = client.uuidString }
            change(&headers)
            let request = HTTPRequest(
                method: .POST, version: .http11, path: "/api/workstreams/\(id)/browser-control",
                query: [], headers: headers, body: HTTPBodySequence(data: data)
            )
            return await CompanionServer.handleBrowserControl(request: request, control: control, token: { [token] in token })
        }

        func decoded(_ response: HTTPResponse) async throws -> Control.Status {
            XCTAssertEqual(response.statusCode, .ok)
            XCTAssertEqual(response.headers[.cacheControl], "private, no-store")
            let data = try await response.bodyData
            return try JSONDecoder().decode(Control.Status.self, from: data)
        }
    }

    func testAuthenticatedPreviewToApprovalInputAndHandBackThroughHTTP() async throws {
        let f = Fixture()
        let target = f.target, proof = f.proof()
        let preview = CompanionBrowserPreview(resolve: { _ in target }, read: { _ in
            AgentBrowserCapture(capturedAt: Date(), jpeg: Data([1]), milestones: [.link], proof: proof)
        }) { _ in target.source }
        let request = HTTPRequest(
            method: .GET, version: .http11, path: "/api/workstreams/\(f.id)/browser-preview", query: [],
            headers: [
                .authorization: "Bearer test-credential", HTTPHeader("X-Dockyard-Preview"): "1",
                CompanionServer.browserControlHeader: "1",
            ], body: Data()
        )
        let response = await CompanionServer.handleBrowserPreview(
            request: request, preview: preview, control: f.control, token: { "test-credential" }
        )
        let frame = try XCTUnwrap(response.headers[HTTPHeader("X-Dockyard-Browser-Frame")])
        XCTAssertNil(response.headers[CompanionServer.browserClientHeader])
        XCTAssertTrue(f.control.notices.isEmpty)
        let pixels = try await response.bodyData
        XCTAssertFalse(String(decoding: pixels, as: UTF8.self).contains(frame))

        let pending = try await f.decoded(f.post(["action": "request", "frameID": frame]))
        let client = try XCTUnwrap(pending.clientID)
        let notice = try XCTUnwrap(f.control.notices[f.id])
        XCTAssertEqual(pending.owner, "agent")
        XCTAssertEqual(pending.phase, "pending")
        XCTAssertEqual(pending.code, notice.code)
        XCTAssertEqual(notice.request.clientID, client)
        XCTAssertFalse(f.control.blocksInput(workstreamID: f.id, surfaceID: f.surfaceID))
        let early = try await f.post(["action": "tap", "frameID": frame, "x": 0.3, "y": 0.5], client: client)
        XCTAssertEqual(early.statusCode, .conflict)
        try await f.control.decide(.approve, notice: notice)
        let active = try await f.decoded(f.post(["action": "status"], client: client))
        XCTAssertEqual(active.owner, "user")
        XCTAssertTrue(f.control.blocksInput(workstreamID: f.id, surfaceID: f.surfaceID))
        XCTAssertFalse(f.control.blocksInput(workstreamID: f.id, surfaceID: UUID()))
        XCTAssertFalse(f.control.blocksInput(workstreamID: UUID(), surfaceID: f.surfaceID))
        XCTAssertNil(active.clientID)
        let oldFrame = try await f.post(["action": "scrollUp", "frameID": frame], client: client)
        XCTAssertEqual(oldFrame.statusCode, .conflict)
        XCTAssertTrue(f.dispatched.isEmpty)

        let fresh = try XCTUnwrap(f.bind(client: client)?.frameID)
        let tap: [String: Any] = ["action": "tap", "frameID": fresh.uuidString, "x": 0.5, "y": 0.25]
        let sent = try await f.decoded(f.post(tap, client: client))
        XCTAssertEqual(sent.remaining, 19)
        let duplicate = try await f.post(tap, client: client)
        XCTAssertEqual(duplicate.statusCode, .conflict)
        XCTAssertEqual(f.dispatched, [.tap])
        let old = try JSONSerialization.jsonObject(with: JSONEncoder().encode(XCTUnwrap(active.command)))
        let stale = try await f.post(["action": "handBack", "command": old], client: client)
        XCTAssertEqual(stale.statusCode, .conflict)
        let command = try JSONSerialization.jsonObject(with: JSONEncoder().encode(XCTUnwrap(sent.command)))
        let returned = try await f.decoded(f.post(["action": "handBack", "command": command], client: client))
        XCTAssertEqual(returned.owner, "agent")
        XCTAssertEqual(returned.reason, "returned")
        XCTAssertFalse(f.control.blocksInput(workstreamID: f.id, surfaceID: f.surfaceID))
        XCTAssertTrue(f.control.notices.isEmpty)
        let replay = try await f.post(["action": "handBack", "command": command], client: client)
        XCTAssertEqual(replay.statusCode, .conflict)
    }

    func testRejectsCookieOnlyCrossOriginOversizeAndRemoteApprovalBeforeAnyRequest() async throws {
        let f = Fixture()
        let frame = try XCTUnwrap(f.bind()?.frameID)
        let payload = ["action": "request", "frameID": frame.uuidString]
        let cookieOnly = try await f.post(payload) { headers in
            headers[.authorization] = nil
            headers[.cookie] = "dockyard_token=test-credential"
        }
        XCTAssertEqual(cookieOnly.statusCode, .unauthorized)
        for (key, value) in [
            ("Origin", nil), ("Origin", "null"), ("Origin", "https://companion.test.evil"),
            ("Origin", "https://companion.test/another"), ("Sec-Fetch-Site", "cross-site"),
            ("X-Dockyard-Control", nil), ("Content-Length", "65536"), ("Content-Type", "text/plain"),
        ] as [(String, String?)] {
            let response = try await f.post(payload) { $0[HTTPHeader(key)] = value }
            XCTAssertEqual(response.statusCode, .badRequest, key)
        }
        for action in ["approve", "deny", "reclaim", "navigate", "evaluate", "type"] {
            let response = try await f.post(["action": action])
            XCTAssertEqual(response.statusCode, .badRequest)
        }
        let chosenClient = try await f.post(payload, client: UUID())
        XCTAssertEqual(chosenClient.statusCode, .conflict)
        for field in ["clientID", "targetID", "url", "approve"] {
            let extra = try await f.post(payload.merging([field: "untrusted"]) { _, value in value })
            XCTAssertEqual(extra.statusCode, .badRequest)
        }
        XCTAssertTrue(f.control.notices.isEmpty)
        XCTAssertTrue(f.dispatched.isEmpty)
        var proxy = f.headers(body: Data())
        proxy[HTTPHeader("Host")] = "127.0.0.1:7890"
        XCTAssertTrue(CompanionServer.validBrowserOrigin(proxy, customBaseURL: "https://companion.test"))
        XCTAssertFalse(CompanionServer.validBrowserOrigin(proxy, customBaseURL: "https://another.test"))
    }

    func testRivalCannotSeeSecretsOrUseTheApprovedPhonesReceipt() async throws {
        let f = Fixture()
        let client = try await f.grant()
        let observer = try f.control.status(f.id, client: nil, auth: f.auth)
        XCTAssertEqual(observer.owner, "user")
        XCTAssertNil(observer.clientID)
        XCTAssertNil(observer.command)
        XCTAssertNil(observer.code)
        let current = try f.control.status(f.id, client: client, auth: f.auth)
        let frame = try XCTUnwrap(f.bind(client: client)?.frameID)
        XCTAssertNil(f.bind()?.frameID)
        let rival = UUID()
        XCTAssertThrowsError(try f.control.handBack(f.id, client: rival, command: XCTUnwrap(current.command), auth: f.auth))
        await reject(.revoked) { try await f.scroll(rival, frame) }
        await reject(.busy) { try await f.control.request(f.id, frameID: frame, auth: f.auth) }
        let stillValid = try await f.scroll(client, frame)
        XCTAssertEqual(stillValid.remaining, 19)
        XCTAssertEqual(f.dispatched, [.scrollDown])
    }

    func testMacDenialAndTakeBackInvalidateThePhoneWithoutReusingApproval() async throws {
        let f = Fixture()
        let client = try await f.request()
        let notice = try XCTUnwrap(f.control.notices[f.id])
        try await f.control.decide(.deny, notice: notice)
        XCTAssertEqual(try f.control.status(f.id, client: client, auth: f.auth).reason, "denied")
        let next = try await f.grant()
        XCTAssertNotEqual(client, next)
        XCTAssertThrowsError(try f.control.status(f.id, client: client, auth: f.auth))
        let frame = try XCTUnwrap(f.bind(client: next)?.frameID)
        await reject(.revoked) { try await f.scroll(client, frame) }
        try await f.control.decide(.reclaim, notice: XCTUnwrap(f.control.notices[f.id]))
        await reject(.revoked) { try await f.scroll(next, frame) }
        XCTAssertEqual(try f.control.status(f.id, client: next, auth: f.auth).reason, "reclaimed")
        XCTAssertTrue(f.dispatched.isEmpty)
    }

    func testFinalDispatchRejectsRacingCredentialTargetSurfaceAndConsentChanges() async throws {
        for scenario in ["token", "target", "destination", "surface", "reclaim", "teardown", "disconnect"] {
            let f = Fixture()
            let client = try await f.grant()
            let frame = try XCTUnwrap(f.bind(client: client)?.frameID)
            f.beforeDispatch = {
                switch scenario {
                case "token": f.auth = CompanionServer.browserAuthorization("changed")
                case "target", "destination":
                    let prior = f.target
                    f.live.withLock {
                        $0 = AgentBrowserTarget(
                            source: prior.source, client: prior.client, browserKey: prior.browserKey,
                            daemonPID: prior.daemonPID, debugPort: prior.debugPort, tabID: prior.tabID,
                            targetID: scenario == "target" ? "11111111111111111111111111111111" : prior.targetID,
                            destination: scenario == "target" ? prior.destination :
                                AgentBrowserTarget.destinationID("http://localhost:44141/other")
                        )
                    }
                case "surface": f.online = false
                case "reclaim": try await f.control.decide(.reclaim, notice: XCTUnwrap(f.control.notices[f.id]))
                case "teardown": f.control.invalidate(workstreamID: f.id, surfaceID: f.surfaceID)
                default: f.elapsed += .seconds(12)
                }
            }
            await reject(["target", "destination", "surface"].contains(scenario) ? .changed : .revoked) {
                try await f.scroll(client, frame)
            }
            XCTAssertTrue(f.dispatched.isEmpty, scenario)
            XCTAssertTrue(f.control.notices.isEmpty, scenario)
        }
    }

    func testExpiredOrSupersededFramesCannotBeUsedEvenInTheSameTab() async throws {
        let f = Fixture()
        let client = try await f.grant()
        let old = try XCTUnwrap(f.bind(client: client)?.frameID)
        let fresh = try XCTUnwrap(f.bind(client: client)?.frameID)
        await reject(.staleFrame) { try await f.scroll(client, old) }
        f.beforeDispatch = {
            f.elapsed += .seconds(9)
            _ = try f.control.status(f.id, client: client, auth: f.auth)
            f.elapsed += .seconds(6)
        }
        await reject(.staleFrame) { try await f.scroll(client, fresh) }
        XCTAssertNil(f.bind(client: client, entry: 2)?.frameID)
        XCTAssertTrue(f.control.notices.isEmpty)
        XCTAssertTrue(f.dispatched.isEmpty)
    }

    func testFrameStartedBeforeApprovalOrPreviousInputCannotAuthorizeTheNextAction() async throws {
        let f = Fixture()
        let client = try await f.request()
        let beforeApproval = f.now
        f.elapsed += .seconds(1)
        try await f.control.decide(.approve, notice: XCTUnwrap(f.control.notices[f.id]))
        XCTAssertNil(f.bind(client: client, started: beforeApproval)?.frameID)
        let valid = try XCTUnwrap(f.bind(client: client))
        XCTAssertGreaterThan(try XCTUnwrap(valid.usableMilliseconds), 0)
        let beforeOperation = f.now
        f.elapsed += .seconds(1)
        _ = try await f.scroll(client, XCTUnwrap(valid.frameID))
        XCTAssertNil(f.bind(client: client, started: beforeOperation)?.frameID)
        XCTAssertEqual(f.dispatched, [.scrollDown])
    }

    func testSingleFlightBudgetAndFailureNeverRetry() async throws {
        let f = Fixture()
        f.limits.maximumOperations = 1
        let client = try await f.grant()
        let frame = try XCTUnwrap(f.bind(client: client)?.frameID)
        f.beforeDispatch = {
            await self.reject(.busy) { try await f.scroll(client, frame) }
        }
        let last = try await f.scroll(client, frame)
        XCTAssertEqual(last.reason, "limit")
        XCTAssertEqual(f.dispatched.count, 1)
        XCTAssertTrue(f.control.notices.isEmpty)

        let next = try await f.grant()
        let receipt = try XCTUnwrap(f.bind(client: next)?.frameID)
        f.acknowledge = false
        await reject(.failed) { try await f.scroll(next, receipt) }
        await reject(.revoked) { try await f.scroll(next, receipt) }
        XCTAssertEqual(f.dispatched.count, 2)
    }

    func testWatchdogDropsDisconnectedClientsAndReplacedSessionsWithoutInput() async throws {
        let f = Fixture()
        let client = try await f.grant()
        f.elapsed += .seconds(12)
        XCTAssertEqual(f.control.owner(in: f.id), .agent)
        XCTAssertFalse(f.control.blocksInput(workstreamID: f.id, surfaceID: f.surfaceID))
        await f.control.sweep()
        XCTAssertEqual(try f.control.status(f.id, client: client, auth: f.auth).reason, "disconnected")
        _ = try await f.request()
        f.live.withLock { $0 = nil }
        await f.control.sweep()
        XCTAssertTrue(f.control.notices.isEmpty)
    }

    func testStatusCannotRenewTheLeaseOrRestoreAReusedCredential() async throws {
        let f = Fixture()
        f.limits.controlLifetime = .seconds(5)
        let first = try await f.grant()
        f.elapsed += .seconds(4)
        XCTAssertEqual(try f.control.status(f.id, client: first, auth: f.auth).owner, "user")
        f.elapsed += .seconds(1)
        XCTAssertEqual(try f.control.status(f.id, client: first, auth: f.auth).reason, "expired")

        let next = try await f.grant()
        let frame = try XCTUnwrap(f.bind(client: next)?.frameID)
        f.auth = BrowserControlAuthorization(token: f.token, generation: UUID())
        await reject(.revoked) { try await f.scroll(next, frame) }
        XCTAssertThrowsError(try f.control.status(f.id, client: next, auth: f.auth))
        XCTAssertTrue(f.control.notices.isEmpty)
        XCTAssertTrue(f.dispatched.isEmpty)
    }

    func testPreviewDetectedTabChangeRevokesOnlyTheSessionThatWasBeingCaptured() async throws {
        let f = Fixture()
        let first = try await f.grant()
        let started = f.now
        f.control.previewFailed(.busy, in: f.id, started: started, auth: f.auth)
        XCTAssertEqual(f.control.owner(in: f.id), .user)
        f.control.previewFailed(.outsidePreview, in: f.id, started: started, auth: f.auth)
        XCTAssertEqual(try f.control.status(f.id, client: first, auth: f.auth).reason, "changed")
        f.elapsed += .seconds(1)
        _ = try await f.grant()
        f.control.previewFailed(.changed, in: f.id, started: started, auth: f.auth)
        XCTAssertEqual(f.control.owner(in: f.id), .user)
        // Navigation can be in flight before the destination is known.
        f.control.previewFailed(.loading, in: f.id, started: f.now, auth: f.auth)
        XCTAssertEqual(f.control.owner(in: f.id), .agent)
        XCTAssertTrue(f.control.notices.isEmpty)
    }

    private func reject(
        _ expected: Control.Rejection, file: StaticString = #filePath, line: UInt = #line,
        _ run: () async throws -> Control.Status
    ) async {
        do {
            _ = try await run()
            XCTFail("Unexpectedly accepted a browser command", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? Control.Rejection, expected, file: file, line: line)
        }
    }
}
