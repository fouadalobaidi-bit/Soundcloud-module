import SwiftUI

struct SkyView: View {
    var look: SkyLook
    var isHidden = false
    private let motion = Motion.shared
    #if DEBUG
    private let isStill = Shots.isStill
    #else
    private let isStill = false
    #endif
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.scenePhase) private var phase
    private let born = Date.now.addingTimeInterval(-Double.random(in: 40...400))

    var body: some View {
        GeometryReader { box in
            TimelineView(.animation(minimumInterval: look.rain > 0 ? 1 / 30 : 1 / 20, paused: still || isHidden || isStill || motion.isScrolling || phase != .active)) { line in
                Rectangle()
                    .fill(.black)
                    .colorEffect(ShaderLibrary.sky(.float2(box.size), .float(line.date.timeIntervalSince(born)), .float(look.sun), .float(look.cover), .float(look.rain), .float(look.dust)))
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}
