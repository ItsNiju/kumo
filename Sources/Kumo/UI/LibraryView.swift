import SwiftUI

struct LibraryView: View {
    let importAction: () -> Void
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var engine: WallpaperEngine
    @ObservedObject private var favorites = Favorites.shared
    @State private var filter: Filter = .all

    enum Filter: String, CaseIterable, Identifiable {
        case all = "All", anime = "Anime", aesthetic = "Aesthetic", games = "Games"
        case downloaded = "Downloaded & Imported", favorites = "Favorites"
        var id: String { rawValue }
    }

    private let columns = [GridItem(.adaptive(minimum: 300, maximum: 460), spacing: 24)]

    private var items: [ShowcaseItem] {
        switch filter {
        case .all: return library.all.map(ShowcaseItem.local)
        case .anime: return library.wallpapers(in: .anime).map(ShowcaseItem.local)
        case .aesthetic: return library.wallpapers(in: .aesthetic).map(ShowcaseItem.local)
        case .games: return library.wallpapers(in: .games).map(ShowcaseItem.local)
        case .downloaded: return library.custom.reversed().map(ShowcaseItem.local)
        case .favorites:
            let local = library.all.map(ShowcaseItem.local).filter(favorites.contains)
            let online = favorites.online.map(ShowcaseItem.online)
                .filter { $0.localWallpaper(in: library) == nil }
            return local + online
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Library").font(.system(size: 40, weight: .bold))
                        Text("\(library.all.count) wallpapers · \(library.custom.count) downloaded or imported")
                            .font(.system(size: 16)).foregroundStyle(Theme.secondary)
                    }
                    Spacer()
                    Chip(title: "＋ Import Files", selected: true, action: importAction)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Filter.allCases) { f in
                            Chip(title: f.rawValue, selected: filter == f) { filter = f }
                        }
                    }
                    .padding(.vertical, 2)
                }

                if items.isEmpty {
                    emptyState
                } else {
                    LazyVGrid(columns: columns, spacing: 30) {
                        ForEach(items) { item in
                            ShowcaseCard(item: item, showsTitle: true)
                        }
                    }
                }
            }
            .padding(.horizontal, Theme.gutter)
            .padding(.top, 120)
            .padding(.bottom, 50)
        }
        .scrollIndicators(.hidden)
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: filter == .favorites ? "heart" : "photo.stack")
                .font(.system(size: 44)).foregroundStyle(Theme.secondary)
            Text(filter == .favorites ? "No favorites yet" : "Nothing here yet").font(.title2.bold())
            Text(filter == .favorites
                 ? "Tap the heart on any wallpaper to keep it here."
                 : "Download from Explore, or drag in MP4/MOV videos, GIFs and images.")
                .foregroundStyle(Theme.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 80)
    }
}
