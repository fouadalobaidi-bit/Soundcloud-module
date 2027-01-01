import SwiftUI
import WidgetKit
import AppIntents

/// All that a widget shows, at one moment.
struct WidgetMoment {
    var date: Date
    var place: Place?
    var weather: Weather?
    var problem: String?
    var isHere = true
    var canRefresh = false
}

struct WeatherWidgetView: View {
    @Environment(\.widgetFamily) private var family
    var moment: WidgetMoment

    var body: some View {
        switch family {
        case .accessoryCircular, .accessoryRectangular, .accessoryInline: LockView(moment: moment, family: family).containerBackground(.clear, for: .widget)
        default: HomeFace(moment: moment, family: family).containerBackground(for: .widget) { StillSky(look: moment.weather.map { SkyLook($0, at: moment.date) } ?? SkyLook(), seed: (moment.date.timeIntervalSince1970 / 3600).rounded(.down).truncatingRemainder(dividingBy: 50)) }
        }
    }
}

/// The widget on the Home Screen, with no background of its own: so the app can draw it for a test too.
struct HomeFace: View {
    var moment: WidgetMoment
    var family: WidgetFamily

    private var place: String { moment.place?.name ?? "Weather" }

    var body: some View {
        if let w = moment.weather {
            let now = w.current(at: moment.date), day = w.today(at: moment.date), rain = RainWords(w, at: moment.date)
            Group {
                switch family {
                case .systemSmall: small(w, now, day, rain)
                case .systemMedium: VStack(spacing: 0) { head(w, now, day, rain, 50); Spacer(minLength: 2); hours(w) }
                default: large(w, now, day, rain)
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, family == .systemSmall ? 16 : 18)
            .padding(.vertical, 15)
        } else {
            VStack(spacing: 8) {
                Image(systemName: moment.problem == nil ? "cloud.sun.fill" : "exclamationmark.icloud.fill").symbolRenderingMode(.multicolor).font(.system(size: 30))
                Text(moment.problem ?? "Weather").font(.system(size: 13, weight: .semibold)).multilineTextAlignment(.center).minimumScaleFactor(0.7)
                if moment.problem != nil { refresh }
            }
            .foregroundStyle(.white)
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: Parts

    private var city: some View {
        HStack(spacing: 5) {
            Text(place).font(.system(size: 15, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
            if moment.isHere { Image(systemName: "location.fill").font(.system(size: 9.5, weight: .bold)) }
        }
    }

    @ViewBuilder private var refresh: some View {
        #if WIDGET
        if moment.canRefresh { Button(intent: RefreshWeather()) { mark }.buttonStyle(.plain).accessibilityLabel("Refresh") }
        #else
        mark
        #endif
    }

    private var mark: some View { Image(systemName: "arrow.clockwise").font(.system(size: 13, weight: .bold)).foregroundStyle(.white.opacity(0.85)).frame(width: 36, height: 36).contentShape(.circle) }

    private func range(_ w: Weather, _ day: Day?) -> String {
        moment.date.timeIntervalSince(w.fetched) > 90 * 60 ? "As of \(Clock.time(w.fetched, w.timeZone))" : "H:\(Words.degrees(day?.high)) L:\(Words.degrees(day?.low))"
    }

    private func figure(_ value: Double, _ size: CGFloat) -> some View { GlassFigure(text: Words.degrees(value), size: size, isFlat: false).widgetAccentable() }

    private func small(_ w: Weather, _ now: Hour, _ day: Day?, _ rain: RainWords) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            city
            HStack(alignment: .center, spacing: 0) {
                figure(now.temp, 54).padding(.top, 7)
                Spacer(minLength: 0)
                refresh.padding(.trailing, -9)
            }
            Spacer(minLength: 3)
            HStack(spacing: 6) {
                SkyIcon(sky: now.sky, day: now.isDay, size: 16)
                Text(Words.condition(code: now.code, day: now.isDay)).font(.system(size: 15, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            Text(rain.short).font(.system(size: 13, weight: .semibold)).foregroundStyle(rain.wet ? Palette.accent : .white).lineLimit(1).minimumScaleFactor(0.7).padding(.top, 3)
            Text(range(w, day)).font(.system(size: 13, weight: .semibold)).opacity(0.85).lineLimit(1).padding(.top, 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func head(_ w: Weather, _ now: Hour, _ day: Day?, _ rain: RainWords, _ size: CGFloat) -> some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 6) { city; figure(now.temp, size) }
            refresh.padding(.top, size * 0.44)
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 2) {
                HStack(spacing: 6) {
                    Text(Words.condition(code: now.code, day: now.isDay)).font(.system(size: 15, weight: .semibold))
                    SkyIcon(sky: now.sky, day: now.isDay, size: 16)
                }
                HStack(spacing: 5) {
                    if rain.wet { Image(systemName: "umbrella.fill").font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.accent) }
                    Text(rain.short)
                }
                .font(.system(size: 13, weight: .semibold))
                Text(range(w, day)).font(.system(size: 13, weight: .semibold)).opacity(0.85)
            }
            .lineLimit(1).minimumScaleFactor(0.7)
        }
    }

    private struct Cell: Identifiable { var id: Date, name: String, hour: Hour?, rises: Bool, temp: Double? }

    private func cells(_ w: Weather) -> [Cell] {
        let next = w.upcomingHours(at: moment.date, count: 6)
        guard let last = next.last else { return [] }
        let suns = w.days.flatMap { [($0.sunrise, true), ($0.sunset, false)] }.filter { $0.0 > moment.date && $0.0 < last.date }.map { at, rises in Cell(id: at, name: Clock.time(at, w.timeZone), hour: nil, rises: rises, temp: w.hours.last { $0.date <= at }?.temp) }
        return Array((next.map { Cell(id: $0.date, name: Clock.hour($0.date, w.timeZone), hour: $0, rises: false, temp: $0.temp) } + suns).sorted { $0.id < $1.id }.prefix(6))
    }

    private func hours(_ w: Weather) -> some View {
        let list = cells(w), wet = list.contains { ($0.hour?.chance ?? 0) >= 10 }
        return HStack(spacing: 0) {
            ForEach(list) { cell in
                VStack(spacing: wet ? 1 : 4) {
                    Text(cell.name).font(.system(size: 12, weight: .semibold)).opacity(0.85).lineLimit(1).minimumScaleFactor(0.7)
                    Group {
                        if let hour = cell.hour { SkyIcon(sky: hour.sky, day: hour.isDay, size: wet ? 14 : 17) } else { Image(systemName: cell.rises ? "sunrise.fill" : "sunset.fill").symbolRenderingMode(.palette).foregroundStyle(.white, Palette.accent).font(.system(size: wet ? 14 : 17, weight: .semibold)) }
                    }
                    .frame(height: wet ? 17 : 21)
                    if wet { Text((cell.hour?.chance ?? 0) >= 10 ? "\(cell.hour!.chance)%" : " ").font(.system(size: 11, weight: .bold)).foregroundStyle(Palette.rain) }
                    Text(Words.degrees(cell.temp)).font(.system(size: 15, weight: .semibold))
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, -6)
    }

    private func large(_ w: Weather, _ now: Hour, _ day: Day?, _ rain: RainWords) -> some View {
        let days = Array(w.upcomingDays(at: moment.date).prefix(5)), low = days.map(\.low).min() ?? 0, high = days.map(\.high).max() ?? 1
        return VStack(spacing: 0) {
            head(w, now, day, rain, 62)
            Spacer(minLength: 6)
            hours(w)
            Spacer(minLength: 6)
            Rectangle().fill(.white.opacity(0.22)).frame(height: 0.7)
            Spacer(minLength: 4)
            ForEach(Array(days.enumerated()), id: \.element.id) { i, item in
                HStack(spacing: 0) {
                    Text(i == 0 ? "Today" : Clock.weekday(item.date, w.timeZone)).frame(width: 54, alignment: .leading)
                    SkyIcon(sky: item.sky, size: 15).frame(width: 26)
                    Text(item.chance >= 10 ? "\(item.chance)%" : "").font(.system(size: 12, weight: .bold)).foregroundStyle(Palette.rain).frame(width: 40, alignment: .leading).padding(.leading, 4)
                    Spacer(minLength: 0)
                    Text(Words.degrees(item.low)).opacity(0.75).frame(width: 36, alignment: .trailing)
                    RangeBar(low: item.low, high: item.high, from: low, to: high, now: i == 0 ? now.temp : nil).frame(maxWidth: 92).padding(.horizontal, 10)
                    Text(Words.degrees(item.high)).frame(width: 34, alignment: .trailing)
                }
                .font(.system(size: 15, weight: .semibold))
                .lineLimit(1)
                .frame(height: 27)
            }
        }
    }
}

/// On the Lock Screen iOS gives the colors.
struct LockView: View {
    var moment: WidgetMoment
    var family: WidgetFamily

    var body: some View {
        if let w = moment.weather {
            let now = w.current(at: moment.date), day = w.today(at: moment.date), rain = RainWords(w, at: moment.date)
            switch family {
            case .accessoryCircular:
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 0) {
                        Image(systemName: rain.wet ? "umbrella.fill" : now.sky.symbol(day: now.isDay)).font(.system(size: 16, weight: .semibold))
                        Text(Words.degrees(now.temp)).font(.system(size: 19, weight: .semibold)).widgetAccentable()
                    }
                }
            case .accessoryInline: Label("\(Words.degrees(now.temp)) \(rain.wet ? rain.short : Words.condition(code: now.code, day: now.isDay))", systemImage: rain.wet ? "umbrella.fill" : now.sky.symbol(day: now.isDay))
            default:
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Image(systemName: now.sky.symbol(day: now.isDay))
                        Text("\(Words.degrees(now.temp)) \(moment.place?.name ?? "")")
                    }
                    .font(.headline).widgetAccentable()
                    Text("\(Words.condition(code: now.code, day: now.isDay))  H:\(Words.degrees(day?.high)) L:\(Words.degrees(day?.low))")
                    Text(rain.short)
                }
                .font(.system(size: 14, weight: .medium))
                .lineLimit(1).minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else if family == .accessoryInline { Text("Weather") } else { Image(systemName: "cloud.sun.fill").font(.title2) }
    }
}
