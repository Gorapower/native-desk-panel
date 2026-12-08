// Behavior reproduced from PhoneBox `agent/PhoneBox.Agent/Config.cs` (NightConfig, WallpaperConfig, DisplayConfig,
// PhotoBgConfig) and `android/app/src/main/assets/www/main.js` (night, torch, burn-in, wallpaper, photo background).
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
import Foundation

/// `display.standby`: whether the panel lets go of the screen when the computer is gone.
public enum StandbyMode: String, Equatable, Sendable {
    /// Hold the screen on while the panel is in front (the default).
    case off
    /// Let it sleep when the phone stops charging.
    case power
    /// Let it sleep when the agent stops answering.
    case data
}

/// `display.orientation`.
public enum PanelOrientation: String, Equatable, Sendable {
    case landscape
    case portrait
    case auto
}

/// `night.torch`: the flashlight button on the night screen.
public enum TorchMode: String, Equatable, Sendable {
    case off
    /// The camera flash (the white screen on a device without one).
    case flash
    /// The screen, white at full brightness.
    case screen
}

/// `config.night`: the night clock's schedule and look.
public struct NightSettings: Equatable, Sendable {
    public var enabled: Bool
    /// Minutes after midnight.
    public var start: Int
    public var end: Int
    /// Screen brightness while the night screen shows, 0…1.
    public var brightness: Double
    public var torch: TorchMode
    /// Minutes before the flashlight turns itself off: 1, 5 or 15.
    public var torchMinutes: Int

    public init(enabled: Bool = false, start: Int = 30, end: Int = 450, brightness: Double = 0.02,
                torch: TorchMode = .off, torchMinutes: Int = 5) {
        self.enabled = enabled
        self.start = start
        self.end = end
        self.brightness = brightness
        self.torch = torch
        self.torchMinutes = torchMinutes
    }

    /// Reads `config.night`; a missing object means no schedule (like the panel, which checks `night.enabled`).
    public init(json: JSONValue?) {
        let n = json ?? .null
        enabled = n["enabled"]?.boolValue == true
        start = Self.minutes(n["start"]?.stringValue ?? "00:30")
        end = Self.minutes(n["end"]?.stringValue ?? "07:30")
        brightness = min(1, max(0, n["brightness"]?.lenientDouble ?? 0.02))
        torch = n["torch"]?.stringValue.flatMap(TorchMode.init(rawValue:)) ?? .off
        let m = n["torchMin"]?.lenientInt ?? 5
        torchMinutes = [1, 5, 15].contains(m) ? m : 5
    }

    /// `"HH:MM"` as minutes after midnight, like the panel's `parseHM` (a part that is not a number counts as 0).
    public static func minutes(_ text: String) -> Int {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        let h = parts.first.flatMap { Int($0.trimmingCharacters(in: .whitespaces)) } ?? 0
        let m = parts.count > 1 ? Int(parts[1].trimmingCharacters(in: .whitespaces)) ?? 0 : 0
        return h * 60 + m
    }

    /// Whether `minuteOfDay` falls in the night window; a window that crosses midnight wraps.
    public func contains(minuteOfDay t: Int) -> Bool {
        guard enabled else { return false }
        return start <= end ? (t >= start && t < end) : (t >= start || t < end)
    }

    /// Whether the schedule says night at `date` in `calendar`'s time zone (the phone's clock, like the panel).
    public func isNight(at date: Date, calendar: Calendar = .current) -> Bool {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return contains(minuteOfDay: (c.hour ?? 0) * 60 + (c.minute ?? 0))
    }
}

/// A darkened, optionally blurred picture behind the pages.
public struct BackdropLook: Equatable, Sendable {
    /// 0…0.9: black laid over the picture.
    public var dim: Double
    /// Points of blur, 0…20.
    public var blur: Double

    public init(dim: Double = 0.45, blur: Double = 0) {
        self.dim = dim
        self.blur = blur
    }

    init(json: JSONValue?) {
        let dimPercent = json?["dim"]?.lenientDouble ?? 45
        dim = min(90, max(0, dimPercent)) / 100
        blur = min(20, max(0, json?["blur"]?.lenientDouble ?? 0))
    }
}

/// A page's photo background (`pages[].photoBg` and `pictureRev`).
public struct PagePhotoBackground: Equatable, Sendable {
    public enum Source: Equatable, Sendable {
        /// The Photo frame's pictures, a new one every minute.
        case photos
        /// The page's own uploaded picture, at this revision.
        case picture(revision: String)
    }

    public var source: Source
    public var look: BackdropLook
    /// Which part of the page's own picture fills the page: 0…1 from the left and the top edge.
    public var cropX: Double
    public var cropY: Double
    /// 1…4.
    public var zoom: Double

    public init(source: Source, look: BackdropLook = BackdropLook(), cropX: Double = 0.5, cropY: Double = 0.5,
                zoom: Double = 1) {
        self.source = source
        self.look = look
        self.cropX = cropX
        self.cropY = cropY
        self.zoom = zoom
    }

    /// Nil when the page has no photo background on. A page set to its own picture that has none yet keeps the
    /// wallpaper (nil), like the panel.
    init?(page: JSONValue) {
        let bg = page["photoBg"] ?? .null
        guard bg["enabled"]?.boolValue == true else { return nil }
        if bg["source"]?.stringValue == "image" {
            guard let rev = page["pictureRev"].flatMap(Self.revision) else { return nil }
            source = .picture(revision: rev)
        } else {
            source = .photos
        }
        look = BackdropLook(json: bg)
        func clamp(_ v: Double?, _ def: Double, _ lo: Double, _ hi: Double) -> Double { v.map { min(hi, max(lo, $0)) } ?? def }
        cropX = clamp(bg["cropX"]?.lenientDouble, 50, 0, 100) / 100
        cropY = clamp(bg["cropY"]?.lenientDouble, 50, 0, 100) / 100
        zoom = clamp(bg["cropZoom"]?.lenientDouble, 100, 100, 400) / 100
    }

    static func revision(_ value: JSONValue) -> String? {
        switch value {
        case let .string(s): return s.isEmpty ? nil : s
        case let .number(n): return JSONValue.number(n).int64Value.map(String.init) ?? String(n)
        default: return nil
        }
    }
}

/// The display settings one host's `/api/config` gives this phone: what the panel's display controller acts on.
/// Everything comes from that host's config for this device id (the agent applies its per-phone overrides), so two
/// computers can give the same phone different settings.
public struct DisplaySettings: Equatable, Sendable {
    public var standby: StandbyMode
    /// Seconds the computer may be gone before the screen is let go (3…600, default 30).
    public var standbyGraceSec: Int
    public var night: NightSettings
    /// Show the night screen after the computer has been unreachable for `unreachableNightDelayMin` minutes.
    public var nightWhenUnreachable: Bool
    /// 1…30, default 5.
    public var unreachableNightDelayMin: Int
    /// Wave a hand over the proximity sensor to wake the night or dimmed screen (default on).
    public var proximityWake: Bool
    /// Move the panel a few points every 2 minutes.
    public var pixelShift: Bool
    /// Dim the panel after this many minutes without a touch; 0 = never.
    public var idleDimMin: Int
    /// Refresh slowly and without animations.
    public var eInk: Bool
    public var orientation: PanelOrientation
    /// Keep the panel pinned (Android screen pinning; Guided Access on iOS).
    public var pin: Bool
    /// The phone's volume keys turn pages (not possible on iOS; read only to say so).
    public var volumeKeys: Bool
    /// `wallpaperRev`: the computer has a wallpaper at this revision.
    public var wallpaperRevision: String?
    public var wallpaper: BackdropLook
    /// The ids of the computer's rules whose action is `night`.
    public var nightRules: Set<String>

    public init(standby: StandbyMode = .off, standbyGraceSec: Int = 30, night: NightSettings = NightSettings(),
                nightWhenUnreachable: Bool = false, unreachableNightDelayMin: Int = 5, proximityWake: Bool = true,
                pixelShift: Bool = false, idleDimMin: Int = 0, eInk: Bool = false,
                orientation: PanelOrientation = .landscape, pin: Bool = false, volumeKeys: Bool = true,
                wallpaperRevision: String? = nil, wallpaper: BackdropLook = BackdropLook(), nightRules: Set<String> = []) {
        self.standby = standby
        self.standbyGraceSec = standbyGraceSec
        self.night = night
        self.nightWhenUnreachable = nightWhenUnreachable
        self.unreachableNightDelayMin = unreachableNightDelayMin
        self.proximityWake = proximityWake
        self.pixelShift = pixelShift
        self.idleDimMin = idleDimMin
        self.eInk = eInk
        self.orientation = orientation
        self.pin = pin
        self.volumeKeys = volumeKeys
        self.wallpaperRevision = wallpaperRevision
        self.wallpaper = wallpaper
        self.nightRules = nightRules
    }

    /// Reads the `config` object of `GET /api/config`.
    public init(config: JSONValue?) {
        let c = config ?? .null
        let d = c["display"] ?? .null
        standby = d["standby"]?.stringValue.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            .flatMap(StandbyMode.init(rawValue:)) ?? .off
        standbyGraceSec = min(600, max(3, d["standbyGraceSec"]?.lenientInt ?? 30))
        night = NightSettings(json: c["night"])
        nightWhenUnreachable = d["nightWhenUnreachable"]?.boolValue == true
        let delay = d["unreachableNightDelayMin"]?.lenientInt ?? 5
        unreachableNightDelayMin = min(30, max(1, delay == 0 ? 5 : delay))
        proximityWake = d["proximityWake"]?.boolValue != false
        pixelShift = d["pixelShift"]?.boolValue == true
        idleDimMin = Int(min(24 * 60, max(0, (d["idleDimMin"]?.lenientDouble ?? 0).rounded(.down))))
        eInk = d["eInk"]?.boolValue == true
        orientation = d["orientation"]?.stringValue.flatMap(PanelOrientation.init(rawValue:)) ?? .landscape
        pin = d["pin"]?.boolValue == true
        volumeKeys = d["volumeKeys"]?.boolValue != false
        wallpaperRevision = c["wallpaperRev"].flatMap(PagePhotoBackground.revision)
        wallpaper = BackdropLook(json: d["wallpaper"])
        nightRules = Set((c["rules"]?.arrayValue ?? []).compactMap { rule in
            rule["then"]?.stringValue == "night" ? rule["id"]?.stringValue : nil
        })
    }

    public init(_ config: AgentConfig?) {
        self.init(config: config?.config)
    }

    /// Whether one of `activeRules` (the agent's `state.rules`) has the `night` action.
    public func ruleNight(activeRules: [String]?) -> Bool {
        guard let activeRules, !nightRules.isEmpty else { return false }
        return activeRules.contains(where: nightRules.contains)
    }

    /// The path of the wallpaper, when the computer has one.
    public var wallpaperPath: String? {
        wallpaperRevision.map { "/api/wallpaper?v=" + Self.query($0) }
    }

    /// The path of a page's own picture.
    public static func pagePicturePath(pageID: String, revision: String) -> String {
        "/api/wallpaper?page=" + query(pageID) + "&v=" + query(revision)
    }

    /// The path of one Photo frame picture.
    public static func photoPath(id: String) -> String {
        "/api/photos/" + (id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(["/", "?", "#"])) ?? id)
    }

    static func query(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed.subtracting(["&", "=", "+", "#"])) ?? value
    }
}
