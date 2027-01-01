import Foundation
import UserNotifications
import BackgroundTasks
import WidgetKit

/// One notice before rain reaches the first place. It is planned at each refresh, in the app and in the background.
enum RainAlerts {
    static let taskID = "com.fezo.sama.refresh"
    private static let noticeID = "rain"

    static func ask() async -> Bool { (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false }

    static func plan(_ weather: Weather, place: Place, on: Bool) {
        let center = UNUserNotificationCenter.current(), store = UserDefaults.standard
        center.removePendingNotificationRequests(withIdentifiers: [noticeID])
        // A planned notice whose time has passed has been shown.
        let fired = store.double(forKey: "rainFire")
        if fired > 0, fired <= Date.now.timeIntervalSince1970 { store.set(store.double(forKey: "rainNext"), forKey: "rainTold") }
        store.set(0, forKey: "rainFire")
        guard on, let rain = weather.outlook(hours: 24), let start = rain.start, rain.agree >= 2 || rain.top >= 50 else { return }
        // Once for each rain: not again while the same one goes on or moves a little.
        let told = Date(timeIntervalSince1970: store.double(forKey: "rainTold"))
        guard abs(start.timeIntervalSince(told)) > 4 * 3600 else { return }

        let word = rain.isSnow ? "Snow" : "Rain", note = UNMutableNotificationContent()
        note.title = rain.isNow ? "\(word) now in \(place.name)" : "\(word) around \(Clock.hour(start, weather.timeZone)) in \(place.name)"
        note.body = "\(rain.agree) of \(rain.total) sources expect it, about \(Words.millimetres(rain.mm))."
        note.sound = .default
        let moment = start.addingTimeInterval(-45 * 60), wait = moment.timeIntervalSinceNow
        center.add(UNNotificationRequest(identifier: noticeID, content: note, trigger: wait > 5 ? UNTimeIntervalNotificationTrigger(timeInterval: wait, repeats: false) : nil))
        if wait > 5 {
            store.set(start.timeIntervalSince1970, forKey: "rainNext")
            store.set(moment.timeIntervalSince1970, forKey: "rainFire")
        } else { store.set(start.timeIntervalSince1970, forKey: "rainTold") }
    }

    static func planRefresh() {
        guard UserDefaults.standard.bool(forKey: "rainAlerts") else { return }
        let request = BGAppRefreshTaskRequest(identifier: taskID)
        request.earliestBeginDate = .now.addingTimeInterval(30 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    static func refreshInBackground() async {
        planRefresh()
        guard let place = WeatherStore.lastPlace(), let weather = try? await OpenMeteo.weather(for: place, source: WeatherStore.lastSource()) else { return }
        plan(weather, place: place, on: true)
        var state = Vault.read() ?? .init()
        state.weather[place.id] = weather.trimmed()
        Vault.write(state)
        WidgetCenter.shared.reloadAllTimelines()
    }
}
