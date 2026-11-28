import AppKit
import SwiftUI

enum Theme {
    static let bg = Color(hex: 0x0a0a0d)
    static let surface = Color.white.opacity(0.08)
    static let surfaceHover = Color.white.opacity(0.16)
    static let stroke = Color.white.opacity(0.12)
    static let secondary = Color.white.opacity(0.62)
    static let accent = Color(hex: 0x2f7bff)
    static let gutter: CGFloat = 56
}

/// Round frosted icon button (search, add, settings…).
struct GlassCircleButton: View {
    let icon: String
    var size: CGFloat = 46
    var help: String = ""
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size * 0.38, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(Circle().fill(hover ? Theme.surfaceHover : Theme.surface))
                .background(.ultraThinMaterial.opacity(0.6), in: Circle())
                .overlay(Circle().strokeBorder(Theme.stroke))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.15), value: hover)
    }
}

struct Chip: View {
    let title: String
    let selected: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? Color.black : Color.white)
                .padding(.horizontal, 16).padding(.vertical, 8)
                .background(Capsule().fill(selected ? Color.white : (hover ? Theme.surfaceHover : Theme.surface)))
                .overlay(Capsule().strokeBorder(selected ? Color.clear : Theme.stroke))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

struct Badge: View {
    let text: String
    var color: Color = Theme.accent

    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .heavy))
            .foregroundStyle(.white)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Capsule().fill(color))
    }
}

/// Lets the borderless top bar drag the window around.
struct WindowDragArea: NSViewRepresentable {
    final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
    }
    func makeNSView(context: Context) -> DragView { DragView() }
    func updateNSView(_ nsView: DragView, context: Context) {}
}

/// Remote image that fills its frame without affecting layout.
struct FillImage: View {
    let url: URL?
    @State private var image: NSImage?

    var body: some View {
        Color.clear.overlay {
            if let image {
                Image(nsImage: image).resizable().scaledToFill().transition(.opacity)
            } else {
                Color.white.opacity(0.04)
            }
        }
        .clipped()
        .task(id: url) {
            guard let url else { image = nil; return }
            if let cached = ImageCache.shared.cached(url) { image = cached; return }
            image = nil
            let loaded = await ImageCache.shared.load(url)
            withAnimation(.easeOut(duration: 0.25)) { image = loaded }
        }
    }
}

/// Memory-cached, de-duplicated image loading (SwiftUI's AsyncImage drops loads in lazy grids).
@MainActor
final class ImageCache {
    static let shared = ImageCache()
    private let cache = NSCache<NSURL, NSImage>()
    private var inFlight: [URL: Task<NSImage?, Never>] = [:]

    private init() { cache.countLimit = 400 }

    func cached(_ url: URL) -> NSImage? { cache.object(forKey: url as NSURL) }

    /// Empties the in-memory images and the on-disk web cache for motionbgs.com.
    func clear() {
        cache.removeAllObjects()
        MotionBGs.session.configuration.urlCache?.removeAllCachedResponses()
    }

    static var diskSize: Int64 { Int64(MotionBGs.session.configuration.urlCache?.currentDiskUsage ?? 0) }

    func load(_ url: URL) async -> NSImage? {
        if let hit = cached(url) { return hit }
        if let task = inFlight[url] { return await task.value }
        let task = Task<NSImage?, Never> {
            for attempt in 0..<3 {
                if let (data, response) = try? await MotionBGs.session.data(from: url),
                   (response as? HTTPURLResponse)?.statusCode == 200,
                   let image = NSImage(data: data) {
                    return image
                }
                try? await Task.sleep(for: .milliseconds(400 * (attempt + 1)))
            }
            return nil
        }
        inFlight[url] = task
        let image = await task.value
        inFlight[url] = nil
        if let image { cache.setObject(image, forKey: url as NSURL) }
        return image
    }
}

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
