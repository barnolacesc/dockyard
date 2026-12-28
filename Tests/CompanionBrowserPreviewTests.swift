// ABOUTME: Regression coverage for the read-only browser wire contract, race checks and capture limits.
// ABOUTME: All identities, browser replies, images and credentials are synthetic. No network or app state.

import CoreGraphics
@testable import Dockyard
import FlyingFox
import ImageIO
import UniformTypeIdentifiers
import XCTest

final class CompanionBrowserPreviewTests: XCTestCase {
    private static let source = AgentBrowserSource(workstreamID: UUID(), surfaceID: UUID(), executable: "/private/test")
    private static let client = AgentBrowserSource.Client(pid: 123, tty: "/dev/ttys012", startedAt: .distantPast, previewPort: 44141)

    private static func resolve(_ source: AgentBrowserSource) -> AgentBrowserTarget {
        AgentBrowserTarget(
            source: source, client: client, browserKey: "987-1", daemonPID: 987, debugPort: 60001, tabID: 1,
            targetID: "ABCDEF0123456789ABCDEF0123456789"
        )
    }

    private static func read(_: AgentBrowserTarget) async throws -> AgentBrowserCapture {
        AgentBrowserCapture(capturedAt: Date(), jpeg: Data([0xFF, 0xD8, 0xFF, 0xD9]), milestones: [.link, .opened])
    }

    private func request(id: String = source.workstreamID.uuidString, token: String = "fixture", explicit: Bool = true) -> HTTPRequest {
        var headers: HTTPHeaders = [.authorization: "Bearer \(token)"]
        if explicit { headers[HTTPHeader("X-Dockyard-Preview")] = "1" }
        return HTTPRequest(
            method: .GET, version: .http11, path: "/api/workstreams/\(id)/browser-preview",
            query: [], headers: headers, body: HTTPBodySequence()
        )
    }

    func testAuthorizationExplicitRequestAndWorkstreamValidationPrecedeDiscovery() async {
        let preview = CompanionBrowserPreview(resolve: { _ in
            XCTFail("No browser discovery expected")
            throw BrowserPreviewError.unverified
        }) { _ in throw BrowserPreviewError.workstreamMissing }
        for (request, expected) in [
            (request(token: "wrong"), HTTPStatusCode.unauthorized), (request(explicit: false), .badRequest),
            (request(id: "not-an-id"), .badRequest), (request(), .notFound),
        ] {
            let response = await CompanionServer.handleBrowserPreview(request: request, preview: preview, token: { "fixture" })
            XCTAssertEqual(response.statusCode, expected)
            XCTAssertEqual(response.headers[.cacheControl], "private, no-store")
        }
    }

    func testWireFrameContainsOnlySafeFieldsAndSecondCaptureIsThrottled() async throws {
        let preview = CompanionBrowserPreview(resolve: Self.resolve, read: Self.read) { _ in Self.source }
        let response = await CompanionServer.handleBrowserPreview(request: request(), preview: preview, token: { "fixture" })
        XCTAssertEqual(response.statusCode, .ok)
        XCTAssertEqual(response.headers[.cacheControl], "private, no-store")
        let data = try await response.bodyData
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(json.keys), ["source", "workstreamId", "capturedAt", "expiresAt", "port", "jpeg", "milestones"])
        XCTAssertEqual(json["source"] as? String, "agentChromium")
        XCTAssertEqual(json["workstreamId"] as? String, Self.source.workstreamID.uuidString.lowercased())
        XCTAssertEqual(json["port"] as? Int, 44141)
        XCTAssertEqual(json["milestones"] as? [String], ["link", "opened"])
        let formatter = ISO8601DateFormatter()
        let capturedString = try XCTUnwrap(json["capturedAt"] as? String)
        let expiresString = try XCTUnwrap(json["expiresAt"] as? String)
        let captured = try XCTUnwrap(formatter.date(from: capturedString))
        let expires = try XCTUnwrap(formatter.date(from: expiresString))
        XCTAssertEqual(expires.timeIntervalSince(captured), 30)
        let retry = await CompanionServer.handleBrowserPreview(request: request(), preview: preview, token: { "fixture" })
        XCTAssertEqual(retry.statusCode, .tooManyRequests)
        XCTAssertEqual(retry.headers[HTTPHeader("Retry-After")], "3")
    }

    func testRevocationAndSurfaceChangeDiscardInFlightFrames() async throws {
        let token = LockedValue("fixture")
        let preview = CompanionBrowserPreview(resolve: Self.resolve, read: { target in
            token.set("rotated")
            return try await Self.read(target)
        }) { _ in Self.source }
        let response = await CompanionServer.handleBrowserPreview(request: request(), preview: preview, token: { token.value })
        XCTAssertEqual(response.statusCode, .unauthorized)
        let body = try await response.bodyData
        XCTAssertTrue(body.isEmpty)

        let source = LockedValue(Self.source)
        let replaced = CompanionBrowserPreview(resolve: Self.resolve, read: { target in
            source.set(AgentBrowserSource(workstreamID: target.source.workstreamID, surfaceID: UUID(), executable: "/private/test"))
            return try await Self.read(target)
        }) { _ in source.value }
        try await assertFailure(replaced, .changed)
    }

    func testReplacingTheTargetOnTheSameSurfaceDiscardsTheFrame() async throws {
        let current = LockedValue(Self.resolve(Self.source))
        let preview = CompanionBrowserPreview(resolve: { _ in current.value }, read: { original in
            current.set(AgentBrowserTarget(
                source: original.source, client: original.client, browserKey: original.browserKey,
                daemonPID: original.daemonPID, debugPort: original.debugPort, tabID: original.tabID,
                targetID: String(repeating: "B", count: 32)
            ))
            return try await Self.read(original)
        }) { _ in Self.source }
        try await assertFailure(preview, .changed)
    }

    func testTimeoutStaleFrameSizeAndWorkstreamMismatchFailClosed() async throws {
        let slow = CompanionBrowserPreview(timeout: .milliseconds(10), resolve: Self.resolve, read: { target in
            try await Task.sleep(for: .seconds(2))
            return try await Self.read(target)
        }) { _ in Self.source }
        try await assertFailure(slow, .timedOut)
        let stale = CompanionBrowserPreview(resolve: Self.resolve, read: { _ in
            AgentBrowserCapture(capturedAt: .distantPast, jpeg: Data([1]), milestones: [.opened])
        }) { _ in Self.source }
        try await assertFailure(stale, .timedOut)
        let large = CompanionBrowserPreview(resolve: Self.resolve, read: { _ in
            AgentBrowserCapture(capturedAt: Date(), jpeg: Data(count: AgentBrowserCapture.maximumJPEGBytes + 1), milestones: [.link])
        }) { _ in Self.source }
        try await assertFailure(large, .captureFailed)
        let mismatch = CompanionBrowserPreview(resolve: Self.resolve, read: Self.read) { _ in
            AgentBrowserSource(workstreamID: UUID(), surfaceID: UUID(), executable: "/private/test")
        }
        try await assertFailure(mismatch, .unverified)
    }

    private func assertFailure(_ preview: CompanionBrowserPreview, _ reason: BrowserPreviewError) async throws {
        do {
            _ = try await preview.frame(for: Self.source.workstreamID)
            XCTFail("Unexpected frame")
        } catch let error as BrowserPreviewError {
            XCTAssertEqual(error, reason)
        }
    }

    func testCaptureReadsOnlyHistoryAndViewportAndDownsamplesTheJPEG() async throws {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 2000, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        let input = NSMutableData()
        let encoder = try XCTUnwrap(CGImageDestinationCreateWithData(input, UTType.jpeg.identifier as CFString, 1, nil))
        let viewport = try XCTUnwrap(context.makeImage())
        CGImageDestinationAddImage(encoder, viewport, nil)
        XCTAssertTrue(CGImageDestinationFinalize(encoder))
        let encoded = input.base64EncodedString()
        let capture = try await AgentBrowserCapture.capture(port: 44141) { query, id in
            let body = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(query.request(id: id).utf8)) as? [String: Any])
            XCTAssertEqual(body["id"] as? Int, id)
            if id == 2 {
                XCTAssertEqual(body["method"] as? String, "Page.captureScreenshot")
                let params = try XCTUnwrap(body["params"] as? [String: Any])
                XCTAssertEqual(params["captureBeyondViewport"] as? Bool, false)
                XCTAssertEqual(params["format"] as? String, "jpeg")
                return Data(#"{"id":2,"result":{"data":"\#(encoded)"}}"#.utf8)
            }
            XCTAssertEqual(body["method"] as? String, "Page.getNavigationHistory")
            return Self.historyReply(id, path: "secret")
        }
        XCTAssertEqual(capture.milestones, [.opened])
        XCTAssertLessThanOrEqual(capture.jpeg.count, AgentBrowserCapture.maximumJPEGBytes)
        let image = try XCTUnwrap(CGImageSourceCreateWithData(capture.jpeg as CFData, nil))
        let result = try XCTUnwrap(CGImageSourceCreateImageAtIndex(image, 0, nil))
        XCTAssertEqual(result.width, 1440)
        XCTAssertThrowsError(try AgentBrowserCapture.thumbnail(Data("not a JPEG".utf8)))
    }

    func testNavigationDuringCaptureRejectsTheFrameBeforeImageDecoding() async throws {
        do {
            _ = try await AgentBrowserCapture.capture(port: 44141) { _, id in
                if id == 2 { return Data(#"{"id":2,"result":{"data":"AA=="}}"#.utf8) }
                return Self.historyReply(id, path: id == 1 ? "before" : "after")
            }
            XCTFail("Unexpected frame")
        } catch let error as BrowserPreviewError {
            XCTAssertEqual(error, .changed)
        }
    }

    private static func historyReply(_ id: Int, path: String) -> Data {
        Data("""
        {"id":\(id),"result":{"currentIndex":0,"entries":[{"id":1,"url":"http://localhost:44141/\(path)?token=secret#hidden",
        "title":"private title","transitionType":"typed"}]}}
        """.utf8)
    }

    private final class LockedValue<T: Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private var storage: T
        init(_ value: T) {
            storage = value
        }

        var value: T {
            lock.withLock { storage }
        }

        func set(_ value: T) {
            lock.withLock { storage = value }
        }
    }
}
