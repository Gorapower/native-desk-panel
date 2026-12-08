import Foundation

// Shapes of the agent's Control Deck answers (`ControlDeck.Models.cs` and `ControlDeck.cs` `Snapshot` in PhoneBox
// agent 0.10.19). Recorded from a stock Linux agent (`Fixtures/stock-0.10.19/deck/`) and written from the C# records
// for Windows (`Fixtures/synthetic/deck/`). Every field may be missing or null so older and newer agents decode.

/// `GET /api/controls/state`: everything the deck widgets show. One answer serves every deck widget of a host.
public struct DeckSnapshot: Decodable, Equatable, Sendable {
    /// "windows", "linux" or "macos".
    public var platform: String?
    public var audio: DeckAudio
    public var media: [DeckMedia]
    public var mediaError: String?
    public var monitors: [DeckMonitor]
    public var powerPlans: [DeckItem]
    public var midi: [DeckItem]
    public var hardwareLoading: Bool
    /// The desktop's Control Deck bindings (only id, name, kind, state, availability; targets stay on the computer).
    public var actions: [DeckItem]
    /// The shortcuts, as deck items (`kind` app, shortcut, keys, text or macro). Run through `action` as `shortcut:<id>`.
    public var shortcuts: [DeckItem]
    public var profiles: [DeckItem]
    public var allowListening: Bool
    public var allowPower: Bool
    public var ducking: Bool
    /// Microphones the emergency mute or "mics off" closed that "Unmute microphones" would open again.
    public var micsToUnmute: Int
    public var equalizer: DeckEqualizer?
    public var sleep: [DeckSleepTimer]

    public init(platform: String? = nil, audio: DeckAudio = DeckAudio(), media: [DeckMedia] = [],
                mediaError: String? = nil, monitors: [DeckMonitor] = [], powerPlans: [DeckItem] = [],
                midi: [DeckItem] = [], hardwareLoading: Bool = false, actions: [DeckItem] = [],
                shortcuts: [DeckItem] = [], profiles: [DeckItem] = [], allowListening: Bool = false,
                allowPower: Bool = false, ducking: Bool = false, micsToUnmute: Int = 0,
                equalizer: DeckEqualizer? = nil, sleep: [DeckSleepTimer] = []) {
        self.platform = platform
        self.audio = audio
        self.media = media
        self.mediaError = mediaError
        self.monitors = monitors
        self.powerPlans = powerPlans
        self.midi = midi
        self.hardwareLoading = hardwareLoading
        self.actions = actions
        self.shortcuts = shortcuts
        self.profiles = profiles
        self.allowListening = allowListening
        self.allowPower = allowPower
        self.ducking = ducking
        self.micsToUnmute = micsToUnmute
        self.equalizer = equalizer
        self.sleep = sleep
    }

    enum CodingKeys: String, CodingKey {
        case platform, audio, media, mediaError, monitors, powerPlans, midi, hardwareLoading, actions, shortcuts
        case profiles, allowListening, allowPower, ducking, micsToUnmute, equalizer, sleep
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        platform = try? c.decodeIfPresent(String.self, forKey: .platform)
        audio = (try? c.decodeIfPresent(DeckAudio.self, forKey: .audio)) ?? DeckAudio()
        media = c.lossyArray(DeckMedia.self, forKey: .media)
        mediaError = try? c.decodeIfPresent(String.self, forKey: .mediaError)
        monitors = c.lossyArray(DeckMonitor.self, forKey: .monitors)
        powerPlans = c.lossyArray(DeckItem.self, forKey: .powerPlans)
        midi = c.lossyArray(DeckItem.self, forKey: .midi)
        hardwareLoading = (try? c.decodeIfPresent(Bool.self, forKey: .hardwareLoading)) ?? false
        actions = c.lossyArray(DeckItem.self, forKey: .actions)
        shortcuts = c.lossyArray(DeckItem.self, forKey: .shortcuts)
        profiles = c.lossyArray(DeckItem.self, forKey: .profiles)
        allowListening = (try? c.decodeIfPresent(Bool.self, forKey: .allowListening)) ?? false
        allowPower = (try? c.decodeIfPresent(Bool.self, forKey: .allowPower)) ?? false
        ducking = (try? c.decodeIfPresent(Bool.self, forKey: .ducking)) ?? false
        micsToUnmute = (try? c.decodeLenientInt64(forKey: .micsToUnmute)).flatMap { $0 }.map(Int.init) ?? 0
        equalizer = try? c.decodeIfPresent(DeckEqualizer.self, forKey: .equalizer)
        sleep = c.lossyArray(DeckSleepTimer.self, forKey: .sleep)
    }
}

/// A Control Deck binding, a shortcut, a profile or a power plan (`DeckItem`).
public struct DeckItem: Decodable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var kind: String
    /// "Ready", "Running", "Playing", "Active", a service state, a mixer level…; nil when the agent has none.
    public var state: String?
    public var available: Bool
    /// Changes when a radio station's logo changes.
    public var rev: String?

    public init(id: String, name: String, kind: String, state: String? = nil, available: Bool = true, rev: String? = nil) {
        self.id = id
        self.name = name
        self.kind = kind
        self.state = state
        self.available = available
        self.rev = rev
    }

    enum CodingKeys: String, CodingKey { case id, name, kind, state, available, rev }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeLenientString(forKey: .id) ?? ""
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? id
        kind = (try? c.decodeIfPresent(String.self, forKey: .kind)) ?? ""
        state = try c.decodeLenientString(forKey: .state)
        available = (try? c.decodeIfPresent(Bool.self, forKey: .available)) ?? true
        rev = try c.decodeLenientString(forKey: .rev)
    }
}

/// The computer's audio: devices (outputs and microphones), application sessions, and the default device per role.
public struct DeckAudio: Decodable, Equatable, Sendable {
    public var available: Bool
    public var error: String?
    public var devices: [DeckDevice]
    public var sessions: [DeckSession]
    /// `"output:0"`… → device id: the default device per direction and Windows role (0 console, 1 media,
    /// 2 communications).
    public var defaults: [String: String]

    public init(available: Bool = false, error: String? = nil, devices: [DeckDevice] = [], sessions: [DeckSession] = [],
                defaults: [String: String] = [:]) {
        self.available = available
        self.error = error
        self.devices = devices
        self.sessions = sessions
        self.defaults = defaults
    }

    enum CodingKeys: String, CodingKey { case available, error, devices, sessions, defaults }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        available = (try? c.decodeIfPresent(Bool.self, forKey: .available)) ?? false
        error = try? c.decodeIfPresent(String.self, forKey: .error)
        devices = c.lossyArray(DeckDevice.self, forKey: .devices)
        sessions = c.lossyArray(DeckSession.self, forKey: .sessions)
        defaults = (try? c.decodeIfPresent([String: String].self, forKey: .defaults)) ?? [:]
    }
}

public struct DeckDevice: Decodable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    /// "output" or "input".
    public var direction: String
    public var isDefault: Bool
    public var volume: Int
    public var muted: Bool
    /// Linear 0…1.
    public var peak: Double
    public var channels: Int
    public var canControl: Bool
    /// Left and right volume, for the balance widget; nil when the device does not report them.
    public var channelVolumes: [Int]?

    public init(id: String, name: String, direction: String, isDefault: Bool = false, volume: Int = 0,
                muted: Bool = false, peak: Double = 0, channels: Int = 2, canControl: Bool = true,
                channelVolumes: [Int]? = nil) {
        self.id = id
        self.name = name
        self.direction = direction
        self.isDefault = isDefault
        self.volume = volume
        self.muted = muted
        self.peak = peak
        self.channels = channels
        self.canControl = canControl
        self.channelVolumes = channelVolumes
    }

    public var isInput: Bool { direction == "input" }
    public var isOutput: Bool { direction == "output" }

    enum CodingKeys: String, CodingKey {
        case id, name, direction, isDefault = "default", volume, muted, peak, channels, canControl, channelVolumes
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeLenientString(forKey: .id) ?? ""
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? id
        direction = (try? c.decodeIfPresent(String.self, forKey: .direction)) ?? ""
        isDefault = (try? c.decodeIfPresent(Bool.self, forKey: .isDefault)) ?? false
        volume = c.lenientInt(forKey: .volume) ?? 0
        muted = (try? c.decodeIfPresent(Bool.self, forKey: .muted)) ?? false
        peak = (try? c.decodeIfPresent(Double.self, forKey: .peak)) ?? 0
        channels = c.lenientInt(forKey: .channels) ?? 0
        canControl = (try? c.decodeIfPresent(Bool.self, forKey: .canControl)) ?? true
        channelVolumes = try? c.decodeIfPresent([Int].self, forKey: .channelVolumes)
    }
}

/// One application's audio (the agent groups an application's sessions; their id is `application:<name>`).
public struct DeckSession: Decodable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var pid: Int
    public var deviceId: String
    public var volume: Int
    public var muted: Bool
    public var peak: Double
    public var processName: String?
    public var active: Bool

    public init(id: String, name: String, pid: Int = 0, deviceId: String = "", volume: Int = 0, muted: Bool = false,
                peak: Double = 0, processName: String? = nil, active: Bool = true) {
        self.id = id
        self.name = name
        self.pid = pid
        self.deviceId = deviceId
        self.volume = volume
        self.muted = muted
        self.peak = peak
        self.processName = processName
        self.active = active
    }

    enum CodingKeys: String, CodingKey { case id, name, pid, deviceId, volume, muted, peak, processName, active }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeLenientString(forKey: .id) ?? ""
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? id
        pid = c.lenientInt(forKey: .pid) ?? 0
        deviceId = (try? c.decodeIfPresent(String.self, forKey: .deviceId)) ?? ""
        volume = c.lenientInt(forKey: .volume) ?? 0
        muted = (try? c.decodeIfPresent(Bool.self, forKey: .muted)) ?? false
        peak = (try? c.decodeIfPresent(Double.self, forKey: .peak)) ?? 0
        processName = try? c.decodeIfPresent(String.self, forKey: .processName)
        active = (try? c.decodeIfPresent(Bool.self, forKey: .active)) ?? true
    }
}

/// A media player the Control Deck can drive. Position and duration in milliseconds.
public struct DeckMedia: Decodable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var title: String
    public var playing: Bool
    public var position: Int64
    public var duration: Int64
    public var canSeek: Bool
    public var canShuffle: Bool
    public var canRepeat: Bool
    public var shuffle: Bool
    /// "None", "Track" or "List".
    public var repeatMode: String

    public init(id: String, name: String, title: String = "", playing: Bool = false, position: Int64 = 0,
                duration: Int64 = 0, canSeek: Bool = false, canShuffle: Bool = false, canRepeat: Bool = false,
                shuffle: Bool = false, repeatMode: String = "None") {
        self.id = id
        self.name = name
        self.title = title
        self.playing = playing
        self.position = position
        self.duration = duration
        self.canSeek = canSeek
        self.canShuffle = canShuffle
        self.canRepeat = canRepeat
        self.shuffle = shuffle
        self.repeatMode = repeatMode
    }

    enum CodingKeys: String, CodingKey {
        case id, name, title, playing, position, duration, canSeek, canShuffle, canRepeat, shuffle, repeatMode = "repeat"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeLenientString(forKey: .id) ?? ""
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? id
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? ""
        playing = (try? c.decodeIfPresent(Bool.self, forKey: .playing)) ?? false
        position = (try? c.decodeLenientInt64(forKey: .position)).flatMap { $0 } ?? 0
        duration = (try? c.decodeLenientInt64(forKey: .duration)).flatMap { $0 } ?? 0
        canSeek = (try? c.decodeIfPresent(Bool.self, forKey: .canSeek)) ?? false
        canShuffle = (try? c.decodeIfPresent(Bool.self, forKey: .canShuffle)) ?? false
        canRepeat = (try? c.decodeIfPresent(Bool.self, forKey: .canRepeat)) ?? false
        shuffle = (try? c.decodeIfPresent(Bool.self, forKey: .shuffle)) ?? false
        repeatMode = (try? c.decodeIfPresent(String.self, forKey: .repeatMode)) ?? "None"
    }
}

public struct DeckMonitor: Decodable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    /// 0…100, or nil when the monitor does not report it (no DDC/CI, or no brightness widget shown).
    public var brightness: Int?

    public init(id: String, name: String, brightness: Int? = nil) {
        self.id = id
        self.name = name
        self.brightness = brightness
    }

    enum CodingKeys: String, CodingKey { case id, name, brightness }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeLenientString(forKey: .id) ?? ""
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? id
        brightness = c.lenientInt(forKey: .brightness)
    }
}

/// The agent's ten-band equalizer (Linux, PipeWire). Gains in dB within ±`limit`.
public struct DeckEqualizer: Decodable, Equatable, Sendable {
    public var available: Bool
    public var enabled: Bool
    public var error: String?
    public var freqs: [Int]
    public var gains: [Double]
    public var limit: Double

    public init(available: Bool, enabled: Bool = false, error: String? = nil, freqs: [Int] = [], gains: [Double] = [],
                limit: Double = 12) {
        self.available = available
        self.enabled = enabled
        self.error = error
        self.freqs = freqs
        self.gains = gains
        self.limit = limit
    }

    enum CodingKeys: String, CodingKey { case available, enabled, error, freqs, gains, limit }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        available = (try? c.decodeIfPresent(Bool.self, forKey: .available)) ?? false
        enabled = (try? c.decodeIfPresent(Bool.self, forKey: .enabled)) ?? false
        error = try? c.decodeIfPresent(String.self, forKey: .error)
        freqs = (try? c.decodeIfPresent([Int].self, forKey: .freqs)) ?? []
        gains = (try? c.decodeIfPresent([Double].self, forKey: .gains)) ?? []
        limit = (try? c.decodeIfPresent(Double.self, forKey: .limit)) ?? 12
    }
}

/// A music sleep timer: pauses player `id` at `at` (agent clock, Unix milliseconds).
public struct DeckSleepTimer: Decodable, Equatable, Sendable {
    public var id: String
    public var at: Int64

    public init(id: String, at: Int64) {
        self.id = id
        self.at = at
    }

    enum CodingKeys: String, CodingKey { case id, at }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeLenientString(forKey: .id) ?? ""
        at = try c.decodeLenientInt64(forKey: .at) ?? 0
    }
}

/// A control's answer (`DeckResult`). `ok` false carries the agent's reason in `error`. `lease` is the push-to-talk
/// lease or the power confirmation nonce. `mics` and `camera` say what "mics off, camera off" and "Unmute
/// microphones" did to each part.
public struct DeckResult: Decodable, Equatable, Sendable {
    public var ok: Bool
    public var error: String?
    public var lease: String?
    /// "muted", "pending", "failed", "unmuted" or "none".
    public var mics: String?
    /// "stopped", "off", "not-connected" or "failed".
    public var camera: String?

    public init(ok: Bool, error: String? = nil, lease: String? = nil, mics: String? = nil, camera: String? = nil) {
        self.ok = ok
        self.error = error
        self.lease = lease
        self.mics = mics
        self.camera = camera
    }

    enum CodingKeys: String, CodingKey { case ok, error, lease, mics, camera }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = (try? c.decodeIfPresent(Bool.self, forKey: .ok)) ?? false
        error = try? c.decodeIfPresent(String.self, forKey: .error)
        lease = try? c.decodeIfPresent(String.self, forKey: .lease)
        mics = try? c.decodeIfPresent(String.self, forKey: .mics)
        camera = try? c.decodeIfPresent(String.self, forKey: .camera)
    }
}

/// `GET /api/controls/levels`: only ids and peaks, for meters between state reads.
public struct DeckLevels: Decodable, Equatable, Sendable {
    public var devices: [String: Double]
    public var sessions: [String: Double]

    public init(devices: [String: Double] = [:], sessions: [String: Double] = [:]) {
        self.devices = devices
        self.sessions = sessions
    }

    private struct Level: Decodable {
        let id: String
        let peak: Double
    }

    enum CodingKeys: String, CodingKey { case devices, sessions }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let devices = c.lossyArray(Level.self, forKey: .devices)
        let sessions = c.lossyArray(Level.self, forKey: .sessions)
        self.devices = Dictionary(devices.map { ($0.id, $0.peak) }, uniquingKeysWith: { _, last in last })
        self.sessions = Dictionary(sessions.map { ($0.id, $0.peak) }, uniquingKeysWith: { _, last in last })
    }
}

extension KeyedDecodingContainer {
    /// The decodable elements of an array; a missing, null or malformed array is empty.
    func lossyArray<T: Decodable>(_ type: T.Type, forKey key: Key) -> [T] {
        ((try? decodeIfPresent([Lossy<T>].self, forKey: key)) ?? nil)?.compactMap(\.value) ?? []
    }

    /// A whole number sent as a number or a string; a fraction is rounded.
    func lenientInt(forKey key: Key) -> Int? {
        guard let value = try? decodeIfPresent(JSONValue.self, forKey: key) else { return nil }
        switch value {
        case let .number(n) where n.isFinite: return Int(n.rounded())
        case let .string(s): return Int(s)
        default: return nil
        }
    }
}
