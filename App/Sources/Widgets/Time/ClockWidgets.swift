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
    /// One line of text under the time.
    @ScaledMetric(relativeTo: .subheadline) private var lineHeight: CGFloat = 21

    var body: some View {
        let showsWeather = context.options["weather"]?.boolValue != false
        let centered = context.optionText("align") == "center"
        let settings = context.clockSettings
        TimelineView(.periodic(from: .now, by: look.refreshInterval)) { timeline in
            let face = ClockFace(timeline.date, twelveHour: settings.hourCycle.uses12Hours())
            GeometryReader { proxy in
                let lines = lines(in: proxy.size, showsWeather: showsWeather)
                let count = CGFloat((lines.status ? 1 : 0) + (lines.date ? 1 : 0) + (lines.weather && !lines.oneLine ? 1 : 0))
                // The time is the one text here sized to its card instead of a text style.
                let size = max(16, min((proxy.size.height - count * lineHeight) / 1.2, proxy.size.width / (settings.showSeconds ? 3.4 : 2.7)))
                VStack(alignment: centered ? .center : .leading, spacing: 0) {
                    if lines.status { ClockStatusLine(context: context, now: timeline.date).frame(height: lineHeight) }
                    digits(face, size: size, showsSeconds: settings.showSeconds, now: timeline.date)
                    if lines.oneLine {
                        HStack(spacing: 14) {
                            date(timeline.date)
                            ClockWeatherLine(context: context)
                        }
                        .frame(height: lineHeight)
                    } else {
                        if lines.date { date(timeline.date).frame(height: lineHeight) }
                        if lines.weather { ClockWeatherLine(context: context).frame(height: lineHeight) }
                    }
                }
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: centered ? .center : .leading)
            }
            .padding(.horizontal, 8)
        }
        .modifier(BareWidgetText())
        .watching(showsWeather && !covered ? [context.weatherFeed as ServiceWatchable] : [])
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("time-clock")
    }

    /// The lines the card has room for beside a readable time: the date first, then the weather, then the computer.
    /// A wide, short card has the date and the weather on one line.
    private func lines(in size: CGSize, showsWeather: Bool) -> (status: Bool, date: Bool, weather: Bool, oneLine: Bool) {
        var room = Int((size.height - 36) / lineHeight)
        func take(_ wanted: Bool) -> Bool {
            guard wanted, room > 0 else { return false }
            room -= 1
            return true
        }
        let date = take(context.options["date"]?.boolValue != false)
        let oneLine = date && showsWeather && size.width >= 300 && size.height < 170
        let weather = oneLine || take(showsWeather)
        return (take(context.options["status"]?.boolValue != false), date, weather, oneLine)
    }

    private func digits(_ face: ClockFace, size: CGFloat, showsSeconds: Bool, now: Date) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(face.hour)
            Text(":").opacity(Calendar.current.component(.second, from: now) % 2 == 1 && !look.eInk ? 0.35 : 1)
            Text(face.minute)
            Group {
                if showsSeconds { Text(face.second).padding(.leading, size * 0.08) }
                if !face.period.isEmpty { Text(face.period).padding(.leading, size * 0.08) }
            }
            .font(.system(size: size * 0.36, weight: .medium))
            .foregroundStyle(.secondary)
        }
        .font(.system(size: size, weight: .semibold))
        .monospacedDigit()
        .minimumScaleFactor(0.4)
        // Digits have no descenders: the line under them moves up.
        .padding(.bottom, -size * 0.06)
        // A clock reads left to right in every language.
        .environment(\.layoutDirection, .leftToRight)
    }

    private func date(_ now: Date) -> some View {
        Text(now.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Localization.locale))).foregroundStyle(.secondary)
    }
}

/// The clock's weather line: the sky, the temperature and the place, from the forecast the phone read itself.
private struct ClockWeatherLine: View {
    let context: WidgetContext

    var body: some View {
        let place = context.weatherPlace
        if let now = context.weatherFeed.value.flatMap({ WeatherNow(forecast: $0.forecast, place: place) }) {
            HStack(spacing: 5) {
                WeatherSymbol(name: now.symbol)
                Text(verbatim: now.temperature).monospacedDigit()
                Text(now.description).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .accessibilityIdentifier("time-clock-weather")
        }
    }
}

/// The clock's status line: the computer and how it is reached, and AI sessions waiting for an answer.
private struct ClockStatusLine: View {
    let context: WidgetContext
    let now: Date

    var body: some View {
        let online = context.connection.phase(at: now) == .online
        let waiting = (context.session.work?["sessions"]?.arrayValue ?? []).filter { $0["status"]?.stringValue == "waiting" }.count
        HStack(spacing: 5) {
            Image(systemName: "circle.fill").imageScale(.small).foregroundStyle(online ? .green : .orange).accessibilityHidden(true)
            Text(context.session.state?.host ?? context.connection.credentials.name)
            if context.connection.isCableConnected { Text("· USB") } else if online { Text("· Wi-Fi") }
            if waiting > 0 { Text(L("· \(waiting) waiting")).foregroundStyle(.orange) }
        }
        .font(.footnote.weight(.medium))
        .foregroundStyle(.secondary)
        .lineLimit(1)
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
            VStack(spacing: 6) {
                ClockDial(hour: c.hour ?? 0, minute: c.minute ?? 0, second: showsSeconds ? c.second : nil, numbers: numbers)
                if let label = context.optionText("label") {
                    Text(label).font(.footnote.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .padding(4)
        }
        .modifier(BareWidgetText())
        .accessibilityElement()
        .accessibilityLabel("Analog clock")
        .accessibilityIdentifier("time-analog")
    }
}

/// A clock face in the panel's colors; a small one keeps only the twelve hour marks.
struct ClockDial: View {
    let hour: Int
    let minute: Int
    var second: Int?
    var numbers = false
    /// The face's fill; the card color when nil.
    var face: Color?
    @Environment(\.panelLook) private var look

    var body: some View {
        Canvas { g, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let r = min(size.width, size.height) / 2
            func point(_ angle: Double, _ radius: Double) -> CGPoint {
                CGPoint(x: center.x + radius * sin(angle), y: center.y - radius * cos(angle))
            }
            func line(_ angle: Double, from: Double, to: Double, width: Double, _ color: Color) {
                var path = Path()
                path.move(to: point(angle, r * from))
                path.addLine(to: point(angle, r * to))
                g.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
            }
            func dot(_ radius: Double, _ color: Color) {
                g.fill(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)),
                       with: .color(color))
            }
            dot(r, face ?? look.surface)
            if look.eInk { g.stroke(Path(ellipseIn: CGRect(x: center.x - r + 1, y: center.y - r + 1, width: r * 2 - 2, height: r * 2 - 2)),
                                    with: .color(look.text), lineWidth: 1) }
            let detailed = r >= 40
            for i in 0..<60 where detailed || i % 5 == 0 {
                let isHour = i % 5 == 0
                line(Double(i) * .pi / 30, from: isHour ? 0.84 : 0.89, to: 0.92, width: max(1, r * (isHour ? 0.025 : 0.012)),
                     look.text.opacity(isHour ? 0.8 : 0.3))
            }
            if numbers, detailed {
                for (i, n) in [12, 3, 6, 9].enumerated() {
                    g.draw(Text(verbatim: "\(n)").font(.system(size: r * 0.22, weight: .semibold)).foregroundColor(look.text),
                           at: point(Double(i) * .pi / 2, r * 0.66))
                }
            }
            let (h, m, s) = (Double(hour % 12), Double(minute), Double(second ?? 0))
            for (angle, length, width) in [((h * 30 + m * 0.5) * .pi / 180, 0.5, 0.09), ((m * 6 + s * 0.1) * .pi / 180, 0.8, 0.07)] {
                // A thin stem carries a rounded hand.
                line(angle, from: 0, to: 0.2, width: max(1, r * 0.035), look.text)
                line(angle, from: 0.2, to: length, width: max(2, r * width), look.text)
            }
            dot(max(1.5, r * 0.055), look.text)
            if let second {
                line(Double(second) * 6 * .pi / 180, from: -0.18, to: 0.88, width: max(1, r * 0.02), look.accentColor)
                dot(max(1.2, r * 0.04), look.accentColor)
            }
        }
        .accessibilityHidden(true)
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

/// World clocks (`worldclock`): each zone's time, and how its day and offset compare with this phone's. Side by side
/// while every zone has room, with a dial above in a tall card; else a list.
struct WorldClockWidget: View {
    let context: WidgetContext
    @Environment(\.widgetSpace) private var space
    @ScaledMetric(relativeTo: .title2) private var columnWidth: CGFloat = 74

    var body: some View {
        let zones = WorldZone.list(context.options)
        let twelve = context.twelveHour
        let width = columnWidth * (twelve ? 1.35 : 1)
        TimelineView(.everyMinute) { timeline in
            Group {
                if space.size.height >= 80, space.size.width - 24 >= width * CGFloat(zones.count) {
                    HStack(spacing: 6) {
                        ForEach(zones) { column($0, now: timeline.date, twelve: twelve).frame(maxWidth: .infinity) }
                    }
                    .frame(maxHeight: .infinity)
                } else {
                    WidgetRows(data: zones, spacing: space.isCompact ? 6 : 12, scrolls: true) { row($0, now: timeline.date, twelve: twelve) }
                }
            }
            .widgetInsets()
        }
        .accessibilityIdentifier("time-worldclock")
    }

    @ViewBuilder
    private func column(_ zone: WorldZone, now: Date, twelve: Bool) -> some View {
        let reading = zone.reading(at: now)
        VStack(spacing: 2) {
            if let reading, space.size.height >= 150 {
                // Light by day, dark by night, as the sky is there.
                ClockDial(hour: reading.hour, minute: reading.minute, face: Color(.tertiarySystemFill))
                    .frame(maxWidth: 96, maxHeight: 96)
                    .padding(.bottom, 6)
            }
            Text(zone.name).font(.footnote.weight(.semibold))
            Text(time(reading, twelve: twelve)).font(.title2.weight(.semibold)).monospacedDigit().minimumScaleFactor(0.7)
            Text(day(reading)).font(.caption).foregroundStyle(.secondary).minimumScaleFactor(0.8)
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    private func row(_ zone: WorldZone, now: Date, twelve: Bool) -> some View {
        let reading = zone.reading(at: now)
        return HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(zone.name).fontWeight(.semibold)
            if space.size.width >= 220 { Text(day(reading)).font(.caption).foregroundStyle(.secondary).padding(.leading, 6) }
            Spacer(minLength: 4)
            Text(time(reading, twelve: twelve)).monospacedDigit().layoutPriority(1)
        }
        .font(space.isCompact ? .footnote : .subheadline)
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    private func time(_ reading: (hour: Int, minute: Int, day: Int, offsetHours: Double)?, twelve: Bool) -> String {
        reading.map { ClockFace.short(hour: $0.hour, minute: $0.minute, twelveHour: twelve) } ?? "—"
    }

    private func day(_ reading: (hour: Int, minute: Int, day: Int, offsetHours: Double)?) -> String {
        reading.map { WorldZone.dayText(day: $0.day, offsetHours: $0.offsetHours) } ?? L("unknown zone")
    }
}

/// Word clock (`wordclock`, bare): the time in words to five minutes, with the date.
struct WordClockWidget: View {
    let context: WidgetContext

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            let words = TimeInWords(timeline.date)
            VStack(alignment: .leading, spacing: 2) {
                Text(words.lead).font(.headline).foregroundStyle(.secondary)
                FittedText(text: words.words.joined(separator: " "), styles: [.largeTitle, .title, .title2, .title3], weight: .bold)
                Text(timeline.date.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Localization.locale)))
                    .font(.subheadline.weight(.medium)).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
        }
        .modifier(BareWidgetText())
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
    @Environment(\.panelLook) private var look
    @Environment(\.widgetSpace) private var space

    var body: some View {
        let firstDay = context.clockSettings.weekStart.firstDay()
        TimelineView(.periodic(from: .now, by: 30)) { timeline in
            let grid = MonthGrid(today: timeline.date, offset: offset, firstDay: firstDay)
            VStack(spacing: space.size.height < 200 ? 4 : 10) {
                header(grid)
                days(grid)
            }
            .widgetInsets(compact: space.size.height < 200)
            .onChange(of: timeline.date) {
                if offset != 0, timeline.date.timeIntervalSince(touchedAt) >= 60 { offset = 0 }
            }
        }
        .accessibilityIdentifier("time-calendar")
    }

    private func header(_ grid: MonthGrid) -> some View {
        HStack(spacing: 0) {
            Button { if offset != 0 { browse(0) } } label: {
                ViewThatFits(in: .horizontal) {
                    Text(monthName(grid, wide: true))
                    Text(monthName(grid, wide: false))
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(offset == 0 ? AnyShapeStyle(.primary) : AnyShapeStyle(look.accentColor))
                .lineLimit(1)
                .contentShape(Rectangle().inset(by: -10))
            }
            .padding(.leading, 6)
            Spacer(minLength: 4)
            if space.size.width >= 200 {
                Text(L("Week \(grid.weekNumber)")).font(.caption).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
            }
            chevron("chevron.backward", to: offset - 1).accessibilityLabel("Previous month")
            chevron("chevron.forward", to: offset + 1).accessibilityLabel("Next month")
        }
        .buttonStyle(.plain)
    }

    private func chevron(_ symbol: String, to month: Int) -> some View {
        Button { browse(month) } label: {
            Image(systemName: symbol)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(look.accentColor)
                .frame(width: 28, height: 20)
                .contentShape(Rectangle().inset(by: -10))
        }
    }

    private func days(_ grid: MonthGrid) -> some View {
        let symbols = { var c = Calendar.current; c.locale = Localization.locale; return c.veryShortStandaloneWeekdaySymbols }()
        return Grid(horizontalSpacing: 0, verticalSpacing: 0) {
            GridRow {
                ForEach(grid.weekdays, id: \.self) { day in
                    Text(symbols[day]).fontWeight(.semibold).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            ForEach(0..<(grid.days.count / 7), id: \.self) { row in
                GridRow {
                    ForEach(0..<7, id: \.self) { col in day(grid.days[row * 7 + col]) }
                }
            }
        }
        .font(space.size.height < 200 ? .caption : .subheadline)
        .minimumScaleFactor(0.8)
    }

    private func day(_ day: MonthGrid.Day) -> some View {
        Text(verbatim: "\(day.number)")
            .monospacedDigit()
            .fontWeight(day.isToday ? .semibold : .regular)
            .foregroundStyle(day.isToday ? AnyShapeStyle(look.onAccent) : !day.inMonth ? AnyShapeStyle(.tertiary)
                             : day.isWeekend ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Larger than its row in a small card, where the rows are as tall as their text.
            .background { if day.isToday { Circle().fill(look.accentColor).frame(minWidth: 21, minHeight: 21).frame(maxWidth: 34, maxHeight: 34) } }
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
    @Environment(\.panelLook) private var look
    @Environment(\.widgetSpace) private var space

    var body: some View {
        let firstDay = context.clockSettings.weekStart.firstDay()
        TimelineView(.everyMinute) { timeline in
            let p = TimeProgress(now: timeline.date, firstDay: firstDay)
            if space.size.width < 165 {
                VStack(spacing: 3) { bars(p) }
            } else {
                ViewThatFits(in: .vertical) {
                    VStack(alignment: .leading, spacing: 10) {
                        header
                        rows(p, oneLine: false)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        header
                        rows(p, oneLine: true)
                    }
                    VStack(spacing: 0) { rows(p, oneLine: true) }
                }
            }
        }
        .widgetInsets()
        .accessibilityIdentifier("time-progress")
    }

    private var header: some View { WidgetHeader(title: L("Time"), symbol: "hourglass", tint: look.accentColor) }

    private func rows(_ p: TimeProgress, oneLine: Bool) -> some View {
        ForEach(shares(p), id: \.name) { row in
            MeterRow(title: row.name, value: row.text, fraction: row.share, tint: look.accentColor, oneLine: oneLine)
                .frame(maxHeight: .infinity)
        }
    }

    /// In a narrow card the name and the share stand on their bar.
    private func bars(_ p: TimeProgress) -> some View {
        ForEach(shares(p), id: \.name) { row in
            HStack(spacing: 2) {
                Text(row.name).fontWeight(.medium)
                Spacer(minLength: 0)
                Text(row.text).monospacedDigit().foregroundStyle(.secondary)
            }
            .font(.caption)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 7)
            .frame(maxHeight: .infinity)
            .background {
                GeometryReader { geo in
                    Color(.quaternarySystemFill)
                    look.accentColor.opacity(0.28).frame(width: geo.size.width * min(max(row.share, 0), 1))
                }
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            }
            .accessibilityElement(children: .combine)
        }
    }

    private func shares(_ p: TimeProgress) -> [(name: String, share: Double, text: String)] {
        [(L("Day"), p.day, 0), (L("Week"), p.week, 0), (L("Month"), p.month, 0), (L("Year"), p.year, 1)].map { name, share, digits in
            (name, share, (share * 100).formatted(.number.precision(.fractionLength(digits))) + "%")
        }
    }
}

/// Countdown (`countdown`): days and hours (then minutes and seconds) to a date; `+` once it has passed.
struct CountdownWidget: View {
    let context: WidgetContext
    @Environment(\.panelLook) private var look
    @Environment(\.widgetSpace) private var space

    var body: some View {
        let target = Countdown.target(context.options["target"]?.stringValue)
        let twelve = context.twelveHour
        let title = context.optionText("label") ?? L("Countdown")
        TimelineView(.periodic(from: .now, by: look.refreshInterval)) { timeline in
            Group {
                if let target {
                    let value = Countdown.text(to: target, now: timeline.date)
                    let number = FittedText(text: value.text, styles: space.isCompact ? [.title, .title3, .headline, .footnote]
                                            : [.largeTitle, .title, .title2, .title3], singleLine: true)
                        .monospacedDigit()
                        .foregroundStyle(value.past ? .secondary : .primary)
                    ViewThatFits(in: .vertical) {
                        VStack(alignment: .leading, spacing: 2) {
                            header(title)
                            Spacer(minLength: 0)
                            number.fixedSize(horizontal: false, vertical: true)
                            Text(target.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year().locale(Localization.locale)) + ", "
                                 + ClockFace.short(target, twelveHour: twelve))
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 6) {
                                Text(title).font(.footnote).foregroundStyle(.secondary)
                                Spacer(minLength: 0)
                                Text(value.text).font(.headline)
                            }
                            Text(value.text).font(.title3.weight(.semibold)).minimumScaleFactor(0.6)
                        }
                        .monospacedDigit()
                        .lineLimit(1)
                        .frame(maxHeight: .infinity)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        if !space.isCompact { header(title) }
                        WidgetMessage(text: L("Set a date as YYYY-MM-DD HH:MM"), symbol: "calendar.badge.exclamationmark")
                    }
                }
            }
            .widgetInsets()
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("time-countdown")
    }

    private func header(_ title: String) -> some View { WidgetHeader(title: title, symbol: "calendar", tint: .red) }
}

/// Prayer times (`prayer-times`): the five prayers for today, calculated on the phone from the widget's or the
/// computer's weather location, with the next one and a countdown to it.
struct PrayerTimesWidget: View {
    let context: WidgetContext
    @Environment(\.panelLook) private var look
    @Environment(\.widgetSpace) private var space

    var body: some View {
        let options = PrayerTimes.Options(options: context.options)
        let location = PrayerTimes.location(options: context.options, weather: context.session.config?.config["weather"])
        let twelve = context.twelveHour
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            VStack(alignment: .leading, spacing: space.isCompact ? 4 : 8) {
                WidgetHeader(title: L("Prayer times"), symbol: "moon.stars.fill", tint: .indigo,
                             note: space.size.width >= 220 ? location.label : "", shrinks: true)
                if let lat = location.latitude, let lon = location.longitude,
                   let next = PrayerTimes.next(after: timeline.date, latitude: lat, longitude: lon, options: options) {
                    let layout = space.isWide && space.size.width >= 230 ? AnyLayout(HStackLayout(alignment: .top, spacing: 16))
                        : AnyLayout(VStackLayout(alignment: .leading, spacing: space.isCompact ? 4 : 8))
                    layout {
                        upcoming(next, now: timeline.date)
                        times(next, options: options, twelve: twelve)
                    }
                } else {
                    WidgetMessage(text: location.invalid ? L("Invalid coordinates in Weather or widget options")
                                  : L("Set a location in Weather or widget options"), symbol: "location.slash")
                }
            }
            .widgetInsets()
        }
        .accessibilityIdentifier("time-prayer-times")
    }

    /// The next prayer: beside the list in a wide card, on one line above it otherwise.
    private func upcoming(_ next: PrayerTimes.Next, now: Date) -> some View {
        let column = space.isWide && space.size.width >= 230
        let layout = column ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
        return VStack(alignment: .leading, spacing: 2) {
            layout {
                Text(next.prayer.name).font(column ? .headline : .subheadline.weight(.semibold))
                if !column { Spacer(minLength: 4) }
                Text(PrayerTimes.countdown(next.time.timeIntervalSince(now)))
                    .font(column ? .title3.weight(.semibold) : .subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(look.accentColor)
                    .minimumScaleFactor(0.6)
            }
            .lineLimit(1)
            if next.today.estimated {
                Text("Estimated (polar day/night)").font(.caption).foregroundStyle(.orange).lineLimit(2)
            }
        }
        .frame(maxWidth: column ? .infinity : nil, alignment: .leading)
    }

    private func times(_ next: PrayerTimes.Next, options: PrayerTimes.Options, twelve: Bool) -> some View {
        let keys: [PrayerTimes.Prayer] = options.showSunrise ? PrayerTimes.Prayer.allCases : PrayerTimes.Prayer.five
        return WidgetRows(data: IndexedRow.rows(keys), spacing: space.size.height < 200 ? 3 : 10, scrolls: true) { row in
            let key = row.value
            let time = next.today.times[key]!
            let current = !next.onLaterDay && key == next.prayer && time == next.time
            HStack {
                Text(key.name)
                Spacer(minLength: 4)
                Text((next.today.estimated ? "~" : "") + ClockFace.short(time, twelveHour: twelve)).monospacedDigit()
            }
            .font(space.size.height < 200 ? .footnote : .subheadline)
            .fontWeight(current ? .semibold : .regular)
            .foregroundStyle(current ? AnyShapeStyle(look.accentColor) : key == .sunrise ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
            .lineLimit(1)
        }
    }
}
