import SwiftUI

/// The sky of the app for places where its shader cannot run, such as a widget: the same sums, worked out once into a small picture.
enum SkyPicture {
    private typealias C = SIMD3<Double>

    private static func fract(_ v: Double) -> Double { v - v.rounded(.down) }
    private static func clamp(_ v: Double) -> Double { min(1, max(0, v)) }
    private static func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double { let t = clamp((x - a) / (b - a)); return t * t * (3 - 2 * t) }
    private static func mix(_ a: C, _ b: C, _ t: Double) -> C { a + (b - a) * t }

    private static func hash(_ x: Double, _ y: Double) -> Double {
        var px = fract(x * 123.34), py = fract(y * 345.45)
        let d = px * (px + 34.345) + py * (py + 34.345)
        px += d
        py += d
        return fract(px * py)
    }

    private static func noise(_ x: Double, _ y: Double) -> Double {
        let ix = x.rounded(.down), iy = y.rounded(.down), fx = x - ix, fy = y - iy, ux = fx * fx * (3 - 2 * fx), uy = fy * fy * (3 - 2 * fy)
        let a = hash(ix, iy), b = hash(ix + 1, iy), c = hash(ix, iy + 1), d = hash(ix + 1, iy + 1)
        return (a + (b - a) * ux) * (1 - uy) + (c + (d - c) * ux) * uy
    }

    private static func fbm(_ x0: Double, _ y0: Double, _ octaves: Int) -> Double {
        var x = x0, y = y0, v = 0.0, a = 0.5
        for _ in 0..<octaves {
            v += a * noise(x, y)
            (x, y) = (x * 1.6 + y * 1.2 + 17.3, -x * 1.2 + y * 1.6 + 9.1)
            a *= 0.5
        }
        return v
    }

    private static func layer(_ x: Double, _ y: Double, _ sx: Double, _ sy: Double, _ seed: Double, _ time: Double) -> Double {
        let px = x * sx + time + seed, py = y * sy + seed * 0.7, q = fbm(px * 0.9, py * 0.9, 3)
        return fbm(px + 1.9 * q, py + 1.2 * q + 4.2, 4)
    }

    private static func ramp(_ v: Double, _ a: C, _ b: C, _ c: C) -> C { v < 0.5 ? mix(a, b, smooth(0, 0.5, v)) : mix(b, c, smooth(0.5, 1, v)) }

    /// Red, green, blue and 255, row by row.
    static func pixels(_ look: SkyLook, width w: Int, height h: Int, seed: Double = 0) -> [UInt8] {
        let sun = look.sun, cover = look.cover, aspect = Double(h) / Double(w)
        let day = smooth(-0.05, 0.25, sun), dusk = exp(-(sun / 0.14) * (sun / 0.14)), heavy = smooth(0.5, 1, cover), gray = smooth(0.55, 1, cover) * 0.92
        var out = [UInt8](repeating: 255, count: w * h * 4)
        for j in 0..<h {
            let v = (Double(j) + 0.5) / Double(h)
            let noon = ramp(v, [0.10, 0.25, 0.52], [0.16, 0.35, 0.63], [0.26, 0.44, 0.66]), evening = ramp(v, [0.07, 0.09, 0.17], [0.27, 0.17, 0.27], [0.56, 0.24, 0.20]), dark = ramp(v, [0.008, 0.010, 0.022], [0.022, 0.028, 0.060], [0.075, 0.085, 0.150])
            var base = mix(mix(dark, noon, day), evening, dusk * 0.95)
            var cloudy = ramp(v, [0.19, 0.23, 0.29], [0.27, 0.32, 0.39], [0.33, 0.38, 0.45]) * (0.28 + 0.72 * day)
            cloudy = mix(cloudy, cloudy * C(1.15, 0.92, 0.92), dusk * 0.5)
            base = mix(mix(base, cloudy, gray), C(0.50, 0.37, 0.23) * (0.20 + 0.80 * day), look.dust * 0.72)
            for i in 0..<w {
                let u = (Double(i) + 0.5) / Double(w), x = u * max(1, 1 / aspect) * 0.9, y = v * max(1, aspect) * 0.9
                var c = base
                if cover > 0.02 {
                    let shape = layer(x, y, 1.5, 2.6, 3.1 + seed, 0) * 0.72 + layer(x, y, 3.0, 5.6, 11.7 + seed, 0) * 0.34, least = 0.64 - 0.30 * cover
                    let body = smooth(least, least + 0.26, shape) * smooth(0.02, 0.25, cover) * (1 - 0.35 * v)
                    let lit = mix(mix([0.20, 0.22, 0.30], [0.80, 0.84, 0.90], day), [0.70, 0.48, 0.48], dusk * 0.85)
                    let cloud = mix(lit, lit * C(0.60, 0.64, 0.72), smooth(0, 0.75, body) * 0.55 + 0.35 * heavy)
                    c = mix(c, mix(cloud, c, 0.2), body * (0.40 + 0.16 * cover))
                }
                let far = hypot(u - 0.86, (v - (0.70 - 0.60 * smooth(0, 0.55, clamp(sun)))) * aspect), glow = (exp(-far * 3.2) * 0.20 + exp(-far * 9) * 0.16) * smooth(-0.10, 0.12, sun) * (1 - smooth(0.35, 0.85, cover)) * (1 - 0.6 * look.dust)
                c += mix([1, 0.52, 0.26], [1, 0.90, 0.68], smooth(0.05, 0.35, sun)) * glow
                let grain = (hash(Double(i) * 0.731, Double(j) * 0.731) - 0.5) / 255, k = (j * w + i) * 4
                out[k] = UInt8(clamp(c.x + grain) * 255)
                out[k + 1] = UInt8(clamp(c.y + grain) * 255)
                out[k + 2] = UInt8(clamp(c.z + grain) * 255)
            }
        }
        return out
    }

    static func image(_ look: SkyLook, width: Int, height: Int, seed: Double = 0) -> CGImage? {
        guard let data = CGDataProvider(data: Data(pixels(look, width: width, height: height, seed: seed)) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: .init(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

/// The still sky: the picture, with crisp stars or rain over it.
struct StillSky: View {
    var look: SkyLook
    var seed = 0.0

    var body: some View {
        GeometryReader { box in
            let size = box.size, k = min(1, 190 / max(1, max(size.width, size.height)))
            ZStack {
                if size.width > 1, let image = SkyPicture.image(look, width: max(24, Int(size.width * k)), height: max(24, Int(size.height * k)), seed: seed) {
                    Image(decorative: image, scale: 1).resizable().interpolation(.high)
                }
                Canvas { c, size in
                    let count = Int(size.width * size.height / 900), night = min(1, max(0, (-look.sun - 0.02) / 0.23)) * (1 - min(1, max(0, (look.cover - 0.3) / 0.5)))
                    var n = 0.137
                    let next = { () -> CGFloat in n = (n * 9301.7 + 0.49297).truncatingRemainder(dividingBy: 1); return CGFloat(n) }
                    if night > 0.02 {
                        for _ in 0..<count {
                            let x = next() * size.width, y = next() * size.height * 0.72, r = 0.35 + next() * 0.55
                            c.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)), with: .color(.white.opacity(night * (0.25 + 0.6 * next()) * (1 - y / size.height))))
                        }
                    }
                    if look.rain > 0.05 {
                        for _ in 0..<Int(Double(count) * 0.7 * look.rain) {
                            let x = next() * size.width, y = next() * size.height, l = 7 + next() * 12
                            var p = Path()
                            p.move(to: CGPoint(x: x, y: y))
                            p.addLine(to: CGPoint(x: x - l * 0.10, y: y + l))
                            c.stroke(p, with: .linearGradient(Gradient(colors: [.white.opacity(0), .white.opacity(0.26)]), startPoint: CGPoint(x: x, y: y), endPoint: CGPoint(x: x, y: y + l)), style: .init(lineWidth: 0.9, lineCap: .round))
                        }
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}
