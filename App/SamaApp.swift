import SwiftUI

@main
struct SamaApp: App {
    @State private var store = WeatherStore()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environment(store)
                .preferredColorScheme(.dark)
                .tint(Palette.accent)
                .environment(\.locale, Clock.locale)
        }
        .onChange(of: phase) { _, new in
            switch new {
            case .active: Task { await store.wake() }
            case .background: RainAlerts.planRefresh()
            default: break
            }
        }
        .backgroundTask(.appRefresh(RainAlerts.taskID)) {
            await RainAlerts.refreshInBackground()
        }
    }
}
