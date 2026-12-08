import Foundation

/// The headers the agent uses to recognise the app: `X-PhoneBox-Platform: ios` keeps the agent from comparing this
/// app's version with its Android APK (no false update prompts); the device id lets the agent list this device.
public struct ClientIdentity: Sendable, Equatable {
    public var appVersion: String
    public var deviceID: String
    public var model: String

    public init(appVersion: String, deviceID: String, model: String) {
        self.appVersion = appVersion
        self.deviceID = deviceID
        self.model = model
    }

    /// The agent keys per-phone pages, the home page, display settings and targeted page switches by
    /// `X-PhoneBox-Device`, and ignores an id that is not 1–32 ASCII letters and digits (`PhoneRegistry.Touch`).
    public static func isValidDeviceID(_ id: String) -> Bool {
        (1...32).contains(id.count) && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }

    /// A device id the agent accepts, kept stable: a stored id is reused when valid, and an older UUID-style id
    /// (36 characters with dashes) keeps its 32 hex digits. Otherwise a new random 32-hex-digit id is made.
    public static func deviceID(stored: String?, makeNew: () -> UUID = UUID.init) -> String {
        if let stored {
            if isValidDeviceID(stored) { return stored }
            let compact = String(stored.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }.prefix(32))
            if isValidDeviceID(compact) { return compact }
        }
        return makeNew().uuidString.lowercased().replacingOccurrences(of: "-", with: "")
    }
}

/// Builds the agent requests this app sends. Only GETs and the pairing POST exist so far; requests never carry an
/// `Origin` header (the agent refuses Wi-Fi requests with one).
public enum AgentRequest {
    public static let stateTimeout: TimeInterval = 8
    public static let claimTimeout: TimeInterval = 8
    /// The longest silence allowed on `/api/stream` before it counts as broken. The agent sends a state every second.
    public static let streamIdleTimeout: TimeInterval = 6

    public static func url(host: String, port: Int, path: String) -> URL? {
        guard path.hasPrefix("/") else { return nil }
        return URL(string: "https://\(host):\(port)\(path)")
    }

    /// `GET /api/state` with the host's Bearer token; with `ev`, also the events after that sequence number.
    public static func state(host: String, port: Int, token: String, identity: ClientIdentity, ev: Int64? = nil) -> URLRequest? {
        get(host: host, port: port, path: ev.map { "/api/state?ev=\($0)" } ?? "/api/state", token: token, identity: identity)
    }

    /// `GET /api/stream`, the agent's server-sent events. Carries the device id so per-device events reach it.
    public static func stream(host: String, port: Int, token: String, identity: ClientIdentity) -> URLRequest? {
        var request = get(host: host, port: port, path: "/api/stream", token: token, identity: identity)
        request?.timeoutInterval = streamIdleTimeout
        request?.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        return request
    }

    /// An authenticated `GET` of an agent path (`/api/config`, `/api/push`…). A GET may be sent again or to another
    /// address; commands (POST) never are.
    public static func get(host: String, port: Int, path: String, token: String, identity: ClientIdentity) -> URLRequest? {
        guard let url = url(host: host, port: port, path: path) else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = stateTimeout
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        identify(&request, identity: identity)
        return request
    }

    /// `POST /api/pair/claim` with `{"code": …}`. No token yet: the code is what the agent checks.
    public static func claim(host: String, port: Int, code: String, identity: ClientIdentity) -> URLRequest? {
        guard let url = url(host: host, port: port, path: "/api/pair/claim") else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = claimTimeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        identify(&request, identity: identity)
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["code": code])
        return request
    }

    /// An authenticated `POST` of an agent command with no body. Sent once, to one address: never retried.
    public static func command(host: String, port: Int, path: String, token: String, identity: ClientIdentity) -> URLRequest? {
        guard let url = url(host: host, port: port, path: path) else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = stateTimeout
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        identify(&request, identity: identity)
        return request
    }

    static func identify(_ request: inout URLRequest, identity: ClientIdentity) {
        request.setValue(identity.appVersion, forHTTPHeaderField: "X-PhoneBox-App")
        request.setValue("ios", forHTTPHeaderField: "X-PhoneBox-Platform")
        request.setValue(identity.deviceID, forHTTPHeaderField: "X-PhoneBox-Device")
        request.setValue(identity.model, forHTTPHeaderField: "X-PhoneBox-Model")
    }
}
