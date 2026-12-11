// The widget types of PhoneBox `agent/PhoneBox.Agent/widgets.json` (v0.10.19): type ids, names and categories.
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
import Foundation

/// The build slices that own widgets (AGENTS.md › Where things live). Each owns a set of widget types (the catalog's `slice`)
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
    /// The type's English name, kept for the catalog; `name` is it in the app's language.
    public let nameText: LocalizedText
    /// The name shown on the card, translated where it is read (follows a language change).
    public var name: String { L(nameText) }
    public let category: WidgetCategory
    /// The slice that builds it; nil for iOS exceptions.
    public let slice: WidgetSlice?
    public let status: Status

    init(_ type: String, _ name: LocalizedText, _ category: WidgetCategory, _ slice: WidgetSlice?, status: Status = .supported) {
        self.type = type
        self.nameText = name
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
        .init("stocks", LT("Stocks"), .webData, .s11),
        .init("guba", LT("Stock forum"), .webData, .s11),
        .init("slack", "Slack", .webData, .s9),
        .init("html", LT("Custom HTML"), .webData, .s11),
        .init("ha", "Home Assistant", .webData, .s9),
        .init("hadash", LT("Home Assistant dashboard"), .webData, .s9),
        .init("push", LT("Pushed value"), .webData, .s9),
        .init("klipper", LT("Klipper printer"), .webData, .s9),
        .init("bambu", LT("Bambu Lab printer"), .webData, .s9),
        .init("octoprint", LT("OctoPrint printer"), .webData, .s9),
        .init("websites", LT("Website status"), .webData, .s9),
        .init("mqtt", "MQTT", .webData, .s9),
        .init("inbox", LT("Notifications"), .webData, .s9),
        .init("feeds", LT("News feeds"), .webData, .s11),
        .init("hackernews", "Hacker News", .webData, .s11),
        .init("exchange", LT("Exchange rates"), .webData, .s11),
        .init("crypto", LT("Crypto prices"), .webData, .s11),
        .init("image", LT("Image"), .webData, .s11),
        .init("camera", LT("Camera"), .webData, .s9),
        .init("clock", LT("Clock"), .time, .s4),
        .init("analog", LT("Analog clock"), .time, .s4),
        .init("worldclock", LT("World clocks"), .time, .s4),
        .init("calendar", LT("Calendar"), .time, .s4),
        .init("progress", LT("Time progress"), .time, .s4),
        .init("countdown", LT("Countdown"), .time, .s4),
        .init("pomodoro", LT("Pomodoro"), .time, .s4),
        .init("focushistory", LT("Focus history"), .time, .s4),
        .init("timer", LT("Quick timer"), .time, .s4),
        .init("alarm", LT("Next alarm"), .time, nil, status: .iosException),
        .init("water-intake", LT("Water intake"), .time, .s4),
        .init("stopwatch", LT("Stopwatch"), .time, .s4),
        .init("wordclock", LT("Word clock"), .time, .s4),
        .init("nextup", LT("Next up"), .time, .s9),
        .init("prayer-times", LT("Prayer times"), .time, .s4),
        .init("agenda", LT("Agenda"), .personal, .s9),
        .init("note", LT("Note"), .personal, .s4),
        .init("checklist", LT("Checklist"), .personal, .s4),
        .init("counter", LT("Counter"), .personal, .s4),
        .init("pet", LT("Pet"), .personal, .s4),
        .init("breathe", LT("Breathe"), .personal, .s4),
        .init("quote", LT("Quote"), .personal, .s4),
        .init("label", LT("Title"), .personal, .s4),
        .init("battery", LT("Phone battery"), .personal, .s16),
        .init("phoneapps", LT("Apps (this device)"), .personal, nil, status: .iosException),
        .init("pcswitch", LT("Computers"), .personal, .s14),
        .init("photos", LT("Photo frame"), .personal, .s9),
        .init("weather", LT("Weather"), .weatherSky, .s11),
        .init("forecast", LT("Forecast"), .weatherSky, .s11),
        .init("sun", LT("Sun & moon"), .weatherSky, .s11),
        .init("air", LT("Air quality"), .weatherSky, .s11),
        .init("moon", LT("Moon"), .weatherSky, .s11),
        .init("stat", LT("Metric tile"), .computer, .s3),
        .init("gauge", LT("Gauge"), .computer, .s3),
        .init("chart", LT("Chart"), .computer, .s3),
        .init("meters", LT("Memory & disks"), .computer, .s3),
        .init("gpu", LT("GPU details"), .computer, .s3),
        .init("topprocs", LT("Top processes"), .computer, .s3),
        .init("processes", LT("Processes"), .computer, .s3),
        .init("media", LT("Now playing"), .computer, .s5),
        .init("lyrics", LT("Synced lyrics"), .computer, .s5),
        .init("volume", LT("Volume"), .computer, .s5),
        .init("spectrum", LT("Spectrum bars"), .computer, .s5),
        .init("shortcuts", LT("Shortcut grid"), .computer, .s6),
        .init("button", LT("Big button"), .computer, .s6),
        .init("trackpad", LT("Trackpad"), .computer, .s7),
        .init("docker", "Docker", .computer, .s9),
        .init("discord", "Discord", .computer, .s10),
        .init("discord-bar", LT("Discord current channel"), .computer, .s10),
        .init("discord-chat", LT("Discord quick view"), .computer, .s10),
        .init("discord-pings", LT("Discord ping ticker"), .computer, .s10),
        .init("clipboard", LT("Clipboard history"), .computer, .s9),
        .init("steam", LT("Steam friends"), .computer, .s9),
        .init("steam-activity", LT("Steam friend activity"), .computer, .s9),
        .init("steam-library", LT("Game library"), .computer, .s9),
        .init("apps", LT("All apps"), .computer, .s3),
        .init("obs", "OBS Studio", .computer, .s10),
        .init("app-console", LT("App console"), .computer, .s3),
        .init("dictate", LT("Dictation"), .computer, .s16),
        .init("command", LT("Command"), .computer, .s3),
        .init("batteries", LT("Device batteries"), .computer, .s3),
        .init("onair", LT("On air"), .computer, .s3),
        .init("rules", LT("Rules"), .computer, .s12),
        .init("chargecare", LT("Battery care"), .computer, .s16),
        .init("quotas", LT("AI quotas"), .aiCode, .s8),
        .init("codexbar", "CodexBar", .aiCode, .s8),
        .init("llama-swap", "llama-swap", .aiCode, .s8),
        .init("quotaring", LT("Quota ring"), .aiCode, .s8),
        .init("sessions", LT("AI sessions"), .aiCode, .s8),
        .init("github", "GitHub", .aiCode, .s9),
        .init("github-stars", LT("GitHub stars"), .aiCode, .s9),
        .init("stack", LT("Smart Stack"), .layout, .s12),
        .init("pagebuttons", LT("Page buttons"), .layout, .s12),
        .init("audio-mixer", LT("Application mixer"), .controlDeck, .s6),
        .init("app-volume", LT("Application volume"), .controlDeck, .s6),
        .init("device-volume", LT("Device volume"), .controlDeck, .s6),
        .init("audio-balance", LT("Channel balance"), .controlDeck, .s6),
        .init("equalizer", LT("Equalizer"), .controlDeck, .s6),
        .init("audio-meter", LT("Audio levels"), .controlDeck, .s6),
        .init("panic-mute", LT("Emergency mute"), .controlDeck, .s6),
        .init("mics-camera-off", LT("Mics off, camera off"), .controlDeck, .s6),
        .init("microphone", LT("Microphone"), .controlDeck, .s6),
        .init("audio-inputs", LT("Microphone selection"), .controlDeck, .s6),
        .init("audio-outputs", LT("Output selection"), .controlDeck, .s6),
        .init("push-to-talk", LT("Push to talk"), .controlDeck, .s6),
        .init("audio-profiles", LT("Audio profiles"), .controlDeck, .s6),
        .init("audio-ducking", LT("Audio ducking"), .controlDeck, .s6),
        .init("media-sources", LT("Media sources"), .controlDeck, .s6),
        .init("media-remote", LT("Media remote"), .controlDeck, .s6),
        .init("media-seek", LT("Playback position"), .controlDeck, .s6),
        .init("media-modes", LT("Shuffle and repeat"), .controlDeck, .s6),
        .init("media-sleep", LT("Music sleep timer"), .controlDeck, .s6),
        .init("brightness", LT("Display brightness"), .controlDeck, .s6),
        .init("power-plans", LT("Power plans"), .controlDeck, .s6),
        .init("desktops", LT("Virtual desktops"), .controlDeck, .s6),
        .init("system-keys", LT("Lock and displays"), .controlDeck, .s6),
        .init("power-controls", LT("Power controls"), .controlDeck, .s6),
        .init("pc-listen", LT("Listen to PC audio"), .controlDeck, .s6),
        .init("app-dock", LT("Application dock"), .controlDeck, .s6),
        .init("hotkeys", LT("Keyboard shortcuts"), .controlDeck, .s6),
        .init("macro-pad", LT("Macro pad"), .controlDeck, .s6),
        .init("window-layouts", LT("Window layouts"), .controlDeck, .s6),
        .init("project-launcher", LT("Project launcher"), .controlDeck, .s6),
        .init("snippets", LT("Text snippets"), .controlDeck, .s6),
        .init("presentation", LT("Presentation remote"), .controlDeck, .s6),
        .init("display-profiles", LT("Display profiles"), .controlDeck, .s6),
        .init("focus-profile", LT("Focus profiles"), .controlDeck, .s6),
        .init("meeting-controls", LT("Meeting controls"), .controlDeck, .s6),
        .init("discord-controls", LT("Discord controls"), .controlDeck, .s6),
        .init("meeting-profile", LT("Meeting profiles"), .controlDeck, .s6),
        .init("task-runner", LT("Build and test"), .controlDeck, .s6),
        .init("dev-servers", LT("Development servers"), .controlDeck, .s6),
        .init("services", LT("Computer services"), .controlDeck, .s6),
        .init("workflow-runner", LT("GitHub workflows"), .controlDeck, .s6),
        .init("script-pad", LT("Script pad"), .controlDeck, .s6),
        .init("soundboard", LT("Soundboard"), .controlDeck, .s6),
        .init("radio", LT("Internet radio"), .controlDeck, .s6),
        .init("playlists", LT("Playlists"), .controlDeck, .s10),
        .init("audio-routing", LT("Application routing"), .controlDeck, .s6),
        .init("external-mixer", LT("External mixer"), .controlDeck, .s6),
        .init("midi-pad", LT("MIDI pad"), .controlDeck, .s6),
        .init("osc-pad", LT("OSC pad"), .controlDeck, .s6),
        .init("meeting-status", LT("Meeting status"), .controlDeck, .s3),
        .init("obs-mixer", LT("OBS mixer"), .controlDeck, .s10),
        .init("obs-scenes", LT("OBS scenes"), .controlDeck, .s10),
        .init("obs-sources", LT("OBS sources"), .controlDeck, .s10),
        .init("obs-recording", LT("OBS recording and stream"), .controlDeck, .s10),
        .init("obs-replay", LT("OBS replay buffer"), .controlDeck, .s10),
        .init("obs-transition", LT("OBS transition"), .controlDeck, .s10),
        .init("obs-camera", LT("OBS virtual camera"), .controlDeck, .s10),
        .init("media-queue", LT("Spotify queue"), .controlDeck, .s10),
        .init("spotify-library", LT("Spotify library"), .controlDeck, .s10),
        .init("plex-queue", LT("Plex queue"), .controlDeck, .s10),
        .init("plex-playlists", LT("Plex playlists"), .controlDeck, .s10),
        .init("media-favorites", LT("Spotify favorites"), .controlDeck, .s10),
        .init("meeting-timer", LT("Meeting timer"), .controlDeck, .s6),
    ]
}
