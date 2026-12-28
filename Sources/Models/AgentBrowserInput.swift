// ABOUTME: Prepares one bounded wheel event or one tap on the pinned local Chromium viewport.
// ABOUTME: The Mac must revalidate consent, target and frame before synchronously enqueueing it.

import CryptoKit
import Foundation

enum AgentBrowserInput {
    enum Kind: String {
        case scrollUp, scrollDown, tap
    }

    struct Operation {
        let kind: Kind
        let x: Double?
        let y: Double?
    }

    enum Failure: Error {
        case changed, documentChanged, unsafe, failed
    }

    /// Enqueue synchronously on the main actor. Only the acknowledgement is asynchronous.
    typealias Prepared = @MainActor @Sendable (@escaping @Sendable (Bool) -> Void) -> Void

    private final class Connection: Sendable {
        let session: URLSession
        let socket: URLSessionWebSocketTask
        let timeout: Task<Void, Never>

        init(_ target: AgentBrowserTarget) throws {
            (session, socket) = try AgentBrowserCapture.connection(to: target)
            timeout = Task { [socket] in
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
                socket.cancel()
            }
            socket.resume()
        }

        deinit {
            timeout.cancel()
            session.invalidateAndCancel()
        }

        func read(_ message: String) async throws -> Data {
            try await socket.send(.string(message))
            guard case let .string(text) = try await socket.receive() else { throw Failure.failed }
            return Data(text.utf8)
        }

        func enqueue(_ messages: [String], completion: @escaping @Sendable (Bool) -> Void) {
            // Enqueue the release with the press on the same socket. Waiting for the
            // first reply could leave the button down if the acknowledgement is lost.
            for message in messages {
                socket.send(.string(message)) { [socket] error in
                    if error != nil { socket.cancel() }
                }
            }
            receive(Acknowledgements(count: messages.count), completion: completion)
        }

        private func receive(_ pending: Acknowledgements, completion: @escaping @Sendable (Bool) -> Void) {
            socket.receive { [self] result in
                var replies = pending
                guard case let .success(.string(text)) = result, let complete = try? replies.record(text) else {
                    session.invalidateAndCancel()
                    return completion(false)
                }
                if !complete { return receive(replies, completion: completion) }
                session.invalidateAndCancel()
                completion(true)
            }
        }
    }

    static func prepare(
        _ target: AgentBrowserTarget, _ proof: AgentBrowserCapture.Proof, _ operation: Operation
    ) async throws -> Prepared {
        let connection = try Connection(target)
        let messages = try await withTaskCancellationHandler {
            try await validate(proof, port: target.client.previewPort, operation: operation, read: connection.read)
        } onCancel: {
            connection.socket.cancel()
        }
        return { completion in connection.enqueue(messages, completion: completion) }
    }

    private static let inputID = 12

    private struct Reply<Result: Decodable>: Decodable {
        let id: Int
        let result: Result
    }

    struct Acknowledgements {
        private var pending: Set<Int>

        init(count: Int) {
            pending = Set(inputID ..< inputID + count)
        }

        mutating func record(_ text: String) throws -> Bool {
            guard text.utf8.count <= 1024,
                  let reply = try? JSONDecoder().decode(Reply<[String: String]>.self, from: Data(text.utf8)),
                  reply.result.isEmpty, pending.remove(reply.id) != nil else { throw Failure.failed }
            return pending.isEmpty
        }
    }

    private struct Tree: Decodable {
        struct FrameTree: Decodable {
            struct Frame: Decodable, Equatable {
                let id: String
                let loaderId: String
                let url: String
                let urlFragment: String?
                let unreachableUrl: String?
            }

            let frame: Frame
            let childFrames: [FrameTree]?
        }

        let frameTree: FrameTree

        func root(for proof: AgentBrowserCapture.Proof) throws -> FrameTree.Frame {
            let frame = frameTree.frame
            guard frameTree.childFrames?.isEmpty != false else { throw Failure.unsafe }
            guard !frame.id.isEmpty, !frame.loaderId.isEmpty,
                  frame.unreachableUrl == nil, frame.url + (frame.urlFragment ?? "") == proof.entry.url
            else { throw Failure.documentChanged }
            return frame
        }
    }

    private struct Layout: Decodable {
        struct Viewport: Decodable, Equatable {
            let clientWidth, clientHeight, pageX, pageY, offsetX, offsetY, scale: Double
        }

        let cssVisualViewport: Viewport

        func viewport(for proof: AgentBrowserCapture.Proof) throws -> Viewport {
            let view = cssVisualViewport
            guard view.scale == 1, view.offsetX == 0, view.offsetY == 0,
                  (32 ... 8192).contains(view.clientWidth), (32 ... 8192).contains(view.clientHeight),
                  view.clientWidth == view.clientWidth.rounded(), view.clientHeight == view.clientHeight.rounded()
            else { throw Failure.unsafe }
            // CDP input uses CSS pixels. Accept only an exact 1x or Retina 2x mapping.
            let ratio = Double(proof.width) / view.clientWidth
            guard ratio == 1 || ratio == 2, Double(proof.height) == view.clientHeight * ratio
            else { throw Failure.unsafe }
            return view
        }
    }

    private struct Hit: Decodable {
        let backendNodeId: Int
        let frameId: String
    }

    private struct Description: Decodable {
        struct Node: Decodable, Equatable {
            let backendNodeId: Int
            let localName: String
            let attributes: [String]

            /// Reject links, submissions, editable controls and embedded content.
            /// Only a direct hit on a disclosure or an explicit non-submit button qualifies.
            var acceptsTap: Bool {
                guard attributes.count.isMultiple(of: 2), attributes.count <= 128 else { return false }
                var type: String?
                for index in stride(from: 0, to: attributes.count, by: 2) {
                    let key = attributes[index].lowercased()
                    if key.hasPrefix("on") || key.hasPrefix("form") ||
                        ["href", "disabled", "contenteditable", "download", "popovertarget"].contains(key) { return false }
                    if key == "type" { type = attributes[index + 1].lowercased() }
                }
                return localName == "summary" || (localName == "button" && type == "button")
            }
        }

        let node: Node
    }

    private struct Screenshot: Decodable {
        let data: Data
    }

    /// All CDP messages are fixed here. The phone supplies only a direction or two
    /// normalized coordinates. Never retry a gesture after a lost acknowledgement.
    static func validate(
        _ proof: AgentBrowserCapture.Proof, port: Int, operation: Operation,
        read: (String) async throws -> Data
    ) async throws -> [String] {
        func query<T: Decodable>(_ message: String, id: Int) async throws -> T {
            try Task.checkCancellation()
            let data = try await read(message)
            guard data.count <= (id == 6 ? AgentBrowserCapture.maximumMessageBytes : 128 * 1024),
                  let reply = try? JSONDecoder().decode(Reply<T>.self, from: data), reply.id == id
            else {
                throw Failure.failed
            }
            return reply.result
        }

        func checkHistory(_ id: Int) async throws {
            let history: AgentBrowserHistory = try await query(AgentBrowserCapture.Query.history.request(id: id), id: id)
            _ = try history.milestones(port: port)
            guard history.entries[history.currentIndex] == proof.entry else { throw Failure.documentChanged }
        }

        func button(at x: Int, _ y: Int, in frame: String, id: Int) async throws -> Description.Node {
            let hit: Hit = try await query("""
            {"id":\(id),"method":"DOM.getNodeForLocation","params":{"x":\(x),"y":\(y)}}
            """, id: id)
            guard hit.frameId == frame, hit.backendNodeId > 0 else { throw Failure.unsafe }
            let description: Description = try await query("""
            {"id":\(id + 1),"method":"DOM.describeNode","params":{"backendNodeId":\(hit.backendNodeId),"depth":0}}
            """, id: id + 1)
            guard description.node.backendNodeId == hit.backendNodeId, description.node.acceptsTap else { throw Failure.unsafe }
            return description.node
        }

        try await checkHistory(1)
        let tree: Tree = try await query(#"{"id":2,"method":"Page.getFrameTree"}"#, id: 2)
        let root = try tree.root(for: proof)
        let layout: Layout = try await query(#"{"id":3,"method":"Page.getLayoutMetrics"}"#, id: 3)
        let viewport = try layout.viewport(for: proof)
        let messages: [String]
        var tap: (x: Int, y: Int, node: Description.Node)?
        switch operation.kind {
        case .scrollUp, .scrollDown:
            guard operation.x == nil, operation.y == nil else { throw Failure.unsafe }
            let x = Int(viewport.clientWidth) / 2, y = Int(viewport.clientHeight) / 2
            let delta = min(y, 400) * (operation.kind == .scrollUp ? -1 : 1)
            messages = ["""
            {"id":\(inputID),"method":"Input.dispatchMouseEvent","params":{"type":"mouseWheel",\
            "x":\(x),"y":\(y),"deltaX":0,"deltaY":\(delta)}}
            """]
        case .tap:
            guard let x = operation.x, let y = operation.y, (0 ..< 1).contains(x), (0 ..< 1).contains(y)
            else { throw Failure.unsafe }
            let column = Int(x * viewport.clientWidth), row = Int(y * viewport.clientHeight)
            let node = try await button(at: column, row, in: root.id, id: 4)
            tap = (column, row, node)
            // Terminal Browser 0.11.1 closes its offscreen renderer on synthesizeTapGesture.
            // One receipt authorizes only this fixed left click at the verified coordinates.
            messages = [true, false].map { pressed in
                let type = pressed ? "mousePressed" : "mouseReleased"
                return """
                {"id":\(pressed ? inputID : inputID + 1),"method":"Input.dispatchMouseEvent",\
                "params":{"type":"\(type)","x":\(column),"y":\(row),"button":"left",\
                "buttons":\(pressed ? 1 : 0),"clickCount":1}}
                """
            }
        }

        let shot: Screenshot = try await query(AgentBrowserCapture.Query.screenshot.request(id: 6), id: 6)
        guard Data(SHA256.hash(data: shot.data)) == proof.digest else { throw Failure.changed }
        let current: Layout = try await query(#"{"id":7,"method":"Page.getLayoutMetrics"}"#, id: 7)
        let final: Tree = try await query(#"{"id":8,"method":"Page.getFrameTree"}"#, id: 8)
        guard try final.root(for: proof) == root else { throw Failure.documentChanged }
        guard try current.viewport(for: proof) == viewport else { throw Failure.changed }
        try await checkHistory(9)
        if let tap {
            // A replacement control can look identical in a JPEG. Check the actual
            // node identity and attributes again after the second capture.
            guard try await button(at: tap.x, tap.y, in: root.id, id: 10) == tap.node else { throw Failure.changed }
        }
        return messages
    }
}
