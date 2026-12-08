// Adapted from PhoneBox `android/app/src/main/assets/www/widgets/basic.js` (`W.shortcuts`, `W.button`,
// `applyToggles`, `applyCycles`) and `agent/PhoneBox.Agent/Config.cs` (the shortcut fields sent to a phone).
// Copyright (c) 2026 Ersin KOÇ. Licensed under the MIT License; see THIRD-PARTY-NOTICES.md.

import Foundation

/// A shortcut key as `/api/config` sends it to a phone (`config.shortcuts[]`). The command, its arguments and
/// steps stay on the computer; the phone runs a key by its id.
public struct PanelShortcut: Equatable, Sendable, Identifiable {
    public var id: String
    public var label: String
    /// An emoji or short text.
    public var icon: String
    /// `#rrggbb`.
    public var color: String
    /// nil (default), "m", "l" or "max".
    public var iconSize: String?
    /// An on/off key: `state.toggles[id]` says whether it is on.
    public var toggle: Bool
    /// The key has a long-press target (run with `hold=true`).
    public var hold: Bool
    /// A key that runs other keys in turn: `state.cycles[id]` names the one that ran last.
    public var cycle: Bool
    /// Changes with the key's picture; nil when it has none (show the emoji).
    public var iconRev: Int64?
    /// The picture is an upload (may fill the key), not a program's own icon.
    public var iconUpload: Bool

    public init(id: String, label: String, icon: String = "", color: String = "#6b7280", iconSize: String? = nil,
                toggle: Bool = false, hold: Bool = false, cycle: Bool = false, iconRev: Int64? = nil,
                iconUpload: Bool = false) {
        self.id = id
        self.label = label
        self.icon = icon
        self.color = color
        self.iconSize = iconSize
        self.toggle = toggle
        self.hold = hold
        self.cycle = cycle
        self.iconRev = iconRev
        self.iconUpload = iconUpload
    }

    init?(json: JSONValue) {
        guard let id = json["id"]?.stringValue, !id.isEmpty else { return nil }
        self.id = id
        label = json["label"]?.stringValue ?? ""
        icon = json["icon"]?.stringValue ?? ""
        color = json["color"]?.stringValue ?? "#6b7280"
        let size = json["iconSize"]?.stringValue
        iconSize = ["m", "l", "max"].contains(size ?? "") ? size : nil
        toggle = json["toggle"]?.boolValue ?? false
        hold = json["hold"]?.boolValue ?? false
        cycle = json["cycle"]?.boolValue ?? false
        iconRev = json["iconRev"]?.int64Value
        iconUpload = json["iconUpload"]?.boolValue ?? false
    }

    /// The name a screen reader says: the label, or the id when the label is blank.
    public var spokenName: String {
        let name = label.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? id : name
    }

    /// The colour as RGB in 0…1, or nil for anything but `#rgb` / `#rrggbb`.
    public var rgb: (red: Double, green: Double, blue: Double)? { Self.rgb(color) }

    public static func rgb(_ text: String) -> (red: Double, green: Double, blue: Double)? {
        var hex = text.trimmingCharacters(in: .whitespaces)
        guard hex.hasPrefix("#") else { return nil }
        hex.removeFirst()
        if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
        guard hex.count == 6, let value = UInt32(hex, radix: 16) else { return nil }
        return (Double((value >> 16) & 0xff) / 255, Double((value >> 8) & 0xff) / 255, Double(value & 0xff) / 255)
    }
}

public enum ShortcutKeys {
    /// Every shortcut in `config.shortcuts`, in order (entries without an id are skipped).
    public static func all(in config: JSONValue?) -> [PanelShortcut] {
        (config?["shortcuts"]?.arrayValue ?? []).compactMap(PanelShortcut.init(json:))
    }

    /// The keys of a Shortcut grid: `options.ids` in that order (unknown ids skipped), or every shortcut.
    public static func gridKeys(options: JSONValue, all: [PanelShortcut]) -> [PanelShortcut] {
        let ids = (options["ids"]?.arrayValue ?? []).compactMap(\.stringValue)
        guard !ids.isEmpty else { return all }
        return ids.compactMap { id in all.first { $0.id == id } }
    }

    /// Columns of a Shortcut grid: `options.columns` (1…8, default 4), never more than the keys.
    public static func columns(options: JSONValue, keyCount: Int) -> Int {
        let wanted = options["columns"]?.int64Value.map(Int.init) ?? 4
        return max(1, min(min(8, max(1, wanted)), max(1, keyCount)))
    }

    /// The Big button's key: `options.id`, else the first shortcut.
    public static func buttonKey(options: JSONValue, all: [PanelShortcut]) -> PanelShortcut? {
        if let id = options["id"]?.stringValue, let key = all.first(where: { $0.id == id }) { return key }
        return all.first
    }

    /// Whether a toggle key is on (`state.toggles`); false until the agent says so.
    public static func isOn(_ key: PanelShortcut, toggles: [String: Bool]) -> Bool {
        key.toggle && toggles[key.id] == true
    }

    /// The face a cycle key shows: the key that ran last (`state.cycles[id]`) when the phone knows it, else its own.
    public static func face(of key: PanelShortcut, cycles: [String: String], all: [PanelShortcut]) -> PanelShortcut {
        guard key.cycle, let last = cycles[key.id], let shown = all.first(where: { $0.id == last }) else { return key }
        return shown
    }
}

/// Phone-side feedback of one key press, as the panel shows it: busy while the request is out, then done or failed
/// for a moment.
public enum KeyFeedback: Equatable, Sendable {
    case idle
    case busy
    case done
    case failed(String)

    public static let shownFor: TimeInterval = 0.9
}
