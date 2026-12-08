// Rules adapted from PhoneBox android/app/src/main/assets/www/widgets/console.js (`W['app-console']`); routes and
// answers from agent/PhoneBox.Agent/Program.cs and AppConsole.cs.
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
import Foundation

/// `GET /api/console?widget=<page>/<widget>`: the profile that matches the app in front on the computer (labels only;
/// the key combinations stay on the computer). 404 when this widget is not on an enabled page of this phone.
public struct AppConsoleState: Decodable, Equatable, Sendable {
    /// Windows only; other agents answer `supported: false`.
    public var supported: Bool
    /// The widget's "Send keys to the computer" option, as the agent reads it.
    public var control: Bool
    public var profile: Profile?

    public init(supported: Bool, control: Bool, profile: Profile? = nil) {
        self.supported = supported
        self.control = control
        self.profile = profile
    }

    public struct Profile: Decodable, Equatable, Sendable {
        public var id: String
        public var label: String
        public var keys: [String]
        public var dial: Dial

        public init(id: String, label: String, keys: [String], dial: Dial = Dial()) {
            self.id = id
            self.label = label
            self.keys = keys
            self.dial = dial
        }

        enum CodingKeys: String, CodingKey { case id, label, keys, dial }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            label = (try? c.decodeIfPresent(String.self, forKey: .label)) ?? id
            keys = (try? c.decodeIfPresent([String].self, forKey: .keys)) ?? []
            dial = (try? c.decodeIfPresent(Dial.self, forKey: .dial)) ?? Dial()
        }
    }

    public struct Dial: Decodable, Equatable, Sendable {
        public var left: Bool
        public var right: Bool
        public var press: Bool

        public init(left: Bool = false, right: Bool = false, press: Bool = false) {
            self.left = left
            self.right = right
            self.press = press
        }

        public var isEmpty: Bool { !left && !right && !press }
    }

    enum CodingKeys: String, CodingKey { case supported, control, profile }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        supported = (try? c.decodeIfPresent(Bool.self, forKey: .supported)) ?? false
        control = (try? c.decodeIfPresent(Bool.self, forKey: .control)) ?? false
        profile = try? c.decodeIfPresent(Profile.self, forKey: .profile)
    }
}

/// What the App console widget shows, from the agent's answer and the widget's own options.
public struct AppConsoleModel: Equatable, Sendable {
    public enum Status: Equatable, Sendable {
        case loading
        /// 404: not one of this phone's widgets on the computer (or an older agent).
        case notOnPhone
        case unreachable
        case windowsOnly
        case noProfile
        /// Keys are shown but not sent: "Send keys to the computer" is off.
        case controlOff
        case ready
    }

    public var status: Status
    public var profile: AppConsoleState.Profile?
    public var showDial: Bool

    /// - Parameters:
    ///   - answer: the last answer, nil before one.
    ///   - refused: the last read was refused with 404.
    ///   - unreachable: the last read got no answer.
    public init(answer: AppConsoleState?, refused404: Bool = false, unreachable: Bool = false, options: JSONValue) {
        let control = options["control"]?.boolValue == true
        let dialOption = options["dial"]?.boolValue != false
        guard let answer else {
            status = refused404 ? .notOnPhone : unreachable ? .unreachable : .loading
            profile = nil
            showDial = false
            return
        }
        profile = answer.profile
        let usable = answer.profile != nil && answer.control && control
        showDial = usable && dialOption && !(answer.profile?.dial.isEmpty ?? true)
        if !answer.supported { status = .windowsOnly }
        else if answer.profile == nil { status = .noProfile }
        else if !answer.control || !control { status = .controlOff }
        else { status = .ready }
    }

    public var keysEnabled: Bool { status == .ready }

    public var message: String? {
        switch status {
        case .loading: return L("Loading…")
        case .notOnPhone: return L("This console isn't on one of this device's pages on the computer")
        case .unreachable: return L("The computer did not answer")
        case .windowsOnly: return L("The app console needs a Windows computer")
        case .noProfile: return L("No keys set for the app in front")
        case .controlOff: return L("Turn on \u{201C}Send keys to the computer\u{201D} in this widget's settings")
        case .ready: return nil
        }
    }

    public static func statePath(page: String, widget: String) -> String {
        "/api/console?widget=\(AgentQuery.encode("\(page)/\(widget)"))"
    }

    /// Pressing key `index` of the profile.
    public static func keyPath(profile: String, index: Int, page: String, widget: String) -> String {
        "/api/console/\(AgentQuery.encode(profile))/k\(index)?widget=\(AgentQuery.encode("\(page)/\(widget)"))"
    }

    /// `clicks` dial steps (negative: left), sent as one request of at most 5.
    public static func dialPath(profile: String, clicks: Int, page: String, widget: String) -> String? {
        let n = max(-maxClicksPerRequest, min(maxClicksPerRequest, clicks))
        guard n != 0 else { return nil }
        return "/api/console/\(AgentQuery.encode(profile))/\(n > 0 ? "dial-right" : "dial-left")?times=\(abs(n))&widget=\(AgentQuery.encode("\(page)/\(widget)"))"
    }

    public static func pressPath(profile: String, page: String, widget: String) -> String {
        "/api/console/\(AgentQuery.encode(profile))/dial-press?widget=\(AgentQuery.encode("\(page)/\(widget)"))"
    }

    /// The agent clamps `times` to 1…5.
    public static let maxClicksPerRequest = 5
    /// One dial click per 24° of turn.
    public static let degreesPerClick = 24.0
    /// The stock panel asks about the app in front at most every 1.5 s while the widget shows.
    public static let pollInterval: TimeInterval = 1.5
}

/// Turns a dial's rotation into clicks: one per 24°, only in directions the profile binds.
public struct DialAccumulator: Equatable, Sendable {
    public private(set) var turned = 0.0

    public init() {}

    /// Adds `degrees` of turn (positive: clockwise) and returns the whole clicks it completed (positive: right).
    public mutating func add(_ degrees: Double, dial: AppConsoleState.Dial) -> Int {
        turned += degrees
        var clicks = 0
        while abs(turned) >= AppConsoleModel.degreesPerClick {
            let dir = turned > 0 ? 1 : -1
            turned -= Double(dir) * AppConsoleModel.degreesPerClick
            if dir > 0 ? dial.right : dial.left { clicks += dir }
        }
        return clicks
    }

    public mutating func reset() { turned = 0 }
}
