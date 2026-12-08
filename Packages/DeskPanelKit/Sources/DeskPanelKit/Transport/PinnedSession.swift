// Adapted from PhoneBox (https://github.com/ersinkoc/phonebox), ios/PhoneBox/PhoneBox/Networking/PinnedSession.swift
// Copyright (c) 2026 Ersin KOÇ. Licensed under the MIT License; see THIRD-PARTY-NOTICES.md.
// Changes: conforms to AgentTransport, reports a pin mismatch as TransportError.certificateMismatch per request,
// answers the trust challenge at task level too (streamed requests), adds openStream for /api/stream.

#if canImport(Security) && canImport(CryptoKit)
import CryptoKit
import Foundation
import Security

/// Evaluates the agent's self-signed TLS certificate by its SHA-256 pin and nothing else.
///
/// The agent's certificate is self-signed, so host-name and CA checks can never pass. Identity is the certificate
/// from the pairing link: if the leaf certificate's SHA-256 does not match the pin, the handshake is cancelled
/// before any request body or token is sent. There is no fallback to the system trust store.
final class PinnedTrustDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let pin: String
    private let lock = NSLock()
    private var mismatches = 0

    init(pin: String) {
        self.pin = pin.lowercased()
        super.init()
    }

    var mismatchCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return mismatches
    }

    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        evaluate(challenge, completionHandler: completionHandler)
    }

    /// Streamed requests (`bytes(for:)`) ask the task's delegate rather than the session's: the same pin check.
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        evaluate(challenge, completionHandler: completionHandler)
    }

    private func evaluate(
        _ challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust,
              let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate],
              let leaf = chain.first else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }
        guard Self.sha256Hex(of: leaf) == pin else {
            lock.lock()
            mismatches += 1
            lock.unlock()
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }
        completionHandler(.useCredential, URLCredential(trust: trust))
    }

    /// The agent's API has no redirects; following one could leave the pinned connection (or HTTPS altogether).
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }

    /// SHA-256 over the certificate's DER encoding, lower-case hex — the value the agent puts in the QR code.
    static func sha256Hex(of certificate: SecCertificate) -> String {
        let der = SecCertificateCopyData(certificate) as Data
        return SHA256.hash(data: der).map { String(format: "%02x", $0) }.joined()
    }
}

/// A URLSession that trusts exactly one certificate. One per paired host; kept alive for connection reuse and
/// invalidated when the host is forgotten or its connection stops.
public final class PinnedSession: AgentTransport, @unchecked Sendable {
    private let delegate: PinnedTrustDelegate
    private let session: URLSession
    /// For `/api/stream`: same pin, no overall deadline (the stream lasts as long as the app is in front), and the
    /// request timeout as the longest silence allowed between bytes.
    private let streamSession: URLSession

    /// `waitsForConnectivity`: wait (up to the resource timeout) instead of failing at once while the network path is
    /// unsatisfied, e.g. while iOS asks for Local Network access on the first pairing.
    public init(pin: String, timeout: TimeInterval, waitsForConnectivity: Bool = false) {
        let delegate = PinnedTrustDelegate(pin: pin)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = max(timeout, 30)
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.urlCache = nil
        configuration.waitsForConnectivity = waitsForConnectivity
        self.delegate = delegate
        self.session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        let streaming = configuration.copy() as! URLSessionConfiguration
        streaming.timeoutIntervalForResource = 7 * 24 * 3600
        streaming.waitsForConnectivity = false
        self.streamSession = URLSession(configuration: streaming, delegate: delegate, delegateQueue: nil)
    }

    public static let factory: TransportFactory = { pin, timeout in PinnedSession(pin: pin, timeout: timeout) }
    /// For pairing: the first request to the local network may have to wait for the user's permission.
    public static let pairingFactory: TransportFactory = { pin, timeout in
        PinnedSession(pin: pin, timeout: timeout, waitsForConnectivity: true)
    }

    public func send(_ request: URLRequest) async throws -> (HTTPURLResponse, Data) {
        guard request.url?.scheme?.lowercased() == "https" else { throw TransportError.other("not HTTPS") }
        let before = delegate.mismatchCount
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw TransportError.other("not HTTP") }
            return (http, data)
        } catch {
            if delegate.mismatchCount != before { throw TransportError.certificateMismatch }
            throw TransportError.from(error)
        }
    }

    public func openStream(_ request: URLRequest) async throws -> (HTTPURLResponse, AsyncThrowingStream<Data, Error>) {
        guard request.url?.scheme?.lowercased() == "https" else { throw TransportError.other("not HTTPS") }
        let before = delegate.mismatchCount
        let bytes: URLSession.AsyncBytes
        let response: URLResponse
        do {
            (bytes, response) = try await streamSession.bytes(for: request, delegate: delegate)
        } catch {
            if delegate.mismatchCount != before { throw TransportError.certificateMismatch }
            throw TransportError.from(error)
        }
        guard let http = response as? HTTPURLResponse else {
            bytes.task.cancel()
            throw TransportError.other("not HTTP")
        }
        guard http.statusCode == 200 else {
            bytes.task.cancel()
            return (http, AsyncThrowingStream { $0.finish() })
        }
        let body = AsyncThrowingStream<Data, Error> { continuation in
            let reader = Task {
                var chunk = Data()
                chunk.reserveCapacity(4096)
                do {
                    // Handed on per line: a frame is complete as soon as its blank line arrives.
                    for try await byte in bytes {
                        chunk.append(byte)
                        if byte == 0x0A || chunk.count >= 16_384 {
                            continuation.yield(chunk)
                            chunk.removeAll(keepingCapacity: true)
                        }
                    }
                    if !chunk.isEmpty { continuation.yield(chunk) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: TransportError.from(error))
                }
            }
            continuation.onTermination = { _ in
                reader.cancel()
                bytes.task.cancel()
            }
        }
        return (http, body)
    }

    public func invalidate() {
        session.invalidateAndCancel()
        streamSession.invalidateAndCancel()
    }
}
#endif
