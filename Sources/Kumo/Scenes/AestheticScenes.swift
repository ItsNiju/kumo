import SwiftUI

// MARK: - Vapor Sunset

enum VaporSunset {
    static func draw(_ ctx: inout GraphicsContext, _ s: CGSize, _ t: Double) {
        let w = s.width, h = s.height, m = min(w, h)
        let horizon = h * 0.62

        ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: horizon)),
                 with: vGradient([(0x0d0221, 0), (0x261447, 0.4), (0x6b1d6e, 0.75), (0xff3c83, 1)], from: 0, to: horizon))
        drawStars(&ctx, count: 120, rect: CGRect(x: 0, y: 0, width: w, height: horizon * 0.6), t: t, salt: 5, maxR: m * 0.002)

        // Sun with scrolling stripe cut-outs
        let sc = CGPoint(x: w / 2, y: horizon - m * 0.05), sr = m * 0.26
        ctx.fill(circle(sc, sr * 1.8), with: .radialGradient(
            Gradient(colors: [Color(hex: 0xff5fa2, alpha: 0.45), Color(hex: 0xff5fa2, alpha: 0)]),
            center: sc, startRadius: sr * 0.6, endRadius: sr * 1.8))
        ctx.drawLayer { l in
            l.clip(to: Path(CGRect(x: 0, y: 0, width: w, height: horizon)))
            l.fill(circle(sc, sr), with: .linearGradient(
                Gradient(colors: [Color(hex: 0xffe66d), Color(hex: 0xff9a5a), Color(hex: 0xff2e88)]),
                startPoint: CGPoint(x: 0, y: sc.y - sr), endPoint: CGPoint(x: 0, y: sc.y + sr * 0.6)))
            l.blendMode = .destinationOut
            let offset = fract(t * 0.12)
            for k in 0..<9 {
                let pos = (Double(k) + offset) / 9
                guard pos > 0.04 else { continue }
                let top = sc.y - sr * 0.45
                let y = top + CGFloat(pos) * (horizon - top)
                let th = sr * 0.016 * CGFloat(1 + pos * 5)
                l.fill(Path(CGRect(x: sc.x - sr, y: y, width: sr * 2, height: th)), with: .color(.black))
            }
        }

        // Low-poly mountains on both sides
        for side in 0..<2 {
            var mtn = Path()
            let n = 9
            let pts: [CGPoint] = (0...n).map { i in
                let u = CGFloat(i) / CGFloat(n)
                let x = side == 0 ? u * w * 0.42 : w - u * w * 0.42
                let peak = i == n ? 0 : (i % 2 == 1 ? h * CGFloat(0.06 + hash01(i, 140 + side) * 0.13) : h * CGFloat(0.01 + hash01(i, 150 + side) * 0.05))
                return CGPoint(x: x, y: horizon - peak * (1 - u * 0.5))
            }
            mtn.move(to: CGPoint(x: side == 0 ? 0 : w, y: horizon))
            for p in pts { mtn.addLine(to: p) }
            mtn.closeSubpath()
            ctx.fill(mtn, with: .linearGradient(Gradient(colors: [Color(hex: 0x2a0f4f), Color(hex: 0x120622)]),
                                                startPoint: CGPoint(x: 0, y: horizon - h * 0.2), endPoint: CGPoint(x: 0, y: horizon)))
            var edges = Path()
            edges.move(to: pts[0])
            for p in pts.dropFirst() { edges.addLine(to: p) }
            ctx.stroke(edges, with: .color(Color(hex: 0xff2bd6, alpha: 0.7)), lineWidth: 1.5)
        }

        // Floor + perspective grid
        let floorRect = CGRect(x: 0, y: horizon, width: w, height: h - horizon)
        ctx.fill(Path(floorRect), with: vGradient([(0x2b0b3f, 0), (0x12041f, 1)], from: horizon, to: h))
        var grid = Path()
        let scroll = fract(t * 0.6)
        for i in 0..<22 {
            let z = Double(i) + 1 - scroll
            guard z > 0.05 else { continue }
            let y = horizon + (h - horizon) * CGFloat(0.9 / z)
            grid.move(to: CGPoint(x: 0, y: y)); grid.addLine(to: CGPoint(x: w, y: y))
        }
        for j in -26...26 {
            grid.move(to: CGPoint(x: w / 2, y: horizon))
            grid.addLine(to: CGPoint(x: w / 2 + CGFloat(j) * w * 0.07, y: h))
        }
        ctx.drawLayer { l in
            l.clip(to: Path(floorRect))
            l.addFilter(.blur(radius: max(2, m * 0.004)))
            l.stroke(grid, with: .color(Color(hex: 0xff2bd6, alpha: 0.9)), lineWidth: max(2, m * 0.003))
        }
        ctx.drawLayer { l in
            l.clip(to: Path(floorRect))
            l.stroke(grid, with: .color(Color(hex: 0xff9cf0)), lineWidth: max(1, m * 0.0012))
        }
        // Haze at the horizon
        ctx.fill(Path(CGRect(x: 0, y: horizon, width: w, height: (h - horizon) * 0.35)),
                 with: .linearGradient(Gradient(colors: [Color(hex: 0x2b0b3f), Color(hex: 0x2b0b3f, alpha: 0)]),
                                       startPoint: CGPoint(x: 0, y: horizon), endPoint: CGPoint(x: 0, y: horizon + (h - horizon) * 0.35)))
        var hl = Path(); hl.move(to: CGPoint(x: 0, y: horizon)); hl.addLine(to: CGPoint(x: w, y: horizon))
        ctx.stroke(hl, with: .color(Color(hex: 0xffb3e6, alpha: 0.9)), lineWidth: 1.5)
    }
}

// MARK: - Aurora

enum Aurora {
    static func draw(_ ctx: inout GraphicsContext, _ s: CGSize, _ t: Double) {
        let w = s.width, h = s.height, m = min(w, h)

        fillSky(&ctx, s, [(0x01040f, 0), (0x041a2b, 0.5), (0x0b3444, 0.8)])
        drawStars(&ctx, count: 280, rect: CGRect(x: 0, y: 0, width: w, height: h * 0.8), t: t, salt: 7, maxR: m * 0.002)

        let ribbons: [(UInt32, UInt32)] = [(0x1fdc8c, 0xb6ffda), (0x2de2e6, 0xc2fbff), (0xa66bff, 0xf0d9ff)]
        ctx.blendMode = .plusLighter
        ctx.drawLayer { l in
            l.addFilter(.blur(radius: m * 0.004))
            let cols = 170
            let cw = w / CGFloat(cols)
            for (r, colors) in ribbons.enumerated() {
                let dark = Color(hex: colors.0), bright = Color(hex: colors.1)
                for c in 0...cols {
                    let u = Double(c) / Double(cols)
                    let rr = Double(r)
                    let base = Double(h) * (0.36 + 0.09 * rr)
                        + Double(h) * 0.07 * sin(u * 3.2 + t * 0.12 + rr * 1.3)
                        + Double(h) * 0.05 * (fbm(u * 4 + t * 0.05, salt: r * 31) - 0.5)
                    let height = Double(h) * (0.1 + 0.24 * fbm(u * 3 + t * 0.08 + rr * 5, salt: r * 13 + 3))
                    let rays = 0.55 + 0.45 * noise1(u * 70 + t * 0.4 + rr * 9, r * 5 + 2)
                    let intensity = (r == 2 ? 0.35 : 1.0) * rays * (0.15 + 0.85 * pow(fbm(u * 6 - t * 0.1 + rr, salt: r * 7 + 1), 2) * 1.8)
                    let rect = CGRect(x: CGFloat(c) * cw, y: base - height, width: cw + 1, height: height)
                    l.fill(Path(rect), with: .linearGradient(
                        Gradient(stops: [
                            .init(color: dark.opacity(0), location: 0),
                            .init(color: dark.opacity(0.3 * intensity), location: 0.65),
                            .init(color: bright.opacity(0.8 * intensity), location: 0.9),
                            .init(color: bright.opacity(0), location: 1),
                        ]),
                        startPoint: CGPoint(x: rect.midX, y: rect.minY), endPoint: CGPoint(x: rect.midX, y: rect.maxY)))
                }
            }
        }
        ctx.blendMode = .normal

        // Mountains
        ctx.fill(ridge(width: w, height: h, base: h * 0.95, amp: h * 0.5, freq: 3.2, salt: 21),
                 with: vGradient([(0x10293a, 0), (0x030a12, 1)], from: h * 0.55, to: h * 0.85))
        ctx.fill(ridge(width: w, height: h, base: h * 0.93, amp: h * 0.3, freq: 5, salt: 29),
                 with: .color(Color(hex: 0x02070d)))
        // Lake with shimmer
        let lake = h * 0.84
        ctx.fill(Path(CGRect(x: 0, y: lake, width: w, height: h - lake)),
                 with: vGradient([(0x0a2b33, 0), (0x02070c, 1)], from: lake, to: h))
        var shimmer = Path()
        for i in 0..<70 {
            let y = lake + CGFloat(hash01(i, 300)) * (h - lake)
            let len = w * CGFloat(0.02 + hash01(i, 301) * 0.08)
            let x = CGFloat(wrap(hash01(i, 302) * Double(w) + sin(t * 0.6 + Double(i)) * 20, Double(w)))
            shimmer.move(to: CGPoint(x: x, y: y)); shimmer.addLine(to: CGPoint(x: x + len, y: y))
        }
        ctx.stroke(shimmer, with: .color(Color(hex: 0x6dffc4, alpha: 0.12)), lineWidth: 1.2)
    }
}

// MARK: - Pastel Dream

enum DreamBlobs {
    static func draw(_ ctx: inout GraphicsContext, _ s: CGSize, _ t: Double) {
        let w = s.width, h = s.height, m = min(w, h)

        ctx.fill(Path(CGRect(origin: .zero, size: s)), with: .linearGradient(
            Gradient(colors: [Color(hex: 0xfde2e4), Color(hex: 0xe2ece9), Color(hex: 0xdfe7fd)]),
            startPoint: .zero, endPoint: CGPoint(x: w, y: h)))

        let colors: [UInt32] = [0xffafcc, 0xbde0fe, 0xcdb4db, 0xa2d2ff, 0xffc8dd, 0xb9fbc0, 0xfde4cf]
        ctx.drawLayer { l in
            l.addFilter(.blur(radius: m * 0.09))
            for (i, c) in colors.enumerated() {
                let d = Double(i)
                let cx = Double(w) * (0.5 + 0.38 * sin(t * 0.06 * (d + 1) + d * 1.7))
                let cy = Double(h) * (0.5 + 0.36 * cos(t * 0.045 * (d + 2) + d * 2.3))
                let r = m * CGFloat(0.22 + 0.12 * hash01(i, 400) + 0.03 * sin(t * 0.3 + d))
                l.fill(circle(CGPoint(x: cx, y: cy), r), with: .color(Color(hex: c, alpha: 0.85)))
            }
        }

        // Floating sparkles
        for i in 0..<34 {
            let speed = Double(h) * (0.01 + hash01(i, 410) * 0.02)
            let y = Double(h) + 20 - wrap(hash01(i, 411) * Double(h + 40) + t * speed, Double(h + 40))
            let x = hash01(i, 412) * Double(w) + sin(t * 0.4 + Double(i)) * Double(m) * 0.02
            let tw = 0.5 + 0.5 * sin(t * (1 + hash01(i, 413) * 2) + Double(i))
            let r = m * CGFloat(0.006 + hash01(i, 414) * 0.01) * CGFloat(0.6 + 0.4 * tw)
            ctx.fill(sparklePath(CGPoint(x: x, y: y), r), with: .color(.white.opacity(0.4 + 0.5 * tw)))
        }
    }
}
