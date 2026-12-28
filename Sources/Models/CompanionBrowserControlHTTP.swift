// ABOUTME: A separate, same-origin POST boundary for Companion browser control.
// ABOUTME: Only a local Mac view can approve, deny or reclaim a request.

import FlyingFox
import Foundation
import os

extension BrowserBridge {
    static let browserControl = CompanionBrowserControl(authorization: {
        guard CompanionServer.shared.isRunning else { return nil }
        return CompanionServer.browserAuthorization(CompanionServer.currentToken())
    }, source: CompanionServer.browserSource)

    static func agentBrowserOwner(for workstreamID: UUID) -> CompanionBrowserControl.Machine.Owner {
        browserControl.owner(in: workstreamID)
    }

    static func blocksAgentBrowserInput(workstreamID: UUID?, surfaceID: UUID?) -> Bool {
        guard let workstreamID, let surfaceID else { return false }
        return browserControl.blocksInput(workstreamID: workstreamID, surfaceID: surfaceID)
    }
}

struct BrowserControlPayload: Decodable, Sendable {
    enum Action: String, Decodable, Sendable {
        case request, status, handBack, scrollUp, scrollDown, tap
    }

    let action: Action
    let frameID: UUID?
    let command: CompanionBrowserControl.Machine.Command?
    let x: Double?
    let y: Double?

    static func decode(_ data: Data) -> Self? {
        guard let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              Set(body.keys).isSubset(of: ["action", "frameID", "command", "x", "y"]) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }

    func apply(
        to store: CompanionBrowserControl, id: UUID, client: UUID?, auth: BrowserControlAuthorization
    ) async throws -> CompanionBrowserControl.Status {
        typealias Rejection = CompanionBrowserControl.Rejection
        if action != .tap, x != nil || y != nil { throw Rejection.unsafe }
        if action != .handBack, command != nil { throw Rejection.unsafe }
        switch action {
        case .request:
            guard client == nil, let frameID else { throw Rejection.staleFrame }
            return try await store.request(id, frameID: frameID, auth: auth)
        case .status:
            guard frameID == nil else { throw Rejection.unsafe }
            return try await store.status(id, client: client, auth: auth)
        case .handBack:
            guard frameID == nil, let client, let command else { throw Rejection.staleCommand }
            return try await store.handBack(id, client: client, command: command, auth: auth)
        case .scrollUp, .scrollDown, .tap:
            guard let client, let frameID, let kind = AgentBrowserInput.Kind(rawValue: action.rawValue)
            else { throw Rejection.staleFrame }
            if kind == .tap {
                guard let x, let y, (0 ..< 1).contains(x), (0 ..< 1).contains(y) else { throw Rejection.unsafe }
            }
            return try await store.perform(.init(kind: kind, x: x, y: y), in: id, frameID: frameID, client: client, auth: auth)
        }
    }
}

extension CompanionServer {
    private static let controlGeneration = OSAllocatedUnfairLock(initialState: UUID())
    static let browserClientHeader = HTTPHeader("X-Dockyard-Browser-Client")
    static let browserControlHeader = HTTPHeader("X-Dockyard-Control")

    static func browserAuthorization(_ token: String) -> BrowserControlAuthorization {
        BrowserControlAuthorization(token: token, generation: controlGeneration.withLock { $0 })
    }

    static func revokeBrowserControl() {
        controlGeneration.withLock { $0 = UUID() }
        Task { @MainActor in BrowserBridge.browserControl.invalidateAll() }
    }

    /// The browser supplies Origin. A configured reverse proxy may rewrite Host.
    /// Never trust a client-supplied forwarded host, query token or ambient cookie.
    static func validBrowserOrigin(_ headers: HTTPHeaders, customBaseURL: String?) -> Bool {
        guard let origin = headers[HTTPHeader("Origin")]?.lowercased(),
              let url = URLComponents(string: origin), let scheme = url.scheme,
              ["http", "https"].contains(scheme), url.host?.isEmpty == false,
              url.path.isEmpty, url.query == nil, url.fragment == nil, url.user == nil, url.password == nil,
              headers[HTTPHeader("Sec-Fetch-Site")].map({ $0 == "same-origin" }) ?? true
        else { return false }
        if let host = headers[HTTPHeader("Host")]?.lowercased(), origin == "\(scheme)://\(host)" { return true }
        guard let customBaseURL else { return false }
        let configured = customBaseURL.contains("://") ? customBaseURL : "https://" + customBaseURL
        guard let proxy = URLComponents(string: configured.lowercased()), proxy.scheme == "https",
              scheme == proxy.scheme, url.host == proxy.host, url.port == proxy.port else { return false }
        return true
    }

    static func handleBrowserControl(
        request: HTTPRequest, control: CompanionBrowserControl, customBaseURL: String? = nil,
        token: @Sendable () -> String = currentToken
    ) async -> HTTPResponse {
        let headers: HTTPHeaders = [
            .contentType: "application/json; charset=utf-8",
            .cacheControl: "private, no-store",
            HTTPHeader("X-Content-Type-Options"): "nosniff",
        ]
        let credential = token()
        let auth = browserAuthorization(credential)
        guard !credential.isEmpty, request.headers[.authorization] == "Bearer \(credential)" else {
            return HTTPResponse(statusCode: .unauthorized, headers: headers)
        }
        guard request.method == .POST, request.query.isEmpty,
              request.headers[browserControlHeader] == "1",
              validBrowserOrigin(request.headers, customBaseURL: customBaseURL),
              let id = extractWorkstreamID(from: request, suffix: "browser-control"),
              request.headers[.contentType]?.lowercased() == "application/json",
              request.headers[HTTPHeader("Transfer-Encoding")] == nil,
              let length = request.headers[HTTPHeader("Content-Length")].flatMap(Int.init),
              (1 ... 1024).contains(length),
              let data = try? await request.bodyData, data.count == length,
              let payload = BrowserControlPayload.decode(data)
        else { return HTTPResponse(statusCode: .badRequest, headers: headers) }

        let rawClient = request.headers[browserClientHeader]
        let client = rawClient.flatMap(UUID.init(uuidString:))
        guard rawClient == nil || client != nil else { return HTTPResponse(statusCode: .badRequest, headers: headers) }
        do {
            let response = try await payload.apply(to: control, id: id, client: client, auth: auth)
            guard !Task.isCancelled, browserAuthorization(token()) == auth else {
                return HTTPResponse(statusCode: .unauthorized, headers: headers)
            }
            return try HTTPResponse(statusCode: .ok, headers: headers, body: JSONEncoder().encode(response))
        } catch {
            let reason: CompanionBrowserControl.Rejection
            if let rejection = error as? CompanionBrowserControl.Rejection {
                reason = rejection
            } else if error is CompanionBrowserControl.Machine.Rejection {
                reason = .staleCommand
            } else {
                reason = .failed
            }
            let body = (try? JSONEncoder().encode(["reason": reason.rawValue])) ?? Data()
            return HTTPResponse(statusCode: .conflict, headers: headers, body: body)
        }
    }
}
