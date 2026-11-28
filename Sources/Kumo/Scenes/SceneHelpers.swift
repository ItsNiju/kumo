import SwiftUI

// MARK: - Deterministic randomness
// Every scene is a pure function of time: particle i's position is computed from
// hash(i) and t, so there's no per-frame state to manage and pausing is free.

@inline(__always)
func hash01(_ i: Int, _ salt: Int = 0) -> Double {
    var x = UInt64(bitPattern: Int64((i &* 73_856_093) ^ (salt &* 19_349_663) ^ 0x5bd1e995))
    x = (x ^ (x >> 30)) &* 0xbf58476d1ce4e5b9
    x = (x ^ (x >> 27)) &* 0x94d049bb133111eb
    x = x ^ (x >> 31)
    return Double(x >> 11) / Double(UInt64(1) << 53)
}

@inline(__always) func fract(_ x: Double) -> Double { x - floor(x) }

@inline(__always) func wrap(_ x: Double, _ m: Double) -> Double {
    let r = x.truncatingRemainder(dividingBy: m)
    return r < 0 ? r + m : r
}

@inline(__always) func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }

func noise1(_ x: Double, _ salt: Int) -> Double {
    let i = Int(floor(x))
    let f = x - floor(x)
    let u = f * f * (3 - 2 * f)
    return lerp(hash01(i, salt), hash01(i + 1, salt), u)
}

func fbm(_ x: Double, salt: Int, octaves: Int = 3) -> Double {
    var amp = 0.5, freq = 1.0, sum = 0.0, norm = 0.0
    for o in 0..<octaves {
        sum += amp * noise1(x * freq, salt + o * 17)
        norm += amp
        amp *= 0.5
        freq *= 2
    }
    return sum / norm
}

// MARK: - Drawing helpers

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xff) / 255,
            green: Double((hex >> 8) & 0xff) / 255,
            blue: Double(hex & 0xff) / 255,
            opacity: alpha
        )
    }
}

func circle(_ c: CGPoint, _ r: CGFloat) -> Path {
    Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
}

func vGradient(_ stops: [(UInt32, Double)], from y0: CGFloat, to y1: CGFloat) -> GraphicsContext.Shading {
    .linearGradient(
        Gradient(stops: stops.map { .init(color: Color(hex: $0.0), location: $0.1) }),
        startPoint: CGPoint(x: 0, y: y0),
        endPoint: CGPoint(x: 0, y: y1)
    )
}

func fillSky(_ ctx: inout GraphicsContext, _ s: CGSize, _ stops: [(UInt32, Double)]) {
    ctx.fill(Path(CGRect(origin: .zero, size: s)), with: vGradient(stops, from: 0, to: s.height))
}

/// Mountain / hill silhouette made from layered value noise.
func ridge(width w: CGFloat, height h: CGFloat, base: CGFloat, amp: CGFloat,
           freq: Double, salt: Int, offset: Double = 0, step: CGFloat = 6) -> Path {
    var p = Path()
    p.move(to: CGPoint(x: -step, y: h))
    var x: CGFloat = -step
    while x <= w + step {
        let n = fbm(Double(x / w) * freq + offset, salt: salt, octaves: 4)
        p.addLine(to: CGPoint(x: x, y: base - amp * CGFloat(n)))
        x += step
    }
    p.addLine(to: CGPoint(x: w + step, y: h))
    p.closeSubpath()
    return p
}

/// Twinkling stars, batched into a few opacity buckets so we only issue ~5 fills.
func drawStars(_ ctx: inout GraphicsContext, count: Int, rect: CGRect, t: Double, salt: Int,
               maxR: CGFloat, fadeDown: Bool = true, color: Color = .white) {
    var buckets = Array(repeating: Path(), count: 5)
    for i in 0..<count {
        let x = rect.minX + hash01(i, salt) * rect.width
        let y = rect.minY + hash01(i, salt + 1) * rect.height
        let tw = 0.5 + 0.5 * sin(t * (0.6 + hash01(i, salt + 2) * 2.2) + hash01(i, salt + 3) * 6.283)
        var b = hash01(i, salt + 4) * 0.6 + tw * 0.4
        if fadeDown { b *= 1 - 0.7 * Double((y - rect.minY) / max(rect.height, 1)) }
        let r = CGFloat(0.4 + hash01(i, salt + 5) * 0.6) * maxR
        buckets[min(4, Int(b * 5))].addEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
    }
    for (k, p) in buckets.enumerated() {
        ctx.fill(p, with: .color(color.opacity(0.12 + Double(k) * 0.2)))
    }
}

/// Simple 4-point sparkle.
func sparklePath(_ c: CGPoint, _ r: CGFloat) -> Path {
    var p = Path()
    let k = r * 0.22
    p.move(to: CGPoint(x: c.x, y: c.y - r))
    p.addQuadCurve(to: CGPoint(x: c.x + r, y: c.y), control: CGPoint(x: c.x + k, y: c.y - k))
    p.addQuadCurve(to: CGPoint(x: c.x, y: c.y + r), control: CGPoint(x: c.x + k, y: c.y + k))
    p.addQuadCurve(to: CGPoint(x: c.x - r, y: c.y), control: CGPoint(x: c.x - k, y: c.y + k))
    p.addQuadCurve(to: CGPoint(x: c.x, y: c.y - r), control: CGPoint(x: c.x - k, y: c.y - k))
    p.closeSubpath()
    return p
}

@inline(__always)
func quadPoint(_ a: CGPoint, _ c: CGPoint, _ b: CGPoint, _ u: Double) -> CGPoint {
    let u = CGFloat(u), v = 1 - u
    return CGPoint(x: v * v * a.x + 2 * u * v * c.x + u * u * b.x,
                   y: v * v * a.y + 2 * u * v * c.y + u * u * b.y)
}
