import SwiftUI

// MARK: - Sakura Twilight

enum SakuraTwilight {
    static func draw(_ ctx: inout GraphicsContext, _ s: CGSize, _ t: Double) {
        let w = s.width, h = s.height, m = min(w, h)

        fillSky(&ctx, s, [(0x140a2e, 0), (0x3b1d5c, 0.35), (0x9b4f7e, 0.62), (0xf0a48a, 0.82), (0xffd2a6, 1)])
        drawStars(&ctx, count: 110, rect: CGRect(x: 0, y: 0, width: w, height: h * 0.45), t: t, salt: 1, maxR: m * 0.0022)

        // Moon + halo
        let mc = CGPoint(x: w * 0.72, y: h * 0.27), mr = m * 0.075
        ctx.fill(circle(mc, mr * 5), with: .radialGradient(
            Gradient(colors: [Color(hex: 0xffe3d0, alpha: 0.35), Color(hex: 0xffe3d0, alpha: 0)]),
            center: mc, startRadius: mr * 0.8, endRadius: mr * 5))
        ctx.fill(circle(mc, mr), with: .radialGradient(
            Gradient(colors: [Color(hex: 0xfffbf3), Color(hex: 0xffe0c2)]),
            center: CGPoint(x: mc.x - mr * 0.3, y: mc.y - mr * 0.3), startRadius: 0, endRadius: mr * 1.4))

        // Wispy clouds
        ctx.drawLayer { l in
            l.addFilter(.blur(radius: m * 0.012))
            for i in 0..<6 {
                let cw = w * (0.18 + hash01(i, 60) * 0.22), ch = h * 0.022
                let x = wrap(hash01(i, 61) * w + t * w * 0.004 * (0.6 + hash01(i, 62)), w + cw) - cw
                let y = h * (0.16 + hash01(i, 63) * 0.32)
                l.fill(Path(ellipseIn: CGRect(x: x, y: y, width: cw, height: ch)),
                       with: .color(Color(hex: 0xf7c2c9, alpha: 0.2)))
            }
        }

        // Mountains + mist
        ctx.fill(ridge(width: w, height: h, base: h * 0.74, amp: h * 0.16, freq: 2.2, salt: 7),
                 with: .color(Color(hex: 0x6a3a72, alpha: 0.75)))
        ctx.fill(Path(CGRect(x: 0, y: h * 0.62, width: w, height: h * 0.3)), with: .linearGradient(
            Gradient(colors: [Color(hex: 0xf3a1a8, alpha: 0), Color(hex: 0xf3a1a8, alpha: 0.3), Color(hex: 0xf3a1a8, alpha: 0)]),
            startPoint: CGPoint(x: 0, y: h * 0.62), endPoint: CGPoint(x: 0, y: h * 0.92)))
        ctx.fill(ridge(width: w, height: h, base: h * 0.85, amp: h * 0.12, freq: 3.4, salt: 11),
                 with: .color(Color(hex: 0x3a1d4d)))

        // Foreground hill + torii
        let ink = Color(hex: 0x1a0b24)
        var hill = Path()
        hill.move(to: CGPoint(x: 0, y: h))
        hill.addLine(to: CGPoint(x: 0, y: h * 0.9))
        hill.addQuadCurve(to: CGPoint(x: w * 0.62, y: h * 0.93), control: CGPoint(x: w * 0.3, y: h * 0.8))
        hill.addLine(to: CGPoint(x: w, y: h * 0.95))
        hill.addLine(to: CGPoint(x: w, y: h))
        hill.closeSubpath()
        ctx.fill(hill, with: .color(ink))
        torii(&ctx, cx: w * 0.305, ground: h * 0.862, size: m * 0.2, color: ink)

        // Blossoming branch from the top-left corner
        let b0 = CGPoint(x: -w * 0.02, y: h * 0.04)
        let b1 = CGPoint(x: w * 0.22, y: h * 0.22)
        let b2 = CGPoint(x: w * 0.44, y: h * 0.02)
        var branch = Path()
        branch.move(to: b0)
        branch.addQuadCurve(to: b2, control: b1)
        var twigs = Path()
        for j in 0..<7 {
            let u = 0.12 + Double(j) * 0.12
            let a = quadPoint(b0, b1, b2, u)
            let dir: CGFloat = j % 2 == 0 ? 1 : -0.6
            twigs.move(to: a)
            twigs.addLine(to: CGPoint(x: a.x + m * CGFloat(0.04 + hash01(j, 80) * 0.05) * dir,
                                      y: a.y + m * CGFloat(0.04 + hash01(j, 81) * 0.05) * abs(dir)))
        }
        let bark = Color(hex: 0x2a1420)
        ctx.stroke(branch, with: .color(bark), style: StrokeStyle(lineWidth: m * 0.012, lineCap: .round))
        ctx.stroke(twigs, with: .color(bark), style: StrokeStyle(lineWidth: m * 0.005, lineCap: .round))

        var blossoms = [Path(), Path(), Path()]
        for i in 0..<340 {
            let u = hash01(i, 70)
            let a = quadPoint(b0, b1, b2, u)
            let ang = hash01(i, 71) * 2 * .pi
            let rad = m * 0.07 * CGFloat(sqrt(hash01(i, 72)) * (0.5 + 0.6 * sin(u * .pi)))
            let sway = CGFloat(sin(t * 0.7 + u * 4)) * m * 0.004 * CGFloat(u)
            let pt = CGPoint(x: a.x + cos(ang) * rad + sway, y: a.y + sin(ang) * rad * 0.7 + m * 0.015)
            let r = m * CGFloat(0.006 + hash01(i, 73) * 0.011)
            blossoms[i % 3].addEllipse(in: CGRect(x: pt.x - r, y: pt.y - r, width: 2 * r, height: 2 * r))
        }
        ctx.fill(blossoms[0], with: .color(Color(hex: 0xffc4d6, alpha: 0.92)))
        ctx.fill(blossoms[1], with: .color(Color(hex: 0xf79ab8, alpha: 0.88)))
        ctx.fill(blossoms[2], with: .color(Color(hex: 0xffe4ec, alpha: 0.85)))

        // Falling petals
        for i in 0..<150 {
            let size = m * CGFloat(0.005 + hash01(i, 20) * 0.008)
            let speed = Double(h) * (0.035 + hash01(i, 21) * 0.05)
            let y = wrap(hash01(i, 22) * Double(h + 100) + t * speed, Double(h + 100)) - 50
            let sway = sin(t * (0.5 + hash01(i, 23)) + hash01(i, 24) * 6.28) * Double(m) * 0.03
            let drift = t * Double(w) * 0.012 * (0.5 + hash01(i, 26))
            let x = wrap(hash01(i, 25) * Double(w + 100) + sway + drift, Double(w + 100)) - 50
            var c = ctx
            c.translateBy(x: x, y: y)
            c.rotate(by: .radians(t * (0.5 + hash01(i, 27) * 1.5) + hash01(i, 28) * 6))
            c.scaleBy(x: max(0.15, abs(cos(t * (1 + hash01(i, 29)) + Double(i)))), y: 1)
            c.fill(petal(size), with: .color(Color(hex: i % 3 == 0 ? 0xffd1dc : 0xf7a8c4,
                                                   alpha: 0.65 + 0.35 * hash01(i, 30))))
        }
    }

    static func petal(_ s: CGFloat) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: s))
        p.addQuadCurve(to: CGPoint(x: -s * 0.15, y: -s * 0.9), control: CGPoint(x: -s * 1.1, y: -s * 0.1))
        p.addLine(to: CGPoint(x: 0, y: -s * 0.6))
        p.addLine(to: CGPoint(x: s * 0.15, y: -s * 0.9))
        p.addQuadCurve(to: CGPoint(x: 0, y: s), control: CGPoint(x: s * 1.1, y: -s * 0.1))
        p.closeSubpath()
        return p
    }

    static func torii(_ ctx: inout GraphicsContext, cx: CGFloat, ground: CGFloat, size H: CGFloat, color: Color) {
        var p = Path()
        let pw = H * 0.075
        for sx: CGFloat in [-1, 1] {
            let px = cx + sx * H * 0.3
            p.addRect(CGRect(x: px - pw / 2, y: ground - H * 0.92, width: pw, height: H * 0.92))
        }
        p.addRect(CGRect(x: cx - H * 0.46, y: ground - H * 0.74, width: H * 0.92, height: H * 0.055))
        p.addRect(CGRect(x: cx - pw * 0.4, y: ground - H * 0.88, width: pw * 0.8, height: H * 0.14))
        p.addRect(CGRect(x: cx - H * 0.5, y: ground - H * 0.925, width: H, height: H * 0.05))
        let ky = ground - H * 0.97
        p.move(to: CGPoint(x: cx - H * 0.62, y: ky - H * 0.09))
        p.addQuadCurve(to: CGPoint(x: cx + H * 0.62, y: ky - H * 0.09), control: CGPoint(x: cx, y: ky + H * 0.02))
        p.addLine(to: CGPoint(x: cx + H * 0.55, y: ky))
        p.addQuadCurve(to: CGPoint(x: cx - H * 0.55, y: ky), control: CGPoint(x: cx, y: ky + H * 0.1))
        p.closeSubpath()
        ctx.fill(p, with: .color(color))
    }
}

// MARK: - Neon Rain

enum NeonRain {
    private struct Layer {
        let color: UInt32, minH: Double, maxH: Double, minW: Double, maxW: Double
        let windows: Bool, scale: CGFloat, salt: Int
    }

    static func draw(_ ctx: inout GraphicsContext, _ s: CGSize, _ t: Double) {
        let w = s.width, h = s.height, m = min(w, h)
        let groundY = h * 0.9

        fillSky(&ctx, s, [(0x05071a, 0), (0x140f3a, 0.45), (0x3d1554, 0.75), (0x7a1f63, 0.9)])
        ctx.fill(circle(CGPoint(x: w * 0.5, y: groundY), m * 0.7), with: .radialGradient(
            Gradient(colors: [Color(hex: 0xff3c9d, alpha: 0.28), Color(hex: 0xff3c9d, alpha: 0)]),
            center: CGPoint(x: w * 0.5, y: groundY), startRadius: 0, endRadius: m * 0.7))

        let layers = [
            Layer(color: 0x231c4a, minH: 0.25, maxH: 0.55, minW: 0.03, maxW: 0.06, windows: false, scale: 0.7, salt: 100),
            Layer(color: 0x15112e, minH: 0.18, maxH: 0.45, minW: 0.04, maxW: 0.08, windows: true, scale: 0.8, salt: 200),
            Layer(color: 0x08060f, minH: 0.12, maxH: 0.38, minW: 0.06, maxW: 0.12, windows: true, scale: 1.1, salt: 300),
        ]
        var signs: [(CGRect, UInt32, Bool)] = []

        for (li, L) in layers.enumerated() {
            var body = Path(), warm = Path(), cool = Path()
            var x: CGFloat = -10
            var b = 0
            while x < w {
                let bw = w * CGFloat(L.minW + hash01(b, L.salt) * (L.maxW - L.minW))
                let bh = h * CGFloat(L.minH + hash01(b, L.salt + 1) * (L.maxH - L.minH))
                let top = groundY - bh
                body.addRect(CGRect(x: x, y: top, width: bw, height: bh + 1))
                if hash01(b, L.salt + 2) > 0.7 {
                    body.addRect(CGRect(x: x + bw * 0.5, y: top - h * 0.035, width: max(1.5, w * 0.0015), height: h * 0.035))
                }
                if L.windows {
                    let cell = m * 0.011 * L.scale
                    let cols = max(0, Int((bw - cell) / (cell * 1.8)))
                    let rows = max(0, Int((bh - cell * 2) / (cell * 2.2)))
                    for r in 0..<rows {
                        for c in 0..<cols {
                            let id = b * 10_007 + r * 101 + c + li * 7
                            let epoch = floor(t / 7 + hash01(id, 5) * 7)
                            let v = hash01(id &+ Int(epoch) &* 7919, L.salt + 3)
                            guard v > 0.7 else { continue }
                            let rect = CGRect(x: x + cell * 0.9 + CGFloat(c) * cell * 1.8,
                                              y: top + cell * 1.5 + CGFloat(r) * cell * 2.2,
                                              width: cell, height: cell * 1.3)
                            if v > 0.94 { cool.addRect(rect) } else { warm.addRect(rect) }
                        }
                    }
                }
                if li == 2, hash01(b, 777) > 0.55 {
                    let sw = m * 0.022, sh = m * CGFloat(0.08 + hash01(b, 778) * 0.08)
                    let palette: [UInt32] = [0xff2a6d, 0x05d9e8, 0xd16bff, 0xffd166]
                    let color = palette[Int(hash01(b, 779) * 4) % 4]
                    signs.append((CGRect(x: x + bw * 0.15, y: top + m * 0.03, width: sw, height: sh), color, hash01(b, 780) > 0.6))
                }
                x += bw + w * 0.003
                b += 1
            }
            ctx.fill(body, with: .color(Color(hex: L.color)))
            ctx.fill(warm, with: .color(Color(hex: 0xffd38a, alpha: 0.75)))
            ctx.fill(cool, with: .color(Color(hex: 0x7df9ff, alpha: 0.8)))
        }

        // Neon signs (glow pass + tube pass)
        var lit: [(Path, Color)] = []
        for (i, sign) in signs.enumerated() {
            let flick = sign.2 && hash01(Int(t * 10), i) < 0.06 ? 0.25 : 1.0
            let path = Path(roundedRect: sign.0, cornerRadius: sign.0.width * 0.3)
            lit.append((path, Color(hex: sign.1, alpha: flick)))
        }
        ctx.drawLayer { l in
            l.addFilter(.blur(radius: m * 0.012))
            for (p, c) in lit { l.stroke(p, with: .color(c), lineWidth: m * 0.01) }
        }
        for (p, c) in lit {
            ctx.fill(p, with: .color(Color(hex: 0x0b0716)))
            ctx.stroke(p, with: .color(c), lineWidth: max(1.5, m * 0.0025))
        }

        // Wet street + ripples
        ctx.fill(Path(CGRect(x: 0, y: groundY, width: w, height: h - groundY)),
                 with: vGradient([(0x1a0f33, 0), (0x06040d, 1)], from: groundY, to: h))
        var ripples = Path()
        for i in 0..<28 {
            let period = 1.4 + hash01(i, 50)
            let ph = fract(t / period + hash01(i, 51))
            let k = Int(floor(t / period + hash01(i, 51)))
            let cx = hash01(k &* 31 + i, 52) * Double(w)
            let cy = Double(groundY) + hash01(k &* 31 + i, 53) * Double(h - groundY)
            let r = CGFloat(ph) * m * 0.03
            ripples.addEllipse(in: CGRect(x: cx - r, y: cy - r * 0.25, width: 2 * r, height: r * 0.5))
        }
        ctx.stroke(ripples, with: .color(Color(hex: 0xff7ad1, alpha: 0.25)), lineWidth: 1)

        // Rain
        var far = Path(), near = Path()
        for i in 0..<440 {
            let isNear = i % 3 == 0
            let len = m * (isNear ? 0.05 : 0.025)
            let speed = Double(h) * (isNear ? 1.6 : 1.0) * (0.8 + 0.4 * hash01(i, 42))
            let y = wrap(hash01(i, 41) * Double(h + len) + t * speed, Double(h + len)) - Double(len)
            let x = hash01(i, 40) * Double(w + 200) - 100 - y * 0.18
            let dx = -len * 0.18
            if isNear {
                near.move(to: CGPoint(x: x, y: y)); near.addLine(to: CGPoint(x: x + dx, y: y + len))
            } else {
                far.move(to: CGPoint(x: x, y: y)); far.addLine(to: CGPoint(x: x + dx, y: y + len))
            }
        }
        ctx.stroke(far, with: .color(Color(hex: 0xc9d6ff, alpha: 0.18)), lineWidth: 1)
        ctx.stroke(near, with: .color(Color(hex: 0xe0e8ff, alpha: 0.32)), lineWidth: 1.5)
    }
}

// MARK: - Starry Wish

enum StarryWish {
    static func draw(_ ctx: inout GraphicsContext, _ s: CGSize, _ t: Double) {
        let w = s.width, h = s.height, m = min(w, h)

        fillSky(&ctx, s, [(0x020617, 0), (0x0b1d4a, 0.4), (0x1e4e79, 0.7), (0x5e9cc0, 0.88)])

        // Milky way glow band
        var band = ctx
        band.translateBy(x: w * 0.5, y: h * 0.35)
        band.rotate(by: .degrees(-24))
        band.scaleBy(x: 1, y: 0.16) // squash a soft radial glow into a band
        band.fill(circle(.zero, w * 0.9), with: .radialGradient(
            Gradient(colors: [Color(hex: 0xb9a7ff, alpha: 0.26), Color(hex: 0x6f8cff, alpha: 0.1), Color(hex: 0x6f8cff, alpha: 0)]),
            center: .zero, startRadius: 0, endRadius: w * 0.9))

        drawStars(&ctx, count: 260, rect: CGRect(x: 0, y: 0, width: w, height: h * 0.8), t: t, salt: 3, maxR: m * 0.0022)
        // Dense stars along the band
        var bandStars = Array(repeating: Path(), count: 4)
        let cosA = cos(-24.0 * .pi / 180), sinA = sin(-24.0 * .pi / 180)
        for i in 0..<420 {
            let u = (hash01(i, 10) - 0.5) * 1.6 * Double(w)
            let g = (hash01(i, 11) + hash01(i, 12) + hash01(i, 13) - 1.5) * Double(h) * 0.12
            let x = Double(w) * 0.5 + u * cosA - g * sinA
            let y = Double(h) * 0.35 + u * sinA + g * cosA
            let tw = 0.5 + 0.5 * sin(t * (1 + hash01(i, 14) * 2) + hash01(i, 15) * 6.28)
            let r = m * CGFloat(0.0006 + hash01(i, 16) * 0.0012)
            bandStars[min(3, Int(tw * 4))].addEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
        }
        for (k, p) in bandStars.enumerated() { ctx.fill(p, with: .color(.white.opacity(0.2 + Double(k) * 0.22))) }

        // Shooting stars
        for lane in 0..<2 {
            let period = 5.0 + Double(lane) * 2.3
            let tt = t + Double(lane) * 1.7
            let k = Int(floor(tt / period))
            let ph = fract(tt / period)
            let dur = 0.14
            guard ph < dur else { continue }
            let p = ph / dur
            let start = CGPoint(x: w * CGFloat(0.3 + hash01(k, 90 + lane) * 0.6), y: h * CGFloat(0.04 + hash01(k, 92 + lane) * 0.25))
            let ang = (150 + hash01(k, 94 + lane) * 20) * .pi / 180
            let dir = CGPoint(x: cos(ang), y: sin(ang))
            let len = m * 0.4
            let head = CGPoint(x: start.x + dir.x * len * CGFloat(p), y: start.y + dir.y * len * CGFloat(p))
            let tl = m * 0.14 * CGFloat(sin(p * .pi))
            let tail = CGPoint(x: head.x - dir.x * tl, y: head.y - dir.y * tl)
            var line = Path(); line.move(to: tail); line.addLine(to: head)
            ctx.stroke(line, with: .linearGradient(Gradient(colors: [.white.opacity(0), .white]), startPoint: tail, endPoint: head),
                       style: StrokeStyle(lineWidth: max(1.5, m * 0.002), lineCap: .round))
            ctx.fill(circle(head, m * 0.004), with: .color(.white.opacity(0.9)))
        }

        // Hill, tree, grass
        let ink = Color(hex: 0x040914)
        let h0 = CGPoint(x: 0, y: h * 0.82), hc = CGPoint(x: w * 0.45, y: h * 0.6), h1 = CGPoint(x: w, y: h * 0.86)
        var hill = Path()
        hill.move(to: CGPoint(x: 0, y: h))
        hill.addLine(to: h0)
        hill.addQuadCurve(to: h1, control: hc)
        hill.addLine(to: CGPoint(x: w, y: h))
        hill.closeSubpath()
        ctx.fill(hill, with: .color(ink))

        let base = quadPoint(h0, hc, h1, 0.62)
        let th = m * 0.16
        var tree = Path()
        tree.addRect(CGRect(x: base.x - m * 0.006, y: base.y - th * 0.7, width: m * 0.012, height: th * 0.72))
        for i in 0..<9 {
            let a = Double(i) / 9 * 2 * .pi
            let sway = CGFloat(sin(t * 0.5 + Double(i))) * m * 0.002
            let c = CGPoint(x: base.x + CGFloat(cos(a)) * th * 0.22 + sway, y: base.y - th * 0.8 + CGFloat(sin(a)) * th * 0.14)
            tree.addPath(circle(c, th * CGFloat(0.14 + hash01(i, 33) * 0.06)))
        }
        tree.addPath(circle(CGPoint(x: base.x, y: base.y - th * 0.85), th * 0.2))
        ctx.fill(tree, with: .color(ink))

        var grass = Path()
        for i in 0..<260 {
            let u = Double(i) / 260
            let p = quadPoint(h0, hc, h1, u)
            let gh = m * CGFloat(0.008 + hash01(i, 34) * 0.016)
            let sway = CGFloat(sin(t * 1.2 + u * 14)) * m * 0.005
            grass.move(to: CGPoint(x: p.x, y: p.y + 2))
            grass.addQuadCurve(to: CGPoint(x: p.x + sway, y: p.y - gh), control: CGPoint(x: p.x, y: p.y - gh * 0.5))
        }
        ctx.stroke(grass, with: .color(ink), lineWidth: max(1, m * 0.0018))

        // Fireflies
        for i in 0..<36 {
            let x = Double(w) * (0.04 + 0.92 * hash01(i, 40)) + sin(t * 0.3 * (0.5 + hash01(i, 41)) + Double(i)) * Double(m) * 0.05
            let y = Double(h) * (0.74 + 0.22 * hash01(i, 42)) + cos(t * 0.25 * (0.5 + hash01(i, 43)) + Double(i) * 2) * Double(m) * 0.04
            let blink = max(0, sin(t * (0.8 + hash01(i, 44) * 1.5) + hash01(i, 45) * 6.28))
            let p = CGPoint(x: x, y: y)
            let r = m * 0.012
            ctx.fill(circle(p, r * 3), with: .radialGradient(
                Gradient(colors: [Color(hex: 0xd9ff8a, alpha: 0.45 * blink), Color(hex: 0xd9ff8a, alpha: 0)]),
                center: p, startRadius: 0, endRadius: r * 3))
            ctx.fill(circle(p, r * 0.35), with: .color(Color(hex: 0xf4ffc4, alpha: blink)))
        }
    }
}
