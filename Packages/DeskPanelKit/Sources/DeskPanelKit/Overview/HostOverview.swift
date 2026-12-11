import Foundation

/// What the All Computers overview shows for one paired computer at one moment: its connection status, its key
/// metrics, what needs the user, and how old the data is. Built from that host's own connection only
/// (`HostConnection.overview(at:)`), so two cards side by side never mix data, and pure so it is tested on its own.
public struct HostOverview: Equatable, Sendable, Identifiable {
    public var id: HostID
    public var name: String
    /// `windows`, `linux`, `macos`, or nil before the first state.
    public var os: String?
    public var phase: HostPhase
    /// When the data on screen last changed: the newest fresh sample, else the last answer; nil before any.
    public var updatedAt: Date?
    /// The route the last answer came over (the USB cable or a Wi-Fi/Tailscale address).
    public var route: HostRoute?
    public var metrics: Metrics
    /// Permission prompts this phone has not answered (S8).
    public var promptsWaiting: Int
    public var sessions: Sessions

    public init(id: HostID, name: String, os: String? = nil, phase: HostPhase, updatedAt: Date? = nil,
                route: HostRoute? = nil, metrics: Metrics = Metrics(), promptsWaiting: Int = 0,
                sessions: Sessions = Sessions()) {
        self.id = id
        self.name = name
        self.os = os
        self.phase = phase
        self.updatedAt = updatedAt
        self.route = route
        self.metrics = metrics
        self.promptsWaiting = promptsWaiting
        self.sessions = sessions
    }

    /// The numbers the card can show; nil where the computer reports nothing.
    public struct Metrics: Equatable, Sendable {
        public var cpu: Double?
        public var cpuTemp: Double?
        public var memoryUsedGb: Double?
        public var memoryTotalGb: Double?
        public var gpu: Double?
        public var gpuTemp: Double?
        public var netDownBps: Double?
        public var netUpBps: Double?
        /// The fullest disk.
        public var disk: DiskInfo?
        public var uptimeSec: Int64?

        public init(cpu: Double? = nil, cpuTemp: Double? = nil, memoryUsedGb: Double? = nil, memoryTotalGb: Double? = nil,
                    gpu: Double? = nil, gpuTemp: Double? = nil, netDownBps: Double? = nil, netUpBps: Double? = nil,
                    disk: DiskInfo? = nil, uptimeSec: Int64? = nil) {
            self.cpu = cpu
            self.cpuTemp = cpuTemp
            self.memoryUsedGb = memoryUsedGb
            self.memoryTotalGb = memoryTotalGb
            self.gpu = gpu
            self.gpuTemp = gpuTemp
            self.netDownBps = netDownBps
            self.netUpBps = netUpBps
            self.disk = disk
            self.uptimeSec = uptimeSec
        }

        public init(_ pc: PCSnapshot?) {
            guard let pc else { self.init(); return }
            let gpu = pc.allGPUs.first
            let fullest = (pc.disks ?? []).filter { $0.totalGb > 0 }.max { $0.usedGb / $0.totalGb < $1.usedGb / $1.totalGb }
            self.init(cpu: pc.cpu, cpuTemp: pc.cpuTemp, memoryUsedGb: pc.ramUsedGb, memoryTotalGb: pc.ramTotalGb,
                      gpu: gpu?.util, gpuTemp: gpu?.temp, netDownBps: pc.netDownBps, netUpBps: pc.netUpBps,
                      disk: fullest, uptimeSec: pc.uptimeSec)
        }

        /// Memory in use as a share of the total (0…1).
        public var memoryFraction: Double? {
            guard let used = memoryUsedGb, let total = memoryTotalGb, total > 0 else { return nil }
            return min(max(used / total, 0), 1)
        }

        /// The fullest disk's use as a share (0…1).
        public var diskFraction: Double? {
            guard let disk, disk.totalGb > 0 else { return nil }
            return min(max(disk.usedGb / disk.totalGb, 0), 1)
        }

        /// The hottest temperature reported (CPU or GPU).
        public var temperature: Double? {
            [cpuTemp, gpuTemp].compactMap { $0 }.max()
        }

        /// Whether the computer reports this metric at all (the card leaves out the ones it does not).
        public func has(_ metric: OverviewMetric) -> Bool {
            switch metric {
            case .cpu: return cpu != nil
            case .memory: return memoryFraction != nil
            case .gpu: return gpu != nil
            case .temperature: return temperature != nil
            case .network: return netDownBps != nil || netUpBps != nil
            case .disk: return diskFraction != nil
            case .uptime: return uptimeSec != nil
            }
        }
    }

    /// The host's AI coding sessions as the card summarizes them.
    public struct Sessions: Equatable, Sendable {
        /// Whether the computer reports sessions at all (`/api/work` read).
        public var available: Bool
        /// Sessions waiting for the user's input, newest first.
        public var waiting: [CodingSession]
        public var running: Int
        public var failed: Int

        public init(available: Bool = false, waiting: [CodingSession] = [], running: Int = 0, failed: Int = 0) {
            self.available = available
            self.waiting = waiting
            self.running = running
            self.failed = failed
        }

        public init(_ work: JSONValue?) {
            guard let work else { self.init(); return }
            let feed = WorkFeed(work)
            let ordered = feed.ordered
            self.init(available: true,
                      waiting: ordered.filter { $0.activity == .waiting },
                      running: ordered.filter { $0.activity == .working }.count,
                      failed: ordered.filter { $0.activity == .failed }.count)
        }
    }

    /// The data on screen is not live: the computer is stale, offline or refuses this phone. The card then shows
    /// `updatedAt` so the user can tell how old the numbers are.
    public var isStale: Bool {
        switch phase {
        case .stale, .offline, .unauthorized: return true
        case .online, .connecting: return false
        }
    }

    /// How many things wait for the user on this computer: unanswered prompts and sessions waiting for input.
    public var attentionCount: Int { promptsWaiting + sessions.waiting.count }

    /// Whether an action may be sent to this computer now: it is not offline, refusing this phone or still without
    /// a first answer. Anything else is sent once and its outcome shown (`TargetedActionRunner`).
    public var acceptsActions: Bool { TargetedActionRunner.mayRun(in: phase) }
}

/// One metric tile of an overview card.
public enum OverviewMetric: String, CaseIterable, Codable, Sendable, Identifiable {
    case cpu, memory, gpu, temperature, network, disk, uptime

    public var id: String { rawValue }

    /// Shown until the user picks their own for a computer.
    public static let standard: [OverviewMetric] = [.cpu, .memory, .gpu, .temperature, .network]
}

extension HostConnection {
    /// This host's overview at `date`, from its own state, health, approvals and sessions only.
    public func overview(at date: Date, uptime: TimeInterval = ProcessInfo.processInfo.systemUptime) -> HostOverview {
        HostOverview(
            id: id,
            name: credentials.name,
            os: state?.os,
            phase: phase(at: date),
            updatedAt: health.lastFreshSampleAt ?? health.lastSuccessAt,
            route: activeRoute,
            metrics: HostOverview.Metrics(state?.pc),
            promptsWaiting: prompts.waitingCount(at: date, uptime: uptime),
            sessions: session.unavailable.contains(.work) ? HostOverview.Sessions() : HostOverview.Sessions(session.work)
        )
    }
}
