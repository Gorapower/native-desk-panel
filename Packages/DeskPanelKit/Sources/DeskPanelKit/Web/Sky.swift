// Adapted from PhoneBox `android/app/src/main/assets/www/widgets/sky.js` (`moonPhase`, `moonLitPath`, `W.sun`,
// `AQI_BANDS`, `W.air`, `W.moon`) and `www/main.js` (`fmtDur`).
// Copyright (c) 2026 Ersin KOÇ. Licensed under the MIT License; see THIRD-PARTY-NOTICES.md.

import Foundation

/// The moon's phase at a moment, worked out on the phone (no service).
public struct MoonPhase: Equatable, Sendable {
    public static let synodicMonth = 29.530588853
    /// A new moon: 2000-01-06 18:14 UTC.
    static let epoch = Date(timeIntervalSince1970: 947_182_440)

    /// Days since the last new moon, 0 ..< 29.53.
    public var age: Double
    /// The lit fraction, 0…1.
    public var illumination: Double

    public init(at date: Date) {
        let syn = Self.synodicMonth
        let days = date.timeIntervalSince(Self.epoch) / 86_400
        age = (days.truncatingRemainder(dividingBy: syn) + syn).truncatingRemainder(dividingBy: syn)
        illumination = (1 - cos(2 * .pi * age / syn)) / 2
    }

    public static let names: [LocalizedText] = [LT("New moon"), LT("Waxing crescent"), LT("First quarter"),
                                                LT("Waxing gibbous"), LT("Full moon"), LT("Waning gibbous"),
                                                LT("Last quarter"), LT("Waning crescent")]

    public var name: String {
        let syn = Self.synodicMonth
        let index = Int(((age + syn / 16).truncatingRemainder(dividingBy: syn) / (syn / 8)).rounded(.down))
        return L(Self.names[min(max(index, 0), 7)])
    }

    public var percentLit: Int { Int((illumination * 100).rounded()) }
    public var waxing: Bool { age < Self.synodicMonth / 2 }

    /// "Full moon in 5 days", "New moon tomorrow", "Full moon tonight": the next of the two.
    public var next: String {
        let syn = Self.synodicMonth
        let target = waxing ? syn / 2 : syn
        let days = ((target - age).truncatingRemainder(dividingBy: syn) + syn).truncatingRemainder(dividingBy: syn)
        if days < 0.5 { return waxing ? L("Full moon tonight") : L("New moon tonight") }
        if days < 1.5 { return waxing ? L("Full moon tomorrow") : L("New moon tomorrow") }
        let count = Int(days.rounded())
        return waxing ? L("Full moon in \(count) days") : L("New moon in \(count) days")
    }

    /// The outline of the lit part in a unit box (0…1, y down, centre 0.5, radius `radius`): the limb on the lit side
    /// and the terminator, an ellipse, back. `steps` points per half.
    public func litOutline(radius: Double = 0.44, steps: Int = 32) -> [(x: Double, y: Double)] {
        let syn = Self.synodicMonth
        let rx = abs(cos(2 * .pi * age / syn)) * radius
        let gibbous = illumination > 0.5
        let side: Double = waxing ? 1 : -1 // the lit limb: right while waxing (northern sky)
        var points: [(x: Double, y: Double)] = []
        for i in 0...steps { // the limb, top to bottom
            let a = Double.pi * Double(i) / Double(steps)
            points.append((0.5 + side * radius * sin(a), 0.5 - radius * cos(a)))
        }
        // the terminator, bottom to top: on the dark side of the centre when gibbous, the lit side when a crescent
        let bulge = gibbous ? -side : side
        for i in 0...steps {
            let a = Double.pi * Double(i) / Double(steps)
            points.append((0.5 + bulge * rx * sin(a), 0.5 + radius * cos(a)))
        }
        return points
    }
}

/// Today's sun at the weather place, from the forecast.
public struct SunDay: Equatable, Sendable {
    public var rise: Date
    public var set: Date
    /// Seconds of daylight (Open-Meteo's, or set − rise).
    public var daylight: Double
    public var uvIndex: Double?

    public init?(forecast: WeatherForecast) {
        guard let daily = forecast.daily,
              let rise = forecast.date(daily.sunrise.first ?? nil), let set = forecast.date(daily.sunset.first ?? nil),
              set > rise else { return nil }
        self.rise = rise
        self.set = set
        daylight = (daily.daylight.first ?? nil) ?? set.timeIntervalSince(rise)
        uvIndex = daily.uvIndex.first ?? nil
    }

    /// How far along the arc the sun is, 0 at sunrise to 1 at sunset.
    public func fraction(at now: Date) -> Double {
        max(0, min(1, now.timeIntervalSince(rise) / set.timeIntervalSince(rise)))
    }

    public func isNight(at now: Date) -> Bool { now < rise || now > set }

    /// "rises in 2 h 5 min", "after sunset", "3 h 12 min of light left".
    public func status(at now: Date) -> String {
        if now < rise { return L("rises in \(SkyFormat.duration(rise.timeIntervalSince(now)))") }
        if now > set { return L("after sunset") }
        return L("\(SkyFormat.duration(set.timeIntervalSince(now))) of light left")
    }

    /// "Day 6 h 12 min · UV 1".
    public var summary: String {
        let day = SkyFormat.duration(daylight)
        return uvIndex.map { L("Day \(day) · UV \(Int($0.rounded()))") } ?? L("Day \(day)")
    }
}

public enum SkyFormat {
    /// "12 min", "2 h 5 min", "3 d 4 h".
    public static func duration(_ seconds: TimeInterval) -> String {
        let minutes = max(0, Int((seconds / 60).rounded()))
        if minutes < 60 { return L("\(minutes) min") }
        let hours = minutes / 60
        if hours < 24 { return L("\(hours) h \(minutes % 60) min") }
        return L("\(hours / 24) d \(hours % 24) h")
    }

    /// "just now", "5 min ago", "3 h ago", "2 d ago".
    public static func ago(_ date: Date, now: Date = Date()) -> String {
        let seconds = now.timeIntervalSince(date)
        if seconds < 60 { return L("just now") }
        let minutes = Int(seconds / 60)
        if minutes < 60 { return L("\(minutes) min ago") }
        let hours = minutes / 60
        if hours < 24 { return L("\(hours) h ago") }
        return L("\(hours / 24) d ago")
    }
}

/// Open-Meteo's air-quality answer.
public struct AirQuality: Decodable, Equatable, Sendable {
    public struct Current: Decodable, Equatable, Sendable {
        public var europeanAQI: Double?
        public var pm25: Double?
        public var pm10: Double?
        public var ozone: Double?
        public var nitrogenDioxide: Double?

        enum CodingKeys: String, CodingKey {
            case europeanAQI = "european_aqi", pm25 = "pm2_5", pm10, ozone, nitrogenDioxide = "nitrogen_dioxide"
        }
    }

    public var current: Current

    public struct Band: Equatable, Sendable {
        public var label: LocalizedText
        /// The band's name in the app's language.
        public var name: String { L(label) }
        /// `#rrggbb`.
        public var color: String
    }

    static let bands: [(limit: Double, band: Band)] = [
        (20, Band(label: LT("Good"), color: "#22c55e")), (40, Band(label: LT("Fair"), color: "#84cc16")),
        (60, Band(label: LT("Moderate"), color: "#eab308")), (80, Band(label: LT("Poor"), color: "#f97316")),
        (100, Band(label: LT("Very poor"), color: "#ef4444")), (.infinity, Band(label: LT("Extremely poor"), color: "#a855f7")),
    ]

    /// The index's band, or nil when there is no index.
    public var band: Band? {
        guard let aqi = current.europeanAQI, aqi.isFinite, aqi >= 0 else { return nil }
        return Self.bands.first { aqi <= $0.limit }?.band
    }

    public var index: Int? { band == nil ? nil : current.europeanAQI.map { Int($0.rounded()) } }

    /// The pollutants the answer has, as "PM2.5 12".
    public var chips: [String] {
        [("PM2.5", current.pm25), ("PM10", current.pm10), ("O₃", current.ozone), ("NO₂", current.nitrogenDioxide)]
            .compactMap { name, value in value.map { "\(name) \(Int($0.rounded()))" } }
    }

    /// The air at `place`, fetched by the phone every 30 minutes.
    @MainActor
    public static func feed(host: HostID, place: WeatherPlace) -> WebFeed<AirQuality> {
        let key = "air:\(place.latitude),\(place.longitude)"
        return WebFeeds.feed(host: host, key: key) {
            let url = place.airQualityURL
            return WebFeed(hostID: host, key: key, maxAge: 30 * 60) { fetcher in
                try await fetcher.json(url, as: AirQuality.self)
            }
        }
    }
}
