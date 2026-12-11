import Foundation

/// When a host is asked again. Each host has its own schedule: a failing computer backs off without slowing the
/// others down. The defaults follow the stock panel (`www/main.js`): poll every second while the stream is down,
/// 2/4/8/10 s after failures.
public struct RetryPolicy: Equatable, Sendable {
    /// Between successful polls, and how often a live stream is checked.
    public var pollInterval: TimeInterval
    /// After the first failure; doubles with each further failure.
    public var initialBackoff: TimeInterval
    public var maxBackoff: TimeInterval
    /// Whether to use `GET /api/stream` at all (polling only when false).
    public var streamEnabled: Bool
    /// The stream counts as live while its last `state` frame is younger than this; otherwise polling takes over.
    public var streamLiveWindow: TimeInterval
    /// Before reconnecting a stream that delivered.
    public var streamReopenDelay: TimeInterval
    /// After a failed stream attempt; doubles per failure in a row up to `streamMaxBackoff`.
    public var streamInitialBackoff: TimeInterval
    public var streamMaxBackoff: TimeInterval
    /// While the USB cable is up but the stream runs over Wi-Fi (its cable attempt failed), how long before the
    /// stream tries the cable again; doubles per failed cable attempt in a row up to `cableMaxRetryInterval`.
    public var cableRetryInterval: TimeInterval
    public static let cableMaxRetryInterval: TimeInterval = 300
    /// How often each resource is loaded while the host answers (besides version changes and events).
    public var refreshIntervals: [HostResource: TimeInterval]
    /// How often the work feed is loaded while a live stream carries it. The agent sends a `work` frame only when the
    /// feed changed, so one frame lost on the way (too long for the parser, undecodable) would otherwise keep the old
    /// sessions on screen for as long as the stream lives.
    public var streamingWorkInterval: TimeInterval
    /// How each host's phone bridge stream reconnects.
    public var bridge: BridgeTiming

    public init(pollInterval: TimeInterval = 1, initialBackoff: TimeInterval = 2, maxBackoff: TimeInterval = 10,
                streamEnabled: Bool = true, streamLiveWindow: TimeInterval = 3, streamReopenDelay: TimeInterval = 0.3,
                streamInitialBackoff: TimeInterval = 2, streamMaxBackoff: TimeInterval = 30,
                cableRetryInterval: TimeInterval = 10,
                refreshIntervals: [HostResource: TimeInterval] = RetryPolicy.standardRefreshIntervals,
                bridge: BridgeTiming = .standard, streamingWorkInterval: TimeInterval = 30) {
        self.pollInterval = pollInterval
        self.initialBackoff = initialBackoff
        self.maxBackoff = maxBackoff
        self.streamEnabled = streamEnabled
        self.streamLiveWindow = streamLiveWindow
        self.streamReopenDelay = streamReopenDelay
        self.streamInitialBackoff = streamInitialBackoff
        self.streamMaxBackoff = streamMaxBackoff
        self.cableRetryInterval = cableRetryInterval
        self.refreshIntervals = refreshIntervals
        self.bridge = bridge
        self.streamingWorkInterval = streamingWorkInterval
    }

    public static let standard = RetryPolicy()

    /// Config every 60 s, approvals 5 s, quotas 30 s, work 3 s (with a live stream, which carries it, every
    /// `streamingWorkInterval`).
    /// Pushed values reload on `pushVersion` changes only.
    public static let standardRefreshIntervals: [HostResource: TimeInterval] = [
        .config: 60, .approvals: 5, .quotas: 30, .work: 3,
    ]

    /// Delay before the next poll, given how many polls in a row have failed (0 = the last one worked).
    public func delay(afterConsecutiveFailures failures: Int) -> TimeInterval {
        guard failures > 0 else { return pollInterval }
        let exponent = Double(min(failures - 1, 16))
        return min(initialBackoff * pow(2, exponent), maxBackoff)
    }

    /// How long a stream on Wi-Fi waits before trying the cable again, after `failures` failed cable attempts in a row.
    /// Each try briefly replaces the Wi-Fi stream, so a cable that keeps failing is tried less and less often.
    public func cableRetryDelay(afterFailures failures: Int) -> TimeInterval {
        let exponent = Double(min(max(failures - 1, 0), 16))
        return min(cableRetryInterval * pow(2, exponent), Self.cableMaxRetryInterval)
    }

    /// Delay before the next stream attempt (0 failures = the last stream delivered and then ended).
    public func streamDelay(afterConsecutiveFailures failures: Int) -> TimeInterval {
        guard failures > 0 else { return streamReopenDelay }
        let exponent = Double(min(failures - 1, 16))
        return min(streamInitialBackoff * pow(2, exponent), streamMaxBackoff)
    }
}

/// How old data may get before the UI calls it stale or the host offline.
public struct HealthThresholds: Equatable, Sendable {
    /// A sample older than this (no new sample from the agent) is stale. The agent samples once a second.
    public var staleAfter: TimeInterval
    /// No answer at all for this long means offline, even before `offlineAfterFailures` is reached.
    public var offlineAfter: TimeInterval
    /// This many failed requests in a row mean offline.
    public var offlineAfterFailures: Int

    public init(staleAfter: TimeInterval = 6, offlineAfter: TimeInterval = 20, offlineAfterFailures: Int = 3) {
        self.staleAfter = staleAfter
        self.offlineAfter = offlineAfter
        self.offlineAfterFailures = offlineAfterFailures
    }

    public static let standard = HealthThresholds()
}
