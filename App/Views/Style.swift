import SwiftUI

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
