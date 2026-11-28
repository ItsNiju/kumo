import AppKit
import EventKit
import ImageIO
import SwiftUI

extension Settings {
    static let widgetFocus = "widgetFocus"
    static let photoFolder = "photoFolder"
    static let photoInterval = "photoIntervalMinutes"
}

/// What widgets do while an app other than Finder is in front.
enum WidgetFocus: String, CaseIterable, Identifiable {
    case keep, dim, hide
    var id: String { rawValue }
    var title: String {
        switch self {
        case .keep: "Stay as they are"
        case .dim: "Fade back"
        case .hide: "Hide"
        }
    }
}

// MARK: - Reminders

@MainActor
final class RemindersStore: ObservableObject {
    static let shared = RemindersStore()

    @Published private(set) var status = EKEventStore.authorizationStatus(for: .reminder)
    @Published private(set) var items: [EKReminder] = []
    @Published private(set) var total = 0
    private var store: EKEventStore { EventsStore.shared.store }
    private var timer: Timer?
    private var observer: NSObjectProtocol?

    var authorized: Bool { status == .fullAccess }

    func setActive(_ active: Bool) {
        if active, timer == nil {
            observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store,
                                                              queue: .main) { _ in
                Task { @MainActor in RemindersStore.shared.reload() }
            }
            let t = Timer(timeInterval: 120, repeats: true) { _ in
                Task { @MainActor in RemindersStore.shared.reload() }
            }
            RunLoop.main.add(t, forMode: .common)
            timer = t
            reload()
        } else if !active {
            timer?.invalidate()
            timer = nil
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
        }
    }

    func requestAccess() {
        NSApp.activate()
        Task {
            _ = try? await store.requestFullAccessToReminders()
            status = EKEventStore.authorizationStatus(for: .reminder)
            reload()
        }
    }

    func openPrivacySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders")!)
    }

    func reload() {
        status = EKEventStore.authorizationStatus(for: .reminder)
        guard authorized else { items = []; total = 0; return }
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        store.fetchReminders(matching: predicate) { found in
            // Dated reminders first (overdue at the top), then the rest by title.
            let sorted = (found ?? []).sorted { a, b in
                let da = a.dueDateComponents?.date, db = b.dueDateComponents?.date
                switch (da, db) {
                case let (x?, y?): return x < y
                case (_?, nil): return true
                case (nil, _?): return false
                default: return (a.title ?? "") < (b.title ?? "")
                }
            }
            nonisolated(unsafe) let result = sorted
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    RemindersStore.shared.total = result.count
                    RemindersStore.shared.items = Array(result.prefix(5))
                }
            }
        }
    }

    func complete(_ reminder: EKReminder) {
        reminder.isCompleted = true
        try? store.save(reminder, commit: true)
        withAnimation(.easeOut(duration: 0.25)) { items.removeAll { $0 === reminder } }
        total = max(0, total - 1)
    }
}

struct RemindersWidget: View {
    let s: CGFloat
    @ObservedObject private var reminders = RemindersStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 9 * s) {
            HStack {
                Text("REMINDERS").font(.system(size: 12 * s, weight: .heavy)).foregroundStyle(Color(hex: 0xff9f0a))
                Spacer()
                if reminders.authorized {
                    Text("\(reminders.total)").font(.system(size: 18 * s, weight: .bold, design: .rounded))
                }
            }
            if !reminders.authorized {
                Spacer(minLength: 0)
                Text("See your to-dos here and tick them off.")
                    .font(.system(size: 13 * s, weight: .medium)).opacity(0.75)
                Button {
                    reminders.status == .notDetermined ? reminders.requestAccess() : reminders.openPrivacySettings()
                } label: {
                    Text(reminders.status == .notDetermined ? "Allow Reminders Access" : "Open Privacy Settings")
                        .font(.system(size: 12 * s, weight: .semibold))
                        .padding(.horizontal, 12 * s).padding(.vertical, 7 * s)
                        .background(Capsule().fill(Color.white.opacity(0.18)))
                }
                .buttonStyle(.plain)
                Spacer(minLength: 0)
            } else if reminders.items.isEmpty {
                Spacer(minLength: 0)
                Label("All done", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 15 * s, weight: .semibold))
                    .foregroundStyle(.green)
                Spacer(minLength: 0)
            } else {
                ForEach(reminders.items, id: \.calendarItemIdentifier) { item in
                    row(item)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func row(_ item: EKReminder) -> some View {
        let due = item.dueDateComponents?.date
        let overdue = due.map { $0 < Calendar.current.startOfDay(for: .now) } ?? false
        return HStack(spacing: 10 * s) {
            Button { reminders.complete(item) } label: {
                Image(systemName: "circle")
                    .font(.system(size: 17 * s, weight: .medium))
                    .foregroundStyle(Color(nsColor: item.calendar?.color ?? .systemOrange))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Mark as done")
            VStack(alignment: .leading, spacing: 0) {
                Text(item.title ?? "Untitled").font(.system(size: 13.5 * s, weight: .semibold)).lineLimit(1)
                if let due {
                    Text(dueText(due, timed: item.dueDateComponents?.hour != nil))
                        .font(.system(size: 11 * s, weight: .medium))
                        .foregroundStyle(overdue ? Color.red : Color.white.opacity(0.6))
                }
            }
        }
    }

    private func dueText(_ date: Date, timed: Bool) -> String {
        let cal = Calendar.current
        let time = timed ? ", " + date.formatted(date: .omitted, time: .shortened) : ""
        if cal.isDateInToday(date) { return "Today" + time }
        if cal.isDateInTomorrow(date) { return "Tomorrow" + time }
        if cal.isDateInYesterday(date) { return "Yesterday" + time }
        return date.formatted(.dateTime.day().month(.abbreviated)) + time
    }
}

// MARK: - Photo frame

@MainActor
final class PhotoStore: ObservableObject {
    static let shared = PhotoStore()

    @Published private(set) var image: NSImage?
    @Published private(set) var hasFolder = false
    private var files: [URL] = []
    private var index = 0
    private var timer: Timer?

    func setRunning(_ run: Bool) {
        timer?.invalidate()
        timer = nil
        guard run else { return }
        loadFolder()
        let minutes = max(1, UserDefaults.standard.integer(forKey: Settings.photoInterval))
        let t = Timer(timeInterval: Double(minutes) * 60, repeats: true) { _ in
            Task { @MainActor in PhotoStore.shared.next() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Use Folder"
        panel.message = "Pick a folder of photos for the Photo widget."
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        UserDefaults.standard.set(url.path, forKey: Settings.photoFolder)
        setRunning(true)
    }

    private func loadFolder() {
        guard let path = UserDefaults.standard.string(forKey: Settings.photoFolder) else {
            hasFolder = false; image = nil; return
        }
        hasFolder = true
        let exts: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "webp", "gif", "tiff", "bmp"]
        let found = (FileManager.default.enumerator(at: URL(fileURLWithPath: path), includingPropertiesForKeys: nil,
                                                    options: [.skipsHiddenFiles, .skipsPackageDescendants])?
            .compactMap { $0 as? URL } ?? [])
            .filter { exts.contains($0.pathExtension.lowercased()) }
        files = found.shuffled()
        index = 0
        show()
    }

    func next() {
        guard !files.isEmpty else { return }
        index = (index + 1) % files.count
        show()
    }

    private func show() {
        guard !files.isEmpty else { image = nil; return }
        let url = files[index]
        Task.detached(priority: .utility) {
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                      kCGImageSourceCreateThumbnailFromImageAlways: true,
                      kCGImageSourceCreateThumbnailWithTransform: true,
                      kCGImageSourceThumbnailMaxPixelSize: 900,
                  ] as CFDictionary) else { return }
            let img = NSImage(cgImage: cg, size: .zero)
            await MainActor.run {
                withAnimation(.easeInOut(duration: 0.8)) { PhotoStore.shared.image = img }
            }
        }
    }
}

struct PhotoWidget: View {
    let s: CGFloat
    @ObservedObject private var photos = PhotoStore.shared
    @State private var hover = false

    var body: some View {
        ZStack {
            if let image = photos.image {
                Color.clear.overlay(Image(nsImage: image).resizable().scaledToFill())
                    .clipped()
                    .id(ObjectIdentifier(image))
                    .transition(.opacity)
                    .overlay(alignment: .bottomTrailing) {
                        if hover {
                            Button { photos.next() } label: {
                                Image(systemName: "forward.fill")
                                    .font(.system(size: 12 * s, weight: .bold))
                                    .frame(width: 30 * s, height: 30 * s)
                                    .background(Circle().fill(.black.opacity(0.45)))
                            }
                            .buttonStyle(.plain)
                            .padding(10 * s)
                            .help("Next photo")
                        }
                    }
            } else {
                VStack(spacing: 10 * s) {
                    Image(systemName: "photo.on.rectangle.angled").font(.system(size: 30 * s)).opacity(0.7)
                    Text(photos.hasFolder ? "No photos in that folder" : "Pick a folder of photos")
                        .font(.system(size: 13 * s, weight: .medium)).opacity(0.75)
                    Button { photos.chooseFolder() } label: {
                        Text("Choose Folder…")
                            .font(.system(size: 12 * s, weight: .semibold))
                            .padding(.horizontal, 12 * s).padding(.vertical, 7 * s)
                            .background(Capsule().fill(Color.white.opacity(0.18)))
                    }
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 26 * s, style: .continuous))
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
    }
}
