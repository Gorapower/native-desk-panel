// Adapted from PhoneBox `android/app/src/main/assets/www/main.js` (`mediaPosMs`, `mediaFrom`).
// Copyright (c) 2026 Ersin KOÇ. Licensed under the MIT License; see THIRD-PARTY-NOTICES.md.

import Foundation

/// The song shown and its position, counted on the phone between the agent's samples.
///
/// The agent sends a sample about once a second, each read at a slightly different moment and up to a second old
/// (`ageMs`), so taking each one as is makes the time stutter. A playhead counts from the moment the sample was true
/// and only takes a new sample's position when it is clearly different: within 0.3 s it keeps counting, up to 1.5 s it
/// moves 30 % of the way, and anything bigger (a seek on the computer, a pause, another song) snaps. Just after the
/// phone moved the position the agent still reports the old one for a moment, so the chosen position is held for
/// 2.5 s or until a sample agrees with it.
///
/// Times are seconds on a monotonic clock the caller supplies (`ProcessInfo.systemUptime` in the app).
public struct MediaPlayhead: Equatable, Sendable {
    public private(set) var media: MediaSnapshot
    /// The position, ms, at `at`.
    public private(set) var baseMs: Double
    public private(set) var at: TimeInterval
    /// Until when a position the phone chose is kept over the agent's samples.
    public private(set) var holdUntil: TimeInterval?

    public static let ageCapMs: Int64 = 5000
    public static let keepWithinMs = 300.0
    public static let easeWithinMs = 1500.0
    public static let easeShare = 0.3
    public static let seekHold: TimeInterval = 2.5

    /// A playhead for a sample that arrived at `now`.
    public init(_ media: MediaSnapshot, arrivedAt now: TimeInterval) {
        self.media = media
        baseMs = Double(media.posMs)
        at = now - Double(min(max(media.ageMs, 0), Self.ageCapMs)) / 1000
        holdUntil = nil
    }

    /// The position at `now`, ms, kept within the song.
    public func positionMs(at now: TimeInterval) -> Double {
        let elapsed = media.playing ? max(0, now - at) * 1000 * media.rate : 0
        let pos = max(0, baseMs + elapsed)
        return media.hasLength ? min(Double(media.durMs), pos) : pos
    }

    /// The share of the song played at `now` (0…1); 0 without a length.
    public func progress(at now: TimeInterval) -> Double {
        media.hasLength ? positionMs(at: now) / Double(media.durMs) : 0
    }

    /// The next playhead after a new reading (`nil`: nothing plays).
    public static func next(after previous: MediaPlayhead?, reading: MediaSnapshot?, at now: TimeInterval) -> MediaPlayhead? {
        guard let reading else { return nil }
        var next = MediaPlayhead(reading, arrivedAt: now)
        guard let previous else { return next }
        let sameSong = previous.media.title == reading.title && previous.media.app == reading.app
        if let hold = previous.holdUntil, hold > now, sameSong {
            let target = previous.positionMs(at: now)
            if abs(next.positionMs(at: now) - target) >= easeWithinMs {
                next.holdUntil = hold
                if previous.media.rate == reading.rate {
                    next.baseMs = previous.baseMs
                    next.at = previous.at
                } else {
                    next.baseMs = target
                    next.at = now
                }
                return next
            }
        }
        guard previous.media.playing, reading.playing, sameSong, previous.media.durMs == reading.durMs,
              previous.media.rate == reading.rate else { return next }
        let shown = previous.positionMs(at: now)
        let off = next.positionMs(at: now) - shown
        if abs(off) < keepWithinMs {
            next.baseMs = previous.baseMs
            next.at = previous.at
        } else if abs(off) < easeWithinMs {
            next.baseMs = shown + off * easeShare
            next.at = now
        }
        return next
    }

    /// The phone moved the position: show it at once and keep it until the agent catches up.
    public mutating func seek(toMs ms: Int64, at now: TimeInterval) {
        baseMs = Double(max(0, media.hasLength ? min(ms, media.durMs) : ms))
        at = now
        holdUntil = now + Self.seekHold
    }

    /// Play or pause was pressed: shown at once, before the agent answers.
    public mutating func togglePlaying(at now: TimeInterval) {
        baseMs = positionMs(at: now)
        at = now
        media.playing.toggle()
    }
}

/// Times as the panel writes them: `m:ss`, or `h:mm:ss` from an hour.
public enum MediaTime {
    public static func text(ms: Double) -> String {
        let total = Int(max(0, ms) / 1000)
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// The position for a point on the bar (0…1), whole milliseconds (the agent refuses a fraction).
    public static func seekTarget(fraction: Double, durationMs: Int64) -> Int64 {
        guard durationMs > 0, fraction.isFinite else { return 0 }
        return Int64((min(1, max(0, fraction)) * Double(durationMs)).rounded())
    }
}
