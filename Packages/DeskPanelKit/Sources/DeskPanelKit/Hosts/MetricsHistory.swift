import Foundation

/// One point of the charts.
public struct MetricPoint: Equatable, Sendable, Identifiable {
    public var date: Date
    public var cpu: Double?
    public var gpu: Double?
    public var memory: Double?
    public var netDownBps: Double?
    public var netUpBps: Double?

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
            gpu: snapshot.allGPUs.compactMap(\.util).max(),
            memory: snapshot.memoryFraction.map { $0 * 100 },
            netDownBps: snapshot.netDownBps,
            netUpBps: snapshot.netUpBps
        )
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
