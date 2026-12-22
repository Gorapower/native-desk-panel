import DeskPanelKit
import SwiftUI

// Weather & sky (S11): the phone asks Open-Meteo itself for the place the computer set (`config.weather`), only while
// one of these widgets (or a Custom HTML widget) is on screen. Moon needs no service.

/// The forecast's state as these widgets say it.
@MainActor private func weatherMissing(_ feed: WebFeed<WeatherReport>) -> String {
    feed.isLoading ? L("Loading…") : L("Weather unavailable")
}

/// A clock time in the app's language.
private func clockTime(_ date: Date) -> String {
    date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: Localization.locale))
}

/// Weather (`weather`): now, the day's range and how it feels; humidity when the widget asks for it.
struct WeatherWidget: View {
    let context: WidgetContext
    @Environment(\.widgetSpace) private var space

    var body: some View {
        let feed = context.weatherFeed
        let place = context.weatherPlace
        let now = feed.value.flatMap { WeatherNow(forecast: $0.forecast, place: place, humidity: context.options["humidity"]?.boolValue == true) }
        Group {
            if let now, let current = feed.value?.forecast.current {
                let condition = WeatherCondition.of(current.code).text
                if space.size.height >= 150 {
                    tall(now, condition: condition, city: place.city)
                } else if space.size.width < 240 {
                    ViewThatFits(in: .vertical) {
                        narrow(now, condition: condition, city: place.city)
                        narrow(now, condition: condition, city: nil)
                        line(now, condition: condition)
                    }
                } else {
                    ViewThatFits(in: .vertical) {
                        short(now, condition: condition, city: place.city, large: true)
                        short(now, condition: condition, city: place.city)
                        line(now, condition: condition)
                    }
                }
            } else if space.size.height < 70 {
                HStack(spacing: 6) {
                    Image(systemName: "thermometer.medium").foregroundStyle(.secondary)
                    Text(weatherMissing(feed)).font(.caption).foregroundStyle(.secondary).lineLimit(2).minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                WidgetMessage(text: weatherMissing(feed), symbol: "cloud.slash", isLoading: feed.isLoading)
            }
        }
        .widgetInsets()
        .watching([feed])
        .accessibilityElement(children: .combine)
        .refreshesWeather(context)
        .accessibilityIdentifier("web-weather")
    }

    /// The city and the temperature above, the sky and the day below, as on the Home Screen.
    private func tall(_ now: WeatherNow, condition: String, city: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(city).font(.headline).lineLimit(1)
            temperature(now, .largeTitle)
            Spacer(minLength: 0)
            WeatherSymbol(name: now.symbol).font(.title2).padding(.bottom, 2)
            Text(condition).font(.subheadline.weight(.semibold)).lineLimit(1)
            Text(now.range).font(.footnote).foregroundStyle(.secondary).lineLimit(2).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func short(_ now: WeatherNow, condition: String, city: String, large: Bool = false) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                Text(city).font(.footnote.weight(.semibold)).lineLimit(1)
                HStack(spacing: 6) {
                    temperature(now, large ? .largeTitle : .title)
                    WeatherSymbol(name: now.symbol).font(large ? .title : .title3)
                }
            }
            .layoutPriority(1)
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 2) {
                Text(condition).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(now.range).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
            }
            .multilineTextAlignment(.trailing)
            .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    /// A short card with no room beside the temperature: the day's range under it.
    private func narrow(_ now: WeatherNow, condition: String, city: String?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let city { Text(city).font(.footnote.weight(.semibold)).lineLimit(1) }
            HStack(spacing: 6) {
                let named = space.size.width >= 165
                temperature(now, .title2).accessibilityLabel(Text(verbatim: named ? now.temperature : "\(now.temperature), \(condition)"))
                WeatherSymbol(name: now.symbol).font(.title3)
                if named { Text(condition).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7) }
            }
            Text(now.range).font(.caption).foregroundStyle(.secondary).lineLimit(2, reservesSpace: true).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    /// One row: as much as its width holds.
    private func line(_ now: WeatherNow, condition: String) -> some View {
        HStack(spacing: 8) {
            WeatherSymbol(name: now.symbol).font(.title3)
            temperature(now, .title3)
            if space.size.width >= 150 {
                Text(condition).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            if space.size.width >= 330 { Text(now.range).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
        }
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .ignore) // says what the row has no room for
        .accessibilityLabel(Text(verbatim: "\(now.temperature), \(now.description), \(now.range)"))
    }

    private func temperature(_ now: WeatherNow, _ style: Font.TextStyle) -> some View {
        Text(now.temperature).font(.system(style, weight: .semibold)).monospacedDigit().lineLimit(1).fixedSize()
    }
}

/// Forecast (`forecast`): the next hours (or days), as many columns as fit; stacked rows in a tall widget.
struct ForecastWidget: View {
    let context: WidgetContext
    @Environment(\.widgetSpace) private var space
    @ScaledMetric(relativeTo: .subheadline) private var labelWidth: CGFloat = 48
    @ScaledMetric(relativeTo: .subheadline) private var degreeWidth: CGFloat = 32

    var body: some View {
        let feed = context.weatherFeed
        let place = context.weatherPlace
        let daily = context.options["mode"]?.stringValue == "daily"
        VStack(alignment: .leading, spacing: space.isCompact ? 4 : 10) {
            WidgetHeader(title: daily ? L("7-day forecast") : L("Next hours"), symbol: daily ? "calendar" : "clock", tint: .blue,
                         note: feed.value == nil || space.size.width < 220 ? "" : place.city)
            if let report = feed.value {
                GeometryReader { geometry in
                    let size = geometry.size
                    let count = ForecastLayout.count(daily: daily, width: size.width + 16, height: size.height + 30)
                    let cells = daily ? ForecastLayout.daily(report.forecast, place: place, count: count)
                        : ForecastLayout.hourly(report.forecast, place: place, count: count)
                    if ForecastLayout.vertical(width: size.width + 16, height: size.height + 30) {
                        rows(cells, width: size.width)
                    } else {
                        ViewThatFits(in: .vertical) {
                            columns(cells, stacked: true, rain: true)
                            columns(cells, stacked: false, rain: true)
                            columns(cells, stacked: false, rain: false)
                        }
                        .frame(width: size.width, height: size.height)
                    }
                }
            } else {
                WidgetMessage(text: weatherMissing(feed), symbol: "cloud.slash", isLoading: feed.isLoading)
            }
        }
        .widgetInsets()
        .watching([feed])
        .refreshesWeather(context)
        .accessibilityIdentifier("web-forecast")
    }

    /// `stacked` puts the day's low under its high.
    private func columns(_ cells: [ForecastCell], stacked: Bool, rain: Bool) -> some View {
        HStack(spacing: 0) {
            ForEach(cells) { cell in
                VStack(spacing: 4) {
                    Text(cell.label).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    WeatherSymbol(name: cell.symbol).font(.title3).frame(minHeight: 22, maxHeight: 44)
                    let layout = stacked ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 3))
                    layout {
                        Text(verbatim: "\(cell.high)°").font(.subheadline.weight(.semibold))
                        if let low = cell.low {
                            Text(verbatim: "\(low)°").font(stacked ? .subheadline : .caption).foregroundStyle(.secondary)
                        }
                    }
                    if rain, cells.contains(where: { $0.rain != nil }) {
                        Text(cell.rain.map { "\($0)%" } ?? " ").font(.caption.weight(.medium)).foregroundStyle(.blue)
                    }
                }
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
            }
        }
    }

    /// One row per hour, or per day with its low and high on the week's scale.
    private func rows(_ cells: [ForecastCell], width: CGFloat) -> some View {
        let low = cells.compactMap(\.low).min() ?? 0
        let span = max(1, (cells.map(\.high).max() ?? 1) - low)
        return VStack(spacing: 0) {
            ForEach(cells) { cell in
                HStack(spacing: 6) {
                    Text(cell.label).fontWeight(.medium).frame(width: labelWidth, alignment: .leading)
                    WeatherSymbol(name: cell.symbol).frame(width: 28)
                    if width >= 150 {
                        Text(cell.rain.map { "\($0)%" } ?? "").font(.caption.weight(.medium)).foregroundStyle(.blue)
                            .frame(width: degreeWidth, alignment: .leading)
                    }
                    if let cellLow = cell.low {
                        Spacer(minLength: 0)
                        Text(verbatim: "\(cellLow)°").foregroundStyle(.secondary).frame(width: degreeWidth, alignment: .trailing)
                        if width >= 240 {
                            RangeBar(from: Double(cellLow - low) / Double(span), to: Double(cell.high - low) / Double(span))
                        }
                    } else {
                        Spacer(minLength: 0)
                    }
                    Text(verbatim: "\(cell.high)°").fontWeight(.semibold).frame(width: degreeWidth, alignment: .trailing)
                }
                .font(.subheadline)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxHeight: .infinity)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// A day's temperatures on the week's scale.
private struct RangeBar: View {
    let from: Double
    let to: Double

    var body: some View {
        GeometryReader { geometry in
            Capsule().fill(.quaternary)
            Capsule().fill(.orange)
                .frame(width: max(5, geometry.size.width * (to - from)))
                .offset(x: min(geometry.size.width * from, geometry.size.width - 5))
        }
        .frame(height: 5)
        .frame(minWidth: 40, maxWidth: .infinity)
        .accessibilityHidden(true)
    }
}

/// Sun & moon (`sun`): the sun along its arc today, sunrise and sunset, daylight left, UV, and the moon's phase.
struct SunWidget: View {
    let context: WidgetContext
    @Environment(\.widgetSpace) private var space

    var body: some View {
        let feed = context.weatherFeed
        TimelineView(.everyMinute) { timeline in
            let now = timeline.date
            let sun = feed.value.flatMap { SunDay(forecast: $0.forecast) }
            VStack(alignment: .leading, spacing: space.isCompact ? 4 : 8) {
                WidgetHeader(title: L("Sun & moon"), symbol: "sun.max.fill", tint: .orange,
                             note: space.size.width >= 240 ? sun?.summary ?? "" : "")
                if let sun {
                    SunArc(fraction: sun.fraction(at: now), night: sun.isNight(at: now))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    HStack(spacing: 6) {
                        Label(clockTime(sun.rise), systemImage: "sunrise.fill")
                        Spacer(minLength: 0)
                        if space.size.width >= 260 {
                            Text(sun.status(at: now)).foregroundStyle(.secondary)
                            Spacer(minLength: 0)
                        }
                        Label(clockTime(sun.set), systemImage: "sunset.fill")
                    }
                    .labelStyle(TightLabel())
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    if space.size.height >= 150 {
                        if space.size.width < 260 { Text(sun.status(at: now)).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                        let moon = MoonPhase(at: now)
                        HStack(spacing: 6) {
                            MoonDisc(phase: moon).frame(width: 16, height: 16)
                            Text(verbatim: "\(moon.name) · \(moon.percentLit)%").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                } else {
                    WidgetMessage(text: weatherMissing(feed), symbol: "cloud.slash", isLoading: feed.isLoading)
                }
            }
            .widgetInsets()
        }
        .watching([feed])
        .accessibilityElement(children: .combine)
        .refreshesWeather(context)
        .accessibilityIdentifier("web-sun")
    }
}

/// An orange symbol close to its text.
private struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon.foregroundStyle(.orange)
            configuration.title
        }
    }
}

/// The day's arc with the sun on it.
private struct SunArc: View {
    let fraction: Double
    let night: Bool

    var body: some View {
        Canvas { canvas, size in
            let inset: CGFloat = 8
            let rx = (size.width - inset * 2) / 2, ry = max(4, size.height - inset * 2)
            let center = CGPoint(x: size.width / 2, y: size.height - inset)
            func arc(to end: Double) -> Path {
                var path = Path()
                for i in 0...60 {
                    let angle = Double.pi * (1 - end * Double(i) / 60)
                    let point = CGPoint(x: center.x + rx * CGFloat(cos(angle)), y: center.y - ry * CGFloat(sin(angle)))
                    i == 0 ? path.move(to: point) : path.addLine(to: point)
                }
                return path
            }
            var horizon = Path()
            horizon.move(to: CGPoint(x: 0, y: center.y))
            horizon.addLine(to: CGPoint(x: size.width, y: center.y))
            canvas.stroke(horizon, with: .color(Color(.separator)), lineWidth: 1)
            let style = StrokeStyle(lineWidth: 4, lineCap: .round)
            canvas.stroke(arc(to: 1), with: .color(.orange.opacity(0.2)), style: style)
            let done = arc(to: fraction)
            canvas.stroke(done, with: .color(.orange), style: style)
            if !night, let sun = done.currentPoint {
                canvas.fill(Path(ellipseIn: CGRect(x: sun.x - 7, y: sun.y - 7, width: 14, height: 14)), with: .color(.orange))
                canvas.fill(Path(ellipseIn: CGRect(x: sun.x - 4, y: sun.y - 4, width: 8, height: 8)), with: .color(.yellow))
            }
        }
        // The day runs from left to right, as the times under it do.
        .flipsForRightToLeftLayoutDirection(true)
        .accessibilityHidden(true)
    }
}

/// The moon drawn to its phase.
struct MoonDisc: View {
    let phase: MoonPhase

    var body: some View {
        Canvas { canvas, size in
            let side = min(size.width, size.height)
            let origin = CGPoint(x: (size.width - side) / 2, y: (size.height - side) / 2)
            let disc = CGRect(x: origin.x + side * 0.06, y: origin.y + side * 0.06, width: side * 0.88, height: side * 0.88)
            canvas.fill(Path(ellipseIn: disc), with: .color(Color(white: 0.35)))
            var lit = Path()
            for (i, p) in phase.litOutline().enumerated() {
                let point = CGPoint(x: origin.x + side * p.x, y: origin.y + side * p.y)
                i == 0 ? lit.move(to: point) : lit.addLine(to: point)
            }
            lit.closeSubpath()
            canvas.fill(lit, with: .color(Color(red: 0.98, green: 0.95, blue: 0.82)))
            canvas.stroke(Path(ellipseIn: disc), with: .color(Color(white: 0.55)), lineWidth: max(1, side * 0.02))
        }
        .accessibilityHidden(true)
    }
}

/// Moon (`moon`): tonight's moon, how much is lit and the next full or new moon.
struct MoonWidget: View {
    let context: WidgetContext
    @Environment(\.widgetSpace) private var space

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            let moon = MoonPhase(at: timeline.date)
            let layout = space.isWide ? AnyLayout(HStackLayout(spacing: space.isCompact ? 12 : 20))
                : AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            layout {
                MoonDisc(phase: moon).aspectRatio(1, contentMode: .fit).frame(maxWidth: space.size.width * 0.42)
                VStack(alignment: .leading, spacing: 2) {
                    if space.size.height >= 150 { WidgetHeader(title: L("Moon"), symbol: "moon.fill", tint: .indigo).padding(.bottom, 4) }
                    Text(moon.name).font(space.isCompact ? .subheadline : .title3).fontWeight(.semibold).lineLimit(2)
                    Text(L("\(moon.percentLit)% lit")).font(space.isCompact ? .caption : .subheadline).foregroundStyle(.secondary).lineLimit(1)
                    Text(moon.next).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: .infinity)
            .widgetInsets()
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("web-moon")
    }
}

/// Air quality (`air`): the European air quality index and its pollutants at the weather place, every 30 minutes.
struct AirQualityWidget: View {
    let context: WidgetContext
    @Environment(\.widgetSpace) private var space

    var body: some View {
        let place = context.weatherPlace
        let feed = AirQuality.feed(host: context.connection.id, place: place)
        Group {
            if let air = feed.value, air.index != nil || !air.chips.isEmpty {
                // The pollutants may come without the index.
                let color = air.band.flatMap { RGBColor(hex: $0.color) }.map(Color.init) ?? .secondary
                let header = WidgetHeader(title: L("Air quality"), symbol: "aqi.medium", tint: color,
                                          note: space.size.width >= 220 ? place.city : "", shrinks: true)
                let index = air.index.map(String.init) ?? "—"
                let name = air.band?.name ?? L("Unavailable")
                let meter = MeterBar(fraction: Double(air.index ?? 0) / 100, tint: color)
                ViewThatFits(in: .vertical) {
                    VStack(alignment: .leading, spacing: 8) {
                        header
                        Spacer(minLength: 0)
                        WidgetValue(value: index)
                        meter
                        Text(air.band.map { L("\($0.name) · European AQI") } ?? name).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                        pollutants(air)
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        header
                        Spacer(minLength: 0)
                        WidgetValue(value: index, unit: name)
                        meter
                        pollutants(air)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        header
                        Spacer(minLength: 0)
                        WidgetValue(value: index, unit: name)
                        if air.chips.isEmpty { meter } else { pollutants(air) }
                    }
                    HStack(spacing: 8) {
                        Image(systemName: "aqi.medium").foregroundStyle(color).accessibilityHidden(true)
                        if air.index == nil, !air.chips.isEmpty { pollutants(air) } else { WidgetValue(value: index, unit: name, style: .title3) }
                        Spacer(minLength: 0)
                    }
                    .frame(maxHeight: .infinity)
                }
            } else {
                WidgetMessage(text: feed.isLoading ? L("Loading…") : L("Unavailable"), symbol: "aqi.medium", isLoading: feed.isLoading)
            }
        }
        .widgetInsets()
        .watching([feed])
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("web-air")
    }

    /// The pollutants on one line, as many as fit.
    private func pollutants(_ air: AirQuality) -> some View {
        ViewThatFits(in: .horizontal) {
            ForEach(Array(stride(from: air.chips.count, through: 1, by: -1)), id: \.self) { count in
                Text(air.chips.prefix(count).joined(separator: "  ·  ")).lineLimit(1)
            }
        }
        .font(.caption)
        .monospacedDigit()
        .foregroundStyle(.secondary)
    }
}
