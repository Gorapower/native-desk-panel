// Behavior reproduced from PhoneBox `android/app/src/main/assets/www/battery-reminder.js` and `www/main.js`
// (refreshBatteryReminder). Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
import Foundation

/// The battery reminder card (DS-22): with the agent's own charge guard off and its reminders on, a phone kept on the
/// computer's USB cable is told to unplug at the band's top and to plug in again at its bottom. Pure: the panel feeds
/// it the host's `config.charge`, how the host is reached, the battery and the time, every 10 seconds.
public struct BatteryReminder: Equatable, Sendable {
    public static let snooze: TimeInterval = 15 * 60
    public static let autoDismiss: TimeInterval = 3
    public static let refreshInterval: TimeInterval = 10
    /// The `HostLocalStore` key of the stored state.
    public static let storageKey = "phone.batteryReminder"

    public enum Kind: String, Codable, Sendable {
        case plug, unplug
    }

    /// How the panel reaches the host now.
    public enum Route: Sendable {
        case usb, wifi, none
    }

    /// What survives a relaunch (upstream keeps it in the panel's storage), per host.
    public struct Stored: Codable, Equatable, Sendable {
        /// The phone was plugged into this computer's USB cable (a session the reminders follow).
        public var usb = false
        /// …and has been unplugged since.
        public var unplugged = false
        public var muted = false
        public var kind: Kind?
        public var min: Int?
        public var max: Int?
        public var snoozeUntil: Date?
        public var dismissed = false

        public init() {}
    }

    public struct Card: Equatable, Sendable {
        public var kind: Kind
        public var level: Int
        public var autoDismiss: Bool

        public var message: String {
            (kind == .unplug ? L("Unplug the phone") : L("Plug the phone in")) + " · \(level)%"
        }
    }

    public private(set) var stored: Stored
    /// The card on screen, and since when.
    public private(set) var card: Card?
    private var shownAt: Date?

    public init(stored: Stored = Stored()) {
        self.stored = stored
    }

    /// Recomputes the card. `canPresent`: not on the night screen, not dimmed, no prompt over the panel.
    public mutating func update(_ charge: ChargeSettings, route: Route, battery: BatteryReading?, now: Date,
                                canPresent: Bool) {
        guard charge.reminders, !charge.enabled else {
            stored = Stored()
            hide()
            return
        }
        guard let battery else {
            hide()
            return
        }
        if battery.plugged {
            if route == .usb && (!stored.usb || stored.unplugged) {
                stored.usb = true
                stored.unplugged = false
                stored.muted = false
            }
            // Recharging outside USB after an unplug ends the session, even offline.
            if route != .usb && stored.usb && stored.unplugged {
                stored.usb = false
                stored.unplugged = false
            }
        } else if stored.usb && !stored.unplugged {
            stored.unplugged = true
        }
        // A route change can hide the card, but only the observed cable state drives the threshold event.
        let action: Kind? = stored.usb ? (battery.plugged ? .unplug : .plug) : nil
        let reached = action == .unplug ? battery.level >= charge.max : battery.level <= charge.min
        let limitsChanged = stored.min != charge.min || stored.max != charge.max
        let snoozeEnded = stored.snoozeUntil.map { now >= $0 } ?? false
        // Keep the prompt stable if the reading fluctuates while the cable is in the same state.
        let sameEvent = action != nil && stored.kind == action && !limitsChanged && !snoozeEnded
        let kind = reached || sameEvent ? action : nil
        if kind != stored.kind || limitsChanged {
            stored.kind = kind
            stored.min = charge.min
            stored.max = charge.max
            stored.snoozeUntil = nil
            stored.dismissed = false
            hide()
        } else if snoozeEnded {
            stored.snoozeUntil = nil
        }
        guard let kind, !stored.muted, !stored.dismissed, now >= (stored.snoozeUntil ?? .distantPast),
              !(battery.plugged && route != .usb), canPresent else {
            hide()
            return
        }
        if card == nil { shownAt = now }
        card = Card(kind: kind, level: battery.level, autoDismiss: charge.reminderAutoDismiss)
        if charge.reminderAutoDismiss, let shownAt, now.timeIntervalSince(shownAt) >= Self.autoDismiss {
            stored.dismissed = true
            hide()
        }
    }

    /// When a shown card with auto-dismiss goes away by itself (the panel checks then).
    public var autoDismissAt: Date? {
        guard let card, card.autoDismiss, let shownAt else { return nil }
        return shownAt.addingTimeInterval(Self.autoDismiss)
    }

    /// Auto-dismiss: the card was seen for 3 seconds.
    public mutating func expire(at now: Date) {
        guard let at = autoDismissAt, now >= at else { return }
        stored.dismissed = true
        hide()
    }

    public mutating func snooze(at now: Date) {
        stored.snoozeUntil = now.addingTimeInterval(Self.snooze)
        hide()
    }

    public mutating func mute() {
        stored.muted = true
        hide()
    }

    private mutating func hide() {
        card = nil
        shownAt = nil
    }
}
