import AppKit
import UniformTypeIdentifiers

enum Category: String, Codable, CaseIterable, Identifiable {
    case anime, aesthetic, games, custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .anime: "Anime"
        case .aesthetic: "Aesthetic"
        case .games: "Games"
        case .custom: "My Wallpapers"
        }
    }

    var icon: String {
        switch self {
        case .anime: "sparkles"
        case .aesthetic: "paintpalette"
        case .games: "gamecontroller"
        case .custom: "photo.on.rectangle.angled"
        }
    }
}

enum WallpaperSource: Codable, Hashable {
    /// File names relative to the library's media folder.
    case video(String)
    case gif(String)
    case image(String)
}

struct Wallpaper: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var category: Category
    var source: WallpaperSource
    /// Web page the file was downloaded from (e.g. motionbgs.com), if any.
    var sourceURL: String? = nil

    var isCustom: Bool { true }

    var kindLabel: String {
        switch source {
        case .video: "Video"
        case .gif: "GIF"
        case .image: "Still"
        }
    }

    var fileURL: URL? {
        switch source {
        case .video(let f), .gif(let f), .image(let f): Library.mediaDir.appendingPathComponent(f)
        }
    }
}

@MainActor
final class Library: ObservableObject {
    static let shared = Library()

    nonisolated static let baseDir: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Kumo", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    nonisolated static let mediaDir: URL = {
        let dir = baseDir.appendingPathComponent("Media", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    private static var indexURL: URL { baseDir.appendingPathComponent("library.json") }

    @Published private(set) var custom: [Wallpaper] = []

    var all: [Wallpaper] { custom }

    private init() { load() }

    func wallpapers(in category: Category?) -> [Wallpaper] {
        guard let category else { return all }
        if category == .custom { return custom }
        return all.filter { $0.category == category }
    }

    static let importableTypes: [UTType] = [.movie, .video, .mpeg4Movie, .quickTimeMovie, .gif, .image]

    @discardableResult
    func importFiles(_ urls: [URL]) -> [Wallpaper] {
        var added: [Wallpaper] = []
        for url in urls {
            let ext = url.pathExtension.lowercased()
            guard let type = UTType(filenameExtension: ext) else { continue }
            let id = UUID().uuidString
            let file = "\(id).\(ext)"
            let source: WallpaperSource
            if type.conforms(to: .gif) {
                source = .gif(file)
            } else if type.conforms(to: .movie) || type.conforms(to: .video) || type.conforms(to: .audiovisualContent) {
                source = .video(file)
            } else if type.conforms(to: .image) {
                source = .image(file)
            } else {
                continue
            }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                try FileManager.default.copyItem(at: url, to: Self.mediaDir.appendingPathComponent(file))
            } catch {
                NSLog("Kumo: import failed for \(url.path): \(error)")
                continue
            }
            let wp = Wallpaper(id: "custom.\(id)", name: url.deletingPathExtension().lastPathComponent,
                               category: .custom, source: source)
            custom.append(wp)
            added.append(wp)
        }
        save()
        return added
    }

    /// Moves an already-downloaded file into the library.
    func addDownloaded(_ tempFile: URL, name: String, category: Category, sourceURL: String) throws -> Wallpaper {
        let ext = tempFile.pathExtension.isEmpty ? "mp4" : tempFile.pathExtension.lowercased()
        let id = UUID().uuidString
        let file = "\(id).\(ext)"
        try FileManager.default.moveItem(at: tempFile, to: Self.mediaDir.appendingPathComponent(file))
        let source: WallpaperSource = ext == "gif" ? .gif(file) : .video(file)
        let wp = Wallpaper(id: "custom.\(id)", name: name, category: category, source: source, sourceURL: sourceURL)
        custom.append(wp)
        save()
        return wp
    }

    func wallpaper(fromSource url: String) -> Wallpaper? {
        custom.first { $0.sourceURL == url }
    }

    func remove(_ wp: Wallpaper) {
        guard wp.isCustom else { return }
        if let url = wp.fileURL { try? FileManager.default.removeItem(at: url) }
        custom.removeAll { $0.id == wp.id }
        save()
        VideoOptimizer.prune()
    }

    /// Deletes every downloaded and imported wallpaper.
    func removeAll() {
        for wp in custom { if let url = wp.fileURL { try? FileManager.default.removeItem(at: url) } }
        custom.removeAll()
        save()
        VideoOptimizer.clearAll()
    }

    /// Bytes used by downloaded and imported files.
    static var mediaSize: Int64 { folderSize(mediaDir) }

    nonisolated static func folderSize(_ url: URL) -> Int64 {
        guard let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in e {
            total += Int64((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        return total
    }

    func setCategory(_ category: Category, for wp: Wallpaper) {
        guard let i = custom.firstIndex(where: { $0.id == wp.id }) else { return }
        custom[i].category = category
        save()
    }

    func rename(_ wp: Wallpaper, to name: String) {
        guard let i = custom.firstIndex(where: { $0.id == wp.id }), !name.isEmpty else { return }
        custom[i].name = name
        save()
    }

    private func load() {
        guard let data = try? Data(contentsOf: Self.indexURL),
              let items = try? JSONDecoder().decode([Wallpaper].self, from: data) else { return }
        custom = items.filter { wp in wp.fileURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(custom) else { return }
        try? data.write(to: Self.indexURL, options: .atomic)
    }
}
