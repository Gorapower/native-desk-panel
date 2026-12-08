// Behavior reproduced from PhoneBox `android/app/src/main/assets/www/widgets/basic.js` (parsePomodoro, the
// `pomodoro` and `focushistory` widgets, focus history) and `widgets/time.js` (`timer`, `stopwatch`, `counter`,
// `water-intake`).
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
// Changes: each timer is a Codable value with an explicit clock, kept in the host's `HostLocalStore` under its
// widget's key, so it survives an app relaunch and two computers never share one. Widgets with the same Pomodoro
// sequence keep their own timers (the stock panel shares one per sequence).
import Foundation

/// The local day a moment falls on, `yyyy-MM-dd` (a timer's "today").
public enum LocalDay {
    public static func key(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}

/// Where each phone-local timer of one widget is kept in its host's `HostLocalStore`.
public enum TimeStoreKey {
    public static func timer(_ key: WidgetKey) -> String { "timer:" + key.agentReference }
    public static func pomodoro(_ key: WidgetKey) -> String { "pomodoro:" + key.agentReference }
    public static func stopwatch(_ key: WidgetKey) -> String { "stopwatch:" + key.agentReference }
    public static func counter(_ key: WidgetKey) -> String { "counter:" + key.agentReference }
    public static func water(_ key: WidgetKey) -> String { "water:" + key.agentReference }
    public static func checklist(_ key: WidgetKey) -> String { "checklist:" + key.agentReference }
    /// Finished focus minutes per day, one record per host (the Focus history widget reads it).
    public static let focusHistory = "focus-history"
}

/// Options shared by the timers that make a sound (`sound`, `soundVolume`).
public struct TimerSound: Equatable, Sendable {
    public var on: Bool
    /// 10…100, % of the phone's volume.
    public var volume: Double

    public init(options: JSONValue, defaultVolume: Double = 60) {
        on = options["sound"]?.boolValue == true
        volume = min(100, max(10, options["soundVolume"]?.lenientDouble ?? defaultVolume))
    }
}

// MARK: - Quick timer

/// A Quick timer: a preset starts it, ▶/⏸ pauses, ✕ clears. Ends with an alarm on whatever page is shown.
public struct QuickTimer: Codable, Equatable, Sendable {
    public var endsAt: Date?
    /// Time left while paused.
    public var left: TimeInterval
    /// The preset's length; 0 = no timer set (the presets show).
    public var total: TimeInterval

    public init(endsAt: Date? = nil, left: TimeInterval = 0, total: TimeInterval = 0) {
        self.endsAt = endsAt
        self.left = left
        self.total = total
    }

    /// `presets`: minutes, one per line (default 1, 3, 5, 10, 15, 25); at most eight.
    public static func presets(_ options: JSONValue) -> [Double] {
        let lines = OptionLines.read(options["presets"], default: ["1", "3", "5", "10", "15", "25"])
        return Array(lines.compactMap { Double($0) }.filter { $0 > 0 && ($0 * 60).isFinite }.prefix(8))
    }

    public var isSet: Bool { total > 0 }
    public var isRunning: Bool { endsAt != nil }

    public func remaining(at now: Date) -> TimeInterval {
        endsAt.map { max(0, $0.timeIntervalSince(now)) } ?? left
    }

    public mutating func start(minutes: Double, at now: Date) {
        let length = minutes * 60
        self = QuickTimer(endsAt: now.addingTimeInterval(length), left: length, total: length)
    }

    public mutating func toggle(at now: Date) {
        if endsAt != nil {
            let rest = remaining(at: now)
            guard rest > 0 else { return } // it has ended: the alarm takes it
            left = rest
            endsAt = nil
        } else if isSet {
            endsAt = now.addingTimeInterval(left)
        }
    }

    public mutating func clear() { self = QuickTimer() }

    /// True once, when the running timer reaches zero (it is then cleared).
    public mutating func tick(at now: Date) -> Bool {
        guard endsAt != nil, remaining(at: now) <= 0 else { return false }
        clear()
        return true
    }
}

// MARK: - Stopwatch

public struct Stopwatch: Codable, Equatable, Sendable {
    public var start: Date?
    /// Time run before the last start.
    public var accumulated: TimeInterval
    public var laps: [TimeInterval]

    public init(start: Date? = nil, accumulated: TimeInterval = 0, laps: [TimeInterval] = []) {
        self.start = start
        self.accumulated = accumulated
        self.laps = laps
    }

    public var isRunning: Bool { start != nil }

    public func elapsed(at now: Date) -> TimeInterval {
        accumulated + (start.map { max(0, now.timeIntervalSince($0)) } ?? 0)
    }

    public mutating func toggle(at now: Date) {
        if start != nil {
            accumulated = elapsed(at: now)
            start = nil
        } else {
            start = now
        }
    }

    /// While running: a lap; stopped: back to zero.
    public mutating func lapOrReset(at now: Date) {
        if start != nil { laps.append(elapsed(at: now)) } else { self = Stopwatch() }
    }

    /// `1:02.37`, `1:02:03.37`; tenths instead of hundredths on e-ink.
    public static func format(_ t: TimeInterval, tenths: Bool = false) -> String {
        let ms = Int64(max(0, t) * 1000)
        let s = ms / 1000, h = s / 3600
        let head = h > 0 ? "\(h):\(ClockFace.pad(Int((s % 3600) / 60)))" : "\(s / 60)"
        let fraction = tenths ? "\((ms % 1000) / 100)" : ClockFace.pad(Int((ms % 1000) / 10))
        return "\(head):\(ClockFace.pad(Int(s % 60))).\(fraction)"
    }
}

/// `25:00`, `1:05:09`: a timer's time left (rounded up to the second, as the stock dial shows it).
public func formatTimer(_ t: TimeInterval) -> String {
    let s = Int64((max(0, t) + 0.999).rounded(.down))
    let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
    return h > 0 ? "\(h):\(ClockFace.pad(Int(m))):\(ClockFace.pad(Int(sec)))" : "\(ClockFace.pad(Int(m))):\(ClockFace.pad(Int(sec)))"
}

// MARK: - Counter

public struct DailyCounter: Codable, Equatable, Sendable {
    public var n: Double
    public var day: String

    public init(n: Double = 0, day: String) {
        self.n = n
        self.day = day
    }

    /// `step` (default 1) and `daily` (start from zero every day, default on).
    public static func step(_ options: JSONValue) -> Double {
        let s = options["step"]?.lenientDouble ?? 1
        return s == 0 ? 1 : s
    }

    public static func daily(_ options: JSONValue) -> Bool { options["daily"]?.boolValue != false }

    /// The value to show today: a daily counter starts again at zero on a new day.
    public func current(today: String, daily: Bool) -> DailyCounter {
        daily && day != today ? DailyCounter(day: today) : self
    }

    public mutating func add(_ delta: Double, today: String, daily: Bool) {
        self = current(today: today, daily: daily)
        n += delta
        day = today
    }

    public static func format(_ n: Double) -> String {
        n.rounded() == n && abs(n) < 1e15 ? String(Int64(n)) : String(n)
    }
}

// MARK: - Water intake

public struct WaterIntake: Codable, Equatable, Sendable {
    public var day: String
    /// Millilitres logged today.
    public var total: Int
    /// The reminder interval this state was made with (a new one starts the reminders again).
    public var interval: TimeInterval
    /// The next reminder, nil without reminders.
    public var due: Date?

    public struct Settings: Equatable, Sendable {
        /// 1…20 000 ml (default 2000).
        public var goal: Int
        /// 0 (off) … 720 minutes, in seconds.
        public var interval: TimeInterval
        public var sound: Bool

        public init(options: JSONValue) {
            goal = min(20000, max(1, Self.parseInt(options["goalMl"]) ?? 2000))
            interval = TimeInterval(min(720, max(0, Self.parseInt(options["reminderMinutes"]) ?? 0))) * 60
            sound = options["sound"]?.boolValue == true
        }

        /// `Number.parseInt(v, 10) || d`: a leading whole number, 0 counts as missing.
        static func parseInt(_ value: JSONValue?) -> Int? {
            let text: String
            switch value {
            case let .number(n)?: text = String(n)
            case let .string(s)?: text = s.trimmingCharacters(in: .whitespaces)
            default: return nil
            }
            var digits = ""
            for (i, c) in text.enumerated() {
                if c.isASCII, c.isNumber { digits.append(c) } else if i == 0, c == "-" || c == "+" { digits.append(c) } else { break }
            }
            guard let n = Int(digits), n != 0 else { return nil }
            return n
        }
    }

    public init(day: String, total: Int = 0, interval: TimeInterval = 0, due: Date? = nil) {
        self.day = day
        self.total = total
        self.interval = interval
        self.due = due
    }

    /// The state for today: a new day starts at zero, a new interval starts the reminders again.
    public static func fresh(_ state: WaterIntake?, settings: Settings, now: Date, calendar: Calendar = .current) -> WaterIntake {
        let today = LocalDay.key(now, calendar: calendar)
        if let state, state.day == today, state.interval == settings.interval { return state }
        return WaterIntake(day: today, total: state?.day == today ? state!.total : 0, interval: settings.interval,
                           due: settings.interval > 0 ? now.addingTimeInterval(settings.interval) : nil)
    }

    public mutating func add(_ ml: Int, settings: Settings, now: Date, calendar: Calendar = .current) {
        self = Self.fresh(self, settings: settings, now: now, calendar: calendar)
        total += ml
        due = settings.interval > 0 ? now.addingTimeInterval(settings.interval) : nil
    }

    /// True when a reminder is due now (the next one is then set).
    public mutating func tick(settings: Settings, now: Date, calendar: Calendar = .current) -> Bool {
        self = Self.fresh(self, settings: settings, now: now, calendar: calendar)
        guard settings.interval > 0, total < settings.goal, let due, now >= due else { return false }
        self.due = now.addingTimeInterval(settings.interval)
        return true
    }
}

// MARK: - Pomodoro

/// One step of a Pomodoro sequence.
public struct PomodoroStep: Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case focus, `break`, long }
    public var kind: Kind
    public var length: TimeInterval
}

/// The steps a Pomodoro widget runs: its own `sequence`, or focus and break with a long break after every
/// `longEvery` focus sessions.
public struct PomodoroPlan: Equatable, Sendable {
    public var steps: [PomodoroStep]
    /// `rounds`: how often the sequence runs before the timer stops (0 = keep going).
    public var rounds: Int
    /// `tapToStart`: a finished step waits for ▶.
    public var tapToStart: Bool
    /// The part of `sequence` that was not understood (the default plan runs then).
    public var bad: String?

    public init(options o: JSONValue) {
        func minutes(_ key: String, _ fallback: Double, _ maximum: Double) -> TimeInterval {
            let v = o[key]?.lenientDouble ?? 0
            return min(maximum, max(1, v == 0 ? fallback : v)) * 60
        }
        let focus = PomodoroStep(kind: .focus, length: minutes("focus", 25, 180))
        let brk = PomodoroStep(kind: .break, length: minutes("break", 5, 60))
        let long = PomodoroStep(kind: .long, length: minutes("longBreak", 15, 120))
        let every = min(12, max(0, Int((o["longEvery"]?.lenientDouble ?? 0).rounded(.down))))
        rounds = min(99, max(0, Int((o["rounds"]?.lenientDouble ?? 0).rounded(.down))))
        tapToStart = o["tapToStart"]?.boolValue == true
        let custom = Self.parse(o["sequence"]?.stringValue ?? "")
        bad = custom.bad
        if let parsed = custom.steps {
            steps = parsed
        } else if every == 0 {
            steps = [focus, brk]
        } else {
            steps = (0..<every).flatMap { [focus, $0 == every - 1 ? long : brk] }
        }
    }

    /// "25 focus, 5 break, 25 focus, 15 long" ("focus 25", "25 min long break" and "f / b / l" work too).
    public static func parse(_ text: String) -> (steps: [PomodoroStep]?, bad: String?) {
        let kind = #"(focus|work|f|short\s*break|break|b|long\s*break|long|l)"#
        let unit = #"\s*(?:m|min|minutes?)?"#
        let pattern = "^(?:\(kind)\\s*(\\d{1,3})\(unit)|(\\d{1,3})\(unit)\\s*\(kind))$"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return (nil, nil) }
        var steps: [PomodoroStep] = []
        for raw in text.components(separatedBy: CharacterSet(charactersIn: ",;\n")) {
            let part = raw.trimmingCharacters(in: .whitespaces)
            if part.isEmpty { continue }
            let ns = part as NSString
            guard let m = regex.firstMatch(in: part, range: NSRange(location: 0, length: ns.length)) else { return (nil, part) }
            func g(_ i: Int) -> String? { m.range(at: i).location == NSNotFound ? nil : ns.substring(with: m.range(at: i)) }
            let number = Int(g(2) ?? g(3) ?? "") ?? 0
            guard number >= 1, number <= 600 else { return (nil, part) }
            let word = (g(1) ?? g(4) ?? "").lowercased()
            let k: PomodoroStep.Kind = word.hasPrefix("l") ? .long : (word.hasPrefix("b") || word.hasPrefix("s")) ? .break : .focus
            steps.append(PomodoroStep(kind: k, length: TimeInterval(number) * 60))
            if steps.count > 48 { return (nil, L("more than 48 steps")) }
        }
        return (steps.isEmpty ? nil : steps, nil)
    }

    /// Changes when the sequence changes in the settings (the timer then starts it from the beginning).
    public var signature: String {
        steps.map { "\($0.kind.rawValue.prefix(1))\(Int($0.length / 60))" }.joined(separator: " ") + "/\(rounds)"
            + (tapToStart ? "/tap" : "")
    }

    public var focusCount: Int { steps.filter { $0.kind == .focus }.count }
}

/// What happened when a step ended on its own.
public struct PomodoroEnd: Equatable, Sendable {
    public var was: PomodoroStep.Kind
    public var next: PomodoroStep.Kind
    /// The last round of the sequence is over: the timer stopped.
    public var finished: Bool
    /// A focus step ended: its minutes, and when (for the focus history).
    public var focusMinutes: Double?
    public var endedAt: Date

    /// The toast's text.
    public var message: String {
        if finished { return L("Sequence finished, well done") }
        switch next {
        case .long: return L("Time for a long break")
        case .break: return L("Time for a break")
        case .focus: return was == .focus ? L("Next focus session") : L("Back to focus")
        }
    }
}

public struct Pomodoro: Codable, Equatable, Sendable {
    public var step: Int
    public var round: Int
    public var endsAt: Date?
    public var left: TimeInterval
    /// Focus sessions finished today.
    public var count: Int
    public var day: String
    /// The plan this state belongs to.
    public var signature: String
    /// The step's kind and length, for the focus history's live minutes.
    public var phase: PomodoroStep.Kind
    public var stepLength: TimeInterval

    /// The stored state for this plan: a new one, or the stored one started over when the sequence changed.
    public static func load(_ stored: Pomodoro?, plan: PomodoroPlan, now: Date, calendar: Calendar = .current) -> Pomodoro {
        let today = LocalDay.key(now, calendar: calendar)
        var st = stored ?? Pomodoro(step: 0, round: 0, endsAt: nil, left: plan.steps[0].length, count: 0, day: today,
                                    signature: plan.signature, phase: plan.steps[0].kind, stepLength: plan.steps[0].length)
        if st.signature != plan.signature {
            st.step = 0
            st.round = 0
            st.endsAt = nil
            st.left = plan.steps[0].length
            st.signature = plan.signature
        }
        if !plan.steps.indices.contains(st.step) { st.step = 0 }
        if st.day != today {
            st.count = 0
            st.day = today
        }
        st.phase = plan.steps[st.step].kind
        st.stepLength = plan.steps[st.step].length
        return st
    }

    public var isRunning: Bool { endsAt != nil }

    public func remaining(at now: Date) -> TimeInterval {
        endsAt.map { max(0, $0.timeIntervalSince(now)) } ?? left
    }

    /// "Focus 2/4", "Break", "Long break".
    public func label(plan: PomodoroPlan) -> String {
        let s = plan.steps[step]
        switch s.kind {
        case .long: return L("Long break")
        case .break: return L("Break")
        case .focus:
            let n = plan.steps.prefix(step + 1).filter { $0.kind == .focus }.count
            return plan.focusCount > 1 ? L("Focus \(n)/\(plan.focusCount)") : L("Focus")
        }
    }

    /// ▶ / ⏸.
    public mutating func toggle(plan: PomodoroPlan, at now: Date) {
        if let endsAt {
            guard endsAt > now else { return } // ended: the alarm moves it on first
            left = endsAt.timeIntervalSince(now)
            self.endsAt = nil
        } else {
            endsAt = now.addingTimeInterval(left)
        }
    }

    /// ↺: restarts this step; on a step that has not started, goes back to the start of the sequence.
    public mutating func restart(plan: PomodoroPlan) {
        if endsAt == nil, left == plan.steps[step].length {
            step = 0
            round = 0
        }
        endsAt = nil
        left = plan.steps[step].length
        sync(plan)
    }

    /// ⏭: the next step, stopped.
    public mutating func skip(plan: PomodoroPlan, at now: Date) {
        _ = advance(plan: plan, manual: true, at: now)
    }

    /// Moves to the next step; returns true when the last round is over.
    mutating func advance(plan: PomodoroPlan, manual: Bool, at now: Date) -> Bool {
        if plan.steps[step].kind == .focus, !manual { count += 1 }
        step += 1
        if step >= plan.steps.count {
            step = 0
            round += 1
        }
        left = plan.steps[step].length
        let finished = plan.rounds > 0 && round >= plan.rounds
        if finished { round = 0 }
        endsAt = manual || finished || plan.tapToStart ? nil : now.addingTimeInterval(left)
        sync(plan)
        return finished
    }

    /// When the running step has ended: moves on and says what happened (once).
    public mutating func tick(plan: PomodoroPlan, at now: Date, calendar: Calendar = .current) -> PomodoroEnd? {
        let today = LocalDay.key(now, calendar: calendar)
        if day != today {
            count = 0
            day = today
        }
        guard let endsAt, endsAt <= now else { return nil }
        let was = plan.steps[step]
        let finished = advance(plan: plan, manual: false, at: now)
        return PomodoroEnd(was: was.kind, next: plan.steps[step].kind, finished: finished,
                           focusMinutes: was.kind == .focus ? was.length / 60 : nil, endedAt: endsAt)
    }

    private mutating func sync(_ plan: PomodoroPlan) {
        phase = plan.steps[step].kind
        stepLength = plan.steps[step].length
    }

    /// Minutes of the focus step that is running or paused, not yet in the history.
    public func liveFocusMinutes(at now: Date) -> Double {
        guard phase == .focus, stepLength > 0 else { return 0 }
        return min(stepLength, max(0, stepLength - remaining(at: now))) / 60
    }
}

// MARK: - Focus history

/// Finished focus minutes per local day, the last seven days only (one record per host).
public struct FocusHistory: Codable, Equatable, Sendable {
    public var minutes: [String: Double]

    public init(minutes: [String: Double] = [:]) { self.minutes = minutes }

    /// The last seven days, oldest first, today last (at noon, so a daylight-saving change cannot skip a day).
    public static func week(endingOn now: Date, calendar: Calendar = .current) -> [Date] {
        let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: now) ?? now
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0 - 6, to: noon) }
    }

    /// Adds a finished focus step to the day it ended (dropping days older than a week).
    public mutating func add(minutes value: Double, endedAt: Date, now: Date, calendar: Calendar = .current) {
        let keep = Set(Self.week(endingOn: now, calendar: calendar).map { LocalDay.key($0, calendar: calendar) })
        minutes = minutes.filter { keep.contains($0.key) }
        let day = LocalDay.key(endedAt, calendar: calendar)
        guard keep.contains(day) else { return }
        minutes[day, default: 0] += value
    }

    /// Minutes for each of the last seven days, today including the focus that is still going.
    public func values(now: Date, live: Double = 0, calendar: Calendar = .current) -> [Int] {
        let days = Self.week(endingOn: now, calendar: calendar)
        return days.enumerated().map { i, d in
            Int(((minutes[LocalDay.key(d, calendar: calendar)] ?? 0) + (i == 6 ? live : 0)).rounded())
        }
    }
}
