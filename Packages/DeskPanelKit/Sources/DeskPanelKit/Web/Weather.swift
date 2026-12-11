// Adapted from PhoneBox `android/app/src/main/assets/www/main.js` (`WX`, `wxIcon`, `wxText`, `wxDeg`, `loadWeather`,
// `wxLines`, `aodWeatherWanted`) and `www/widgets/basic.js` (`W.weather`, `W.forecast`).
// Copyright (c) 2026 Ersin KOÇ. Licensed under the MIT License; see THIRD-PARTY-NOTICES.md.

import Foundation

/// The place and unit the computer set for weather (`config.weather`): the phone asks Open-Meteo for this place itself.
public struct WeatherPlace: Equatable, Sendable {
    public var city: String
    public var latitude: Double
    public var longitude: Double
    public var fahrenheit: Bool
    /// An Open-Meteo model name, or empty for its default.
    public var model: String

    /// The stock agent's default place.
    public static let standard = WeatherPlace(city: "Tallinn", latitude: 59.437, longitude: 24.745, fahrenheit: false, model: "")

    public init(city: String, latitude: Double, longitude: Double, fahrenheit: Bool = false, model: String = "") {
        self.city = city
        self.latitude = latitude
        self.longitude = longitude
        self.fahrenheit = fahrenheit
        self.model = model
    }

    /// `config.weather` of a host's `/api/config`; the default place when it has none or its coordinates are not numbers.
    public init(config: JSONValue?) {
        let weather = config?["weather"]
        guard let lat = weather?["lat"]?.doubleValue, let lon = weather?["lon"]?.doubleValue,
              (-90...90).contains(lat), (-180...180).contains(lon) else {
            self = .standard
            if let weather {
                city = weather["city"]?.stringValue ?? city
                fahrenheit = weather["unit"]?.stringValue == "fahrenheit"
            }
            return
        }
        city = weather?["city"]?.stringValue ?? ""
        latitude = lat
        longitude = lon
        fahrenheit = weather?["unit"]?.stringValue == "fahrenheit"
        let model = weather?["model"]?.stringValue ?? ""
        // the agent passes only known model names; this keeps anything else out of the address
        self.model = model.range(of: "^[a-z0-9_]{1,40}$", options: .regularExpression) != nil ? model : ""
    }

    /// The place for the weather line under the AOD clock (DS-6), or nil: only in AOD and only when the computer set
    /// a place (a city and numeric coordinates); without one the line is neither shown nor asked for (`main.js`
    /// `aodWeatherWanted`, PRIVACY.md).
    public static func aod(_ aodOn: Bool, config: JSONValue?) -> WeatherPlace? {
        guard aodOn, let weather = config?["weather"],
              let city = weather["city"]?.stringValue, !city.isEmpty,
              let lat = weather["lat"]?.doubleValue, let lon = weather["lon"]?.doubleValue,
              lat.isFinite, lon.isFinite, (-90...90).contains(lat), (-180...180).contains(lon) else { return nil }
        return WeatherPlace(config: config)
    }

    /// Another place or model is another forecast; the unit is not (it only changes how it is drawn).
    public var key: String { "\(latitude),\(longitude)" + (model.isEmpty ? "" : ":" + model) }

    private var coordinates: String { "latitude=\(latitude)&longitude=\(longitude)" }

    public var forecastURL: URL {
        URL(string: "https://api.open-meteo.com/v1/forecast?\(coordinates)"
            + "&current=temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,is_day"
            + "&hourly=temperature_2m,weather_code,precipitation_probability,is_day"
            + "&daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,sunrise,sunset,"
            + "daylight_duration,uv_index_max"
            + "&timezone=auto&forecast_days=7" + (model.isEmpty ? "" : "&models=" + model))!
    }

    public var airQualityURL: URL {
        URL(string: "https://air-quality-api.open-meteo.com/v1/air-quality?\(coordinates)"
            + "&current=european_aqi,pm2_5,pm10,ozone,nitrogen_dioxide&timezone=auto")!
    }

    /// A temperature from Open-Meteo (always °C), rounded in this place's unit.
    public func degrees(_ celsius: Double) -> Int {
        Int((fahrenheit ? celsius * 9 / 5 + 32 : celsius).rounded())
    }
}

/// Open-Meteo's forecast answer: the parts the weather, forecast and sun widgets read. Every array entry may be null
/// (some models forecast fewer days).
public struct WeatherForecast: Decodable, Equatable, Sendable {
    public struct Current: Decodable, Equatable, Sendable {
        public var time: String?
        public var temperature: Double?
        public var apparentTemperature: Double?
        public var humidity: Double?
        public var code: Int?
        public var isDay: Int?

        enum CodingKeys: String, CodingKey {
            case time, temperature = "temperature_2m", apparentTemperature = "apparent_temperature"
            case humidity = "relative_humidity_2m", code = "weather_code", isDay = "is_day"
        }
    }

    public struct Hourly: Decodable, Equatable, Sendable {
        public var time: [String]
        public var temperature: [Double?]
        public var code: [Int?]
        public var rain: [Double?]
        public var isDay: [Int?]

        enum CodingKeys: String, CodingKey {
            case time, temperature = "temperature_2m", code = "weather_code", rain = "precipitation_probability"
            case isDay = "is_day"
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            time = (try? c.decode([String].self, forKey: .time)) ?? []
            temperature = (try? c.decode([Double?].self, forKey: .temperature)) ?? []
            code = (try? c.decode([Int?].self, forKey: .code)) ?? []
            rain = (try? c.decode([Double?].self, forKey: .rain)) ?? []
            isDay = (try? c.decode([Int?].self, forKey: .isDay)) ?? []
        }
    }

    public struct Daily: Decodable, Equatable, Sendable {
        public var time: [String]
        public var code: [Int?]
        public var high: [Double?]
        public var low: [Double?]
        public var rain: [Double?]
        public var sunrise: [String?]
        public var sunset: [String?]
        public var daylight: [Double?]
        public var uvIndex: [Double?]

        enum CodingKeys: String, CodingKey {
            case time, code = "weather_code", high = "temperature_2m_max", low = "temperature_2m_min"
            case rain = "precipitation_probability_max", sunrise, sunset, daylight = "daylight_duration"
            case uvIndex = "uv_index_max"
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            time = (try? c.decode([String].self, forKey: .time)) ?? []
            code = (try? c.decode([Int?].self, forKey: .code)) ?? []
            high = (try? c.decode([Double?].self, forKey: .high)) ?? []
            low = (try? c.decode([Double?].self, forKey: .low)) ?? []
            rain = (try? c.decode([Double?].self, forKey: .rain)) ?? []
            sunrise = (try? c.decode([String?].self, forKey: .sunrise)) ?? []
            sunset = (try? c.decode([String?].self, forKey: .sunset)) ?? []
            daylight = (try? c.decode([Double?].self, forKey: .daylight)) ?? []
            uvIndex = (try? c.decode([Double?].self, forKey: .uvIndex)) ?? []
        }
    }

    public var utcOffsetSeconds: Int
    public var current: Current
    public var hourly: Hourly?
    public var daily: Daily?

    enum CodingKeys: String, CodingKey {
        case utcOffsetSeconds = "utc_offset_seconds", current, hourly, daily
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        utcOffsetSeconds = (try? c.decode(Int.self, forKey: .utcOffsetSeconds)) ?? 0
        // an error answer (no `current`) is not a forecast
        current = try c.decode(Current.self, forKey: .current)
        hourly = try? c.decode(Hourly.self, forKey: .hourly)
        daily = try? c.decode(Daily.self, forKey: .daily)
    }

    /// A local time of the place (`2026-12-08T09:13`) as a moment.
    public func date(_ local: String?) -> Date? {
        guard let local else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: utcOffsetSeconds)
        formatter.dateFormat = local.count > 16 ? "yyyy-MM-dd'T'HH:mm:ss" : "yyyy-MM-dd'T'HH:mm"
        return formatter.date(from: local)
    }
}

/// A WMO weather code: its name and a picture (SF Symbol) by day and by night.
public struct WeatherCondition: Equatable, Sendable {
    public var name: LocalizedText
    public var daySymbol: String
    public var nightSymbol: String

    /// The name in the app's language.
    public var text: String { L(name) }

    public func symbol(isDay: Bool) -> String { isDay ? daySymbol : nightSymbol }

    public static func of(_ code: Int?) -> WeatherCondition {
        guard let code, let known = table[code] else { return WeatherCondition(name: "—", daySymbol: "thermometer.medium", nightSymbol: "thermometer.medium") }
        return known
    }

    private static func c(_ name: LocalizedText, _ day: String, _ night: String? = nil) -> WeatherCondition {
        WeatherCondition(name: name, daySymbol: day, nightSymbol: night ?? day)
    }

    static let table: [Int: WeatherCondition] = [
        0: c(LT("Clear"), "sun.max.fill", "moon.stars.fill"), 1: c(LT("Mostly clear"), "sun.min.fill", "moon.fill"),
        2: c(LT("Partly cloudy"), "cloud.sun.fill", "cloud.moon.fill"), 3: c(LT("Overcast"), "cloud.fill"),
        45: c(LT("Fog"), "cloud.fog.fill"), 48: c(LT("Rime fog"), "cloud.fog.fill"),
        51: c(LT("Light drizzle"), "cloud.drizzle.fill"), 53: c(LT("Drizzle"), "cloud.drizzle.fill"),
        55: c(LT("Heavy drizzle"), "cloud.rain.fill"), 56: c(LT("Freezing drizzle"), "cloud.sleet.fill"),
        57: c(LT("Freezing drizzle"), "cloud.sleet.fill"),
        61: c(LT("Light rain"), "cloud.drizzle.fill"), 63: c(LT("Rain"), "cloud.rain.fill"), 65: c(LT("Heavy rain"), "cloud.heavyrain.fill"),
        66: c(LT("Freezing rain"), "cloud.sleet.fill"), 67: c(LT("Freezing rain"), "cloud.sleet.fill"),
        71: c(LT("Light snow"), "cloud.snow.fill"), 73: c(LT("Snow"), "cloud.snow.fill"), 75: c(LT("Heavy snow"), "snowflake"),
        77: c(LT("Snow grains"), "cloud.snow.fill"),
        80: c(LT("Light showers"), "cloud.sun.rain.fill", "cloud.moon.rain.fill"), 81: c(LT("Showers"), "cloud.rain.fill"),
        82: c(LT("Heavy showers"), "cloud.bolt.rain.fill"), 85: c(LT("Snow showers"), "cloud.snow.fill"),
        86: c(LT("Heavy snow showers"), "snowflake"),
        95: c(LT("Thunderstorm"), "cloud.bolt.rain.fill"), 96: c(LT("Thunderstorm, hail"), "cloud.bolt.rain.fill"),
        99: c(LT("Severe hail"), "cloud.bolt.rain.fill"),
    ]
}

/// What the Weather widget shows.
public struct WeatherNow: Equatable, Sendable {
    public var symbol: String
    public var temperature: String
    /// "Overcast · Tallinn".
    public var description: String
    /// "↑5° ↓1° · Feels like -4°" (and "· 73% humidity" when asked for).
    public var range: String

    public init?(forecast: WeatherForecast, place: WeatherPlace, humidity: Bool = false) {
        let current = forecast.current
        guard let temperature = current.temperature else { return nil }
        let condition = WeatherCondition.of(current.code)
        symbol = condition.symbol(isDay: current.isDay != 0)
        self.temperature = "\(place.degrees(temperature))°"
        description = condition.text + " · " + place.city
        var parts: [String] = []
        if let high = forecast.daily?.high.first ?? nil, let low = forecast.daily?.low.first ?? nil {
            parts.append("↑\(place.degrees(high))° ↓\(place.degrees(low))°")
        }
        if let apparent = current.apparentTemperature { parts.append(L("Feels like \(place.degrees(apparent))°")) }
        if humidity, let rh = current.humidity, rh.isFinite { parts.append(L("\(Int(rh.rounded()))% humidity")) }
        range = parts.joined(separator: " · ")
    }
}

/// One column of the Forecast widget.
public struct ForecastCell: Equatable, Sendable, Identifiable {
    public var id: String
    /// "Now", "14" (an hour), "Today" or a weekday.
    public var label: String
    public var symbol: String
    public var high: Int
    public var low: Int?
    /// Chance of rain when it is 20 % or more.
    public var rain: Int?
}

public enum ForecastLayout {
    /// How many columns fit: like the stock panel, 50 points a column side by side or 30 a row stacked, 3 to 12 hours
    /// or 3 to 7 days.
    public static func count(daily: Bool, width: Double, height: Double) -> Int {
        let vertical = height > width * 0.9
        let room = vertical ? height - 30 : width - 16
        return max(3, min(daily ? 7 : 12, Int((room / (vertical ? 30 : 50)).rounded(.down))))
    }

    public static func vertical(width: Double, height: Double) -> Bool { height > width * 0.9 }

    /// The next `count` hours from the current one (every other hour when fewer than ten fit).
    public static func hourly(_ forecast: WeatherForecast, place: WeatherPlace, count: Int) -> [ForecastCell] {
        guard let hours = forecast.hourly else { return [] }
        let currentHour = (forecast.current.time ?? "").prefix(13) + ":00"
        let start = hours.time.firstIndex(of: String(currentHour)) ?? 0
        let step = count >= 10 ? 1 : 2
        var cells: [ForecastCell] = []
        for k in 0..<count {
            let i = start + k * step
            guard i < hours.time.count, i < hours.temperature.count, let temperature = hours.temperature[i] else { break }
            let code = i < hours.code.count ? hours.code[i] : nil
            let isDay = (i < hours.isDay.count ? hours.isDay[i] : nil) ?? 1
            let rain = i < hours.rain.count ? hours.rain[i] : nil
            let time = hours.time[i]
            let hour = time.count >= 13 ? String(time.dropFirst(11).prefix(2)) : time
            cells.append(ForecastCell(id: time, label: k == 0 ? L("Now") : hour,
                                      symbol: WeatherCondition.of(code).symbol(isDay: isDay != 0),
                                      high: place.degrees(temperature), low: nil,
                                      rain: rain.flatMap { $0 >= 20 ? Int($0.rounded()) : nil }))
        }
        return cells
    }

    /// The next `count` days; stops at the first day the model does not forecast.
    public static func daily(_ forecast: WeatherForecast, place: WeatherPlace, count: Int,
                             locale: Locale = Localization.locale) -> [ForecastCell] {
        guard let days = forecast.daily else { return [] }
        let weekday = DateFormatter()
        weekday.locale = locale
        weekday.timeZone = TimeZone(secondsFromGMT: 0)
        weekday.setLocalizedDateFormatFromTemplate("EEE")
        let parse = DateFormatter()
        parse.locale = Locale(identifier: "en_US_POSIX")
        parse.timeZone = TimeZone(secondsFromGMT: 0)
        parse.dateFormat = "yyyy-MM-dd'T'HH:mm"
        var cells: [ForecastCell] = []
        for i in 0..<min(count, days.time.count) {
            guard i < days.high.count, let high = days.high[i] else { break }
            let low = i < days.low.count ? days.low[i] : nil
            let rain = i < days.rain.count ? days.rain[i] : nil
            let code = i < days.code.count ? days.code[i] : nil
            let label = i == 0 ? L("Today") : parse.date(from: days.time[i] + "T12:00").map { weekday.string(from: $0) } ?? days.time[i]
            cells.append(ForecastCell(id: days.time[i], label: label, symbol: WeatherCondition.of(code).daySymbol,
                                      high: place.degrees(high), low: low.map(place.degrees),
                                      rain: rain.flatMap { $0 >= 20 ? Int($0.rounded()) : nil }))
        }
        return cells
    }
}

/// The phone's forecast for one place: decoded for the weather widgets, and as Open-Meteo sent it for Custom HTML pages
/// (`phonebox.on('weather')` gets it whole, like the stock panel's).
public struct WeatherReport: Equatable, Sendable {
    public var forecast: WeatherForecast
    public var json: String

    public init(forecast: WeatherForecast, json: String) {
        self.forecast = forecast
        self.json = json
    }

    /// An Open-Meteo answer; throws for an error answer (no `current`).
    public init(data: Data) throws {
        guard let forecast = try? JSONDecoder().decode(WeatherForecast.self, from: data),
              let value = try? JSONDecoder().decode(JSONValue.self, from: data) else { throw WebFetchError.badAnswer }
        self.init(forecast: forecast, json: value.jsonText)
    }

    /// The forecast of `place`, fetched by the phone only while a widget that needs it is on screen. Fetched again
    /// after 14 minutes (the stock panel's 15-minute tick with its 14-minute cache), two minutes after a failure.
    @MainActor
    public static func feed(host: HostID, place: WeatherPlace) -> WebFeed<WeatherReport> {
        WebFeeds.feed(host: host, key: "weather:" + place.key) {
            let url = place.forecastURL
            return WebFeed(hostID: host, key: "weather:" + place.key, maxAge: 14 * 60, retry: 2 * 60) { fetcher in
                let (status, body) = try await fetcher.get(url, timeout: 8)
                guard status == 200 else { throw WebFetchError.status(status) }
                return try WeatherReport(data: body)
            }
        }
    }
}
