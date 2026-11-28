import AppKit
import EventKit
import SwiftUI

extension Settings {
    static let weatherCity = "weatherCity"
    static let weatherFahrenheit = "weatherFahrenheit"
    static let weatherPlace = "weatherPlaceCache" // "query|lat|lon|name"
    static let countdownTitle = "countdownTitle"
    static let countdownDate = "countdownDate"
    static let worldClocks = ["worldClock1", "worldClock2", "worldClock3"]
    static let noteText = "noteText"
}

// MARK: - Calendar events

@MainActor
final class EventsStore: ObservableObject {
    static let shared = EventsStore()

    let store = EKEventStore()
    @Published private(set) var status = EKEventStore.authorizationStatus(for: .event)
    /// Events still to come (or happening now) today and tomorrow.
    @Published private(set) var upcoming: [EKEvent] = []
    /// Days of the current month that have at least one event.
    @Published private(set) var busyDays: Set<Int> = []

    private var timer: Timer?
    private var observer: NSObjectProtocol?

    var authorized: Bool { status == .fullAccess }

    func setActive(_ active: Bool) {
        if active, timer == nil {
            observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store,
                                                              queue: .main) { _ in
                Task { @MainActor in EventsStore.shared.reload() }
            }
            let t = Timer(timeInterval: 60, repeats: true) { _ in
                Task { @MainActor in EventsStore.shared.reload() }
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
            _ = try? await store.requestFullAccessToEvents()
            status = EKEventStore.authorizationStatus(for: .event)
            reload()
        }
    }

    func openPrivacySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!)
    }

    func reload() {
        status = EKEventStore.authorizationStatus(for: .event)
        guard authorized else { upcoming = []; busyDays = []; return }
        let cal = Calendar.current
        let now = Date()
        let today = cal.startOfDay(for: now)
        guard let dayAfterTomorrow = cal.date(byAdding: .day, value: 2, to: today),
              let month = cal.dateInterval(of: .month, for: now) else { return }

        let soon = store.events(matching: store.predicateForEvents(withStart: today, end: dayAfterTomorrow, calendars: nil))
        upcoming = soon
            .filter { $0.endDate > now }
            .sorted {
                (cal.startOfDay(for: max($0.startDate, today)), $0.isAllDay ? 0 : 1, $0.startDate)
                    < (cal.startOfDay(for: max($1.startDate, today)), $1.isAllDay ? 0 : 1, $1.startDate)
            }

        var days = Set<Int>()
        for event in store.events(matching: store.predicateForEvents(withStart: month.start, end: month.end, calendars: nil)) {
            var day = cal.startOfDay(for: max(event.startDate, month.start))
            let last = min(event.endDate.addingTimeInterval(-1), month.end.addingTimeInterval(-1))
            while day <= last {
                days.insert(cal.component(.day, from: day))
                guard let next = cal.date(byAdding: .day, value: 1, to: day) else { break }
                day = next
            }
        }
        busyDays = days
    }
}

// MARK: - Weather (Open-Meteo, no key needed)

@MainActor
final class WeatherStore: ObservableObject {
    static let shared = WeatherStore()

    struct Now: Equatable {
        var place: String
        var temp: Double
        var high: Double
        var low: Double
        var code: Int
        var isDay: Bool
    }

    @Published private(set) var now: Now?
    @Published private(set) var message: String?
    private var timer: Timer?

    func setRunning(_ run: Bool) {
        if run, timer == nil {
            let t = Timer(timeInterval: 30 * 60, repeats: true) { _ in
                Task { @MainActor in await WeatherStore.shared.refresh() }
            }
            RunLoop.main.add(t, forMode: .common)
            timer = t
            Task { await refresh() }
        } else if !run {
            timer?.invalidate()
            timer = nil
        }
    }

    func refresh() async {
        let d = UserDefaults.standard
        let city = (d.string(forKey: Settings.weatherCity) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !city.isEmpty else {
            now = nil
            message = "Add your city in Settings, Widgets"
            return
        }
        do {
            let (lat, lon, name) = try await place(for: city)
            var c = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
            c.queryItems = [
                .init(name: "latitude", value: String(lat)),
                .init(name: "longitude", value: String(lon)),
                .init(name: "current", value: "temperature_2m,weather_code,is_day"),
                .init(name: "daily", value: "temperature_2m_max,temperature_2m_min"),
                .init(name: "forecast_days", value: "1"),
                .init(name: "timezone", value: "auto"),
                .init(name: "temperature_unit", value: d.bool(forKey: Settings.weatherFahrenheit) ? "fahrenheit" : "celsius"),
            ]
            let json = try await Self.json(c.url!)
            guard let current = json["current"] as? [String: Any],
                  let daily = json["daily"] as? [String: Any],
                  let temp = current["temperature_2m"] as? Double else { throw URLError(.cannotParseResponse) }
            now = Now(place: name, temp: temp,
                      high: (daily["temperature_2m_max"] as? [Double])?.first ?? temp,
                      low: (daily["temperature_2m_min"] as? [Double])?.first ?? temp,
                      code: current["weather_code"] as? Int ?? 0,
                      isDay: (current["is_day"] as? Int ?? 1) == 1)
            message = nil
        } catch WeatherError.notFound {
            now = nil
            message = "Couldn't find \"\(city)\""
        } catch {
            if now == nil { message = "Weather is unavailable right now" }
        }
    }

    private enum WeatherError: Error { case notFound }

    private func place(for city: String) async throws -> (Double, Double, String) {
        let d = UserDefaults.standard
        if let cached = d.string(forKey: Settings.weatherPlace)?.components(separatedBy: "|"), cached.count == 4,
           cached[0] == city, let lat = Double(cached[1]), let lon = Double(cached[2]) {
            return (lat, lon, cached[3])
        }
        var c = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        c.queryItems = [.init(name: "name", value: city), .init(name: "count", value: "1")]
        let json = try await Self.json(c.url!)
        guard let first = (json["results"] as? [[String: Any]])?.first,
              let lat = first["latitude"] as? Double, let lon = first["longitude"] as? Double else {
            throw WeatherError.notFound
        }
        let name = first["name"] as? String ?? city
        d.set("\(city)|\(lat)|\(lon)|\(name)", forKey: Settings.weatherPlace)
        return (lat, lon, name)
    }

    private static func json(_ url: URL) async throws -> [String: Any] {
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("Kumo/1.0 (Macintosh; macOS)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw URLError(.badServerResponse)
        }
        return obj
    }

    static func describe(_ code: Int, isDay: Bool) -> (symbol: String, text: String) {
        switch code {
        case 0: (isDay ? "sun.max.fill" : "moon.stars.fill", "Clear")
        case 1, 2: (isDay ? "cloud.sun.fill" : "cloud.moon.fill", "Partly cloudy")
        case 3: ("cloud.fill", "Cloudy")
        case 45, 48: ("cloud.fog.fill", "Fog")
        case 51...57: ("cloud.drizzle.fill", "Drizzle")
        case 61...67: ("cloud.rain.fill", "Rain")
        case 71...77, 85, 86: ("cloud.snow.fill", "Snow")
        case 80...82: ("cloud.heavyrain.fill", "Showers")
        case 95...99: ("cloud.bolt.rain.fill", "Thunderstorm")
        default: ("cloud.fill", "Cloudy")
        }
    }
}

// MARK: - Music (Apple Music and Spotify)

@MainActor
final class MusicStore: ObservableObject {
    static let shared = MusicStore()

    struct Track: Equatable {
        var title: String
        var artist: String
        var playing: Bool
        var app: String // "Music" or "Spotify"
    }

    @Published private(set) var track: Track?
    private var started = false

    /// Both players broadcast track changes, so no permission is needed to show them.
    func start() {
        guard !started else { return }
        started = true
        let center = DistributedNotificationCenter.default()
        for (name, app) in [("com.apple.Music.playerInfo", "Music"), ("com.spotify.client.PlaybackStateChanged", "Spotify")] {
            center.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { note in
                let info = note.userInfo ?? [:]
                let state = info["Player State"] as? String ?? ""
                let title = info["Name"] as? String
                let artist = info["Artist"] as? String ?? ""
                Task { @MainActor in
                    let store = MusicStore.shared
                    if state == "Stopped" || title == nil {
                        if store.track?.app == app { store.track = nil }
                    } else {
                        store.track = Track(title: title ?? "", artist: artist, playing: state == "Playing", app: app)
                    }
                }
            }
        }
    }

    /// Controls go through AppleScript; macOS asks once for permission to control the player.
    func send(_ command: String) {
        let app = track?.app ?? "Music"
        let source = "tell application \"\(app)\" to \(command)"
        DispatchQueue.global(qos: .userInitiated).async {
            var error: NSDictionary?
            NSAppleScript(source: source)?.executeAndReturnError(&error)
        }
    }

    func appIcon(_ app: String) -> NSImage? {
        let id = app == "Spotify" ? "com.spotify.client" : "com.apple.Music"
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
    }

    func openPlayer() {
        let id = track?.app == "Spotify" ? "com.spotify.client" : "com.apple.Music"
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        }
    }
}

// MARK: - World clock cities

enum WorldCities {
    static let all: [(name: String, zone: String)] = [
        ("Los Angeles", "America/Los_Angeles"), ("Denver", "America/Denver"), ("Chicago", "America/Chicago"),
        ("New York", "America/New_York"), ("Toronto", "America/Toronto"), ("Mexico City", "America/Mexico_City"),
        ("São Paulo", "America/Sao_Paulo"), ("London", "Europe/London"), ("Paris", "Europe/Paris"),
        ("Berlin", "Europe/Berlin"), ("Moscow", "Europe/Moscow"), ("Istanbul", "Europe/Istanbul"),
        ("Dubai", "Asia/Dubai"), ("Karachi", "Asia/Karachi"), ("Mumbai", "Asia/Kolkata"),
        ("Dhaka", "Asia/Dhaka"), ("Bangkok", "Asia/Bangkok"), ("Singapore", "Asia/Singapore"),
        ("Hong Kong", "Asia/Hong_Kong"), ("Shanghai", "Asia/Shanghai"), ("Seoul", "Asia/Seoul"),
        ("Tokyo", "Asia/Tokyo"), ("Sydney", "Australia/Sydney"), ("Auckland", "Pacific/Auckland"),
        ("Honolulu", "Pacific/Honolulu"), ("Cairo", "Africa/Cairo"), ("Lagos", "Africa/Lagos"),
        ("Johannesburg", "Africa/Johannesburg"),
    ]
    static func name(for zone: String) -> String {
        all.first { $0.zone == zone }?.name ?? zone.components(separatedBy: "/").last?.replacingOccurrences(of: "_", with: " ") ?? zone
    }
}
