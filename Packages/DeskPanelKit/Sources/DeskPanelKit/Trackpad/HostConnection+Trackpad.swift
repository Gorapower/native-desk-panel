import Foundation

/// What a `TrackpadLink` needs from the computer it drives: `HostConnection` in the app, a fake in tests.
@MainActor
public protocol TrackpadHost: AnyObject {
    /// Opens `GET /api/trackpad` as a WebSocket on this host's pinned TLS.
    func openTrackpadSocket() async throws -> any AgentWebSocket
    /// Sends one message as `POST /api/trackpad` with a JSON body, once. Throws `HostCommandError`.
    func postTrackpad(_ body: Data) async throws
}

extension AgentRequest {
    /// `GET /api/trackpad` with a WebSocket upgrade (`wss://`), the host's key and the app's identity; no `Origin`.
    public static func trackpadSocket(host: String, port: Int, token: String, identity: ClientIdentity) -> URLRequest? {
        guard let url = URL(string: "wss://\(host):\(port)/api/trackpad"), url.host != nil else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 7 * 24 * 3600 // the open has its own deadline; the socket then lasts while on screen
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        identify(&request, identity: identity)
        return request
    }

    /// `POST /api/trackpad` with one message as its JSON body. Sent once; never retried.
    public static func trackpadPost(host: String, port: Int, token: String, identity: ClientIdentity, body: Data) -> URLRequest? {
        guard var request = command(host: host, port: port, path: "/api/trackpad", token: token, identity: identity) else {
            return nil
        }
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        return request
    }
}

extension HostConnection: TrackpadHost {
    /// Opens this host's trackpad socket over the route a command would take (the USB cable while it is up, else the
    /// address that answered last).
    public func openTrackpadSocket() async throws -> any AgentWebSocket {
        guard let endpoint = endpoints().first,
              let request = AgentRequest.trackpadSocket(host: endpoint.host, port: endpoint.port,
                                                        token: credentials.token, identity: identity)
        else { throw HostCommandError.noAddress }
        return try await transport.openWebSocket(request)
    }

    public func postTrackpad(_ body: Data) async throws {
        guard let endpoint = endpoints().first,
              let request = AgentRequest.trackpadPost(host: endpoint.host, port: endpoint.port, token: credentials.token,
                                                      identity: identity, body: body)
        else { throw HostCommandError.noAddress }
        let response: HTTPURLResponse
        do {
            (response, _) = try await transport.send(request)
        } catch {
            throw HostCommandError.noAnswer
        }
        guard response.statusCode == 200 else { throw HostCommandError.refused(status: response.statusCode) }
    }
}
