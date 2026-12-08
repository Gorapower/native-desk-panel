// Rules adapted from PhoneBox android/app/src/main/assets/www/widgets/pc.js (`W.batteries`, `W.apps`) and
// widgets/basic.js (`W.command`); routes from agent/PhoneBox.Agent/Program.cs.
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
import Foundation

// MARK: - Device batteries

/// `GET /api/batteries`: wireless devices connected to the computer that report a battery level.
public struct BatteryList: Decodable, Equatable, Sendable {
    public var devices: [DeviceBattery]

    public init(devices: [DeviceBattery]) { self.devices = devices }

    enum CodingKeys: String, CodingKey { case devices }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        devices = (try c.decodeIfPresent([Lossy<DeviceBattery>].self, forKey: .devices) ?? []).compactMap(\.value)
    }

    public static let path = "/api/batteries"
    /// The stock panel asks every 20 s.
    public static let refreshInterval: TimeInterval = 20
}

public struct DeviceBattery: Decodable, Equatable, Sendable, Identifiable {
    public var name: String
    /// Percent.
    public var level: Int
    /// headphones, mouse, keyboard, controller, laptop, pen, phone or other.
    public var kind: String
    public var charging: Bool?

    public var id: String { "\(kind)/\(name)" }

    public init(name: String, level: Int, kind: String = "other", charging: Bool? = nil) {
        self.name = name
        self.level = level
        self.kind = kind
        self.charging = charging
    }

    public enum Level: Sendable, Equatable { case low, middle, good }

    /// Low at or below `low` percent, middle up to twice that.
    public func level(low: Int) -> Level {
        level <= low ? .low : level <= low * 2 ? .middle : .good
    }
}

/// The Device batteries widget's options.
public struct BatteriesOptions: Equatable, Sendable {
    public var title: String
    /// Include this phone or tablet.
    public var phone: Bool
    public var low: Int

    public init(_ options: JSONValue) {
        let t = options["title"]?.stringValue ?? ""
        title = t.isEmpty ? L("Batteries") : t
        phone = options["phone"]?.boolValue != false
        let l = options["low"]?.doubleValue.map { Int($0) } ?? options["low"]?.stringValue.flatMap { Int($0) } ?? 20
        low = l > 0 ? l : 20
    }
}

// MARK: - All apps

/// `GET /api/apps`: the installed applications (macOS and Linux agents; Windows answers `supported: false`).
public struct AppCatalogList: Decodable, Equatable, Sendable {
    public var supported: Bool
    /// Opening is allowed (an All apps widget is saved on an enabled page).
    public var canOpen: Bool
    public var apps: [CatalogApp]

    public init(supported: Bool, canOpen: Bool, apps: [CatalogApp]) {
        self.supported = supported
        self.canOpen = canOpen
        self.apps = apps
    }

    enum CodingKeys: String, CodingKey { case supported, canOpen, apps }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        supported = (try? c.decodeIfPresent(Bool.self, forKey: .supported)) ?? false
        canOpen = (try? c.decodeIfPresent(Bool.self, forKey: .canOpen)) ?? false
        apps = (try c.decodeIfPresent([Lossy<CatalogApp>].self, forKey: .apps) ?? []).compactMap(\.value)
    }

    public static let path = "/api/apps"
    /// The stock panel reloads the list every minute.
    public static let refreshInterval: TimeInterval = 60

    /// The apps matching `query` (case-insensitive), pinned names first in their order, then by name.
    public func filtered(query: String, pinned: [String]) -> [CatalogApp] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let pins = pinned.map { $0.lowercased() }
        func rank(_ app: CatalogApp) -> Int { pins.firstIndex(of: app.name.lowercased()) ?? pins.count }
        return apps.filter { q.isEmpty || $0.name.lowercased().contains(q) }
            .sorted { a, b in
                let ra = rank(a), rb = rank(b)
                if ra != rb { return ra < rb }
                return a.name.localizedStandardCompare(b.name) == .orderedAscending
            }
    }
}

public struct CatalogApp: Decodable, Equatable, Sendable, Identifiable, Hashable {
    /// An opaque id: the phone opens apps by id, never by path.
    public var id: String
    public var name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    public static func iconPath(_ id: String) -> String { "/api/apps/icon?id=\(AgentQuery.encode(id))" }
    public static func openPath(_ id: String) -> String { "/api/apps/open?id=\(AgentQuery.encode(id))" }
}

/// The All apps widget's options.
public struct AppsOptions: Equatable, Sendable {
    public var title: String
    public var search: Bool
    /// The first tap selects; a second tap within `confirmWindow` opens.
    public var confirm: Bool
    public var pinned: [String]

    public static let confirmWindow: TimeInterval = 4

    public init(_ options: JSONValue) {
        let t = options["title"]?.stringValue ?? ""
        title = t.isEmpty ? L("Apps") : t
        search = options["search"]?.boolValue != false
        confirm = options["confirm"]?.boolValue != false
        pinned = (options["pinned"]?.stringValue ?? "").split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}

// MARK: - Command

/// `GET /api/widget/{page}/{widget}`: the output of a Command widget. The command itself stays on the computer and runs
/// there on its own schedule; `?force=true` asks for a run now.
public struct CommandOutput: Decodable, Equatable, Sendable {
    public var output: String
    /// When it last finished, Unix milliseconds (0 before the first run).
    public var at: Int64
    public var ok: Bool
    public var running: Bool
    public var durationMs: Double

    public init(output: String = "", at: Int64 = 0, ok: Bool = true, running: Bool = false, durationMs: Double = 0) {
        self.output = output
        self.at = at
        self.ok = ok
        self.running = running
        self.durationMs = durationMs
    }

    enum CodingKeys: String, CodingKey { case output, at, ok, running, durationMs }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        output = (try? c.decodeIfPresent(String.self, forKey: .output)) ?? ""
        at = (try? c.decodeLenientInt64(forKey: .at)) ?? 0
        ok = (try? c.decodeIfPresent(Bool.self, forKey: .ok)) ?? true
        running = (try? c.decodeIfPresent(Bool.self, forKey: .running)) ?? false
        durationMs = (try? c.decodeIfPresent(Double.self, forKey: .durationMs)) ?? 0
    }

    public static func path(page: String, widget: String, force: Bool = false) -> String {
        "/api/widget/\(AgentQuery.encode(page))/\(AgentQuery.encode(widget))" + (force ? "?force=true" : "")
    }

    /// Short single-line output is shown large.
    public var isShort: Bool { output.count <= 14 && !output.contains("\n") }

    public var hasRun: Bool { at > 0 }

    /// How long to wait before asking again: 2 s while it runs or before its first run, else 5 s (the computer reruns
    /// it on its own interval; asking is cheap and only reads the last output).
    public static func pollInterval(after output: CommandOutput?) -> TimeInterval {
        guard let output, output.hasRun, !output.running else { return 2 }
        return 5
    }

    /// What the card shows as its body.
    public var displayText: String {
        if !output.isEmpty { return output }
        return running ? L("Running…") : L("No output")
    }
}
