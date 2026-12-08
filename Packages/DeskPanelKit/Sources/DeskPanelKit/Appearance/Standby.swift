// Behavior reproduced from PhoneBox `android/app/src/main/java/net/oxog/phonebox/deskpanel/MainActivity.kt`
// (power standby: standbyReconcile, standbyApplyKeepAwake, markHostAnswer).
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
import Foundation

/// Keep-awake with power standby for one host's panel (DS-1, DS-2). While the panel is in front it holds the screen
/// on (`isIdleTimerDisabled`); with `display.standby` set it lets go once the computer is gone for the grace period,
/// so iOS Auto-Lock sleeps the screen, and holds it again as soon as the computer is back.
///
/// "Gone" is, for `data`, no answer from the agent for `silence` (12 s); for `power`, the phone not charging. The
/// absence must then last `grace` seconds, counted from the first look that saw it, so a reboot or a network hiccup
/// does not let the screen sleep. Pure: the panel feeds it the last answer, the charge state and the time.
public struct StandbyMonitor: Equatable, Sendable {
    /// This long without any answer means the agent is not reachable (the Android app's `standbySilenceMs`).
    public static let silence: TimeInterval = 12

    public private(set) var mode: StandbyMode = .off
    public private(set) var grace: TimeInterval = 30
    /// What the hold follows: the computer is believed to be there.
    public private(set) var hostAlive = true
    /// The first look that saw the computer gone; nil while it is there.
    public private(set) var lostSince: Date?

    public init() {}

    /// Applies `display.standby` and `standbyGraceSec`. A change starts over from "the computer is there", like the
    /// Android app, so a new setting never blanks the screen at once.
    public mutating func configure(_ settings: DisplaySettings) {
        let g = TimeInterval(min(600, max(3, settings.standbyGraceSec)))
        guard settings.standby != mode || g != grace else { return }
        mode = settings.standby
        grace = g
        hostAlive = true
        lostSince = nil
    }

    /// Whether the screen should be held on now.
    public var keepAwake: Bool { mode == .off || hostAlive }

    /// One look. `lastAnswer` is the agent's last answer over any route (nil before the first), `charging` whether
    /// the phone is on external power (unknown counts as charging, so a device that cannot tell never sleeps).
    /// Returns whether `keepAwake` changed.
    @discardableResult
    public mutating func update(lastAnswer: Date?, startedAt: Date, charging: Bool, at now: Date) -> Bool {
        let before = keepAwake
        let absent: Bool
        switch mode {
        case .off: absent = false
        case .power: absent = !charging
        case .data: absent = now.timeIntervalSince(lastAnswer ?? startedAt) >= Self.silence
        }
        if !absent {
            lostSince = nil
            hostAlive = true
        } else if let since = lostSince {
            if hostAlive, now.timeIntervalSince(since) >= grace { hostAlive = false }
        } else {
            lostSince = now
        }
        return keepAwake != before
    }
}
