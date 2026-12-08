// Adapted from PhoneBox `android/app/src/main/assets/www/widgets/controls.js` (the deck widget registry, `groups`,
// `audioView`, `chooser`, `selectedPlayer`, `meterLevel`, `peakHold`, `radioInitials`, `equalizerView`, the power
// buttons and the "mics off, camera off" texts).
// Copyright (c) 2026 Ersin KOÇ. Licensed under the MIT License; see THIRD-PARTY-NOTICES.md.

import Foundation

/// What a deck widget type shows and does. One value per stock type this slice renders.
public enum DeckWidgetKind: Equatable, Sendable {
    case audio(AudioMode)
    case equalizer
    case externalMixer
    case chooser(ChooserKind)
    case pushToTalk
    case listen
    case media(MediaMode)
    case panic
    case micsCameraOff
    case desktops
    case systemKeys
    case power
    case ducking
    case profiles
    case sleepTimer
    case brightness
    case radio
    /// One of the 25 action groups: a list of the desktop's bindings of these kinds.
    case actions([String])
    case meetingTimer

    public enum AudioMode: String, Sendable {
        case apps, app, microphone, output, balance, meter
    }

    public enum ChooserKind: String, Sendable {
        case input, output, media, plans
    }

    public enum MediaMode: String, Sendable {
        case remote, seek, modes
    }

    /// The action kinds each action group lists (`groups` in the web panel). `playlists` and `plex-playlists`
    /// belong to slice S10 and are not rendered here.
    public static let actionGroups: [String: [String]] = [
        "app-dock": ["app", "shortcut"], "hotkeys": ["keys"], "macro-pad": ["macro"], "window-layouts": ["window-layout"],
        "project-launcher": ["project", "app"], "snippets": ["snippet", "text"], "presentation": ["presentation"],
        "display-profiles": ["display-profile"], "focus-profile": ["focus", "macro"],
        "meeting-controls": ["meeting"], "discord-controls": ["discord"], "meeting-profile": ["meeting", "macro"],
        "task-runner": ["task"], "dev-servers": ["server"], "services": ["service"], "workflow-runner": ["workflow"],
        "script-pad": ["task", "shortcut"], "soundboard": ["sound"], "radio": ["radio"], "audio-routing": ["audio-route"],
        "external-mixer": ["mixer", "mixer-mute"], "midi-pad": ["midi"], "osc-pad": ["osc"],
    ]

    public static func forType(_ type: String) -> DeckWidgetKind? {
        switch type {
        case "audio-mixer": return .audio(.apps)
        case "app-volume": return .audio(.app)
        case "device-volume": return .audio(.output)
        case "audio-balance": return .audio(.balance)
        case "audio-meter": return .audio(.meter)
        case "microphone": return .audio(.microphone)
        case "equalizer": return .equalizer
        case "external-mixer": return .externalMixer
        case "audio-inputs": return .chooser(.input)
        case "audio-outputs": return .chooser(.output)
        case "media-sources": return .chooser(.media)
        case "power-plans": return .chooser(.plans)
        case "push-to-talk": return .pushToTalk
        case "pc-listen": return .listen
        case "media-remote": return .media(.remote)
        case "media-seek": return .media(.seek)
        case "media-modes": return .media(.modes)
        case "panic-mute": return .panic
        case "mics-camera-off": return .micsCameraOff
        case "desktops": return .desktops
        case "system-keys": return .systemKeys
        case "power-controls": return .power
        case "audio-ducking": return .ducking
        case "audio-profiles": return .profiles
        case "media-sleep": return .sleepTimer
        case "brightness": return .brightness
        case "radio": return .radio
        case "meeting-timer": return .meetingTimer
        default:
            return actionGroups[type].map { .actions($0) }
        }
    }

    /// The types that draw level meters: only they ask the agent for levels.
    public static let meterTypes: Set<String> = ["audio-mixer", "app-volume", "device-volume", "audio-balance", "audio-meter"]

    public static func drawsMeters(_ type: String) -> Bool { meterTypes.contains(type) }
}

/// Option readers for `widgets[].options` (the desktop's widget editor writes these).
public struct DeckOptions: Sendable {
    public let raw: JSONValue

    public init(_ raw: JSONValue) { self.raw = raw }

    public func string(_ key: String) -> String? {
        guard let text = raw[key]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }

    public func strings(_ key: String) -> [String] {
        (raw[key]?.arrayValue ?? []).compactMap(\.stringValue).filter { !$0.isEmpty }
    }

    public func int(_ key: String) -> Int? {
        if let n = raw[key]?.doubleValue, n.isFinite { return Int(n.rounded()) }
        return raw[key]?.stringValue.flatMap { Int($0) }
    }

    public func bool(_ key: String) -> Bool? { raw[key]?.boolValue }

    public var title: String? { string("title") }
    /// A pinned device id (microphone, device volume, balance, push-to-talk, brightness).
    public var device: String? { string("device") }
    /// A pinned media player id.
    public var player: String? { string("player") }
    /// The bindings an action group shows, in their own order; empty shows every binding of the group's kinds.
    public var ids: [String] { strings("ids") }
}

public enum DeckRules {
    // MARK: - Platform

    /// The agent's full audio backend did not answer (pactl with no sound server): audio is unavailable, with its reason.
    public static func audioUnavailable(_ s: DeckSnapshot) -> Bool { !s.audio.available }

    /// macOS, or Linux without `pactl`: the agent reports only the system output ("default"), so per-app volume,
    /// the microphone, balance and switching devices say they are Windows-only for now instead of showing nothing.
    public static func onlyOnWindows(_ s: DeckSnapshot, os: String?) -> Bool {
        let os = os ?? s.platform
        guard let os, os != "windows", s.audio.available else { return false }
        return !s.audio.devices.contains { $0.id != "default" }
    }

    // MARK: - Audio widgets

    public struct AudioRow: Equatable, Sendable, Identifiable {
        public enum Target: Equatable, Sendable {
            case device(DeckDevice)
            case session(DeckSession)
        }

        public var target: Target
        public var id: String {
            switch target {
            case let .device(d): return "d:" + d.id
            case let .session(s): return "s:" + s.id
            }
        }
        public var name: String {
            switch target {
            case let .device(d): return d.name
            case let .session(s): return s.name
            }
        }
        public var volume: Int {
            switch target {
            case let .device(d): return d.volume
            case let .session(s): return s.volume
            }
        }
        public var muted: Bool {
            switch target {
            case let .device(d): return d.muted
            case let .session(s): return s.muted
            }
        }
        public var canControl: Bool {
            if case let .device(d) = target { return d.canControl }
            return true
        }

        /// The command setting this row's volume (and nothing else).
        public func setVolume(_ value: Int) -> DeckCommand {
            let value = max(0, min(100, value))
            switch target {
            case let .device(d): return .device(id: d.id, volume: value)
            case let .session(s): return .session(id: s.id, volume: value)
            }
        }

        /// The command flipping this row's mute.
        public var toggleMute: DeckCommand {
            switch target {
            case let .device(d): return .device(id: d.id, muted: !d.muted)
            case let .session(s): return .session(id: s.id, muted: !s.muted)
            }
        }
    }

    public enum AudioContent: Equatable, Sendable {
        case rows([AudioRow])
        case message(String)
    }

    /// The rows an audio widget shows, or why it shows none.
    public static func audioContent(_ mode: DeckWidgetKind.AudioMode, snapshot s: DeckSnapshot, options: DeckOptions,
                                     os: String?) -> AudioContent {
        guard s.audio.available else { return .message(s.audio.error ?? L("Audio is unavailable on this computer.")) }
        let application = options.string("application")?.lowercased()
        var rows: [AudioRow]
        switch mode {
        case .apps, .app:
            var sessions = s.audio.sessions
            if let application {
                sessions = sessions.filter { [$0.name, $0.processName ?? ""].contains { $0.lowercased().contains(application) } }
            }
            if let device = options.device { sessions = sessions.filter { $0.id == device } }
            rows = sessions.map { AudioRow(target: .session($0)) }
        case .microphone, .output, .balance, .meter:
            var devices = s.audio.devices
            if mode == .microphone { devices = devices.filter(\.isInput) }
            if mode == .output { devices = devices.filter(\.isOutput) }
            if let device = options.device { devices = devices.filter { $0.id == device } }
            if let application {
                devices = devices.filter { $0.name.lowercased().contains(application) }
            }
            if mode == .microphone, options.device == nil { devices = devices.filter(\.isDefault) }
            if mode == .balance {
                devices = devices.filter { $0.isOutput && $0.channels >= 2 && (options.device != nil || $0.isDefault) }
            }
            rows = devices.map { AudioRow(target: .device($0)) }
        }
        if rows.isEmpty {
            if onlyOnWindows(s, os: os) {
                switch mode {
                case .apps, .app: return .message(L("Per-app volume is only on Windows for now."))
                case .microphone: return .message(L("Microphone control is only on Windows for now."))
                case .balance: return .message(L("Balance is only on Windows for now."))
                default: break
                }
            }
            return .message(mode == .app ? L("Start the selected application and play audio.") : L("No matching audio devices."))
        }
        return .rows(rows)
    }

    // MARK: - Meters

    /// A linear peak (0…1) on the meter's scale: −60 dBFS empty, 0 dBFS full.
    public static func meterLevel(_ peak: Double) -> Double {
        guard peak.isFinite, peak > 0 else { return 0 }
        return max(0, min(1, 1 + 20 * log10(peak) / 60))
    }

    /// The loudest recent level of a vertical meter: held 1.5 s, then falling half the scale a second.
    public struct PeakHold: Equatable, Sendable {
        public static let holdSeconds: TimeInterval = 1.5
        public static let fallPerSecond = 0.5

        public private(set) var level: Double
        public private(set) var at: TimeInterval
        public private(set) var shown: Double

        public init(level: Double = 0, at: TimeInterval = 0) {
            self.level = level
            self.at = at
            shown = level
        }

        /// Takes a new level at time `now` (seconds).
        public mutating func update(level: Double, now: TimeInterval) {
            let since = now - at
            let fallen = since <= Self.holdSeconds ? self.level : self.level - (since - Self.holdSeconds) * Self.fallPerSecond
            if level >= fallen {
                self.level = level
                at = now
                shown = level
            } else {
                shown = fallen
            }
        }
    }

    // MARK: - Choosers

    /// `options.labels`: one `name = label` per line (the last " = " splits, else the first "=").
    public static func chooserLabels(_ text: String?) -> [String: String] {
        var labels: [String: String] = [:]
        for line in (text ?? "").split(omittingEmptySubsequences: false, whereSeparator: { $0 == "\n" || $0 == "\r\n" }) {
            let line = String(line).trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
            let separator: String.Index
            if let spaced = line.range(of: " = ", options: .backwards) {
                separator = line.index(after: spaced.lowerBound)
            } else if let plain = line.firstIndex(of: "=") {
                separator = plain
            } else {
                continue
            }
            let name = line[..<separator].trimmingCharacters(in: .whitespaces)
            let label = line[line.index(after: separator)...].trimmingCharacters(in: .whitespaces)
            if !name.isEmpty, !label.isEmpty { labels[name] = label }
        }
        return labels
    }

    public struct ChooserEntry: Equatable, Sendable, Identifiable {
        public var id: String
        public var name: String
        public var label: String
        public var selected: Bool
    }

    public enum ChooserContent: Equatable, Sendable {
        case entries([ChooserEntry])
        case message(String)
    }

    /// The device roles a chooser switches: Windows roles 0 console, 1 media, 2 communications; "all" sets every one.
    public static func roleIndex(_ role: String) -> Int? {
        ["console": 0, "media": 1, "communications": 2][role]
    }

    /// What a chooser lists (inputs, outputs, players or power plans) and which entry is selected.
    /// `storedPlayer`: the phone's own player pick for this host (`media-sources`).
    public static func chooserContent(_ kind: DeckWidgetKind.ChooserKind, snapshot s: DeckSnapshot, options: DeckOptions,
                                      os: String?, storedPlayer: String?) -> ChooserContent {
        if kind == .input || kind == .output {
            if onlyOnWindows(s, os: os) { return .message(L("Switching audio devices is only on Windows for now.")) }
            if !s.audio.available { return .message(s.audio.error ?? L("Audio is unavailable on this computer.")) }
        }
        let labels = chooserLabels(options.string("labels"))
        let role = options.string("role") ?? "all"
        var items: [(id: String, name: String)]
        let chosen: String?
        switch kind {
        case .media:
            items = s.media.map { ($0.id, $0.name) }
            chosen = selectedPlayer(s, options: options, stored: storedPlayer)?.id
        case .plans:
            items = s.powerPlans.map { ($0.id, $0.name) }
            chosen = s.powerPlans.first { $0.state == "Active" }?.id
        case .input, .output:
            let devices = s.audio.devices.filter { $0.direction == kind.rawValue }
            items = devices.map { ($0.id, $0.name) }
            if let index = roleIndex(role) {
                chosen = s.audio.defaults["\(kind.rawValue):\(index)"]
            } else {
                chosen = devices.first(where: \.isDefault)?.id
            }
        }
        // "Devices to show": filtered after the default is found, so a hidden default is not replaced by a shown one.
        let wanted = (kind == .input || kind == .output) ? options.strings("devices") : []
        if !wanted.isEmpty { items = items.filter { wanted.contains($0.id) } }
        if items.isEmpty {
            if !wanted.isEmpty { return .message(L("None of the picked devices is connected.")) }
            return .message(kind == .media ? L("Start a media player on the computer.") : L("No compatible devices found."))
        }
        return .entries(items.map {
            ChooserEntry(id: $0.id, name: $0.name, label: labels[$0.name] ?? $0.name, selected: $0.id == chosen)
        })
    }

    /// The command a chooser entry sends; nil for a media player (the pick is kept on the phone).
    public static func chooserCommand(_ kind: DeckWidgetKind.ChooserKind, entry: String, options: DeckOptions) -> DeckCommand? {
        switch kind {
        case .media: return nil
        case .plans: return .powerPlan(id: entry)
        case .input, .output: return .defaultDevice(id: entry, role: options.string("role") ?? "all")
        }
    }

    // MARK: - Media

    /// The player a media widget drives: the widget's pinned player (only while it is running), else the phone's
    /// pick for this host, else the first player.
    public static func selectedPlayer(_ s: DeckSnapshot, options: DeckOptions, stored: String?) -> DeckMedia? {
        if let pinned = options.player { return s.media.first { $0.id == pinned } }
        if let stored, let player = s.media.first(where: { $0.id == stored }) { return player }
        return s.media.first
    }

    /// The `repeat` value that follows the current mode: none → track → list → none.
    public static func nextRepeat(_ current: String) -> Int64 {
        switch current {
        case "None": return 1
        case "Track": return 2
        default: return 0
        }
    }

    /// "Pausing <player> in <n> min", or nil without a timer for this player. `now` on the agent's clock (ms).
    public static func sleepMinutesLeft(_ s: DeckSnapshot, player: String?, now: Int64) -> Int? {
        guard let player, let timer = s.sleep.first(where: { $0.id == player }) else { return nil }
        return max(0, Int((Double(timer.at - now) / 60_000).rounded(.up)))
    }

    // MARK: - Actions

    /// The items an action group lists: bindings and shortcuts of its kinds (shortcuts as `shortcut:<id>`), plus the
    /// audio profiles for the focus and meeting profile widgets; `options.ids` narrows and orders them.
    public static func actionItems(type: String, kinds: [String], snapshot s: DeckSnapshot, options: DeckOptions) -> [DeckItem] {
        var items = (s.actions + s.shortcuts.map { item -> DeckItem in
            var item = item
            item.id = "shortcut:" + item.id
            return item
        }).filter { kinds.contains($0.kind) }
        if type == "focus-profile" || type == "meeting-profile" { items += s.profiles }
        let ids = options.ids
        if !ids.isEmpty { items = items.filter { ids.contains($0.id) } }
        return items
    }

    /// The command an action group's button sends.
    public static func actionCommand(type: String, item: DeckItem) -> DeckCommand {
        if item.kind == "profile" { return .profile(id: item.id) }
        let op = item.kind == "radio" ? "toggle" : type == "app-dock" ? "focus" : ""
        return .action(id: item.id, op: op)
    }

    /// The second button some groups have: Stop for development servers and the soundboard.
    public static func stopCommand(type: String, item: DeckItem) -> DeckCommand? {
        switch type {
        case "dev-servers": return .action(id: item.id, op: "stop")
        case "soundboard": return .soundStop(id: item.id)
        default: return nil
        }
    }

    /// External mixer (Voicemeeter) rows: gains in dB from −60 to 12, mute switches 0/1.
    public static func mixerItems(_ s: DeckSnapshot, options: DeckOptions) -> [DeckItem] {
        let ids = options.ids
        return s.actions.filter { ["mixer", "mixer-mute"].contains($0.kind) && (ids.isEmpty || ids.contains($0.id)) }
    }

    /// Up to two letters for a radio card without a logo.
    public static func radioInitials(_ label: String) -> String {
        let cleaned = (label.isEmpty ? "FM" : label).replacingOccurrences(of: "\\([^)]*\\)", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        let parts = cleaned.components(separatedBy: CharacterSet(charactersIn: " \t-_.")).filter { !$0.isEmpty }
        guard let first = parts.first else { return "FM" }
        if parts.count > 1 { return (String(first.prefix(1)) + String(parts[1].prefix(1))).uppercased() }
        return String(first.prefix(2)).uppercased()
    }

    // MARK: - Power

    /// The power buttons a Power controls widget shows: sleep, restart and shut down unless turned off, hibernate
    /// only when turned on.
    public static func powerActions(options: DeckOptions) -> [PowerAction] {
        PowerAction.allCases.filter { action in
            switch action {
            case .hibernate: return options.bool("showHibernate") == true
            case .sleep: return options.bool("showSleep") != false
            case .restart: return options.bool("showRestart") != false
            case .shutdown: return options.bool("showShutdown") != false
            }
        }
    }

    /// The microphone push-to-talk opens: the pinned one, else the default microphone.
    public static func pushToTalkDevice(_ s: DeckSnapshot, options: DeckOptions) -> String? {
        options.device ?? s.audio.devices.first { $0.isInput && $0.isDefault }?.id
    }

    /// Why push-to-talk cannot be pressed, or nil when it can.
    public static func pushToTalkUnavailable(_ s: DeckSnapshot, options: DeckOptions, os: String?) -> String? {
        if pushToTalkDevice(s, options: options) != nil { return nil }
        if !s.audio.available { return s.audio.error ?? L("Audio is unavailable on this computer.") }
        if onlyOnWindows(s, os: os) { return L("Microphone control is only on Windows for now.") }
        return L("No microphone is available.")
    }

    // MARK: - Mute results

    /// What "Mics off, camera off" did, in one line.
    public static func micsCameraText(_ r: DeckResult) -> String {
        let mics: String
        switch r.mics {
        case "muted": mics = L("Microphones muted")
        case "pending": mics = L("A microphone could not be muted; retrying")
        default: mics = L("No microphone could be muted")
        }
        let camera: String
        switch r.camera {
        case "stopped": camera = L("OBS virtual camera stopped")
        case "off": camera = L("OBS virtual camera was already off")
        case "not-connected": camera = L("Camera not turned off: OBS is not connected")
        default: camera = L("Camera not turned off: OBS did not stop the virtual camera")
        }
        return mics + " · " + camera
    }

    /// What "Unmute microphones" did.
    public static func micsOnText(_ r: DeckResult) -> String {
        switch r.mics {
        case "unmuted": return L("Microphones unmuted")
        case "none": return L("No microphone muted by this panel's computer to unmute")
        default: return L("A microphone could not be unmuted")
        }
    }

    // MARK: - Equalizer

    /// A fader position in half-dB steps for a gain in dB.
    public static func halfSteps(_ gain: Double) -> Int { Int((gain * 2).rounded()) }

    /// The `equalizer band` value (tenths of a dB) for a fader at `halfSteps`.
    public static func tenths(halfSteps: Int) -> Int { halfSteps * 5 }

    /// "+1.5", "-3", "0".
    public static func gainText(halfSteps: Int) -> String {
        let db = Double(halfSteps) / 2
        let text = halfSteps % 2 == 0 ? String(Int(db)) : String(format: "%.1f", db)
        return (halfSteps > 0 ? "+" : "") + text
    }

    /// "31", "1k", "16k".
    public static func frequencyText(_ hz: Int) -> String {
        guard hz >= 1000 else { return String(hz) }
        let k = Double(hz) / 1000
        return (k.rounded() == k ? String(Int(k)) : String(k)) + "k"
    }
}
