import AppKit
import SwiftUI

enum MainTab: String, CaseIterable, Identifiable {
    case home = "Home", explore = "Explore", library = "Library"
    var id: String { rawValue }
}

struct RootView: View {
    @EnvironmentObject private var engine: WallpaperEngine
    @EnvironmentObject private var library: Library
    @ObservedObject private var store = MotionBGsStore.shared
    @State private var tab: MainTab = .home
    @State private var showSettings = false
    @State private var searchToken = 0
    @State private var dropTargeted = false

    var body: some View {
        ZStack(alignment: .top) {
            Theme.bg.ignoresSafeArea()

            Group {
                switch tab {
                case .home:
                    HomeView(seeAll: { topic in
                        store.select(topic)
                        tab = .explore
                    })
                case .explore:
                    ExploreView(focusToken: searchToken)
                case .library:
                    LibraryView(importAction: importFiles)
                }
            }
            .ignoresSafeArea(edges: .top)
            .transition(.opacity)

            TopBar(tab: $tab,
                   onSearch: { tab = .explore; searchToken += 1 },
                   onAdd: importFiles,
                   onSettings: { showSettings = true })
        }
        .animation(.easeInOut(duration: 0.25), value: tab)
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
            if let first = added.first { engine.apply(first); tab = .library }
            return !added.isEmpty
        } isTargeted: { dropTargeted = $0 }
        .sheet(isPresented: $showSettings) {
            VStack(spacing: 0) {
                HStack {
                    Text("Settings").font(.title2.bold())
                    Spacer()
                    Button("Done") { showSettings = false }.keyboardShortcut(.defaultAction)
                }
                .padding([.horizontal, .top], 20)
                SettingsView()
            }
            .frame(width: 580, height: 680)
            .environmentObject(engine)
        }
        .alert("Download failed", isPresented: Binding(
            get: { store.downloadError != nil }, set: { if !$0 { store.downloadError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: { Text(store.downloadError ?? "") }
        .onAppear { NSApp.activate() }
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
        if let first = added.first { engine.apply(first); tab = .library }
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
                .animation(.spring(duration: 0.35), value: tab)

                GlassCircleButton(icon: "magnifyingglass", help: "Search motionbgs.com", action: onSearch)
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

    var body: some View {
        if let release = updater.readyRelease {
            Button { updater.installAndRelaunch() } label: {
                Label("Restart to update · \(release.version)", systemImage: "arrow.down.circle.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 16).padding(.vertical, 11)
                    .background(Capsule().fill(Color.white))
            }
            .buttonStyle(.plain)
            .help(release.notes.isEmpty ? "A new version of Kumo is ready" : release.notes)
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
