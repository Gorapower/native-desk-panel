// Behavior reproduced from PhoneBox `android/app/src/main/assets/www/widgets/camera.js` (states, frame pacing) and
// `www/widgets/photos.js` (list refresh, shuffle, interval, captions).
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
import Foundation

// Camera (`camera`, agent 0.9.18+): `config.cameras` lists `{id, fps, screen}`; frames come from
// `GET /api/camera?widget=<page>/<widget>[&fresh=1][&screen=1]` (JPEG, 204 for "same frame", JSON `{state}` otherwise).
// Photo frame (`photos`, agent 0.9.15+): `GET /api/photos`, `/api/photos/{id}` and `/api/photos/{id}/name?widget=`.

/// One camera of `config.cameras` (no name or address reaches the phone).
public struct CameraSource: Equatable, Sendable {
    public var id: String
    /// 1…10 frames a second.
    public var fps: Int
    /// This computer's screen (Windows only).
    public var screen: Bool

    public static func all(config: JSONValue?) -> [CameraSource] {
        (config?["cameras"]?.arrayValue ?? []).compactMap { raw in
            guard let id = raw["id"]?.stringValue, !id.isEmpty else { return nil }
            let fps = Int(raw["fps"]?.doubleValue ?? 5)
            return CameraSource(id: id, fps: min(max(fps, 1), 10), screen: raw["screen"]?.boolValue == true)
        }
    }
}

public struct CameraOptions: Sendable {
    public var camera: String?
    /// `contain` shows the whole picture; `cover` (default) fills the card.
    public var fill: Bool
    public var caption: String?

    public init(_ options: JSONValue) {
        let o = DeckOptions(options)
        camera = o.string("camera")
        fill = o.string("fit") != "contain"
        caption = o.string("caption")
    }

    /// The camera the widget picked, from the computer's list.
    public func source(config: JSONValue?) -> CameraSource? {
        guard let camera else { return nil }
        return CameraSource.all(config: config).first { $0.id == camera }
    }

    public static func path(widget: WidgetKey, fresh: Bool, screen: Bool) -> String {
        ServicePath.make("/api/camera", [("widget", widget.agentReference), ("fresh", fresh ? "1" : nil),
                                         ("screen", screen ? "1" : nil)])
    }
}

/// One answer of `GET /api/camera`.
public enum CameraAnswer: Equatable, Sendable {
    case frame(Data)
    /// 204: this widget already has the newest frame.
    case same
    /// A `{state}` answer (or a bare status).
    case state(String)
    /// No answer.
    case offline

    public init(status: Int, body: Data) {
        switch status {
        case 200 where !body.isEmpty: self = .frame(body)
        case 204: self = .same
        default:
            if let state = (try? JSONDecoder().decode(JSONValue.self, from: body))?["state"]?.stringValue {
                self = .state(state)
            } else {
                self = .state(status == 403 ? "not-allowed" : "http-\(status)")
            }
        }
    }

    /// Seconds before the next request.
    public func delay(fps: Int) -> TimeInterval {
        switch self {
        case .frame, .same: return 1 / Double(min(max(fps, 1), 10))
        case .offline: return 3
        case let .state(state):
            return ["pick", "unknown", "screen-off", "screen-wifi", "not-allowed"].contains(state) ? 5 : 1.5
        }
    }

    /// The `/api/config` camera list changed (the source is or is no longer the screen): read the layout again.
    public var needsConfig: Bool { self == .state("screen-changed") }

    /// What the card shows instead of a picture.
    public var message: String? {
        switch self {
        case .frame, .same: return nil
        case .offline: return L("Offline")
        case let .state(state):
            switch state {
            case "pick": return L("Choose a camera in this widget’s settings on the computer.")
            case "starting", "screen-changed": return L("Connecting to the camera…")
            case "no-ffmpeg": return L("Install ffmpeg on the computer to show cameras.")
            case "unreachable": return L("The computer can’t reach the camera.")
            case "login": return L("The camera refused the user name or password.")
            case "busy": return L("Too many cameras at once.")
            case "unknown": return L("Save this page on the computer to see the camera.")
            case "screen-off": return L("Showing the screen is off on the computer (Windows only).")
            case "screen-wifi": return L("Turn on “Also to a phone over Wi-Fi” for the screen camera on the computer.")
            case "not-allowed": return ServiceError.notAllowed.message
            default: return L("No picture from the camera.")
            }
        }
    }
}

/// `GET /api/photos`.
public struct PhotoFrameList: Decodable, Equatable, Sendable {
    public var ids: [String]
    /// Shown as it is ("No photos in the folder").
    public var error: String?
    public var scanning: Bool

    public init(ids: [String], error: String? = nil, scanning: Bool = false) {
        self.ids = ids
        self.error = error
        self.scanning = scanning
    }

    enum CodingKeys: String, CodingKey { case ids, error, scanning }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ids = c.lenient(.ids) ?? []
        error = c.lenient(.error, String.self).flatMap { $0.isEmpty ? nil : $0 }
        scanning = c.lenient(.scanning) ?? false
    }

    public static let path = "/api/photos"

    public static func picturePath(_ id: String) -> String { "/api/photos/" + DeckPath.encode(id) }

    public static func namePath(_ id: String, widget: WidgetKey) -> String {
        ServicePath.make("/api/photos/\(DeckPath.encode(id))/name", [("widget", widget.agentReference)])
    }

    /// Why there is no picture to show.
    public var message: String? {
        guard ids.isEmpty else { return nil }
        if scanning { return L("Looking for photos…") }
        return error ?? L("Choose a photo folder in the computer’s settings (General).")
    }
}

public struct PhotoFrameOptions: Sendable {
    /// Seconds per picture, 5…3600 (default 30).
    public var interval: TimeInterval
    public var fill: Bool
    public var shuffle: Bool
    public var filename: Bool

    public init(_ options: JSONValue) {
        let o = DeckOptions(options)
        interval = TimeInterval(min(max(o.int("interval") ?? 30, 5), 3600))
        fill = o.string("fit") != "contain"
        shuffle = o.bool("shuffle") ?? true
        filename = o.bool("filename") ?? false
    }
}

/// The photo frame's order: shuffled unless `shuffle` is off, reshuffled after each full pass; kept while the id
/// list does not change. The list is asked for again every 10 minutes (a minute while scanning or after a failure).
public struct PhotoFrameOrder: Equatable, Sendable {
    public static let listLifetime: TimeInterval = 600
    public static let listRetry: TimeInterval = 60
    public static let pictureRetry: TimeInterval = 5

    public private(set) var ids: [String] = []
    public private(set) var order: [String] = []
    public private(set) var position = 0
    public let shuffle: Bool

    public init(shuffle: Bool) { self.shuffle = shuffle }

    /// A new list: reordered only when the ids changed.
    public mutating func update(_ list: [String], using rng: inout some RandomNumberGenerator) {
        guard list != ids else { return }
        ids = list
        order = shuffle ? list.shuffled(using: &rng) : list
        position = 0
    }

    /// The next picture, or nil without any.
    public mutating func next(using rng: inout some RandomNumberGenerator) -> String? {
        guard !order.isEmpty else { return nil }
        if position >= order.count {
            if shuffle { order.shuffle(using: &rng) }
            position = 0
        }
        defer { position += 1 }
        return order[position]
    }
}
