// ABOUTME: Reads navigation history and a single viewport JPEG from an existing, pinned Chromium target.
// ABOUTME: Only the two fixed Page queries below are supported. No browser launch, input or page scripts.

import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct AgentBrowserHistory: Decodable, Equatable {
    struct Entry: Decodable, Equatable {
        let id: Int
        let url: String
        let transitionType: String
    }

    let currentIndex: Int
    let entries: [Entry]

    enum Milestone: String, Encodable {
        case opened, link, form, reload, navigation
    }

    /// Chromium supplies no per-entry time. Show the real back stack newest
    /// first, stopping when leaving the workstream port. Never send titles or raw URLs.
    func milestones(port: Int) throws -> [Milestone] {
        guard entries.indices.contains(currentIndex), entries.count <= 256,
              AgentBrowserSource.localPort(entries[currentIndex].url) == port
        else { throw BrowserPreviewError.outsidePreview }
        return entries[...currentIndex].reversed().prefix(6)
            .prefix { AgentBrowserSource.localPort($0.url) == port }
            .map { entry in
                switch entry.transitionType {
                case "link": .link
                case "form_submit": .form
                case "reload": .reload
                default: entry.id == entries.first?.id ? .opened : .navigation
                }
            }
    }
}

struct AgentBrowserCapture {
    let capturedAt: Date
    let jpeg: Data
    let milestones: [AgentBrowserHistory.Milestone]

    /// Ephemeral evidence for matching the original pixels and history entry.
    /// Neither the unscaled image nor this value is sent to the phone.
    struct Proof: Equatable, Sendable {
        let entry: AgentBrowserHistory.Entry
        let digest: Data
        let width: Int
        let height: Int
    }

    private(set) var proof: Proof?

    static let maximumJPEGBytes = 384 * 1024
    static let maximumDimension = 1440
    static let maximumMessageBytes = 2 * 1024 * 1024

    static func connection(to target: AgentBrowserTarget) throws -> (URLSession, URLSessionWebSocketTask) {
        guard target.targetID.utf8.count == 32, target.targetID.allSatisfy(\.isHexDigit),
              (1024 ... 65535).contains(target.debugPort) else { throw BrowserPreviewError.unverified }
        guard let url = URL(string: "ws://127.0.0.1:\(target.debugPort)/devtools/page/\(target.targetID)")
        else { throw BrowserPreviewError.unverified }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.connectionProxyDictionary = [:]
        configuration.timeoutIntervalForRequest = 2
        let session = URLSession(configuration: configuration, delegate: NoRedirect(), delegateQueue: nil)
        let socket = session.webSocketTask(with: url)
        socket.maximumMessageSize = maximumMessageBytes
        return (session, socket)
    }

    static func read(_ target: AgentBrowserTarget) async throws -> Self {
        let (session, socket) = try connection(to: target)
        defer { session.invalidateAndCancel() }
        socket.resume()

        return try await withTaskCancellationHandler {
            try await capture(port: target.client.previewPort) { query, id in
                try await socket.send(.string(query.request(id: id)))
                guard case let .string(text) = try await socket.receive() else { throw BrowserPreviewError.captureFailed }
                return Data(text.utf8)
            }
        } onCancel: {
            socket.cancel()
        }
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _: URLSession, task _: URLSessionTask,
            willPerformHTTPRedirection _: HTTPURLResponse,
            newRequest _: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }

    private struct Screenshot: Decodable {
        let data: Data
    }

    private struct Reply<Result: Decodable>: Decodable {
        let id: Int
        let result: Result
    }

    enum Query {
        case history, screenshot

        func request(id: Int) -> String {
            switch self {
            case .history:
                #"{"id":\#(id),"method":"Page.getNavigationHistory"}"#
            case .screenshot:
                #"{"id":\#(id),"method":"Page.captureScreenshot","params":{"format":"jpeg","quality":66,"captureBeyondViewport":false}}"#
            }
        }
    }

    static func capture(port: Int, send: (Query, Int) async throws -> Data) async throws -> Self {
        func query<Result: Decodable>(_ query: Query, id: Int) async throws -> Result {
            try Task.checkCancellation()
            let data = try await send(query, id)
            guard data.count <= (query == .history ? 128 * 1024 : maximumMessageBytes),
                  let reply = try? JSONDecoder().decode(Reply<Result>.self, from: data),
                  reply.id == id else { throw BrowserPreviewError.captureFailed }
            return reply.result
        }

        let before: AgentBrowserHistory = try await query(.history, id: 1)
        let milestones = try before.milestones(port: port)
        let capturedAt = Date()
        let shot: Screenshot = try await query(.screenshot, id: 2)
        let after: AgentBrowserHistory = try await query(.history, id: 3)
        guard before == after else { throw BrowserPreviewError.changed }
        try Task.checkCancellation()
        var result = try Self(capturedAt: capturedAt, jpeg: thumbnail(shot.data), milestones: milestones)
        if let source = CGImageSourceCreateWithData(shot.data as CFData, nil),
           let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let width = properties[kCGImagePropertyPixelWidth] as? Int,
           let height = properties[kCGImagePropertyPixelHeight] as? Int {
            result.proof = Proof(
                entry: before.entries[before.currentIndex], digest: Data(SHA256.hash(data: shot.data)),
                width: width, height: height
            )
        }
        return result
    }

    /// Reject decompression bombs before decoding, downsample and re-encode
    /// without carrying metadata. Never put the original image on disk.
    static func thumbnail(_ data: Data) throws -> Data {
        guard data.count <= maximumMessageBytes * 3 / 4,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetType(source) == UTType.jpeg.identifier as CFString,
              CGImageSourceGetCount(source) == 1,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              (1 ... 8192).contains(width), (1 ... 8192).contains(height), width * height <= 16_777_216
        else { throw BrowserPreviewError.captureFailed }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maximumDimension,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { throw BrowserPreviewError.captureFailed }
        for quality in [0.76, 0.48] {
            let output = NSMutableData()
            guard let encoder = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil)
            else { throw BrowserPreviewError.captureFailed }
            CGImageDestinationAddImage(encoder, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
            if CGImageDestinationFinalize(encoder), output.length <= maximumJPEGBytes {
                return output as Data
            }
        }
        throw BrowserPreviewError.tooLarge
    }
}
