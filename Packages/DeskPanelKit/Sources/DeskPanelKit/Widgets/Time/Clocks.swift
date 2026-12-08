// Behavior reproduced from PhoneBox `android/app/src/main/assets/www/main.js` (hour12, fmtClock),
// `widgets/basic.js` (clock, worldclock, calendar, weekNumber, isoWeek, countdown) and `widgets/time.js` (analog,
// weekStartDay, progress, timeInWords).
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
// Changes: value types with an explicit time, time zone and calendar, so every rule can be tested.
import Foundation

/// How a host wants clock times written (`display.hour12`, DS-13): `false` (the default, "14:05"), `true`
/// ("2:05 PM") or `"auto"` (the phone's own setting).
public enum HourCycle: Equatable, Sendable {
    case h24
    case h12
    case phone

    public init(config: JSONValue?) {
        switch config?["display"]?["hour12"] {
        case .bool(true)?: self = .h12
        case let .string(s)? where s == "true": self = .h12
        case let .string(s)? where s == "auto": self = .phone
        default: self = .h24
        }
    }

    /// Whether times are written with AM and PM, given the phone's own setting for `.phone`.
    public func uses12Hours(phone: Bool = HourCycle.phoneUses12Hours()) -> Bool {
        switch self {
        case .h24: return false
        case .h12: return true
        case .phone: return phone
        }
    }

    /// The phone's own 12/24 hour setting (`DateFormatter.dateFormat(fromTemplate: "j", …)`).
    public static func phoneUses12Hours(locale: Locale = .current) -> Bool {
        (DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: locale) ?? "").contains("a")
    }
}

/// `display.showSeconds` (default on) and the week's first day (`display.weekStart`).
public struct ClockSettings: Equatable, Sendable {
    public var hourCycle: HourCycle
    public var showSeconds: Bool
    public var weekStart: WeekStart

    public init(config: JSONValue?) {
        hourCycle = HourCycle(config: config)
        showSeconds = config?["display"]?["showSeconds"]?.boolValue != false
        weekStart = WeekStart(config?["display"]?["weekStart"]?.stringValue)
    }

    public init(hourCycle: HourCycle = .h24, showSeconds: Bool = true, weekStart: WeekStart = .monday) {
        self.hourCycle = hourCycle
        self.showSeconds = showSeconds
        self.weekStart = weekStart
    }
}

/// `display.weekStart`: `"sunday"`, `"auto"` (the phone's region) or anything else for Monday.
public enum WeekStart: Equatable, Sendable {
    case monday
    case sunday
    case auto

    public init(_ raw: String?) {
        switch raw {
        case "sunday": self = .sunday
        case "auto": self = .auto
        default: self = .monday
        }
    }

    /// 0 = Sunday … 6 = Saturday, as JavaScript's `Date.getDay()`.
    public func firstDay(locale: Locale = .current) -> Int {
        switch self {
        case .monday: return 1
        case .sunday: return 0
        case .auto:
            var calendar = Calendar(identifier: .gregorian)
            calendar.locale = locale
            return (calendar.firstWeekday - 1) % 7
        }
    }
}

/// A wall-clock time split into the parts the clock widgets draw.
public struct ClockFace: Equatable, Sendable {
    public var hour: String
    public var minute: String
    public var second: String
    /// "AM"/"PM" (or the locale's words) in 12-hour mode, else empty.
    public var period: String

    public init(_ date: Date, twelveHour: Bool, calendar: Calendar = .current, locale: Locale = Localization.locale) {
        let parts = calendar.dateComponents([.hour, .minute, .second], from: date)
        let h = parts.hour ?? 0
        hour = twelveHour ? String(h % 12 == 0 ? 12 : h % 12) : Self.pad(h)
        minute = Self.pad(parts.minute ?? 0)
        second = Self.pad(parts.second ?? 0)
        period = twelveHour ? Self.periodName(hour: h, locale: locale) : ""
    }

    /// `14:05` or `2:05 PM`.
    public static func short(hour: Int, minute: Int, twelveHour: Bool, locale: Locale = Localization.locale) -> String {
        guard twelveHour else { return "\(pad(hour)):\(pad(minute))" }
        return "\(hour % 12 == 0 ? 12 : hour % 12):\(pad(minute)) \(periodName(hour: hour, locale: locale))"
    }

    public static func short(_ date: Date, twelveHour: Bool, calendar: Calendar = .current, locale: Locale = Localization.locale) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return short(hour: parts.hour ?? 0, minute: parts.minute ?? 0, twelveHour: twelveHour, locale: locale)
    }

    static func periodName(hour: Int, locale: Locale) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        let symbols = (formatter.amSymbol ?? "AM", formatter.pmSymbol ?? "PM")
        return hour < 12 ? symbols.0 : symbols.1
    }

    static func pad(_ n: Int) -> String { n < 10 ? "0\(n)" : String(n) }
}

// MARK: - World clocks

/// One zone of a World clocks widget (`zones`: IANA names, one per line, `Name=Zone` to rename).
public struct WorldZone: Equatable, Sendable, Identifiable {
    public var name: String
    public var identifier: String
    /// Nil when the name is not a zone this phone knows ("unknown zone").
    public var zone: TimeZone?

    public var id: String { name + "=" + identifier }

    public static let defaults = ["Tallinn=Europe/Tallinn", "Istanbul=Europe/Istanbul", "London=Europe/London",
                                  "New York=America/New_York", "Tokyo=Asia/Tokyo"]

    public static func list(_ options: JSONValue) -> [WorldZone] {
        let raw = OptionLines.read(options["zones"], default: [])
        return (raw.isEmpty ? defaults : raw).map(parse)
    }

    static func parse(_ line: String) -> WorldZone {
        if let eq = line.firstIndex(of: "="), eq != line.startIndex {
            let name = line[..<eq].trimmingCharacters(in: .whitespaces)
            let id = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            return WorldZone(name: name, identifier: id, zone: TimeZone(identifier: id))
        }
        let id = line.trimmingCharacters(in: .whitespaces)
        let name = (id.split(separator: "/").last.map(String.init) ?? id).replacingOccurrences(of: "_", with: " ")
        return WorldZone(name: name, identifier: id, zone: TimeZone(identifier: id))
    }

    /// Hours and minutes there, and how the day and offset compare with here: "Today", "Tomorrow, +9h".
    public func reading(at now: Date, local: TimeZone = .current) -> (hour: Int, minute: Int, day: Int, offsetHours: Double)? {
        guard let zone else { return nil }
        var there = Calendar(identifier: .gregorian)
        there.timeZone = zone
        var here = Calendar(identifier: .gregorian)
        here.timeZone = local
        let p = there.dateComponents([.year, .month, .day, .hour, .minute], from: now)
        let l = here.dateComponents([.year, .month, .day, .hour, .minute], from: now)
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        func stamp(_ c: DateComponents, time: Bool) -> Double {
            var d = DateComponents(year: c.year, month: c.month, day: c.day)
            if time { d.hour = c.hour; d.minute = c.minute }
            return utc.date(from: d)?.timeIntervalSince1970 ?? 0
        }
        let diff = (stamp(p, time: true) - stamp(l, time: true)) / 3600
        let day = Int(((stamp(p, time: false) - stamp(l, time: false)) / 86400).rounded())
        return (p.hour ?? 0, p.minute ?? 0, day, diff)
    }

    /// "Today", "Tomorrow, +9h", "Yesterday, −5h".
    public static func dayText(day: Int, offsetHours: Double) -> String {
        let name = day > 0 ? L("Tomorrow") : day < 0 ? L("Yesterday") : L("Today")
        guard offsetHours != 0 else { return name }
        let magnitude = abs(offsetHours)
        let number = magnitude.rounded() == magnitude ? String(Int(magnitude)) : String(magnitude)
        return "\(name), \(offsetHours > 0 ? "+" : "−")\(number)h"
    }
}

/// A `lines` option: a list, or a text with one entry per line; each trimmed, empty ones dropped (`lines()` in the
/// stock panel's `widgets/helpers.js`).
public enum OptionLines {
    public static func read(_ value: JSONValue?, default fallback: [String]) -> [String] {
        let raw: [String]
        switch value {
        case let .array(items)?: raw = items.map(text)
        case let .string(s)?: raw = s.components(separatedBy: "\n")
        default: raw = fallback
        }
        return raw.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    /// `String(x)` in JavaScript for a JSON value.
    static func text(_ value: JSONValue) -> String {
        switch value {
        case let .string(s): return s
        case let .number(n): return n.rounded() == n && abs(n) < 1e15 ? String(Int64(n)) : String(n)
        case let .bool(b): return b ? "true" : "false"
        case .null: return "null"
        case .array, .object: return ""
        }
    }
}

// MARK: - Calendar

/// The month grid of the Calendar widget: weekday headers from the week's first day, the days of the month with the
/// tail of the previous month and the head of the next one, today, weekends and the week number.
public struct MonthGrid: Equatable, Sendable {
    public struct Day: Equatable, Sendable {
        public var number: Int
        public var inMonth: Bool
        public var isToday: Bool
        public var isWeekend: Bool
    }

    public var year: Int
    /// 1…12.
    public var month: Int
    /// 0 = Sunday … 6 = Saturday, in column order.
    public var weekdays: [Int]
    public var days: [Day]
    /// The week number of today (ISO when weeks start on Monday).
    public var weekNumber: Int

    /// The month `offset` months from today's.
    public init(today: Date, offset: Int = 0, firstDay: Int, calendar base: Calendar = .current) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = base.timeZone
        let t = calendar.dateComponents([.year, .month, .day], from: today)
        var first = DateComponents(year: t.year, month: (t.month ?? 1) + offset, day: 1)
        let firstDate = calendar.date(from: first) ?? today
        first = calendar.dateComponents([.year, .month, .weekday], from: firstDate)
        year = first.year ?? 0
        month = first.month ?? 1
        let firstWeekday = (first.weekday ?? 1) - 1
        let count = calendar.range(of: .day, in: .month, for: firstDate)?.count ?? 30
        let previous = calendar.date(byAdding: .month, value: -1, to: firstDate).flatMap {
            calendar.range(of: .day, in: .month, for: $0)?.count
        } ?? 30
        weekdays = (0..<7).map { (firstDay + $0) % 7 }
        let lead = (firstWeekday - firstDay + 7) % 7
        var cells: [Day] = []
        for i in 0..<lead {
            let wd = (firstDay + i) % 7
            cells.append(Day(number: previous - lead + 1 + i, inMonth: false, isToday: false, isWeekend: wd == 0 || wd == 6))
        }
        for d in 1...count {
            let wd = (firstWeekday + d - 1) % 7
            cells.append(Day(number: d, inMonth: true, isToday: offset == 0 && d == t.day,
                             isWeekend: wd == 0 || wd == 6))
        }
        var next = 1
        while cells.count % 7 != 0 {
            let wd = (firstDay + cells.count) % 7
            cells.append(Day(number: next, inMonth: false, isToday: false, isWeekend: wd == 0 || wd == 6))
            next += 1
        }
        days = cells
        weekNumber = Self.weekNumber(today, firstDay: firstDay, calendar: calendar)
    }

    public static func weekNumber(_ date: Date, firstDay: Int, calendar: Calendar) -> Int {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        guard let day = utc.date(from: DateComponents(year: c.year, month: c.month, day: c.day)) else { return 1 }
        if firstDay == 1 {
            var iso = Calendar(identifier: .iso8601)
            iso.timeZone = utc.timeZone
            return iso.component(.weekOfYear, from: day)
        }
        let start = utc.date(from: DateComponents(year: c.year, month: 1, day: 1))!
        let leading = (utc.component(.weekday, from: start) - 1 - firstDay + 7) % 7
        let elapsed = Int((day.timeIntervalSince(start) / 86400).rounded())
        return 1 + (elapsed + leading) / 7
    }
}

// MARK: - Time progress

/// How far through the day, week, month and year `now` is (0…1).
public struct TimeProgress: Equatable, Sendable {
    public var day: Double
    public var week: Double
    public var month: Double
    public var year: Double

    public init(now: Date, firstDay: Int, calendar: Calendar = .current) {
        func fraction(_ start: Date?, _ end: Date?) -> Double {
            guard let start, let end, end > start else { return 0 }
            return min(1, max(0, now.timeIntervalSince(start) / end.timeIntervalSince(start)))
        }
        let c = calendar.dateComponents([.year, .month, .day, .weekday], from: now)
        let day0 = calendar.date(from: DateComponents(year: c.year, month: c.month, day: c.day))
        let day1 = calendar.date(from: DateComponents(year: c.year, month: c.month, day: (c.day ?? 1) + 1))
        let back = ((c.weekday ?? 1) - 1 - firstDay + 7) % 7
        let wk0 = calendar.date(from: DateComponents(year: c.year, month: c.month, day: (c.day ?? 1) - back))
        let wk1 = calendar.date(from: DateComponents(year: c.year, month: c.month, day: (c.day ?? 1) - back + 7))
        let m0 = calendar.date(from: DateComponents(year: c.year, month: c.month, day: 1))
        let m1 = calendar.date(from: DateComponents(year: c.year, month: (c.month ?? 1) + 1, day: 1))
        let y0 = calendar.date(from: DateComponents(year: c.year, month: 1, day: 1))
        let y1 = calendar.date(from: DateComponents(year: (c.year ?? 0) + 1, month: 1, day: 1))
        day = fraction(day0, day1)
        week = fraction(wk0, wk1)
        month = fraction(m0, m1)
        year = fraction(y0, y1)
    }
}

// MARK: - Countdown

/// A Countdown widget's `target` (`YYYY-MM-DD` with an optional `HH:MM[:SS]`, local time) and how far away it is.
public enum Countdown {
    public static func target(_ raw: String?, calendar: Calendar = .current) -> Date? {
        let text = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let pattern = #"^(\d{4})-(\d{2})-(\d{2})(?:[ T](\d{1,2}):(\d{2})(?::(\d{2}))?)?$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        func group(_ i: Int) -> Int? {
            guard let range = Range(match.range(at: i), in: text) else { return nil }
            return Int(text[range])
        }
        let (y, mo, d) = (group(1)!, group(2)!, group(3)!)
        let (h, mi, s) = (group(4) ?? 0, group(5) ?? 0, group(6) ?? 0)
        guard (1...12).contains(mo), d >= 1, h < 24, mi < 60, s < 60 else { return nil }
        let components = DateComponents(year: y, month: mo, day: d, hour: h, minute: mi, second: s)
        guard let date = calendar.date(from: components) else { return nil }
        // the day must exist (no 31 April); a time the clocks skip still counts, moved on
        let check = calendar.dateComponents([.year, .month, .day], from: calendar.date(from: DateComponents(year: y, month: mo, day: d))!)
        guard check.year == y, check.month == mo, check.day == d else { return nil }
        return date
    }

    /// `12d 4h`, `3h 05m`, `4:09`; `+` in front once the moment has passed.
    public static func text(to target: Date, now: Date) -> (text: String, past: Bool) {
        var ms = Int64((target.timeIntervalSince(now) * 1000).rounded(.towardZero))
        let past = ms < 0
        ms = abs(ms)
        let days = ms / 86_400_000, hours = (ms % 86_400_000) / 3_600_000
        let minutes = (ms % 3_600_000) / 60000, seconds = (ms % 60000) / 1000
        let body: String
        if days > 0 { body = "\(days)d \(hours)h" }
        else if hours > 0 { body = "\(hours)h \(ClockFace.pad(Int(minutes)))m" }
        else { body = "\(minutes):\(ClockFace.pad(Int(seconds)))" }
        return ((past ? "+" : "") + body, past)
    }
}

// MARK: - Word clock

/// The time in words, to the nearest five minutes ("it's almost quarter past ten").
public struct TimeInWords: Equatable, Sendable {
    public var lead: String
    public var words: [String]

    private static let numbers = ["twelve", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven"]
    private static let minuteWords = [5: "five", 10: "ten", 15: "quarter", 20: "twenty", 25: "twenty-five", 30: "half"]

    public init(hour: Int, minute: Int) {
        let total = hour * 60 + minute
        let rounded = Int((Double(total) / 5).rounded(.toNearestOrAwayFromZero)) * 5
        let exact = rounded == total, over = total > rounded
        let m = rounded % 60, hr = (rounded / 60) % 24
        func name(_ x: Int) -> String { Self.numbers[x % 12] }
        if m == 0 {
            words = hr == 0 ? ["midnight"] : hr == 12 ? ["noon"] : [name(hr), "o'clock"]
        } else if m <= 30 {
            words = [Self.minuteWords[m]!, "past", name(hr)]
        } else {
            words = [Self.minuteWords[60 - m]!, "to", name(hr + 1)]
        }
        lead = exact ? "it's" : over ? "it's just after" : "it's almost"
    }

    public init(_ date: Date, calendar: Calendar = .current) {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        self.init(hour: c.hour ?? 0, minute: c.minute ?? 0)
    }
}
