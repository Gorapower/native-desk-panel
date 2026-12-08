import Foundation

/// One Control Deck command: `POST /api/controls/command/{kind}?id=&op=&value=&muted=&lease=` (`Program.cs` and
/// `ControlDeck.Act` in agent 0.10.19). The agent answers 200 with a `DeckResult` whether or not it carried it out.
/// Every command is sent once: none is safe to repeat (a toggle, a step, a power action).
public enum DeckCommand: Equatable, Sendable {
    /// Volume (0…100) and/or mute of an output or microphone; `channel` sets one side for the balance widget.
    case device(id: String, volume: Int? = nil, muted: Bool? = nil, channel: DeckChannel? = nil)
    /// Volume and/or mute of an application (`application:<name>` or a session id).
    case session(id: String, volume: Int? = nil, muted: Bool? = nil)
    /// Makes a device the default for `role` ("all", "console", "media", "communications").
    case defaultDevice(id: String, role: String)
    /// A media player: `playpause`, `next`, `prev`, `seek` (ms), `shuffle` (0/1), `repeat` (0 none, 1 track, 2 list).
    case media(player: String, op: String, value: Int64? = nil)
    case pttBegin(device: String)
    case pttRenew(lease: String)
    case pttEnd(lease: String)
    case profile(id: String)
    case duck(on: Bool, level: Int)
    /// Pauses `player` in `minutes`; 0 cancels.
    case sleep(player: String, minutes: Int)
    case panic
    case micsCameraOff
    case micsOn
    /// Stops one sound or radio, or every one (`id` nil).
    case soundStop(id: String?)
    /// A configured binding or `shortcut:<id>`; `op` is "", "focus", "toggle" or "stop".
    case action(id: String, op: String = "", value: Int? = nil)
    case brightness(monitor: String, value: Int)
    /// -1 the previous virtual desktop, 1 the next.
    case desktop(step: Int)
    case powerPlan(id: String)
    /// Asks for a single-use confirmation nonce for `action` (sleep, restart, shutdown, hibernate).
    case powerArm(action: PowerAction)
    /// Carries out `action` with the nonce from `powerArm`, 1.5 to 6 seconds after it was issued.
    case power(action: PowerAction, nonce: String)
    case lock
    case monitorOff
    case equalizerOn
    case equalizerOff
    case equalizerReset
    /// `gain` in tenths of a dB.
    case equalizerBand(index: Int, tenthsDB: Int)

    public var kind: String {
        switch self {
        case .device: return "device"
        case .session: return "session"
        case .defaultDevice: return "default"
        case .media: return "media"
        case .pttBegin, .pttRenew, .pttEnd: return "ptt"
        case .profile: return "profile"
        case .duck: return "duck"
        case .sleep: return "sleep"
        case .panic: return "panic"
        case .micsCameraOff: return "mics-camera-off"
        case .micsOn: return "mics-on"
        case .soundStop: return "sound-stop"
        case .action: return "action"
        case .brightness: return "brightness"
        case .desktop: return "desktop"
        case .powerPlan: return "power-plan"
        case .powerArm: return "power-arm"
        case .power: return "power"
        case .lock: return "lock"
        case .monitorOff: return "monitor-off"
        case .equalizerOn, .equalizerOff, .equalizerReset, .equalizerBand: return "equalizer"
        }
    }

    /// The query, in a fixed order.
    public var query: [(name: String, value: String)] {
        var q: [(String, String)] = []
        func add(_ name: String, _ value: String?) { if let value { q.append((name, value)) } }
        switch self {
        case let .device(id, volume, muted, channel):
            add("id", id); add("op", channel?.rawValue); add("value", volume.map(String.init)); add("muted", muted.map(String.init))
        case let .session(id, volume, muted):
            add("id", id); add("value", volume.map(String.init)); add("muted", muted.map(String.init))
        case let .defaultDevice(id, role):
            add("id", id); add("op", role)
        case let .media(player, op, value):
            add("id", player); add("op", op); add("value", value.map(String.init))
        case let .pttBegin(device):
            add("id", device); add("op", "begin")
        case let .pttRenew(lease):
            add("op", "renew"); add("lease", lease)
        case let .pttEnd(lease):
            add("op", "end"); add("lease", lease)
        case let .profile(id):
            add("id", id)
        case let .duck(on, level):
            add("op", on ? "on" : "off"); add("value", String(level))
        case let .sleep(player, minutes):
            add("id", player); add("value", String(max(0, minutes)))
        case .panic, .micsCameraOff, .micsOn, .lock, .monitorOff:
            break
        case let .soundStop(id):
            add("id", id)
        case let .action(id, op, value):
            add("id", id); add("op", op.isEmpty ? nil : op); add("value", value.map(String.init))
        case let .brightness(monitor, value):
            add("id", monitor); add("value", String(value))
        case let .desktop(step):
            add("value", String(step < 0 ? -1 : 1))
        case let .powerPlan(id):
            add("id", id)
        case let .powerArm(action):
            add("id", action.rawValue)
        case let .power(action, nonce):
            add("id", action.rawValue); add("lease", nonce)
        case .equalizerOn:
            add("op", "on")
        case .equalizerOff:
            add("op", "off")
        case .equalizerReset:
            add("op", "reset")
        case let .equalizerBand(index, tenthsDB):
            add("op", "band"); add("id", String(index)); add("value", String(tenthsDB))
        }
        return q
    }

    /// `/api/controls/command/<kind>?…`, every value percent-encoded.
    public var path: String {
        let items = query.map { "\(DeckPath.encode($0.name))=\(DeckPath.encode($0.value))" }
        return "/api/controls/command/\(DeckPath.encode(kind))" + (items.isEmpty ? "" : "?" + items.joined(separator: "&"))
    }

    /// Commands that change what the deck state shows, so the shared state is read again at once afterwards.
    public var changesState: Bool {
        switch self {
        case .pttRenew: return false
        default: return true
        }
    }
}

public enum DeckChannel: String, Sendable {
    case left, right
}

public enum PowerAction: String, CaseIterable, Sendable {
    case sleep, restart, shutdown, hibernate
}

/// Running a shortcut by id: `POST /api/run/{id}`, `?hold=true` for its long-press target, `?value=<n>` for a key
/// that takes a number (`Program.cs` `RunShortcutForPhone`). Answers 200, 400 (a refused value), 429 (more than four
/// values a second for one key) or 500 (the shortcut failed; the details stay in the agent log).
public enum ShortcutRun: Equatable, Sendable {
    case tap(id: String)
    case hold(id: String)
    case value(id: String, value: Double)

    public var id: String {
        switch self {
        case let .tap(id), let .hold(id), let .value(id, _): return id
        }
    }

    public var path: String {
        let base = "/api/run/" + DeckPath.encode(id)
        switch self {
        case .tap: return base
        case .hold: return base + "?hold=true"
        case let .value(_, value): return base + "?value=" + DeckPath.encode(DeckPath.number(value))
        }
    }
}

public enum DeckPath {
    /// Percent-encodes everything but RFC 3986 unreserved characters, so an id never adds a parameter or a path step.
    public static func encode(_ text: String) -> String {
        var allowed = CharacterSet.alphanumerics.intersection(CharacterSet(charactersIn: Unicode.Scalar(0)...Unicode.Scalar(127)))
        allowed.insert(charactersIn: "-._~")
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }

    /// A number as the agent reads it: no exponent, at most twelve decimals, no trailing zeros.
    public static func number(_ value: Double) -> String {
        guard value.isFinite else { return "0" }
        if value.rounded() == value, abs(value) < 1e15 { return String(Int64(value)) }
        var text = String(format: "%.12f", value)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text == "-0" ? "0" : text
    }
}
