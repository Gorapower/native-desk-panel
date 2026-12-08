import Foundation

/// `GET /api/obs` (agent 0.10.19, `Program.cs` and `ObsMonitor.cs`): the OBS Studio widget's view.
public struct ObsStatus: Decodable, Equatable, Sendable {
    /// OBS is turned on in the computer's settings.
    public var enabled: Bool
    /// A widget of type `obs` or `obs-*` on an enabled page has its `control` option on: the agent then accepts
    /// commands on both OBS routes.
    public var control: Bool
    public var snapshot: ObsSnapshot

    public init(enabled: Bool, control: Bool, snapshot: ObsSnapshot) {
        self.enabled = enabled
        self.control = control
        self.snapshot = snapshot
    }

    enum CodingKeys: String, CodingKey { case enabled, control, snapshot }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = c.lenient(.enabled) ?? false
        control = c.lenient(.control) ?? false
        snapshot = c.lenient(.snapshot) ?? ObsSnapshot()
    }
}

/// `ObsSnapshot` in `ObsMonitor.cs`. After a disconnect the last values stay with `connected` false.
public struct ObsSnapshot: Decodable, Equatable, Sendable {
    public var connected = false
    public var error: String?
    public var streaming = false
    /// OBS's output duration, read every two seconds.
    public var streamMs: Int64 = 0
    public var recording = false
    public var recordPaused = false
    public var recordMs: Int64 = 0
    public var scene: String?
    /// Top to bottom as in OBS.
    public var scenes: [String] = []
    /// nil when OBS has no first microphone input (`mic1`).
    public var micMuted: Bool?
    public var micName: String?

    public init() {}

    enum CodingKeys: String, CodingKey {
        case connected, error, streaming, streamMs, recording, recordPaused, recordMs, scene, scenes, micMuted, micName
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        connected = c.lenient(.connected) ?? false
        error = c.lenient(.error)
        streaming = c.lenient(.streaming) ?? false
        streamMs = c.lenientInt(.streamMs) ?? 0
        recording = c.lenient(.recording) ?? false
        recordPaused = c.lenient(.recordPaused) ?? false
        recordMs = c.lenientInt(.recordMs) ?? 0
        scene = c.lenient(.scene)
        scenes = c.lenient(.scenes) ?? []
        micMuted = c.lenient(.micMuted)
        micName = c.lenient(.micName)
    }
}

/// `GET /api/controls/obs` (`ObsMonitor.Controls.cs`): what the OBS Control Deck widgets show.
public struct ObsDeck: Decodable, Equatable, Sendable {
    public var connected = false
    /// The agent is still discovering OBS's inputs.
    public var loading = false
    public var error: String?
    public var scene: String?
    public var scenes: [String] = []
    public var inputs: [ObsInput] = []
    /// The current scene's items.
    public var sources: [ObsSource] = []
    public var streaming = false
    public var recording = false
    public var recordPaused = false
    public var streamMs: Int64 = 0
    public var recordMs: Int64 = 0
    public var transitions: [String] = []
    public var transition: String?
    /// Milliseconds; nil for a fixed transition (Cut).
    public var duration: Int?
    public var replayAvailable = false
    public var replayActive: Bool?
    public var cameraAvailable = false
    public var cameraActive: Bool?

    public init() {}

    enum CodingKeys: String, CodingKey {
        case connected, loading, error, scene, scenes, inputs, sources, streaming, recording, recordPaused, streamMs
        case recordMs, transitions, transition, duration, replayAvailable, replayActive, cameraAvailable, cameraActive
    }

    struct TransitionEntry: Decodable {
        var transitionName: String?
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        connected = c.lenient(.connected) ?? false
        loading = c.lenient(.loading) ?? false
        error = c.lenient(.error)
        scene = c.lenient(.scene)
        scenes = c.lenient(.scenes) ?? []
        inputs = c.lenient(.inputs) ?? []
        sources = c.lenient(.sources) ?? []
        streaming = c.lenient(.streaming) ?? false
        recording = c.lenient(.recording) ?? false
        recordPaused = c.lenient(.recordPaused) ?? false
        streamMs = c.lenientInt(.streamMs) ?? 0
        recordMs = c.lenientInt(.recordMs) ?? 0
        transitions = (c.lenient(.transitions, [TransitionEntry].self) ?? []).compactMap(\.transitionName)
        transition = c.lenient(.transition)
        duration = c.lenientInt(.duration).map { Int($0) }
        replayAvailable = c.lenient(.replayAvailable) ?? false
        replayActive = c.lenient(.replayActive)
        cameraAvailable = c.lenient(.cameraAvailable) ?? false
        cameraActive = c.lenient(.cameraActive)
    }
}

/// An OBS input. `volume` is a percentage of OBS's linear multiplier (100 = 0 dB); nil when the input has no audio.
public struct ObsInput: Decodable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var volume: Int?
    public var muted: Bool?

    public init(id: String, name: String, volume: Int? = nil, muted: Bool? = nil) {
        self.id = id
        self.name = name
        self.volume = volume
        self.muted = muted
    }

    enum CodingKeys: String, CodingKey { case id, name, volume, muted }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenientID(.id) ?? ""
        name = c.lenient(.name) ?? id
        volume = c.lenientInt(.volume).map { Int($0) }
        muted = c.lenient(.muted)
    }
}

/// A scene item of the current scene, by its integer `sceneItemId`.
public struct ObsSource: Decodable, Equatable, Sendable, Identifiable {
    public var id: Int64
    public var name: String
    public var enabled: Bool

    public init(id: Int64, name: String, enabled: Bool) {
        self.id = id
        self.name = name
        self.enabled = enabled
    }

    enum CodingKeys: String, CodingKey { case id, name, enabled }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenientInt(.id) ?? -1
        name = c.lenient(.name) ?? ""
        enabled = c.lenient(.enabled) ?? false
    }
}

/// One OBS command. The `obs` widget uses `/api/obs/{action}` (400 `{error}` when refused); the Control Deck widgets
/// use `/api/controls/obs/{action}` (200 `{ok, error}`). Each is sent once: most are toggles.
public enum ObsCommand: Equatable, Sendable {
    // /api/obs
    case toggleRecord
    case toggleRecordPause
    case toggleStream
    case toggleMic
    case scene(String)
    // /api/controls/obs
    case deckVolume(input: String, percent: Int)
    /// Sets the mute state (not a toggle).
    case deckMute(input: String, muted: Bool)
    case deckSource(id: Int64, visible: Bool)
    case deckScene(String)
    case deckTransition(String)
    case deckDuration(ms: Int)
    case deckRecord
    case deckPause
    case deckStream
    case deckReplay
    case deckSaveReplay
    case deckCamera

    /// Uses the Control Deck route (answers `{ok, error}` with 200).
    public var isDeck: Bool {
        switch self {
        case .toggleRecord, .toggleRecordPause, .toggleStream, .toggleMic, .scene: return false
        default: return true
        }
    }

    public var path: String {
        switch self {
        case .toggleRecord: return "/api/obs/record"
        case .toggleRecordPause: return "/api/obs/pause"
        case .toggleStream: return "/api/obs/stream"
        case .toggleMic: return "/api/obs/mic"
        case let .scene(name): return ServicePath.make("/api/obs/scene", [("scene", name)])
        case let .deckVolume(input, percent):
            return ServicePath.make("/api/controls/obs/volume", [("id", input), ("value", String(min(100, max(0, percent))))])
        case let .deckMute(input, muted):
            return ServicePath.make("/api/controls/obs/mute", [("id", input), ("enabled", muted ? "true" : "false")])
        case let .deckSource(id, visible):
            return ServicePath.make("/api/controls/obs/source", [("id", String(id)), ("enabled", visible ? "true" : "false")])
        case let .deckScene(name): return ServicePath.make("/api/controls/obs/scene", [("id", name)])
        case let .deckTransition(name): return ServicePath.make("/api/controls/obs/transition", [("id", name)])
        case let .deckDuration(ms): return ServicePath.make("/api/controls/obs/duration", [("value", String(ObsRules.clampDuration(ms)))])
        case .deckRecord: return "/api/controls/obs/record"
        case .deckPause: return "/api/controls/obs/pause"
        case .deckStream: return "/api/controls/obs/stream"
        case .deckReplay: return "/api/controls/obs/replay"
        case .deckSaveReplay: return "/api/controls/obs/save-replay"
        case .deckCamera: return "/api/controls/obs/camera"
        }
    }
}

public enum ObsRules {
    public static let statusPath = "/api/obs"
    public static let deckPath = "/api/controls/obs"
    public static let durationRange = 50...10_000

    public static func clampDuration(_ ms: Int) -> Int { min(durationRange.upperBound, max(durationRange.lowerBound, ms)) }

    /// Rounds a transition duration to the slider's 50 ms steps.
    public static func durationStep(_ ms: Double) -> Int { clampDuration(Int((ms / 50).rounded()) * 50) }

    /// A running output's time now: the agent's value plus the phone's time since it arrived. A paused recording or
    /// a stopped output keeps the agent's value.
    public static func elapsed(ms: Int64, running: Bool, paused: Bool = false, receivedAt: TimeInterval?,
                               now: TimeInterval) -> Int64 {
        guard running, !paused, let receivedAt else { return max(0, ms) }
        return max(0, ms) + Int64(max(0, now - receivedAt) * 1000)
    }

    /// `h:mm:ss` from an hour on, `m:ss` below.
    public static func clock(_ ms: Int64) -> String {
        let total = max(0, ms) / 1000
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// Why the `obs` widget shows no live state, or nil when it can.
    public static func unavailable(_ status: ObsStatus) -> String? {
        if !status.enabled { return L("Turn on OBS in the computer's settings (General › OBS).") }
        if !status.snapshot.connected { return status.snapshot.error ?? L("Connecting to OBS…") }
        return nil
    }

    /// Why an OBS deck widget shows nothing, or nil when it can.
    public static func unavailable(_ deck: ObsDeck) -> String? {
        if deck.connected { return nil }
        if deck.loading { return deck.error ?? L("Discovering OBS controls…") }
        return deck.error ?? L("Connect OBS in the computer's settings.")
    }

    /// The sentence shown instead of controls when the agent does not accept OBS commands.
    public static var controlOff: String { L("Control is off: turn on Control for an OBS widget in the computer's settings.") }
}
