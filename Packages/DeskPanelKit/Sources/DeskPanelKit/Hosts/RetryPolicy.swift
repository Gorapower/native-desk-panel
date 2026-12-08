import Foundation

/// When a host is asked again. Each host has its own schedule: a failing computer backs off without slowing the
/// others down.
public struct RetryPolicy: Equatable, Sendable {
    /// Between successful polls.
    public var pollInterval: TimeInterval
    /// After the first failure; doubles with each further failure.
    public var initialBackoff: TimeInterval
    public var maxBackoff: TimeInterval

    public init(pollInterval: TimeInterval = 2, initialBackoff: TimeInterval = 1, maxBackoff: TimeInterval = 30) {
        self.pollInterval = pollInterval
        self.initialBackoff = initialBackoff
        self.maxBackoff = maxBackoff
    }

    public static let standard = RetryPolicy()

    /// Delay before the next request, given how many requests in a row have failed (0 = the last one worked).
    public func delay(afterConsecutiveFailures failures: Int) -> TimeInterval {
        guard failures > 0 else { return pollInterval }
        let exponent = Double(min(failures - 1, 16))
        return min(initialBackoff * pow(2, exponent), maxBackoff)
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
