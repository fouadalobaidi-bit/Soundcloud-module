import SwiftUI

/// Where the page stands. Only the parts that move read it, so a scroll draws nothing else again.
@MainActor @Observable
final class Slide {
    static let tall: CGFloat = 264, short: CGFloat = 104, ready: CGFloat = 92

    var offset: CGFloat = 0
    /// New weather is on its way, and the page keeps a room for the drop.
    var isBusy = false
    /// The drop has left the island. `ball` is where it hangs, `tail` is what is left of its neck.
    var isFree = false
    var ball: CGFloat = 0
    var wide: CGFloat = 1
    var high: CGFloat = 1
    var tail: CGFloat = 0
    var ink = 0.0
    var fade = 1.0
    var isTouched = false
    var news = 0
    /// One pull asks once.
    var isSpent = false

    var fold: Double { min(1, max(0, offset / (Slide.tall - Slide.short))) }
    var pull: CGFloat { max(0, -offset) }
    static let room: CGFloat = 86
    /// How far the head stands below its place.
    var shift: CGFloat { max(isBusy ? Slide.room : 0, pull) }
}

/// True while any page scrolls: the sky rests, so that the iPhone has all its time for the scroll.
@MainActor @Observable
final class Motion {
    static let shared = Motion()
    var isScrolling = false
}

/// The head is either open or closed when the scroll comes to rest, never in between.
private struct HeadSnap: ScrollTargetBehavior {
    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        let way = Slide.tall - Slide.short, y = target.rect.minY
        if y > 0, y < way { target.rect.origin.y = y < way / 2 ? 0 : way }
    }
}

struct CityPage: View {
    @Environment(WeatherStore.self) private var store
    var place: Place
    var safe: EdgeInsets
    var open: (Detail) -> Void

    @State private var slide = Slide()

    var body: some View {
        ZStack(alignment: .top) {
            ScrollViewReader { reader in
                ScrollView {
                    VStack(spacing: 14) {
                        Gap(slide: slide, height: safe.top + Slide.tall - 14)
                        if let weather = store.weather[place.id] { Cards(place: place, weather: weather, problem: store.problems[place.id], open: open) } else { waiting }
                    }
                    .frame(maxWidth: 640)
                    .padding(.horizontal, 18)
                    .padding(.bottom, safe.bottom + 86)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
                .scrollTargetBehavior(HeadSnap())
                .onScrollGeometryChange(for: CGFloat.self) { (($0.contentOffset.y + $0.contentInsets.top) * 2).rounded() / 2 } action: { _, new in
                    slide.offset = new
                    if slide.isTouched, !slide.isSpent, slide.pull >= Slide.ready { refresh() }
                }
                .onScrollPhaseChange { old, new in
                    Motion.shared.isScrolling = new != .idle
                    slide.isTouched = new == .interacting || new == .tracking
                    if old != .interacting, new == .interacting || new == .tracking { slide.isSpent = slide.isBusy }
                }
                .mask {
                    VStack(spacing: 0) {
                        Color.clear.frame(height: safe.top + Slide.short - 5)
                        LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 16)
                        Color.black
                    }
                }
                .accessibilityAction(named: "Refresh") { refresh() }
                .sensoryFeedback(.impact(weight: .medium), trigger: slide.isFree) { _, new in new }
                .sensoryFeedback(.success, trigger: slide.news)
                .task(id: store.weather[place.id] != nil) { await shot(reader) }
            }
            Drop(slide: slide, bottom: island)
            Head(place: place, weather: store.weather[place.id], slide: slide).padding(.top, safe.top + 6).allowsHitTesting(false)
        }
    }

    /// The lower edge of the Dynamic Island, or of the screen.
    private var island: CGFloat { safe.top >= 59 ? safe.top - 11.3 : 0 }

    private func refresh() {
        guard !slide.isBusy, !slide.isFree else { return }
        slide.isSpent = true
        // The neck gives way: the drop is free, its black turns to glass, and the rest goes back into the island.
        (slide.isFree, slide.ball, slide.wide, slide.high, slide.tail, slide.ink, slide.fade) = (true, island + 48, 0.94, 1.14, 1, 1, 1)
        if slide.pull >= Slide.ready { slide.isBusy = true } else { withAnimation(.snappy) { slide.isBusy = true } }
        withAnimation(.spring(duration: 0.42, bounce: 0.42)) { (slide.ball, slide.wide, slide.high) = (island + 65, 1, 1) }
        withAnimation(.easeOut(duration: 0.22)) { slide.tail = 0; slide.ink = 0 }
        Task {
            async let least: Void? = try? Task.sleep(for: .seconds(1.1))
            await store.refresh(place, force: true)
            _ = await least
            slide.news += 1
            withAnimation(.easeIn(duration: 0.26)) { (slide.ball, slide.wide, slide.high, slide.fade) = (island - 6, 0.22, 0.34, 0) }
            try? await Task.sleep(for: .seconds(0.14)) // the drop leaves first, and then the page moves up
            withAnimation(.smooth(duration: 0.45)) { slide.isBusy = false }
            try? await Task.sleep(for: .seconds(0.16))
            slide.isFree = false
        }
    }

    @ViewBuilder private var waiting: some View {
        if let problem = store.problems[place.id] {
            VStack(spacing: 12) {
                Text(problem).multilineTextAlignment(.center)
                Button("Try again") { refresh() }.buttonStyle(.glass)
            }
            .padding(24).frame(maxWidth: .infinity).pane()
        } else {
            ProgressView().controlSize(.large).padding(.top, 60)
        }
    }

    private func shot(_ reader: ScrollViewProxy) async {
        #if DEBUG
        guard let mark = Shots.scroll, store.weather[place.id] != nil else { return }
        try? await Task.sleep(for: .seconds(1))
        reader.scrollTo(mark, anchor: mark == "grid" || mark == "footer" ? .bottom : .center)
        #endif
    }
}

/// The room of the head over the cards. It opens a little while new data comes.
private struct Gap: View {
    var slide: Slide, height: CGFloat
    var body: some View { Color.clear.frame(height: height + slide.shift - slide.pull) }
}

private struct Head: View {
    var place: Place
    var weather: Weather?
    var slide: Slide

    var body: some View {
        TimelineView(.everyMinute) { line in
            let now = weather?.current(at: line.date), day = weather?.today(at: line.date)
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
                        .modifier(Fold(slide: slide, isOpen: false))
                        VStack(spacing: 10) {
                            GlassFigure(text: Words.degrees(now.temp), size: 124).padding(.top, 16)
                            VStack(spacing: 2) {
                                Text(Words.condition(code: now.code, day: now.isDay)).font(.system(size: 21, weight: .semibold))
                                Text("H:\(Words.degrees(day?.high)) L:\(Words.degrees(day?.low))  ·  Feels like \(Words.degrees(now.feels))").font(.system(size: 16, weight: .medium)).foregroundStyle(.white.opacity(0.86)).lineLimit(1).fixedSize()
                            }
                            .shadow(color: .black.opacity(0.3), radius: 4, y: 1)
                        }
                        .modifier(Fold(slide: slide, isOpen: true))
                    }
                }
            }
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity)
        }
        .modifier(Follow(slide: slide))
    }
}

/// The open head goes, and the closed one comes, as the cards move up.
private struct Fold: ViewModifier {
    var slide: Slide, isOpen: Bool
    func body(content: Content) -> some View {
        let fold = slide.fold
        content
            .opacity(isOpen ? max(0, 1 - fold * 1.9) : max(0, fold * 2.5 - 1.5))
            .scaleEffect(isOpen ? 1 - fold * 0.25 : 1, anchor: .top)
            .offset(y: isOpen ? -fold * 24 : 0)
    }
}

/// The head goes down with the finger, and stays a little lower while new data comes.
private struct Follow: ViewModifier {
    var slide: Slide
    func body(content: Content) -> some View { content.offset(y: slide.shift) }
}

/// All the cards. They change with the weather and the minute, not with the scroll.
private struct Cards: View {
    var place: Place
    var weather: Weather
    var problem: String?
    var open: (Detail) -> Void

    var body: some View {
        TimelineView(.everyMinute) { line in
            VStack(spacing: 14) {
                if let problem {
                    Label(problem, systemImage: "wifi.exclamationmark").font(.footnote.weight(.medium)).padding(14).frame(maxWidth: .infinity, alignment: .leading).pane(18)
                }
                HourlyCard(weather: weather, date: line.date) { open(Detail(place: place, day: nil, metric: $0)) }
                RainCard(weather: weather, date: line.date).id("rain")
                DaysCard(weather: weather, date: line.date) { open(Detail(place: place, day: $0.date, metric: .temperature)) }.id("days")
                DetailGrid(weather: weather, date: line.date) { open(Detail(place: place, day: nil, metric: $0)) }.id("grid")
                VStack(spacing: 3) {
                    Text("\(weather.source.title) · updated \(Clock.time(weather.fetched, .current))")
                    Link("Weather data by Open-Meteo.com", destination: URL(string: "https://open-meteo.com/")!)
                }
                .font(.footnote.weight(.medium))
                .foregroundStyle(.white.opacity(0.7))
                .tint(.white.opacity(0.7))
                .padding(.top, 6)
                .id("footer")
            }
        }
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

    private var head: RainWords { RainWords(weather, at: date) }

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
