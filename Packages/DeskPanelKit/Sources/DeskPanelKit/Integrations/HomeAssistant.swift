// Behavior reproduced from PhoneBox `android/app/src/main/assets/www/widgets/pc.js` (the `ha` and `hadash` widgets:
// state words, switchable domains, id batches, dashboard addresses) and `agent/PhoneBox.Agent/HomeAssistant.cs`.
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
import Foundation

// Home Assistant (`ha`, agent 0.6.3+; `hadash`, 0.9.32+). Entities come through the agent, which holds the token:
// `GET /api/ha/states?ids=` and `POST /api/ha/toggle/{id}`. The dashboard has no agent route: the phone loads Home
// Assistant itself from `config.homeAssistant.url` (Home Assistant's own sign-in, inside a web view).
// Shapes from the agent 0.10.19 record `HaEntity` and `HomeAssistant.cs`.

/// `GET /api/ha/states?ids=…`.
public struct HAStates: Decodable, Equatable, Sendable {
    /// False until Home Assistant's address and token are set on the computer.
    public var configured: Bool
    /// The last read failed (entities are then the last good read).
    public var error: String?
    public var entities: [HAEntity]

    public init(configured: Bool, error: String? = nil, entities: [HAEntity] = []) {
        self.configured = configured
        self.error = error
        self.entities = entities
    }

    enum CodingKeys: String, CodingKey { case configured, error, entities }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        configured = c.lenient(.configured) ?? false
        error = c.lenient(.error, String.self).flatMap { $0.isEmpty ? nil : $0 }
        entities = c.lenient(.entities) ?? []
    }
}

public struct HAEntity: Decodable, Equatable, Sendable, Identifiable {
    public var id: String
    public var state: String
    public var name: String
    public var unit: String?
    public var deviceClass: String?
    /// Unix ms of `last_changed`; 0 when unknown.
    public var changed: Int64

    public init(id: String, state: String, name: String? = nil, unit: String? = nil, deviceClass: String? = nil,
                changed: Int64 = 0) {
        self.id = id
        self.state = state
        self.name = name ?? id
        self.unit = unit
        self.deviceClass = deviceClass
        self.changed = changed
    }

    enum CodingKeys: String, CodingKey { case id, state, name, unit, deviceClass, changed }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenient(.id) ?? ""
        state = c.lenient(.state) ?? "unknown"
        name = c.lenient(.name, String.self).flatMap { $0.isEmpty ? nil : $0 } ?? id
        unit = c.lenient(.unit, String.self).flatMap { $0.isEmpty ? nil : $0 }
        deviceClass = c.lenient(.deviceClass, String.self).flatMap { $0.isEmpty ? nil : $0 }
        changed = c.lenientInt(.changed) ?? 0
    }

    /// `light.desk` → `light`.
    public var domain: String { id.split(separator: ".", maxSplits: 1).first.map(String.init) ?? "" }

    static let onStates: Set<String> = ["on", "open", "opening", "unlocked", "playing", "home", "cleaning", "heat",
                                        "cool", "heat_cool", "auto", "detected"]

    public var isOn: Bool { Self.onStates.contains(state) }
    public var isUnavailable: Bool { state == "unavailable" }

    /// The state as the web panel words it.
    public var stateText: String {
        switch state {
        case "unknown": return "—"
        case "unavailable": return L("Unavailable")
        default: break
        }
        if domain == "binary_sensor" {
            let on = state == "on"
            switch deviceClass ?? "" {
            case "door", "window", "garage_door", "opening": return on ? L("Open") : L("Closed")
            case "motion", "occupancy", "presence": return on ? L("Detected") : L("No detection")
            case "moisture": return on ? L("Wet") : L("Dry")
            default: return on ? L("On") : L("Off")
            }
        }
        if ["scene", "script", "button", "input_button"].contains(domain) { return L("Run") }
        if let n = Double(state), n.isFinite {
            let text = abs(n) >= 100 ? String(format: "%.0f", n.rounded()) : HAEntity.oneDecimal(n)
            return unit.map { text + " " + $0 } ?? text
        }
        let words = state.replacingOccurrences(of: "_", with: " ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    static func oneDecimal(_ n: Double) -> String {
        let r = (n * 10).rounded() / 10
        return r == r.rounded() ? String(Int(r)) : String(format: "%.1f", r)
    }

    /// Domains the agent can switch (with `homeassistant.toggle`, `cover.toggle`, play/pause, run, press, lock or
    /// unlock, start or dock).
    public static let switchable: Set<String> = ["light", "switch", "fan", "input_boolean", "automation", "siren",
                                                 "humidifier", "group", "cover", "media_player", "scene", "script",
                                                 "button", "input_button", "lock", "vacuum"]

    /// An SF Symbol for the tile: by device class, then by domain.
    public var symbol: String {
        if domain == "lock" { return state == "unlocked" ? "lock.open.fill" : "lock.fill" }
        switch deviceClass ?? "" {
        case "temperature": return "thermometer.medium"
        case "humidity", "moisture": return "humidity.fill"
        case "power", "energy", "current", "voltage": return "bolt.fill"
        case "battery": return "battery.75percent"
        case "door", "garage_door": return isOn ? "door.left.hand.open" : "door.left.hand.closed"
        case "window": return "window.vertical.closed"
        case "motion", "occupancy", "presence": return "figure.walk"
        case "outlet": return "poweroutlet.type.f.fill"
        case "blind", "shade", "curtain": return "blinds.vertical.closed"
        case "speaker", "tv": return "hifispeaker.fill"
        case "illuminance": return "sun.max.fill"
        default: break
        }
        switch domain {
        case "light": return isOn ? "lightbulb.fill" : "lightbulb"
        case "switch", "input_boolean": return "power"
        case "fan": return "fan.fill"
        case "cover": return "blinds.vertical.open"
        case "media_player": return "play.rectangle.fill"
        case "scene": return "sparkles"
        case "script", "automation": return "gearshape.2.fill"
        case "button", "input_button": return "button.programmable"
        case "vacuum": return "fan.oscillation.fill"
        case "climate": return "thermometer.sun.fill"
        case "sensor": return "gauge.with.dots.needle.33percent"
        case "binary_sensor": return "circle.dotted"
        case "person", "device_tracker": return "person.fill"
        case "siren": return "light.beacon.max.fill"
        case "camera": return "video.fill"
        case "weather": return "cloud.sun.fill"
        default: return "square.dashed"
        }
    }
}

/// One tile of the `ha` widget, from its `items` (or the legacy `entities` text).
public struct HAItem: Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String?
    public var showName: Bool
    public var showIcon: Bool
    /// The widget allows switching this entity (the agent checks every toggle).
    public var control: Bool

    public init(id: String, name: String? = nil, showName: Bool = true, showIcon: Bool = true, control: Bool = false) {
        self.id = id
        self.name = name
        self.showName = showName
        self.showIcon = showIcon
        self.control = control
    }
}

public struct HAOptions: Sendable {
    public var items: [HAItem]

    public static let maxItems = 200
    /// The web panel reads every 4 s while the page is shown.
    public static let interval: TimeInterval = 4
    /// Each `ids=` stays within this many encoded characters (the web panel's batch).
    public static let maxIDsLength = 6000

    /// A missing `control` is off, as the agent reads it.
    public init(_ options: JSONValue) {
        let widgetControl = options["control"]?.boolValue == true
        var seen = Set<String>()
        var items: [HAItem] = []
        if let list = options["items"]?.arrayValue, !list.isEmpty {
            for raw in list {
                guard let id = raw["id"]?.stringValue?.trimmingCharacters(in: .whitespaces), id.contains("."),
                      !seen.contains(id) else { continue }
                seen.insert(id)
                let name = raw["name"]?.stringValue?.trimmingCharacters(in: .whitespaces)
                items.append(HAItem(id: id, name: name?.isEmpty == false ? name : nil,
                                    showName: raw["showName"]?.boolValue ?? true,
                                    showIcon: raw["showIcon"]?.boolValue ?? true,
                                    control: raw["control"]?.boolValue ?? widgetControl))
                if items.count == Self.maxItems { break }
            }
        } else if let text = options["entities"]?.stringValue {
            let separators = CharacterSet(charactersIn: ",;").union(.whitespacesAndNewlines)
            for part in text.components(separatedBy: separators) where part.contains(".") && !seen.contains(part) {
                seen.insert(part)
                items.append(HAItem(id: part, control: widgetControl))
                if items.count == Self.maxItems { break }
            }
        }
        self.items = items
    }

    /// The `GET /api/ha/states?ids=` paths for these items, split so each stays under `maxIDsLength`.
    public var paths: [String] { Self.paths(items.map(\.id)) }

    public static func paths(_ ids: [String]) -> [String] {
        var batches: [[String]] = []
        var current: [String] = []
        var length = 0
        for id in ids {
            let encoded = DeckPath.encode(id).count + 3
            if !current.isEmpty, length + encoded > maxIDsLength {
                batches.append(current)
                current = []
                length = 0
            }
            current.append(id)
            length += encoded
        }
        if !current.isEmpty { batches.append(current) }
        return batches.map { ServicePath.make("/api/ha/states", [("ids", $0.joined(separator: ","))]) }
    }

    /// One tile: the widget's item and Home Assistant's entity.
    public struct Tile: Equatable, Sendable, Identifiable {
        public var item: HAItem
        public var entity: HAEntity
        public var id: String { item.id }
    }

    /// An entity for each item, in item order; an id Home Assistant did not report is `unknown`.
    public func tiles(_ states: HAStates) -> [Tile] {
        let byID = Dictionary(states.entities.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return items.map { Tile(item: $0, entity: byID[$0.id] ?? HAEntity(id: $0.id, state: "unknown")) }
    }

    /// A tap switches the entity: the item allows it, the domain can be switched and Home Assistant has it.
    public static func canSwitch(_ item: HAItem, _ entity: HAEntity) -> Bool {
        item.control && HAEntity.switchable.contains(entity.domain) && !entity.isUnavailable
    }

    /// `POST /api/ha/toggle/{id}`, no body, sent once. Refusals are 400 `{error}` with the agent's text.
    public static func togglePath(_ id: String) -> String { "/api/ha/toggle/\(DeckPath.encode(id))" }

    public static var empty: String { L("Add entities in the widget’s settings on the computer, e.g. light.desk.") }
}

/// The merged answer of the widget's batched reads: the first answer's `configured` and `error`, all entities.
public enum HAMerge {
    public static func merge(_ answers: [HAStates]) -> HAStates? {
        guard let first = answers.first else { return nil }
        return HAStates(configured: first.configured, error: first.error, entities: answers.flatMap(\.entities))
    }
}

/// `config.homeAssistant` (only while a page this device shows has a dashboard widget) and the dashboard's options.
public struct HADashboard: Equatable, Sendable {
    /// Addresses to try in order: the widget's own `address`, else the computer's setting and its `.local`
    /// alternatives.
    public var bases: [URL]
    /// `lovelace` or the widget's `dashboard/view`.
    public var path: String
    public var kiosk: Bool
    public var transparent: Bool

    public init(options: JSONValue, config: JSONValue?) {
        let o = DeckOptions(options)
        var candidates: [String] = []
        if let own = o.string("address"), Self.isWeb(own) {
            candidates = [own]
        } else if let ha = config?["homeAssistant"], ha != .null {
            candidates = ([ha["url"]?.stringValue] + (ha["alternatives"]?.arrayValue ?? []).map(\.stringValue)).compactMap { $0 }
        }
        var seen = Set<String>()
        bases = candidates.compactMap { text -> URL? in
            var t = text.trimmingCharacters(in: .whitespaces)
            while t.hasSuffix("/") { t.removeLast() }
            guard Self.isWeb(t), seen.insert(t).inserted else { return nil }
            return URL(string: t)
        }
        var dash = (o.string("dashboard") ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if dash.range(of: #"^[\w.~-]+(/[\w.~-]+)*$"#, options: .regularExpression) == nil { dash = "lovelace" }
        path = dash
        kiosk = o.bool("kiosk") ?? true
        transparent = o.bool("transparent") ?? true
    }

    static func isWeb(_ text: String) -> Bool {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespaces)), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", url.host?.isEmpty == false else { return false }
        return true
    }

    /// The page to load from one address.
    public func url(on base: URL) -> URL? {
        URL(string: base.absoluteString + "/" + path + (kiosk ? "?kiosk" : ""))
    }

    /// The reachability probe (`/manifest.json`, any answer counts).
    public func probe(on base: URL) -> URL? { URL(string: base.absoluteString + "/manifest.json") }

    public static var noAddress: String { L("Set the Home Assistant address in the computer’s settings, or in this widget.") }
    public static var noAnswer: String { L("Home Assistant does not answer. Trying again…") }
}
