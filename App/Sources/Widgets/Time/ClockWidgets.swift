import DeskPanelKit
import SwiftUI

/// Clock (`clock`, bare): the time big, an optional status line (computer, connection, waiting AI sessions), the
/// date and the weather line (on by default, like the stock widget). 12 or 24 hours and seconds follow the computer's
/// display settings (DS-13). The weather comes from the phone's own Open-Meteo read for the computer's place (S11),
/// asked only while the line is shown (not under the night screen); without a forecast there is no line, never an error.
struct ClockWidget: View {
    let context: WidgetContext
    @Environment(\.panelLook) private var look
    /// Under the night screen the clock stays mounted; its weather read stops there.
    @Environment(\.panelCovered) private var covered

    var body: some View {
        let showsStatus = context.options["status"]?.boolValue != false
        let showsDate = context.options["date"]?.boolValue != false
        let showsWeather = context.options["weather"]?.boolValue != false
        let centered = context.optionText("align") == "center"
        let settings = context.clockSettings
        let twelve = settings.hourCycle.uses12Hours()
        TimelineView(.periodic(from: .now, by: look.refreshInterval)) { timeline in
            let face = ClockFace(timeline.date, twelveHour: twelve)
            GeometryReader { proxy in
                let share = 0.84 - (showsStatus ? 0.1 : 0) - (showsDate ? 0.11 : 0) - (showsWeather ? 0.2 : 0)
                let size = min(proxy.size.height * share, proxy.size.width / (settings.showSeconds ? 3.4 : 2.6))
                VStack(alignment: centered ? .center : .leading, spacing: 2) {
                    if showsStatus { ClockStatusLine(context: context, now: timeline.date) }
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        Text(face.hour)
                        Text(":").opacity(Calendar.current.component(.second, from: timeline.date) % 2 == 1 && !look.eInk ? 0.35 : 1)
                        Text(face.minute)
                        if settings.showSeconds {
                            Text(face.second).font(.system(size: size * 0.38, weight: .medium, design: .rounded))
                                .foregroundStyle(.secondary).padding(.leading, size * 0.06)
                        }
                        if !face.period.isEmpty {
                            Text(face.period).font(.system(size: size * 0.28, weight: .semibold))
                                .foregroundStyle(.secondary).padding(.leading, size * 0.06)
                        }
                    }
                    .font(.system(size: size, weight: .semibold, design: .rounded).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
                    if showsDate {
                        Text(timeline.date.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Localization.locale)))
                            .font(.system(size: max(12, size * 0.2), weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                    if showsWeather { ClockWeatherLine(context: context, size: size) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: centered ? .center : .leading)
                .padding(.horizontal, 8)
            }
        }
        .watching(showsWeather && !covered ? [context.weatherFeed as ServiceWatchable] : [])
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("time-clock")
    }
}

/// The clock's weather line: the sky, the temperature and the place, from the forecast the phone read itself.
private struct ClockWeatherLine: View {
    let context: WidgetContext
    let size: CGFloat

    var body: some View {
        let place = context.weatherPlace
        if let now = context.weatherFeed.value.flatMap({ WeatherNow(forecast: $0.forecast, place: place) }) {
            HStack(spacing: 6) {
                Image(systemName: now.symbol).symbolRenderingMode(.hierarchical)
                Text(verbatim: now.temperature).monospacedDigit()
                Text(now.description).foregroundStyle(.secondary)
            }
            .font(.system(size: max(12, size * 0.2), weight: .medium))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .accessibilityIdentifier("time-clock-weather")
        }
    }
}

/// The clock's status line: the computer and how it is reached, and AI sessions waiting for an answer.
private struct ClockStatusLine: View {
    let context: WidgetContext
    let now: Date

    var body: some View {
        let phase = context.connection.phase(at: now)
        let online = phase == .online
        let waiting = (context.session.work?["sessions"]?.arrayValue ?? []).filter { $0["status"]?.stringValue == "waiting" }.count
        HStack(spacing: 6) {
            Circle().fill(online ? Color.green : Color.orange).frame(width: 7, height: 7)
            Text(context.session.state?.host ?? context.connection.credentials.name).lineLimit(1)
            if context.connection.isCableConnected { Text("· USB") } else if online { Text("· Wi-Fi") }
            if waiting > 0 { Text(L("· \(waiting) waiting")).foregroundStyle(.orange) }
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(.secondary)
    }
}

/// Analog clock (`analog`, bare): a face with ticks, optional 12·3·6·9 and second hand, optionally in another zone.
struct AnalogClockWidget: View {
    let context: WidgetContext
    @Environment(\.panelLook) private var look

    var body: some View {
        let showsSeconds = context.options["seconds"]?.boolValue != false
        let numbers = context.options["numbers"]?.boolValue == true
        let zone = context.optionText("zone").flatMap(TimeZone.init(identifier:))
        TimelineView(.periodic(from: .now, by: look.refreshInterval)) { timeline in
            let c = Self.calendar(zone).dateComponents([.hour, .minute, .second], from: timeline.date)
            let (h, m, s) = (Double(c.hour ?? 0), Double(c.minute ?? 0), Double(c.second ?? 0))
            VStack(spacing: 4) {
                Canvas { g, size in
                    let side = min(size.width, size.height)
                    let center = CGPoint(x: size.width / 2, y: size.height / 2)
                    let r = side / 2
                    func point(_ angle: Double, _ radius: Double) -> CGPoint {
                        CGPoint(x: center.x + radius * sin(angle), y: center.y - radius * cos(angle))
                    }
                    g.fill(Path(ellipseIn: CGRect(x: center.x - r * 0.97, y: center.y - r * 0.97, width: r * 1.94, height: r * 1.94)),
                           with: .color(look.surface.opacity(0.9)))
                    g.stroke(Path(ellipseIn: CGRect(x: center.x - r * 0.97, y: center.y - r * 0.97, width: r * 1.94, height: r * 1.94)),
                             with: .color(.secondary.opacity(0.4)), lineWidth: 1)
                    for i in 0..<60 {
                        let big = i % 5 == 0, a = Double(i) * .pi / 30
                        var tick = Path()
                        tick.move(to: point(a, r * (big ? 0.8 : 0.87)))
                        tick.addLine(to: point(a, r * 0.93))
                        g.stroke(tick, with: .color(big ? look.text : .secondary), lineWidth: big ? 2 : 1)
                    }
                    if numbers {
                        for (i, n) in [12, 3, 6, 9].enumerated() {
                            g.draw(Text(verbatim: "\(n)").font(.system(size: r * 0.16, weight: .semibold)), at: point(Double(i) * .pi / 2, r * 0.66))
                        }
                    }
                    func hand(_ angle: Double, _ length: Double, _ back: Double, _ width: Double, _ color: Color) {
                        var p = Path()
                        p.move(to: point(angle + .pi, r * back))
                        p.addLine(to: point(angle, r * length))
                        g.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
                    }
                    hand(((h.truncatingRemainder(dividingBy: 12)) * 30 + m * 0.5) * .pi / 180, 0.46, 0.06, r * 0.07, look.text)
                    hand((m * 6 + s * 0.1) * .pi / 180, 0.76, 0.1, r * 0.045, look.text)
                    if showsSeconds { hand(s * 6 * .pi / 180, 0.84, 0.2, max(1, r * 0.015), look.accentColor) }
                    g.fill(Path(ellipseIn: CGRect(x: center.x - r * 0.05, y: center.y - r * 0.05, width: r * 0.1, height: r * 0.1)),
                           with: .color(look.accentColor))
                }
                if let label = context.optionText("label") {
                    Text(label).font(.caption.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .padding(6)
        }
        .accessibilityElement()
        .accessibilityLabel("Analog clock")
        .accessibilityIdentifier("time-analog")
    }
}

extension AnalogClockWidget {
    /// The phone's calendar, or one in the widget's zone.
    static func calendar(_ zone: TimeZone?) -> Calendar {
        var calendar = Calendar.current
        if let zone { calendar.timeZone = zone }
        return calendar
    }
}

/// World clocks (`worldclock`): each zone's time, and how its day and offset compare with this phone's.
struct WorldClockWidget: View {
    let context: WidgetContext

    var body: some View {
        let zones = WorldZone.list(context.options)
        let twelve = context.twelveHour
        let vertical = context.place.h * 2 > context.place.w * 3
        TimelineView(.everyMinute) { timeline in
            let layout = vertical ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 6))
            layout {
                ForEach(zones) { zone in
                    let reading = zone.reading(at: timeline.date)
                    VStack(spacing: 1) {
                        Text(zone.name).font(.caption.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
                        if let reading {
                            Text(ClockFace.short(hour: reading.hour, minute: reading.minute, twelveHour: twelve))
                                .font(.title2.weight(.semibold).monospacedDigit())
                            Text(WorldZone.dayText(day: reading.day, offsetHours: reading.offsetHours))
                                .font(.caption2).foregroundStyle(.secondary)
                        } else {
                            Text("??").font(.title2.weight(.semibold))
                            Text("unknown zone").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .padding(8)
        }
        .accessibilityIdentifier("time-worldclock")
    }
}

/// Word clock (`wordclock`, bare): the time in words to five minutes, with the date.
struct WordClockWidget: View {
    let context: WidgetContext

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            let words = TimeInWords(timeline.date)
            VStack(alignment: .leading, spacing: 2) {
                Text(words.lead).font(.title3).foregroundStyle(.secondary)
                Text(words.words.joined(separator: " "))
                    .font(.system(size: 44, weight: .bold, design: .rounded))
                    .minimumScaleFactor(0.3)
                Text(timeline.date.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Localization.locale)))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            .lineLimit(2)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(10)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("time-wordclock")
    }
}

/// Calendar (`calendar`): this month with today marked and the week number; ‹ › show other months, and a minute
/// without a touch (or a tap on the month's name) comes back to today.
struct CalendarWidget: View {
    let context: WidgetContext
    @State private var offset = 0
    @State private var touchedAt = Date()

    var body: some View {
        let firstDay = context.clockSettings.weekStart.firstDay()
        TimelineView(.periodic(from: .now, by: 30)) { timeline in
            let grid = MonthGrid(today: timeline.date, offset: offset, firstDay: firstDay)
            let symbols = { var c = Calendar.current; c.locale = Localization.locale; return c.veryShortStandaloneWeekdaySymbols }()
            VStack(spacing: 4) {
                HStack(spacing: 4) {
                    Button { browse(offset - 1) } label: { Image(systemName: "chevron.left") }
                        .accessibilityLabel("Previous month")
                    Button { if offset != 0 { browse(0) } } label: {
                        ViewThatFits {
                            Text(monthName(grid, wide: true))
                            Text(monthName(grid, wide: false))
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(offset == 0 ? Color.primary : Color.accentColor)
                        .lineLimit(1)
                    }
                    Button { browse(offset + 1) } label: { Image(systemName: "chevron.right") }
                        .accessibilityLabel("Next month")
                    Spacer(minLength: 2)
                    Text(L("Week \(grid.weekNumber)")).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)
                LazyVGrid(columns: columns, spacing: 0) {
                    ForEach(Array(grid.weekdays.enumerated()), id: \.offset) { _, day in
                        Text(symbols[day]).font(.caption2.weight(.bold))
                            .foregroundStyle(day == 0 || day == 6 ? Color.secondary : Color.primary.opacity(0.7))
                    }
                }
                Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                    ForEach(0..<(grid.days.count / 7), id: \.self) { row in
                        GridRow {
                            ForEach(0..<7, id: \.self) { col in
                                let day = grid.days[row * 7 + col]
                                Text(verbatim: "\(day.number)")
                                    .font(.caption.monospacedDigit().weight(day.isToday ? .bold : .regular))
                                    .foregroundStyle(day.isToday ? Color.white : !day.inMonth ? Color.secondary.opacity(0.5)
                                                     : day.isWeekend ? Color.secondary : Color.primary)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .background { if day.isToday { Circle().fill(Color.accentColor).padding(1) } }
                            }
                        }
                    }
                }
            }
            .padding(8)
            .onChange(of: timeline.date) {
                if offset != 0, timeline.date.timeIntervalSince(touchedAt) >= 60 { offset = 0 }
            }
        }
        .accessibilityIdentifier("time-calendar")
    }

    private func browse(_ to: Int) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        offset = to
        touchedAt = Date()
    }

    private func monthName(_ grid: MonthGrid, wide: Bool) -> String {
        let date = Calendar.current.date(from: DateComponents(year: grid.year, month: grid.month, day: 1)) ?? Date()
        return date.formatted(wide ? .dateTime.month(.wide).year().locale(Localization.locale) : .dateTime.month(.abbreviated).locale(Localization.locale))
    }
}

/// Time progress (`progress`): how far through the day, week, month and year we are.
struct TimeProgressWidget: View {
    let context: WidgetContext

    var body: some View {
        let firstDay = context.clockSettings.weekStart.firstDay()
        TimelineView(.everyMinute) { timeline in
            let p = TimeProgress(now: timeline.date, firstDay: firstDay)
            VStack(alignment: .leading, spacing: 6) {
                TimeCardTitle(text: L("Time"))
                ForEach([(L("Day"), p.day, 0), (L("Week"), p.week, 0), (L("Month"), p.month, 0), (L("Year"), p.year, 1)], id: \.0) { row in
                    VStack(spacing: 2) {
                        HStack {
                            Text(row.0).font(.caption)
                            Spacer()
                            Text((row.1 * 100).formatted(.number.precision(.fractionLength(row.2))) + "%")
                                .font(.caption.monospacedDigit())
                        }
                        ProgressView(value: row.1).tint(.accentColor)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(10)
        }
        .accessibilityIdentifier("time-progress")
    }
}

/// Countdown (`countdown`): days and hours (then minutes and seconds) to a date; `+` once it has passed.
struct CountdownWidget: View {
    let context: WidgetContext
    @Environment(\.panelLook) private var look

    var body: some View {
        let target = Countdown.target(context.options["target"]?.stringValue)
        let twelve = context.twelveHour
        TimelineView(.periodic(from: .now, by: look.refreshInterval)) { timeline in
            VStack(spacing: 2) {
                Text(context.optionText("label") ?? L("Countdown")).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                if let target {
                    let value = Countdown.text(to: target, now: timeline.date)
                    Text(value.text)
                        .font(.system(size: 40, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(value.past ? Color.secondary : Color.primary)
                    Text(target.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year().locale(Localization.locale)) + ", "
                         + ClockFace.short(target, twelveHour: twelve))
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("—").font(.system(size: 40, weight: .bold))
                    Text("Set a date as YYYY-MM-DD HH:MM").font(.caption).foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.4)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(8)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("time-countdown")
    }
}

/// Prayer times (`prayer-times`): the five prayers for today, calculated on the phone from the widget's or the
/// computer's weather location, with the next one and a countdown to it.
struct PrayerTimesWidget: View {
    let context: WidgetContext

    var body: some View {
        let options = PrayerTimes.Options(options: context.options)
        let location = PrayerTimes.location(options: context.options, weather: context.session.config?.config["weather"])
        let twelve = context.twelveHour
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            VStack(alignment: .leading, spacing: 4) {
                TimeCardTitle(text: L("Prayer times"), trailing: location.label)
                if let lat = location.latitude, let lon = location.longitude,
                   let next = PrayerTimes.next(after: timeline.date, latitude: lat, longitude: lon, options: options) {
                    HStack {
                        Text(next.prayer.name).font(.headline)
                        Spacer()
                        Text(PrayerTimes.countdown(next.time.timeIntervalSince(timeline.date)))
                            .font(.headline.monospacedDigit()).foregroundStyle(Color.accentColor)
                    }
                    if next.today.estimated {
                        Text("Estimated (polar day/night)").font(.caption2).foregroundStyle(.orange)
                    }
                    let keys: [PrayerTimes.Prayer] = options.showSunrise ? PrayerTimes.Prayer.allCases : PrayerTimes.Prayer.five
                    ForEach(keys, id: \.self) { key in
                        let time = next.today.times[key]!
                        let current = !next.onLaterDay && key == next.prayer && time == next.time
                        HStack {
                            Text(key.name).font(key == .sunrise ? .caption : .subheadline)
                            Spacer()
                            Text((next.today.estimated ? "~" : "") + ClockFace.short(time, twelveHour: twelve))
                                .font(.subheadline.monospacedDigit())
                        }
                        .foregroundStyle(current ? Color.accentColor : key == .sunrise ? Color.secondary : Color.primary)
                        .fontWeight(current ? .bold : .regular)
                    }
                } else {
                    Spacer()
                    Text(location.invalid ? L("Invalid coordinates in Weather or widget options")
                         : L("Set a location in Weather or widget options"))
                        .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                    Spacer()
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(10)
        }
        .accessibilityIdentifier("time-prayer-times")
    }
}
