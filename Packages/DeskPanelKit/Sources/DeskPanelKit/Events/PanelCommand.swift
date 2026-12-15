// Behavior reproduced from PhoneBox `android/app/src/main/assets/www/main.js` (handleEvent, handleNotify) and
// `agent/PhoneBox.Agent/PushStore.cs` (PanelEvent.Reaches).
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
import Foundation

/// What one delivered `PanelEvent` asks of the panel that shows its host, read from the event's `data`.
///
/// Kinds the panel acts on (agent-compatibility.md › Reading state):
/// - `notify {title,text,level,wake,sound,vibrate,page,countdown,seconds,source,app,more}` → `.notify`
/// - `goto {page,rule,name,detail,priority,countdown,hold,now,devices}` → `.goto`; `goto {step:"next"|"prev"}` → `.step`
/// - `back {rule}` → `.back`
/// - `refresh`, `reload` → `.refresh`, `.reload` (the session reloads its resources itself)
/// Everything else (`push`, `approval`, `approval-done`, unknown kinds) is `.other`: the session or a later slice
/// handles it.
public enum PanelCommand: Equatable, Sendable {
    case notify(PanelNotification)
    case goto(PageRequest)
    case step(PageStep)
    case back(rule: String)
    case refresh
    case reload
    case other(kind: String)

    /// Reads `event` for the phone whose `X-PhoneBox-Device` id is `deviceID`. Nil when the event is not for this
    /// phone (a `goto` whose `devices` list does not name it) or carries no usable data.
    public init?(_ event: PanelEvent, deviceID: String) {
        let data = event.data ?? .null
        switch event.kind {
        case "notify":
            guard case .object = data else { return nil }
            self = .notify(PanelNotification(data))
        case "goto":
            guard case .object = data, Self.reaches(data, deviceID: deviceID) else { return nil }
            // "next" and "prev" are relative and carry `step`, never `page`: a page called "next" still goes through
            // the queue.
            if let step = data["step"]?.stringValue.flatMap(PageStep.init(rawValue:)) {
                self = .step(step)
            } else if let request = PageRequest(data) {
                self = .goto(request)
            } else {
                return nil
            }
        case "back":
            guard let rule = data["rule"]?.stringValue, !rule.isEmpty else { return nil }
            self = .back(rule: rule)
        case "refresh":
            self = .refresh
        case "reload":
            self = .reload
        default:
            self = .other(kind: event.kind)
        }
    }

    /// Whether a `goto` reaches this phone: no `devices` list (every phone), or one that names `deviceID`. The agent
    /// already filters by the stream's device header (v0.10.16, `PushStore.cs`); this is the same rule on the phone.
    static func reaches(_ data: JSONValue, deviceID: String) -> Bool {
        guard let ids = data["devices"]?.arrayValue else { return true }
        guard !deviceID.isEmpty else { return false }
        return ids.contains { $0.stringValue == deviceID }
    }
}

public enum PageStep: String, Equatable, Sendable {
    case next
    case prev
}

/// A request to show a page: from a rule (`goto` with `rule`), a webhook or `/api/goto/{page}`, a macro's `page:`
/// step (`now`), or a notification that names a page.
public struct PageRequest: Equatable, Sendable {
    /// A page id, title or 1-based number, as sent.
    public var page: String
    /// The rule that asked; its `back` undoes a held switch.
    public var rule: String?
    /// The rule's or notification's name, shown on the countdown.
    public var name: String?
    public var detail: String
    /// Higher goes first; a held page is not taken over by a lower one. Default 5.
    public var priority: Int
    /// Seconds to count down before switching; nil uses `display.switchCountdownSec`.
    public var countdown: Double?
    /// Keep the page while the rule is active (only with a rule).
    public var hold: Bool
    /// Asked for on purpose (a macro's `page:` step): no touch grace, no dwell, ahead of the others.
    public var now: Bool

    public init(page: String, rule: String? = nil, name: String? = nil, detail: String = "", priority: Int = 5,
                countdown: Double? = nil, hold: Bool = false, now: Bool = false) {
        self.page = page
        self.rule = rule.flatMap { $0.isEmpty ? nil : $0 }
        self.name = name.flatMap { $0.isEmpty ? nil : $0 }
        self.detail = detail
        self.priority = priority
        self.countdown = countdown
        self.hold = hold && self.rule != nil
        self.now = now
    }

    init?(_ data: JSONValue) {
        let page: String
        switch data["page"] {
        case let .string(s)?: page = s
        case let .number(n)?: page = JSONValue.number(n).int64Value.map(String.init) ?? String(n)
        default: return nil
        }
        guard !page.isEmpty else { return nil }
        self.init(page: page, rule: data["rule"]?.stringValue, name: data["name"]?.stringValue,
                  detail: data["detail"]?.stringValue ?? "", priority: data["priority"]?.lenientInt ?? 5,
                  countdown: data["countdown"]?.lenientDouble.map { max(0, $0) }, hold: data["hold"]?.boolValue == true,
                  now: data["now"]?.boolValue == true)
    }
}

/// A `notify` event: a toast on the panel (not an iOS notification), with an optional chime, vibration and page.
public struct PanelNotification: Equatable, Sendable {
    public enum Level: String, Equatable, Sendable, Codable {
        case info
        case ok
        case warn
        case error
    }

    public var title: String
    public var text: String
    public var level: Level
    /// The level as sent (kept in the inbox).
    public var rawLevel: String
    /// Wake the night screen (S13).
    public var wake: Bool
    /// Play the notification sound; nil follows `display.notifySound`.
    public var sound: Bool?
    /// Vibrate (default true).
    public var vibrate: Bool
    /// A page to switch to, through the calm page switch.
    public var page: String?
    /// The switch's countdown, 0–30 s; nil uses the default.
    public var countdown: Double?
    /// How long the toast stays up (default 5 s, at least 1).
    public var seconds: Double
    /// One of the computer's own desktop notifications (`source: "computer"`, Linux, agent 0.11.1): shown, and kept
    /// in the inbox for this session only, never stored on the phone.
    public var fromComputer: Bool

    public init(title: String = "", text: String = "", level rawLevel: String = "info", wake: Bool = false,
                sound: Bool? = nil, vibrate: Bool = true, page: String? = nil, countdown: Double? = nil,
                seconds: Double = 5, fromComputer: Bool = false) {
        self.title = title
        self.text = text
        self.rawLevel = rawLevel
        switch rawLevel {
        case "error": level = .error
        case "ok", "success": level = .ok
        case "warn": level = .warn
        default: level = .info
        }
        self.wake = wake
        self.sound = sound
        self.vibrate = vibrate
        self.page = page
        self.countdown = countdown.map { min(30, max(0, $0)) }
        self.seconds = max(1, seconds)
        self.fromComputer = fromComputer
    }

    init(_ data: JSONValue) {
        let page: String?
        switch data["page"] {
        case let .string(s)?: page = s.isEmpty ? nil : s
        case let .number(n)?: page = JSONValue.number(n).int64Value.map(String.init) ?? String(n)
        default: page = nil
        }
        let seconds = data["seconds"]?.lenientDouble ?? 0
        let fromComputer = data["source"]?.stringValue == "computer"
        var title = data["title"]?.stringValue ?? ""
        // The computer's summary of notifications its burst limit held back, said in this phone's language.
        if fromComputer, let more = data["more"]?.int64Value, more > 0, let app = data["app"]?.stringValue {
            title = L("\(more) more from \(app)")
        }
        self.init(title: title, text: data["text"]?.stringValue ?? "",
                  level: data["level"]?.stringValue ?? "info", wake: data["wake"]?.boolValue == true,
                  sound: data["sound"]?.boolValue, vibrate: data["vibrate"]?.boolValue != false, page: page,
                  countdown: data["countdown"]?.lenientDouble, seconds: seconds > 0 ? seconds : 5,
                  fromComputer: fromComputer)
    }

    /// The page request a notification with `page` makes: named after its title, with its own countdown.
    public var pageRequest: PageRequest? {
        page.map { PageRequest(page: $0, name: title, countdown: countdown) }
    }

    /// The vibration this notification plays (Android-style pattern: wait, on, wait, on… in ms).
    public var vibration: VibrationPattern {
        level == .error ? .notifyError : .notify
    }
}
