import SwiftUI

struct DetailGrid: View {
    var weather: Weather
    var date: Date
    var open: (Metric) -> Void

    private let columns = [GridItem(.flexible(), spacing: 14), GridItem(.flexible())]

    var body: some View {
        let now = weather.current(at: date), day = weather.today(at: date)
        LazyVGrid(columns: columns, spacing: 14) {
            Tile("Wind", "wind") { open(.wind) } content: {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Big("\(Int(now.wind.rounded()))", "km/h")
                        Note(now.gust.map { "Gusts \(Int($0.rounded()))" } ?? "")
                    }
                    Spacer(minLength: 0)
                    Dial(from: now.windFrom ?? 0)
                }
            }
            Tile("Humidity", "humidity.fill") { open(.humidity) } content: {
                VStack(alignment: .leading, spacing: 2) {
                    Big(now.humidity.map { "\(Int($0.rounded()))" } ?? "–", "%")
                    Note("Dew point \(Words.degrees(now.dew))")
                }
            }
            Tile("UV index", "sun.max.fill") { open(.uv) } content: {
                let uv = now.isDay ? now.uv ?? 0 : 0, top = day.map { weather.hours(of: $0).compactMap(\.uv).max() ?? 0 } ?? 0
                VStack(alignment: .leading, spacing: 8) {
                    Big("\(Int(uv.rounded()))", uvWord(uv))
                    Scale(part: uv / 11, colors: [.green, .yellow, .orange, .red, .purple])
                    Note("Top today \(Int(top.rounded()))")
                }
            }
            Tile("Air", "aqi.medium", nil) {
                VStack(alignment: .leading, spacing: 8) {
                    Big(weather.air?.index.map { "\(Int($0.rounded()))" } ?? "–", "US AQI")
                    Scale(part: (weather.air?.index ?? 0) / 300, colors: [.green, .yellow, .orange, .red, .purple])
                    Note(weather.air.map { $0.word + ($0.dust.map { $0 >= 20 ? " · dust \(Int($0)) µg/m³" : "" } ?? "") } ?? "No data")
                }
            }
            Tile(date < (day?.sunrise ?? date) || date > (day?.sunset ?? date) ? "Sunrise" : "Sunset", "sunset.fill", nil) { SunArc(weather: weather, date: date) }
            Tile("Pressure", "gauge.with.dots.needle.bottom.50percent") { open(.pressure) } content: {
                let later = weather.upcomingHours(at: date, count: 3).last?.pressure, change = (later ?? 0) - (now.pressure ?? 0)
                VStack(alignment: .leading, spacing: 2) {
                    Big(now.pressure.map { "\(Int($0.rounded()))" } ?? "–", "hPa")
                    Note(later == nil ? "" : abs(change) < 0.8 ? "Steady" : change > 0 ? "Rising" : "Falling")
                    if let far = now.visibility { Note("Visibility \(Int((far / 1000).rounded())) km") }
                }
            }
        }
    }

    private func uvWord(_ v: Double) -> String { v < 2.5 ? "Low" : v < 5.5 ? "Moderate" : v < 7.5 ? "High" : v < 10.5 ? "Very high" : "Extreme" }
}

private struct Tile<Content: View>: View {
    var title: String, icon: String, action: (() -> Void)?
    @ViewBuilder var content: Content

    init(_ title: String, _ icon: String, _ action: (() -> Void)?, @ViewBuilder content: () -> Content) { self.title = title; self.icon = icon; self.action = action; self.content = content() }

    var body: some View {
        Button { action?() } label: {
            VStack(alignment: .leading, spacing: 0) {
                Label(title, systemImage: icon).font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.dim)
                Spacer(minLength: 8)
                content
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 136, maxHeight: 136, alignment: .leading)
            .pane()
        }
        .buttonStyle(.plain)
        .allowsHitTesting(action != nil)
        .accessibilityElement(children: .combine)
    }
}

private struct Big: View {
    var value: String, unit: String
    init(_ value: String, _ unit: String) { self.value = value; self.unit = unit }
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(value).font(.system(size: 32, weight: .semibold))
            Text(unit).font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.dim)
        }
        .lineLimit(1).minimumScaleFactor(0.7)
    }
}

private struct Note: View {
    var text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.system(size: 14, weight: .medium)).foregroundStyle(.white.opacity(0.86)).lineLimit(1).minimumScaleFactor(0.75) }
}

private struct Scale: View {
    var part: Double, colors: [Color]
    var body: some View {
        GeometryReader { box in
            Capsule().fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)).opacity(0.9)
                .overlay(alignment: .leading) { Circle().fill(.white).padding(1).background(.black.opacity(0.5), in: .circle).frame(width: 11, height: 11).offset(x: (box.size.width - 11) * min(1, max(0, part))) }
        }
        .frame(height: 6)
    }
}

/// Where the wind blows: the arrow points the way that the air goes.
private struct Dial: View {
    var from: Double
    var body: some View {
        ZStack {
            ForEach(0..<24, id: \.self) { i in Capsule().fill(.white.opacity(i % 6 == 0 ? 0.85 : 0.3)).frame(width: 1.6, height: i % 6 == 0 ? 6 : 4).offset(y: -30).rotationEffect(.degrees(Double(i) * 15)) }
            Image(systemName: "location.north.fill").font(.system(size: 20, weight: .semibold)).foregroundStyle(Palette.accent).rotationEffect(.degrees(from + 180))
            Text(Words.compass(from)).font(.system(size: 11, weight: .bold)).offset(y: 20).opacity(0)
        }
        .frame(width: 66, height: 66)
        .accessibilityLabel("from \(Words.compass(from))")
    }
}

private struct SunArc: View {
    var weather: Weather
    var date: Date

    var body: some View {
        let day = weather.today(at: date), later = weather.days.first { $0.sunrise > date }, light = day.map { date >= $0.sunrise && date <= $0.sunset } ?? true
        VStack(alignment: .leading, spacing: 4) {
            Big((light ? day?.sunset : later?.sunrise).map { Clock.time($0, weather.timeZone) } ?? "–", "")
            GeometryReader { box in
                let part = day.map { date.timeIntervalSince($0.sunrise) / max(1, $0.sunset.timeIntervalSince($0.sunrise)) } ?? 0, w = box.size.width, h = box.size.height
                let spot = { (t: Double) in CGPoint(x: 6 + (w - 12) * t, y: h - 2 - (h - 8) * sin(t * .pi)) }
                Path { p in p.move(to: spot(0)); for i in 1...40 { p.addLine(to: spot(Double(i) / 40)) } }.stroke(.white.opacity(0.3), style: .init(lineWidth: 2.5, lineCap: .round))
                if light {
                    Path { p in p.move(to: spot(0)); for i in 1...40 { p.addLine(to: spot(part * Double(i) / 40)) } }.stroke(Palette.accent, style: .init(lineWidth: 2.5, lineCap: .round))
                    Circle().fill(Palette.accent).frame(width: 11, height: 11).shadow(color: Palette.accent.opacity(0.8), radius: 6).position(spot(min(1, max(0, part))))
                }
            }
            Note(light ? "Sunrise \(day.map { Clock.time($0.sunrise, weather.timeZone) } ?? "–")" : "Sunset \((later ?? day).map { Clock.time($0.sunset, weather.timeZone) } ?? "–")")
        }
    }
}
