import AppKit
import SwiftUI

@main
struct KumoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @ObservedObject private var engine = WallpaperEngine.shared
    @ObservedObject private var library = Library.shared

    init() {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--render-previews"), i + 1 < args.count {
            PreviewRenderer.renderPreviews(to: URL(fileURLWithPath: args[i + 1]))
            exit(0)
        }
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
        WallpaperEngine.shared.start()
        Updater.shared.start()
        NSApp.activate()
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
        Button("Update Lock Screen Picture") { engine.syncLockScreen() }
        UpdateMenuItem()
        Divider()
        Button("Quit Kumo") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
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
