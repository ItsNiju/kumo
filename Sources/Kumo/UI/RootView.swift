import AppKit
import SwiftUI

enum MainTab: String, CaseIterable, Identifiable {
    case home = "Home", explore = "Explore", library = "Library"
    var id: String { rawValue }
    var index: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}

/// One spring for everything that moves when switching tabs (pages and the nav pill).
extension Animation {
    static let tabSwitch = Animation.spring(response: 0.46, dampingFraction: 0.9)
}

private struct TabActiveKey: EnvironmentKey { static let defaultValue = true }

extension EnvironmentValues {
    /// False while a page is kept alive but hidden behind another tab.
    var isTabActive: Bool {
        get { self[TabActiveKey.self] }
        set { self[TabActiveKey.self] = newValue }
    }
}

struct RootView: View {
    @EnvironmentObject private var engine: WallpaperEngine
    @EnvironmentObject private var library: Library
    @ObservedObject private var store = MotionBGsStore.shared
    /// The gallery window is destroyed when closed, so keep the selected tab in defaults.
    @AppStorage(Settings.galleryTab) private var tabRaw = MainTab.home.rawValue
    private var tab: MainTab { MainTab(rawValue: tabRaw) ?? .home }
    /// Pages are created on first visit and then kept alive, so switching never rebuilds them.
    @State private var visited: Set<MainTab> = [.home]
    @State private var showSettings = false
    @State private var searchToken = 0
    @State private var dropTargeted = false
    /// False while the window is minimized, hidden or fully covered: previews stop playing.
    @State private var windowVisible = true

    /// The gallery's decoded images are only worth keeping while it's on screen.
    private func releaseImageMemory() {
        ImageCache.shared.purgeMemory()
        Thumbnailer.purge()
    }

    var body: some View {
        ZStack(alignment: .top) {
            Theme.bg.ignoresSafeArea()
                .background(WindowVisibilityReader(visible: $windowVisible))
                .onChange(of: windowVisible) { _, visible in if !visible { releaseImageMemory() } }
                .onDisappear { releaseImageMemory() }

            ZStack {
                page(.home) {
                    HomeView(seeAll: { topic in
                        store.select(topic)
                        select(.explore)
                    })
                }
                page(.explore) { ExploreView(focusToken: searchToken) }
                page(.library) { LibraryView(importAction: importFiles) }
            }
            .ignoresSafeArea(edges: .top)

            TopBar(tab: Binding(get: { tab }, set: { select($0) }),
                   onSearch: { select(.explore); searchToken += 1 },
                   onAdd: importFiles,
                   onSettings: { showSettings = true })
        }
        .preferredColorScheme(.dark)
        .foregroundStyle(.white)
        .overlay(alignment: .bottom) { toast }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.8), style: StrokeStyle(lineWidth: 3, dash: [12, 8]))
                    .background(Color.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .overlay(Label("Drop videos, GIFs or images to add them", systemImage: "square.and.arrow.down")
                        .font(.title2.weight(.semibold)))
                    .padding(20)
                    .allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            let added = library.importFiles(urls)
            if let first = added.first { engine.apply(first); select(.library) }
            return !added.isEmpty
        } isTargeted: { dropTargeted = $0 }
        .sheet(isPresented: $showSettings) {
            SettingsView(onDone: { showSettings = false })
                .frame(width: 800, height: 600)
                .preferredColorScheme(.dark)
                .environmentObject(engine)
                .environmentObject(library)
        }
        .alert("Download failed", isPresented: Binding(
            get: { store.downloadError != nil }, set: { if !$0 { store.downloadError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: { Text(store.downloadError ?? "") }
        .onAppear {
            visited.insert(tab)
            NSApp.activate()
        }
    }

    @ViewBuilder private var toast: some View {
        if let msg = engine.statusMessage {
            Label(msg, systemImage: "checkmark.circle.fill")
                .font(.callout.weight(.medium))
                .padding(.horizontal, 18).padding(.vertical, 11)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.stroke))
                .padding(.bottom, 24)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .animation(.spring(duration: 0.4), value: engine.statusMessage)
        }
    }

    private func importFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = Library.importableTypes
        panel.message = "Choose videos, GIFs or images to use as wallpapers"
        guard panel.runModal() == .OK else { return }
        let added = library.importFiles(panel.urls)
        if let first = added.first { engine.apply(first); select(.library) }
    }

    private func select(_ newTab: MainTab) {
        guard newTab != tab else { return }
        visited.insert(newTab)
        withAnimation(.tabSwitch) { tabRaw = newTab.rawValue }
    }

    /// A kept-alive page. The incoming page slides in from the side it lives on
    /// (Home ← Explore ← Library), with a slight scale and crossfade.
    @ViewBuilder
    private func page<Content: View>(_ which: MainTab, @ViewBuilder content: () -> Content) -> some View {
        if visited.contains(which) || which == tab {
            let shown = tab == which
            let active = shown && windowVisible
            let side: CGFloat = which.index < tab.index ? -1 : 1
            content()
                .environment(\.isTabActive, active)
                .opacity(shown ? 1 : 0)
                .scaleEffect(shown ? 1 : 0.985, anchor: .top)
                .offset(x: shown ? 0 : side * 36)
                .allowsHitTesting(shown)
                .accessibilityHidden(!shown)
                .zIndex(shown ? 1 : 0)
        }
    }
}

// MARK: - Top bar

struct TopBar: View {
    @Binding var tab: MainTab
    let onSearch: () -> Void
    let onAdd: () -> Void
    let onSettings: () -> Void
    @EnvironmentObject private var engine: WallpaperEngine
    @Namespace private var pill

    var body: some View {
        ZStack {
            HStack(spacing: 12) {
                HStack(spacing: 12) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 50, height: 50)
                        .shadow(color: Color(hex: 0x8b6cff).opacity(0.45), radius: 10)
                    Text("Kumo").font(.system(size: 24, weight: .bold))
                }
                .allowsHitTesting(false)
                Spacer()
                UpdatePill()
                GlassCircleButton(icon: engine.userPaused ? "play.fill" : "pause.fill",
                                  help: engine.userPaused ? "Resume wallpaper" : "Pause wallpaper") {
                    engine.userPaused.toggle()
                }
                GlassCircleButton(icon: "plus", help: "Import videos, GIFs or images", action: onAdd)
                GlassCircleButton(icon: "gearshape.fill", help: "Settings", action: onSettings)
            }

            HStack(spacing: 12) {
                HStack(spacing: 2) {
                    ForEach(MainTab.allCases) { t in
                        Button { tab = t } label: {
                            Text(t.rawValue)
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(tab == t ? Color.black : Color.white)
                                .padding(.horizontal, 22).padding(.vertical, 10)
                                .background {
                                    if tab == t {
                                        Capsule().fill(Color.white).matchedGeometryEffect(id: "pill", in: pill)
                                    }
                                }
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(5)
                .background(Capsule().fill(Theme.surface))
                .background(.ultraThinMaterial.opacity(0.6), in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.stroke))
                .animation(.tabSwitch, value: tab)

                GlassCircleButton(icon: "magnifyingglass", help: "Search wallpapers", action: onSearch)
            }
        }
        .padding(.horizontal, 40)
        .padding(.top, 34)
        .padding(.bottom, 18)
        .background {
            ZStack {
                LinearGradient(colors: [.black.opacity(0.75), .black.opacity(0)], startPoint: .top, endPoint: .bottom)
                WindowDragArea()
            }
            .ignoresSafeArea()
        }
    }
}

/// Shows up in the top bar only while an update is downloading or ready to install.
struct UpdatePill: View {
    @ObservedObject private var updater = Updater.shared
    @State private var showingNotes = false

    var body: some View {
        if let release = updater.readyRelease {
            Button { showingNotes = true } label: {
                Label("Restart to update · \(release.version)", systemImage: "arrow.down.circle.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 16).padding(.vertical, 11)
                    .background(Capsule().fill(Color.white))
            }
            .buttonStyle(.plain)
            .help(release.notes.isEmpty ? "A new version of Kumo is ready" : release.notes)
            .popover(isPresented: $showingNotes, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Kumo \(release.version) is ready")
                        .font(.headline)
                    ReleaseNotesView(notes: release.notes)
                    HStack {
                        Spacer()
                        Button("Cancel") { showingNotes = false }
                            .keyboardShortcut(.cancelAction)
                        Button("Restart to Update") {
                            showingNotes = false
                            updater.installAndRelaunch()
                        }
                        .keyboardShortcut(.defaultAction)
                    }
                }
                .padding(16)
                .frame(width: 380)
            }
        } else if case .downloading(let version, let progress) = updater.state {
            HStack(spacing: 8) {
                ProgressView(value: progress).progressViewStyle(.circular).controlSize(.small)
                Text("Updating to \(version)").font(.system(size: 13, weight: .medium))
            }
            .padding(.horizontal, 14).padding(.vertical, 11)
            .background(Capsule().fill(Theme.surface))
            .overlay(Capsule().strokeBorder(Theme.stroke))
        }
    }
}

/// Reports whether the hosting window can be seen (not minimized, hidden or fully covered).
struct WindowVisibilityReader: NSViewRepresentable {
    @Binding var visible: Bool

    final class Probe: NSView {
        var onChange: ((Bool) -> Void)?
        private var observers: [NSObjectProtocol] = []

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            guard let window else { return }
            for name in [NSWindow.didChangeOcclusionStateNotification, NSWindow.didMiniaturizeNotification,
                         NSWindow.didDeminiaturizeNotification] {
                observers.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.report() }
                })
            }
            report()
        }

        private func report() {
            guard let window else { return }
            onChange?(window.occlusionState.contains(.visible) && !window.isMiniaturized)
        }
    }

    func makeNSView(context: Context) -> Probe {
        let probe = Probe()
        updateNSView(probe, context: context)
        return probe
    }

    func updateNSView(_ nsView: Probe, context: Context) {
        nsView.onChange = { v in if visible != v { DispatchQueue.main.async { visible = v } } }
    }
}

