import Foundation

/// One GET to a public web service (Open-Meteo, Hacker News, Frankfurter, CoinGecko, an image address). Separate from
/// the agent transport: no pin, no agent key, no device id, no `Origin`, no cookies and no disk cache. Tests use a
/// fake that answers from recorded responses.
public protocol WebFetching: Sendable {
    func get(_ url: URL, timeout: TimeInterval) async throws -> (status: Int, body: Data)
}

/// Why a phone-fetched widget has nothing new to show.
public enum WebFetchError: Error, Equatable, Sendable {
    /// Only `https` addresses are fetched (no ATS exceptions).
    case notHTTPS
    case status(Int)
    case tooLarge
    case badAnswer
    case unreachable
}

/// The phone's own requests to public services: an ephemeral session with the system's trust (these are not the
/// paired computer, so its pin does not apply), nothing stored and nothing of the agent's in the request.
public final class PublicWebFetcher: WebFetching, @unchecked Sendable {
    public static let shared = PublicWebFetcher()
    /// Answers bigger than this are dropped (a feed or a picture, never a download).
    public static let maxBytes = 8 * 1024 * 1024

    private let session: URLSession

    public init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpAdditionalHeaders = ["Accept": "application/json, image/*;q=0.9, */*;q=0.5"]
        session = URLSession(configuration: configuration)
    }

    public func get(_ url: URL, timeout: TimeInterval) async throws -> (status: Int, body: Data) {
        guard url.scheme?.lowercased() == "https" else { throw WebFetchError.notHTTPS }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.httpMethod = "GET"
        request.httpShouldHandleCookies = false
        var data = Data()
        let response: URLResponse
        do {
            let (bytes, answer) = try await session.bytes(for: request)
            response = answer
            if answer.expectedContentLength > Int64(Self.maxBytes) { bytes.task.cancel(); throw WebFetchError.tooLarge }
            // counted as it arrives: a huge answer is dropped before it is all in memory
            for try await byte in bytes {
                data.append(byte)
                if data.count > Self.maxBytes { bytes.task.cancel(); throw WebFetchError.tooLarge }
            }
        } catch let error as WebFetchError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw WebFetchError.unreachable
        }
        return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
    }
}

extension WebFetching {
    /// A 200 answer decoded as JSON, or a `WebFetchError`.
    public func json<T: Decodable>(_ url: URL, as type: T.Type = T.self, timeout: TimeInterval = 10) async throws -> T {
        let (status, body) = try await get(url, timeout: timeout)
        guard status == 200 else { throw WebFetchError.status(status) }
        do { return try JSONDecoder().decode(T.self, from: body) } catch { throw WebFetchError.badAnswer }
    }
}
