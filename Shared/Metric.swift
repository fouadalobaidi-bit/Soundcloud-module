import Foundation

enum Metric: String, CaseIterable, Identifiable {
    case temperature, rain, wind, humidity, uv, pressure
    var id: String { rawValue }

    var title: String {
        switch self {
        case .temperature: "Temperature"
        case .rain: "Rain"
        case .wind: "Wind"
        case .humidity: "Humidity"
        case .uv: "UV index"
        case .pressure: "Pressure"
        }
    }

    var caption: String {
        switch self {
        case .temperature: "Temperature (°C)"
        case .rain: "Chance of rain"
        case .wind: "Wind (km/h)"
        case .humidity: "Humidity (%)"
        case .uv: "UV index"
        case .pressure: "Pressure (hPa)"
        }
    }

    var icon: String {
        switch self {
        case .temperature: "thermometer.medium"
        case .rain: "umbrella.fill"
        case .wind: "wind"
        case .humidity: "humidity.fill"
        case .uv: "sun.max.fill"
        case .pressure: "gauge.with.dots.needle.bottom.50percent"
        }
    }

    func value(_ hour: Hour, feels: Bool = false) -> Double? {
        switch self {
        case .temperature: feels ? hour.feels : hour.temp
        case .rain: hour.mm
        case .wind: hour.wind
        case .humidity: hour.humidity
        case .uv: hour.uv
        case .pressure: hour.pressure
        }
    }

    func text(_ value: Double?) -> String {
        guard let value else { return "–" }
        switch self {
        case .temperature: return Words.degrees(value)
        case .rain: return Words.millimetres(value)
        case .wind: return "\(Int(value.rounded())) km/h"
        case .humidity: return "\(Int(value.rounded()))%"
        case .uv: return "\(Int(value.rounded()))"
        case .pressure: return "\(Int(value.rounded())) hPa"
        }
    }

    /// The ends of the chart, and the lines between them.
    func scale(_ values: [Double]) -> (low: Double, high: Double, marks: [Double]) {
        let least = values.min() ?? 0, most = values.max() ?? 1
        var low: Double, high: Double
        switch self {
        case .temperature: (low, high) = (least - 4, most + 6)
        case .rain: (low, high) = (0, max(2, most * 1.25))
        case .wind: (low, high) = (0, max(20, most * 1.25))
        case .humidity: (low, high) = (0, 100)
        case .uv: (low, high) = (0, max(8, most + 2))
        case .pressure: (low, high) = (least - 4, most + 4)
        }
        let steps: [Double] = [0.5, 1, 2, 3, 5, 10, 20, 25, 50, 100]
        let step = steps.first { (high - low) / $0 <= 8 } ?? 200
        low = (low / step).rounded(.down) * step
        high = (high / step).rounded(.up) * step
        return (low, high, Array(stride(from: low, through: high + step / 100, by: step)))
    }
}
