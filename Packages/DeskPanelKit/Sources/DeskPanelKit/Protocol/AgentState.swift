import Foundation

/// The parts of the agent's `GET /api/state` answer this app reads. The agent sends many more fields (media, audio,
/// rules, toggles…); unknown fields are ignored, and every field here may be missing or null so that older and newer
/// agents decode. Shape recorded from agent 0.10.19 (`Tests/…/Fixtures/stock-0.10.19/state-200.json`).
public struct AgentState: Decodable, Equatable, Sendable {
    /// Agent clock, Unix milliseconds.
    public var ts: Int64?
    /// The computer's name (`Environment.MachineName`).
    public var host: String?
    /// "windows", "linux" or "macos".
    public var os: String?
    /// Changes whenever the layout or settings change on the computer: reload `/api/config`.
    public var cfgVersion: String?
    /// Changes whenever a pushed value changes: reload `/api/push`.
    public var pushVersion: Int64?
    /// The newest event sequence number. Lower than before means the agent restarted.
    public var evSeq: Int64?
    /// Events after `?ev=<seq>` (at most a minute old). Always empty in stream frames and without `?ev=`.
    public var events: [PanelEvent]
    /// The latest system sample; null for the first second after the agent starts.
    public var pc: PCSnapshot?
    /// While rules are paused (the overview's button), until when: agent clock, Unix milliseconds.
    public var rulesPaused: Int64?
    /// The ids of the computer's rules that are active now (`state.rules`); nil when the agent does not send it.
    public var rules: [String]?
    /// On/off state of the toggle shortcut keys, by shortcut id (only keys whose state the agent knows).
    public var toggles: [String: Bool]
    /// For each cycle key, the id of the key it ran last (empty after an agent restart).
    public var cycles: [String: String]
    /// The readings beside `pc` that system widgets show: ping, microphone and camera use, OBS, agent update notice.
    public var readings = SystemReadings()
    /// What plays and the volume: `media`, `audio` and `mediaAudio` (S5).
    public var playback = MediaReadings()
    /// The whole answer as the agent sent it, for Custom HTML widgets (`phonebox.on('state')`, S11).
    public var json: JSONValue?

    public init(ts: Int64? = nil, host: String? = nil, os: String? = nil, cfgVersion: String? = nil,
                pushVersion: Int64? = nil, evSeq: Int64? = nil, events: [PanelEvent] = [], pc: PCSnapshot? = nil,
                rulesPaused: Int64? = nil, rules: [String]? = nil, toggles: [String: Bool] = [:],
                cycles: [String: String] = [:]) {
        self.ts = ts
        self.host = host
        self.os = os
        self.cfgVersion = cfgVersion
        self.pushVersion = pushVersion
        self.evSeq = evSeq
        self.events = events
        self.pc = pc
        self.rulesPaused = rulesPaused
        self.rules = rules
        self.toggles = toggles
        self.cycles = cycles
    }

    enum CodingKeys: String, CodingKey {
        case ts, host, os, cfgVersion, pushVersion, evSeq, events, pc, rulesPaused, rules, toggles, cycles
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ts = try c.decodeLenientInt64(forKey: .ts)
        host = try c.decodeIfPresent(String.self, forKey: .host)
        os = try c.decodeIfPresent(String.self, forKey: .os)
        cfgVersion = try c.decodeLenientString(forKey: .cfgVersion)
        pushVersion = try c.decodeLenientInt64(forKey: .pushVersion)
        evSeq = try c.decodeLenientInt64(forKey: .evSeq)
        // One malformed event must not cost the whole state (and with it the heartbeat).
        events = (try c.decodeIfPresent([Lossy<PanelEvent>].self, forKey: .events) ?? []).compactMap(\.value)
        pc = try c.decodeIfPresent(PCSnapshot.self, forKey: .pc)
        rulesPaused = try c.decodeLenientInt64(forKey: .rulesPaused)
        rules = (try? c.decodeIfPresent([JSONValue].self, forKey: .rules))?.compactMap(\.stringValue)
        // Never fatal: a malformed map only loses the key faces.
        toggles = ((try? c.decodeIfPresent([String: JSONValue].self, forKey: .toggles)) ?? nil)?
            .compactMapValues(\.boolValue) ?? [:]
        cycles = ((try? c.decodeIfPresent([String: JSONValue].self, forKey: .cycles)) ?? nil)?
            .compactMapValues(\.stringValue) ?? [:]
        readings = (try? SystemReadings(from: decoder)) ?? SystemReadings()
        playback = (try? MediaReadings(from: decoder)) ?? MediaReadings()
        json = try? JSONValue(from: decoder)
    }
}

/// Decodes an element if it can, or nil, without failing the array around it.
struct Lossy<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}

/// `SystemMonitor.PcSnapshot` on the agent: one sample a second.
/// Units: percent for loads, °C, GB for memory and disks, bytes per second for the network.
public struct PCSnapshot: Decodable, Equatable, Sendable {
    public var cpu: Double?
    public var cpuTemp: Double?
    public var cpuName: String?
    public var cpuPower: Double?
    public var ramUsedGb: Double?
    public var ramTotalGb: Double?
    public var swapUsedGb: Double?
    public var swapTotalGb: Double?
    public var gpu: GPUInfo?
    public var gpus: [GPUInfo]?
    public var netDownBps: Double?
    public var netUpBps: Double?
    public var disks: [DiskInfo]?
    public var uptimeSec: Int64?
    /// Counts samples, so a new one can be told from the same one sent again.
    public var seq: Int64?
    /// Changes when the agent restarts (seq starts again).
    public var runId: String?
    /// Per-core load, clock and temperature (0.10.14+, Windows with LibreHardwareMonitor and Linux); nil otherwise.
    public var cpuCores: [CPUCoreReading]?
    /// The busiest core's load, percent.
    public var cpuCoreMaxLoad: Double?
    /// Core voltage, V.
    public var cpuCoreVoltage: Double?
    /// The cores' own power, W (package power is `cpuPower`).
    public var cpuCoresPower: Double?

    public init(
        cpu: Double? = nil, cpuTemp: Double? = nil, cpuName: String? = nil, cpuPower: Double? = nil,
        ramUsedGb: Double? = nil, ramTotalGb: Double? = nil, swapUsedGb: Double? = nil, swapTotalGb: Double? = nil,
        gpu: GPUInfo? = nil, gpus: [GPUInfo]? = nil, netDownBps: Double? = nil, netUpBps: Double? = nil,
        disks: [DiskInfo]? = nil, uptimeSec: Int64? = nil, seq: Int64? = nil, runId: String? = nil
    ) {
        self.cpu = cpu
        self.cpuTemp = cpuTemp
        self.cpuName = cpuName
        self.cpuPower = cpuPower
        self.ramUsedGb = ramUsedGb
        self.ramTotalGb = ramTotalGb
        self.swapUsedGb = swapUsedGb
        self.swapTotalGb = swapTotalGb
        self.gpu = gpu
        self.gpus = gpus
        self.netDownBps = netDownBps
        self.netUpBps = netUpBps
        self.disks = disks
        self.uptimeSec = uptimeSec
        self.seq = seq
        self.runId = runId
    }

    /// Every GPU the agent reports: `gpus` when present, else the single `gpu` older agents send.
    public var allGPUs: [GPUInfo] {
        if let gpus, !gpus.isEmpty { return gpus }
        return gpu.map { [$0] } ?? []
    }

    /// Memory in use as a share of the total (0…1), when both are known.
    public var memoryFraction: Double? {
        guard let used = ramUsedGb, let total = ramTotalGb, total > 0 else { return nil }
        return min(max(used / total, 0), 1)
    }

    /// Identifies one sample across polls: a new value means the agent's sampler moved on.
    public var sampleIdentity: String? {
        guard let seq else { return nil }
        return "\(runId ?? "-"):\(seq)"
    }
}

public struct GPUInfo: Decodable, Equatable, Sendable, Identifiable {
    public var name: String?
    /// Load, percent.
    public var util: Double?
    public var temp: Double?
    public var power: Double?
    public var powerLimit: Double?
    public var vramUsed: Double?
    public var vramTotal: Double?
    public var fan: Double?
    public var clock: Double?
    public var vendor: String?
    public var integrated: Bool?
    /// Where the readings came from: "nvidia-smi", "lhm", "windows", "sysfs", "ioreg", joined with "+".
    public var source: String?
    public var hotSpot: Double?
    public var memTemp: Double?
    /// Memory clock, MHz.
    public var memClock: Double?
    /// System memory the GPU uses, GB (what an integrated GPU mostly lives on).
    public var sharedUsed: Double?
    public var sharedTotal: Double?
    /// Board power as a share of its limit, percent (all Windows reports for cards without a vendor tool).
    public var powerPct: Double?
    public var fanRpm: Double?
    /// The card's highest safe temperature, °C.
    public var tempMax: Double?
    public var driver: String?

    public var id: String { name ?? "gpu" }

    public init(name: String? = nil, util: Double? = nil, temp: Double? = nil, power: Double? = nil,
                powerLimit: Double? = nil, vramUsed: Double? = nil, vramTotal: Double? = nil,
                fan: Double? = nil, clock: Double? = nil, vendor: String? = nil, integrated: Bool? = nil) {
        self.name = name
        self.util = util
        self.temp = temp
        self.power = power
        self.powerLimit = powerLimit
        self.vramUsed = vramUsed
        self.vramTotal = vramTotal
        self.fan = fan
        self.clock = clock
        self.vendor = vendor
        self.integrated = integrated
    }

    public var vramFraction: Double? {
        guard let used = vramUsed, let total = vramTotal, total > 0 else { return nil }
        return min(max(used / total, 0), 1)
    }
}

public struct DiskInfo: Decodable, Equatable, Sendable, Identifiable {
    public var name: String
    public var usedGb: Double
    public var totalGb: Double

    public var id: String { name }

    public init(name: String, usedGb: Double, totalGb: Double) {
        self.name = name
        self.usedGb = usedGb
        self.totalGb = totalGb
    }

    public var fraction: Double { totalGb > 0 ? min(max(usedGb / totalGb, 0), 1) : 0 }

    enum CodingKeys: String, CodingKey { case name, usedGb, totalGb }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Disk"
        usedGb = try c.decodeIfPresent(Double.self, forKey: .usedGb) ?? 0
        totalGb = try c.decodeIfPresent(Double.self, forKey: .totalGb) ?? 0
    }
}

public enum AgentStateDecoder {
    public static func decode(_ data: Data) throws -> AgentState {
        try JSONDecoder().decode(AgentState.self, from: data)
    }

    public static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        try JSONDecoder().decode(type, from: data)
    }
}
