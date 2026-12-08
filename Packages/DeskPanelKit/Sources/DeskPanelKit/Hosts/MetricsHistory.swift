import Foundation

/// One point of the charts.
public struct MetricPoint: Equatable, Sendable, Identifiable {
    public var date: Date
    public var cpu: Double?
    public var gpu: Double?
    public var memory: Double?
    public var netDownBps: Double?
    public var netUpBps: Double?
    /// Every chart series of this sample (`SystemMetric`), only the ones the computer reported.
    public var readings: [SystemMetric: Double] = [:]

    public var id: Date { date }

    public init(date: Date, cpu: Double? = nil, gpu: Double? = nil, memory: Double? = nil,
                netDownBps: Double? = nil, netUpBps: Double? = nil) {
        self.date = date
        self.cpu = cpu
        self.gpu = gpu
        self.memory = memory
        self.netDownBps = netDownBps
        self.netUpBps = netUpBps
    }

    public init(date: Date, snapshot: PCSnapshot) {
        self.init(
            date: date,
            cpu: snapshot.cpu,
            gpu: snapshot.allGPUs.first?.util,
            memory: snapshot.memoryFraction.map { $0 * 100 },
            netDownBps: snapshot.netDownBps,
            netUpBps: snapshot.netUpBps
        )
    }

    /// One sample of a state that has `pc`, with every chart series (ping comes from beside `pc`).
    public init(date: Date, state: AgentState) {
        if let pc = state.pc { self.init(date: date, snapshot: pc) } else { self.init(date: date) }
        readings = SystemMetric.readings(of: state)
    }
}

extension MetricsHistory {
    /// One series over the last `seconds`, oldest first; samples without a value are left out.
    public func series(_ metric: SystemMetric, last seconds: TimeInterval? = nil) -> [(date: Date, value: Double)] {
        let key = metric.historySeries
        let cutoff = seconds.flatMap { s in points.last.map { $0.date.addingTimeInterval(-s) } }
        return points.compactMap { point in
            if let cutoff, point.date < cutoff { return nil }
            return point.readings[key].map { (point.date, $0) }
        }
    }

    /// The recent values that set `metric`'s scale: download and upload share one, so their lines compare.
    public func scaleValues(_ metric: SystemMetric, last seconds: TimeInterval? = nil) -> [Double] {
        let metrics: [SystemMetric] = metric.isRate ? [.down, .up] : [metric]
        return metrics.flatMap { series($0, last: seconds).map(\.value) }
    }
}

/// The recent samples of one host, oldest first, kept for `window` seconds and at most `capacity` points.
public struct MetricsHistory: Equatable, Sendable {
    public private(set) var points: [MetricPoint] = []
    public let window: TimeInterval
    public let capacity: Int

    public init(window: TimeInterval = 120, capacity: Int = 240) {
        self.window = window
        self.capacity = capacity
    }

    public mutating func append(_ point: MetricPoint) {
        if let last = points.last, point.date <= last.date { return }
        points.append(point)
        let cutoff = point.date.addingTimeInterval(-window)
        if let firstKept = points.firstIndex(where: { $0.date >= cutoff }), firstKept > 0 {
            points.removeFirst(firstKept)
        }
        if points.count > capacity { points.removeFirst(points.count - capacity) }
    }

    public mutating func removeAll() { points.removeAll() }
}
