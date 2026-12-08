import Foundation

/// The macOS phone bridge's switches as one host reports them in `GET /api/config` (`config.bridge`,
/// `A/Config.cs` `BridgeConfig`). Nothing here is a secret.
public struct BridgeSettings: Equatable, Sendable {
    /// "Share copied text with the phone": the bridge stream and the clipboard POST answer 403 while it is off.
    public var clipboard: Bool
    public var notifications: Bool
    /// Whether the computer has a bridge at all (macOS only). Nil when the agent does not say.
    public var supported: Bool?

    public init(clipboard: Bool, notifications: Bool = false, supported: Bool? = nil) {
        self.clipboard = clipboard
        self.notifications = notifications
        self.supported = supported
    }

    /// The settings in one host's config (`config.config`), or nil when it has no `bridge` object.
    public init?(config: JSONValue?) {
        guard let bridge = config?["bridge"], bridge.objectValue != nil else { return nil }
        clipboard = bridge["clipboard"]?.boolValue ?? false
        notifications = bridge["notifications"]?.boolValue ?? false
        supported = bridge["supported"]?.boolValue
    }
}

/// One `event: clipboard` frame of `GET /api/bridge/stream`: `data: {"seq":7,"text":"..."}` (`A/BridgeApi.cs` `EventFrame`).
public struct BridgeClipboardEvent: Decodable, Equatable, Sendable {
    public var seq: Int64?
    public var text: String

    public init(seq: Int64?, text: String) {
        self.seq = seq
        self.text = text
    }

    /// The text of a clipboard frame; nil for any other event, a bad frame or an empty text.
    public static func parse(_ frame: SSEFrame) -> BridgeClipboardEvent? {
        guard frame.event == "clipboard",
              let event = try? JSONDecoder().decode(BridgeClipboardEvent.self, from: Data(frame.data.utf8)),
              !event.text.isEmpty else { return nil }
        return event
    }

    /// The agent numbers its events in decimal; anything else is not sent back as `Last-Event-ID`
    /// (`A/BridgeApi.cs` `LastEventId` treats it as no header).
    public static func isValidEventID(_ id: String) -> Bool {
        (1...18).contains(id.count) && id.allSatisfy { $0.isASCII && $0.isNumber }
    }
}

/// What one host's Mac → phone side is doing, for its bridge screen.
public enum BridgeReceiveStatus: Equatable, Sendable {
    /// This phone's own switch for that computer is off: nothing is asked.
    case phoneOff
    /// The app is not in front (or the connection is stopped); copies made within two minutes arrive on return.
    case paused
    /// Waiting for the computer's config, connecting, or reconnecting after the computer could not be reached.
    case waiting
    /// The stream is open: text copied on the Mac lands on this device's clipboard.
    case connected
    /// "Share copied text with the phone" is off on the computer (config, or the stream answered 403).
    case macOff
    /// The computer has no bridge: not a Mac, or an agent without one (config, 404 or 501).
    case notSupported
    /// The computer refused this device's key (401): pair again.
    case pairAgain
}

/// How one phone → Mac send ended.
public enum BridgeSendResult: Equatable, Sendable {
    case sent
    /// Empty or only whitespace: nothing was sent.
    case nothingToSend
    /// Over the agent's 64 KiB limit: not sent (or refused with 413).
    case tooLarge
    /// 403: the computer's clipboard switch is off (a 403 while the host refuses this device's key is `pairAgain`).
    case macOff
    /// 404 or 501: the computer has no bridge.
    case notSupported
    /// 401: the computer refused this device's key.
    case pairAgain
    /// No connection could be made: nothing reached the computer.
    case unreachable(String)
    /// The request went out but no answer came back: the text may already be on the computer. Never resent.
    case unknown
    /// Any other answer.
    case failed(status: Int)

    /// The agent's answer to `POST /api/bridge/clipboard` (`A/BridgeApi.cs` `PostClipboardAsync`). A 403 is the
    /// clipboard switch only with `{"error":"off"}`; the stock Wi-Fi listener refuses a key it no longer accepts
    /// with an empty 403 (and the request gate with "not allowed here").
    public init(status: Int, body: Data) {
        if status == 403 {
            let error = (try? JSONSerialization.jsonObject(with: body) as? [String: Any])?["error"] as? String
            self = error == "off" ? .macOff : .pairAgain
        } else {
            self.init(status: status)
        }
    }

    public init(status: Int) {
        switch status {
        case 200: self = .sent
        case 400: self = .nothingToSend
        case 401: self = .pairAgain
        case 403: self = .macOff
        case 404, 405, 501: self = .notSupported
        case 413: self = .tooLarge
        default: self = .failed(status: status)
        }
    }

    public var succeeded: Bool { self == .sent }
}

/// The text rules the agent applies, checked before sending so a request that would be refused is not sent.
public enum BridgeText {
    /// The most text the agent takes, in UTF-8 bytes (`ClipboardBridge` limit; larger gets 413).
    public static let maxBytes = 64 * 1024

    /// Why `text` is not sent, or nil when it may be.
    public static func refusal(_ text: String?) -> BridgeSendResult? {
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .nothingToSend }
        if text.utf8.count > maxBytes { return .tooLarge }
        return nil
    }
}

/// How the bridge stream reconnects. Follows the Android client (`kt/ClipboardService.kt`): the agent only pings
/// every 15 s, so silence is allowed for 40 s; failures back off from 2 s to a minute; a refusal (403/404/501/401)
/// is asked again once a minute, or at once when the computer's config changes.
public struct BridgeTiming: Equatable, Sendable {
    public var idleTimeout: TimeInterval
    public var reopenDelay: TimeInterval
    public var initialBackoff: TimeInterval
    public var maxBackoff: TimeInterval
    public var refusedRetry: TimeInterval

    public init(idleTimeout: TimeInterval = 40, reopenDelay: TimeInterval = 0.3, initialBackoff: TimeInterval = 2,
                maxBackoff: TimeInterval = 60, refusedRetry: TimeInterval = 60) {
        self.idleTimeout = idleTimeout
        self.reopenDelay = reopenDelay
        self.initialBackoff = initialBackoff
        self.maxBackoff = maxBackoff
        self.refusedRetry = refusedRetry
    }

    public static let standard = BridgeTiming()

    /// Before the next attempt: short after a stream that opened, `refusedRetry` after a refusal, else backoff.
    public func delay(opened: Bool, refused: Bool, failures: Int) -> TimeInterval {
        if opened { return reopenDelay }
        if refused { return refusedRetry }
        let exponent = Double(min(max(failures - 1, 0), 16))
        return min(initialBackoff * pow(2, exponent), maxBackoff)
    }
}

extension AgentRequest {
    /// `GET /api/bridge/stream` with `Last-Event-ID` when one was received from this host.
    public static func bridgeStream(host: String, port: Int, token: String, identity: ClientIdentity,
                                    lastEventID: String?, idleTimeout: TimeInterval = BridgeTiming.standard.idleTimeout) -> URLRequest? {
        var request = get(host: host, port: port, path: "/api/bridge/stream", token: token, identity: identity)
        request?.timeoutInterval = idleTimeout
        request?.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        if let lastEventID, BridgeClipboardEvent.isValidEventID(lastEventID) {
            request?.setValue(lastEventID, forHTTPHeaderField: "Last-Event-ID")
        }
        return request
    }

    /// `POST /api/bridge/clipboard` with `{"text": …}`. Sent once; never retried (`agent-compatibility.md`).
    public static func bridgeClipboard(host: String, port: Int, token: String, identity: ClientIdentity, text: String) -> URLRequest? {
        guard let url = url(host: host, port: port, path: "/api/bridge/clipboard"),
              let body = try? JSONSerialization.data(withJSONObject: ["text": text]) else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = stateTimeout
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        identify(&request, identity: identity)
        request.httpBody = body
        return request
    }
}

/// Sends text to one computer's clipboard over one address. Shared by the app (through the host's connection) and
/// the Share extension (which has no connection of its own).
public enum BridgeClipboardSender {
    /// Sends `text` once to `host:port`. A request that may have reached the agent is never sent again: only a
    /// connection that could not be made at all reports `.unreachable`.
    public static func send(_ text: String, host: String, port: Int, token: String, identity: ClientIdentity,
                            transport: any AgentTransport) async -> BridgeSendResult {
        if let refusal = BridgeText.refusal(text) { return refusal }
        guard let request = AgentRequest.bridgeClipboard(host: host, port: port, token: token, identity: identity, text: text) else {
            return .unreachable(L("The address \(host) is not valid."))
        }
        do {
            let (response, body) = try await transport.send(request)
            return BridgeSendResult(status: response.statusCode, body: body)
        } catch let error as TransportError {
            switch error {
            case .cannotConnect, .certificateMismatch:
                return .unreachable(L(HostConnection.describe(error, address: host)))
            case .timedOut, .cancelled, .other:
                return .unknown
            }
        } catch {
            return .unknown
        }
    }
}
