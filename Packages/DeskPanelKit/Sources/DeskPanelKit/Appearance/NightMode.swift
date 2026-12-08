// Behavior reproduced from PhoneBox `android/app/src/main/assets/www/main.js` (isNight, setNight, setAod, alarmWake,
// wakeFromNight, extendWake, reconcileUnreachableNight, setTorch, applyBrightness, handleNotify's wake).
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
import Foundation

/// The night screen of one host's panel (DS-4, DS-6, AR-2): a dim clock shown on the schedule, after the computer
/// has been unreachable for a while, while a rule with the `night` action is active, or on demand ("always on",
/// AOD). A tap wakes it for 30 s; a `notify` with `wake` lights it for 30 s and a prompt for 60 s. In AOD a tap only
/// shows the way out, so a hand on the desk cannot end it. Pure: the panel calls `update` every second.
public struct NightMode: Equatable, Sendable {
    /// How long a tap keeps the night screen away.
    public static let touchWake: TimeInterval = 30
    /// How long a notification with `wake` lights the screen.
    public static let notifyWake: TimeInterval = 30
    /// How long a prompt, timer or alarm lights the screen.
    public static let alertWake: TimeInterval = 60
    /// How long AOD's way out stays after a tap.
    public static let aodExitShown: TimeInterval = 5

    /// The night screen is on.
    public private(set) var isOn = false
    /// "Always on" was chosen on this panel.
    public private(set) var aod = false
    /// The night screen stays away until then.
    public private(set) var wakeUntil: Date = .distantPast
    /// The computer has been unreachable since then (only while `nightWhenUnreachable` is on).
    public private(set) var unreachableSince: Date?
    /// AOD's exit button shows until then.
    public private(set) var aodExitUntil: Date?

    public init(aod: Bool = false) {
        self.aod = aod
    }

    /// What a tap did.
    public enum TouchResult: Equatable, Sendable {
        /// Nothing on the night screen: the touch goes on to the panel.
        case passThrough
        /// The night screen went away; the touch does nothing else.
        case woke
        /// AOD: the way out is shown; the touch does nothing else.
        case showedAODExit
    }

    /// A tap or a touch on the panel.
    public mutating func touch(at now: Date) -> TouchResult {
        if isOn {
            if aod {
                aodExitUntil = now.addingTimeInterval(Self.aodExitShown)
                return .showedAODExit
            }
            extendWake(now)
            isOn = false
            return .woke
        }
        extendWake(now)
        return .passThrough
    }

    private mutating func extendWake(_ now: Date) {
        if aod, isOn { return }
        wakeUntil = max(wakeUntil, now.addingTimeInterval(Self.touchWake))
    }

    /// Turns AOD on (the night screen now, until turned off) or off (back to the pages, like a tap).
    public mutating func setAOD(_ on: Bool, at now: Date) {
        aod = on
        aodExitUntil = nil
        if on {
            wakeUntil = .distantPast
            isOn = true
        } else if isOn {
            extendWake(now)
            isOn = false
        }
    }

    /// A notification arrived; with `wake` it lights the night screen for 30 s.
    public mutating func notified(wake: Bool, at now: Date) {
        guard wake, isOn else { return }
        wakeUntil = now.addingTimeInterval(Self.notifyWake)
        isOn = false
    }

    /// A prompt, timer or alarm wants to be seen: the night screen goes for a minute (also in AOD), and a longer
    /// wake is never cut short.
    public mutating func alert(at now: Date) {
        guard isOn || aod else { return }
        wakeUntil = max(wakeUntil, now.addingTimeInterval(Self.alertWake))
        isOn = false
    }

    /// The inputs of one look.
    public struct Inputs: Equatable, Sendable {
        /// The schedule says night.
        public var scheduled: Bool
        /// The host is offline now.
        public var offline: Bool
        /// A rule with the `night` action is active.
        public var ruleNight: Bool
        /// A finger is on the panel.
        public var touching: Bool

        public init(scheduled: Bool = false, offline: Bool = false, ruleNight: Bool = false, touching: Bool = false) {
            self.scheduled = scheduled
            self.offline = offline
            self.ruleNight = ruleNight
            self.touching = touching
        }
    }

    /// One look, about once a second. Returns whether `isOn` changed.
    @discardableResult
    public mutating func update(_ inputs: Inputs, settings: DisplaySettings, at now: Date) -> Bool {
        if !settings.nightWhenUnreachable || !inputs.offline {
            unreachableSince = nil
        } else if unreachableSince == nil {
            unreachableSince = now
        }
        if let until = aodExitUntil, until <= now { aodExitUntil = nil }
        let delay = TimeInterval(min(30, max(1, settings.unreachableNightDelayMin)) * 60)
        let unreachable = unreachableSince.map { now.timeIntervalSince($0) >= delay } ?? false
        let on: Bool
        if aod {
            on = now > wakeUntil
        } else {
            on = (inputs.scheduled || unreachable || inputs.ruleNight) && now > wakeUntil && !inputs.touching
        }
        guard on != isOn else { return false }
        isOn = on
        if !on { aodExitUntil = nil }
        return true
    }

    /// Whether AOD's way out is on screen.
    public func aodExitShown(at now: Date) -> Bool {
        aod && isOn && (aodExitUntil.map { $0 > now } ?? false)
    }
}

/// The night flashlight (DS-7): the camera flash, or a white screen at full brightness. It always turns itself off:
/// after the chosen minutes, on a tap, when the night screen ends and when the panel leaves the screen.
public struct NightTorch: Equatable, Sendable {
    /// What is lit: `.flash` or `.screen`; nil when off.
    public private(set) var lit: TorchMode?
    public private(set) var until: Date?

    public init() {}

    /// Turns the flashlight on with the night screen showing. `flashAvailable` is false on a device without a torch
    /// (or one that could not be lit), which falls back to the white screen. Returns what to light.
    @discardableResult
    public mutating func turnOn(settings: NightSettings, nightOn: Bool, flashAvailable: Bool, at now: Date) -> TorchMode? {
        guard lit == nil, nightOn, settings.torch != .off else { return lit }
        lit = settings.torch == .flash && flashAvailable ? .flash : .screen
        until = now.addingTimeInterval(TimeInterval(settings.torchMinutes * 60))
        return lit
    }

    public mutating func turnOff() {
        lit = nil
        until = nil
    }

    /// Turns it off when its time is up or the night screen ended; returns whether it went off.
    @discardableResult
    public mutating func update(nightOn: Bool, at now: Date) -> Bool {
        guard lit != nil else { return false }
        if !nightOn || (until.map { now >= $0 } ?? false) {
            turnOff()
            return true
        }
        return false
    }
}

/// The screen brightness the panel asks for (DS-8): full for the white-screen flashlight, the night brightness for
/// the night screen, and nil for the system's own level otherwise (the panel then puts back what it found).
public enum PanelBrightness {
    public static func target(nightOn: Bool, torch: TorchMode?, night: NightSettings) -> Double? {
        if torch == .screen { return 1 }
        if nightOn { return min(1, max(0, night.brightness)) }
        return nil
    }
}
