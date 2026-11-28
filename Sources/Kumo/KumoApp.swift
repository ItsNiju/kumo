import AppKit
import SwiftUI

@main
struct KumoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @ObservedObject private var engine = WallpaperEngine.shared
    @ObservedObject private var library = Library.shared

    init() {
        Settings.registerDefaults()
    }

    var body: some Scene {
        Window("Kumo", id: "gallery") {
            RootView()
                .environmentObject(engine)
                .environmentObject(library)
                .frame(minWidth: 1040, minHeight: 700)
        }
        .defaultSize(width: 1320, height: 860)
        .windowStyle(.hiddenTitleBar)

        MenuBarExtra {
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
        AppPresence.applyDockIcon()
        WallpaperEngine.shared.start()
        WidgetManager.shared.start()
        Updater.shared.start()
        if UserDefaults.standard.bool(forKey: Settings.openWindowAtLaunch) {
            NSApp.activate()
        } else {
            // SwiftUI opens the main window on launch; close it right away to start in the menu bar.
            DispatchQueue.main.async { AppPresence.closeMainWindow() }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

struct MenuContent: View {
    @EnvironmentObject private var engine: WallpaperEngine
    @EnvironmentObject private var library: Library
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Open Gallery…") {
            openWindow(id: "gallery")
            NSApp.activate()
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

    static func closeMainWindow() {
        for window in NSApp.windows where !(window is DesktopWindow) && window.title == "Kumo" {
            window.close()
        }
    }
}
