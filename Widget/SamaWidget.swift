import WidgetKit
import SwiftUI
import AppIntents
import CoreLocation

@main
struct SamaWidgets: WidgetBundle {
    var body: some Widget { SamaWidget() }
}

struct SamaWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "SamaWeather", intent: WeatherSettings.self, provider: Provider()) { entry in
            WeatherWidgetView(moment: entry.moment)
                .widgetURL(URL(string: "sama://city/" + (entry.moment.place?.id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "")))
        }
        .configurationDisplayName("Weather")
        .description("The weather now, the next hours, and whether it will rain.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline])
        .contentMarginsDisabled()
    }
}

// MARK: - Settings

struct WeatherSettings: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Weather"
    static let description = IntentDescription("Leave the city empty to follow your location.")

    @Parameter(title: "City") var city: City?
    @Parameter(title: "Source", default: .app) var source: WidgetSource
}

enum WidgetSource: String, AppEnum {
    case app, google, auto, ecmwf, gfs, icon
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Source"
    static let caseDisplayRepresentations: [WidgetSource: DisplayRepresentation] = [.app: "Same as the app", .google: "Google", .auto: "Best mix", .ecmwf: "ECMWF", .gfs: "GFS", .icon: "ICON"]
}

struct City: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "City"
    static let defaultQuery = CityQuery()

    /// All that is needed to find the city again.
    var id: String
    var place: Place

    init(_ place: Place) {
        self.place = place
        id = [String(place.latitude), String(place.longitude), place.name, place.region].joined(separator: "|")
    }

    init?(id: String) {
        let parts = id.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 4, let latitude = Double(parts[0]), let longitude = Double(parts[1]) else { return nil }
        self.id = id
        place = Place(name: parts[2], region: parts[3], latitude: latitude, longitude: longitude)
    }

    var displayRepresentation: DisplayRepresentation { place.region.isEmpty ? DisplayRepresentation(title: "\(place.name)") : DisplayRepresentation(title: "\(place.name)", subtitle: "\(place.region)") }
}

struct CityQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [City] { identifiers.compactMap { City(id: $0) } }
    func entities(matching string: String) async throws -> [City] { try await OpenMeteo.search(string).map(City.init) }
    func suggestedEntities() async throws -> [City] {
        let saved = Vault.read()?.saved ?? []
        return saved.isEmpty ? [Place(name: "Baghdad", region: "Iraq", latitude: 33.34, longitude: 44.40), Place(name: "Erbil", region: "Iraq", latitude: 36.19, longitude: 44.01), Place(name: "Basra", region: "Iraq", latitude: 30.51, longitude: 47.78), Place(name: "Mosul", region: "Iraq", latitude: 36.34, longitude: 43.13)].map(City.init) : saved.map(City.init)
    }
}

/// The button on the widget. iOS asks for a new timeline after it.
struct RefreshWeather: AppIntent {
    static let title: LocalizedStringResource = "Refresh"
    static let isDiscoverable = false
    func perform() async throws -> some IntentResult {
        UserDefaults.standard.set(Date.now.timeIntervalSince1970, forKey: "asked")
        return .result()
    }
}

// MARK: - Timeline

struct WeatherEntry: TimelineEntry {
    var date: Date
    var moment: WidgetMoment
}

struct Provider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> WeatherEntry { WeatherEntry(date: .now, moment: .init(date: .now, place: nil, weather: nil)) }

    func snapshot(for settings: WeatherSettings, in context: Context) async -> WeatherEntry {
        let (place, weather, problem) = await load(settings, quick: context.isPreview)
        return WeatherEntry(date: .now, moment: .init(date: .now, place: place, weather: weather, problem: problem, isHere: settings.city == nil))
    }

    func timeline(for settings: WeatherSettings, in context: Context) async -> Timeline<WeatherEntry> {
        let (place, weather, problem) = await load(settings, quick: false)
        let now = Date.now, next = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 3600).rounded(.up) * 3600)
        // The hours to come are in the data already: the widget goes on by itself if iOS gives it no new data for a while.
        var dates = [now] + (weather == nil ? [] : (0..<5).map { next.addingTimeInterval(Double($0) * 3600) })
        if let day = weather?.today(at: now) { dates += [day.sunrise, day.sunset].filter { $0 > now && $0 < dates.last! } }
        let entries = dates.sorted().map { WeatherEntry(date: $0, moment: .init(date: $0, place: place, weather: weather, problem: problem, isHere: settings.city == nil)) }
        return Timeline(entries: entries, policy: .after(now.addingTimeInterval(weather == nil ? 5 * 60 : 25 * 60)))
    }

    private func load(_ settings: WeatherSettings, quick: Bool) async -> (Place?, Weather?, String?) {
        let shared = Vault.read(), source = Source(rawValue: settings.source.rawValue) ?? shared?.source ?? .google
        var place = settings.city?.place
        if place == nil { place = await WidgetLocator.place(shared?.here, quick: quick) ?? shared?.here ?? shared?.saved.first }
        guard let place else { return (nil, nil, "Open Sama once to set your place") }

        // The app's own weather while it is fresh, so both show the same. A tap on the button always asks the service.
        let kept = Box.read(place, source), ours = shared?.weather.values.isEmpty == false ? shared?.weather[place.id] ?? shared?.weather[Place.hereID].flatMap { shared?.here.map { near($0, place) } == true ? $0 : nil } : nil
        let best = [kept, ours].compactMap { $0 }.filter { $0.source == source }.max { $0.fetched < $1.fetched }
        let asked = Date(timeIntervalSince1970: UserDefaults.standard.double(forKey: "asked")), isAsked = Date.now.timeIntervalSince(asked) < 60 && (best.map { $0.fetched < asked } ?? true)
        if let best, quick || (!isAsked && Date.now.timeIntervalSince(best.fetched) < 12 * 60) { return (place, best, nil) }
        do {
            let new = try await OpenMeteo.weather(for: place, source: source)
            Box.write(new, place, source)
            return (place, new, nil)
        } catch { return (place, best, best == nil ? error.localizedDescription : nil) }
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
        let mark = quick ? nil : try? await CLGeocoder().reverseGeocodeLocation(fix, preferredLocale: Clock.locale).first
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
            Task { try? await Task.sleep(for: .seconds(6)); finish(manager.location) }
        }
    }

    private func finish(_ fix: CLLocation?) { waiting?.resume(returning: fix); waiting = nil }
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) { finish(locations.last) }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) { finish(manager.location) }
}
