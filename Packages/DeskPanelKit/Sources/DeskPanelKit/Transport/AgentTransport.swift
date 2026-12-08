import Foundation

/// Why a request did not get an HTTP answer.
public enum TransportError: Error, Equatable, Sendable {
    /// The server's certificate was not the pinned one; nothing was sent.
    case certificateMismatch
    /// No connection could be made (refused, unreachable, no route, DNS).
    case cannotConnect
    case timedOut
    case cancelled
    case other(String)
}

/// Sends one request to one paired computer. Each host has its own transport, created with that host's certificate
/// pin; a transport never trusts any other certificate.
public protocol AgentTransport: AnyObject, Sendable {
    func send(_ request: URLRequest) async throws -> (HTTPURLResponse, Data)
    /// Opens a long-lived response (`GET /api/stream`) and returns its status and body as it arrives, in chunks of
    /// any size. The body ends when the server closes, and throws a `TransportError` when the connection breaks or
    /// stays silent past the request's timeout. Cancelling the consuming task closes the connection.
    func openStream(_ request: URLRequest) async throws -> (HTTPURLResponse, AsyncThrowingStream<Data, Error>)
    /// Opens a WebSocket (`GET /api/trackpad` with an upgrade) on the same pin and returns it once the agent accepted
    /// the upgrade. Throws `WebSocketOpenError.refused` with the agent's status when it answered without upgrading,
    /// else a `TransportError`.
    func openWebSocket(_ request: URLRequest) async throws -> any AgentWebSocket
    func invalidate()
}

/// An open WebSocket to one paired computer, on that computer's pinned TLS. Text messages out only: the agent's
/// trackpad route never sends any.
public protocol AgentWebSocket: AnyObject, Sendable {
    /// Sends one text message; throws when the socket is no longer open.
    func send(_ text: String) async throws
    /// Sends a ping and returns when its pong arrives; throws when the socket is broken.
    func ping() async throws
    /// Returns when the agent closes the socket or the connection breaks (or `close()` is called).
    func waitForClose() async
    /// Closes the socket (normal closure).
    func close()
}

/// The agent answered the WebSocket request without upgrading it (403 while the trackpad's control is off).
public enum WebSocketOpenError: Error, Equatable, Sendable {
    case refused(status: Int)
}

extension AgentTransport {
    public func openStream(_ request: URLRequest) async throws -> (HTTPURLResponse, AsyncThrowingStream<Data, Error>) {
        throw TransportError.other("streaming is not supported by this transport")
    }

    public func openWebSocket(_ request: URLRequest) async throws -> any AgentWebSocket {
        throw TransportError.other("WebSockets are not supported by this transport")
    }
}

/// Makes a transport for a certificate pin and request timeout. The app passes `PinnedSession.init`; tests pass fakes.
public typealias TransportFactory = @Sendable (_ pin: String, _ timeout: TimeInterval) -> any AgentTransport

extension TransportError {
    /// Maps a URLSession error to a transport error.
    public static func from(_ error: Error) -> TransportError {
        if let error = error as? TransportError { return error }
        guard let urlError = error as? URLError else { return .other(String(describing: error)) }
        switch urlError.code {
        case .timedOut: return .timedOut
        case .cancelled: return .cancelled
        case .cannotConnectToHost, .cannotFindHost, .networkConnectionLost, .notConnectedToInternet,
             .dnsLookupFailed, .internationalRoamingOff, .dataNotAllowed:
            return .cannotConnect
        default: return .other(urlError.code.rawValue.description)
        }
    }
}
