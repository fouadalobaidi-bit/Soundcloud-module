import SwiftUI
import CoreText

/// The outline of a text, so that glass can take its shape.
struct TextShape: Shape {
    let path: Path
    let size: CGSize

    private static let lock = NSLock()
    nonisolated(unsafe) private static var made: [String: TextShape] = [:]

    /// Reading outlines is slow, so each text is read once.
    static func of(_ text: String, size: CGFloat) -> TextShape {
        lock.lock()
        defer { lock.unlock() }
        // With Bold Text on, iOS makes each weight heavier by itself.
        let weight: UIFont.Weight = UIAccessibility.isBoldTextEnabled ? .regular : .semibold, key = "\(text) \(size) \(weight.rawValue)"
        if let old = made[key] { return old }
        let new = TextShape(text, size: size, weight: weight)
        made[key] = new
        return new
    }

    private init(_ text: String, size points: CGFloat, weight: UIFont.Weight) {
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
    /// One picture, made once: so it costs nothing while it moves. A widget is a picture already.
    var isFlat = true

    var body: some View {
        let shape = TextShape.of(text, size: size), edge = size * 0.3
        Group {
            if isFlat { glass(shape).padding(edge).drawingGroup().padding(-edge) } else { glass(shape) }
        }
        .accessibilityElement()
        .accessibilityLabel(text)
    }

    private func glass(_ shape: TextShape) -> some View {
        ZStack {
            shape.fill(.black.opacity(0.42)).blur(radius: size * 0.07).offset(y: size * 0.045)
                .overlay { shape.fill(.black).blendMode(.destinationOut) }.compositingGroup()
            shape.fill(LinearGradient(colors: [Color(red: 0.80, green: 0.85, blue: 1).opacity(0.56), Color(red: 0.86, green: 0.90, blue: 1).opacity(0.78)], startPoint: .top, endPoint: .bottom))
            rim(shape, 0.9, 0.2, 0.95)
            rim(shape, -0.8, -0.45, 0.9)
        }
        .frame(width: shape.size.width, height: shape.size.height)
    }

    /// The edge that faces the light: the shape, less a copy of it that is moved a little.
    private func rim(_ shape: TextShape, _ x: CGFloat, _ y: CGFloat, _ strength: Double) -> some View {
        shape.fill(.white.opacity(strength)).overlay { shape.fill(.black).offset(x: x, y: y).blendMode(.destinationOut) }.compositingGroup()
    }
}
