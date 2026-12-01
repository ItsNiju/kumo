import Combine
import AppKit
import SwiftUI

enum WidgetKind: String, CaseIterable, Identifiable {
    case clock, calendar, upNext, reminders, weather, nowPlaying, music, photo, worldClock, countdown, note
    case battery, system, network, storage

    var id: String { rawValue }

    var title: String {
        switch self {
        case .clock: "Clock"
        case .calendar: "Calendar"
        case .upNext: "Up Next (today's events)"
        case .reminders: "Reminders"
        case .photo: "Photo frame"
        case .weather: "Weather"
        case .nowPlaying: "Wallpaper controls"
        case .music: "Now Playing (any app)"
        case .worldClock: "World clock"
        case .countdown: "Countdown"
        case .note: "Sticky note"
        case .battery: "Battery"
        case .system: "CPU and memory"
        case .network: "Network speed"
        case .storage: "Storage"
        }
    }

    var icon: String {
        switch self {
        case .clock: "clock.fill"
        case .calendar: "calendar"
        case .upNext: "list.bullet.rectangle.fill"
        case .reminders: "checklist"
        case .photo: "photo.fill"
        case .weather: "cloud.sun.fill"
        case .nowPlaying: "sparkles.tv.fill"
        case .music: "music.note"
        case .worldClock: "globe"
        case .countdown: "hourglass"
        case .note: "note.text"
        case .battery: "battery.75percent"
        case .system: "cpu.fill"
        case .network: "network"
        case .storage: "internaldrive.fill"
        }
    }

    var enabledKey: String { "widget.\(rawValue).enabled" }
    // Per-widget overrides of the global look ("" or -1 means "use the default").
    var styleKey: String { "widget.\(rawValue).style" }
    var tintKey: String { "widget.\(rawValue).tint" }
    var sizeKey: String { "widget.\(rawValue).size" }

    @MainActor var style: WidgetStyle {
        let d = UserDefaults.standard
        return WidgetStyle(rawValue: d.string(forKey: styleKey) ?? "")
            ?? WidgetStyle(rawValue: d.string(forKey: Settings.widgetStyle) ?? "") ?? .glass
    }

    @MainActor var tint: WidgetTint {
        let d = UserDefaults.standard
        if let own = d.object(forKey: tintKey) as? Int, own >= 0, let t = WidgetTint(rawValue: own) { return t }
        return WidgetTint(rawValue: d.integer(forKey: Settings.widgetTint)) ?? .none
    }

    @MainActor var scale: CGFloat {
        let d = UserDefaults.standard
        return (WidgetSize(rawValue: d.string(forKey: sizeKey) ?? "")
            ?? WidgetSize(rawValue: d.string(forKey: Settings.widgetSize) ?? "") ?? .medium).scale
    }
    var originKey: String { "widget.\(rawValue).origin" }

    /// Size at the Medium scale.
    var baseSize: CGSize {
        switch self {
        case .clock: CGSize(width: 320, height: 150)
        case .calendar: CGSize(width: 230, height: 230)
        case .upNext: CGSize(width: 320, height: 230)
        case .reminders: CGSize(width: 320, height: 230)
        case .photo: CGSize(width: 230, height: 230)
        case .weather: CGSize(width: 230, height: 150)
        case .nowPlaying: CGSize(width: 320, height: 110)
        case .music: CGSize(width: 340, height: 130)
        case .worldClock: CGSize(width: 320, height: 170)
        case .countdown: CGSize(width: 230, height: 150)
        case .note: CGSize(width: 230, height: 230)
        case .battery: CGSize(width: 150, height: 150)
        case .system: CGSize(width: 230, height: 150)
        case .network: CGSize(width: 230, height: 110)
        case .storage: CGSize(width: 230, height: 110)
        }
    }
}

enum WidgetStyle: String, CaseIterable, Identifiable {
    case glass, clearGlass, frosted, minimal
    var id: String { rawValue }
    var title: String {
        switch self {
        case .glass: "Liquid Glass"
        case .clearGlass: "Clear Glass"
        case .frosted: "Frosted"
        case .minimal: "No background"
        }
    }
}

enum WidgetSize: String, CaseIterable, Identifiable {
    case small, medium, large
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var scale: CGFloat {
        switch self {
        case .small: 0.82
        case .medium: 1
        case .large: 1.25
        }
    }
}

extension Settings {
    static let widgetsEnabled = "widgetsEnabled"
    static let widgetStyle = "widgetStyle"
    static let widgetSize = "widgetSize"
    static let widgetsLocked = "widgetsLocked"
    static let widgetTint = "widgetTint"
    static let clock24h = "clock24h"
    static let clockSeconds = "clockSeconds"

    static func registerWidgetDefaults() {
        var defaults: [String: Any] = [
            widgetsEnabled: false,
            widgetStyle: WidgetStyle.glass.rawValue,
            widgetSize: WidgetSize.medium.rawValue,
            widgetsLocked: false,
            widgetTint: 0,
            widgetAccent: WidgetAccent.standard.rawValue,
            clock24h: false,
            clockSeconds: false,
            widgetFocus: WidgetFocus.keep.rawValue,
            musicLayout: MusicLayout.compact.rawValue,
            musicProgress: true,
            photoInterval: 15,
        ]
        for kind in WidgetKind.allCases {
            defaults[kind.enabledKey] = [.clock, .calendar, .upNext, .nowPlaying].contains(kind)
        }
        UserDefaults.standard.register(defaults: defaults)
    }
}

/// Owns one small window per enabled widget, on the main display.
@MainActor
final class WidgetManager: ObservableObject {
    static let shared = WidgetManager()

    private var windows: [WidgetKind: WidgetWindow] = [:]
    private var observers: [NSObjectProtocol] = []
    private var bag: Set<AnyCancellable> = []

    /// Colors picked from the current wallpaper and album art, for the "Match" tints.
    @Published private(set) var wallpaperColor: NSColor?
    @Published private(set) var artworkColor: NSColor?

    func start() {
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                        object: nil, queue: .main) { _ in
            Task { @MainActor in WidgetManager.shared.clampAll() }
        })
        WallpaperEngine.shared.$current
            .map { $0?.id }
            .removeDuplicates()
            .sink { _ in Task { @MainActor in await WidgetManager.shared.updateWallpaperColor() } }
            .store(in: &bag)
        NowPlaying.shared.$artwork
            .sink { image in
                Task { @MainActor in
                    let m = WidgetManager.shared
                    m.artworkColor = image.flatMap(ColorExtract.vibrant)
                    m.retint()
                }
            }
            .store(in: &bag)
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in WidgetManager.shared.applyFocus(animated: true) }
        })
        refresh()
    }

    /// Like Apple's desktop widgets: step back while you work in an app, come forward on the desktop.
    func applyFocus(animated: Bool) {
        let focus = WidgetFocus(rawValue: UserDefaults.standard.string(forKey: Settings.widgetFocus) ?? "") ?? .keep
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let onDesktop = front == nil || front == "com.apple.finder" || front == Bundle.main.bundleIdentifier
        let alpha: CGFloat = onDesktop || focus == .keep ? 1 : (focus == .dim ? 0.4 : 0)
        for window in windows.values {
            window.ignoresMouseEvents = alpha == 0
            if animated {
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.35
                    window.animator().alphaValue = alpha
                }
            } else {
                window.alphaValue = alpha
            }
        }
    }

    /// Shows, hides and restyles widgets to match Settings.
    func refresh() {
        let d = UserDefaults.standard
        let on = d.bool(forKey: Settings.widgetsEnabled)
        for kind in WidgetKind.allCases {
            if on && d.bool(forKey: kind.enabledKey) {
                let window = windows[kind] ?? WidgetWindow(kind: kind)
                windows[kind] = window
                window.build()
                place(window)
                window.orderFront(nil)
            } else if let window = windows.removeValue(forKey: kind) {
                window.close()
            }
        }
        func shown(_ kinds: WidgetKind...) -> Bool { on && kinds.contains { d.bool(forKey: $0.enabledKey) } }
        SystemMonitor.shared.setRunning(shown(.system, .battery, .network, .storage))
        EventsStore.shared.setActive(shown(.calendar, .upNext))
        WeatherStore.shared.setRunning(shown(.weather))
        NowPlaying.shared.setRunning(shown(.music))
        RemindersStore.shared.setActive(shown(.reminders))
        PhotoStore.shared.setRunning(shown(.photo))
        applyFocus(animated: false)
    }

    private func updateWallpaperColor() async {
        guard let wp = WallpaperEngine.shared.current else { wallpaperColor = nil; retint(); return }
        let image = await Thumbnailer.thumbnail(for: wp, maxPixels: 240)
        guard WallpaperEngine.shared.current?.id == wp.id else { return }
        wallpaperColor = image.flatMap(ColorExtract.vibrant)
        retint()
    }

    /// Re-applies tints without rebuilding the widgets.
    func retint() {
        windows.values.forEach { $0.applyTint() }
    }

    /// Rebuilds one widget after its look changed.
    func rebuild(_ kind: WidgetKind) {
        guard let window = windows[kind] else { return }
        let origin = window.frame.origin
        let oldHeight = window.frame.height
        window.build()
        // Keep the top edge where it was when the size changes.
        window.setFrameOrigin(NSPoint(x: origin.x, y: origin.y + oldHeight - window.frame.height))
    }

    func remove(_ kind: WidgetKind) {
        UserDefaults.standard.set(false, forKey: kind.enabledKey)
        refresh()
    }

    /// True when at least one widget is on screen and not covered or faded out.
    var anyVisible: Bool {
        windows.values.contains { $0.alphaValue > 0.05 && $0.occlusionState.contains(.visible) }
    }

    func resetPositions() {
        for kind in WidgetKind.allCases { UserDefaults.standard.removeObject(forKey: kind.originKey) }
        refresh()
    }

    func didMove(_ window: WidgetWindow) {
        UserDefaults.standard.set(NSStringFromPoint(window.frame.origin), forKey: window.kind.originKey)
    }

    private func place(_ window: WidgetWindow) {
        let size = window.frame.size
        if let saved = UserDefaults.standard.string(forKey: window.kind.originKey) {
            let origin = NSPointFromString(saved)
            let frame = NSRect(origin: origin, size: size)
            if NSScreen.screens.contains(where: { $0.visibleFrame.intersects(frame) }) {
                window.setFrameOrigin(origin)
                return
            }
        }
        window.setFrameOrigin(defaultOrigin(for: window.kind, size: size))
    }

    /// Stacks widgets in columns from the top left of the main display (desktop icons live on the right).
    private func defaultOrigin(for kind: WidgetKind, size: CGSize) -> NSPoint {
        guard let screen = NSScreen.screens.first else { return .zero }
        let area = screen.visibleFrame
        let gap: CGFloat = 16
        var x = area.minX + 32
        var top = area.maxY - 32
        var columnWidth: CGFloat = 0
        for k in WidgetKind.allCases where k == kind || UserDefaults.standard.bool(forKey: k.enabledKey) {
            let w = k.baseSize.width * k.scale, h = k.baseSize.height * k.scale
            if top - h < area.minY + 16, columnWidth > 0 {
                x += columnWidth + gap
                top = area.maxY - 32
                columnWidth = 0
            }
            if k == kind { return NSPoint(x: x, y: top - h) }
            top -= h + gap
            columnWidth = max(columnWidth, w)
        }
        return NSPoint(x: area.minX + 32, y: area.minY + 32)
    }

    private func clampAll() {
        for window in windows.values { place(window) }
    }
}

/// A small borderless panel just above the desktop icons and below every app window.
final class WidgetWindow: NSPanel, NSWindowDelegate {
    let kind: WidgetKind

    private var glassView: NSView?
    private var tintOverlay: NSView?

    init(kind: WidgetKind) {
        self.kind = kind
        super.init(contentRect: NSRect(origin: .zero, size: kind.baseSize),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        isOpaque = false
        backgroundColor = .clear
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        animationBehavior = .none
        appearance = NSAppearance(named: .darkAqua)
        delegate = self
    }

    /// Only the sticky note takes typing.
    override var canBecomeKey: Bool { kind == .note }
    override var canBecomeMain: Bool { false }

    private var dragStart: (mouse: NSPoint, origin: NSPoint)?
    private var dragging = false

    /// Drag from anywhere on the widget (a short move threshold keeps clicks working).
    /// The sticky note only drags by its header, so you can still select text.
    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            dragging = false
            let locked = UserDefaults.standard.bool(forKey: Settings.widgetsLocked)
            let inNoteBody = kind == .note && event.locationInWindow.y < frame.height - 44 * MainActor.assumeIsolated { kind.scale }
            dragStart = locked || inNoteBody ? nil : (NSEvent.mouseLocation, frame.origin)
        case .leftMouseDragged:
            if let start = dragStart {
                let p = NSEvent.mouseLocation
                let dx = p.x - start.mouse.x, dy = p.y - start.mouse.y
                if dragging || hypot(dx, dy) > 4 {
                    dragging = true
                    setFrameOrigin(NSPoint(x: start.origin.x + dx, y: start.origin.y + dy))
                    return
                }
            }
        case .rightMouseDown:
            MainActor.assumeIsolated { showMenu(event) }
            return
        case .leftMouseUp:
            dragStart = nil
            if dragging {
                dragging = false
                return // a drag, not a click
            }
        default:
            break
        }
        super.sendEvent(event)
    }

    func windowDidMove(_ notification: Notification) {
        MainActor.assumeIsolated { WidgetManager.shared.didMove(self) }
    }

    @MainActor
    func build() {
        let style = kind.style
        let scale = kind.scale
        let size = CGSize(width: kind.baseSize.width * scale, height: kind.baseSize.height * scale)
        let radius = 26 * scale
        let rect = NSRect(origin: .zero, size: size)

        let host = NSHostingView(rootView: WidgetContent(kind: kind, scale: scale, style: style)
            .environmentObject(WallpaperEngine.shared))
        host.sizingOptions = []
        host.frame = rect
        host.autoresizingMask = [.width, .height]

        glassView = nil
        tintOverlay = nil
        hasShadow = style == .frosted
        let root: NSView
        switch style {
        case .glass, .clearGlass:
            if #available(macOS 26.0, *) {
                let glass = NSGlassEffectView(frame: rect)
                glass.cornerRadius = radius
                glass.style = style == .clearGlass ? .clear : .regular
                glass.contentView = host
                glassView = glass
                root = glass
            } else {
                root = frosted(rect, radius: radius, host: host)
                hasShadow = true
            }
        case .frosted:
            root = frosted(rect, radius: radius, host: host)
        case .minimal:
            root = host
        }
        contentView = root
        setContentSize(size)
        applyTint()
    }

    @MainActor
    func applyTint() {
        let color = kind.tint.resolved
        if #available(macOS 26.0, *), let glass = glassView as? NSGlassEffectView {
            glass.tintColor = color?.withAlphaComponent(0.34)
        }
        tintOverlay?.layer?.backgroundColor = color?.withAlphaComponent(0.28).cgColor ?? NSColor.clear.cgColor
    }

    @MainActor
    private func frosted(_ rect: NSRect, radius: CGFloat, host: NSView) -> NSView {
        let fx = NSVisualEffectView(frame: rect)
        fx.material = .hudWindow
        fx.blendingMode = .behindWindow
        fx.state = .active
        fx.maskImage = NSImage(size: rect.size, flipped: false) { r in
            NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius).fill()
            return true
        }
        let overlay = NSView(frame: rect)
        overlay.wantsLayer = true
        overlay.autoresizingMask = [.width, .height]
        fx.addSubview(overlay)
        tintOverlay = overlay
        fx.addSubview(host)
        return fx
    }

    // MARK: Right-click menu

    @MainActor
    private func showMenu(_ event: NSEvent) {
        let d = UserDefaults.standard
        let menu = NSMenu()
        menu.autoenablesItems = false

        let style = NSMenu()
        let ownStyle = d.string(forKey: kind.styleKey) ?? ""
        style.addItem(item("Default", checked: ownStyle.isEmpty) { d.removeObject(forKey: self.kind.styleKey) })
        style.addItem(.separator())
        for s in WidgetStyle.allCases {
            style.addItem(item(s.title, checked: ownStyle == s.rawValue) { d.set(s.rawValue, forKey: self.kind.styleKey) })
        }
        menu.addItem(submenu("Style", style))

        let tint = NSMenu()
        let ownTint = (d.object(forKey: kind.tintKey) as? Int) ?? -1
        tint.addItem(item("Default", checked: ownTint < 0) { d.removeObject(forKey: self.kind.tintKey) })
        tint.addItem(.separator())
        for t in WidgetTint.allCases where t != .artwork || kind == .music {
            tint.addItem(item(t.title, checked: ownTint == t.rawValue) { d.set(t.rawValue, forKey: self.kind.tintKey) })
        }
        menu.addItem(submenu("Tint", tint))

        let size = NSMenu()
        let ownSize = d.string(forKey: kind.sizeKey) ?? ""
        size.addItem(item("Default", checked: ownSize.isEmpty) { d.removeObject(forKey: self.kind.sizeKey) })
        size.addItem(.separator())
        for s in WidgetSize.allCases {
            size.addItem(item(s.title, checked: ownSize == s.rawValue) { d.set(s.rawValue, forKey: self.kind.sizeKey) })
        }
        menu.addItem(submenu("Size", size))

        if kind.hasAccent {
            let accent = NSMenu()
            let ownAccent = d.string(forKey: kind.accentKey) ?? ""
            accent.addItem(item("Default", checked: ownAccent.isEmpty) { d.removeObject(forKey: self.kind.accentKey) })
            accent.addItem(.separator())
            for a in WidgetAccent.allCases {
                accent.addItem(item(a.title, checked: ownAccent == a.rawValue) { d.set(a.rawValue, forKey: self.kind.accentKey) })
            }
            menu.addItem(submenu("Accent Color", accent))
        }

        if kind == .music {
            menu.addItem(.separator())
            let layout = NSMenu()
            let current = MusicLayout.current
            for l in MusicLayout.allCases {
                layout.addItem(item(l.title, checked: current == l, rebuild: false) {
                    d.set(l.rawValue, forKey: Settings.musicLayout)
                })
            }
            menu.addItem(submenu("Layout", layout))
            let progress = d.bool(forKey: Settings.musicProgress)
            menu.addItem(item("Show Progress Bar", checked: progress, rebuild: false) {
                d.set(!progress, forKey: Settings.musicProgress)
            })
        }

        menu.addItem(.separator())
        menu.addItem(item("Remove Widget", checked: false, rebuild: false) {
            WidgetManager.shared.remove(self.kind)
        })
        NSMenu.popUpContextMenu(menu, with: event, for: contentView ?? NSView())
    }

    private func submenu(_ title: String, _ sub: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = sub
        return item
    }

    @MainActor
    private func item(_ title: String, checked: Bool, rebuild: Bool = true, _ action: @escaping @MainActor () -> Void) -> NSMenuItem {
        let item = ClosureMenuItem(title: title) {
            action()
            if rebuild { WidgetManager.shared.rebuild(self.kind) }
        }
        item.state = checked ? .on : .off
        return item
    }
}

final class ClosureMenuItem: NSMenuItem {
    private let handler: @MainActor () -> Void

    init(title: String, handler: @escaping @MainActor () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError() }

    @objc private func run() { MainActor.assumeIsolated { handler() } }
}

enum WidgetTint: Int, CaseIterable, Identifiable {
    // Raw values are stored in settings, so they stay fixed.
    case none = 0, wallpaper = 6, artwork = 7, blue = 1, purple = 2, pink = 3, orange = 4, green = 5
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .none: "None"
        case .wallpaper: "Match wallpaper"
        case .artwork: "Match album art"
        case .blue: "Blue"
        case .purple: "Purple"
        case .pink: "Pink"
        case .orange: "Orange"
        case .green: "Green"
        }
    }
    var swatch: Color {
        switch self {
        case .none, .wallpaper, .artwork: .gray
        case .blue: Color(hex: 0x2f7bff)
        case .purple: Color(hex: 0x8b6cff)
        case .pink: Color(hex: 0xff5fa2)
        case .orange: Color(hex: 0xff9f43)
        case .green: Color(hex: 0x2ed47a)
        }
    }
    /// The actual color right now ("Match" tints follow the wallpaper or album art).
    @MainActor var resolved: NSColor? {
        switch self {
        case .none: nil
        case .wallpaper: WidgetManager.shared.wallpaperColor
        case .artwork: WidgetManager.shared.artworkColor ?? WidgetManager.shared.wallpaperColor
        default: NSColor(swatch)
        }
    }
}

