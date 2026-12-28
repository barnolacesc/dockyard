// ABOUTME: Validates the exact CDP allowlist, hit testing and screenshot revalidation in memory.
// ABOUTME: No connection to Chromium, Terminal Browser or a WKWebView is opened.

import CryptoKit
@testable import Dockyard
import XCTest

final class AgentBrowserInputTests: XCTestCase {
    private enum Scenario {
        case matching, crossOrigin, otherPort, wrongReplyID, changedEntry, changedLoader
        case embedded, wrongFrame, zoom, shifted, resized, differentPixels, differentNode, replacedButton
        case link, submitButton, handler, missingType, editable, disclosure
    }

    private func prepare(
        _ operation: AgentBrowserInput.Operation, scenario: Scenario = .matching
    ) async throws -> [[String: Any]] {
        let local = "http://localhost:44141/app"
        let bytes = Data([1, 2, 3])
        let proof = AgentBrowserCapture.Proof(
            entry: .init(id: 1, url: local, transitionType: "link"),
            digest: Data(SHA256.hash(data: bytes)), width: 1600, height: 1200
        )
        var queried: [Int] = []
        let messages = try await AgentBrowserInput.validate(proof, port: 44141, operation: operation) { text in
            let query = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
            let id = try XCTUnwrap(query["id"] as? Int)
            queried.append(id)
            let result: [String: Any]
            let method = query["method"] as? String
            switch id {
            case 1, 9:
                XCTAssertEqual(method, "Page.getNavigationHistory")
                var url = local
                if scenario == .crossOrigin { url = "https://external.invalid:44141/app" }
                if scenario == .otherPort { url = "http://localhost:44142/app" }
                result = ["currentIndex": 0, "entries": [[
                    "id": scenario == .changedEntry && id == 9 ? 2 : 1, "url": url, "transitionType": "link",
                ]]]
            case 2, 8:
                XCTAssertEqual(method, "Page.getFrameTree")
                let frame = ["id": "root", "loaderId": scenario == .changedLoader && id == 8 ? "new" : "old", "url": local]
                let children = scenario == .embedded ? [["frame": frame]] : []
                result = ["frameTree": ["frame": frame, "childFrames": children]]
            case 3, 7:
                XCTAssertEqual(method, "Page.getLayoutMetrics")
                result = ["cssVisualViewport": [
                    "clientWidth": scenario == .resized ? 799 : 800, "clientHeight": 600,
                    "pageX": 0, "pageY": scenario == .shifted && id == 7 ? 35 : 0,
                    "offsetX": 0, "offsetY": 0, "scale": scenario == .zoom ? 2 : 1,
                ]]
            case 4, 10:
                XCTAssertEqual(method, "DOM.getNodeForLocation")
                XCTAssertEqual(query["params"] as? [String: Int], ["x": 400, "y": 150])
                let backend = scenario == .replacedButton && id == 10 ? 99 : 18
                result = ["backendNodeId": backend, "frameId": scenario == .wrongFrame ? "other" : "root"]
            case 5, 11:
                XCTAssertEqual(method, "DOM.describeNode")
                let backend = scenario == .replacedButton && id == 11 ? 99 : 18
                XCTAssertEqual(query["params"] as? [String: Int], ["backendNodeId": backend, "depth": 0])
                var name = "button", attributes = ["type", "button"]
                switch scenario {
                case .link:
                    name = "a"
                    attributes = ["href", "https://external.invalid"]
                case .submitButton: attributes = ["type", "submit"]
                case .handler: attributes += ["onclick", "handler"]
                case .editable: attributes += ["contenteditable", "true"]
                case .missingType: attributes = []
                case .disclosure:
                    name = "summary"
                    attributes = []
                default: break
                }
                result = ["node": [
                    "backendNodeId": scenario == .differentNode ? 19 : backend, "localName": name, "attributes": attributes,
                ]]
            case 6:
                XCTAssertEqual(method, "Page.captureScreenshot")
                let data = scenario == .differentPixels ? Data([1, 2, 4]) : bytes
                result = ["data": data.base64EncodedString()]
            default:
                XCTFail("Unexpected CDP read")
                throw AgentBrowserInput.Failure.failed
            }
            return try JSONSerialization.data(withJSONObject: [
                "id": scenario == .wrongReplyID ? id + 1 : id, "result": result,
            ])
        }
        XCTAssertEqual(queried, operation.kind == .tap ? Array(1 ... 11) : [1, 2, 3, 6, 7, 8, 9])
        return try messages.map {
            try XCTUnwrap(try JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any])
        }
    }

    func testBoundedScrollAndSingleTapUseCSSPixelsOnRetina() async throws {
        for kind in [AgentBrowserInput.Kind.scrollUp, .scrollDown] {
            let messages = try await prepare(.init(kind: kind, x: nil, y: nil))
            XCTAssertEqual(messages.count, 1)
            let scroll = try XCTUnwrap(messages.first)
            XCTAssertEqual(scroll["id"] as? Int, 12)
            XCTAssertEqual(scroll["method"] as? String, "Input.dispatchMouseEvent")
            let params = try XCTUnwrap(scroll["params"] as? [String: Any])
            XCTAssertEqual(Set(params.keys), ["type", "x", "y", "deltaX", "deltaY"])
            XCTAssertEqual(params["type"] as? String, "mouseWheel")
            XCTAssertEqual(params["x"] as? Int, 400)
            XCTAssertEqual(params["y"] as? Int, 300)
            XCTAssertEqual(params["deltaY"] as? Int, kind == .scrollUp ? -300 : 300)
        }
        for scenario in [Scenario.matching, .disclosure] {
            let messages = try await prepare(.init(kind: .tap, x: 0.5, y: 0.25), scenario: scenario)
            XCTAssertEqual(messages.count, 2)
            for (index, message) in messages.enumerated() {
                XCTAssertEqual(message["id"] as? Int, 12 + index)
                XCTAssertEqual(message["method"] as? String, "Input.dispatchMouseEvent")
                let params = try XCTUnwrap(message["params"] as? [String: Any])
                XCTAssertEqual(Set(params.keys), ["type", "x", "y", "button", "buttons", "clickCount"])
                XCTAssertEqual(params["type"] as? String, index == 0 ? "mousePressed" : "mouseReleased")
                XCTAssertEqual(params["x"] as? Int, 400)
                XCTAssertEqual(params["y"] as? Int, 150)
                XCTAssertEqual(params["button"] as? String, "left")
                XCTAssertEqual(params["buttons"] as? Int, index == 0 ? 1 : 0)
                XCTAssertEqual(params["clickCount"] as? Int, 1)
            }
        }
    }

    func testOneAcknowledgementPerEventIsRequiredWithoutRetryingTheGesture() throws {
        let first = #"{"id":12,"result":{}}"#, second = #"{"id":13,"result":{}}"#
        var wheel = AgentBrowserInput.Acknowledgements(count: 1)
        XCTAssertTrue(try wheel.record(first))
        var click = AgentBrowserInput.Acknowledgements(count: 2)
        XCTAssertFalse(try click.record(second))
        XCTAssertTrue(try click.record(first))
        let invalidReplies = [
            first, #"{"id":14,"result":{}}"#, #"{"id":13,"error":{}}"#,
            #"{"id":13,"result":{"unexpected":"value"}}"#, String(repeating: " ", count: 1024) + second,
        ]
        for invalid in invalidReplies {
            var pending = AgentBrowserInput.Acknowledgements(count: 2)
            XCTAssertFalse(try pending.record(first))
            XCTAssertThrowsError(try pending.record(invalid))
        }
    }

    func testStaleViewportTargetDocumentAndUnsafeControlsNeverProduceAnInputMessage() async {
        let rejected: [Scenario] = [
            .crossOrigin, .otherPort, .wrongReplyID, .changedEntry, .changedLoader, .embedded,
            .wrongFrame, .zoom, .shifted, .resized, .differentPixels, .differentNode, .link,
            .submitButton, .handler, .missingType, .editable, .replacedButton,
        ]
        for scenario in rejected {
            do {
                _ = try await prepare(.init(kind: .tap, x: 0.5, y: 0.25), scenario: scenario)
                XCTFail("Accepted \(scenario)")
            } catch {
                XCTAssertTrue(error is AgentBrowserInput.Failure || error is BrowserPreviewError, "\(scenario)")
            }
        }
    }

    func testMalformedCoordinatesCannotReachHitTesting() async {
        let invalid: [AgentBrowserInput.Operation] = [
            .init(kind: .tap, x: -.infinity, y: 0), .init(kind: .tap, x: 1, y: 0),
            .init(kind: .tap, x: 0, y: .nan), .init(kind: .tap, x: nil, y: 0),
            .init(kind: .tap, x: 0.5, y: -0.01), .init(kind: .scrollDown, x: 0, y: 0),
        ]
        for operation in invalid {
            do {
                _ = try await prepare(operation)
                XCTFail("Accepted invalid coordinates")
            } catch AgentBrowserInput.Failure.unsafe {
                continue
            } catch {
                XCTFail("Unexpected failure \(error)")
            }
        }
    }
}
