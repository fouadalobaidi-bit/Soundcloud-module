import SwiftUI
import CoreLocation
import WidgetKit

@MainActor @Observable
final class WeatherStore {
    private(set) var here: Place?
    private(set) var saved: [Place]
    private(set) var weather: [String: Weather] = [:]
    private(set) var busy: Set<String> = []
    private(set) var problems: [String: String] = [:]
    private(set) var locationProblem: String?
    private(set) var isLocating = false

    var source: Source {
        didSet {
            guard source != oldValue else { return }
            defaults.set(source.rawValue, forKey: Keys.source)
            share()
            Task { await refreshAll(force: true) }
        }
    }

    var rainAlerts: Bool {
        didSet {
            guard rainAlerts != oldValue else { return }
            defaults.set(rainAlerts, forKey: Keys.alerts)
            Task {
                if rainAlerts, await !RainAlerts.ask() { rainAlerts = false; return }
                if let place = pages.first, let w = weather[place.id] { RainAlerts.plan(w, place: place, on: rainAlerts) }
            }
        }
    }

    enum Keys { static let places = "places", here = "here", source = "source", alerts = "rainAlerts" }
    private let defaults = UserDefaults.standard
    private let locator = Locator()
    private var handing: Task<Void, Never>?

    var pages: [Place] { (here.map { [$0] } ?? []) + saved }

    init() {
        source = defaults.string(forKey: Keys.source).flatMap(Source.init) ?? .google
        rainAlerts = defaults.bool(forKey: Keys.alerts)
        saved = Self.load([Place].self, defaults.data(forKey: Keys.places)) ?? []
        here = Self.load(Place.self, defaults.data(forKey: Keys.here))
        for place in pages { weather[place.id] = Self.cached(place) }
    }

    private static func load<T: Decodable>(_ type: T.Type, _ data: Data?) -> T? { data.flatMap { try? JSONDecoder().decode(type, from: $0) } }

    // MARK: Places

    private func keep() {
        defaults.set(try? JSONEncoder().encode(saved), forKey: Keys.places)
        if let here { defaults.set(try? JSONEncoder().encode(here), forKey: Keys.here) }
        share()
    }

    /// Hands the places and their weather to the widget, and has it draw them.
    private func share() {
        let state = Vault.State(here: here, saved: saved, source: source, weather: weather.filter { id, w in w.source == source && pages.prefix(4).contains { $0.id == id } }.mapValues { $0.trimmed() })
        handing?.cancel()
        handing = Task.detached(priority: .utility) {
            // Several changes at once (a place, its weather) make one drawing of the widget.
            try? await Task.sleep(for: .seconds(0.8))
            guard !Task.isCancelled else { return }
            Vault.write(state)
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    func add(_ place: Place) {
        if !saved.contains(where: { $0.id == place.id }) { saved.append(place); keep() }
        Task { await refresh(place, force: false) }
    }

    func remove(_ place: Place) {
        saved.removeAll { $0.id == place.id }
        weather[place.id] = nil
        problems[place.id] = nil
        try? FileManager.default.removeItem(at: Self.file(place))
        keep()
    }

    func move(from: IndexSet, to: Int) { saved.move(fromOffsets: from, toOffset: to); keep() }

    // MARK: Refresh

    func wake() async {
        async let place: Void = locate()
        await refreshAll(force: false)
        await place
    }

    func refreshAll(force: Bool) async {
        let list = pages
        await withTaskGroup(of: Void.self) { group in
            for place in list { group.addTask { await self.refresh(place, force: force) } }
        }
    }

    func locate() async {
        guard !isLocating else { return }
        isLocating = true
        defer { isLocating = false }
        do {
            let (place, moved) = try await locator.find(near: here)
            locationProblem = nil
            here = place
            keep()
            await refresh(place, force: moved)
        } catch {
            locationProblem = error.localizedDescription
        }
    }

    func refresh(_ place: Place, force: Bool) async {
        #if DEBUG
        if Shots.isMadeUp { weather[place.id] = Shots.weather(); return }
        #endif
        if busy.contains(place.id) { return }
        if !force, let old = weather[place.id], old.source == source, Date.now.timeIntervalSince(old.fetched) < 10 * 60 { return }
        busy.insert(place.id)
        defer { busy.remove(place.id) }
        let source = source
        do {
            // A task of its own: a view that goes away, or a finger that lets go, does not stop it half way.
            let new = try await Task { try await OpenMeteo.weather(for: place, source: source) }.value
            withAnimation(.smooth) { weather[place.id] = new }
            problems[place.id] = nil
            Self.cache(new, place)
            if place.id == pages.first?.id { RainAlerts.plan(new, place: place, on: rainAlerts) }
            share()
        } catch is CancellationError {
        } catch let error as URLError where error.code == .cancelled {
        } catch {
            #if DEBUG
            if Shots.isOn, weather[place.id] == nil { weather[place.id] = Shots.weather(); return }
            #endif
            problems[place.id] = error.localizedDescription
        }
    }

    // MARK: The last weather of each place, for the next start and for no connection

    private static func file(_ place: Place) -> URL {
        URL.cachesDirectory.appending(path: "weather-\(place.id.replacingOccurrences(of: ",", with: "_")).json")
    }

    private static func cached(_ place: Place) -> Weather? {
        guard let w = load(Weather.self, try? Data(contentsOf: file(place))), Date.now.timeIntervalSince(w.fetched) < 2 * 86_400 else { return nil }
        return w
    }

    private static func cache(_ weather: Weather, _ place: Place) { try? JSONEncoder().encode(weather).write(to: file(place), options: .atomic) }

    /// For the background: the place and the settings of the last time.
    nonisolated static func lastPlace() -> Place? {
        let d = UserDefaults.standard
        if let data = d.data(forKey: "here"), let p = try? JSONDecoder().decode(Place.self, from: data) { return p }
        return d.data(forKey: "places").flatMap { try? JSONDecoder().decode([Place].self, from: $0) }?.first
    }

    nonisolated static func lastSource() -> Source { UserDefaults.standard.string(forKey: "source").flatMap(Source.init) ?? .google }
}

// MARK: - Location

enum LocationError: LocalizedError {
    case denied, none
    var errorDescription: String? {
        switch self {
        case .denied: "Location is off for Sama. Turn it on in Settings, or add a city."
        case .none: "Your location could not be found. Add a city, or try again."
        }
    }
}

@MainActor
final class Locator: NSObject, @preconcurrency CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var waiting: [CheckedContinuation<CLLocation, Error>] = []

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    /// The place, and whether it is another one than before.
    func find(near old: Place?) async throws -> (Place, Bool) {
        let fix = try await withCheckedThrowingContinuation { (c: CheckedContinuation<CLLocation, Error>) in
            waiting.append(c)
            if waiting.count == 1 { start() }
        }
        if let old, CLLocation(latitude: old.latitude, longitude: old.longitude).distance(from: fix) < 2_000 { return (old, false) }
        let mark = try? await CLGeocoder().reverseGeocodeLocation(fix, preferredLocale: Clock.locale).first
        let name = mark?.locality ?? mark?.administrativeArea ?? mark?.name ?? "My location"
        return (Place(id: Place.hereID, name: name, region: mark?.country ?? "", latitude: fix.coordinate.latitude, longitude: fix.coordinate.longitude), true)
    }

    private func start() {
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .denied, .restricted: finish(.failure(LocationError.denied))
        default: manager.requestLocation()
        }
    }

    private func finish(_ result: Result<CLLocation, Error>) {
        let list = waiting
        waiting = []
        list.forEach { $0.resume(with: result) }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) { if !waiting.isEmpty, manager.authorizationStatus != .notDetermined { start() } }
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) { if let last = locations.last { finish(.success(last)) } }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        if let last = manager.location { finish(.success(last)) } else { finish(.failure(LocationError.none)) }
    }
}
