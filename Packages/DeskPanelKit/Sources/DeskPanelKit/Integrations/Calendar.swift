// Behavior reproduced from PhoneBox `android/app/src/main/assets/www/main.js` (loadCalendar's all-day dates) and
// `www/widgets/pc.js` (the `nextup` and `agenda` widgets).
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
import Foundation

// Calendar (`nextup` 0.6.4+, `agenda` 0.6.3+): `GET /api/calendar`. The agent fetches the ICS calendars and expands
// repeats; the phone never parses ICS. Shapes from `CalendarSnapshot` and `CalendarEvent` (CalendarMonitor.cs).

public struct CalendarAnswer: Decodable, Equatable, Sendable {
    public var events: [CalendarEvent]
    /// Unix ms of the last refresh; 0 only before the first one.
    public var updated: Int64
    /// One per calendar that failed ("Personal: …"); its last events stay.
    public var errors: [String]

    public init(events: [CalendarEvent], updated: Int64, errors: [String] = []) {
        self.events = events
        self.updated = updated
        self.errors = errors
    }

    enum CodingKeys: String, CodingKey { case events, updated, errors }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        events = (c.lenient(.events, [CalendarEvent].self) ?? []).sorted { ($0.start, $0.title) < ($1.start, $1.title) }
        updated = c.lenientInt(.updated) ?? 0
        errors = c.lenient(.errors) ?? []
    }

    public static let path = "/api/calendar"
    /// The web panel reads it every two minutes.
    public static let interval: TimeInterval = 120
}

public struct CalendarEvent: Decodable, Equatable, Sendable {
    public var title: String
    public var start: Date
    public var end: Date
    public var allDay: Bool
    public var location: String?
    public var calendar: String
    /// `#rrggbb`.
    public var color: String

    public init(title: String, start: Date, end: Date, allDay: Bool = false, location: String? = nil,
                calendar: String = "Calendar", color: String = "#60a5fa") {
        self.title = title
        self.start = start
        self.end = end
        self.allDay = allDay
        self.location = location
        self.calendar = calendar
        self.color = color
    }

    enum CodingKeys: String, CodingKey { case title, start, end, allDay, location, calendar, color }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = c.lenient(.title) ?? L("(no title)")
        allDay = c.lenient(.allDay) ?? false
        let startMs = c.lenientInt(.start) ?? 0
        let endMs = c.lenientInt(.end) ?? startMs
        // An all-day event arrives as UTC midnight of its date: show it on that date here.
        start = allDay ? Self.localDay(ms: startMs) : Date(timeIntervalSince1970: Double(startMs) / 1000)
        end = allDay ? Self.localDay(ms: endMs) : Date(timeIntervalSince1970: Double(endMs) / 1000)
        location = c.lenient(.location, String.self).flatMap { $0.isEmpty ? nil : $0 }
        calendar = c.lenient(.calendar) ?? "Calendar"
        color = c.lenient(.color) ?? "#60a5fa"
    }

    /// Local midnight of the UTC date of `ms`.
    static func localDay(ms: Int64, calendar: Calendar = .current) -> Date {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let parts = utc.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: Double(ms) / 1000))
        return calendar.date(from: parts) ?? Date(timeIntervalSince1970: Double(ms) / 1000)
    }
}

/// The calendar filter both widgets take: comma-separated names, matched exactly ignoring case; empty for all.
public struct CalendarFilter: Sendable {
    public var names: [String]

    public init(_ options: JSONValue) {
        names = (DeckOptions(options).string("calendars") ?? "").split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty }
    }

    public func allows(_ event: CalendarEvent) -> Bool { names.isEmpty || names.contains(event.calendar.lowercased()) }
}

public enum CalendarText {
    /// Before the first answer, nothing loaded yet, or an empty calendar.
    public static func empty(_ answer: CalendarAnswer?, none: String) -> String {
        guard let answer else { return L("Loading…") }
        if answer.updated == 0, answer.events.isEmpty { return L("Add a calendar in the computer’s settings (General).") }
        return none
    }

    /// "12 min" under an hour, else "2 h 5 min".
    public static func minutes(_ seconds: TimeInterval) -> String {
        let left = Int((seconds / 60).rounded())
        if left < 60 { return L("\(max(1, left)) min") }
        let h = left / 60, m = left % 60
        return m == 0 ? L("\(h) h") : L("\(h) h \(m) min")
    }

    public static func time(_ date: Date, calendar: Calendar = .current) -> String {
        let f = DateFormatter()
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.locale = Localization.locale
        f.setLocalizedDateFormatFromTemplate("jmm")
        return f.string(from: date)
    }

    static func weekday(_ date: Date, calendar: Calendar, long: Bool = true) -> String {
        let f = DateFormatter()
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.locale = Localization.locale
        f.setLocalizedDateFormatFromTemplate(long ? "EEEE" : "EEE")
        return f.string(from: date)
    }
}

/// `nextup`: the timed event happening now, else the next one.
public struct NextUp: Equatable, Sendable {
    public var event: CalendarEvent
    public var isNow: Bool
    /// "now · 25 min left", "in 40 min", "Thursday".
    public var when: String
    /// "14:00–15:00 · Room 2 · then Review at 15:00".
    public var meta: String
    /// 0…1 while the event is on.
    public var progress: Double?

    public static func pick(_ answer: CalendarAnswer, filter: CalendarFilter, now: Date,
                            calendar: Calendar = .current) -> NextUp? {
        let list = answer.events.filter { !$0.allDay && $0.end > now && filter.allows($0) }
        let current = list.first { $0.start <= now }
        let next = list.first { $0.start > now }
        guard let event = current ?? next else { return nil }
        let isNow = current != nil
        let left = (isNow ? event.end : event.start).timeIntervalSince(now)
        let when: String
        if isNow {
            when = L("now · \(CalendarText.minutes(left)) left")
        } else if calendar.isDate(event.start, inSameDayAs: now) || left < 12 * 3600 {
            when = L("in \(CalendarText.minutes(left))")
        } else {
            when = CalendarText.weekday(event.start, calendar: calendar)
        }
        var meta = [CalendarText.time(event.start, calendar: calendar) + "–" + CalendarText.time(event.end, calendar: calendar)]
        if let location = event.location { meta.append(location) }
        if isNow, let next { meta.append(L("then \(next.title) at \(CalendarText.time(next.start, calendar: calendar))")) }
        let span = event.end.timeIntervalSince(event.start)
        let progress = isNow ? min(1, span > 0 ? now.timeIntervalSince(event.start) / span : 1) : nil
        return NextUp(event: event, isNow: isNow, when: when, meta: meta.joined(separator: " · "), progress: progress)
    }
}

/// `agenda`: events of the next `days` days, grouped by day; one that already started is under today.
public struct Agenda: Equatable, Sendable {
    public struct Row: Equatable, Sendable {
        public var event: CalendarEvent
        /// "all day" or the start time.
        public var time: String
        /// "until 15:00" for the event on now, "in 20 min" for the next one.
        public var trailing: String?
        public var isNow: Bool
        public var progress: Double?
    }

    public struct Day: Equatable, Sendable {
        /// "Today", "Tomorrow", "Thu 10 Dec".
        public var title: String
        public var rows: [Row]
    }

    public var days: [Day]
    public var dayCount: Int

    public init(_ answer: CalendarAnswer, options: JSONValue, now: Date, calendar: Calendar = .current) {
        let o = DeckOptions(options)
        let span = min(14, max(1, o.raw["days"]?.doubleValue ?? Double(o.int("days") ?? 7)))
        dayCount = Int(span)
        let filter = CalendarFilter(options)
        let today = calendar.startOfDay(for: now)
        let whole = calendar.date(byAdding: .day, value: Int(span.rounded(.down)), to: today) ?? today
        let until = whole.addingTimeInterval((span - span.rounded(.down)) * 86400)
        let list = answer.events.filter { $0.end > now && $0.start < until && filter.allows($0) }
        let timed = list.filter { !$0.allDay }
        let current = timed.first { $0.start <= now }
        let next = timed.first { $0.start > now }
        var days: [Day] = []
        for event in list {
            let day = event.start <= now ? today : calendar.startOfDay(for: event.start)
            let title = Self.dayTitle(day, today: today, calendar: calendar)
            let isNow = event == current
            var trailing: String?
            if isNow { trailing = L("until \(CalendarText.time(event.end, calendar: calendar))") }
            else if event == next { trailing = Self.inMinutes(event.start.timeIntervalSince(now)) }
            let spanSeconds = event.end.timeIntervalSince(event.start)
            let row = Row(event: event, time: event.allDay ? L("all day") : CalendarText.time(event.start, calendar: calendar),
                          trailing: trailing, isNow: isNow,
                          progress: isNow && spanSeconds > 0 ? min(1, now.timeIntervalSince(event.start) / spanSeconds) : nil)
            if let last = days.indices.last, days[last].title == title { days[last].rows.append(row) }
            else { days.append(Day(title: title, rows: [row])) }
        }
        self.days = days
    }

    static func dayTitle(_ day: Date, today: Date, calendar: Calendar) -> String {
        if day == today { return L("Today") }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: today), day == tomorrow { return L("Tomorrow") }
        let f = DateFormatter()
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.locale = Localization.locale
        f.setLocalizedDateFormatFromTemplate("EEEdMMM")
        return f.string(from: day)
    }

    /// "Now", "in 12 min", "in 3 h 5 min"; nil past a day.
    static func inMinutes(_ seconds: TimeInterval) -> String? {
        if seconds <= 0 { return L("Now") }
        if seconds > 86400 { return nil }
        return L("in \(CalendarText.minutes(seconds))")
    }

    public var isEmpty: Bool { days.isEmpty }
    public var emptyText: String { L("Nothing in the next \(dayCount) days.") }
}
