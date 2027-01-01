import SwiftUI

enum Palette {
    static let accent = Color(red: 1.0, green: 0.76, blue: 0.33)
    static let dim = Color(red: 0.85, green: 0.89, blue: 1.0).opacity(0.72)
    static let rain = Color(red: 0.47, green: 0.78, blue: 1.0)
    static let sheet = Color(red: 0.075, green: 0.08, blue: 0.10)

    /// The same temperature has the same color on each screen.
    private static let steps: [(Double, SIMD3<Double>)] = [
        (-10, [0.45, 0.50, 0.98]), (0, [0.38, 0.68, 1.0]), (9, [0.40, 0.84, 0.90]), (17, [0.55, 0.88, 0.62]),
        (24, [1.0, 0.84, 0.40]), (32, [1.0, 0.62, 0.32]), (40, [1.0, 0.38, 0.33]), (48, [0.84, 0.20, 0.34]),
    ]

    static func temperature(_ value: Double) -> Color {
        let c: SIMD3<Double>
        if let j = steps.firstIndex(where: { $0.0 >= value }) {
            if j == 0 { c = steps[0].1 } else {
                let a = steps[j - 1], b = steps[j], t = (value - a.0) / (b.0 - a.0)
                c = a.1 + (b.1 - a.1) * t
            }
        } else { c = steps.last!.1 }
        return Color(red: c.x, green: c.y, blue: c.z)
    }

    static func temperatures(_ low: Double, _ high: Double) -> [Gradient.Stop] {
        let top = max(high, low + 0.1)
        return (0...8).map { let t = Double($0) / 8; return .init(color: temperature(low + (top - low) * t), location: t) }
    }
}

enum Clock {
    static let locale = Locale(identifier: "en_US")
    /// The iPhone's own choice of 12 or 24 hours.
    static let is24 = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current)?.contains("a") == false

    private static func text(_ date: Date, _ zone: TimeZone, _ format: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = zone
        f.dateFormat = format
        return f.string(from: date)
    }

    static func hour(_ date: Date, _ zone: TimeZone) -> String { text(date, zone, is24 ? "HH:00" : "ha") }
    static func time(_ date: Date, _ zone: TimeZone) -> String { text(date, zone, is24 ? "HH:mm" : "h:mma") }
    static func weekday(_ date: Date, _ zone: TimeZone) -> String { text(date, zone, "EEE") }
    static func letter(_ date: Date, _ zone: TimeZone) -> String { text(date, zone, "EEEEE") }
    static func number(_ date: Date, _ zone: TimeZone) -> String { text(date, zone, "d") }
    static func full(_ date: Date, _ zone: TimeZone) -> String { text(date, zone, "EEEE, MMMM d") }
}

/// A dark pane that lets the sky through.
struct Pane: ViewModifier {
    var radius: CGFloat = 26
    func body(content: Content) -> some View {
        content
            .background(Color(red: 0.05, green: 0.06, blue: 0.12).opacity(0.34), in: .rect(cornerRadius: radius))
            .overlay {
                RoundedRectangle(cornerRadius: radius)
                    .strokeBorder(LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0.03), .white.opacity(0.08)], startPoint: .top, endPoint: .bottom), lineWidth: 0.8)
            }
            .contentShape(.rect(cornerRadius: radius))
    }
}

extension View {
    func pane(_ radius: CGFloat = 26) -> some View { modifier(Pane(radius: radius)) }
}

struct SkyIcon: View {
    var sky: Sky
    var day: Bool = true
    var size: CGFloat = 22

    var body: some View {
        Image(systemName: sky.symbol(day: day))
            .symbolRenderingMode(.palette)
            .foregroundStyle(first, second, Palette.rain)
            .font(.system(size: size, weight: .semibold))
            .accessibilityLabel(sky.rawValue)
    }

    private var first: Color { sky == .clear && day ? Palette.accent : .white }
    private var second: Color {
        switch sky {
        case .partly: day ? Palette.accent : Color(red: 0.85, green: 0.88, blue: 1)
        case .storm: Palette.accent
        case .fog: .white.opacity(0.6)
        default: Palette.rain
        }
    }
}
