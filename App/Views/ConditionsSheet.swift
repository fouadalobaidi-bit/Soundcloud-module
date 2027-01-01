import SwiftUI
import Charts

struct ConditionsSheet: View {
    @Environment(WeatherStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var detail: Detail

    @State private var metric: Metric
    @State private var chosen: Date?
    @State private var feels = false
    @State private var picked: Date?
    @State private var pickedRain: Date?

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
            DayStrip(weather: weather, day: day) { chosen = $0.date; picked = nil; pickedRain = nil }
            Text(Clock.full(day.date, zone)).font(.system(size: 17, weight: .semibold)).padding(.top, 8).padding(.bottom, 12)
            Rectangle().fill(.white.opacity(0.14)).frame(height: 0.7).padding(.horizontal, 18)
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        head(weather, day, hours, moment)
                        DayChart(hours: hours, day: day, metric: metric, feels: feels, now: moment.map { ($0, weather.current(at: $0)) }, zone: zone, picked: $picked).padding(.top, 14)
                        if metric == .temperature {
                            Picker("Temperature", selection: $feels.animation(.smooth)) { Text("Actual").tag(false); Text("Feels like").tag(true) }.pickerStyle(.segmented).padding(.top, 16)
                            Text(feels ? "What it feels like with the wind and the humidity." : "The temperature of the air in the shade.").font(.system(size: 14, weight: .medium)).foregroundStyle(.secondary).padding(.top, 10)
                        }
                        section("Chance of rain", "\(isToday ? "Today" : Clock.weekday(day.date, zone)): \(day.chance)% · \(Words.millimetres(day.mm))").id("rain")
                        ChanceChart(hours: hours, day: day, now: moment, zone: zone, picked: $pickedRain)
                        Text(pickedRain.flatMap { p in hours.last { $0.date <= p } }.map { "\(Clock.hour($0.date, zone)): \($0.chance)%, \(Words.millimetres($0.mm))" } ?? (day.chance < 5 ? "No source expects rain." : "Touch the chart to read an hour.")).font(.system(size: 14, weight: .medium)).foregroundStyle(.secondary).padding(.top, 10)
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
            if let note { Text(note).font(.system(size: 15, weight: .medium)).foregroundStyle(.secondary) }
        }
        .padding(.top, 34).padding(.bottom, 12)
    }

    private func head(_ weather: Weather, _ day: Day, _ hours: [Hour], _ now: Date?) -> some View {
        let at = picked.flatMap { p in hours.min { abs($0.date.timeIntervalSince(p)) < abs($1.date.timeIntervalSince(p)) } } ?? now.map { weather.current(at: $0) }
        let values = hours.compactMap { metric.value($0, feels: feels) }, sky = at?.sky ?? day.sky
        return HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    if let at { Text(metric.text(metric.value(at, feels: feels))) } else if metric == .temperature {
                        Text(Words.degrees(values.max()))
                        Text(Words.degrees(values.min())).foregroundStyle(.secondary)
                    } else { Text(metric == .rain ? Words.millimetres(day.mm) : metric.text(values.max())) }
                    if metric == .temperature { SkyIcon(sky: sky, day: at?.isDay ?? true, size: 28) }
                }
                .font(.system(size: 36, weight: .semibold))
                Text(note(at, day, values, zone: weather.timeZone)).font(.system(size: 16, weight: .semibold)).foregroundStyle(.secondary)
            }
            Spacer()
            Menu {
                Picker("Show", selection: $metric) { ForEach(Metric.allCases) { Label($0.title, systemImage: $0.icon).tag($0) } }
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

    var body: some View {
        let zone = weather.timeZone, today = weather.today()?.date ?? .now
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(weather.days) { item in
                        let here = item.date == day.date
                        Button { withAnimation(.snappy) { choose(item) } } label: {
                            VStack(spacing: 6) {
                                Text(Clock.letter(item.date, zone)).font(.system(size: 13, weight: .bold))
                                Text(Clock.number(item.date, zone)).font(.system(size: 18, weight: .semibold)).frame(width: 36, height: 36)
                                    .foregroundStyle(here ? .black : item.date < today ? .white.opacity(0.45) : .white)
                                    .background { if here { Circle().fill(Palette.accent) } }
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
            .onAppear { reader.scrollTo(day.id, anchor: weather.days.first { $0.date >= today }?.id == day.id ? .center : .center) }
        }
    }
}

// MARK: - Charts

private let rightEdge: CGFloat = 46

private func sixHours(_ day: Day) -> [Date] { [0, 6, 12, 18].map { day.date.addingTimeInterval(Double($0) * 3600) } }

private struct DayChart: View {
    var hours: [Hour], day: Day, metric: Metric, feels: Bool, now: (Date, Hour)?, zone: TimeZone
    @Binding var picked: Date?

    private struct Point: Identifiable { var date: Date, value: Double; var id: Date { date } }

    var body: some View {
        let points = hours.compactMap { h in metric.value(h, feels: feels).map { Point(date: h.date, value: $0) } }
        let scale = metric.scale(points.map(\.value)), end = day.date.addingTimeInterval(86_400)
        let here = now.flatMap { n in metric.value(n.1, feels: feels).map { Point(date: n.0, value: $0) } }
        let past = here.map { h in points.filter { $0.date < h.date } + [h] } ?? [], next = here.map { h in [h] + points.filter { $0.date > h.date } } ?? points
        let top = points.max { $0.value < $1.value }, bottom = points.min { $0.value < $1.value }, touch = picked.flatMap { p in points.min { abs($0.date.timeIntervalSince(p)) < abs($1.date.timeIntervalSince(p)) } }

        VStack(spacing: 6) {
            symbols
            Chart {
                if metric == .rain {
                    ForEach(points.dropLast()) { p in
                        BarMark(x: .value("Time", p.date.addingTimeInterval(1800)), y: .value(metric.title, p.value), width: 8).foregroundStyle(Palette.rain.gradient).cornerRadius(3)
                    }
                } else {
                    ForEach(points) { p in
                        AreaMark(x: .value("Time", p.date), yStart: .value("Least", scale.low), yEnd: .value(metric.title, p.value))
                            .interpolationMethod(.monotone).foregroundStyle(fill(scale).opacity(0.42)).alignsMarkStylesWithPlotArea()
                    }
                    ForEach(past) { p in
                        LineMark(x: .value("Time", p.date), y: .value(metric.title, p.value), series: .value("Part", "past"))
                            .interpolationMethod(.monotone).foregroundStyle(fill(scale)).lineStyle(.init(lineWidth: 5, lineCap: .round, dash: [7, 10])).alignsMarkStylesWithPlotArea()
                    }
                    ForEach(next) { p in
                        LineMark(x: .value("Time", p.date), y: .value(metric.title, p.value), series: .value("Part", "next"))
                            .interpolationMethod(.monotone).foregroundStyle(fill(scale)).lineStyle(.init(lineWidth: 5, lineCap: .round)).alignsMarkStylesWithPlotArea()
                    }
                }
                if let n = now?.0 {
                    RectangleMark(xStart: .value("Start", day.date), xEnd: .value("Now", n)).foregroundStyle(Palette.sheet.opacity(0.52))
                    RuleMark(x: .value("Now", n)).foregroundStyle(.white.opacity(0.35)).lineStyle(.init(lineWidth: 1))
                }
                if touch == nil, metric == .temperature || metric == .wind {
                    if let top { edge(top, "H", .top) }
                    if let bottom, metric == .temperature { edge(bottom, "L", .top) }
                }
                if touch == nil, metric != .rain, let here { dot(here) }
                if let touch {
                    RuleMark(x: .value("Time", touch.date)).foregroundStyle(.white.opacity(0.7)).lineStyle(.init(lineWidth: 1.5))
                    if metric != .rain { dot(touch) }
                }
            }
            .chartXScale(domain: day.date...end)
            .chartYScale(domain: scale.low...scale.high)
            .chartXAxis {
                AxisMarks(values: sixHours(day)) { mark in
                    AxisGridLine(stroke: .init(lineWidth: 0.8, dash: [3, 3])).foregroundStyle(.white.opacity(0.2))
                    AxisValueLabel(anchor: .topLeading) { if let date = mark.as(Date.self) { Text(Clock.hour(date, zone)).font(.system(size: 13, weight: .semibold)) } }
                }
            }
            .chartYAxis {
                AxisMarks(position: .trailing, values: scale.marks) { mark in
                    AxisGridLine().foregroundStyle(.white.opacity(0.13))
                    AxisValueLabel { if let v = mark.as(Double.self) { Text(label(v)).font(.system(size: 13, weight: .semibold)).frame(width: rightEdge - 8, alignment: .leading) } }
                }
            }
            .chartLegend(.hidden)
            .chartXSelection(value: $picked)
            .frame(height: 236)
            .animation(.smooth, value: metric)
        }
    }

    private func label(_ v: Double) -> String { metric == .temperature ? "\(Int(v))°" : v == v.rounded() ? "\(Int(v))" : String(format: "%.1f", v) }

    private func fill(_ scale: (low: Double, high: Double, marks: [Double])) -> LinearGradient {
        switch metric {
        case .temperature: LinearGradient(stops: Palette.temperatures(scale.low, scale.high), startPoint: .bottom, endPoint: .top)
        case .uv: LinearGradient(colors: [.green, .yellow, .orange, .red], startPoint: .bottom, endPoint: .top)
        case .humidity: LinearGradient(colors: [Palette.rain.opacity(0.7), Palette.rain], startPoint: .bottom, endPoint: .top)
        default: LinearGradient(colors: [Color(red: 0.62, green: 0.68, blue: 0.95), Color(red: 0.80, green: 0.86, blue: 1)], startPoint: .bottom, endPoint: .top)
        }
    }

    @ChartContentBuilder private func dot(_ p: Point) -> some ChartContent {
        PointMark(x: .value("Time", p.date), y: .value(metric.title, p.value)).symbolSize(150).foregroundStyle(Palette.sheet)
        PointMark(x: .value("Time", p.date), y: .value(metric.title, p.value)).symbolSize(44).foregroundStyle(.white)
    }

    @ChartContentBuilder private func edge(_ p: Point, _ name: String, _ side: AnnotationPosition) -> some ChartContent {
        PointMark(x: .value("Time", p.date), y: .value(metric.title, p.value)).symbolSize(70).foregroundStyle(.white.opacity(0.75))
            .annotation(position: side, spacing: 3) { Text(name).font(.system(size: 13, weight: .bold)).foregroundStyle(.white.opacity(0.75)) }
    }

    /// The sky each 2 hours over the temperature, or the way of the wind.
    @ViewBuilder private var symbols: some View {
        if metric == .temperature || metric == .wind {
            HStack(spacing: 0) {
                ForEach(Array(stride(from: 1, to: 24, by: 2)), id: \.self) { i in
                    let hour = hours[safe: i], old = now.map { n in (hour?.date ?? .distantFuture) < n.0 } ?? false
                    Group {
                        if let hour {
                            if metric == .wind { Image(systemName: "location.north.fill").font(.system(size: 12, weight: .semibold)).rotationEffect(.degrees((hour.windFrom ?? 0) + 180)) } else { SkyIcon(sky: hour.sky, day: hour.isDay, size: 14) }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .opacity(old ? 0.45 : 1)
                }
            }
            .frame(height: 24)
            .padding(.trailing, rightEdge)
        }
    }
}

private struct ChanceChart: View {
    var hours: [Hour], day: Day, now: Date?, zone: TimeZone
    @Binding var picked: Date?

    var body: some View {
        Chart {
            ForEach(hours.dropLast()) { h in
                BarMark(x: .value("Time", h.date.addingTimeInterval(1800)), y: .value("Chance", h.chance), width: 9).foregroundStyle(Palette.rain.gradient).cornerRadius(3)
            }
            if let now {
                RectangleMark(xStart: .value("Start", day.date), xEnd: .value("Now", now)).foregroundStyle(Palette.sheet.opacity(0.52))
                RuleMark(x: .value("Now", now)).foregroundStyle(.white.opacity(0.35)).lineStyle(.init(lineWidth: 1))
            }
            if let picked { RuleMark(x: .value("Time", picked)).foregroundStyle(.white.opacity(0.7)).lineStyle(.init(lineWidth: 1.5)) }
        }
        .chartXScale(domain: day.date...day.date.addingTimeInterval(86_400))
        .chartYScale(domain: 0...100)
        .chartXAxis {
            AxisMarks(values: sixHours(day)) { mark in
                AxisGridLine(stroke: .init(lineWidth: 0.8, dash: [3, 3])).foregroundStyle(.white.opacity(0.2))
                AxisValueLabel(anchor: .topLeading) { if let date = mark.as(Date.self) { Text(Clock.hour(date, zone)).font(.system(size: 13, weight: .semibold)) } }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: [0, 25, 50, 75, 100]) { mark in
                AxisGridLine().foregroundStyle(.white.opacity(0.13))
                AxisValueLabel { if let v = mark.as(Int.self) { Text("\(v)%").font(.system(size: 13, weight: .semibold)).frame(width: rightEdge - 8, alignment: .leading) } }
            }
        }
        .chartXSelection(value: $picked)
        .frame(height: 170)
    }
}
