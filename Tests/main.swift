import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok   " : "FAIL ", what); if !ok { failures += 1 } }

let baghdad = Place(name: "Baghdad", latitude: 33.3, longitude: 44.3)
let zone = TimeZone(identifier: "Asia/Baghdad")!
var cal = Calendar(identifier: .gregorian); cal.timeZone = zone
let now = Date(), t0 = cal.date(byAdding: .day, value: -1, to: cal.startOfDay(for: now))!.timeIntervalSince1970
let n = 11 * 24
func col(_ f: (Int) -> Double?) -> [Double?] { (0..<n).map(f) }
let hourly: Columns = ["time": col { t0 + Double($0) * 3600 }, "temperature_2m": col { 10 + 5 * sin((Double($0 % 24) - 9) / 24 * 2 * .pi) }, "apparent_temperature": col { 8 + 5 * sin((Double($0 % 24) - 9) / 24 * 2 * .pi) },
    "weather_code": col { _ in 0 }, "is_day": col { (7...16).contains($0 % 24) ? 1 : 0 }, "precipitation_probability": col { $0 > 100 && $0 < 110 ? 80 : 0 }, "precipitation": col { $0 > 100 && $0 < 110 ? 1.2 : 0 },
    "wind_speed_10m": col { _ in 12 }, "wind_direction_10m": col { _ in 315 }, "cloud_cover": col { _ in 5 }]
let daily: Columns = ["sunrise": (0..<11).map { t0 + Double($0) * 86400 + 7 * 3600 }, "sunset": (0..<11).map { t0 + Double($0) * 86400 + 17 * 3600 }]
let base = Reply(timezone: "Asia/Baghdad", current: ["temperature_2m": 13.2, "apparent_temperature": 9.4, "weather_code": 1, "is_day": 1, "precipitation": 0], hourly: hourly, daily: daily)

let plain = try OpenMeteo.build(base: base, chosen: nil, source: .auto, rain: [], air: nil, at: now)
check(plain.days.count == 11, "11 days (\(plain.days.count))")
check(plain.now.temp == 13.2 && plain.now.feels == 9.4, "now is the measured value")
check(plain.hours(of: plain.days[1]).count == 25, "a day has 25 points, midnight to midnight")
check(plain.days[1].date == cal.startOfDay(for: now), "the second day is today")
let wetDay = plain.days.first { $0.mm > 5 }!
check(abs(wetDay.mm - 9 * 1.2) < 0.01 && wetDay.sky == .rain, "9 wet hours make 10.8 mm of rain (\(wetDay.mm), \(wetDay.sky))")
let firstWet = plain.hours.first { $0.mm > 0 }!
check(firstWet.date.timeIntervalSince1970 == t0 + 100 * 3600, "rain stands in the hour in which it falls")
check(firstWet.sky.isWet, "a likely rain has no sun over it")
check(abs(plain.sunHeight(at: Date(timeIntervalSince1970: t0 + 86400 + 12 * 3600)) - 1) < 0.01, "the sun is highest at noon")
check(plain.sunHeight(at: Date(timeIntervalSince1970: t0 + 86400 + 24 * 3600 - 60)) < -0.9, "midnight is the deepest night (\(plain.sunHeight(at: Date(timeIntervalSince1970: t0 + 2 * 86400 - 60))))")
check(Words.compass(315) == "NW" && Words.compass(-10) == "N" && Words.compass(359) == "N", "compass")
check(Words.degrees(-0.3) == "0°", "no minus zero (\(Words.degrees(-0.3)))")

// Rain of 4 sources, made up: two expect it in 3 hours.
let hour0 = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 3600).rounded(.down) * 3600)
func src(_ id: String, _ p: [Int], _ mm: [Double]) -> RainSource { RainSource(id: id, start: hour0, chance: p + Array(repeating: 0, count: 48 - p.count), mm: mm + Array(repeating: 0, count: 48 - mm.count)) }
let four = [src("google", [0, 0, 0, 60, 60], [0, 0, 0, 1, 1]), src("ecmwf", [0, 0, 5, 40, 20], [0, 0, 0, 0.4, 0.2]), src("gfs", [0, 0, 0, 0, 10], [0, 0, 0, 0, 0]), src("icon", [0], [0])]
let wet = try OpenMeteo.build(base: base, chosen: nil, source: .auto, rain: four, air: nil, at: now)
let out = wet.outlook(at: now)!
check(out.start == hour0.addingTimeInterval(3 * 3600) && !out.isNow, "rain starts in 3 hours")
check(out.agree == 2 && out.total == 4, "2 of 4 agree (\(out.agree) of \(out.total))")
check(out.top == 60 && abs(out.mm - 2) < 0.01, "Google counts when it is higher (\(out.top)%, \(out.mm) mm)")
check(out.end == hour0.addingTimeInterval(5 * 3600), "it ends after 2 hours")
check(plain.outlook(at: now) == nil, "no sources, no answer")

// Work that is late, and cannot be stopped, holds nobody up.
let began = Date()
let late: Int? = await within(0.3) { await withCheckedContinuation { c in DispatchQueue.global().asyncAfter(deadline: .now() + 2) { c.resume(returning: 1) } } }
check(late == nil && Date().timeIntervalSince(began) < 1, "a late answer is left behind after 0.3 s")
let early: Int? = await within(2) { 7 }
check(early == 7, "an answer in time is taken")
let small = wet.trimmed(at: now)
check(small.outlook(at: now) == wet.outlook(at: now) && small.upcomingHours(at: now, count: 24) == wet.upcomingHours(at: now, count: 24), "the trimmed weather says the same")
check(small.today(at: now) == wet.today(at: now) && small.upcomingDays(at: now).prefix(5) == wet.upcomingDays(at: now).prefix(5), "and has the same days")

// Save and load.
let back = try JSONDecoder().decode(Weather.self, from: JSONEncoder().encode(wet))
check(back.hours.count == wet.hours.count && back.rain == wet.rain, "saved and read back")

// The live services that can be reached from here.
func live(_ url: String) async throws -> Reply { let (d, _) = try await URLSession.shared.data(from: URL(string: url)!); return try JSONDecoder().decode(Reply.self, from: d) }
let L = "latitude=33.3&longitude=44.3&timezone=auto&timeformat=unixtime", E = "https://ensemble-api.open-meteo.com/v1/ensemble?\(L)&forecast_hours=48&models="
let g = try await live("https://ensemble-api.open-meteo.com/v1/ensemble?\(L)&forecast_days=10&models=google_weathernext3_ensemble_mean&hourly=precipitation,precipitation_p25,precipitation_p50,precipitation_p75,precipitation_p90")
let r = try await live(E + "ecmwf_ifs025,gfs_seamless,icon_seamless&hourly=precipitation")
let sources = OpenMeteo.rainSources(runs: r.hourly, google: g.hourly)
check(sources.map(\.id) == ["google", "ecmwf", "gfs", "icon"], "live: 4 sources (\(sources.map(\.id)))")
for s in sources { print("     ", s.title, s.chance.prefix(24).map { $0.map(String.init) ?? "-" }.joined(separator: " ")) }
let gt = try await live("https://ensemble-api.open-meteo.com/v1/ensemble?\(L)&past_days=1&forecast_days=10&models=google_weathernext3_ensemble_mean&hourly=temperature_2m,precipitation,cloud_cover,wind_speed_10m,wind_direction_10m")
let air = try await live("https://air-quality-api.open-meteo.com/v1/air-quality?\(L)&current=us_aqi,pm2_5,pm10,dust")
let real = try OpenMeteo.build(base: base, chosen: gt.hourly, source: .google, rain: sources, air: air.current, at: now)
print("      Google now:", real.now.temp, "days:", real.days.map { "\(Words.degrees($0.low))/\(Words.degrees($0.high)) \($0.sky.rawValue) \($0.chance)% \(Words.millimetres($0.mm))" }.joined(separator: " | "))
check(real.air?.index != nil, "live: air quality \(real.air!.index!) \(real.air!.word), dust \(real.air!.dust ?? -1)")
for q in ["Mosul", "بغداد"] { let hits = try await OpenMeteo.search(q); check(!hits.isEmpty, "search \(q): \(hits.prefix(2).map { $0.name + " / " + $0.region })") }
print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED"); exit(failures == 0 ? 0 : 1)
