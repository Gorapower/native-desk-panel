import Foundation

/// The host an integration widget (Discord, OBS, Spotify, Plex) acts on. Extends the deck's host with a command
/// whose refusal keeps the agent's reason: `/api/discord/{action}` and `/api/obs/{action}` answer 400 `{error}`.
@MainActor
public protocol ServiceHost: DeckHost {
    /// Sends one POST, once, and returns the status and body whatever the status (never retried). `timeout`: how
    /// long to wait for the answer (Spotify and Plex may take longer than a state read).
    func sendCommandAnswer(_ path: String, timeout: TimeInterval) async throws -> (status: Int, body: Data)
    /// One GET with `timeout`; may be tried on the host's next address.
    func serviceRead(_ path: String, timeout: TimeInterval) async throws -> (status: Int, body: Data)
}

/// Why an integration read or command did not complete.
public enum ServiceError: Error, Equatable, Sendable {
    /// The agent answered and did not do it; its reason, shown as it is.
    case refused(String)
    /// Refused with a machine-readable `code` (Discord share and soundboard) besides the agent's text.
    case coded(code: String, error: String?)
    /// 403: the agent's gate refused the request.
    case notAllowed
    /// 404: this agent has no such route (an older agent) or the item is gone.
    case notOffered
    /// 501: not on this computer's system.
    case unsupported
    /// No answer: a command may have reached the computer, so it is not sent again.
    case unknownOutcome
    /// Nothing was sent (no address).
    case notSent
    case status(Int)
    case badAnswer

    public var message: String {
        switch self {
        case let .refused(reason): return reason
        case let .coded(code, error): return error ?? code
        case .notAllowed: return L("Not allowed on the computer.")
        case .notOffered: return L("The computer does not offer this.")
        case .unsupported: return L("Not supported by this computer.")
        case .unknownOutcome: return L("No answer. It may still have happened on the computer.")
        case .notSent: return L("No address for this computer.")
        case let .status(code): return L("The computer could not do this (HTTP \(code)).")
        case .badAnswer: return L("The computer's answer could not be read.")
        }
    }

    static func from(status: Int, body: Data) -> ServiceError {
        switch status {
        case 403: return .notAllowed
        case 404: return .notOffered
        case 501: return .unsupported
        default:
            if let code = ServiceAnswer.code(body) { return .coded(code: code, error: ServiceAnswer.reason(body)) }
            if let reason = ServiceAnswer.reason(body) { return .refused(reason) }
            return .status(status)
        }
    }

    static func from(_ error: DeckError) -> ServiceError {
        switch error {
        case let .refused(reason, _): return .refused(reason)
        case .unknownOutcome: return .unknownOutcome
        case .notSent: return .notSent
        case let .status(code): return from(status: code, body: Data())
        case .badAnswer: return .badAnswer
        }
    }
}

/// The `{ok, error, code}` answers of the integration routes.
public enum ServiceAnswer {
    /// The `error` text of a JSON answer, if it has one.
    public static func reason(_ body: Data) -> String? {
        guard let value = try? JSONDecoder().decode(JSONValue.self, from: body),
              let text = value["error"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty
        else { return nil }
        return text
    }

    /// The `code` of a JSON refusal (Discord share and soundboard), for a phone-side sentence.
    public static func code(_ body: Data) -> String? {
        (try? JSONDecoder().decode(JSONValue.self, from: body))?["code"]?.stringValue
    }
}

/// Reads and commands of the integration widgets for one host. Built on that host's `DeckClient` (S6): the
/// `POST /api/controls/<integration>/…` routes answer like deck commands (`{ok, error}` with 200) and go through
/// `DeckClient.post`; `/api/obs` and `/api/discord` answer 400 `{error}` and go through `sendCommandAnswer`. Every
/// POST is sent once. Bound to the host it was made with.
@MainActor
public final class ServiceClient {
    public let deck: DeckClient
    public nonisolated let hostID: HostID
    private let host: any ServiceHost
    /// The web panel's budget for integration calls: a Spotify play checks playback up to ten times before it answers.
    public static let timeout: TimeInterval = 20

    public init(host: any ServiceHost) {
        self.host = host
        hostID = host.id
        deck = DeckClient(host: host)
    }

    /// One GET, decoded. 403/404/501 and other statuses become a `ServiceError`.
    public func read<T: Decodable>(_ path: String, as type: T.Type = T.self) async throws -> T {
        let (status, body) = try await rawRead(path)
        guard status == 200 else { throw ServiceError.from(status: status, body: body) }
        do { return try JSONDecoder().decode(T.self, from: body) } catch { throw ServiceError.badAnswer }
    }

    /// One GET as bytes (images); nil unless 200 with a body.
    public func image(_ path: String) async -> Data? {
        guard let (status, body) = try? await rawRead(path), status == 200, !body.isEmpty else { return nil }
        return body
    }

    /// A `/api/controls/…` command: 200 `{ok, error}`; throws `.refused` with the agent's reason when `ok` is false.
    /// `slow` (Spotify, Plex): waits up to `timeout` for the answer instead of the deck client's state timeout.
    @discardableResult
    public func deckAction(_ path: String, slow: Bool = false) async throws -> DeckResult {
        let result: DeckResult
        if slow {
            let body = try await action(path)
            guard let decoded = try? JSONDecoder().decode(DeckResult.self, from: body) else { throw ServiceError.badAnswer }
            result = decoded
        } else {
            do {
                result = try await deck.post(path)
            } catch let error as DeckError {
                throw ServiceError.from(error)
            }
        }
        guard result.ok else { throw ServiceError.refused(result.error ?? L("The computer did not do this.")) }
        return result
    }

    /// A command answered 200 when done and 4xx `{error}` when refused. Returns the 200 body.
    @discardableResult
    public func action(_ path: String) async throws -> Data {
        let status: Int
        let body: Data
        do {
            (status, body) = try await host.sendCommandAnswer(path, timeout: Self.timeout)
        } catch let error as HostCommandError {
            switch error {
            case .noAddress: throw ServiceError.notSent
            case .noAnswer: throw ServiceError.unknownOutcome
            case let .refused(code): throw ServiceError.from(status: code, body: Data())
            case .badAnswer: throw ServiceError.badAnswer
            }
        } catch let error as ServiceError {
            throw error
        } catch {
            throw ServiceError.unknownOutcome
        }
        guard status == 200 else { throw ServiceError.from(status: status, body: body) }
        if let value = try? JSONDecoder().decode(JSONValue.self, from: body), value["ok"]?.boolValue == false {
            throw ServiceError.refused(ServiceAnswer.reason(body) ?? L("The computer did not do this."))
        }
        return body
    }

    private func rawRead(_ path: String) async throws -> (status: Int, body: Data) {
        do {
            return try await host.serviceRead(path, timeout: Self.timeout)
        } catch let error as DeckError {
            throw ServiceError.from(error)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw ServiceError.unknownOutcome
        }
    }
}

/// Query strings for the integration routes: every value percent-encoded, so an id never adds a parameter.
public enum ServicePath {
    public static func make(_ path: String, _ query: [(String, String?)] = []) -> String {
        let pairs = query.compactMap { name, value in value.map { "\(name)=\(DeckPath.encode($0))" } }
        return pairs.isEmpty ? path : path + "?" + pairs.joined(separator: "&")
    }
}
