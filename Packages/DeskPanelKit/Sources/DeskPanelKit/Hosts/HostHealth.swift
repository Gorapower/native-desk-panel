import Foundation

/// What the UI shows for one host.
public enum HostPhase: String, Equatable, Sendable {
    /// No answer yet since the connection started.
    case connecting
    /// Fresh samples are arriving.
    case online
    /// The agent answered before, but the newest sample is older than `staleAfter` (slow network, a sampler that
    /// stopped, or a request that is still waiting).
    case stale
    /// Several requests in a row failed, or nothing answered for `offlineAfter`.
    case offline
    /// The agent refused this host's token (403/401): it was re-keyed or Wi-Fi was turned off. Needs pairing again.
    case unauthorized
}

/// The facts one host's connection has collected; `phase(at:)` turns them into a phase. Pure, so it is unit-tested
/// on its own and re-evaluated by the UI every second without any request.
public struct HostHealth: Equatable, Sendable {
    /// When the agent last answered 200 with a decodable state.
    public var lastSuccessAt: Date?
    /// When the sample identity (run id + seq) last changed, or the first sample arrived.
    public var lastFreshSampleAt: Date?
    public var consecutiveFailures: Int
    public var unauthorized: Bool
    /// When the current connection attempt started (for `offlineAfter` before any success).
    public var startedAt: Date

    public init(startedAt: Date, lastSuccessAt: Date? = nil, lastFreshSampleAt: Date? = nil,
                consecutiveFailures: Int = 0, unauthorized: Bool = false) {
        self.startedAt = startedAt
        self.lastSuccessAt = lastSuccessAt
        self.lastFreshSampleAt = lastFreshSampleAt
        self.consecutiveFailures = consecutiveFailures
        self.unauthorized = unauthorized
    }

    public func phase(at now: Date, thresholds: HealthThresholds = .standard) -> HostPhase {
        if unauthorized { return .unauthorized }
        let lastAnswer = lastSuccessAt ?? startedAt
        let silentFor = now.timeIntervalSince(lastAnswer)
        if consecutiveFailures >= thresholds.offlineAfterFailures || silentFor > thresholds.offlineAfter {
            return .offline
        }
        guard lastSuccessAt != nil else { return .connecting }
        guard let fresh = lastFreshSampleAt, now.timeIntervalSince(fresh) <= thresholds.staleAfter else { return .stale }
        return consecutiveFailures > 0 ? .stale : .online
    }
}
