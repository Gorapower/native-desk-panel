// The widget types of PhoneBox `agent/PhoneBox.Agent/widgets.json` (v0.10.19): type ids, names and categories.
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
import Foundation

/// The slices of `docs/parity-plan.md` that build widgets. Each owns a set of widget types (the catalog's `slice`)
/// and one registry file in the app (`App/Sources/Widgets/Registry/`).
public enum WidgetSlice: String, CaseIterable, Sendable {
    case s3 = "S3"
    case s4 = "S4"
    case s5 = "S5"
    case s6 = "S6"
    case s7 = "S7"
    case s8 = "S8"
    case s9 = "S9"
    case s10 = "S10"
    case s11 = "S11"
    case s12 = "S12"
    case s14 = "S14"
    case s16 = "S16"
}

/// The widget picker's categories on the computer.
public enum WidgetCategory: String, CaseIterable, Sendable {
    case webData = "Web & data"
    case time = "Time"
    case personal = "Personal"
    case weatherSky = "Weather & sky"
    case computer = "Computer"
    case aiCode = "AI & code"
    case layout = "Layout"
    case controlDeck = "Control Deck"
}

/// One widget type the stock agent can put on a page.
public struct WidgetType: Equatable, Sendable {
    public enum Status: String, Equatable, Sendable {
        /// Built natively by its slice.
        case supported
        /// Cannot work on iOS (`docs/feature-matrix.md` › iOS exceptions); shown as unavailable.
        case iosException
    }

    public let type: String
    public let name: String
    public let category: WidgetCategory
    /// The slice that builds it; nil for iOS exceptions.
    public let slice: WidgetSlice?
    public let status: Status

    init(_ type: String, _ name: String, _ category: WidgetCategory, _ slice: WidgetSlice?, status: Status = .supported) {
        self.type = type
        self.name = name
        self.category = category
        self.slice = slice
        self.status = status
    }
}

/// Every widget type of agent v0.10.19, as listed in `docs/feature-matrix.md` › Widget catalog. A type that is not
/// here comes from a newer agent and renders as "not supported yet".
public enum WidgetCatalog {
    public static func type(_ id: String) -> WidgetType? { byType[id] }

    public static func isKnown(_ id: String) -> Bool { byType[id] != nil }

    public static func types(of slice: WidgetSlice) -> [WidgetType] { all.filter { $0.slice == slice } }

    private static let byType: [String: WidgetType] = Dictionary(all.map { ($0.type, $0) }, uniquingKeysWith: { a, _ in a })

    public static let all: [WidgetType] = [
        .init("stocks", "Stocks", .webData, .s11),
        .init("guba", "Stock forum", .webData, .s11),
        .init("slack", "Slack", .webData, .s9),
        .init("html", "Custom HTML", .webData, .s11),
        .init("ha", "Home Assistant", .webData, .s9),
        .init("hadash", "Home Assistant dashboard", .webData, .s9),
        .init("push", "Pushed value", .webData, .s9),
        .init("klipper", "Klipper printer", .webData, .s9),
        .init("bambu", "Bambu Lab printer", .webData, .s9),
        .init("octoprint", "OctoPrint printer", .webData, .s9),
        .init("websites", "Website status", .webData, .s9),
        .init("mqtt", "MQTT", .webData, .s9),
        .init("inbox", "Notifications", .webData, .s9),
        .init("feeds", "News feeds", .webData, .s11),
        .init("hackernews", "Hacker News", .webData, .s11),
        .init("exchange", "Exchange rates", .webData, .s11),
        .init("crypto", "Crypto prices", .webData, .s11),
        .init("image", "Image", .webData, .s11),
        .init("camera", "Camera", .webData, .s9),
        .init("clock", "Clock", .time, .s4),
        .init("analog", "Analog clock", .time, .s4),
        .init("worldclock", "World clocks", .time, .s4),
        .init("calendar", "Calendar", .time, .s4),
        .init("progress", "Time progress", .time, .s4),
        .init("countdown", "Countdown", .time, .s4),
        .init("pomodoro", "Pomodoro", .time, .s4),
        .init("focushistory", "Focus history", .time, .s4),
        .init("timer", "Quick timer", .time, .s4),
        .init("alarm", "Next alarm", .time, nil, status: .iosException),
        .init("water-intake", "Water intake", .time, .s4),
        .init("stopwatch", "Stopwatch", .time, .s4),
        .init("wordclock", "Word clock", .time, .s4),
        .init("nextup", "Next up", .time, .s9),
        .init("prayer-times", "Prayer times", .time, .s4),
        .init("agenda", "Agenda", .personal, .s9),
        .init("note", "Note", .personal, .s4),
        .init("checklist", "Checklist", .personal, .s4),
        .init("counter", "Counter", .personal, .s4),
        .init("pet", "Pet", .personal, .s4),
        .init("breathe", "Breathe", .personal, .s4),
        .init("quote", "Quote", .personal, .s4),
        .init("label", "Title", .personal, .s4),
        .init("battery", "Phone battery", .personal, .s16),
        .init("phoneapps", "Apps (this device)", .personal, nil, status: .iosException),
        .init("pcswitch", "Computers", .personal, .s14),
        .init("photos", "Photo frame", .personal, .s9),
        .init("weather", "Weather", .weatherSky, .s11),
        .init("forecast", "Forecast", .weatherSky, .s11),
        .init("sun", "Sun & moon", .weatherSky, .s11),
        .init("air", "Air quality", .weatherSky, .s11),
        .init("moon", "Moon", .weatherSky, .s11),
        .init("stat", "Metric tile", .computer, .s3),
        .init("gauge", "Gauge", .computer, .s3),
        .init("chart", "Chart", .computer, .s3),
        .init("meters", "Memory & disks", .computer, .s3),
        .init("gpu", "GPU details", .computer, .s3),
        .init("topprocs", "Top processes", .computer, .s3),
        .init("processes", "Processes", .computer, .s3),
        .init("media", "Now playing", .computer, .s5),
        .init("lyrics", "Synced lyrics", .computer, .s5),
        .init("volume", "Volume", .computer, .s5),
        .init("spectrum", "Spectrum bars", .computer, .s5),
        .init("shortcuts", "Shortcut grid", .computer, .s6),
        .init("button", "Big button", .computer, .s6),
        .init("trackpad", "Trackpad", .computer, .s7),
        .init("docker", "Docker", .computer, .s9),
        .init("discord", "Discord", .computer, .s10),
        .init("discord-bar", "Discord current channel", .computer, .s10),
        .init("discord-chat", "Discord quick view", .computer, .s10),
        .init("discord-pings", "Discord ping ticker", .computer, .s10),
        .init("clipboard", "Clipboard history", .computer, .s9),
        .init("steam", "Steam friends", .computer, .s9),
        .init("steam-activity", "Steam friend activity", .computer, .s9),
        .init("steam-library", "Game library", .computer, .s9),
        .init("apps", "All apps", .computer, .s3),
        .init("obs", "OBS Studio", .computer, .s10),
        .init("app-console", "App console", .computer, .s3),
        .init("dictate", "Dictation", .computer, .s16),
        .init("command", "Command", .computer, .s3),
        .init("batteries", "Device batteries", .computer, .s3),
        .init("onair", "On air", .computer, .s3),
        .init("rules", "Rules", .computer, .s12),
        .init("chargecare", "Battery care", .computer, .s16),
        .init("quotas", "AI quotas", .aiCode, .s8),
        .init("codexbar", "CodexBar", .aiCode, .s8),
        .init("llama-swap", "llama-swap", .aiCode, .s8),
        .init("quotaring", "Quota ring", .aiCode, .s8),
        .init("sessions", "AI sessions", .aiCode, .s8),
        .init("github", "GitHub", .aiCode, .s8),
        .init("github-stars", "GitHub stars", .aiCode, .s9),
        .init("stack", "Smart Stack", .layout, .s12),
        .init("pagebuttons", "Page buttons", .layout, .s12),
        .init("audio-mixer", "Application mixer", .controlDeck, .s6),
        .init("app-volume", "Application volume", .controlDeck, .s6),
        .init("device-volume", "Device volume", .controlDeck, .s6),
        .init("audio-balance", "Channel balance", .controlDeck, .s6),
        .init("equalizer", "Equalizer", .controlDeck, .s6),
        .init("audio-meter", "Audio levels", .controlDeck, .s6),
        .init("panic-mute", "Emergency mute", .controlDeck, .s6),
        .init("mics-camera-off", "Mics off, camera off", .controlDeck, .s6),
        .init("microphone", "Microphone", .controlDeck, .s6),
        .init("audio-inputs", "Microphone selection", .controlDeck, .s6),
        .init("audio-outputs", "Output selection", .controlDeck, .s6),
        .init("push-to-talk", "Push to talk", .controlDeck, .s6),
        .init("audio-profiles", "Audio profiles", .controlDeck, .s6),
        .init("audio-ducking", "Audio ducking", .controlDeck, .s6),
        .init("media-sources", "Media sources", .controlDeck, .s6),
        .init("media-remote", "Media remote", .controlDeck, .s6),
        .init("media-seek", "Playback position", .controlDeck, .s6),
        .init("media-modes", "Shuffle and repeat", .controlDeck, .s6),
        .init("media-sleep", "Music sleep timer", .controlDeck, .s6),
        .init("brightness", "Display brightness", .controlDeck, .s6),
        .init("power-plans", "Power plans", .controlDeck, .s6),
        .init("desktops", "Virtual desktops", .controlDeck, .s6),
        .init("system-keys", "Lock and displays", .controlDeck, .s6),
        .init("power-controls", "Power controls", .controlDeck, .s6),
        .init("pc-listen", "Listen to PC audio", .controlDeck, .s6),
        .init("app-dock", "Application dock", .controlDeck, .s6),
        .init("hotkeys", "Keyboard shortcuts", .controlDeck, .s6),
        .init("macro-pad", "Macro pad", .controlDeck, .s6),
        .init("window-layouts", "Window layouts", .controlDeck, .s6),
        .init("project-launcher", "Project launcher", .controlDeck, .s6),
        .init("snippets", "Text snippets", .controlDeck, .s6),
        .init("presentation", "Presentation remote", .controlDeck, .s6),
        .init("display-profiles", "Display profiles", .controlDeck, .s6),
        .init("focus-profile", "Focus profiles", .controlDeck, .s6),
        .init("meeting-controls", "Meeting controls", .controlDeck, .s6),
        .init("discord-controls", "Discord controls", .controlDeck, .s6),
        .init("meeting-profile", "Meeting profiles", .controlDeck, .s6),
        .init("task-runner", "Build and test", .controlDeck, .s6),
        .init("dev-servers", "Development servers", .controlDeck, .s6),
        .init("services", "Computer services", .controlDeck, .s6),
        .init("workflow-runner", "GitHub workflows", .controlDeck, .s6),
        .init("script-pad", "Script pad", .controlDeck, .s6),
        .init("soundboard", "Soundboard", .controlDeck, .s6),
        .init("radio", "Internet radio", .controlDeck, .s6),
        .init("playlists", "Playlists", .controlDeck, .s10),
        .init("audio-routing", "Application routing", .controlDeck, .s6),
        .init("external-mixer", "External mixer", .controlDeck, .s6),
        .init("midi-pad", "MIDI pad", .controlDeck, .s6),
        .init("osc-pad", "OSC pad", .controlDeck, .s6),
        .init("meeting-status", "Meeting status", .controlDeck, .s3),
        .init("obs-mixer", "OBS mixer", .controlDeck, .s10),
        .init("obs-scenes", "OBS scenes", .controlDeck, .s10),
        .init("obs-sources", "OBS sources", .controlDeck, .s10),
        .init("obs-recording", "OBS recording and stream", .controlDeck, .s10),
        .init("obs-replay", "OBS replay buffer", .controlDeck, .s10),
        .init("obs-transition", "OBS transition", .controlDeck, .s10),
        .init("obs-camera", "OBS virtual camera", .controlDeck, .s10),
        .init("media-queue", "Spotify queue", .controlDeck, .s10),
        .init("spotify-library", "Spotify library", .controlDeck, .s10),
        .init("plex-queue", "Plex queue", .controlDeck, .s10),
        .init("plex-playlists", "Plex playlists", .controlDeck, .s10),
        .init("media-favorites", "Spotify favorites", .controlDeck, .s10),
        .init("meeting-timer", "Meeting timer", .controlDeck, .s6),
    ]
}
