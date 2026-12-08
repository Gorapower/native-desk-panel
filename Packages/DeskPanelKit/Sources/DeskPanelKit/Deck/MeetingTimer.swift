import Foundation

/// The Meeting timer widget's phone-local stopwatch. Kept in the host's `HostLocalStore`, so it survives relaunches
/// and is removed with the host. Widgets with the same `timerId` option share one timer; otherwise each widget has
/// its own.
public struct MeetingTimerState: Codable, Equatable, Sendable {
    /// Time counted before the current run, in seconds.
    public var elapsed: TimeInterval
    /// When the current run started (nil while paused).
    public var startedAt: Date?

    public init(elapsed: TimeInterval = 0, startedAt: Date? = nil) {
        self.elapsed = elapsed
        self.startedAt = startedAt
    }

    public var isRunning: Bool { startedAt != nil }

    public func elapsed(at now: Date) -> TimeInterval {
        elapsed + (startedAt.map { max(0, now.timeIntervalSince($0)) } ?? 0)
    }

    /// Start, or pause keeping the time counted.
    public func toggled(at now: Date) -> MeetingTimerState {
        if let startedAt {
            return MeetingTimerState(elapsed: elapsed + max(0, now.timeIntervalSince(startedAt)), startedAt: nil)
        }
        return MeetingTimerState(elapsed: elapsed, startedAt: now)
    }

    /// The storage key in the host's local store.
    public static func storageKey(widget: WidgetKey, options: JSONValue) -> String {
        if let id = options["timerId"]?.stringValue, !id.isEmpty { return "meeting-timer/" + id }
        return "meeting-timer/" + widget.agentReference
    }

    /// The limit after which the timer shows as over time (`options.minutes`, default 30).
    public static func limit(options: JSONValue) -> TimeInterval {
        let minutes = options["minutes"]?.doubleValue ?? 30
        return max(1, minutes) * 60
    }

    /// "12:04" or "1:02:03".
    public static func format(_ seconds: TimeInterval) -> String {
        let total = Int(max(0, seconds))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}
