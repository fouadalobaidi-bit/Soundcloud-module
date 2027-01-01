import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum WeatherError: LocalizedError {
    case busy, offline, empty, service(Int)

    var errorDescription: String? {
        switch self {
        case .busy: "The weather service has had too many requests. Try again later."
        case .offline: "No internet connection."
        case .empty: "The weather service sent no data for this place."
        case .service(let code): "The weather service answered with an error (\(code))."
        }
    }
}

/// A block of the reply: each name has a column of numbers, and "time" says when.
typealias Columns = [String: [Double?]]

struct Reply: Decodable {
    var timezone: String?
    var current: [String: Double?]?
    var hourly: Columns?
    var daily: Columns?
}

/// Gives one answer and drops the ones that come after it.
private final class Once<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var waiting: CheckedContinuation<T?, Never>?
    init(_ c: CheckedContinuation<T?, Never>) { waiting = c }

    func give(_ value: T?) {
        lock.lock()
        let c = waiting
        waiting = nil
        lock.unlock()
        c?.resume(returning: value)
    }
}

/// The result of `work`, or nil when it takes longer. It does not wait for work that cannot be stopped.
func within<T>(_ seconds: Double, _ work: @escaping () async -> T?) async -> T? {
    await withCheckedContinuation { c in
        let once = Once<T>(c), task = Task { once.give(await work()) }
        Task {
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            once.give(nil)
            task.cancel()
        }
    }
}

enum OpenMeteo {
    // MARK: Requests

    private static func get<T: Decodable>(_ host: String, _ path: String, _ query: [String: String], as type: T.Type) async throws -> T {
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = host
        parts.path = path
        parts.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        var request = URLRequest(url: parts.url!)
        request.timeoutInterval = 20
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let data: Data, response: URLResponse
        do { (data, response) = try await URLSession.shared.data(for: request) } catch let error as URLError where [.notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .timedOut, .cannotFindHost, .cannotConnectToHost].contains(error.code) { throw WeatherError.offline }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 429 { throw WeatherError.busy }
        guard status == 200 else { throw WeatherError.service(status) }
        return try JSONDecoder().decode(T.self, from: data)
    }

    private static func at(_ latitude: Double, _ longitude: Double) -> [String: String] {
        ["latitude": String(format: "%.2f", latitude), "longitude": String(format: "%.2f", longitude), "timezone": "auto", "timeformat": "unixtime"]
    }

    static let hourlyNames = "temperature_2m,apparent_temperature,weather_code,is_day,precipitation_probability,precipitation,wind_speed_10m,wind_gusts_10m,wind_direction_10m,relative_humidity_2m,uv_index,visibility,pressure_msl,dew_point_2m,cloud_cover"

    static func baseQuery(_ place: Place) -> [String: String] {
        at(place.latitude, place.longitude).merging([
            "current": "temperature_2m,apparent_temperature,weather_code,is_day,precipitation,wind_speed_10m,wind_gusts_10m,wind_direction_10m,relative_humidity_2m,pressure_msl,cloud_cover",
            "hourly": hourlyNames, "daily": "sunrise,sunset,weather_code", "past_days": "1", "forecast_days": "10",
        ]) { _, new in new }
    }

    /// The forecast itself must come. The other parts (Google, the 4 rain sources, the air) have `patience` seconds, and the weather comes without what is late.
    static func weather(for place: Place, source: Source, patience: Double = 12, rainHours: Int = 48) async throws -> Weather {
        let here = at(place.latitude, place.longitude)
        let span = ["past_days": "1", "forecast_days": "10"]
        async let base = get("api.open-meteo.com", "/v1/forecast", baseQuery(place), as: Reply.self)
        async let chosen: Reply? = within(patience) {
            if source == .google {
                return try? await get("ensemble-api.open-meteo.com", "/v1/ensemble", here.merging(span) { _, n in n }.merging(["models": "google_weathernext3_ensemble_mean", "hourly": "temperature_2m,precipitation,cloud_cover,wind_speed_10m,wind_direction_10m"]) { _, n in n }, as: Reply.self)
            }
            guard let model = source.model else { return nil }
            return try? await get("api.open-meteo.com", "/v1/forecast", here.merging(span) { _, n in n }.merging(["models": model, "hourly": "temperature_2m,apparent_temperature,weather_code,precipitation,cloud_cover,wind_speed_10m,wind_direction_10m"]) { _, n in n }, as: Reply.self)
        }
        async let runs: Reply? = within(patience) { try? await get("ensemble-api.open-meteo.com", "/v1/ensemble", here.merging(["models": "ecmwf_ifs025,gfs_seamless,icon_seamless", "hourly": "precipitation", "forecast_hours": String(rainHours)]) { _, n in n }, as: Reply.self) }
        async let googleRain: Reply? = within(patience) { try? await get("ensemble-api.open-meteo.com", "/v1/ensemble", here.merging(["models": "google_weathernext3_ensemble_mean", "hourly": "precipitation,precipitation_p25,precipitation_p50,precipitation_p75,precipitation_p90", "forecast_days": "10"]) { _, n in n }, as: Reply.self) }
        async let air: Reply? = within(patience) { try? await get("air-quality-api.open-meteo.com", "/v1/air-quality", here.merging(["current": "us_aqi,pm2_5,pm10,dust"]) { _, n in n }, as: Reply.self) }

        let rain = rainSources(runs: await runs?.hourly, google: await googleRain?.hourly)
        return try build(base: try await base, chosen: await chosen?.hourly, source: source, rain: rain, air: await air?.current, at: .now)
    }

    // MARK: Search

    struct Found: Decodable {
        struct Hit: Decodable { var id: Int; var name: String; var latitude: Double; var longitude: Double; var country: String?; var admin1: String? }
        var results: [Hit]?
    }

    /// Cities by name, in English or Arabic letters. The names come back in English where the service has one.
    static func search(_ text: String) async throws -> [Place] {
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.count >= 2 else { return [] }
        let arabic = name.unicodeScalars.contains { (0x0600...0x06FF).contains(Int($0.value)) }
        let found = try await get("geocoding-api.open-meteo.com", "/v1/search", ["name": name, "count": "12", "language": arabic ? "ar" : "en", "format": "json"], as: Found.self)
        var hits = found.results ?? []
        if arabic { // the same places, with their English names
            hits = await withTaskGroup(of: (Int, Found.Hit).self) { group in
                for (i, hit) in hits.prefix(8).enumerated() {
                    group.addTask { (i, (try? await get("geocoding-api.open-meteo.com", "/v1/get", ["id": String(hit.id), "language": "en"], as: Found.Hit.self)) ?? hit) }
                }
                return await group.reduce(into: []) { $0.append($1) }.sorted { $0.0 < $1.0 }.map(\.1)
            }
        }
        var seen = Set<String>()
        return hits.map { hit in
            Place(name: hit.name, region: [hit.admin1, hit.country].compactMap { $0 }.filter { $0 != hit.name }.joined(separator: ", "), latitude: hit.latitude, longitude: hit.longitude)
        }.filter { seen.insert($0.id).inserted }
    }

    // MARK: The map

    struct Spot: Hashable { var latitude: Double; var longitude: Double; var start: Date; var temp: [Double]; var mm: [Double]; var wind: [Double]; var windFrom: [Double] }

    /// The next 24 hours at many points at once.
    static func spots(_ points: [(latitude: Double, longitude: Double)]) async throws -> [Spot] {
        let list = { (key: (Double, Double) -> Double) in points.map { String(format: "%.2f", key($0.latitude, $0.longitude)) }.joined(separator: ",") }
        let replies = try await get("api.open-meteo.com", "/v1/forecast", ["latitude": list { a, _ in a }, "longitude": list { _, b in b }, "hourly": "temperature_2m,precipitation,wind_speed_10m,wind_direction_10m", "forecast_hours": "24", "timeformat": "unixtime"], as: [Reply].self)
        return zip(points, replies).compactMap { point, reply in
            guard let h = reply.hourly, let t0 = h["time"]?.first ?? nil else { return nil }
            let column = { (name: String) in (h[name] ?? []).map { $0 ?? 0 } }
            return Spot(latitude: point.latitude, longitude: point.longitude, start: Date(timeIntervalSince1970: t0), temp: column("temperature_2m"), mm: column("precipitation"), wind: column("wind_speed_10m"), windFrom: column("wind_direction_10m"))
        }
    }

    // MARK: Rain, by 4 sources

    static func rainSources(runs: Columns?, google: Columns?) -> [RainSource] {
        var list: [RainSource] = []
        if let g = google, let times = g["time"], let t0 = times.first ?? nil, g["precipitation_p50"]?.contains(where: { $0 != nil }) == true {
            // Google gives percentiles and not its runs: the lowest wet one says how many runs are wet.
            let steps = [("precipitation_p25", 85), ("precipitation_p50", 60), ("precipitation_p75", 35), ("precipitation_p90", 15)]
            let chance = times.indices.map { i -> Int? in steps.first { (g[$0.0]?[safe: i] ?? nil) ?? 0 >= 0.1 }?.1 ?? 0 }
            list.append(RainSource(id: "google", start: Date(timeIntervalSince1970: t0 - 3600), chance: chance, mm: g["precipitation"] ?? []))
        }
        if let r = runs, let times = r["time"], let t0 = times.first ?? nil {
            for (id, marks) in [("ecmwf", ["ecmwf"]), ("gfs", ["gefs", "gfs", "ncep"]), ("icon", ["icon"])] {
                let all = r.filter { key, _ in key.hasPrefix("precipitation") && marks.contains { key.contains($0) } }.map(\.value)
                let rows = times.indices.map { i in all.compactMap { $0[safe: i] ?? nil } }
                guard rows.contains(where: { !$0.isEmpty }) else { continue }
                list.append(RainSource(id: id, start: Date(timeIntervalSince1970: t0 - 3600),
                                       chance: rows.map { v in v.isEmpty ? nil : Int((100 * Double(v.filter { $0 >= 0.1 }.count) / Double(v.count)).rounded()) },
                                       mm: rows.map { v in v.isEmpty ? nil : v.reduce(0, +) / Double(v.count) }))
            }
        }
        return list
    }

    // MARK: Putting it together

    static func build(base: Reply, chosen: Columns?, source: Source, rain: [RainSource], air: [String: Double?]?, at moment: Date) throws -> Weather {
        guard let h = base.hourly, let times = h["time"]?.compactMap({ $0 }), times.count > 24 else { throw WeatherError.empty }
        let value = { (table: Columns?, name: String, i: Int) -> Double? in table?[name]?[safe: i] ?? nil }
        var zoned = Calendar(identifier: .gregorian)
        zoned.timeZone = TimeZone(identifier: base.timezone ?? "") ?? .current

        // The chosen source lies over the base: what it has comes from it, and the rest stays.
        let rows = Dictionary((chosen?["time"] ?? []).enumerated().compactMap { i, t in t.map { ($0, i) } }, uniquingKeysWith: { a, _ in a })

        var hours: [Hour] = []
        for (i, t) in times.enumerated() {
            let j = rows[t], over = { (name: String) -> Double? in j.flatMap { value(chosen, name, $0) } }
            let next = { (name: String) -> Double? in rows[t + 3600].flatMap { value(chosen, name, $0) } }
            guard let baseTemp = value(h, "temperature_2m", i) ?? over("temperature_2m") else { continue }
            let temp = over("temperature_2m") ?? baseTemp
            let feels = over("apparent_temperature") ?? ((value(h, "apparent_temperature", i) ?? baseTemp) + temp - baseTemp)
            // A rain value is the rain of the hour before its time, so this hour's stands at the next one.
            var mm = next("precipitation") ?? value(h, "precipitation", i + 1) ?? 0
            var chance = Int(value(h, "precipitation_probability", i + 1) ?? 0)
            let cloud = over("cloud_cover") ?? value(h, "cloud_cover", i)
            let date = Date(timeIntervalSince1970: t)

            let seen = rain.compactMap { $0.chance(at: date) }
            if !seen.isEmpty {
                // After 2 days Google stands alone with the base forecast.
                let all = seen.count > 1 ? seen : seen + [chance], mean = Double(all.reduce(0, +)) / Double(all.count), google = rain.first { $0.id == "google" }
                chance = Int((max(mean, Double(google?.chance(at: date) ?? 0)) / 5).rounded()) * 5
                let amounts = rain.compactMap { $0.mm(at: date) }
                if seen.count > 1, !amounts.isEmpty { mm = max(amounts.reduce(0, +) / Double(amounts.count), google?.mm(at: date) ?? 0) }
            }

            var code = Int(over("weather_code") ?? value(h, "weather_code", i) ?? 0)
            if source == .google, j != nil, let cloud { code = codeOf(cloud: cloud, keep: code) }
            code = settle(code: code, chance: chance, mm: mm, temp: temp, cloud: cloud)

            hours.append(Hour(date: date, temp: temp, feels: feels, code: code, isDay: (value(h, "is_day", i) ?? 1) == 1, chance: min(100, max(0, chance)), mm: mm,
                              wind: over("wind_speed_10m") ?? value(h, "wind_speed_10m", i) ?? 0, gust: value(h, "wind_gusts_10m", i), windFrom: over("wind_direction_10m") ?? value(h, "wind_direction_10m", i),
                              humidity: value(h, "relative_humidity_2m", i), uv: value(h, "uv_index", i), visibility: value(h, "visibility", i), pressure: value(h, "pressure_msl", i), dew: value(h, "dew_point_2m", i), cloud: cloud))
        }
        guard !hours.isEmpty else { throw WeatherError.empty }

        // Days, out of their own hours: so the list, the chart and the high and low never disagree.
        let rises = base.daily?["sunrise"] ?? [], sets = base.daily?["sunset"] ?? []
        var suns: [Date: (Date, Date)] = [:]
        for (rise, set) in zip(rises, sets) { if let rise, let set { let r = Date(timeIntervalSince1970: rise); suns[zoned.startOfDay(for: r)] = (r, Date(timeIntervalSince1970: set)) } }
        let groups = Dictionary(grouping: hours) { zoned.startOfDay(for: $0.date) }
        let days = groups.keys.sorted().compactMap { start -> Day? in
            guard let list = groups[start], list.count >= 20 else { return nil }
            let light = list.filter(\.isDay), bright = light.isEmpty ? list : light
            let (rise, set) = suns[start] ?? (start.addingTimeInterval(6 * 3600), start.addingTimeInterval(18 * 3600))
            let chance = list.map(\.chance).max() ?? 0, mm = list.reduce(0) { $0 + $1.mm }
            var code = codeOf(cloud: bright.compactMap(\.cloud).reduce(0, +) / Double(max(1, bright.compactMap(\.cloud).count)), keep: 2)
            let wet = list.filter { $0.sky.isWet }
            if chance >= 40, mm >= 0.3, !wet.isEmpty {
                code = wet.contains { $0.sky == .storm } ? 95 : wet.filter { $0.sky == .snow }.count * 2 > wet.count ? 73 : mm >= 1 ? 63 : 53
            } else if bright.filter({ $0.sky == .fog }).count * 2 > bright.count { code = 45 }
            return Day(date: start, code: code, high: list.map(\.temp).max()!, low: list.map(\.temp).min()!, sunrise: rise, sunset: set, chance: chance, mm: mm)
        }
        guard !days.isEmpty else { throw WeatherError.empty }

        // Now: what is measured, moved by the difference between the chosen source and the base.
        let c = base.current ?? [:], read = { (name: String) -> Double? in c[name] ?? nil }
        var now = hours.last { $0.date <= moment } ?? hours[0]
        if let after = hours.first(where: { $0.date > moment }) {
            let part = min(1, max(0, moment.timeIntervalSince(now.date) / 3600))
            now.temp += (after.temp - now.temp) * part
            now.feels += (after.feels - now.feels) * part
        }
        if let temp = read("temperature_2m"), chosen == nil || source != .google { now.temp = temp; now.feels = read("apparent_temperature") ?? now.feels }
        if chosen == nil, let code = read("weather_code") { now.code = Int(code) }
        // Measured rain counts more than any forecast.
        if let fall = read("precipitation"), fall >= 0.1, !now.sky.isWet { now.code = now.temp <= 0 ? 71 : 61 }
        if let day = read("is_day") { now.isDay = day == 1 }
        now.date = moment
        now.gust = read("wind_gusts_10m") ?? now.gust
        now.humidity = read("relative_humidity_2m") ?? now.humidity
        now.pressure = read("pressure_msl") ?? now.pressure

        let quality = air.map { Air(index: $0["us_aqi"] ?? nil, fine: $0["pm2_5"] ?? nil, coarse: $0["pm10"] ?? nil, dust: $0["dust"] ?? nil) }
        return Weather(fetched: moment, zone: base.timezone ?? zoned.timeZone.identifier, source: source, now: now, hours: hours, days: days, rain: rain, air: quality)
    }

    /// Google's model has no weather code, only clouds and rain.
    static func codeOf(cloud: Double, keep: Int) -> Int {
        guard cloud.isFinite else { return keep }
        return cloud < 15 ? 0 : cloud < 40 ? 1 : cloud < 75 ? 2 : 3
    }

    /// A picture that fits the numbers: no sun over a likely rain, and no rain cloud over a dry hour.
    static func settle(code: Int, chance: Int, mm: Double, temp: Double, cloud: Double?) -> Int {
        let sky = Sky(code: code)
        if sky.isWet { return chance < 20 && mm < 0.1 ? codeOf(cloud: cloud ?? 60, keep: 2) : code }
        guard chance >= 50, mm >= 0.1 else { return code }
        return temp <= 0 ? 71 : mm >= 0.5 ? 61 : 51
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
