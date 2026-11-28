import SwiftUI

/// Built-in procedurally rendered live wallpapers.
enum SceneKind: String, Codable, CaseIterable, Identifiable {
    // Anime
    case sakuraTwilight, neonRain, starryWish
    // Aesthetic
    case vaporSunset, aurora, dreamBlobs
    // Games
    case pixelQuest, hyperdrive, codeRain

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sakuraTwilight: "Sakura Twilight"
        case .neonRain: "Neon Rain"
        case .starryWish: "Starry Wish"
        case .vaporSunset: "Vapor Sunset"
        case .aurora: "Aurora"
        case .dreamBlobs: "Pastel Dream"
        case .pixelQuest: "Pixel Quest"
        case .hyperdrive: "Hyperdrive"
        case .codeRain: "Code Rain"
        }
    }

    var subtitle: String {
        switch self {
        case .sakuraTwilight: "Falling petals, torii gate, moonrise"
        case .neonRain: "Rainy anime city at night"
        case .starryWish: "Shooting stars over a lonely hill"
        case .vaporSunset: "Synthwave sun and endless grid"
        case .aurora: "Northern lights over the mountains"
        case .dreamBlobs: "Soft drifting pastel gradients"
        case .pixelQuest: "8-bit parallax adventure"
        case .hyperdrive: "Warp-speed starfield"
        case .codeRain: "Cascading katakana glyphs"
        }
    }

    var category: Category {
        switch self {
        case .sakuraTwilight, .neonRain, .starryWish: .anime
        case .vaporSunset, .aurora, .dreamBlobs: .aesthetic
        case .pixelQuest, .hyperdrive, .codeRain: .games
        }
    }

    /// The moment used for still frames (lock screen, gallery thumbnails).
    var stillTime: Double {
        switch self {
        case .starryWish: 5.04 // mid shooting star
        case .codeRain: 20
        default: 12
        }
    }

    func draw(_ ctx: inout GraphicsContext, size: CGSize, t: Double) {
        guard size.width > 1, size.height > 1 else { return }
        switch self {
        case .sakuraTwilight: SakuraTwilight.draw(&ctx, size, t)
        case .neonRain: NeonRain.draw(&ctx, size, t)
        case .starryWish: StarryWish.draw(&ctx, size, t)
        case .vaporSunset: VaporSunset.draw(&ctx, size, t)
        case .aurora: Aurora.draw(&ctx, size, t)
        case .dreamBlobs: DreamBlobs.draw(&ctx, size, t)
        case .pixelQuest: PixelQuest.draw(&ctx, size, t)
        case .hyperdrive: Hyperdrive.draw(&ctx, size, t)
        case .codeRain: CodeRain.draw(&ctx, size, t)
        }
    }
}

/// Accumulates scaled time so speed changes and pauses never cause jumps.
final class SceneClock {
    private(set) var t: Double
    private var last: Date?

    init(start: Double) { t = start }

    func tick(_ date: Date, speed: Double) -> Double {
        if let last {
            let dt = min(max(date.timeIntervalSince(last), 0), 0.1)
            t += dt * speed
        }
        last = date
        return t
    }
}

/// A live, animated rendering of a scene.
struct SceneCanvas: View {
    let kind: SceneKind
    var paused: Bool = false
    var fps: Double = 30
    var speed: Double = 1

    @State private var clock: SceneClock

    init(kind: SceneKind, paused: Bool = false, fps: Double = 30, speed: Double = 1) {
        self.kind = kind
        self.paused = paused
        self.fps = fps
        self.speed = speed
        _clock = State(initialValue: SceneClock(start: kind.stillTime))
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / max(fps, 1), paused: paused)) { timeline in
            Canvas { ctx, size in
                let t = clock.tick(timeline.date, speed: paused ? 0 : speed)
                kind.draw(&ctx, size: size, t: t)
            }
        }
    }
}
