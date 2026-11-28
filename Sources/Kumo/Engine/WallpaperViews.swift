import AppKit
import AVFoundation
import Combine
import ImageIO
import SwiftUI

/// Shared play/pause signal for whatever is drawing on one desktop window.
@MainActor
final class PlaybackState: ObservableObject {
    @Published var paused = false
}

enum Settings {
    static let fps = "fps"
    static let speed = "speed"
    static let videoFill = "videoFill"
    static let syncSystemWallpaper = "syncSystemWallpaper"
    static let pauseOnBattery = "pauseOnBattery"
    static let pauseWhenCovered = "pauseWhenCovered"
    static let rotateMinutes = "rotateMinutes"
    static let currentID = "currentWallpaperID"
    static let nativeLockScreen = "nativeLockScreen"

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            fps: 30,
            speed: 1.0,
            videoFill: true,
            syncSystemWallpaper: true,
            pauseOnBattery: false,
            pauseWhenCovered: true,
            rotateMinutes: 0,
            nativeLockScreen: true,
        ])
    }
}

@MainActor
enum WallpaperViewFactory {
    static func make(_ wp: Wallpaper, state: PlaybackState) -> NSView {
        switch wp.source {
        case .scene(let kind):
            let view = NSHostingView(rootView: DesktopSceneView(kind: kind, state: state))
            view.sizingOptions = []
            return view
        case .video:
            return VideoWallpaperView(url: wp.fileURL!, state: state)
        case .gif:
            return GIFWallpaperView(url: wp.fileURL!, state: state)
        case .image:
            return ImageWallpaperView(url: wp.fileURL!)
        }
    }
}

struct DesktopSceneView: View {
    let kind: SceneKind
    @ObservedObject var state: PlaybackState
    @AppStorage(Settings.fps) private var fps = 30
    @AppStorage(Settings.speed) private var speed = 1.0

    var body: some View {
        SceneCanvas(kind: kind, paused: state.paused, fps: Double(fps), speed: speed)
            .ignoresSafeArea()
    }
}

// MARK: - Video

final class VideoWallpaperView: NSView {
    private let player = AVQueuePlayer()
    private var looper: AVPlayerLooper?
    private let playerLayer = AVPlayerLayer()
    private var bag: Set<AnyCancellable> = []

    init(url: URL, state: PlaybackState) {
        super.init(frame: .zero)
        wantsLayer = true
        layer = CALayer()
        layer?.backgroundColor = NSColor.black.cgColor

        let fill = UserDefaults.standard.bool(forKey: Settings.videoFill)
        playerLayer.player = player
        playerLayer.videoGravity = fill ? .resizeAspectFill : .resizeAspect
        playerLayer.frame = bounds
        playerLayer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        layer?.addSublayer(playerLayer)

        player.isMuted = true
        player.preventsDisplaySleepDuringVideoPlayback = false
        player.defaultRate = Float(UserDefaults.standard.double(forKey: Settings.speed))
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))

        state.$paused
            .removeDuplicates()
            .sink { [weak self] paused in
                guard let self else { return }
                if paused { self.player.pause() } else { self.player.play() }
            }
            .store(in: &bag)
    }

    required init?(coder: NSCoder) { fatalError() }

    deinit { player.pause() }
}

// MARK: - Animated GIF (Core Animation keyframes, no per-frame CPU work)

final class GIFWallpaperView: NSView {
    private let gifLayer = CALayer()
    private var bag: Set<AnyCancellable> = []

    init(url: URL, state: PlaybackState) {
        super.init(frame: .zero)
        wantsLayer = true
        layer = CALayer()
        layer?.backgroundColor = NSColor.black.cgColor
        gifLayer.frame = bounds
        gifLayer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        gifLayer.contentsGravity = UserDefaults.standard.bool(forKey: Settings.videoFill) ? .resizeAspectFill : .resizeAspect
        gifLayer.magnificationFilter = .nearest // keep pixel-art GIFs crisp
        layer?.addSublayer(gifLayer)

        if let (frames, delays) = Self.decode(url), !frames.isEmpty {
            gifLayer.contents = frames[0]
            if frames.count > 1 {
                let total = delays.reduce(0, +)
                var keyTimes: [NSNumber] = []
                var acc = 0.0
                for d in delays { keyTimes.append(NSNumber(value: acc / total)); acc += d }
                keyTimes.append(1)
                let anim = CAKeyframeAnimation(keyPath: "contents")
                anim.values = frames + [frames[frames.count - 1]]
                anim.keyTimes = keyTimes
                anim.calculationMode = .discrete
                anim.duration = total / max(0.1, UserDefaults.standard.double(forKey: Settings.speed))
                anim.repeatCount = .infinity
                anim.isRemovedOnCompletion = false
                gifLayer.add(anim, forKey: "gif")
            }
        }

        state.$paused
            .removeDuplicates()
            .sink { [weak self] paused in self?.setPaused(paused) }
            .store(in: &bag)
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setPaused(_ paused: Bool) {
        if paused {
            guard gifLayer.speed != 0 else { return }
            let t = gifLayer.convertTime(CACurrentMediaTime(), from: nil)
            gifLayer.speed = 0
            gifLayer.timeOffset = t
        } else {
            guard gifLayer.speed == 0 else { return }
            let pausedAt = gifLayer.timeOffset
            gifLayer.speed = 1
            gifLayer.timeOffset = 0
            gifLayer.beginTime = 0
            gifLayer.beginTime = gifLayer.convertTime(CACurrentMediaTime(), from: nil) - pausedAt
        }
    }

    static func decode(_ url: URL) -> ([CGImage], [Double])? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        var frames: [CGImage] = []
        var delays: [Double] = []
        for i in 0..<CGImageSourceGetCount(src) {
            guard let img = CGImageSourceCreateImageAtIndex(src, i, nil) else { continue }
            frames.append(img)
            let props = CGImageSourceCopyPropertiesAtIndex(src, i, nil) as? [CFString: Any]
            let gif = props?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
            let delay = (gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double)
                ?? (gif?[kCGImagePropertyGIFDelayTime] as? Double) ?? 0.1
            delays.append(delay < 0.02 ? 0.1 : delay)
        }
        return (frames, delays)
    }
}

// MARK: - Still image

final class ImageWallpaperView: NSView {
    init(url: URL) {
        super.init(frame: .zero)
        wantsLayer = true
        layer = CALayer()
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.contentsGravity = .resizeAspectFill
        layer?.contents = NSImage(contentsOf: url)
    }

    required init?(coder: NSCoder) { fatalError() }
}
