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
    func invalidate()
}

extension AgentTransport {
    public func openStream(_ request: URLRequest) async throws -> (HTTPURLResponse, AsyncThrowingStream<Data, Error>) {
        throw TransportError.other("streaming is not supported by this transport")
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
