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

    public static let test = ClientIdentity(appVersion: "0.0.0-test", deviceID: "00000000-0000-0000-0000-000000000000", model: "test")
}

/// Builds the agent requests this app sends. Only GET and the pairing POST exist so far; requests never carry an
/// `Origin` header (the agent refuses Wi-Fi requests with one).
public enum AgentRequest {
    public static let stateTimeout: TimeInterval = 8
    public static let claimTimeout: TimeInterval = 8

    public static func url(host: String, port: Int, path: String) -> URL? {
        guard path.hasPrefix("/") else { return nil }
        return URL(string: "https://\(host):\(port)\(path)")
    }

    /// `GET /api/state` with the host's Bearer token.
    public static func state(host: String, port: Int, token: String, identity: ClientIdentity) -> URLRequest? {
        guard let url = url(host: host, port: port, path: "/api/state") else { return nil }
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

    static func identify(_ request: inout URLRequest, identity: ClientIdentity) {
        request.setValue(identity.appVersion, forHTTPHeaderField: "X-PhoneBox-App")
        request.setValue("ios", forHTTPHeaderField: "X-PhoneBox-Platform")
        request.setValue(identity.deviceID, forHTTPHeaderField: "X-PhoneBox-Device")
        request.setValue(identity.model, forHTTPHeaderField: "X-PhoneBox-Model")
    }
}
