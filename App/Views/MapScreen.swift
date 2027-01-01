import SwiftUI
import MapKit

enum Layer: String, CaseIterable, Identifiable {
    case rain, temperature, wind
    var id: String { rawValue }
    var title: String { switch self { case .rain: "Rain"; case .temperature: "Temperature"; case .wind: "Wind" } }
    var icon: String { switch self { case .rain: "umbrella.fill"; case .temperature: "thermometer.medium"; case .wind: "wind" } }
}

/// The values of a grid of points, for the next 24 hours.
struct Field: Equatable {
    var rect: MKMapRect
    var rows: Int, columns: Int
    var spots: [OpenMeteo.Spot]
    var id = UUID()
    static func == (a: Field, b: Field) -> Bool { a.id == b.id }

    func value(_ layer: Layer, _ row: Int, _ column: Int, _ hour: Int) -> Double {
        guard let s = spots[safe: row * columns + column] else { return 0 }
        return switch layer { case .rain: s.mm[safe: hour] ?? 0; case .temperature: s.temp[safe: hour] ?? 0; case .wind: s.wind[safe: hour] ?? 0 }
    }

    /// The color over the map, smooth between the points. It fades out at the edge.
    func image(_ layer: Layer, _ hour: Int) -> CGImage? {
        let w = 420, h = 480, top = layer == .rain ? 8.0 : 60.0, low = layer == .temperature ? -20.0 : 0.0
        let inks = (0...255).map { Field.ink(layer, low + (top - low) * Double($0) / 255) }
        let grid = (0..<rows).map { r in (0..<columns).map { value(layer, r, $0, hour) } }
        let across = (0..<w).map { x -> (Int, Double) in let f = Double(x) / Double(w - 1) * Double(columns - 1), c = min(columns - 2, Int(f)); return (c, ease(f - Double(c))) }
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        for y in 0..<h {
            let f = Double(y) / Double(h - 1) * Double(rows - 1), r = min(rows - 2, Int(f)), ty = ease(f - Double(r)), line = grid[r], under = grid[r + 1]
            for x in 0..<w {
                let (c, tx) = across[x], a = line[c] * (1 - tx) + line[c + 1] * tx, b = under[c] * (1 - tx) + under[c + 1] * tx, v = a * (1 - ty) + b * ty
                let side = min(1, Double(min(min(x, w - 1 - x), min(y, h - 1 - y))) / 40), (color, alpha) = inks[min(255, max(0, Int((v - low) / (top - low) * 255)))], q = alpha * side, i = (y * w + x) * 4
                pixels[i] = UInt8(color.x * q * 255); pixels[i + 1] = UInt8(color.y * q * 255); pixels[i + 2] = UInt8(color.z * q * 255); pixels[i + 3] = UInt8(q * 255)
            }
        }
        guard let data = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: .init(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    private func ease(_ t: Double) -> Double { t * t * (3 - 2 * t) }

    private static func ink(_ layer: Layer, _ v: Double) -> (SIMD3<Double>, Double) {
        switch layer {
        case .temperature:
            let c = UIColor(Palette.temperature(v)).cgColor.components ?? [1, 1, 1]
            return (SIMD3(Double(c[0]), Double(c[1]), Double(c[2])), 0.50)
        case .rain:
            let t = min(1, v / 4)
            return ([0.28 + 0.36 * t, 0.70 - 0.36 * t, 1.0], 0.78 * min(1, v / 0.25) * (0.35 + 0.65 * sqrt(t)))
        case .wind:
            let t = min(1, v / 50)
            return ([0.45 + 0.50 * t, 0.85 - 0.45 * t, 0.80 - 0.25 * t], 0.10 + 0.5 * t)
        }
    }
}

struct MapScreen: View {
    @Environment(WeatherStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var place: Place?

    @State private var layer: Layer = {
        #if DEBUG
        if Shots.metric == .temperature { return .temperature }
        #endif
        return .rain
    }()
    @State private var hour = 0.0
    @State private var field: Field?
    @State private var problem: String?
    @State private var loading = false
    @State private var wanted: MKMapRect?

    var body: some View {
        ZStack {
            WeatherMap(center: place, places: store.pages, field: field, layer: layer, hour: Int(hour)) { wanted = $0 }.ignoresSafeArea()
            VStack(spacing: 10) {
                HStack {
                    Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 17, weight: .bold)).frame(width: 46, height: 46).contentShape(.circle) }.buttonStyle(.plain).glassEffect(.regular.interactive(), in: .circle).accessibilityLabel("Close")
                    Spacer()
                    if loading { ProgressView().frame(width: 46, height: 46).glassEffect(.regular, in: .circle) }
                    Menu {
                        Picker("Layer", selection: $layer) { ForEach(Layer.allCases) { Label($0.title, systemImage: $0.icon).tag($0) } }
                    } label: { Image(systemName: layer.icon).font(.system(size: 18, weight: .semibold)).foregroundStyle(.white).frame(width: 46, height: 46).contentShape(.circle) }.glassEffect(.regular.interactive(), in: .circle).accessibilityLabel("Layer")
                }
                Spacer()
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(layer.title).font(.system(size: 18, weight: .bold))
                        Spacer()
                        Text(time).font(.system(size: 16, weight: .semibold)).monospacedDigit()
                    }
                    if let problem { Text(problem).font(.system(size: 14, weight: .medium)).foregroundStyle(.secondary) } else {
                        Slider(value: $hour, in: 0...23, step: 1) { Text("Hour") }.tint(Palette.accent)
                        Text(note).font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                    }
                }
                .padding(18)
                .glassEffect(.regular, in: .rect(cornerRadius: 28))
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 6)
        }
        .task(id: wanted.map { "\(Int($0.midX / 1000)),\(Int($0.midY / 1000)),\(Int($0.width / 1000))" }) { await load() }
        .preferredColorScheme(.dark)
    }

    private var time: String {
        guard let start = field?.spots.first?.start else { return "Now" }
        let date = start.addingTimeInterval(hour * 3600), zone = place.flatMap { store.weather[$0.id]?.timeZone } ?? .current
        return hour == 0 ? "Now" : Clock.weekday(date, zone) + " " + Clock.hour(date, zone)
    }

    private var note: String {
        guard let field else { return "Loading the next 24 hours" }
        guard layer == .rain else { return layer == .wind ? "km/h, in the next 24 hours" : "°C, in the next 24 hours" }
        return field.spots.contains { ($0.mm[safe: Int(hour)] ?? 0) >= 0.1 } ? "mm in an hour. It is a forecast, not a radar." : "No rain on this map at this hour."
    }

    private func load() async {
        guard let wanted else { return }
        // Nothing new while the map stays inside what is loaded.
        if let old = field, old.rect.contains(wanted), old.rect.width < wanted.width * 3 { return }
        try? await Task.sleep(for: .milliseconds(500))
        guard !Task.isCancelled else { return }
        loading = true
        defer { loading = false }
        let rect = wanted.insetBy(dx: -wanted.width * 0.22, dy: -wanted.height * 0.12).intersection(.world), rows = 8, columns = 6
        let points = (0..<rows).flatMap { r in (0..<columns).map { c in MKMapPoint(x: rect.minX + rect.width * Double(c) / Double(columns - 1), y: rect.minY + rect.height * Double(r) / Double(rows - 1)).coordinate } }.map { (latitude: $0.latitude, longitude: $0.longitude) }
        do {
            let spots = try await OpenMeteo.spots(points)
            guard spots.count == points.count, !Task.isCancelled else { return }
            field = Field(rect: rect, rows: rows, columns: columns, spots: spots)
            problem = nil
        } catch { if !Task.isCancelled, field == nil { problem = error.localizedDescription } }
    }
}

// MARK: - The map itself

private final class Tint: NSObject, MKOverlay {
    let boundingMapRect: MKMapRect, image: CGImage
    var coordinate: CLLocationCoordinate2D { MKMapPoint(x: boundingMapRect.midX, y: boundingMapRect.midY).coordinate }
    init(_ rect: MKMapRect, _ image: CGImage) { boundingMapRect = rect; self.image = image }
}

private final class TintRenderer: MKOverlayRenderer {
    override func draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in context: CGContext) {
        guard let tint = overlay as? Tint else { return }
        let r = rect(for: tint.boundingMapRect)
        context.interpolationQuality = .high
        context.translateBy(x: r.minX, y: r.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(tint.image, in: CGRect(origin: .zero, size: r.size))
    }
}

/// A veil over the whole map, so that the colors and the numbers stand out.
private final class Shade: NSObject, MKOverlay {
    let boundingMapRect = MKMapRect.world
    let coordinate = CLLocationCoordinate2D(latitude: 0, longitude: 0)
}

private final class ShadeRenderer: MKOverlayRenderer {
    override func draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in context: CGContext) {
        context.setFillColor(UIColor(red: 0.03, green: 0.04, blue: 0.08, alpha: 0.46).cgColor)
        context.fill(rect(for: mapRect))
    }
}

private final class Mark: NSObject, MKAnnotation {
    let coordinate: CLLocationCoordinate2D, text: String, name: String?
    init(_ coordinate: CLLocationCoordinate2D, _ text: String, name: String? = nil) { self.coordinate = coordinate; self.text = text; self.name = name }
}

private struct WeatherMap: UIViewRepresentable {
    var center: Place?, places: [Place], field: Field?, layer: Layer, hour: Int
    var moved: (MKMapRect) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(moved) }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        let look = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        look.pointOfInterestFilter = .excludingAll
        map.preferredConfiguration = look
        map.overrideUserInterfaceStyle = .dark
        map.isRotateEnabled = false
        map.isPitchEnabled = false
        map.showsCompass = false
        map.layoutMargins = .init(top: 60, left: 10, bottom: 128, right: 10)
        map.addOverlay(Shade(), level: .aboveRoads)
        let spot = CLLocationCoordinate2D(latitude: center?.latitude ?? 33.3, longitude: center?.longitude ?? 44.4)
        map.setRegion(MKCoordinateRegion(center: spot, span: .init(latitudeDelta: 9, longitudeDelta: 7)), animated: false)
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        let key = "\(field?.id.uuidString ?? "")\(layer.rawValue)\(hour)\(places.count)"
        guard context.coordinator.key != key else { return }
        context.coordinator.key = key
        map.removeOverlays(map.overlays.filter { $0 is Tint })
        map.removeAnnotations(map.annotations)
        guard let field else { return }
        if let image = field.image(layer, hour) { map.addOverlay(Tint(field.rect, image), level: .aboveRoads) }
        var marks: [Mark] = []
        for r in 1..<(field.rows - 1) {
            for c in 1..<(field.columns - 1) where (r + c) % 2 == 0 {
                let s = field.spots[r * field.columns + c], v = field.value(layer, r, c, hour)
                if layer == .rain, v < 0.1 { continue }
                marks.append(Mark(.init(latitude: s.latitude, longitude: s.longitude), layer == .temperature ? Words.degrees(v) : layer == .rain ? String(format: v >= 10 ? "%.0f" : "%.1f", v) : "\(Int(v.rounded()))"))
            }
        }
        map.addAnnotations(marks)
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var key = ""
        private let moved: (MKMapRect) -> Void
        init(_ moved: @escaping (MKMapRect) -> Void) { self.moved = moved }

        func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) { let rect = mapView.visibleMapRect; if rect.width > 0 { DispatchQueue.main.async { self.moved(rect) } } }
        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer { overlay is Shade ? ShadeRenderer(overlay: overlay) : TintRenderer(overlay: overlay) }
        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard let mark = annotation as? Mark else { return nil }
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: "mark") ?? MKAnnotationView(annotation: mark, reuseIdentifier: "mark")
            view.annotation = mark
            view.subviews.forEach { $0.removeFromSuperview() }
            let label = UILabel()
            label.text = mark.text
            label.font = .systemFont(ofSize: 14, weight: .bold)
            label.textColor = .white
            label.shadowColor = UIColor.black.withAlphaComponent(0.5)
            label.shadowOffset = .init(width: 0, height: 1)
            label.sizeToFit()
            label.center = .zero
            view.addSubview(label)
            view.isUserInteractionEnabled = false
            view.displayPriority = .required
            return view
        }
    }
}
