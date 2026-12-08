import Foundation

/// The parts of `GET /api/state` beside `pc` that the system widgets read (agent `Program.cs` `State()`). Each may be
/// null: the agent sends `ping` only once a ping target answered, `privacy` only where microphone and camera use can
/// be read, `obs` only while OBS is connected and `update` only when a newer release exists.
public struct SystemReadings: Decodable, Equatable, Sendable {
    public var ping: PingReading?
    public var privacy: PrivacyReading?
    public var obs: OBSLive?
    public var update: AgentUpdateNotice?

    public init(ping: PingReading? = nil, privacy: PrivacyReading? = nil, obs: OBSLive? = nil,
                update: AgentUpdateNotice? = nil) {
        self.ping = ping
        self.privacy = privacy
        self.obs = obs
        self.update = update
    }

    enum CodingKeys: String, CodingKey { case ping, privacy, obs, update }

    /// Each reading on its own: one the app cannot read is left out without costing the others.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ping = (try? c.decodeIfPresent(PingReading.self, forKey: .ping)) ?? nil
        privacy = (try? c.decodeIfPresent(PrivacyReading.self, forKey: .privacy)) ?? nil
        obs = (try? c.decodeIfPresent(OBSLive.self, forKey: .obs)) ?? nil
        update = (try? c.decodeIfPresent(AgentUpdateNotice.self, forKey: .update)) ?? nil
    }
}

/// `PingMonitor.PingSnapshot`: the last round trip to the configured host, ms.
public struct PingReading: Decodable, Equatable, Sendable {
    public var host: String?
    public var ms: Double?
    public var avgMs: Double?
    public var lossPct: Double?

    public init(host: String? = nil, ms: Double? = nil, avgMs: Double? = nil, lossPct: Double? = nil) {
        self.host = host
        self.ms = ms
        self.avgMs = avgMs
        self.lossPct = lossPct
    }
}

/// `PrivacyMonitor.PrivacySnapshot`: whether the microphone and camera are in use. `nil` for one the computer cannot
/// detect.
public struct PrivacyReading: Decodable, Equatable, Sendable {
    public var mic: Bool?
    public var camera: Bool?
    public var micApps: [String]
    public var cameraApps: [String]

    public init(mic: Bool? = nil, camera: Bool? = nil, micApps: [String] = [], cameraApps: [String] = []) {
        self.mic = mic
        self.camera = camera
        self.micApps = micApps
        self.cameraApps = cameraApps
    }

    enum CodingKeys: String, CodingKey { case mic, camera, micApps, cameraApps }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        mic = try c.decodeIfPresent(Bool.self, forKey: .mic)
        camera = try c.decodeIfPresent(Bool.self, forKey: .camera)
        micApps = (try? c.decodeIfPresent([String].self, forKey: .micApps)) ?? []
        cameraApps = (try? c.decodeIfPresent([String].self, forKey: .cameraApps)) ?? []
    }
}

/// OBS while it is connected: streaming, recording and paused.
public struct OBSLive: Decodable, Equatable, Sendable {
    public var streaming: Bool
    public var recording: Bool
    public var recordPaused: Bool

    public init(streaming: Bool = false, recording: Bool = false, recordPaused: Bool = false) {
        self.streaming = streaming
        self.recording = recording
        self.recordPaused = recordPaused
    }

    enum CodingKeys: String, CodingKey { case streaming, recording, recordPaused }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        streaming = (try? c.decodeIfPresent(Bool.self, forKey: .streaming)) ?? false
        recording = (try? c.decodeIfPresent(Bool.self, forKey: .recording)) ?? false
        recordPaused = (try? c.decodeIfPresent(Bool.self, forKey: .recordPaused)) ?? false
    }

    /// Streaming, or recording and not paused.
    public var isLive: Bool { streaming || (recording && !recordPaused) }
}

/// `state.update`: a newer release exists. `agent` is the desktop agent; `app` is upstream's Android app, which says
/// nothing about this one.
public struct AgentUpdateNotice: Decodable, Equatable, Sendable {
    public var latest: String?
    public var app: Bool?
    public var agent: Bool?

    public init(latest: String? = nil, app: Bool? = nil, agent: Bool? = nil) {
        self.latest = latest
        self.app = app
        self.agent = agent
    }

    /// The agent version to mention, when a newer agent is available.
    public var newerAgent: String? {
        guard agent == true, let latest, !latest.isEmpty else { return nil }
        return latest
    }
}

/// `SystemMonitor.CpuCoreReading`: one core.
public struct CPUCoreReading: Decodable, Equatable, Sendable, Identifiable {
    public var number: Int
    public var temperature: Double?
    public var clockMhz: Double?
    public var load: Double?

    public var id: Int { number }

    public init(number: Int, temperature: Double? = nil, clockMhz: Double? = nil, load: Double? = nil) {
        self.number = number
        self.temperature = temperature
        self.clockMhz = clockMhz
        self.load = load
    }
}
