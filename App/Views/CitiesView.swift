import SwiftUI

struct CitiesView: View {
    @Environment(WeatherStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var go: (Place) -> Void

    @State private var text = ""
    @State private var hits: [Place] = []
    @State private var searching = false
    @State private var problem: String?
    @State private var settings = false

    var body: some View {
        NavigationStack {
            List {
                if text.trimmingCharacters(in: .whitespaces).count >= 2 { results } else { cities }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Palette.sheet.ignoresSafeArea())
            .navigationTitle("Cities")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Close", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) { Button("Settings", systemImage: "gearshape.fill") { settings = true } }
            }
            .searchable(text: $text, prompt: "Search for a city")
            .autocorrectionDisabled()
            .task(id: text) { await search() }
            .sheet(isPresented: $settings) { SettingsView() }
        }
        .tint(.white)
        .onAppear {
            #if DEBUG
            if Shots.name == "cities", store.saved.isEmpty { Shots.cities.forEach(store.add) }
            #endif
        }
    }

    @ViewBuilder private var results: some View {
        if let problem { Text(problem).foregroundStyle(.secondary).listRowBackground(Color.clear) }
        else if hits.isEmpty { Text(searching ? "Searching" : "No city has this name.").foregroundStyle(.secondary).listRowBackground(Color.clear) }
        ForEach(hits) { place in
            Button {
                store.add(place)
                go(place)
                dismiss()
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(place.name).font(.system(size: 18, weight: .semibold))
                    if !place.region.isEmpty { Text(place.region).font(.system(size: 14, weight: .medium)).foregroundStyle(.secondary) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .listRowBackground(Color.clear)
        }
    }

    @ViewBuilder private var cities: some View {
        if let here = store.here { row(here) }
        ForEach(store.saved) { row($0) }
            .onDelete { set in set.map { store.saved[$0] }.forEach(store.remove) }
            .onMove { store.move(from: $0, to: $1) }
        if store.pages.isEmpty { Text("No cities yet. Search for one above.").foregroundStyle(.secondary).listRowBackground(Color.clear).listRowSeparator(.hidden) }
    }

    private func row(_ place: Place) -> some View {
        Button {
            go(place)
            dismiss()
        } label: {
            TimelineView(.everyMinute) { line in CityRow(place: place, weather: store.weather[place.id], date: line.date) }
        }
        .buttonStyle(.plain)
        .listRowInsets(.init(top: 5, leading: 16, bottom: 5, trailing: 16))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private func search() async {
        let name = text.trimmingCharacters(in: .whitespaces)
        guard name.count >= 2 else { hits = []; problem = nil; return }
        searching = true
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        do { hits = try await OpenMeteo.search(name); problem = nil } catch { if !Task.isCancelled { problem = error.localizedDescription } }
        searching = false
    }
}

private struct CityRow: View {
    var place: Place, weather: Weather?, date: Date

    var body: some View {
        let now = weather?.current(at: date), day = weather?.today(at: date)
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(place.name).font(.system(size: 23, weight: .bold)).lineLimit(1)
                    if place.isHere { Image(systemName: "location.fill").font(.system(size: 13, weight: .bold)) }
                }
                Text(weather.map { Clock.time(date, $0.timeZone) } ?? place.region).font(.system(size: 14, weight: .semibold)).opacity(0.85)
                Spacer(minLength: 10)
                Text(now.map { Words.condition(code: $0.code, day: $0.isDay) } ?? "Loading").font(.system(size: 15, weight: .semibold)).opacity(0.95)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 0) {
                Text(Words.degrees(now?.temp)).font(.system(size: 46, weight: .semibold))
                Spacer(minLength: 4)
                Text("H:\(Words.degrees(day?.high)) L:\(Words.degrees(day?.low))").font(.system(size: 15, weight: .semibold)).opacity(0.95)
            }
        }
        .padding(16)
        .frame(height: 114)
        .background((weather.map { SkyLook($0, at: date) } ?? SkyLook()).gradient, in: .rect(cornerRadius: 24))
        .overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(.white.opacity(0.10), lineWidth: 0.8) }
        .contentShape(.rect(cornerRadius: 24))
    }
}

struct SettingsView: View {
    @Environment(WeatherStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var store = store
        let report = Vault.report
        NavigationStack {
            Form {
                Section {
                    Picker("Source", selection: $store.source) {
                        ForEach(Source.allCases) { source in
                            VStack(alignment: .leading) { Text(source.title); Text(source.detail).font(.footnote).foregroundStyle(.secondary) }.tag(source)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: { Text("Source") } footer: { Text("The rain card always compares Google, ECMWF, GFS and ICON, whatever you choose here.") }
                Section {
                    Toggle("Tell me before it rains", isOn: $store.rainAlerts)
                } footer: { Text("One notice, about 45 minutes before rain reaches your first city. iOS decides how often Sama can check in the background, so open the app now and then.") }
                Section {
                    LabeledContent("Shares data with the app", value: Vault.group.isShared ? "Yes" : "No")
                    if let report { LabeledContent(report.text, value: Clock.time(report.date, .current)) }
                } header: { Text("Widget") } footer: { Text(Vault.group.isShared ? "The widget shows what the app shows." : "This install keeps the two apart, so the widget gets its weather by itself.") }
                Section { Link("Weather data by Open-Meteo.com", destination: URL(string: "https://open-meteo.com/")!) } footer: { Text("Air quality: CAMS, by Open-Meteo.") }
            }
            .tint(Palette.accent)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done", systemImage: "checkmark") { dismiss() } } }
        }
    }
}
