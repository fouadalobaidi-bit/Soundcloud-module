import SwiftUI

struct CityPage: View {
    @Environment(WeatherStore.self) private var store
    var place: Place
    var safe: EdgeInsets
    var open: (Detail) -> Void

    @State private var offset: CGFloat = 0
    private let tall: CGFloat = 264, short: CGFloat = 104

    private var fold: Double { min(1, max(0, offset / (tall - short))) }

    var body: some View {
        ZStack(alignment: .top) {
            ScrollViewReader { reader in
                ScrollView {
                    VStack(spacing: 14) {
                        Color.clear.frame(height: safe.top + tall - 14)
                        if let weather = store.weather[place.id] { cards(weather) } else { waiting }
                    }
                    .frame(maxWidth: 640)
                    .padding(.horizontal, 18)
                    .padding(.bottom, safe.bottom + 86)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
                .refreshable { await store.refresh(place, force: true) }
                .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, new in offset = new }
                .mask {
                    VStack(spacing: 0) {
                        Color.clear.frame(height: offset > 4 ? safe.top + short - 5 : 0)
                        LinearGradient(colors: [.black.opacity(offset > 4 ? 0 : 1), .black], startPoint: .top, endPoint: .bottom).frame(height: 16)
                        Color.black
                    }
                }
                .task(id: store.weather[place.id] != nil) { await shot(reader) }
            }
            header.allowsHitTesting(false)
        }
    }

    // MARK: Head

    private var header: some View {
        TimelineView(.everyMinute) { line in
            let now = store.weather[place.id]?.current(at: line.date), day = store.weather[place.id]?.today(at: line.date)
            VStack(spacing: 1) {
                Group {
                    if place.isHere { Label("MY LOCATION", systemImage: "location.fill") } else { Text(place.region.isEmpty ? " " : place.region.uppercased()) }
                }
                .labelStyle(.titleAndIcon)
                .font(.system(size: 12, weight: .bold))
                .tracking(0.6)
                .foregroundStyle(.white.opacity(0.85))
                .lineLimit(1)
                Text(place.name).font(.system(size: 34, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.6)
                ZStack(alignment: .top) {
                    if let now {
                        HStack(spacing: 10) {
                            Text(Words.degrees(now.temp))
                            Capsule().frame(width: 2, height: 17).opacity(0.7)
                            Text("Feels like \(Words.degrees(now.feels))")
                        }
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(Palette.dim.opacity(1))
                        .opacity(max(0, fold * 2.5 - 1.5))
                        VStack(spacing: 10) {
                            GlassFigure(text: Words.degrees(now.temp), size: 124).padding(.top, 16)
                            VStack(spacing: 2) {
                                Text(Words.condition(code: now.code, day: now.isDay)).font(.system(size: 21, weight: .semibold))
                                Text("H:\(Words.degrees(day?.high)) L:\(Words.degrees(day?.low))  ·  Feels like \(Words.degrees(now.feels))").font(.system(size: 16, weight: .medium)).foregroundStyle(.white.opacity(0.86))
                            }
                        }
                        .opacity(max(0, 1 - fold * 1.9))
                        .scaleEffect(1 - fold * 0.25, anchor: .top)
                        .offset(y: -fold * 24)
                    }
                }
            }
            .shadow(color: .black.opacity(0.28), radius: 6, y: 1)
            .padding(.horizontal, 24)
            .padding(.top, safe.top + 6)
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: Cards

    @ViewBuilder private var waiting: some View {
        if let problem = store.problems[place.id] {
            VStack(spacing: 12) {
                Text(problem).multilineTextAlignment(.center)
                Button("Try again") { Task { await store.refresh(place, force: true) } }.buttonStyle(.glass)
            }
            .padding(24).frame(maxWidth: .infinity).pane()
        } else {
            ProgressView().controlSize(.large).padding(.top, 60)
        }
    }

    private func cards(_ weather: Weather) -> some View {
        TimelineView(.everyMinute) { line in
            VStack(spacing: 14) {
                if let problem = store.problems[place.id] {
                    Label(problem, systemImage: "wifi.exclamationmark").font(.footnote.weight(.medium)).padding(14).frame(maxWidth: .infinity, alignment: .leading).pane(18)
                }
                HourlyCard(weather: weather, date: line.date) { open(Detail(place: place, day: nil, metric: $0)) }
                RainCard(weather: weather, date: line.date).id("rain")
                DaysCard(weather: weather, date: line.date) { open(Detail(place: place, day: $0.date, metric: .temperature)) }.id("days")
                DetailGrid(weather: weather, date: line.date) { open(Detail(place: place, day: nil, metric: $0)) }.id("grid")
                footer(weather).id("footer")
            }
        }
    }

    private func footer(_ weather: Weather) -> some View {
        VStack(spacing: 3) {
            Text("\(weather.source.title) · updated \(Clock.time(weather.fetched, .current))")
            Link("Weather data by Open-Meteo.com", destination: URL(string: "https://open-meteo.com/")!)
        }
        .font(.footnote.weight(.medium))
        .foregroundStyle(.white.opacity(0.7))
        .tint(.white.opacity(0.7))
        .padding(.top, 6)
    }

    private func shot(_ reader: ScrollViewProxy) async {
        #if DEBUG
        guard let mark = Shots.scroll, store.weather[place.id] != nil else { return }
        try? await Task.sleep(for: .seconds(1))
        reader.scrollTo(mark, anchor: mark == "grid" || mark == "footer" ? .bottom : .center)
        #endif
    }
}

// MARK: - The next hours

struct HourlyCard: View {
    var weather: Weather
    var date: Date
    var open: (Metric) -> Void
    @State private var metric: Metric = {
        #if DEBUG
        if let m = Shots.metric { return m }
        #endif
        return .temperature
    }()

    private enum Item: Identifiable {
        case now(Hour), hour(Hour), sun(Date, Bool)
        var id: Date { switch self { case .now(let h), .hour(let h): h.date; case .sun(let d, _): d } }
    }

    private var items: [Item] {
        let next = weather.upcomingHours(at: date, count: 24)
        guard let last = next.last else { return [] }
        let suns = weather.days.flatMap { [Item.sun($0.sunrise, true), .sun($0.sunset, false)] }.filter { $0.id > date && $0.id < last.date }
        return [.now(weather.current(at: date))] + (next.map(Item.hour) + suns).sorted { $0.id < $1.id }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Next 24 hours").font(.system(size: 18, weight: .bold))
                    Text(metric.caption).font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.dim)
                }
                Spacer()
                MetricSwitch(metric: $metric)
            }
            .padding(.horizontal, 16)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(items) { item in cell(item).frame(minWidth: 62) }
                }
                .padding(.horizontal, 6)
            }
            .scrollIndicators(.hidden)
            .frame(height: 104)
        }
        .padding(.vertical, 16)
        .pane()
        .onTapGesture { open(metric) }
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder private func cell(_ item: Item) -> some View {
        switch item {
        case .sun(let time, let rise):
            column(Clock.time(time, weather.timeZone)) {
                Image(systemName: rise ? "sunrise.fill" : "sunset.fill").symbolRenderingMode(.palette).foregroundStyle(.white, Palette.accent).font(.system(size: 21, weight: .semibold))
            } value: { Text(rise ? "Sunrise" : "Sunset").font(.system(size: 15, weight: .semibold)) }
        case .now(let hour): cell(hour, "Now")
        case .hour(let hour): cell(hour, Clock.hour(hour.date, weather.timeZone))
        }
    }

    private func cell(_ hour: Hour, _ name: String) -> some View {
        column(name) {
            switch metric {
            case .rain: RainTube(chance: hour.chance)
            case .wind: Image(systemName: "location.north.fill").font(.system(size: 19, weight: .semibold)).rotationEffect(.degrees((hour.windFrom ?? 0) + 180))
            default:
                VStack(spacing: 1) {
                    SkyIcon(sky: hour.sky, day: hour.isDay, size: 21)
                    if hour.chance >= 10 { Text("\(hour.chance)%").font(.system(size: 12, weight: .bold)).foregroundStyle(Palette.rain) }
                }
            }
        } value: {
            switch metric {
            case .rain:
                VStack(spacing: 0) {
                    Text("\(hour.chance)%")
                    if hour.mm >= 0.1 { Text(Words.millimetres(hour.mm)).font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.rain) }
                }
            case .wind: Text("\(Int(hour.wind.rounded()))")
            default: Text(Words.degrees(hour.temp))
            }
        }
    }

    private func column(_ name: String, @ViewBuilder icon: () -> some View, @ViewBuilder value: () -> some View) -> some View {
        VStack(spacing: 0) {
            Text(name).font(.system(size: 15, weight: .semibold)).frame(height: 20)
            icon().frame(height: 52)
            value().font(.system(size: 18, weight: .semibold)).frame(height: 32)
        }
        .padding(.horizontal, 4)
    }
}

/// A glass tube that fills with the chance of rain.
private struct RainTube: View {
    var chance: Int
    var body: some View {
        Capsule().fill(.white.opacity(0.14)).frame(width: 9, height: 38)
            .overlay(alignment: .bottom) { Capsule().fill(Palette.rain.gradient).frame(height: chance < 5 ? 0 : max(9, 38 * Double(chance) / 100)) }
    }
}

struct MetricSwitch: View {
    @Binding var metric: Metric
    @Namespace private var space

    var body: some View {
        HStack(spacing: 0) {
            ForEach([Metric.temperature, .rain, .wind]) { item in
                Button { withAnimation(.snappy) { metric = item } } label: {
                    Image(systemName: item.icon).font(.system(size: 15, weight: .semibold))
                        .frame(width: 42, height: 32)
                        .background { if item == metric { Capsule().fill(.white.opacity(0.24)).matchedGeometryEffect(id: "here", in: space) } }
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(item == metric ? .isSelected : [])
            }
        }
        .padding(2)
        .background(.white.opacity(0.10), in: .capsule)
    }
}

// MARK: - Will it rain on me?

struct RainCard: View {
    var weather: Weather
    var date: Date

    private var head: (title: String, note: String, wet: Bool) {
        guard let o = weather.outlook(at: date) else { return ("No rain data yet", "The 4 sources could not be read. Pull down to try again.", false) }
        guard let start = o.start else {
            return o.top >= 10 ? ("Small chance of rain", "At most \(o.top)% in the next 12 hours", false) : ("No rain for 12 hours", "All \(o.total) sources agree", false)
        }
        let word = o.isSnow ? "Snow" : "Rain"
        var notes = ["\(o.agree) of \(o.total) sources", "about \(Words.millimetres(o.mm))"]
        if let end = o.end { notes.append("until \(Clock.hour(end, weather.timeZone))") }
        return (o.isNow ? "\(word) now" : "\(word) around \(Clock.hour(start, weather.timeZone))", notes.joined(separator: " · "), true)
    }

    private var hours: [Date] {
        let first = Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 3600).rounded(.down) * 3600)
        return (0..<12).map { first.addingTimeInterval(Double($0) * 3600) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "umbrella.fill").font(.system(size: 21, weight: .semibold)).foregroundStyle(head.wet ? Palette.accent : .white.opacity(0.75))
                VStack(alignment: .leading, spacing: 1) {
                    Text(head.title).font(.system(size: 18, weight: .bold))
                    Text(head.note).font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.dim)
                }
            }
            if !weather.rain.isEmpty {
                VStack(spacing: 8) {
                    ForEach(weather.rain) { source in
                        HStack(spacing: 10) {
                            Text(source.title).font(.system(size: 13, weight: .semibold)).frame(width: 52, alignment: .leading)
                            HStack(spacing: 3) {
                                ForEach(hours, id: \.self) { hour in
                                    let chance = source.chance(at: hour) ?? 0
                                    RoundedRectangle(cornerRadius: 4).fill(.white.opacity(0.10))
                                        .overlay { RoundedRectangle(cornerRadius: 4).fill(Palette.rain.opacity(chance < 5 ? 0 : 0.22 + 0.78 * Double(chance) / 100)) }
                                        .frame(height: 16)
                                }
                            }
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(source.title): at most \(hours.compactMap { source.chance(at: $0) }.max() ?? 0)%")
                    }
                    HStack(spacing: 10) {
                        Color.clear.frame(width: 52, height: 1)
                        HStack(spacing: 3) {
                            ForEach(Array(hours.enumerated()), id: \.offset) { i, hour in
                                Color.clear.frame(height: 14).overlay(alignment: .leading) {
                                    if i % 3 == 0 { Text(i == 0 ? "Now" : Clock.hour(hour, weather.timeZone)).font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.dim).fixedSize() }
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .pane()
    }
}

// MARK: - The next days

struct DaysCard: View {
    var weather: Weather
    var date: Date
    var open: (Day) -> Void

    var body: some View {
        let days = weather.upcomingDays(at: date), low = days.map(\.low).min() ?? 0, high = days.map(\.high).max() ?? 1, now = weather.current(at: date).temp
        VStack(spacing: 0) {
            ForEach(Array(days.enumerated()), id: \.element.id) { i, day in
                Button { open(day) } label: {
                    HStack(spacing: 0) {
                        Text(i == 0 ? "Today" : Clock.weekday(day.date, weather.timeZone)).font(.system(size: 18, weight: .semibold)).frame(width: 64, alignment: .leading)
                        VStack(spacing: 1) {
                            SkyIcon(sky: day.sky, size: 20)
                            if day.chance >= 10 { Text("\(day.chance)%").font(.system(size: 12, weight: .bold)).foregroundStyle(Palette.rain) }
                        }
                        .frame(width: 46)
                        Spacer(minLength: 8)
                        Text(Words.degrees(day.low)).foregroundStyle(Palette.dim).frame(width: 42, alignment: .trailing)
                        RangeBar(low: day.low, high: day.high, from: low, to: high, now: i == 0 ? now : nil).frame(maxWidth: 116).padding(.horizontal, 12)
                        Text(Words.degrees(day.high)).frame(width: 40, alignment: .trailing)
                    }
                    .font(.system(size: 18, weight: .semibold))
                    .frame(height: 56)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                if i < days.count - 1 { Rectangle().fill(.white.opacity(0.13)).frame(height: 0.7) }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .pane()
    }
}

struct RangeBar: View {
    var low: Double, high: Double, from: Double, to: Double, now: Double?

    var body: some View {
        GeometryReader { box in
            let span = max(1, to - from), w = box.size.width, x = w * (low - from) / span, length = max(7, w * (high - low) / span)
            ZStack(alignment: .leading) {
                Capsule().fill(.black.opacity(0.22))
                Capsule().fill(LinearGradient(stops: Palette.temperatures(low, high), startPoint: .leading, endPoint: .trailing)).frame(width: length).offset(x: min(x, w - length))
                if let now {
                    Circle().fill(.white).frame(width: 7, height: 7).padding(2).background(.black.opacity(0.55), in: .circle)
                        .offset(x: min(w - 9, max(-2, w * (min(high, max(low, now)) - from) / span - 5.5)))
                }
            }
        }
        .frame(height: 7)
        .accessibilityHidden(true)
    }
}
