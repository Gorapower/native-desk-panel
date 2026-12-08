// Adapted from PhoneBox `android/app/src/main/assets/www/widgets/prayer-times.js` (PRAYER_METHODS, isRamadan,
// resolveLocation, computePrayerTimes, nextPrayer, formatCountdown).
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
// Changes: ported to Swift with an explicit time zone; the Islamic (Umm al-Qura) calendar comes from Foundation.
import Foundation

/// Offline astronomical calculation of the five daily prayer times (standard solar-position equations, no network).
public enum PrayerTimes {
    public struct Method: Equatable, Sendable {
        public var name: String
        public var fajr: Double
        public var isha: Double?
        /// Isha a fixed time after Maghrib (Umm al-Qura), minutes.
        public var ishaMinutes: Double?
        public var ishaRamadanMinutes: Double?
        /// Fixed minute adjustments (Diyanet).
        public var offsets: [Prayer: Double] = [:]
    }

    public enum Prayer: String, CaseIterable, Sendable {
        case fajr, sunrise, dhuhr, asr, maghrib, isha

        public var name: String {
            switch self {
            case .fajr: return L("Fajr")
            case .sunrise: return L("Sunrise")
            case .dhuhr: return L("Dhuhr")
            case .asr: return L("Asr")
            case .maghrib: return L("Maghrib")
            case .isha: return L("Isha")
            }
        }

        public static let five: [Prayer] = [.fajr, .dhuhr, .asr, .maghrib, .isha]
    }

    public static let methods: [String: Method] = [
        "mwl": Method(name: "Muslim World League", fajr: 18, isha: 17),
        "isna": Method(name: "ISNA", fajr: 15, isha: 15),
        "egypt": Method(name: "Egyptian General Authority", fajr: 19.5, isha: 17.5),
        "makkah": Method(name: "Umm al-Qura", fajr: 18.5, isha: nil, ishaMinutes: 90, ishaRamadanMinutes: 120),
        "diyanet": Method(name: "Diyanet", fajr: 18, isha: 17, offsets: [.sunrise: -7, .dhuhr: 5, .asr: 4, .maghrib: 7]),
        "karachi": Method(name: "Karachi", fajr: 18, isha: 18),
    ]

    public struct Options: Equatable, Sendable {
        public var method: String
        /// `hanafi` doubles the shadow length for Asr.
        public var hanafi: Bool
        /// `midnight`: the night's middle for high latitudes; otherwise the angle-based rule.
        public var midnightRule: Bool
        public var showSunrise: Bool

        public init(options o: JSONValue) {
            let m = o["method"]?.stringValue ?? "mwl"
            method = PrayerTimes.methods[m] != nil ? m : "mwl"
            hanafi = o["asr"]?.stringValue == "hanafi"
            midnightRule = o["highLat"]?.stringValue == "midnight"
            showSunrise = o["sunrise"]?.boolValue == true
        }
    }

    public struct Day: Equatable, Sendable {
        public var times: [Prayer: Date]
        /// Polar day or night: the sun never rises or sets, the times are estimates.
        public var estimated: Bool
    }

    public struct Location: Equatable, Sendable {
        public var latitude: Double?
        public var longitude: Double?
        public var label: String
        /// Coordinates were given but are not valid.
        public var invalid: Bool

        public var isSet: Bool { latitude != nil && longitude != nil }
    }

    /// The widget's own `lat`/`lon` when either is given (invalid ones fail rather than fall back), else the host's
    /// weather location (`weather.lat`, `weather.lon`, `weather.city`).
    public static func location(options o: JSONValue, weather w: JSONValue?) -> Location {
        func has(_ v: JSONValue?) -> Bool {
            switch v {
            case nil, .null?: return false
            case let .string(s)?: return !s.trimmingCharacters(in: .whitespaces).isEmpty
            default: return true
            }
        }
        func coord(_ v: JSONValue?, _ limit: Double) -> Double? {
            guard let d = v?.lenientDouble, d >= -limit, d <= limit else { return nil }
            return d
        }
        func label(_ lat: Double, _ lon: Double) -> String { String(format: "%.2f, %.2f", lat, lon) }
        if has(o["lat"]) || has(o["lon"]) {
            if let lat = coord(o["lat"], 90), let lon = coord(o["lon"], 180) {
                return Location(latitude: lat, longitude: lon, label: label(lat, lon), invalid: false)
            }
            return Location(latitude: nil, longitude: nil, label: "", invalid: true)
        }
        guard has(w?["lat"]) || has(w?["lon"]) else { return Location(latitude: nil, longitude: nil, label: "", invalid: false) }
        if let lat = coord(w?["lat"], 90), let lon = coord(w?["lon"], 180) {
            let city = w?["city"]?.stringValue?.trimmingCharacters(in: .whitespaces) ?? ""
            return Location(latitude: lat, longitude: lon, label: city.isEmpty ? label(lat, lon) : city, invalid: false)
        }
        return Location(latitude: nil, longitude: nil, label: "", invalid: true)
    }

    // MARK: - Calculation

    private static func sinD(_ d: Double) -> Double { sin(d * .pi / 180) }
    private static func cosD(_ d: Double) -> Double { cos(d * .pi / 180) }
    private static func tanD(_ d: Double) -> Double { tan(d * .pi / 180) }
    private static func asinD(_ x: Double) -> Double { asin(x) * 180 / .pi }
    private static func acosD(_ x: Double) -> Double { acos(x) * 180 / .pi }
    private static func atan2D(_ y: Double, _ x: Double) -> Double { atan2(y, x) * 180 / .pi }
    private static func acotD(_ x: Double) -> Double { atan(1 / x) * 180 / .pi }
    private static func fixAngle(_ a: Double) -> Double { a - 360 * (a / 360).rounded(.down) }
    private static func fixHour(_ h: Double) -> Double { h - 24 * (h / 24).rounded(.down) }

    static func julianDate(_ year: Int, _ month: Int, _ day: Int) -> Double {
        var y = Double(year), m = Double(month)
        if m <= 2 { y -= 1; m += 12 }
        let a = (y / 100).rounded(.down)
        let b = 2 - a + (a / 4).rounded(.down)
        return (365.25 * (y + 4716)).rounded(.down) + (30.6001 * (m + 1)).rounded(.down) + Double(day) + b - 1524.5
    }

    static func sunPosition(_ jd: Double) -> (decl: Double, eqt: Double) {
        let d = jd - 2451545.0
        let g = fixAngle(357.529 + 0.98560028 * d)
        let q = fixAngle(280.459 + 0.98564736 * d)
        let l = fixAngle(q + 1.915 * sinD(g) + 0.020 * sinD(2 * g))
        let e = 23.439 - 0.00000036 * d
        let ra = atan2D(cosD(e) * sinD(l), cosD(l)) / 15
        let decl = asinD(sinD(e) * sinD(l))
        return (decl, q / 15 - fixHour(ra))
    }

    static func isRamadan(year: Int, month: Int, day: Int, calendar: Calendar) -> Bool {
        guard let noon = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) else { return false }
        var hijri = Calendar(identifier: .islamicUmmAlQura)
        hijri.timeZone = calendar.timeZone
        return hijri.component(.month, from: noon) == 9
    }

    /// The times for the local calendar day of `date` at `(lat, lon)`, in `calendar`'s time zone.
    public static func compute(date: Date, latitude lat: Double, longitude lon: Double, options: Options,
                               calendar: Calendar = .current) -> Day {
        let method = methods[options.method] ?? methods["mwl"]!
        let asrFactor: Double = options.hanafi ? 2 : 1
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        let (y, m, d) = (c.year ?? 2000, c.month ?? 1, c.day ?? 1)
        let jd = julianDate(y, m, d) - lon / 360
        func midDay(_ t: Double) -> Double { fixHour(12 - sunPosition(jd + t).eqt) }
        func sunAngleTime(_ angle: Double, _ t: Double, ccw: Bool) -> Double {
            let decl = sunPosition(jd + t).decl
            let noon = midDay(t)
            let cosH = (-sinD(angle) - sinD(decl) * sinD(lat)) / (cosD(decl) * cosD(lat))
            if cosH < -1 || cosH > 1 { return .nan }
            let dt = acosD(cosH) / 15
            return noon + (ccw ? -dt : dt)
        }
        let fixedIsha: Double? = method.ishaMinutes.map { minutes in
            if let ramadan = method.ishaRamadanMinutes, isRamadan(year: y, month: m, day: d, calendar: calendar) { return ramadan }
            return minutes
        }
        struct T { var fajr, sunrise, dhuhr, asr, sunset, isha: Double }
        func pass(_ t: T) -> T {
            let dhuhr = midDay(t.dhuhr)
            let sunrise = sunAngleTime(0.833, t.sunrise, ccw: true)
            let sunset = sunAngleTime(0.833, t.sunset, ccw: false)
            let declAsr = sunPosition(jd + t.asr).decl
            let asr = sunAngleTime(-acotD(asrFactor + tanD(abs(lat - declAsr))), t.asr, ccw: false)
            let fajr = sunAngleTime(method.fajr, t.fajr, ccw: true)
            let isha = fixedIsha.map { sunset + $0 / 60 } ?? sunAngleTime(method.isha ?? 17, t.isha, ccw: false)
            return T(fajr: fajr, sunrise: sunrise, dhuhr: dhuhr, asr: asr, sunset: sunset, isha: isha)
        }
        func f(_ v: Double, _ d: Double) -> Double { v.isFinite ? v / 24 : d }
        var times = pass(T(fajr: 5 / 24, sunrise: 6 / 24, dhuhr: 12 / 24, asr: 13 / 24, sunset: 18 / 24, isha: 18 / 24))
        times = pass(T(fajr: f(times.fajr, 5 / 24), sunrise: f(times.sunrise, 6 / 24), dhuhr: f(times.dhuhr, 12 / 24),
                       asr: f(times.asr, 13 / 24), sunset: f(times.sunset, 18 / 24), isha: f(times.isha, 18 / 24)))
        let noon = times.dhuhr
        let estimated = !times.sunrise.isFinite || !times.sunset.isFinite
        if !times.sunrise.isFinite { times.sunrise = noon - 6 }
        if !times.sunset.isFinite { times.sunset = noon + 6 }
        if !times.asr.isFinite { times.asr = (noon + times.sunset) / 2 }
        func portion(_ angle: Double) -> Double { options.midnightRule ? 0.5 : angle / 60 }
        let night = fixHour(times.sunrise - times.sunset)
        let fajrLimit = portion(method.fajr) * night
        if !times.fajr.isFinite || fixHour(times.sunrise - times.fajr) > fajrLimit { times.fajr = times.sunrise - fajrLimit }
        if let fixedIsha {
            times.isha = times.sunset + fixedIsha / 60
        } else {
            let limit = portion(method.isha ?? 17) * night
            if !times.isha.isFinite || fixHour(times.isha - times.sunset) > limit { times.isha = times.sunset + limit }
        }
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let midnightUTC = utc.date(from: DateComponents(year: y, month: m, day: d))!
        func at(_ hours: Double, _ prayer: Prayer) -> Date {
            let minutes = ((hours - lon / 15) * 60).rounded(.toNearestOrAwayFromZero) + (method.offsets[prayer] ?? 0)
            return midnightUTC.addingTimeInterval(minutes * 60)
        }
        return Day(times: [.fajr: at(times.fajr, .fajr), .sunrise: at(times.sunrise, .sunrise), .dhuhr: at(times.dhuhr, .dhuhr),
                           .asr: at(times.asr, .asr), .maghrib: at(times.sunset, .maghrib), .isha: at(times.isha, .isha)],
                   estimated: estimated)
    }

    public struct Next: Equatable, Sendable {
        public var prayer: Prayer
        public var time: Date
        public var today: Day
        /// The next prayer falls on a later calculation day (after Isha: tomorrow's Fajr).
        public var onLaterDay: Bool
    }

    /// The earliest of the five prayers strictly after `now`, looking at the days around today.
    public static func next(after now: Date, latitude: Double, longitude: Double, options: Options,
                            calendar: Calendar = .current) -> Next? {
        let today = compute(date: now, latitude: latitude, longitude: longitude, options: options, calendar: calendar)
        var best: Next?
        func consider(_ day: Day, later: Bool) {
            for p in Prayer.five {
                guard let t = day.times[p], t > now else { continue }
                if best == nil || t < best!.time { best = Next(prayer: p, time: t, today: today, onLaterDay: later) }
            }
        }
        func day(_ offset: Int) -> Day {
            let base = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: now) ?? now
            let date = calendar.date(byAdding: .day, value: offset, to: base) ?? base
            return compute(date: date, latitude: latitude, longitude: longitude, options: options, calendar: calendar)
        }
        for offset in -2...2 { consider(offset == 0 ? today : day(offset), later: offset > 0) }
        var offset = 3
        while best == nil, offset <= 7 { consider(day(offset), later: true); offset += 1 }
        return best
    }

    /// `HH:MM:SS`.
    public static func countdown(_ interval: TimeInterval) -> String {
        let s = Int(max(0, interval))
        return "\(ClockFace.pad(s / 3600)):\(ClockFace.pad((s % 3600) / 60)):\(ClockFace.pad(s % 60))"
    }
}
