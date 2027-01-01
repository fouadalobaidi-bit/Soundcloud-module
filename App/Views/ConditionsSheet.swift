import SwiftUI

struct ConditionsSheet: View {
    @Environment(WeatherStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var detail: Detail

    @State private var metric: Metric
    @State private var chosen: Date?
    @State private var feels = false
    @State private var picked: Int?
    @State private var pickedRain: Int?

    init(detail: Detail) {
        self.detail = detail
        _metric = State(initialValue: detail.metric)
        _chosen = State(initialValue: detail.day)
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Label(metric == .temperature ? "Conditions" : metric.title, systemImage: metric == .temperature ? "cloud.sun.fill" : metric.icon).font(.system(size: 18, weight: .bold))
                HStack {
                    Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 16, weight: .bold)).frame(width: 44, height: 44).contentShape(.circle) }
                        .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .circle).accessibilityLabel("Close")
                    Spacer()
                }
            }
            .padding(.horizontal, 18).padding(.top, 16).padding(.bottom, 12)
            if let weather = store.weather[detail.place.id], let day = weather.days.first(where: { $0.date == chosen }) ?? weather.today() { content(weather, day) } else { Spacer(); ProgressView(); Spacer() }
        }
        .background(Palette.sheet.ignoresSafeArea())
        .presentationDetents([.large])
        .presentationDragIndicator(.hidden)
        .presentationBackground(Palette.sheet)
        .presentationCornerRadius(38)
    }

    private func content(_ weather: Weather, _ day: Day) -> some View {
        let zone = weather.timeZone, now = Date.now, isToday = weather.today(at: now)?.date == day.date, hours = weather.hours(of: day), moment = isToday ? now : nil
        return VStack(spacing: 0) {
            DayStrip(weather: weather, day: day) { item in withAnimation(.smooth(duration: 0.5)) { chosen = item.date; picked = nil; pickedRain = nil } }
            Text(Clock.full(day.date, zone)).font(.system(size: 17, weight: .semibold)).contentTransition(.numericText()).padding(.top, 8).padding(.bottom, 12)
            Rectangle().fill(.white.opacity(0.14)).frame(height: 0.7).padding(.horizontal, 18)
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        head(weather, day, hours, moment)
                        DayChart(hours: hours, metric: metric, feels: feels, now: moment.map { ($0, weather.current(at: $0)) }, day: day, zone: zone, picked: $picked).padding(.top, 14)
                        if metric == .temperature {
                            Picker("Temperature", selection: $feels.animation(.smooth)) { Text("Actual").tag(false); Text("Feels like").tag(true) }.pickerStyle(.segmented).padding(.top, 16)
                            Text(feels ? "What it feels like with the wind and the humidity." : "The temperature of the air in the shade.").font(.system(size: 14, weight: .medium)).foregroundStyle(.secondary).padding(.top, 10)
                        }
                        section("Chance of rain", "\(isToday ? "Today" : Clock.weekday(day.date, zone)): \(day.chance)% · \(Words.millimetres(day.mm))").id("rain")
                        ChanceChart(hours: hours, day: day, now: moment, zone: zone, picked: $pickedRain)
                        Text(pickedRain.flatMap { hours[safe: $0] }.map { "\(Clock.hour($0.date, zone)): \($0.chance)%, \(Words.millimetres($0.mm))" } ?? (day.chance < 5 ? "No source expects rain." : "Touch the chart to read an hour.")).font(.system(size: 14, weight: .medium)).foregroundStyle(.secondary).padding(.top, 10)
                        section("The day in words", nil)
                        Text(summary(weather, day, hours, isToday)).font(.system(size: 16, weight: .medium)).foregroundStyle(.white.opacity(0.9)).lineSpacing(3)
                    }
                    .padding(.horizontal, 18).padding(.top, 16).padding(.bottom, 40)
                }
                .task {
                    #if DEBUG
                    if Shots.scroll == "rain" { try? await Task.sleep(for: .seconds(1)); reader.scrollTo("rain", anchor: .top) }
                    #endif
                }
            }
        }
    }

    private func section(_ title: String, _ note: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 21, weight: .bold))
            if let note { Text(note).font(.system(size: 15, weight: .medium)).foregroundStyle(.secondary).contentTransition(.numericText()) }
        }
        .padding(.top, 34).padding(.bottom, 12)
    }

    private func head(_ weather: Weather, _ day: Day, _ hours: [Hour], _ now: Date?) -> some View {
        let at = picked.flatMap { hours[safe: $0] } ?? now.map { weather.current(at: $0) }
        let values = hours.compactMap { metric.value($0, feels: feels) }, sky = at?.sky ?? day.sky
        return HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    if let at { Text(metric.text(metric.value(at, feels: feels))) } else if metric == .temperature {
                        Text(Words.degrees(values.max()))
                        Text(Words.degrees(values.min())).foregroundStyle(.secondary)
                    } else { Text(metric == .rain ? Words.millimetres(day.mm) : metric.text(values.max())) }
                    if metric == .temperature { SkyIcon(sky: sky, day: at?.isDay ?? true, size: 28).contentTransition(.symbolEffect(.replace)) }
                }
                .font(.system(size: 36, weight: .semibold))
                .contentTransition(.numericText())
                .lineLimit(1).minimumScaleFactor(0.7)
                Text(note(at, day, values, zone: weather.timeZone)).font(.system(size: 16, weight: .semibold)).foregroundStyle(.secondary).contentTransition(.numericText())
            }
            Spacer()
            Menu {
                Picker("Show", selection: $metric.animation(.smooth(duration: 0.5))) { ForEach(Metric.allCases) { Label($0.title, systemImage: $0.icon).tag($0) } }
            } label: {
                HStack(spacing: 10) { Image(systemName: metric.icon); Image(systemName: "chevron.down").font(.system(size: 13, weight: .bold)) }
                    .font(.system(size: 18, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 15).frame(height: 40).background(.white.opacity(0.14), in: .capsule)
            }
            .accessibilityLabel("Show another value")
        }
    }

    private func note(_ at: Hour?, _ day: Day, _ values: [Double], zone: TimeZone) -> String {
        if picked != nil, let at { return Clock.hour(at.date, zone) + (metric == .temperature ? " · " + Words.condition(code: at.code, day: at.isDay) : metric == .wind ? " · from \(Words.compass(at.windFrom ?? 0))" : "") }
        switch metric {
        case .temperature: return at == nil ? Words.condition(code: day.code, day: true) : "H:\(Words.degrees(values.max())) L:\(Words.degrees(values.min()))"
        case .rain: return at == nil ? "In the whole day" : "In this hour · \(Words.millimetres(day.mm)) in the day"
        case .wind: return at == nil ? "At most" : "From \(Words.compass(at?.windFrom ?? 0)) · gusts \(Int((at?.gust ?? 0).rounded()))"
        default: return at == nil ? "At most" : "\(metric.text(values.min())) to \(metric.text(values.max())) in the day"
        }
    }

    private func summary(_ weather: Weather, _ day: Day, _ hours: [Hour], _ isToday: Bool) -> String {
        let zone = weather.timeZone, name = isToday ? "today" : "on " + Clock.full(day.date, zone).split(separator: ",")[0]
        var lines = ["\(Words.condition(code: day.code, day: true)) \(name), from \(Words.degrees(day.low)) to \(Words.degrees(day.high))."]
        if let windy = hours.max(by: { $0.wind < $1.wind }) { lines.append("The wind reaches \(Int(windy.wind.rounded())) km/h around \(Clock.hour(windy.date, zone)).") }
        let wet = hours.dropLast().filter { $0.chance >= 30 && $0.mm >= 0.1 }
        if let first = wet.first, let last = wet.last {
            let end = last.date.addingTimeInterval(3600)
            lines.append("Rain is possible between \(Clock.hour(first.date, zone)) and \(Clock.hour(end, zone)), about \(Words.millimetres(day.mm)).")
        } else { lines.append("No rain is expected.") }
        return lines.joined(separator: " ")
    }
}

// MARK: - The days on top

private struct DayStrip: View {
    var weather: Weather, day: Day
    var choose: (Day) -> Void
    @Namespace private var space

    var body: some View {
        let zone = weather.timeZone, today = weather.today()?.date ?? .now
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(weather.days) { item in
                        let here = item.date == day.date
                        Button { choose(item) } label: {
                            VStack(spacing: 6) {
                                Text(Clock.letter(item.date, zone)).font(.system(size: 13, weight: .bold))
                                Text(Clock.number(item.date, zone)).font(.system(size: 18, weight: .semibold)).frame(width: 36, height: 36)
                                    .foregroundStyle(here ? .black : item.date < today ? .white.opacity(0.45) : .white)
                                    .background { if here { Circle().fill(Palette.accent).matchedGeometryEffect(id: "day", in: space) } }
                            }
                            .frame(width: 52)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .id(item.id)
                        .accessibilityLabel(Clock.full(item.date, zone))
                        .accessibilityAddTraits(here ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 8)
            }
            .scrollIndicators(.hidden)
            .onAppear { reader.scrollTo(day.id, anchor: .center) }
            .onChange(of: day.id) { _, id in withAnimation(.smooth(duration: 0.5)) { reader.scrollTo(id, anchor: .center) } }
        }
    }
}

// MARK: - Charts

private struct DayChart: View {
    var hours: [Hour], metric: Metric, feels: Bool, now: (Date, Hour)?, day: Day, zone: TimeZone
    @Binding var picked: Int?

    var body: some View {
        let values = hours.map { metric.value($0, feels: feels) }, known = values.compactMap { $0 }, scale = metric.scale(known)
        // A value that a source leaves out takes the one before it, so the line has no hole.
        let full = values.reduce(into: [Double]()) { $0.append($1 ?? $0.last ?? known.first ?? 0) }
        let part = now.map { $0.0.timeIntervalSince(day.date) / 3600 }
        VStack(spacing: 6) {
            symbols(part).frame(height: metric == .temperature || metric == .wind ? 24 : 0).opacity(metric == .temperature || metric == .wind ? 1 : 0)
            Plot(values: full.count > 2 ? full : Array(repeating: 0, count: 25), low: scale.low, high: scale.high, marks: scale.marks, stops: stops(scale.low, scale.high), isBars: metric == .rain,
                 showsEnds: metric == .temperature || metric == .wind, now: part, nowValue: now.flatMap { metric.value($0.1, feels: feels) }, hourNames: hourNames(day, zone), name: label, picked: $picked)
                .frame(height: 236)
        }
    }

    private func label(_ v: Double) -> String { metric == .temperature ? "\(Int(v))°" : v == v.rounded() ? "\(Int(v))" : String(format: "%.1f", v) }

    /// Always 9 colors, so that one day's colors turn into the next one's.
    private func stops(_ low: Double, _ high: Double) -> [Gradient.Stop] {
        let ends: [Color]
        switch metric {
        case .temperature: return Palette.temperatures(low, high)
        case .uv: ends = [.green, .green, .yellow, .yellow, .orange, .orange, .red, .red, .red]
        case .rain, .humidity: ends = Array(repeating: Palette.rain, count: 9)
        default: ends = Array(repeating: Color(red: 0.72, green: 0.78, blue: 1), count: 9)
        }
        return ends.enumerated().map { .init(color: $1, location: Double($0) / 8) }
    }

    /// The sky each 2 hours over the temperature, or the way of the wind.
    private func symbols(_ now: Double?) -> some View {
        HStack(spacing: 0) {
            ForEach(0..<12, id: \.self) { k in
                let i = k * 2 + 1
                Group {
                    if let hour = hours[safe: i] {
                        if metric == .wind { Image(systemName: "location.north.fill").font(.system(size: 12, weight: .semibold)).rotationEffect(.degrees((hour.windFrom ?? 0) + 180)) } else { SkyIcon(sky: hour.sky, day: hour.isDay, size: 14).contentTransition(.symbolEffect(.replace)) }
                    }
                }
                .frame(maxWidth: .infinity)
                .opacity(Double(i) < now ?? 0 ? 0.45 : 1)
            }
        }
        .padding(.trailing, Plot.side)
    }
}

private func hourNames(_ day: Day, _ zone: TimeZone) -> [String] { [0, 6, 12, 18].map { Clock.hour(day.date.addingTimeInterval(Double($0) * 3600), zone) } }

private struct ChanceChart: View {
    var hours: [Hour], day: Day, now: Date?, zone: TimeZone
    @Binding var picked: Int?

    var body: some View {
        Plot(values: hours.count > 2 ? hours.map { Double($0.chance) } : Array(repeating: 0, count: 25), low: 0, high: 100, marks: [0, 25, 50, 75, 100], stops: (0...8).map { .init(color: Palette.rain, location: Double($0) / 8) }, isBars: true,
             now: now.map { $0.timeIntervalSince(day.date) / 3600 }, hourNames: hourNames(day, zone), name: { "\(Int($0))%" }, picked: $picked)
            .frame(height: 176)
    }
}
