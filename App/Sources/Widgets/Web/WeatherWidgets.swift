import DeskPanelKit
import SwiftUI

// Weather & sky (S11): the phone asks Open-Meteo itself for the place the computer set (`config.weather`), only while
// one of these widgets (or a Custom HTML widget) is on screen. Moon needs no service.

/// The forecast's state as these widgets say it.
@MainActor private func weatherMissing(_ feed: WebFeed<WeatherReport>) -> String {
    feed.isLoading ? L("Loading…") : L("Weather unavailable")
}

/// Weather (`weather`): now, the day's range and how it feels; humidity when the widget asks for it.
struct WeatherWidget: View {
    let context: WidgetContext

    var body: some View {
        let feed = context.weatherFeed
        let place = context.weatherPlace
        let now = feed.value.flatMap { WeatherNow(forecast: $0.forecast, place: place, humidity: context.options["humidity"]?.boolValue == true) }
        ViewThatFits(in: .vertical) {
            content(now, feed: feed, compact: false)
            content(now, feed: feed, compact: true)
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .watching([feed])
        .accessibilityElement(children: .combine)
        .refreshesWeather(context)
        .accessibilityIdentifier("web-weather")
    }

    @ViewBuilder
    private func content(_ now: WeatherNow?, feed: WebFeed<WeatherReport>, compact: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: now?.symbol ?? "thermometer.medium")
                .symbolRenderingMode(.hierarchical)
                .font(.system(size: compact ? 26 : 44))
            Text(now?.temperature ?? "--°")
                .font(.system(size: compact ? 30 : 52, weight: .semibold, design: .rounded).monospacedDigit())
                .lineLimit(1).minimumScaleFactor(0.5)
            VStack(alignment: .leading, spacing: 2) {
                Text(now?.description ?? weatherMissing(feed)).font(compact ? .caption : .headline).lineLimit(2)
                if let range = now?.range, !range.isEmpty {
                    Text(range).font(compact ? .caption2 : .subheadline).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            .minimumScaleFactor(0.7)
            Spacer(minLength: 0)
        }
    }
}

/// Forecast (`forecast`): the next hours (or days), as many columns as fit; stacked rows in a tall widget.
struct ForecastWidget: View {
    let context: WidgetContext

    var body: some View {
        let feed = context.weatherFeed
        let place = context.weatherPlace
        let daily = context.options["mode"]?.stringValue == "daily"
        VStack(alignment: .leading, spacing: 6) {
            WebTitle(text: daily ? L("7-day forecast") : L("Next hours"), trailing: feed.value == nil ? nil : place.city)
            GeometryReader { geometry in
                let size = geometry.size
                if let report = feed.value {
                    let count = ForecastLayout.count(daily: daily, width: size.width + 16, height: size.height + 30)
                    let cells = daily ? ForecastLayout.daily(report.forecast, place: place, count: count)
                        : ForecastLayout.hourly(report.forecast, place: place, count: count)
                    if ForecastLayout.vertical(width: size.width + 16, height: size.height + 30) {
                        VStack(spacing: 0) {
                            ForEach(cells) { cell in
                                HStack {
                                    Text(cell.label).font(.caption.weight(.semibold)).frame(width: 52, alignment: .leading)
                                    Image(systemName: cell.symbol).symbolRenderingMode(.hierarchical)
                                    Spacer()
                                    rain(cell)
                                    temperatures(cell)
                                }
                                .frame(maxHeight: .infinity)
                            }
                        }
                    } else {
                        HStack(spacing: 0) {
                            ForEach(cells) { cell in
                                VStack(spacing: 4) {
                                    Text(cell.label).font(.caption.weight(.semibold)).lineLimit(1)
                                    Image(systemName: cell.symbol).symbolRenderingMode(.hierarchical).font(.title3)
                                        .frame(maxHeight: .infinity)
                                    temperatures(cell)
                                    rain(cell)
                                }
                                .frame(maxWidth: .infinity)
                            }
                        }
                    }
                } else {
                    WebEmpty(text: weatherMissing(feed))
                }
            }
        }
        .padding(10)
        .watching([feed])
        .refreshesWeather(context)
        .accessibilityIdentifier("web-forecast")
    }

    private func temperatures(_ cell: ForecastCell) -> some View {
        HStack(spacing: 2) {
            Text(verbatim: "\(cell.high)°").font(.callout.weight(.semibold).monospacedDigit())
            if let low = cell.low { Text(verbatim: "\(low)°").font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }

    @ViewBuilder
    private func rain(_ cell: ForecastCell) -> some View {
        Text(cell.rain.map { "\($0)%" } ?? " ")
            .font(.caption2.monospacedDigit()).foregroundStyle(.cyan).lineLimit(1)
    }
}

/// Sun & moon (`sun`): the sun along its arc today, sunrise and sunset, daylight left, UV, and the moon's phase.
struct SunWidget: View {
    let context: WidgetContext

    var body: some View {
        let feed = context.weatherFeed
        TimelineView(.everyMinute) { timeline in
            let now = timeline.date
            let sun = feed.value.flatMap { SunDay(forecast: $0.forecast) }
            VStack(spacing: 4) {
                WebTitle(text: L("Sun & moon"), trailing: sun?.summary)
                SunArc(fraction: sun?.fraction(at: now), night: sun?.isNight(at: now) ?? false)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                HStack {
                    Text(sun.map { "↑ " + $0.rise.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: Localization.locale)) } ?? "")
                    Spacer()
                    Text(sun?.status(at: now) ?? (feed.isLoading ? L("Loading…") : L("Weather unavailable")))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(sun.map { $0.set.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: Localization.locale)) + " ↓" } ?? "")
                }
                .font(.caption.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
                if sun != nil {
                    let moon = MoonPhase(at: now)
                    HStack(spacing: 6) {
                        MoonDisc(phase: moon).frame(width: 14, height: 14)
                        Text(verbatim: "\(moon.name) · \(moon.percentLit)%").font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(10)
        }
        .watching([feed])
        .accessibilityElement(children: .combine)
        .refreshesWeather(context)
        .accessibilityIdentifier("web-sun")
    }
}

/// The day's arc with the sun on it.
private struct SunArc: View {
    let fraction: Double?
    let night: Bool

    var body: some View {
        Canvas { canvas, size in
            let inset: CGFloat = 8
            let rx = (size.width - inset * 2) / 2, ry = max(4, size.height - inset * 2)
            let center = CGPoint(x: size.width / 2, y: size.height - inset)
            func point(_ f: Double) -> CGPoint {
                let angle = Double.pi * (1 - f)
                return CGPoint(x: center.x + rx * CGFloat(cos(angle)), y: center.y - ry * CGFloat(sin(angle)))
            }
            var arc = Path()
            for i in 0...60 { let p = point(Double(i) / 60); i == 0 ? arc.move(to: p) : arc.addLine(to: p) }
            canvas.stroke(arc, with: .color(.secondary.opacity(0.35)), style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [4, 5]))
            var horizon = Path()
            horizon.move(to: CGPoint(x: 0, y: center.y))
            horizon.addLine(to: CGPoint(x: size.width, y: center.y))
            canvas.stroke(horizon, with: .color(.secondary.opacity(0.5)), lineWidth: 1)
            guard let fraction else { return }
            var done = Path()
            let steps = max(1, Int(60 * fraction))
            for i in 0...steps { let p = point(fraction * Double(i) / Double(steps)); i == 0 ? done.move(to: p) : done.addLine(to: p) }
            canvas.stroke(done, with: .color(.orange), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            if !night {
                let sun = point(fraction)
                canvas.fill(Path(ellipseIn: CGRect(x: sun.x - 7, y: sun.y - 7, width: 14, height: 14)), with: .color(.yellow))
            }
        }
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

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            let moon = MoonPhase(at: timeline.date)
            HStack(spacing: 12) {
                MoonDisc(phase: moon).aspectRatio(1, contentMode: .fit)
                VStack(alignment: .leading, spacing: 4) {
                    WebTitle(text: L("Moon"))
                    Text(moon.name).font(.headline).lineLimit(1)
                    Text(L("\(moon.percentLit)% lit")).font(.subheadline).foregroundStyle(.secondary)
                    Text(moon.next).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                .minimumScaleFactor(0.7)
                Spacer(minLength: 0)
            }
            .padding(10)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("web-moon")
    }
}

/// Air quality (`air`): the European air quality index and its pollutants at the weather place, every 30 minutes.
struct AirQualityWidget: View {
    let context: WidgetContext

    var body: some View {
        let place = context.weatherPlace
        let feed = AirQuality.feed(host: context.connection.id, place: place)
        let air = feed.value
        let color = air?.band.map { WebColors.hex($0.color) } ?? .secondary
        VStack(alignment: .leading, spacing: 6) {
            WebTitle(text: L("Air quality"), trailing: place.city)
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(air?.index.map(String.init) ?? "—")
                    .font(.system(size: 40, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(color)
                Text(air?.band.map { L("\($0.name) · European AQI") } ?? (feed.isLoading ? L("Loading…") : L("Unavailable")))
                    .font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            }
            .minimumScaleFactor(0.6)
            if let chips = air?.chips, !chips.isEmpty {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) { chipViews(chips) }
                    HStack(spacing: 6) { chipViews(Array(chips.prefix(2))) }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .watching([feed])
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("web-air")
    }

    private func chipViews(_ chips: [String]) -> some View {
        ForEach(chips, id: \.self) { chip in
            Text(chip).font(.caption2.monospacedDigit()).lineLimit(1)
                .padding(.horizontal, 6).padding(.vertical, 3)
                .background(Capsule().fill(.secondary.opacity(0.15)))
        }
    }
}
