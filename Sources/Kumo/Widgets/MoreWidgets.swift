import AppKit
import EventKit
import SwiftUI

private let calendarRed = Color(hex: 0xff5f57)

// MARK: - Up Next (today's events)

struct UpNextWidget: View {
    let s: CGFloat
    @ObservedObject private var events = EventsStore.shared
    @Environment(\.widgetAccent) private var accent

    var body: some View {
        TimelineView(.everyMinute) { context in
            VStack(alignment: .leading, spacing: 10 * s) {
                HStack(alignment: .firstTextBaseline) {
                    Text("UP NEXT").font(.system(size: 12 * s, weight: .heavy)).foregroundStyle(accent ?? calendarRed)
                        .widgetTap("Open Calendar") { WidgetActions.open(app: "com.apple.iCal") }
                    Spacer()
                    Text(context.date.formatted(.dateTime.weekday(.abbreviated).day()))
                        .font(.system(size: 12 * s, weight: .semibold)).opacity(0.6)
                }
                content(now: context.date)
            }
        }
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        if !events.authorized {
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 10 * s) {
                Text("See today's events and meetings here.")
                    .font(.system(size: 13 * s, weight: .medium)).opacity(0.75)
                Button {
                    events.status == .notDetermined ? events.requestAccess() : events.openPrivacySettings()
                } label: {
                    Text(events.status == .notDetermined ? "Allow Calendar Access" : "Open Privacy Settings")
                        .font(.system(size: 12 * s, weight: .semibold))
                        .padding(.horizontal, 12 * s).padding(.vertical, 7 * s)
                        .background(Capsule().fill(Color.white.opacity(0.18)))
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        } else if events.upcoming.isEmpty {
            Spacer(minLength: 0)
            HStack(spacing: 10 * s) {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 22 * s)).foregroundStyle(.green)
                VStack(alignment: .leading, spacing: 2 * s) {
                    Text("All clear").font(.system(size: 15 * s, weight: .semibold))
                    Text("Nothing else today or tomorrow").font(.system(size: 12 * s)).opacity(0.6)
                }
            }
            Spacer(minLength: 0)
        } else {
            let shown = Array(events.upcoming.prefix(4))
            VStack(alignment: .leading, spacing: 9 * s) {
                ForEach(Array(shown.enumerated()), id: \.offset) { _, event in
                    row(event, now: now)
                }
                if events.upcoming.count > shown.count {
                    Text("+\(events.upcoming.count - shown.count) more")
                        .font(.system(size: 11 * s, weight: .semibold)).opacity(0.5)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func row(_ event: EKEvent, now: Date) -> some View {
        HStack(spacing: 10 * s) {
            RoundedRectangle(cornerRadius: 2 * s)
                .fill(Color(nsColor: event.calendar?.color ?? .systemBlue))
                .frame(width: 4 * s, height: 32 * s)
            VStack(alignment: .leading, spacing: 1 * s) {
                Text(event.title ?? "Untitled")
                    .font(.system(size: 14 * s, weight: .semibold))
                    .lineLimit(1)
                Text(when(event, now: now))
                    .font(.system(size: 11.5 * s, weight: .medium))
                    .opacity(0.62)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if let link = WidgetActions.meetingLink(event) {
                joinButton(link, soon: event.startDate.timeIntervalSince(now) < 15 * 60)
            }
        }
        .widgetTap("Show in Calendar", highlight: true) { WidgetActions.show(event) }
    }

    /// Joins the video call. It's a full button once the event is about to start.
    private func joinButton(_ link: URL, soon: Bool) -> some View {
        Button { NSWorkspace.shared.open(link) } label: {
            Group {
                if soon {
                    Label("Join", systemImage: "video.fill")
                        .font(.system(size: 11.5 * s, weight: .bold))
                        .padding(.horizontal, 10 * s).padding(.vertical, 6 * s)
                        .background(Capsule().fill(accent ?? Color(hex: 0x30d158)))
                        .foregroundStyle((accent ?? Color(hex: 0x30d158)).isLight ? Color.black : Color.white)
                } else {
                    Image(systemName: "video.fill")
                        .font(.system(size: 11 * s, weight: .semibold))
                        .frame(width: 26 * s, height: 26 * s)
                        .background(Circle().fill(Color.white.opacity(0.14)))
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help("Join call")
    }

    private func when(_ event: EKEvent, now: Date) -> String {
        let cal = Calendar.current
        let tomorrow = !cal.isDateInToday(max(event.startDate, cal.startOfDay(for: now)))
        let prefix = tomorrow ? "Tomorrow, " : ""
        if event.isAllDay { return tomorrow ? "Tomorrow, all day" : "All day" }
        let start = event.startDate.formatted(date: .omitted, time: .shortened)
        let end = event.endDate.formatted(date: .omitted, time: .shortened)
        if event.startDate <= now { return "Now until \(end)" }
        let minutes = Int(event.startDate.timeIntervalSince(now) / 60)
        if minutes < 60 { return "In \(max(1, minutes)) min · \(start)" }
        return "\(prefix)\(start) to \(end)"
    }
}

// MARK: - Weather

struct WeatherWidget: View {
    let s: CGFloat
    @ObservedObject private var weather = WeatherStore.shared

    var body: some View {
        if let now = weather.now {
            let info = WeatherStore.describe(now.code, isDay: now.isDay)
            VStack(alignment: .leading, spacing: 2 * s) {
                HStack {
                    Text(now.place).font(.system(size: 14 * s, weight: .semibold)).lineLimit(1)
                    Image(systemName: "location.fill").font(.system(size: 9 * s)).opacity(0.6)
                    Spacer(minLength: 0)
                }
                HStack(alignment: .center) {
                    Text("\(Int(now.temp.rounded()))°")
                        .font(.system(size: 46 * s, weight: .medium, design: .rounded))
                        .monospacedDigit()
                    Spacer()
                    Image(systemName: info.symbol)
                        .symbolRenderingMode(.multicolor)
                        .font(.system(size: 34 * s))
                }
                Spacer(minLength: 0)
                Text(info.text).font(.system(size: 12 * s, weight: .semibold))
                Text("H:\(Int(now.high.rounded()))°  L:\(Int(now.low.rounded()))°")
                    .font(.system(size: 12 * s, weight: .medium)).opacity(0.65)
            }
        } else {
            VStack(alignment: .leading, spacing: 8 * s) {
                Image(systemName: "cloud.sun.fill").symbolRenderingMode(.multicolor).font(.system(size: 30 * s))
                Text(weather.message ?? "Loading weather…")
                    .font(.system(size: 13 * s, weight: .medium)).opacity(0.75)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Now Playing (any app)

struct MusicWidget: View {
    let s: CGFloat
    @ObservedObject private var np = NowPlaying.shared
    @ObservedObject private var widgets = WidgetManager.shared
    @AppStorage(Settings.musicLayout) private var layout = MusicLayout.compact.rawValue
    @AppStorage(Settings.musicProgress) private var showProgress = true
    @Environment(\.widgetAccent) private var chosen

    /// Progress color follows the album art (or wallpaper), like Apple Music's lock screen.
    private var accent: Color {
        if let chosen { return chosen }
        return Color(nsColor: (widgets.artworkColor ?? widgets.wallpaperColor ?? .white).blended(withFraction: 0.35, of: .white) ?? .white)
    }

    var body: some View {
        HStack(spacing: 14 * s) {
            if layout != MusicLayout.minimal.rawValue {
                artworkView
            }
            VStack(alignment: .leading, spacing: 7 * s) {
                VStack(alignment: .leading, spacing: 1 * s) {
                    Text(np.track?.title.isEmpty == false ? np.track!.title : (np.track == nil ? "Nothing playing" : (np.appName ?? "Playing")))
                        .font(.system(size: 15 * s, weight: .semibold)).lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 12 * s, weight: .medium)).opacity(0.6).lineLimit(1)
                }
                if showProgress { progress }
                HStack(spacing: 20 * s) {
                    control("backward.fill") { np.send(.previous) }
                    control(np.track?.playing == true ? "pause.fill" : "play.fill") { np.send(.togglePlayPause) }
                    control("forward.fill") { np.send(.next) }
                }
                .disabled(np.track == nil)
            }
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity)
    }

    private var artworkView: some View {
            ZStack(alignment: .bottomTrailing) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14 * s, style: .continuous).fill(Color.white.opacity(0.1))
                    if let art = np.artwork {
                        Image(nsImage: art).resizable().scaledToFill()
                    } else if let icon = np.appIcon {
                        Image(nsImage: icon).resizable().scaledToFit().padding(10 * s)
                    } else {
                        Image(systemName: "music.note").font(.system(size: 26 * s)).opacity(0.6)
                    }
                }
                .frame(width: 84 * s, height: 84 * s)
                .clipShape(RoundedRectangle(cornerRadius: 14 * s, style: .continuous))

                // Small badge of the app that's playing, over the artwork.
                if np.artwork != nil, let icon = np.appIcon {
                    Image(nsImage: icon).resizable().frame(width: 24 * s, height: 24 * s)
                        .shadow(radius: 2)
                        .offset(x: 5 * s, y: 5 * s)
                }
            }
            .onTapGesture { np.openPlayer() }
            .help(np.appName.map { "Open \($0)" } ?? "")
    }

    private var subtitle: String {
        guard let t = np.track else { return "Play something in any app" }
        let parts = [t.artist, t.album].filter { !$0.isEmpty }
        return parts.isEmpty ? (np.appName ?? "") : parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var progress: some View {
        if let t = np.track, let duration = t.duration, duration > 0, t.elapsed != nil {
            TimelineView(.periodic(from: .now, by: t.playing ? 1 : 60)) { context in
                let pos = t.position(at: context.date) ?? 0
                HStack(spacing: 6 * s) {
                    Text(clock(pos))
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.18))
                            Capsule().fill(accent)
                                .frame(width: geo.size.width * min(1, pos / duration))
                        }
                        .frame(height: 4 * s)
                        .frame(maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .onTapGesture { point in
                            np.seek(to: duration * min(1, max(0, point.x / geo.size.width)))
                        }
                        .help("Click to jump")
                    }
                    .frame(height: 12 * s)
                    Text(clock(duration))
                }
                .font(.system(size: 9.5 * s, weight: .semibold).monospacedDigit())
                .opacity(0.7)
            }
        }
    }

    private func clock(_ t: Double) -> String {
        let total = Int(t.rounded(.down))
        return total >= 3600
            ? String(format: "%d:%02d:%02d", total / 3600, total / 60 % 60, total % 60)
            : String(format: "%d:%02d", total / 60, total % 60)
    }

    private func control(_ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 16 * s, weight: .semibold))
                .frame(width: 26 * s, height: 26 * s)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - World clock

struct WorldClockWidget: View {
    let s: CGFloat
    @AppStorage(Settings.worldClocks[0]) private var z1 = "America/New_York"
    @AppStorage(Settings.worldClocks[1]) private var z2 = "Europe/London"
    @AppStorage(Settings.worldClocks[2]) private var z3 = "Asia/Tokyo"
    @AppStorage(Settings.clock24h) private var use24h = false

    var body: some View {
        TimelineView(.everyMinute) { context in
            VStack(spacing: 10 * s) {
                ForEach([z1, z2, z3], id: \.self) { zone in
                    row(zone, now: context.date)
                }
            }
            .frame(maxHeight: .infinity)
        }
    }

    private func row(_ zone: String, now: Date) -> some View {
        let tz = TimeZone(identifier: zone) ?? .current
        var cal = Calendar.current
        cal.timeZone = tz
        let hour = cal.component(.hour, from: now)
        let diffMinutes = (tz.secondsFromGMT(for: now) - TimeZone.current.secondsFromGMT(for: now)) / 60
        let sign = diffMinutes < 0 ? "-" : "+"
        let offset = abs(diffMinutes) % 60 == 0
            ? "\(sign)\(abs(diffMinutes) / 60)h"
            : "\(sign)\(abs(diffMinutes) / 60):\(String(format: "%02d", abs(diffMinutes) % 60))"
        let f = DateFormatter()
        f.timeZone = tz
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = use24h ? "HH:mm" : "h:mm a"
        let dayShift = cal.ordinality(of: .day, in: .era, for: now)! - Calendar.current.ordinality(of: .day, in: .era, for: now)!
        let dayText = dayShift == 0 ? "Today" : (dayShift > 0 ? "Tomorrow" : "Yesterday")
        return HStack(spacing: 10 * s) {
            Image(systemName: (6..<18).contains(hour) ? "sun.max.fill" : "moon.fill")
                .symbolRenderingMode(.multicolor)
                .font(.system(size: 14 * s))
                .frame(width: 20 * s)
            VStack(alignment: .leading, spacing: 0) {
                Text(WorldCities.name(for: zone)).font(.system(size: 14 * s, weight: .semibold)).lineLimit(1)
                Text("\(dayText), \(offset)")
                    .font(.system(size: 10.5 * s, weight: .medium)).opacity(0.55)
            }
            Spacer()
            Text(f.string(from: now))
                .font(.system(size: 20 * s, weight: .medium, design: .rounded))
                .monospacedDigit()
        }
    }
}

// MARK: - Countdown

struct CountdownWidget: View {
    let s: CGFloat
    @AppStorage(Settings.countdownTitle) private var title = "New Year"
    @AppStorage(Settings.countdownDate) private var target = 0.0
    @Environment(\.widgetAccent) private var accent

    var body: some View {
        TimelineView(.everyMinute) { context in
            let date = targetDate
            let comps = Calendar.current.dateComponents([.day, .hour, .minute], from: context.date, to: date)
            VStack(alignment: .leading, spacing: 4 * s) {
                Text(title.isEmpty ? "Countdown" : title)
                    .font(.system(size: 14 * s, weight: .semibold)).lineLimit(1)
                    .foregroundStyle(accent ?? .white)
                Spacer(minLength: 0)
                if date <= context.date {
                    Text("It's here!").font(.system(size: 34 * s, weight: .bold, design: .rounded))
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 4 * s) {
                        Text("\(comps.day ?? 0)")
                            .font(.system(size: 46 * s, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                        Text((comps.day ?? 0) == 1 ? "day" : "days")
                            .font(.system(size: 16 * s, weight: .semibold)).opacity(0.7)
                    }
                    Text("\(comps.hour ?? 0)h \(comps.minute ?? 0)m · \(date.formatted(.dateTime.day().month(.abbreviated).year()))")
                        .font(.system(size: 11.5 * s, weight: .medium)).opacity(0.6)
                }
            }
        }
    }

    /// Defaults to next New Year's Day until a date is set.
    private var targetDate: Date {
        if target > 0 { return Date(timeIntervalSinceReferenceDate: target) }
        let cal = Calendar.current
        let year = cal.component(.year, from: .now) + 1
        return cal.date(from: DateComponents(year: year, month: 1, day: 1)) ?? .now
    }
}

// MARK: - Sticky note

struct NoteWidget: View {
    let s: CGFloat
    @AppStorage(Settings.noteText) private var text = ""
    @Environment(\.widgetAccent) private var accent

    var body: some View {
        VStack(alignment: .leading, spacing: 6 * s) {
            Label("Note", systemImage: "note.text")
                .font(.system(size: 12 * s, weight: .heavy))
                .foregroundStyle(accent ?? Color(hex: 0xffd60a))
            ZStack(alignment: .topLeading) {
                if text.isEmpty {
                    Text("Click to write…").font(.system(size: 15 * s)).opacity(0.45).padding(.top, 1)
                }
                TextEditor(text: $text)
                    .font(.system(size: 15 * s, weight: .medium))
                    .scrollContentBackground(.hidden)
                    .scrollIndicators(.never)
                    .padding(.leading, -5)
            }
        }
    }
}

// MARK: - Network

struct NetworkWidget: View {
    let s: CGFloat
    @ObservedObject private var monitor = SystemMonitor.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8 * s) {
            row("arrow.down.circle.fill", Color(hex: 0x2ed47a), "Download", monitor.downRate)
            row("arrow.up.circle.fill", Color(hex: 0x2f7bff), "Upload", monitor.upRate)
        }
        .frame(maxHeight: .infinity)
    }

    private func row(_ icon: String, _ color: Color, _ title: String, _ rate: Double) -> some View {
        HStack(spacing: 10 * s) {
            Image(systemName: icon).font(.system(size: 22 * s)).foregroundStyle(color)
            Text(title).font(.system(size: 12 * s, weight: .semibold)).opacity(0.65)
            Spacer()
            Text(ByteCountFormatter.string(fromByteCount: Int64(rate), countStyle: .file) + "/s")
                .font(.system(size: 17 * s, weight: .semibold, design: .rounded))
                .monospacedDigit()
        }
    }
}

// MARK: - Storage

struct StorageWidget: View {
    let s: CGFloat
    @ObservedObject private var monitor = SystemMonitor.shared

    var body: some View {
        let total = max(1, monitor.diskTotal)
        let used = Double(total - monitor.diskFree) / Double(total)
        VStack(alignment: .leading, spacing: 8 * s) {
            HStack {
                Label("Macintosh HD", systemImage: "internaldrive.fill")
                    .font(.system(size: 12 * s, weight: .semibold)).opacity(0.75)
                Spacer()
                Text("\(Int((used * 100).rounded()))%")
                    .font(.system(size: 12 * s, weight: .semibold)).opacity(0.6)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.14))
                    Capsule().fill(used > 0.9 ? Color.red : Color(hex: 0x14b8a6))
                        .frame(width: geo.size.width * used)
                }
            }
            .frame(height: 8 * s)
            Text("\(fmt(monitor.diskFree)) free of \(fmt(monitor.diskTotal))")
                .font(.system(size: 15 * s, weight: .semibold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxHeight: .infinity)
    }

    /// Whole units ("63 GB"), which fit the widget better than "62.76 GB".
    private func fmt(_ bytes: Int64) -> String {
        let f = ByteCountFormatter()
        f.countStyle = .file
        f.allowedUnits = bytes >= 1_000_000_000_000 ? [.useTB] : [.useGB]
        let text = f.string(fromByteCount: bytes)
        guard let number = Double(text.split(separator: " ").first?.replacingOccurrences(of: ",", with: ".") ?? "") else { return text }
        return "\(Int(number.rounded())) \(text.split(separator: " ").last ?? "")"
    }
}
