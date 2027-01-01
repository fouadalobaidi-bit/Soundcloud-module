import SwiftUI

/// Pull down: a drop leaves the Dynamic Island, its rays fill one by one, its neck gives way, and it hangs free as glass while the new weather comes.
struct Drop: View {
    var slide: Slide
    /// The lower edge of the island. On an iPhone without one the drop leaves the edge of the screen.
    var bottom: CGFloat

    var body: some View {
        let q = Double(min(1, slide.pull / Slide.ready)), fall = Fall(q, bottom)
        ZStack(alignment: .top) {
            Goo(bottom: bottom, y: slide.isFree ? bottom + 2 - 18 * (1 - slide.tail) : fall.y, radius: slide.isFree ? 7 : fall.radius, stretch: slide.isFree ? 1 : fall.stretch, join: slide.isFree ? 8 + 20 * slide.tail : fall.join)
                .opacity(slide.isFree ? (slide.tail > 0.01 ? 1 : 0) : q > 0.015 ? 1 : 0)
            if slide.isFree {
                Rays(part: 8, isTurning: true)
                    .opacity(slide.fade)
                    .frame(width: 52, height: 52)
                    .background { Circle().fill(.black).opacity(slide.ink) }
                    .glassEffect(.regular.tint(.white.opacity(0.14)), in: .circle)
                    .scaleEffect(x: slide.wide, y: slide.high)
                    .position(x: Goo.width / 2, y: slide.ball)
            } else {
                Rays(part: max(0, q - 0.30) / 0.66 * 8, isTurning: false).position(x: Goo.width / 2, y: fall.y)
            }
        }
        .frame(width: Goo.width, height: Goo.height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// The drop for a pull from 0 to 1: first it fills, then it falls, and its neck gets thin.
    struct Fall {
        var y: CGFloat, radius: CGFloat, stretch: CGFloat, join: CGFloat

        init(_ q: Double, _ bottom: CGFloat) {
            let smooth = { (a: Double, b: Double) -> Double in let t = min(1, max(0, (q - a) / (b - a))); return t * t * (3 - 2 * t) }
            radius = 7 + 18.5 * smooth(0, 0.55)
            y = bottom - 13 + 61 * pow(q, 1.05)
            stretch = 1 + 0.14 * smooth(0.6, 1)
            join = 14 + 26 * smooth(0, 0.5)
        }
    }
}

private struct Goo: View, Animatable {
    static let width: CGFloat = 220, height: CGFloat = 190
    var bottom: CGFloat
    var y: CGFloat, radius: CGFloat, stretch: CGFloat, join: CGFloat

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
        get { .init(.init(y, radius), .init(stretch, join)) }
        set { (y, radius, stretch, join) = (newValue.first.first, newValue.first.second, newValue.second.first, newValue.second.second) }
    }

    var body: some View {
        Rectangle().fill(.black)
            .colorEffect(ShaderLibrary.drop(.float2(CGSize(width: Goo.width, height: Goo.height)), .float(bottom), .float(y), .float(radius), .float(stretch), .float(join)))
            .frame(width: Goo.width, height: Goo.height)
    }
}

/// 8 rays. They come one after the other, and then they turn.
private struct Rays: View {
    var part: Double
    var isTurning: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !isTurning)) { line in
            let turn = isTurning ? Int(line.date.timeIntervalSinceReferenceDate * 9) % 8 : 0
            ZStack {
                ForEach(0..<8, id: \.self) { i in
                    Capsule().fill(.white)
                        .frame(width: 2.4, height: 7.6)
                        .offset(y: -8)
                        .rotationEffect(.degrees(Double(i) * 45))
                        .opacity(isTurning ? 0.28 + 0.72 * Double((i - turn + 15) % 8) / 7 : min(1, max(0, part - Double(i))))
                }
            }
            .frame(width: 26, height: 26)
        }
    }
}
