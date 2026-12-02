import AppKit
import SwiftUI

@main
struct KumoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @ObservedObject private var engine = WallpaperEngine.shared
    @ObservedObject private var library = Library.shared
    @AppStorage(Settings.hideMenuBarIcon) private var hideMenuBarIcon = false

    init() {
        Settings.registerDefaults()
    }

    private var menuBarIconInserted: Binding<Bool> {
        Binding(
            get: { !hideMenuBarIcon },
            set: { hideMenuBarIcon = !$0 }
        )
    }

    var body: some Scene {
        MenuBarExtra(isInserted: menuBarIconInserted) {
            MenuContent()
                .environmentObject(engine)
                .environmentObject(library)
        } label: {
            Image(systemName: engine.userPaused ? "pause.circle" : "sparkles.tv")
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Search text belongs to the gallery window, not the app: keep it across a
        // window close, but don't restore stale text after the store has been recreated.
        UserDefaults.standard.removeObject(forKey: Settings.galleryQuery)
        AppPresence.applyDockIcon()
        WallpaperEngine.shared.start()
        WidgetManager.shared.start()
        Updater.shared.start()
        // Starting at login, stay in the menu bar; the gallery would only cost memory.
        if UserDefaults.standard.bool(forKey: Settings.openWindowAtLaunch) && !Self.launchedAtLogin {
            GalleryWindow.show()
        }
    }

    private static var launchedAtLogin: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent else { return false }
        return event.eventID == kAEOpenApplication
            && event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// Opening Kumo again (Spotlight, Finder, the Dock) while it's running shows the gallery.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // The wallpaper and widget windows always count as visible, so ignore `flag`.
        GalleryWindow.show()
        return false
    }
}

struct MenuContent: View {
    @EnvironmentObject private var engine: WallpaperEngine
    @EnvironmentObject private var library: Library

    var body: some View {
        Button("Open Gallery…") {
            GalleryWindow.show()
        }
        .keyboardShortcut("o")

        Divider()
        Text("Now playing: \(engine.current?.name ?? "None")")
        Button(engine.userPaused ? "Resume" : "Pause") { engine.userPaused.toggle() }
            .keyboardShortcut("p")
        Button("Next Wallpaper") { engine.step(1) }
            .keyboardShortcut("]")
        Button("Previous Wallpaper") { engine.step(-1) }
            .keyboardShortcut("[")
        Button("Shuffle") { engine.shuffle() }
            .keyboardShortcut("s")

        Menu("Wallpapers") {
            ForEach(Category.allCases) { category in
                let items = library.wallpapers(in: category)
                if !items.isEmpty {
                    Section(category.title) {
                        ForEach(items) { wp in
                            Button {
                                engine.apply(wp)
                            } label: {
                                if engine.current?.id == wp.id {
                                    Label(wp.name, systemImage: "checkmark")
                                } else {
                                    Text(wp.name)
                                }
                            }
                        }
                    }
                }
            }
        }

        Divider()
        WidgetsMenuItem()
        Button("Update Lock Screen Picture") { engine.syncLockScreen() }
        UpdateMenuItem()
        Divider()
        Button("Quit Kumo") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}

struct WidgetsMenuItem: View {
    @AppStorage(Settings.widgetsEnabled) private var on = false

    var body: some View {
        Toggle("Desktop Widgets", isOn: $on)
            .onChange(of: on) { WidgetManager.shared.refresh() }
    }
}

struct UpdateMenuItem: View {
    @ObservedObject private var updater = Updater.shared

    var body: some View {
        if let release = updater.readyRelease {
            Button("Restart to Update to \(release.version)") { updater.installAndRelaunch() }
        } else if case .downloading(let v, let p) = updater.state {
            Text("Downloading \(v)… \(Int(p * 100))%")
        } else {
            Button("Check for Updates…") { Task { await updater.check(userInitiated: true) } }
        }
    }
}

@MainActor
enum AppPresence {
    /// Kumo is a menu bar app; the Dock icon is optional.
    static func applyDockIcon() {
        let show = UserDefaults.standard.bool(forKey: Settings.showDockIcon)
        NSApp.setActivationPolicy(show ? .regular : .accessory)
        if show { NSApp.activate() }
    }
}

/// The gallery window. It's built when opened and thrown away when closed, so a closed
/// gallery holds no images, previews or layers while Kumo runs in the menu bar.
@MainActor
final class GalleryWindow: NSObject, NSWindowDelegate {
    private static var current: GalleryWindow?
    private let window: NSWindow
    private var closed = false
    private var quitMonitor: Any?

    static func show() {
        if let current, !current.closed {
            if current.window.isMiniaturized { current.window.deminiaturize(nil) }
            current.window.makeKeyAndOrderFront(nil)
        } else {
            let gallery = GalleryWindow()
            current = gallery
            gallery.window.makeKeyAndOrderFront(nil)
        }
        NSApp.unhide(nil)
        NSApp.activate()
    }

    private override init() {
        let root = RootView()
            .environmentObject(WallpaperEngine.shared)
            .environmentObject(Library.shared)
            .frame(minWidth: 1040, minHeight: 700)
        let hosting = NSHostingController(rootView: root)
        hosting.sizingOptions = [.minSize]
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1320, height: 860),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        super.init()
        window.contentViewController = hosting
        window.title = "Kumo"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.setContentSize(NSSize(width: 1320, height: 860))
        if !window.setFrameUsingName("KumoGallery") { window.center() }
        window.setFrameAutosaveName("KumoGallery")
        installQuitShortcut()
    }

    /// A menu bar app has no always-visible application menu, so handle ⌘Q while
    /// the gallery is open even when the status item is hidden.
    private func installQuitShortcut() {
        quitMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
            if flags == .command, event.charactersIgnoringModifiers?.lowercased() == "q" {
                NSApp.terminate(nil)
                return nil
            }
            return event
        }
    }

    private func removeQuitShortcut() {
        if let quitMonitor { NSEvent.removeMonitor(quitMonitor) }
        quitMonitor = nil
    }

    func windowWillClose(_ notification: Notification) {
        closed = true
        removeQuitShortcut()
        // Let the close finish, then drop the window and everything in it.
        DispatchQueue.main.async {
            self.window.contentViewController = nil
            if GalleryWindow.current === self { GalleryWindow.current = nil }
        }
    }
}
