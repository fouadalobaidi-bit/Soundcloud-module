import Foundation

// MARK: - Places

struct Place: Codable, Hashable, Identifiable {
    static let hereID = "here"
    var id: String
    var name: String
    var region: String
    var latitude: Double
    var longitude: Double

    var isHere: Bool { id == Place.hereID }

    init(id: String? = nil, name: String, region: String = "", latitude: Double, longitude: Double) {
        self.id = id ?? String(format: "%.2f,%.2f", latitude, longitude)
        self.name = name
        self.region = region
        self.latitude = latitude
        self.longitude = longitude
    }
}

// MARK: - Sources

enum Source: String, CaseIterable, Codable, Identifiable {
    case google, auto, ecmwf, gfs, icon
    var id: String { rawValue }

    var title: String {
        switch self {
        case .google: "Google"
        case .auto: "Best mix"
        case .ecmwf: "ECMWF"
        case .gfs: "GFS"
        case .icon: "ICON"
        }
    }

    var detail: String {
        switch self {
        case .google: "WeatherNext 3 by Google DeepMind"
        case .auto: "The best model for each place"
        case .ecmwf: "The European centre"
        case .gfs: "The US weather service"
        case .icon: "The German weather service"
        }
    }

    /// The name of the model in the forecast service. Google's model and the best mix are asked for in another way.
    var model: String? {
        switch self {
        case .ecmwf: "ecmwf_ifs"
        case .gfs: "gfs_seamless"
        case .icon: "icon_seamless"
        case .google, .auto: nil
        }
    }
}

// MARK: - Conditions

/// What the sky does, out of a WMO weather code.
enum Sky: String, Codable {
    case clear, partly, cloudy, fog, drizzle, rain, snow, storm

    init(code: Int) {
        switch code {
        case ...1: self = .clear
        case 2: self = .partly
        case 3: self = .cloudy
        case 4...48: self = .fog
        case 49...57: self = .drizzle
        case 71...77, 85, 86: self = .snow
        case 95...: self = .storm
        default: self = .rain
        }
    }

    var isWet: Bool { [.drizzle, .rain, .snow, .storm].contains(self) }

    func symbol(day: Bool) -> String {
        switch self {
        case .clear: day ? "sun.max.fill" : "moon.fill"
        case .partly: day ? "cloud.sun.fill" : "cloud.moon.fill"
        case .cloudy: "cloud.fill"
        case .fog: "cloud.fog.fill"
        case .drizzle: "cloud.drizzle.fill"
        case .rain: "cloud.rain.fill"
        case .snow: "cloud.snow.fill"
        case .storm: "cloud.bolt.rain.fill"
        }
    }
}

enum Words {
    static func condition(code: Int, day: Bool) -> String {
        switch code {
        case ...0: day ? "Sunny" : "Clear"
        case 1: day ? "Mostly sunny" : "Mostly clear"
        case 2: "Partly cloudy"
        case 3: "Overcast"
        case 4...48: "Fog"
        case 49...57: "Drizzle"
        case 58...67: "Rain"
        case 71...77: "Snow"
        case 80...82: "Showers"
        case 85, 86: "Snow showers"
        default: "Thunderstorm"
        }
    }

    static func degrees(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "–" }
        return "\(Int(value.rounded()))°"
    }

    static func millimetres(_ value: Double) -> String {
        if value <= 0 { return "0 mm" }
        if value < 0.1 { return "<0.1 mm" }
        return value >= 10 ? "\(Int(value.rounded())) mm" : String(format: "%.1f mm", value)
    }

    static func compass(_ degrees: Double) -> String {
        let names = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
        let turn = (degrees.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        return names[Int((turn / 45).rounded()) % 8]
    }
}

// MARK: - Weather

struct Hour: Codable, Identifiable, Hashable {
    var date: Date
    var temp: Double
    var feels: Double
    var code: Int
    var isDay: Bool
    /// Chance of rain in the hour that starts at `date`, 0...100.
    var chance: Int
    /// Rain in the hour that starts at `date`, in mm.
    var mm: Double
    var wind: Double
    var gust: Double?
    var windFrom: Double?
    var humidity: Double?
    var uv: Double?
    var visibility: Double?
    var pressure: Double?
    var dew: Double?
    var cloud: Double?

    var id: Date { date }
    var sky: Sky { Sky(code: code) }
}

struct Day: Codable, Identifiable, Hashable {
    /// Midnight, in the zone of the place.
    var date: Date
    var code: Int
    var high: Double
    var low: Double
    var sunrise: Date
    var sunset: Date
    var chance: Int
    var mm: Double

    var id: Date { date }
    var sky: Sky { Sky(code: code) }
}

struct Air: Codable, Hashable {
    var index: Double?
    var fine: Double?
    var coarse: Double?
    var dust: Double?

    var word: String {
        guard let index else { return "–" }
        switch index {
        case ..<51: return "Good"
        case ..<101: return "Moderate"
        case ..<151: return "Sensitive groups"
        case ..<201: return "Unhealthy"
        case ..<301: return "Very unhealthy"
        default: return "Hazardous"
        }
    }
}

/// Rain as one source sees it, hour by hour. Each source is many runs of its own model: the chance is the share of wet runs.
struct RainSource: Codable, Identifiable, Hashable {
    var id: String
    var start: Date
    var chance: [Int?]
    var mm: [Double?]

    var title: String {
        switch id {
        case "google": "Google"
        case "ecmwf": "ECMWF"
        case "gfs": "GFS"
        default: "ICON"
        }
    }

    private func index(_ date: Date) -> Int { Int((date.timeIntervalSince(start) / 3600).rounded(.down)) }
    func chance(at date: Date) -> Int? { let i = index(date); return chance.indices.contains(i) ? chance[i] : nil }
    func mm(at date: Date) -> Double? { let i = index(date); return mm.indices.contains(i) ? mm[i] : nil }
}

/// The answer to "will it rain on me?".
struct Outlook: Hashable {
    /// The first hour in which a source expects rain.
    var start: Date?
    var end: Date?
    var isNow: Bool
    var agree: Int
    var total: Int
    var mm: Double
    var top: Int
    var isSnow: Bool
}

struct Weather: Codable {
    var fetched: Date
    var zone: String
    var source: Source
    var now: Hour
    var hours: [Hour]
    var days: [Day]
    var rain: [RainSource]
    var air: Air?

    var timeZone: TimeZone { TimeZone(identifier: zone) ?? .current }
    var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = timeZone; return c }

    // MARK: Reading it at a moment

    /// The values at `date`: the measured ones while they are fresh, else between the two nearest hours.
    func current(at date: Date = .now) -> Hour {
        guard date.timeIntervalSince(fetched) > 45 * 60, let i = hours.lastIndex(where: { $0.date <= date }) else { return now }
        var hour = hours[i]
        if hours.indices.contains(i + 1) {
            let next = hours[i + 1], part = date.timeIntervalSince(hour.date) / 3600
            hour.temp += (next.temp - hour.temp) * part
            hour.feels += (next.feels - hour.feels) * part
        }
        if let day = today(at: date) { hour.isDay = date >= day.sunrise && date < day.sunset }
        hour.date = date
        return hour
    }

    func today(at date: Date = .now) -> Day? { days.last { $0.date <= date } ?? days.first }
    func upcomingDays(at date: Date = .now) -> [Day] { days.filter { $0.date.addingTimeInterval(86_000) > date } }
    func upcomingHours(at date: Date = .now, count: Int = 24) -> [Hour] { Array(hours.filter { $0.date > date }.prefix(count)) }

    func hours(of day: Day) -> [Hour] {
        guard let end = calendar.date(byAdding: .day, value: 1, to: day.date) else { return [] }
        return hours.filter { $0.date >= day.date && $0.date <= end }
    }

    /// -1 deep night, 0 the horizon, 1 noon.
    func sunHeight(at date: Date = .now) -> Double {
        guard let day = today(at: date) else { return 0.6 }
        let length = day.sunset.timeIntervalSince(day.sunrise)
        guard length > 0 else { return 0.6 }
        let part = date.timeIntervalSince(day.sunrise) / length
        if part >= 0, part <= 1 { return sin(part * .pi) }
        let away = part < 0 ? -part : part - 1, night = (86_400 - length) / length
        return -sin(min(1, away / max(0.1, night)) * .pi)
    }

    /// Without the hours that a widget never shows, so that it is quick to read and takes little memory.
    func trimmed(at date: Date = .now) -> Weather {
        var w = self
        w.hours = hours.filter { $0.date > date.addingTimeInterval(-3 * 3600) && $0.date < date.addingTimeInterval(36 * 3600) }
        w.days = Array(days.filter { $0.date > date.addingTimeInterval(-2 * 86_400) }.prefix(9))
        return w
    }

    static let alert = 30

    func outlook(at date: Date = .now, hours count: Int = 12) -> Outlook? {
        guard !rain.isEmpty else { return nil }
        let first = Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 3600).rounded(.down) * 3600)
        let span = (0..<count).map { first.addingTimeInterval(Double($0) * 3600) }.filter { t in rain.contains { $0.chance(at: t) != nil } }
        guard span.count >= 6 || count < 6 else { return nil }
        let wet = { (s: RainSource, t: Date) in (s.chance(at: t) ?? 0) >= Weather.alert }
        let start = span.first { t in rain.contains { wet($0, t) } }
        let end = start.flatMap { s in span.first { t in t > s && !rain.contains { wet($0, t) } } }
        let byHour = Dictionary(hours.map { ($0.date, $0) }, uniquingKeysWith: { a, _ in a })
        let list = span.compactMap { byHour[$0] }
        return Outlook(start: start, end: end, isNow: start != nil && start == span.first,
                       agree: rain.filter { s in span.contains { wet(s, $0) } }.count, total: rain.count,
                       mm: list.reduce(0) { $0 + $1.mm }, top: list.map(\.chance).max() ?? 0,
                       isSnow: start.flatMap { byHour[$0] }.map { $0.temp <= 0 } ?? false)
    }
}
