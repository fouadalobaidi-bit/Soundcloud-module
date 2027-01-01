import AppIntents
import Foundation

// In the app and in the widget: after an install is signed by another tool, iOS finds the settings of a widget only if both halves describe them.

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
