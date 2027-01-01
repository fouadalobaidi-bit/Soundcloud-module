import SwiftUI
import UIKit

/// A row of numbers that SwiftUI can turn into another row, step by step.
struct Row: VectorArithmetic {
    var v: [Double]
    static var zero: Row { Row(v: []) }

    private static func join(_ a: Row, _ b: Row, _ f: (Double, Double) -> Double) -> Row {
        Row(v: (0..<max(a.v.count, b.v.count)).map { f($0 < a.v.count ? a.v[$0] : 0, $0 < b.v.count ? b.v[$0] : 0) })
    }
    static func + (a: Row, b: Row) -> Row { join(a, b, +) }
    static func - (a: Row, b: Row) -> Row { join(a, b, -) }
    mutating func scale(by k: Double) { for i in v.indices { v[i] *= k } }
    var magnitudeSquared: Double { v.reduce(0) { $0 + $1 * $1 } }
}

/// A smooth line through one value for each hour. It never swings past a value, and it bends into the next day as a whole.
struct Curve: Shape {
    var row: Row
    var low: Double
    var high: Double
    var isFilled = false

    var animatableData: AnimatablePair<Row, AnimatablePair<Double, Double>> {
        get { .init(row, .init(low, high)) }
        set { row = newValue.first; low = newValue.second.first; high = newValue.second.second }
    }

    func path(in box: CGRect) -> Path {
        let v = row.v, n = v.count
        guard n > 2 else { return Path() }
        let span = max(0.001, high - low), dx = box.width / CGFloat(n - 1)
        let y = v.map { box.maxY - box.height * CGFloat(($0 - low) / span) }
        // Slopes of a monotone curve.
        let d = (0..<(n - 1)).map { y[$0 + 1] - y[$0] }
        var m = [CGFloat](repeating: 0, count: n)
        m[0] = d[0]
        m[n - 1] = d[n - 2]
        for i in 1..<(n - 1) { m[i] = d[i - 1] * d[i] <= 0 ? 0 : 2 * d[i - 1] * d[i] / (d[i - 1] + d[i]) }
        var p = Path()
        p.move(to: CGPoint(x: box.minX, y: y[0]))
        for i in 0..<(n - 1) {
            let x = box.minX + dx * CGFloat(i)
            p.addCurve(to: CGPoint(x: x + dx, y: y[i + 1]), control1: CGPoint(x: x + dx / 3, y: y[i] + m[i] / 3), control2: CGPoint(x: x + dx * 2 / 3, y: y[i + 1] - m[i + 1] / 3))
        }
        if isFilled {
            p.addLine(to: CGPoint(x: box.maxX, y: box.maxY))
            p.addLine(to: CGPoint(x: box.minX, y: box.maxY))
            p.closeSubpath()
        }
        return p
    }
}

/// One bar for each hour.
struct Bars: Shape {
    var row: Row
    var high: Double

    var animatableData: AnimatablePair<Row, Double> {
        get { .init(row, high) }
        set { row = newValue.first; high = newValue.second }
    }

    func path(in box: CGRect) -> Path {
        let slot = box.width / CGFloat(max(1, row.v.count)), w = min(9, slot * 0.58)
        var p = Path()
        for (i, v) in row.v.enumerated() where v > 0.0001 {
            let h = min(box.height, max(1.5, box.height * CGFloat(v / max(0.001, high))))
            p.addRoundedRect(in: CGRect(x: box.minX + slot * (CGFloat(i) + 0.5) - w / 2, y: box.maxY - h, width: w, height: h), cornerSize: CGSize(width: min(3, h / 2), height: min(3, h / 2)))
        }
        return p
    }
}

/// A chart of one day, drawn by hand: each part keeps its identity from day to day, so it moves and does not jump.
struct Plot: View {
    var values: [Double]
    var low: Double
    var high: Double
    var marks: [Double]
    var stops: [Gradient.Stop]
    var isBars = false
    var showsEnds = false
    /// The moment in hours after midnight, if the day is today, and the value at it.
    var now: Double?
    var nowValue: Double?
    var hourNames: [String]
    var name: (Double) -> String
    @Binding var picked: Int?

    static let side: CGFloat = 50
    private let foot: CGFloat = 24

    var body: some View {
        GeometryReader { box in
            let w = box.size.width - Plot.side, h = box.size.height - foot
            ZStack(alignment: .topLeading) {
                grid(w, h)
                if isBars {
                    Bars(row: Row(v: Array(values.prefix(24))), high: high).fill(gradient).frame(width: w, height: h).mask(alignment: .leading) { light(w) }
                } else {
                    Curve(row: Row(v: values), low: low, high: high, isFilled: true).fill(gradient).opacity(0.42).frame(width: w, height: h).clipped().mask(alignment: .leading) { light(w) }
                    line(.init(lineWidth: 5, lineCap: .round, lineJoin: .round, dash: [7, 10]), w, h).opacity(0.5)
                        .mask(alignment: .leading) { Rectangle().frame(width: edge(w)).padding(.leading, -4).padding(.vertical, -8) }
                    line(.init(lineWidth: 5, lineCap: .round, lineJoin: .round), w, h)
                        .mask(alignment: .leading) { Rectangle().padding(.trailing, -4).padding(.leading, now == nil ? -4 : edge(w)).padding(.vertical, -8) }
                }
                marker(w, h)
            }
            .contentShape(.rect)
            .onTapGesture { spot in let i = index(spot.x, w); picked = picked == i ? nil : i }
            .gesture(Scrub { x in picked = x.map { index($0, w) } })
        }
        .sensoryFeedback(.selection, trigger: picked) { _, new in new != nil }
    }

    private var gradient: LinearGradient { LinearGradient(stops: stops, startPoint: .bottom, endPoint: .top) }
    private func edge(_ w: CGFloat) -> CGFloat { w * CGFloat(min(24, max(0, now ?? 0)) / 24) }
    private func height(_ v: Double, _ h: CGFloat) -> CGFloat { h * (1 - CGFloat((v - low) / max(0.001, high - low))) }
    private func index(_ x: CGFloat, _ w: CGFloat) -> Int { let t = x / max(1, w) * 24; return min(isBars ? 23 : 24, max(0, Int(isBars ? t : t.rounded()))) }
    private func line(_ style: StrokeStyle, _ w: CGFloat, _ h: CGFloat) -> some View { Curve(row: Row(v: values), low: low, high: high).stroke(gradient, style: style).frame(width: w, height: h) }

    /// What has passed is dim.
    private func light(_ w: CGFloat) -> some View {
        HStack(spacing: 0) { Rectangle().opacity(0.48).frame(width: edge(w)); Rectangle() }
    }

    private func grid(_ w: CGFloat, _ h: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(marks.indices, id: \.self) { i in
                let y = height(marks[i], h)
                Rectangle().fill(.white.opacity(0.13)).frame(width: w, height: 0.7).offset(y: y)
                Text(name(marks[i])).font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary).contentTransition(.numericText())
                    .lineLimit(1).minimumScaleFactor(0.7).frame(width: Plot.side - 7, height: 16, alignment: .leading).offset(x: w + 7, y: y - 8)
            }
            ForEach(0..<4, id: \.self) { i in
                let x = w * CGFloat(i) / 4
                Path { p in p.move(to: .zero); p.addLine(to: CGPoint(x: 0, y: h)) }.stroke(.white.opacity(0.2), style: .init(lineWidth: 0.8, dash: [3, 3])).frame(width: 1, height: h).offset(x: x)
                Text(hourNames[i]).font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary).lineLimit(1).fixedSize().offset(x: x + 4, y: h + 6)
            }
        }
    }

    @ViewBuilder private func marker(_ w: CGFloat, _ h: CGFloat) -> some View {
        let spot = { (i: Int) in CGPoint(x: w * CGFloat(Double(i) + (isBars ? 0.5 : 0)) / 24, y: height(values[i], h)) }
        ZStack(alignment: .topLeading) {
            Rectangle().fill(.white.opacity(0.35)).frame(width: 1, height: h).offset(x: edge(w)).opacity(now == nil ? 0 : 1)
            if showsEnds, let top = values.indices.max(by: { values[$0] < values[$1] }), let bottom = values.indices.min(by: { values[$0] < values[$1] }) {
                ForEach([("H", top), ("L", bottom)], id: \.0) { name, i in
                    VStack(spacing: 2) {
                        Text(name).font(.system(size: 13, weight: .bold))
                        Circle().frame(width: 9, height: 9)
                    }
                    .foregroundStyle(.white.opacity(0.78)).fixedSize().position(x: spot(i).x, y: spot(i).y - 9).opacity(picked == nil ? 1 : 0)
                }
            }
            if !isBars, let now, let nowValue, picked == nil { dot.position(x: w * CGFloat(now / 24), y: height(nowValue, h)) }
            if let picked, values.indices.contains(picked) {
                Rectangle().fill(.white.opacity(0.7)).frame(width: 1.5, height: h).offset(x: spot(picked).x - 0.75)
                if !isBars { dot.position(spot(picked)) }
            }
        }
        .frame(width: w, height: h, alignment: .topLeading)
        .allowsHitTesting(false)
    }

    private var dot: some View { Circle().fill(.white).frame(width: 8, height: 8).padding(4).background(Palette.sheet, in: .circle) }
}

/// A sideways drag over a chart. Up and down stay with the page, so it scrolls as ever.
struct Scrub: UIGestureRecognizerRepresentable {
    var change: (CGFloat?) -> Void

    final class Judge: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard let pan = gesture as? UIPanGestureRecognizer else { return true }
            let v = pan.velocity(in: pan.view)
            return abs(v.x) > abs(v.y) * 1.2
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Judge { Judge() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        switch pan.state {
        case .began, .changed: change(context.converter.localLocation.x)
        default: change(nil)
        }
    }
}
