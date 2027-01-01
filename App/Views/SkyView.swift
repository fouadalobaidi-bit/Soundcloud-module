import SwiftUI

/// What the shader needs to know.
struct SkyLook: Equatable {
    var sun = 0.7
    var cover = 0.15
    var rain = 0.0
    var dust = 0.0

    init() {}

    init(_ weather: Weather, at date: Date = .now) {
        let now = weather.current(at: date)
        sun = weather.sunHeight(at: date)
        switch now.sky {
        case .clear: cover = now.code == 0 ? 0.10 : 0.26
        case .partly: cover = 0.48
        case .cloudy: cover = 0.95
        case .fog: cover = 0.90
        case .drizzle: cover = 0.94; rain = 0.35
        case .rain: cover = 1.0; rain = 0.75
        case .snow: cover = 0.96; rain = 0.25
        case .storm: cover = 1.0; rain = 1.0
        }
        if let d = weather.air?.dust { dust = min(1, max(0, (d - 150) / 450)) }
    }
}

struct SkyView: View {
    var look: SkyLook
    var isHidden = false
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.scenePhase) private var phase
    private let born = Date.now.addingTimeInterval(-Double.random(in: 40...400))

    var body: some View {
        GeometryReader { box in
            TimelineView(.animation(minimumInterval: look.rain > 0 ? 1 / 30 : 1 / 20, paused: still || isHidden || phase != .active)) { line in
                Rectangle()
                    .fill(.black)
                    .colorEffect(ShaderLibrary.sky(.float2(box.size), .float(line.date.timeIntervalSince(born)), .float(look.sun), .float(look.cover), .float(look.rain), .float(look.dust)))
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// A calm copy of the sky for small places, such as the rows of the list of cities.
extension SkyLook {
    var gradient: LinearGradient {
        let day = min(1, max(0, (sun + 0.05) / 0.30)), dusk = exp(-pow(sun / 0.14, 2)), gray = min(1, max(0, (cover - 0.55) / 0.45)) * 0.9
        let mix = { (a: SIMD3<Double>, b: SIMD3<Double>, t: Double) in a + (b - a) * t }
        let color = { (night: SIMD3<Double>, noon: SIMD3<Double>, evening: SIMD3<Double>, cloud: SIMD3<Double>) -> Color in
            let c = mix(mix(mix(night, noon, day), evening, dusk * 0.95), cloud * (0.28 + 0.72 * day), gray)
            return Color(red: c.x, green: c.y, blue: c.z)
        }
        return LinearGradient(colors: [color([0.02, 0.025, 0.05], [0.10, 0.26, 0.54], [0.09, 0.10, 0.19], [0.20, 0.24, 0.30]),
                                       color([0.075, 0.085, 0.15], [0.28, 0.48, 0.72], [0.52, 0.25, 0.23], [0.34, 0.39, 0.46])], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}
