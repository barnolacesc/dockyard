// ABOUTME: On-demand, authenticated Companion snapshots of the current workstream's Agent Browser.
// ABOUTME: No frame cache, subscription, raw browser metadata or remote control endpoints.

import FlyingFox
import Foundation

enum BrowserPreviewError: String, Error {
    case workstreamMissing, notInstalled, notOpen, embeddedOnly, ambiguous
    case unverified, outsidePreview, loading, changed, captureFailed, tooLarge, timedOut, busy
}

actor CompanionBrowserPreview {
    struct Frame: Encodable {
        let source = "agentChromium"
        let workstreamId: String
        let capturedAt: Date
        let expiresAt: Date
        let port: Int
        let milestones: [AgentBrowserHistory.Milestone]
        let jpeg: Data
    }

    static let minimumInterval = 3
    static let lifetime: TimeInterval = 30

    typealias Source = @MainActor @Sendable (UUID) throws -> AgentBrowserSource
    typealias Resolve = @Sendable (AgentBrowserSource) throws -> AgentBrowserTarget
    typealias Read = @Sendable (AgentBrowserTarget) async throws -> AgentBrowserCapture

    private let source: Source
    private let resolve: Resolve
    private let read: Read
    private let timeout: Duration
    private var busy = false
    private var nextCapture: ContinuousClock.Instant?

    init(
        timeout: Duration = .seconds(6),
        resolve: @escaping Resolve = { try $0.resolve() },
        read: @escaping Read = AgentBrowserCapture.read,
        source: @escaping Source
    ) {
        self.source = source
        self.resolve = resolve
        self.read = read
        self.timeout = timeout
    }

    /// The daemon is shared. Limit the entire Mac, including overlapping
    /// requests from multiple paired clients or different workstream IDs.
    func frame(for id: UUID) async throws -> Frame {
        guard !busy, nextCapture.map({ $0 <= .now }) ?? true else { throw BrowserPreviewError.busy }
        busy = true
        defer { busy = false }

        nextCapture = .now + .seconds(Self.minimumInterval)
        let deadline = ContinuousClock.now + timeout
        let requestedAt = Date()
        return try await withThrowingTaskGroup(of: Frame.self) { group in
            group.addTask { [resolve, read, source] in
                let initial = try await source(id)
                guard initial.workstreamID == id else { throw BrowserPreviewError.unverified }
                try Task.checkCancellation()
                let target = try resolve(initial)
                guard target.source == initial else { throw BrowserPreviewError.unverified }
                try Task.checkCancellation()
                let result = try await read(target)
                try Task.checkCancellation()
                guard try resolve(initial) == target, try await source(id) == initial else { throw BrowserPreviewError.changed }
                guard ContinuousClock.now < deadline, result.capturedAt >= requestedAt, result.capturedAt <= Date()
                else { throw BrowserPreviewError.timedOut }
                guard !result.jpeg.isEmpty, result.jpeg.count <= AgentBrowserCapture.maximumJPEGBytes,
                      (1 ... 6).contains(result.milestones.count) else { throw BrowserPreviewError.captureFailed }
                return Frame(
                    workstreamId: id.uuidString.lowercased(),
                    capturedAt: result.capturedAt,
                    expiresAt: result.capturedAt.addingTimeInterval(Self.lifetime),
                    port: target.client.previewPort,
                    milestones: result.milestones,
                    jpeg: result.jpeg
                )
            }
            group.addTask {
                try await Task.sleep(until: deadline, clock: .continuous)
                throw BrowserPreviewError.timedOut
            }
            defer { group.cancelAll() }
            guard let frame = try await group.next() else { throw BrowserPreviewError.captureFailed }
            return frame
        }
    }
}

extension CompanionServer {
    static func handleBrowserPreview(
        request: HTTPRequest, preview: CompanionBrowserPreview = browserPreview,
        token: @Sendable () -> String = currentToken
    ) async -> HTTPResponse {
        var headers: HTTPHeaders = [
            .contentType: "application/json; charset=utf-8",
            .cacheControl: "private, no-store",
            HTTPHeader("X-Content-Type-Options"): "nosniff",
        ]
        let credential = token()
        guard isAuthorized(request, token: credential) else { return HTTPResponse(statusCode: .unauthorized, headers: headers) }
        // A cookie-bearing link, prefetch or embedded image cannot initiate capture.
        guard request.headers[HTTPHeader("X-Dockyard-Preview")] == "1",
              let id = extractWorkstreamID(from: request, suffix: "browser-preview")
        else { return HTTPResponse(statusCode: .badRequest, headers: headers) }

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = .withoutEscapingSlashes
        let response: HTTPResponse
        do {
            let frame = try await preview.frame(for: id)
            let data = try encoder.encode(frame)
            response = HTTPResponse(statusCode: .ok, headers: headers, body: data)
        } catch {
            let reason = error as? BrowserPreviewError ?? .captureFailed
            let status: HTTPStatusCode
            switch reason {
            case .workstreamMissing: status = .notFound
            case .busy:
                status = .tooManyRequests
                headers[HTTPHeader("Retry-After")] = String(CompanionBrowserPreview.minimumInterval)
            case .timedOut, .captureFailed, .tooLarge: status = .badGateway
            default: status = .ok
            }
            let data = (try? encoder.encode(["reason": reason.rawValue])) ?? Data()
            response = HTTPResponse(statusCode: status, headers: headers, body: data)
        }
        guard !Task.isCancelled, token() == credential else { return HTTPResponse(statusCode: .unauthorized, headers: headers) }
        return response
    }
}
