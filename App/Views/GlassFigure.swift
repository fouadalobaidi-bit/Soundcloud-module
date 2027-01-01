import SwiftUI
import CoreText

/// The outline of a text, so that glass can take its shape.
struct TextShape: Shape {
    let path: Path
    let size: CGSize

    init(_ text: String, size points: CGFloat, weight: UIFont.Weight = .semibold) {
        let font = UIFont.systemFont(ofSize: points, weight: weight)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font, .kern: -points * 0.02]))
        let all = CGMutablePath()
        for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
            let count = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: count), spots = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: 0), &spots)
            for (glyph, spot) in zip(glyphs, spots) {
                if let outline = CTFontCreatePathForGlyph(font as CTFont, glyph, nil) { all.addPath(outline, transform: CGAffineTransform(translationX: spot.x, y: spot.y)) }
            }
        }
        let box = all.isEmpty ? .zero : all.boundingBoxOfPath
        var flip = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: -box.minX, ty: box.maxY)
        path = Path(all.copy(using: &flip) ?? all)
        size = box.size
    }

    func path(in rect: CGRect) -> Path { path.offsetBy(dx: rect.midX - size.width / 2, dy: rect.midY - size.height / 2) }
}

/// The temperature as a piece of frosted glass, lit from the left and from below.
struct GlassFigure: View {
    var text: String
    var size: CGFloat

    var body: some View {
        let shape = TextShape(text, size: size)
        ZStack {
            shape.fill(.black.opacity(0.42)).blur(radius: size * 0.07).offset(y: size * 0.045)
                .mask { Rectangle().padding(-size).overlay { shape.blendMode(.destinationOut) }.compositingGroup() }
            Color.clear.glassEffect(.clear, in: shape)
            shape.fill(LinearGradient(colors: [Color(red: 0.80, green: 0.85, blue: 1).opacity(0.52), Color(red: 0.86, green: 0.90, blue: 1).opacity(0.74)], startPoint: .top, endPoint: .bottom))
            rim(0.9, 0.2, 0.95)
            rim(-0.8, -0.45, 0.9)
        }
        .frame(width: shape.size.width, height: shape.size.height)
        .accessibilityElement()
        .accessibilityLabel(text)
    }

    /// The edge that faces the light: the shape, less a copy of it that is moved a little.
    private func rim(_ x: CGFloat, _ y: CGFloat, _ strength: Double) -> some View {
        let shape = TextShape(text, size: size)
        return shape.fill(.white.opacity(strength)).overlay { shape.fill(.black).offset(x: x, y: y).blendMode(.destinationOut) }.compositingGroup()
    }
}
