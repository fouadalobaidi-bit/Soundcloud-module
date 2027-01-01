#if DEBUG
import SwiftUI
import WidgetKit

/// Only in the test build: opens a screen by a launch argument, so that the build can take its picture.
enum Shots {
    static let isOn = UserDefaults.standard.bool(forKey: "shots")
    static let name = UserDefaults.standard.string(forKey: "shot")
    static let scroll = UserDefaults.standard.string(forKey: "scroll")
    /// An app that never rests makes the test wait.
    static let isStill = UserDefaults.standard.bool(forKey: "still")
    static let isMadeUp = UserDefaults.standard.bool(forKey: "madeup")
    static let metric = UserDefaults.standard.string(forKey: "metric").flatMap(Metric.init)
    static let cities = [Place(name: "Erbil", region: "Iraq", latitude: 36.19, longitude: 44.01), Place(name: "London", region: "United Kingdom", latitude: 51.51, longitude: -0.13), Place(name: "Tokyo", region: "Japan", latitude: 35.69, longitude: 139.69)]

    static var look: SkyLook? {
        guard let text = UserDefaults.standard.string(forKey: "sky") else { return nil }
        let v = text.replacingOccurrences(of: "n", with: "-").split(separator: ",").compactMap { Double($0) }
        guard v.count == 4 else { return nil }
        var look = SkyLook()
        (look.sun, look.cover, look.rain, look.dust) = (v[0], v[1], v[2], v[3])
        return look
    }

    /// Made-up weather, for a test build that gets no data.
    static func weather() -> Weather {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Baghdad")!
        let now = Date.now, t0 = cal.startOfDay(for: now).addingTimeInterval(-86_400).timeIntervalSince1970, n = 264
        let col = { (f: (Int) -> Double) -> [Double?] in (0..<n).map { f($0) } }
        let heat = { (i: Int) in 10 + 5 * sin((Double(i % 24) - 9) / 24 * 2 * .pi) + Double(i / 24) * 0.3 }
        let wet = { (i: Int) in i > 96 && i < 108 }
        let hourly: Columns = ["time": col { t0 + Double($0) * 3600 }, "temperature_2m": col(heat), "apparent_temperature": col { heat($0) - 2.5 }, "weather_code": col { wet($0) ? 63 : $0 % 24 == 10 ? 2 : 0 },
            "is_day": col { (7...16).contains($0 % 24) ? 1 : 0 }, "precipitation_probability": col { wet($0) ? 70 : 0 }, "precipitation": col { wet($0) ? 0.9 : 0 }, "wind_speed_10m": col { 9 + 6 * sin(Double($0) / 5) }, "wind_gusts_10m": col { 18 + 8 * sin(Double($0) / 5) },
            "wind_direction_10m": col { _ in 315 }, "relative_humidity_2m": col { 55 - 15 * sin((Double($0 % 24) - 9) / 24 * 2 * .pi) }, "uv_index": col { max(0, 4 * sin((Double($0 % 24) - 7) / 10 * .pi)) * ((7...17).contains($0 % 24) ? 1 : 0) },
            "visibility": col { _ in 21_000 }, "pressure_msl": col { 1019 + 2 * sin(Double($0) / 9) }, "dew_point_2m": col { _ in 4 }, "cloud_cover": col { wet($0) ? 95 : 10 }]
        let daily: Columns = ["sunrise": (0..<11).map { t0 + Double($0) * 86_400 + 7.1 * 3600 }, "sunset": (0..<11).map { t0 + Double($0) * 86_400 + 17.1 * 3600 }]
        let first = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 3600).rounded(.down) * 3600)
        let source = { (id: String, p: [Int]) in RainSource(id: id, start: first, chance: p + Array(repeating: 0, count: 48 - p.count), mm: p.map { Double($0) / 60 } + Array(repeating: 0, count: 48 - p.count)) }
        let rain = UserDefaults.standard.bool(forKey: "wet") ? [source("google", [0, 0, 35, 60, 85, 60, 15]), source("ecmwf", [0, 5, 20, 55, 70, 40, 10]), source("gfs", [0, 0, 0, 10, 35, 50, 30, 10]), source("icon", [0, 0, 5, 20, 25, 10])] : ["google", "ecmwf", "gfs", "icon"].map { source($0, [0]) }
        return try! OpenMeteo.build(base: Reply(timezone: "Asia/Baghdad", current: nil, hourly: hourly, daily: daily), chosen: nil, source: .google, rain: rain, air: ["us_aqi": 60, "pm2_5": 9.8, "pm10": 14, "dust": 1], at: now)
    }
}

/// The widgets at their sizes on a Pro Max, as the app draws them.
struct WidgetBoard: View {
    @Environment(WeatherStore.self) private var store

    var body: some View {
        let place = store.pages.first, moment = WidgetMoment(date: .now, place: place, weather: place.flatMap { store.weather[$0.id] }), look = Shots.look ?? moment.weather.map { SkyLook($0) } ?? SkyLook()
        VStack(spacing: 18) {
            HStack(spacing: 24) { ForEach(0..<2, id: \.self) { i in face(moment, .systemSmall, 170, 170, i == 0 ? look : { var l = look; l.sun = 0.8; l.cover = 0.3; l.rain = 0; return l }()) } }
            face(moment, .systemMedium, 364, 170, look)
            face(moment, .systemLarge, 364, 382, look)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(white: 0.45))
    }

    private func face(_ moment: WidgetMoment, _ family: WidgetFamily, _ w: CGFloat, _ h: CGFloat, _ look: SkyLook) -> some View {
        HomeFace(moment: moment, family: family).frame(width: w, height: h).background { StillSky(look: look, seed: 7) }.clipShape(.rect(cornerRadius: 26))
    }
}
#endif
