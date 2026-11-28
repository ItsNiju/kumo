import AppKit
import AVFoundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// macOS doesn't let third-party apps draw on the lock screen. What it *does* show there
/// is the system desktop picture, so we render a still frame of the live wallpaper and set
/// it as the desktop picture for every display. That also keeps the desktop looking right
/// in Mission Control, while the app isn't running, and during login.
@MainActor
enum SystemWallpaper {
    private static let originalsKey = "originalWallpapers"

    static let stillsDir: URL = {
        let dir = Library.baseDir.appendingPathComponent("Stills", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    static func displayID(_ screen: NSScreen) -> CGDirectDisplayID {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    /// Remember whatever the user had before Kumo touched anything, once.
    static func rememberOriginals() {
        var saved = UserDefaults.standard.dictionary(forKey: originalsKey) as? [String: String] ?? [:]
        for screen in NSScreen.screens {
            let key = String(displayID(screen))
            guard saved[key] == nil, let url = NSWorkspace.shared.desktopImageURL(for: screen),
                  !url.path.hasPrefix(stillsDir.path) else { continue }
            saved[key] = url.path
        }
        UserDefaults.standard.set(saved, forKey: originalsKey)
    }

    static func restoreOriginals() -> String {
        let saved = UserDefaults.standard.dictionary(forKey: originalsKey) as? [String: String] ?? [:]
        var restored = 0
        for screen in NSScreen.screens {
            guard let path = saved[String(displayID(screen))], FileManager.default.fileExists(atPath: path) else { continue }
            if (try? NSWorkspace.shared.setDesktopImageURL(URL(fileURLWithPath: path), for: screen, options: [:])) != nil {
                restored += 1
            }
        }
        return restored > 0 ? "Restored your original desktop picture." : "No original desktop picture was saved."
    }

    /// Sets a still of `wp` as the system desktop picture (and therefore the lock screen).
    @discardableResult
    static func sync(_ wp: Wallpaper) async -> String {
        var ok = 0
        for screen in NSScreen.screens {
            guard let url = await still(for: wp, screen: screen) else { continue }
            do {
                try NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [
                    .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue,
                    .allowClipping: true,
                ])
                ok += 1
            } catch {
                NSLog("Kumo: setDesktopImageURL failed: \(error)")
            }
        }
        return ok > 0 ? "Lock screen & desktop picture updated." : "Couldn't update the lock screen picture."
    }

    private static func still(for wp: Wallpaper, screen: NSScreen) async -> URL? {
        let image: CGImage?
        switch wp.source {
        case .image:
            return wp.fileURL // use the original file directly
        case .scene(let kind):
            image = render(kind, size: screen.frame.size, scale: screen.backingScaleFactor)
        case .gif:
            image = wp.fileURL.flatMap { CGImageSourceCreateWithURL($0 as CFURL, nil) }
                .flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
        case .video:
            image = await videoFrame(wp.fileURL!)
        }
        guard let image else { return nil }

        // A fresh filename each time, because macOS caches desktop pictures by URL.
        let id = displayID(screen)
        if let old = try? FileManager.default.contentsOfDirectory(at: stillsDir, includingPropertiesForKeys: nil) {
            for f in old where f.lastPathComponent.hasPrefix("\(id)-") { try? FileManager.default.removeItem(at: f) }
        }
        let url = stillsDir.appendingPathComponent("\(id)-\(Int(Date().timeIntervalSince1970)).jpg")
        return writeJPEG(image, to: url) ? url : nil
    }

    static func render(_ kind: SceneKind, size: CGSize, scale: CGFloat) -> CGImage? {
        let view = Canvas { ctx, s in kind.draw(&ctx, size: s, t: kind.stillTime) }
            .frame(width: size.width, height: size.height)
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        return renderer.cgImage
    }

    static func videoFrame(_ url: URL, maxSize: CGSize = CGSize(width: 6144, height: 6144)) async -> CGImage? {
        let gen = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = maxSize
        gen.requestedTimeToleranceBefore = .positiveInfinity
        gen.requestedTimeToleranceAfter = .positiveInfinity
        return try? await gen.image(at: CMTime(seconds: 0.5, preferredTimescale: 600)).image
    }

    private static func writeJPEG(_ image: CGImage, to url: URL) -> Bool {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
        return CGImageDestinationFinalize(dest)
    }
}
