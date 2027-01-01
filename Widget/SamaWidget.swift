import WidgetKit
import SwiftUI
import AppIntents
import CoreLocation

@main
struct SamaWidgets: WidgetBundle {
    var body: some Widget {
        NowWidget()
        CityWidget()
    }
}

private let families: [WidgetFamily] = [.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline]

private struct Face: View {
    var entry: WeatherEntry
    var body: some View {
        WeatherWidgetView(moment: entry.moment)
            .widgetURL(URL(string: "sama://city/" + (entry.moment.place?.id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "")))
    }
}

/// The widget for each day: it shows what the app shows first. It has no settings, so iOS can draw it with no step before it.
struct NowWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SamaNow", provider: NowProvider()) { Face(entry: $0) }
            .configurationDisplayName("Weather")
            .description("The weather where you are, the next hours, and whether it will rain.")
            .supportedFamilies(families)
            .contentMarginsDisabled()
    }
}

/// For another city or another source. iOS reads its settings first.
struct CityWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "SamaWeather", intent: WeatherSettings.self, provider: CityProvider()) { Face(entry: $0) }
            .configurationDisplayName("Another city")
            .description("Hold the widget and choose Edit Widget to set a city and a source.")
            .supportedFamilies(families)
            .contentMarginsDisabled()
    }
}

// MARK: - Timeline

struct WeatherEntry: TimelineEntry {
    var date: Date
    var moment: WidgetMoment
}

struct NowProvider: TimelineProvider {
    func placeholder(in context: Context) -> WeatherEntry { .empty }
    func getSnapshot(in context: Context, completion: @escaping (WeatherEntry) -> Void) { Task { completion(await Loader(city: nil, source: nil).snapshot(context.isPreview)) } }
    func getTimeline(in context: Context, completion: @escaping (Timeline<WeatherEntry>) -> Void) { Task { completion(await Loader(city: nil, source: nil).timeline()) } }
}

struct CityProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> WeatherEntry { .empty }
    func snapshot(for settings: WeatherSettings, in context: Context) async -> WeatherEntry { Proof.found(); return await Loader(settings).snapshot(context.isPreview) }
    func timeline(for settings: WeatherSettings, in context: Context) async -> Timeline<WeatherEntry> { Proof.found(); return await Loader(settings).timeline() }
}

/// Whether iOS reads the intents of this install. Some signatures keep it from that: then a button on a widget would do nothing, so none is shown.
enum Proof {
    static var isFound: Bool { UserDefaults.standard.bool(forKey: "intentsWork") }
    static func found() {
        guard !isFound else { return }
        UserDefaults.standard.set(true, forKey: "intentsWork")
        WidgetCenter.shared.reloadTimelines(ofKind: "SamaNow")
    }
}

private extension WeatherEntry {
    static var empty: WeatherEntry { WeatherEntry(date: .now, moment: .init(date: .now, place: nil, weather: nil)) }
}

private extension Loader {
    init(_ settings: WeatherSettings) { self.init(city: settings.city?.place, source: Source(rawValue: settings.source.rawValue)) }
}

/// Gets the place and the weather for a widget, always within the time that iOS gives it.
struct Loader {
    var city: Place?
    var source: Source?

    func snapshot(_ isPreview: Bool) async -> WeatherEntry {
        Vault.report = .init(date: .now, seconds: 0, text: "Preview started")
        let (place, weather, problem) = await load(quick: true)
        Vault.report = .init(date: .now, seconds: 0, text: problem ?? "Preview drawn")
        return WeatherEntry(date: .now, moment: .init(date: .now, place: place, weather: weather, problem: problem, isHere: city == nil, canRefresh: Proof.isFound))
    }

    func timeline() async -> Timeline<WeatherEntry> {
        let began = Date.now
        Vault.report = .init(date: began, seconds: 0, text: "Update started")
        let (place, weather, problem) = await load(quick: false)
        Vault.report = .init(date: .now, seconds: Date.now.timeIntervalSince(began), text: problem ?? "Updated")
        let now = Date.now, next = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 3600).rounded(.up) * 3600)
        // The hours to come are in the data already: the widget goes on by itself if iOS gives it no new data for a while.
        var dates = [now] + (weather == nil ? [] : (0..<3).map { next.addingTimeInterval(Double($0) * 3600) })
        if let day = weather?.today(at: now) { dates += [day.sunrise, day.sunset].filter { $0 > now && $0 < dates.last! } }
        let entries = dates.sorted().map { WeatherEntry(date: $0, moment: .init(date: $0, place: place, weather: weather, problem: problem, isHere: city == nil, canRefresh: Proof.isFound)) }
        return Timeline(entries: entries, policy: .after(now.addingTimeInterval(weather == nil ? 2 * 60 : 25 * 60)))
    }

    private func load(quick: Bool) async -> (Place?, Weather?, String?) {
        let shared = Vault.read(), source = source ?? shared?.source ?? .google
        var place = city
        if place == nil { place = await WidgetLocator.place(shared?.here, quick: quick) ?? shared?.here ?? shared?.saved.first }
        guard let place else { return (nil, nil, "Open Sama once to set your place") }

        // The app's own weather while it is fresh, so both show the same. A tap on the button always asks the service.
        var ours = shared?.weather[place.id]
        if ours == nil, let here = shared?.here, near(here, place) { ours = shared?.weather[Place.hereID] }
        let best = [Box.read(place, source), ours].compactMap { $0 }.filter { $0.source == source }.max { $0.fetched < $1.fetched }
        let asked = Date(timeIntervalSince1970: UserDefaults.standard.double(forKey: "asked")), isAsked = Date.now.timeIntervalSince(asked) < 60 && (best.map { $0.fetched < asked } ?? true)
        if let best, quick || (!isAsked && Date.now.timeIntervalSince(best.fetched) < 12 * 60) { return (place, best, nil) }

        // iOS gives up on a widget that takes too long, and then it stays gray. So it answers in time with what it has.
        let new: Result<Weather, Error>? = await within(quick ? 6 : 14) {
            do { return .success(try await OpenMeteo.weather(for: place, source: source, patience: quick ? 3 : 6, rainHours: 24).trimmed()) } catch { return .failure(error) }
        }
        switch new {
        case .success(let w):
            Box.write(w, place, source)
            return (place, w, nil)
        case .failure(let error): return (place, best, best == nil ? error.localizedDescription : nil)
        case nil: return (place, best, best == nil ? "The connection is slow. Tap to try again." : nil)
        }
    }

    private func near(_ a: Place, _ b: Place) -> Bool { abs(a.latitude - b.latitude) < 0.05 && abs(a.longitude - b.longitude) < 0.05 }
}

/// The last weather that the widget itself got, for a time with no connection.
private enum Box {
    static func file(_ place: Place, _ source: Source) -> URL { URL.cachesDirectory.appending(path: String(format: "w%.2f_%.2f_", place.latitude, place.longitude) + source.rawValue + ".json") }
    static func read(_ place: Place, _ source: Source) -> Weather? {
        guard let data = try? Data(contentsOf: file(place, source)), let w = try? JSONDecoder().decode(Weather.self, from: data), Date.now.timeIntervalSince(w.fetched) < 2 * 86_400 else { return nil }
        return w
    }
    static func write(_ w: Weather, _ place: Place, _ source: Source) { try? JSONEncoder().encode(w).write(to: file(place, source), options: .atomic) }
}

/// Where the iPhone is, if the app may know it.
@MainActor
private final class WidgetLocator: NSObject, @preconcurrency CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var waiting: CheckedContinuation<CLLocation?, Never>?

    static func place(_ old: Place?, quick: Bool) async -> Place? {
        let locator = WidgetLocator()
        guard locator.manager.isAuthorizedForWidgetUpdates else { return last(old) }
        guard let fix = quick ? locator.manager.location : await locator.find() else { return last(old) }
        if let known = last(old), CLLocation(latitude: known.latitude, longitude: known.longitude).distance(from: fix) < 2_000 { return known }
        let mark = quick ? nil : await within(3) { try? await CLGeocoder().reverseGeocodeLocation(fix, preferredLocale: Clock.locale).first }
        let place = Place(id: Place.hereID, name: mark?.locality ?? mark?.administrativeArea ?? mark?.name ?? old?.name ?? "My location", region: mark?.country ?? "", latitude: fix.coordinate.latitude, longitude: fix.coordinate.longitude)
        if mark != nil { UserDefaults.standard.set(try? JSONEncoder().encode(place), forKey: "here") }
        return place
    }

    /// The place of the last time: the app's, or the widget's own.
    private static func last(_ old: Place?) -> Place? { old ?? UserDefaults.standard.data(forKey: "here").flatMap { try? JSONDecoder().decode(Place.self, from: $0) } }

    private func find() async -> CLLocation? {
        if let fix = manager.location, fix.timestamp.timeIntervalSinceNow > -900 { return fix }
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        return await withCheckedContinuation { c in
            waiting = c
            manager.requestLocation()
            Task { try? await Task.sleep(for: .seconds(3)); finish(manager.location) }
        }
    }

    private func finish(_ fix: CLLocation?) { waiting?.resume(returning: fix); waiting = nil }
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) { finish(locations.last) }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) { finish(manager.location) }
}
