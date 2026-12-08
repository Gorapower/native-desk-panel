// Behavior reproduced from PhoneBox `android/app/src/main/assets/www/widgets/basic.js` (the `pomodoro` widget's
// alarm) and `widgets/time.js` (`timer`, `water-intake`): widgets marked `always` that ring on whatever page shows.
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
// Changes: one pass over a host's layout and its `HostLocalStore`, so a timer ends with its alarm while its page is
// not on screen, and one that ended while the app was closed rings when the panel next shows.
import Foundation

/// An alarm one of a host's timers raised.
public struct TimeAlert: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case timer
        case pomodoro(finished: Bool)
        case water
    }

    public var kind: Kind
    public var key: WidgetKey
    /// The toast's heading ("⏳ Tea", "🍅 Pomodoro", "💧 Water intake").
    public var title: String
    public var text: String
    public var sound: Bool
    /// 10…100.
    public var volume: Double
    /// Vibration, the stock panel's `buzz()` pattern: off, on, off, on… in milliseconds.
    public var vibration: [Int]
}

/// Runs a host's phone-local timers (Quick timer, Pomodoro, water reminders) once a second while its panel shows.
@MainActor
public enum TimeAlarms {
    /// The widgets of the layout with the given types, Smart Stack cards included, with their keys.
    public static func widgets(in layout: PanelLayout, hostID: HostID, types: Set<String>) -> [(key: WidgetKey, widget: PanelWidget)] {
        var found: [(WidgetKey, PanelWidget)] = []
        for page in layout.pages {
            for widget in page.widgets {
                let key = WidgetKey(hostID: hostID, pageID: page.id, widgetID: widget.id)
                if types.contains(widget.type) { found.append((key, widget)) }
                if widget.type == "stack" {
                    for card in SmartStack(options: widget.options).cards where types.contains(card.type) {
                        found.append((key.card(card.id), PanelWidget(id: "\(widget.id):\(card.id)", type: card.type, options: card.options)))
                    }
                }
            }
        }
        return found
    }

    /// Moves every timer of the layout on to `now`, saves what changed and returns the alarms to raise.
    public static func tick(layout: PanelLayout, store: HostLocalStore, at now: Date,
                            calendar: Calendar = .current) -> [TimeAlert] {
        var alerts: [TimeAlert] = []
        let all = widgets(in: layout, hostID: store.hostID, types: ["timer", "pomodoro", "water-intake", "focushistory"])
        let keepsHistory = all.contains { $0.widget.type == "focushistory" }
        for (key, widget) in all {
            let o = widget.options
            switch widget.type {
            case "timer":
                let storeKey = TimeStoreKey.timer(key)
                guard var st = store.value(QuickTimer.self, for: storeKey), st.tick(at: now) else { continue }
                store.set(st, for: storeKey)
                let sound = TimerSound(options: o)
                let label = o["label"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 } ?? L("Timer")
                alerts.append(TimeAlert(kind: .timer, key: key, title: "⏳ " + label, text: L("Time is up"), sound: sound.on,
                                        volume: sound.volume, vibration: [0, 300, 150, 300, 150, 600]))
            case "pomodoro":
                let storeKey = TimeStoreKey.pomodoro(key)
                guard let stored = store.value(Pomodoro.self, for: storeKey) else { continue }
                let plan = PomodoroPlan(options: o)
                var st = Pomodoro.load(stored, plan: plan, now: now, calendar: calendar)
                let end = st.tick(plan: plan, at: now, calendar: calendar)
                if st != stored { store.set(st, for: storeKey) }
                guard let end else { continue }
                if keepsHistory, let minutes = end.focusMinutes {
                    var history = store.value(FocusHistory.self, for: TimeStoreKey.focusHistory) ?? FocusHistory()
                    history.add(minutes: minutes, endedAt: end.endedAt, now: now, calendar: calendar)
                    store.set(history, for: TimeStoreKey.focusHistory)
                }
                let sound = TimerSound(options: o)
                alerts.append(TimeAlert(kind: .pomodoro(finished: end.finished), key: key, title: "🍅 Pomodoro",
                                        text: end.message, sound: sound.on, volume: sound.volume,
                                        vibration: end.finished ? [0, 200, 120, 200, 120, 200, 120, 600] : [0, 200, 120, 200, 120, 400]))
            case "water-intake":
                let storeKey = TimeStoreKey.water(key)
                let settings = WaterIntake.Settings(options: o)
                let stored = store.value(WaterIntake.self, for: storeKey)
                var st = WaterIntake.fresh(stored, settings: settings, now: now, calendar: calendar)
                let due = st.tick(settings: settings, now: now, calendar: calendar)
                if st != stored { store.set(st, for: storeKey) }
                if due {
                    alerts.append(TimeAlert(kind: .water, key: key, title: "💧 " + L("Water intake"), text: L("Time to drink water"),
                                            sound: settings.sound, volume: 60, vibration: [0, 180, 110, 180]))
                }
            default:
                break
            }
        }
        return alerts
    }

    /// Focus minutes of every Pomodoro of the layout still running or paused in a focus step.
    public static func liveFocusMinutes(layout: PanelLayout, store: HostLocalStore, at now: Date) -> Double {
        widgets(in: layout, hostID: store.hostID, types: ["pomodoro"]).reduce(0) { sum, item in
            sum + (store.value(Pomodoro.self, for: TimeStoreKey.pomodoro(item.key))?.liveFocusMinutes(at: now) ?? 0)
        }
    }
}
