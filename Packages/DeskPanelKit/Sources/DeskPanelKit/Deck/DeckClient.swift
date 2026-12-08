import Foundation

/// The host a deck control acts on. `HostConnection` is the only conformance in the app; tests use fakes. A
/// `DeckClient` is made for one host and never sends anything elsewhere.
@MainActor
public protocol DeckHost: AnyObject {
    nonisolated var id: HostID { get }
    /// Sends one POST, once (`HostConnection.sendCommand`).
    func sendCommand(_ path: String) async throws -> Data
    /// One GET; may be tried on the host's next address. Returns the status and body.
    func deckRead(_ path: String) async throws -> (status: Int, body: Data)
}

/// Why a deck control did not complete.
public enum DeckError: Error, Equatable, Sendable {
    /// The agent answered and did not do it; its reason (shown as it is).
    case refused(String, DeckResult?)
    /// No answer: the command may have reached the computer, so it is not sent again.
    case unknownOutcome
    /// Nothing was sent (no address).
    case notSent
    /// The agent answered with an HTTP status other than 200.
    case status(Int)
    /// The answer could not be read.
    case badAnswer

    /// A short sentence for the widget's status line.
    public var message: String {
        switch self {
        case let .refused(reason, _): return reason
        case .unknownOutcome: return L("No answer. It may still have happened on the computer.")
        case .notSent: return L("No address for this computer.")
        case let .status(code): return DeckError.describe(status: code)
        case .badAnswer: return L("The computer's answer could not be read.")
        }
    }

    static func describe(status: Int) -> String {
        switch status {
        case 401, 403: return L("The computer did not allow this.")
        case 404: return L("The computer does not offer this.")
        case 501: return L("Not supported by this computer.")
        default: return L("The computer could not do this (HTTP \(status)).")
        }
    }
}

/// Why `POST /api/run/{id}` did not run a shortcut.
public enum ShortcutRunError: Error, Equatable, Sendable {
    /// 400: the agent refused the value (out of range, not a value key) or the long press.
    case refused
    /// 429: more than four values a second for this key.
    case tooFast
    /// 500: the shortcut failed on the computer; the agent log has the details.
    case failed
    case unknownOutcome
    case notSent
    case status(Int)

    public var message: String {
        switch self {
        case .refused: return L("The computer refused this.")
        case .tooFast: return L("Too fast: at most four values a second.")
        case .failed: return L("The shortcut failed. The computer's agent log has the details.")
        case .unknownOutcome: return L("No answer. It may still have run on the computer.")
        case .notSent: return L("No address for this computer.")
        case let .status(code): return DeckError.describe(status: code)
        }
    }
}

/// Sends Control Deck commands and shortcut runs to one host and reads its deck state. Bound to the host it was
/// made with: there is no way to point it at another. Reused by the integration widgets (Discord, OBS, Spotify,
/// Plex) for their own `POST /api/controls/<integration>/…` commands through `post(_:)`.
@MainActor
public final class DeckClient {
    public let host: any DeckHost
    /// The host every command goes to.
    public nonisolated let hostID: HostID
    /// Called after every command that may have changed the deck state (to read it again at once).
    public var onChange: (() -> Void)?

    public init(host: any DeckHost) {
        self.host = host
        hostID = host.id
    }

    /// Sends a command once. Returns the agent's answer when it carried it out; throws `DeckError.refused` with
    /// the agent's reason when it did not.
    @discardableResult
    public func send(_ command: DeckCommand) async throws -> DeckResult {
        defer { if command.changesState { onChange?() } }
        let result = try await post(command.path)
        guard result.ok else { throw DeckError.refused(result.error ?? L("The computer did not do this."), result) }
        return result
    }

    /// Posts a deck-style command path once and decodes its `{ok, error, …}` answer (without checking `ok`).
    public func post(_ path: String) async throws -> DeckResult {
        let body: Data
        do {
            body = try await host.sendCommand(path)
        } catch let error as HostCommandError {
            switch error {
            case .noAddress: throw DeckError.notSent
            case .noAnswer: throw DeckError.unknownOutcome
            case let .refused(status): throw DeckError.status(status)
            case .badAnswer: throw DeckError.badAnswer
            }
        }
        guard let result = try? JSONDecoder().decode(DeckResult.self, from: body) else { throw DeckError.badAnswer }
        return result
    }

    /// Runs a shortcut once: a tap, its long press, or a value.
    public func run(_ run: ShortcutRun) async throws {
        defer { onChange?() }
        do {
            _ = try await host.sendCommand(run.path)
        } catch let error as HostCommandError {
            switch error {
            case .noAddress: throw ShortcutRunError.notSent
            case .noAnswer, .badAnswer: throw ShortcutRunError.unknownOutcome
            case .refused(400): throw ShortcutRunError.refused
            case .refused(429): throw ShortcutRunError.tooFast
            case .refused(500): throw ShortcutRunError.failed
            case let .refused(status): throw ShortcutRunError.status(status)
            }
        }
    }

    /// `GET /api/controls/state`; `levels` only from a widget that draws meters (it starts the agent's meters).
    public func state(levels: Bool) async throws -> DeckSnapshot {
        let (status, body) = try await read(levels ? "/api/controls/state?levels=true" : "/api/controls/state")
        guard status == 200 else { throw DeckError.status(status) }
        guard let snapshot = try? JSONDecoder().decode(DeckSnapshot.self, from: body) else { throw DeckError.badAnswer }
        return snapshot
    }

    /// `GET /api/controls/levels`: peaks only, cheap enough for ten reads a second.
    public func levels() async throws -> DeckLevels {
        let (status, body) = try await read("/api/controls/levels")
        guard status == 200 else { throw DeckError.status(status) }
        guard let levels = try? JSONDecoder().decode(DeckLevels.self, from: body) else { throw DeckError.badAnswer }
        return levels
    }

    /// A shortcut's picture (`GET /api/shortcuts/icon?id=`), or nil on 404 (the key shows its emoji).
    public func shortcutIcon(id: String, rev: Int64?, uploadOnly: Bool = false) async -> Data? {
        var path = "/api/shortcuts/icon?id=\(DeckPath.encode(id))"
        if uploadOnly { path += "&upload=true" }
        if let rev { path += "&v=\(rev)" }
        guard let (status, body) = try? await read(path), status == 200, !body.isEmpty else { return nil }
        return body
    }

    /// A radio station's logo (`GET /api/controls/radio-logo?id=`), or nil (the card shows initials).
    public func radioLogo(id: String, rev: String?) async -> Data? {
        let path = "/api/controls/radio-logo?id=\(DeckPath.encode(id))&v=\(DeckPath.encode(rev ?? ""))"
        guard let (status, body) = try? await read(path), status == 200, !body.isEmpty else { return nil }
        return body
    }

    private func read(_ path: String) async throws -> (status: Int, body: Data) {
        do {
            return try await host.deckRead(path)
        } catch let error as DeckError {
            throw error
        } catch {
            throw DeckError.unknownOutcome
        }
    }
}
