import SwiftUI

/// What the sheet of the conditions opens with.
struct Detail: Identifiable, Equatable {
    var place: Place
    var day: Date?
    var metric: Metric
    var id: String { place.id + metric.rawValue + "\(day?.timeIntervalSince1970 ?? 0)" }
}

enum Screen: String, Identifiable { case map, cities; var id: String { rawValue } }

struct HomeView: View {
    @Environment(WeatherStore.self) private var store
    @Environment(\.scenePhase) private var phase
    @State private var page: String?
    @State private var detail: Detail?
    @State private var screen: Screen?

    private var place: Place? { store.pages.first { $0.id == page } ?? store.pages.first }
    private var look: SkyLook { place.flatMap { store.weather[$0.id] }.map { SkyLook($0) } ?? SkyLook() }

    var body: some View {
        GeometryReader { box in
            ZStack(alignment: .bottom) {
                SkyView(look: shownLook, isHidden: screen != nil)
                if store.pages.isEmpty {
                    Welcome(add: { screen = .cities })
                } else {
                    ScrollView(.horizontal) {
                        LazyHStack(spacing: 0) {
                            ForEach(store.pages) { place in
                                CityPage(place: place, safe: box.safeAreaInsets) { detail = $0 }
                                    .frame(width: box.size.width + box.safeAreaInsets.leading + box.safeAreaInsets.trailing)
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .scrollTargetBehavior(.paging)
                    .scrollPosition(id: $page)
                    .scrollIndicators(.hidden)
                    .ignoresSafeArea()
                }
                BottomBar(pages: store.pages, current: place?.id, open: { screen = $0 }, go: { id in withAnimation(.smooth) { page = id } })
            }
        }
        .task { await store.wake(); showShot() }
        .overlay {
            #if DEBUG
            if Shots.name == "widgets" { WidgetBoard().ignoresSafeArea() }
            #endif
        }
        .task { // while the app is open, the weather stays fresh by itself
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(120))
                if phase == .active { await store.refreshAll(force: false) }
            }
        }
        .onOpenURL { url in
            let id = url.lastPathComponent
            detail = nil
            screen = nil
            if store.pages.contains(where: { $0.id == id }) { page = id }
        }
        .sheet(item: $detail) { ConditionsSheet(detail: $0) }
        .fullScreenCover(item: $screen) { which in
            switch which {
            case .map: MapScreen(place: place)
            case .cities: CitiesView { page = $0.id }
            }
        }
    }

    private var shownLook: SkyLook {
        #if DEBUG
        Shots.look ?? look
        #else
        look
        #endif
    }

    private func showShot() {
        #if DEBUG
        switch Shots.name {
        case "map": screen = .map
        case "cities": screen = .cities
        case "sheet", "sheetrain", "sheetday":
            if let place { detail = Detail(place: place, day: Shots.name == "sheetday" ? store.weather[place.id]?.upcomingDays().dropFirst(3).first?.date : nil, metric: Shots.name == "sheetrain" ? .wind : .temperature) }
        default: break
        }
        #endif
    }
}

private struct Welcome: View {
    @Environment(WeatherStore.self) private var store
    var add: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            if store.isLocating, store.locationProblem == nil {
                ProgressView().controlSize(.large)
                Text("Finding you").font(.title3.weight(.semibold))
            } else {
                Image(systemName: "location.slash.fill").font(.system(size: 40, weight: .semibold))
                Text(store.locationProblem ?? "Add a city to start.").font(.headline).multilineTextAlignment(.center)
                Button("Add a city", action: add).buttonStyle(.glassProminent).foregroundStyle(.black).fontWeight(.semibold)
                Button("Try my location again") { Task { await store.locate() } }.font(.subheadline)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct BottomBar: View {
    var pages: [Place]
    var current: String?
    var open: (Screen) -> Void
    var go: (String) -> Void

    var body: some View {
        GlassEffectContainer(spacing: 8) {
            HStack {
                button("map.fill", "Map") { open(.map) }
                Spacer()
                if pages.count > 1 {
                    HStack(spacing: 9) {
                        ForEach(pages) { place in
                            Image(systemName: place.isHere ? "location.fill" : "circle.fill")
                                .font(.system(size: place.isHere ? 11 : 7, weight: .bold))
                                .opacity(place.id == current ? 1 : 0.38)
                                .frame(minWidth: 14, minHeight: 44)
                                .contentShape(.rect)
                                .onTapGesture { go(place.id) }
                        }
                    }
                    .padding(.horizontal, 16)
                    .glassEffect(.regular, in: .capsule)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("City \((pages.firstIndex { $0.id == current } ?? 0) + 1) of \(pages.count)")
                }
                Spacer()
                button("list.bullet", "Cities") { open(.cities) }
            }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 4)
    }

    private func button(_ icon: String, _ name: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 19, weight: .semibold)).frame(width: 50, height: 50).contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(name)
    }
}
