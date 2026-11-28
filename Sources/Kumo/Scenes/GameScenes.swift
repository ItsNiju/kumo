import SwiftUI

// MARK: - Pixel Quest (8-bit parallax)

enum PixelQuest {
    static let heroTop: [String] = [
        "....RR....",
        "...RRR....",
        "..HHHHHH..",
        "..HSSESH..",
        "..HSSSSH..",
        "...HHHH...",
        ".BBBBBBBB.",
        ".SBBYYBBS.",
        "..BBBBBB..",
    ]
    static let legsA = ["..LL..LL..", ".LL....LL."]
    static let legsB = ["...LLLL...", "...LL.LL.."]
    static let palette: [Character: UInt32] = [
        "R": 0xe43b44, "H": 0xc0cbdc, "S": 0xf6c69a, "E": 0x181425,
        "B": 0x3a6ea5, "Y": 0xfeae34, "L": 0x5a3a2a,
    ]

    static func draw(_ ctx: inout GraphicsContext, _ s: CGSize, _ t: Double) {
        let w = s.width, h = s.height
        let p = max(3, (h / 150).rounded())
        func snap(_ v: CGFloat) -> CGFloat { (v / p).rounded(.down) * p }
        let horizon = snap(h * 0.62)
        let groundTop = snap(h * 0.8)

        // Banded dusk sky with dithered seams
        let sky: [UInt32] = [0x1d2b53, 0x2e3a73, 0x5a4a8a, 0x8f5c99, 0xc7748f, 0xf29b7a, 0xffc488]
        let bandH = horizon / CGFloat(sky.count)
        for (i, c) in sky.enumerated() {
            let y0 = snap(CGFloat(i) * bandH)
            let y1 = i == sky.count - 1 ? groundTop : snap(CGFloat(i + 1) * bandH)
            ctx.fill(Path(CGRect(x: 0, y: y0, width: w, height: y1 - y0)), with: .color(Color(hex: c)))
            if i > 0 {
                var d = Path()
                var x: CGFloat = 0
                while x < w {
                    d.addRect(CGRect(x: x, y: y0 - p, width: p, height: p))
                    d.addRect(CGRect(x: x + p * 2, y: y0 - p * 2, width: p, height: p))
                    x += p * 4
                }
                ctx.fill(d, with: .color(Color(hex: c)))
            }
        }

        // Blinking pixel stars
        var stars = Path()
        for i in 0..<50 where sin(t * (1 + hash01(i, 500) * 2) + Double(i)) > -0.2 {
            stars.addRect(CGRect(x: snap(CGFloat(hash01(i, 501)) * w), y: snap(CGFloat(hash01(i, 502)) * bandH * 2.2), width: p, height: p))
        }
        ctx.fill(stars, with: .color(Color(hex: 0xfff1e8, alpha: 0.8)))

        // Pixel sun
        let sunC = CGPoint(x: snap(w * 0.72), y: horizon - snap(h * 0.24))
        let sunR = snap(h * 0.11)
        var sun = Path(), sunStripe = Path()
        var dy = -sunR
        var row = 0
        while dy <= sunR {
            let half = snap(sqrt(max(0, sunR * sunR - dy * dy)))
            let r = CGRect(x: sunC.x - half, y: sunC.y + dy, width: half * 2, height: p)
            if dy > 0 && row % 3 == 0 { sunStripe.addRect(r) } else { sun.addRect(r) }
            dy += p
            row += 1
        }
        ctx.fill(sun, with: .color(Color(hex: 0xffe08a)))
        ctx.fill(sunStripe, with: .color(Color(hex: 0xff9e6b)))

        // Clouds
        var clouds = Path(), cloudShade = Path()
        for i in 0..<7 {
            let cw = snap(p * CGFloat(10 + Int(hash01(i, 510) * 14)))
            let span = Double(w + cw * 2)
            let x = snap(CGFloat(wrap(hash01(i, 511) * span - t * Double(p) * 1.5 * (1 + hash01(i, 512)), span)) - cw)
            let y = snap(h * CGFloat(0.08 + hash01(i, 513) * 0.3))
            clouds.addRect(CGRect(x: x, y: y + 2 * p, width: cw, height: 2 * p))
            clouds.addRect(CGRect(x: x + 2 * p, y: y, width: cw - 4 * p, height: 2 * p))
            clouds.addRect(CGRect(x: x + snap(cw * 0.3), y: y - 2 * p, width: snap(cw * 0.35), height: 2 * p))
            cloudShade.addRect(CGRect(x: x + p, y: y + 4 * p, width: cw - 2 * p, height: p))
        }
        ctx.fill(clouds, with: .color(Color(hex: 0xffe3d6, alpha: 0.92)))
        ctx.fill(cloudShade, with: .color(Color(hex: 0xd99aa5, alpha: 0.9)))

        // Parallax terrain columns
        func columns(colW: CGFloat, speed: Double, baseY: CGFloat, amp: CGFloat, freq: CGFloat, salt: Int) -> (Path, [(CGFloat, CGFloat)]) {
            let scroll = (CGFloat(t * Double(p) * speed) / p).rounded(.down) * p
            let first = Int(floor(scroll / colW))
            var path = Path()
            var tops: [(CGFloat, CGFloat)] = []
            for k in first...(first + Int(w / colW) + 1) {
                let sx = CGFloat(k) * colW - scroll
                let n = fbm(Double(CGFloat(k) * colW / freq), salt: salt, octaves: 3)
                let top = baseY - snap(amp * CGFloat(n))
                path.addRect(CGRect(x: sx, y: top, width: colW, height: groundTop - top + p))
                tops.append((sx, top))
            }
            return (path, tops)
        }
        let (mountains, _) = columns(colW: 2 * p, speed: 2, baseY: horizon + snap(h * 0.06), amp: h * 0.3, freq: w * 0.25, salt: 3)
        ctx.fill(mountains, with: .color(Color(hex: 0x4b3f72)))
        let (hills, hillTops) = columns(colW: 2 * p, speed: 6, baseY: groundTop - p * 2, amp: h * 0.12, freq: w * 0.18, salt: 9)
        ctx.fill(hills, with: .color(Color(hex: 0x2a3d5c)))

        // Pine trees on the hills
        var trees = Path()
        let treeScroll = (CGFloat(t * Double(p) * 6) / p).rounded(.down) * p
        for (sx, top) in hillTops {
            let k = Int(((sx + treeScroll) / (2 * p)).rounded())
            guard k % 5 == 0, hash01(k, 520) > 0.45 else { continue }
            let layers = 4 + Int(hash01(k, 521) * 4)
            for i in 0..<layers {
                let half = CGFloat(i / 2 + 1) * p
                trees.addRect(CGRect(x: sx + p - half, y: top - CGFloat(layers - i) * p - 2 * p, width: half * 2, height: p))
            }
            trees.addRect(CGRect(x: sx + p - p / 2, y: top - 2 * p, width: p, height: 2 * p))
        }
        ctx.fill(trees, with: .color(Color(hex: 0x1b2a45)))

        // Ground
        let groundScroll = (CGFloat(t * Double(p) * 24) / p).rounded(.down) * p
        ctx.fill(Path(CGRect(x: 0, y: groundTop, width: w, height: 2 * p)), with: .color(Color(hex: 0x3e8948)))
        ctx.fill(Path(CGRect(x: 0, y: groundTop + 2 * p, width: w, height: h - groundTop)), with: .color(Color(hex: 0x743f39)))
        var blades = Path(), spots = Path()
        let tile = 4 * p
        let firstTile = Int(floor(groundScroll / tile))
        for k in firstTile...(firstTile + Int(w / tile) + 1) {
            let sx = CGFloat(k) * tile - groundScroll
            if hash01(k, 530) > 0.4 { blades.addRect(CGRect(x: sx + p * CGFloat(Int(hash01(k, 531) * 3)), y: groundTop - p, width: p, height: p)) }
            var y = groundTop + 3 * p
            var r = 0
            while y < h {
                if hash01(k &* 97 + r, 532) > 0.7 { spots.addRect(CGRect(x: sx + p * CGFloat(Int(hash01(k &* 97 + r, 533) * 3)), y: y, width: p, height: p)) }
                y += 2 * p
                r += 1
            }
        }
        ctx.fill(blades, with: .color(Color(hex: 0x63c74d)))
        ctx.fill(spots, with: .color(Color(hex: 0x5a2e2e)))

        // Coins. The ones the hero has passed are "collected".
        let heroX = snap(w * 0.28)
        var coins = Path(), shine = Path()
        let coinGap = 7 * p
        let firstCoin = Int(floor(groundScroll / coinGap))
        for k in firstCoin...(firstCoin + Int(w / coinGap) + 1) where hash01(k, 600) > 0.55 {
            let sx = CGFloat(k) * coinGap - groundScroll
            guard sx > heroX + 6 * p else { continue }
            let y = groundTop - p * (hash01(k, 601) > 0.75 ? 22 : 16)
            let cw = max(1, (abs(cos(t * 5 + Double(k))) * 4).rounded()) * p
            coins.addRect(CGRect(x: sx - cw / 2, y: y, width: cw, height: 5 * p))
            if cw >= 3 * p { shine.addRect(CGRect(x: sx - cw / 2 + p, y: y + p, width: p, height: 3 * p)) }
        }
        ctx.fill(coins, with: .color(Color(hex: 0xfeae34)))
        ctx.fill(shine, with: .color(Color(hex: 0xfee761)))

        // Hero
        let frame = Int(t * 8) % 2
        let sprite = heroTop + (frame == 0 ? legsA : legsB)
        let bob: CGFloat = frame == 0 ? 0 : -p
        drawSprite(&ctx, sprite, origin: CGPoint(x: heroX, y: groundTop - CGFloat(sprite.count) * p + bob), px: p)
    }

    static func drawSprite(_ ctx: inout GraphicsContext, _ rows: [String], origin: CGPoint, px: CGFloat) {
        var paths: [Character: Path] = [:]
        for (y, row) in rows.enumerated() {
            for (x, ch) in row.enumerated() where ch != "." {
                paths[ch, default: Path()].addRect(CGRect(x: origin.x + CGFloat(x) * px, y: origin.y + CGFloat(y) * px, width: px, height: px))
            }
        }
        for (ch, path) in paths { ctx.fill(path, with: .color(Color(hex: palette[ch] ?? 0xffffff))) }
    }
}

// MARK: - Hyperdrive

enum Hyperdrive {
    static func draw(_ ctx: inout GraphicsContext, _ s: CGSize, _ t: Double) {
        let w = s.width, h = s.height, m = min(w, h)
        let center = CGPoint(x: w / 2, y: h / 2)

        ctx.fill(Path(CGRect(origin: .zero, size: s)), with: .color(Color(hex: 0x02010a)))
        let nebulae: [(UInt32, Double, Double)] = [(0x5b2a86, 0.0, 0.4), (0x1b4f9c, 2.5, 0.35), (0xb0306a, 4.4, 0.18)]
        for (c, phase, a) in nebulae {
            let nc = CGPoint(x: center.x + CGFloat(cos(t * 0.03 + phase)) * m * 0.3,
                             y: center.y + CGFloat(sin(t * 0.025 + phase)) * m * 0.2)
            ctx.fill(Path(CGRect(origin: .zero, size: s)), with: .radialGradient(
                Gradient(colors: [Color(hex: c, alpha: a), Color(hex: c, alpha: 0)]),
                center: nc, startRadius: 0, endRadius: m * 0.8))
        }

        var buckets = Array(repeating: Path(), count: 4)
        let scale = m * 0.35
        for i in 0..<560 {
            let sx = hash01(i, 700) * 2 - 1, sy = hash01(i, 701) * 2 - 1
            let z = max(0.02, 1 - fract(t * 0.22 * (0.7 + 0.6 * hash01(i, 702)) + hash01(i, 703)))
            let z2 = min(z + 0.05 + 0.05 * (1 - z), 1.2)
            let head = CGPoint(x: center.x + CGFloat(sx / z) * scale, y: center.y + CGFloat(sy / z) * scale)
            let tail = CGPoint(x: center.x + CGFloat(sx / z2) * scale, y: center.y + CGFloat(sy / z2) * scale)
            let b = min(3, Int((1 - z) * 4))
            buckets[b].move(to: tail)
            buckets[b].addLine(to: head)
        }
        let k = max(1, m / 800)
        let widths: [CGFloat] = [0.6, 1.0, 1.6, 2.6]
        let alphas: [Double] = [0.3, 0.5, 0.75, 1]
        for i in 0..<4 {
            ctx.stroke(buckets[i], with: .color(Color(hex: 0xdfe9ff, alpha: alphas[i])),
                       style: StrokeStyle(lineWidth: widths[i] * k, lineCap: .round))
        }
        ctx.fill(circle(center, m * 0.08), with: .radialGradient(
            Gradient(colors: [Color(hex: 0xcfe0ff, alpha: 0.5), Color(hex: 0xcfe0ff, alpha: 0)]),
            center: center, startRadius: 0, endRadius: m * 0.08))
    }
}

// MARK: - Code Rain

enum CodeRain {
    static let glyphs = Array("ｱｲｳｴｵｶｷｸｹｺｻｼｽｾｿﾀﾁﾂﾃﾄﾅﾆﾇﾈﾉﾊﾋﾌﾍﾎﾏﾐﾑﾒﾓﾔﾕﾖﾗﾘﾙﾚﾛﾜﾝ0123456789:=*+<>")

    static func draw(_ ctx: inout GraphicsContext, _ s: CGSize, _ t: Double) {
        let w = s.width, h = s.height, m = min(w, h)
        ctx.fill(Path(CGRect(origin: .zero, size: s)), with: .color(Color(hex: 0x010a04)))

        let fs = max(10, m * 0.024)
        let font = Font.system(size: fs, weight: .medium, design: .monospaced)
        let resolved = glyphs.map { ctx.resolve(Text(String($0)).font(font)) }
        let cols = Int(w / fs) + 1
        let rows = Int(h / fs) + 2
        let headColor = Color(hex: 0xe8ffe8)

        for c in 0..<cols {
            let speed = 5 + hash01(c, 800) * 12
            let len = 8 + Int(hash01(c, 801) * 22)
            let cycle = Double(rows + len + Int(hash01(c, 803) * 20))
            let headRow = Int(wrap(hash01(c, 802) * cycle + t * speed, cycle))
            for k in 0..<len {
                let row = headRow - k
                guard row >= 0, row < rows else { continue }
                let cell = c &* 131 + row
                let flip = Int(floor(t * (1.5 + hash01(cell, 804) * 4)))
                var g = resolved[Int(hash01(cell, flip) * Double(resolved.count)) % resolved.count]
                let fade = 1 - Double(k) / Double(len)
                g.shading = .color(k == 0 ? headColor : Color(hex: 0x3cff6e, alpha: 0.9 * fade))
                ctx.draw(g, at: CGPoint(x: CGFloat(c) * fs + fs / 2, y: CGFloat(row) * fs + fs / 2))
            }
        }

        ctx.fill(Path(CGRect(origin: .zero, size: s)), with: .radialGradient(
            Gradient(colors: [.clear, Color.black.opacity(0.55)]),
            center: CGPoint(x: w / 2, y: h / 2), startRadius: m * 0.35, endRadius: max(w, h) * 0.75))
    }
}
