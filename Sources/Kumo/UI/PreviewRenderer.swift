import AppKit
import SwiftUI

/// Debug helper: `Kumo --render-previews <dir>` writes a 1440x900 PNG of every built-in scene.
@MainActor
enum PreviewRenderer {
    static func renderPreviews(to dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for kind in SceneKind.allCases {
            guard let cg = SystemWallpaper.render(kind, size: CGSize(width: 1440, height: 900), scale: 1) else { continue }
            try? NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])?
                .write(to: dir.appendingPathComponent("\(kind.rawValue).png"))
        }
    }
}
