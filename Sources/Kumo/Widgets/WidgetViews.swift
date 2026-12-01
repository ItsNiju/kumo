import AppKit
import Darwin
import IOKit.ps
import SwiftUI

struct WidgetContent: View {
    let kind: WidgetKind
    let scale: CGFloat
    let style: WidgetStyle
    @ObservedObject private var widgets = WidgetManager.shared
    @AppStorage(Settings.widgetAccent) private var globalAccent = WidgetAccent.standard.rawValue

    var body: some View {
        clickable(content)
            .environment(\.colorScheme, .dark)
            .environment(\.widgetAccent, accent)
    }

    private var content: some View {
        Group {
            switch kind {
            case .clock: ClockWidget(s: scale)
            case .calendar: CalendarWidget(s: scale)
            case .upNext: UpNextWidget(s: scale)
            case .reminders: RemindersWidget(s: scale)
            case .photo: PhotoWidget(s: scale)
            case .weather: WeatherWidget(s: scale)
            case .nowPlaying: NowPlayingWidget(s: scale)
            case .music: MusicWidget(s: scale)
            case .worldClock: WorldClockWidget(s: scale)
            case .countdown: CountdownWidget(s: scale)
            case .note: NoteWidget(s: scale)
            case .battery: BatteryWidget(s: scale)
            case .system: SystemWidget(s: scale)
            case .network: NetworkWidget(s: scale)
            case .storage: StorageWidget(s: scale)
            }
        }
        .padding(kind == .photo ? 0 : 18 * scale)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background { if kind == .music { MusicBackdrop(radius: 26 * scale) } }
        .foregroundStyle(.white)
        // Without a background the text needs a shadow to read on bright wallpapers.
        .shadow(color: .black.opacity(style == .minimal ? 0.55 : 0.18), radius: style == .minimal ? 6 : 2, y: 1)
    }

    /// Widgets whose whole surface opens something.
    @ViewBuilder
    private func clickable(_ view: some View) -> some View {
        switch kind {
        case .clock, .worldClock:
            view.widgetTap("Open Clock") {
                WidgetActions.open(app: "com.apple.clock",
                                   fallback: URL(string: "x-apple.systempreferences:com.apple.Date-Time-Settings.extension"))
            }
        case .weather:
            view.widgetTap("Open Weather") {
                WidgetActions.open(app: "com.apple.weather")
                Task { await WeatherStore.shared.refresh() }
            }
        case .battery:
            view.widgetTap("Open Battery settings") { WidgetActions.settings("com.apple.Battery-Settings.extension") }
        case .system:
            view.widgetTap("Open Activity Monitor") { WidgetActions.open(app: "com.apple.ActivityMonitor") }
        case .network:
            view.widgetTap("Open Network settings") { WidgetActions.settings("com.apple.Network-Settings.extension") }
        case .storage:
            view.widgetTap("Open Storage settings") { WidgetActions.settings("com.apple.settings.Storage") }
        default:
            view
        }
    }

    private var accent: Color? {
        // Read the wallpaper color and global setting here so changes redraw the widget.
        _ = widgets.wallpaperColor
        _ = globalAccent
        return kind.accent.resolved
    }
}

// MARK: - Clock

private struct ClockWidget: View {
    let s: CGFloat
    @AppStorage(Settings.clock24h) private var use24h = false
    @AppStorage(Settings.clockSeconds) private var seconds = false
    @Environment(\.widgetAccent) private var accent

    var body: some View {
        TimelineView(.periodic(from: Calendar.current.dateInterval(of: .minute, for: .now)?.start ?? .now, by: seconds ? 1 : 60)) { context in
            VStack(alignment: .leading, spacing: 2 * s) {
                Text(context.date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                    .font(.system(size: 15 * s, weight: .semibold))
                    .foregroundStyle(accent ?? .white)
                    .opacity(accent == nil ? 0.8 : 1)
                HStack(alignment: .firstTextBaseline, spacing: 6 * s) {
                    Text(time(context.date))
                        .font(.system(size: 64 * s, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    if !use24h {
                        Text(format(context.date, "a"))
                            .font(.system(size: 18 * s, weight: .semibold, design: .rounded))
                            .opacity(0.7)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            }
            .frame(maxHeight: .infinity, alignment: .center)
        }
    }

    private func time(_ date: Date) -> String {
        format(date, (use24h ? "HH:mm" : "h:mm") + (seconds ? ":ss" : ""))
    }

    private func format(_ date: Date, _ pattern: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = pattern
        return f.string(from: date)
    }
}

// MARK: - Calendar

private struct CalendarWidget: View {
    let s: CGFloat
    @ObservedObject private var events = EventsStore.shared
    @Environment(\.widgetAccent) private var chosen
    @State private var offset = 0 // months away from this one
    @State private var hover = false
    private var accent: Color { chosen ?? Color(hex: 0xff5f57) }

    var body: some View {
        TimelineView(.everyMinute) { context in
            let cal = Calendar.current
            let now = context.date
            let shown = cal.date(byAdding: .month, value: offset, to: now) ?? now
            let days = monthDays(for: shown, cal)
            let busy = offset == 0 ? events.busyDays : events.busyDays(in: shown)
            VStack(alignment: .leading, spacing: 8 * s) {
                HStack(spacing: 4 * s) {
                    Text(title(shown, now: now, cal))
                        .font(.system(size: 13 * s, weight: .heavy))
                        .foregroundStyle(accent)
                        .lineLimit(1)
                        .widgetTap(offset == 0 ? "Open Calendar" : "Back to this month") {
                            if offset == 0 { WidgetActions.open(app: "com.apple.iCal") } else { withAnimation { offset = 0 } }
                        }
                    Spacer(minLength: 0)
                    if hover || offset != 0 {
                        arrow("chevron.left", "Previous month") { offset -= 1 }
                        arrow("chevron.right", "Next month") { offset += 1 }
                    }
                }
                .frame(height: 16 * s)
                let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)
                LazyVGrid(columns: columns, spacing: 4 * s) {
                    ForEach(Array(weekdaySymbols(cal).enumerated()), id: \.offset) { _, sym in
                        Text(sym).font(.system(size: 10 * s, weight: .bold)).opacity(0.55)
                    }
                    ForEach(Array(days.enumerated()), id: \.offset) { _, day in
                        if let day {
                            let isToday = offset == 0 && cal.component(.day, from: now) == day
                            Text("\(day)")
                                .font(.system(size: 11.5 * s, weight: isToday ? .bold : .medium))
                                .monospacedDigit()
                                .frame(width: 22 * s, height: 22 * s)
                                .foregroundStyle(isToday && accent.isLight ? Color.black : Color.white)
                                .background(Circle().fill(isToday ? accent : .clear))
                                .overlay(alignment: .bottom) {
                                    // A dot under days that have events.
                                    if !isToday && busy.contains(day) {
                                        Circle().fill(accent).frame(width: 3.5 * s, height: 3.5 * s)
                                            .offset(y: 3 * s)
                                    }
                                }
                                .contentShape(Circle())
                                .onTapGesture { WidgetActions.open(app: "com.apple.iCal") }
                        } else {
                            Color.clear.frame(height: 22 * s)
                        }
                    }
                }
            }
        }
        .onHover { inside in withAnimation(.easeOut(duration: 0.15)) { hover = inside } }
    }

    private func title(_ date: Date, now: Date, _ cal: Calendar) -> String {
        let sameYear = cal.component(.year, from: date) == cal.component(.year, from: now)
        let text = sameYear ? date.formatted(.dateTime.month(.wide)) : date.formatted(.dateTime.month(.abbreviated).year())
        return text.uppercased()
    }

    private func arrow(_ icon: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button { withAnimation(.easeOut(duration: 0.2)) { action() } } label: {
            Image(systemName: icon)
                .font(.system(size: 11 * s, weight: .bold))
                .frame(width: 20 * s, height: 20 * s)
                .background(Circle().fill(Color.white.opacity(0.14)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func weekdaySymbols(_ cal: Calendar) -> [String] {
        let symbols = cal.veryShortStandaloneWeekdaySymbols
        let first = cal.firstWeekday - 1
        return Array(symbols[first...] + symbols[..<first])
    }

    private func monthDays(for date: Date, _ cal: Calendar) -> [Int?] {
        guard let start = cal.date(from: cal.dateComponents([.year, .month], from: date)),
              let range = cal.range(of: .day, in: .month, for: date) else { return [] }
        let lead = (cal.component(.weekday, from: start) - cal.firstWeekday + 7) % 7
        return Array(repeating: nil, count: lead) + range.map { Optional($0) }
    }
}

// MARK: - Wallpaper controls

private struct NowPlayingWidget: View {
    let s: CGFloat
    @EnvironmentObject private var engine: WallpaperEngine
    @State private var thumb: NSImage?

    var body: some View {
        HStack(spacing: 14 * s) {
            ZStack {
                RoundedRectangle(cornerRadius: 14 * s, style: .continuous).fill(Color.white.opacity(0.1))
                if let thumb {
                    Image(nsImage: thumb).resizable().scaledToFill()
                } else {
                    Image(systemName: "sparkles.tv").font(.system(size: 22 * s)).opacity(0.6)
                }
            }
            .frame(width: 74 * s, height: 74 * s)
            .clipShape(RoundedRectangle(cornerRadius: 14 * s, style: .continuous))

            VStack(alignment: .leading, spacing: 8 * s) {
                VStack(alignment: .leading, spacing: 1 * s) {
                    Text(engine.current == nil ? "No wallpaper" : (engine.userPaused ? "Paused" : "Now playing"))
                        .font(.system(size: 11 * s, weight: .bold))
                        .opacity(0.6)
                    Text(engine.current?.name ?? "Pick one in Kumo")
                        .font(.system(size: 15 * s, weight: .semibold))
                        .lineLimit(1)
                }
                HStack(spacing: 16 * s) {
                    control("backward.fill") { engine.step(-1) }
                    control(engine.userPaused ? "play.fill" : "pause.fill") { engine.userPaused.toggle() }
                    control("forward.fill") { engine.step(1) }
                    control("shuffle") { engine.shuffle() }
                }
                .disabled(engine.current == nil)
            }
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity)
        .task(id: engine.current?.id) {
            guard let wp = engine.current else { thumb = nil; return }
            thumb = await Thumbnailer.thumbnail(for: wp, maxPixels: 240)
        }
    }

    private func control(_ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 15 * s, weight: .semibold))
                .frame(width: 26 * s, height: 26 * s)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Battery

private struct BatteryWidget: View {
    let s: CGFloat
    @ObservedObject private var monitor = SystemMonitor.shared

    var body: some View {
        let b = monitor.battery
        VStack(spacing: 6 * s) {
            ZStack {
                Ring(value: Double(b?.percent ?? 100) / 100, color: color(b), width: 8 * s)
                Image(systemName: b == nil ? "powerplug.fill" : (b!.charging ? "bolt.fill" : "battery.100"))
                    .font(.system(size: 20 * s, weight: .semibold))
            }
            .frame(width: 70 * s, height: 70 * s)
            Text(b.map { "\($0.percent)%" } ?? "Power adapter")
                .font(.system(size: (b == nil ? 13 : 20) * s, weight: .semibold, design: .rounded))
                .monospacedDigit()
            if let b {
                Text(b.charging ? "Charging" : (b.onAC ? "Plugged in" : remaining(b.minutesLeft)))
                    .font(.system(size: 11 * s, weight: .medium))
                    .opacity(0.65)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func color(_ b: SystemMonitor.Battery?) -> Color {
        guard let b else { return .green }
        if b.charging { return .green }
        return b.percent <= 20 ? .red : (b.percent <= 40 ? .orange : .green)
    }

    private func remaining(_ minutes: Int?) -> String {
        guard let minutes, minutes > 0 else { return "On battery" }
        return minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m left" : "\(minutes)m left"
    }
}

// MARK: - CPU and memory

private struct SystemWidget: View {
    let s: CGFloat
    @ObservedObject private var monitor = SystemMonitor.shared

    var body: some View {
        HStack(spacing: 22 * s) {
            gauge("CPU", monitor.cpu, Color(hex: 0x2f7bff))
            gauge("Memory", monitor.memory, Color(hex: 0x8b6cff))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func gauge(_ title: String, _ value: Double, _ color: Color) -> some View {
        VStack(spacing: 8 * s) {
            ZStack {
                Ring(value: value, color: color, width: 8 * s)
                Text("\(Int((value * 100).rounded()))%")
                    .font(.system(size: 17 * s, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
            .frame(width: 76 * s, height: 76 * s)
            Text(title).font(.system(size: 11 * s, weight: .bold)).opacity(0.65)
        }
    }
}

private struct Ring: View {
    let value: Double
    let color: Color
    let width: CGFloat

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.14), lineWidth: width)
            Circle()
                .trim(from: 0, to: max(0.001, min(1, value)))
                .stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.6), value: value)
        }
    }
}

// MARK: - System readings

@MainActor
final class SystemMonitor: ObservableObject {
    static let shared = SystemMonitor()

    struct Battery: Equatable {
        var percent: Int
        var charging: Bool
        var onAC: Bool
        var minutesLeft: Int?
    }

    @Published private(set) var cpu = 0.0
    @Published private(set) var memory = 0.0
    @Published private(set) var battery: Battery?
    @Published private(set) var downRate = 0.0
    @Published private(set) var upRate = 0.0
    @Published private(set) var diskFree: Int64 = 0
    @Published private(set) var diskTotal: Int64 = 0
    private var lastNet: [String: (rx: UInt32, tx: UInt32)] = [:]
    private var lastNetTime: Date?
    private var tick = 0

    private var timer: Timer?
    private var lastTicks: (busy: UInt64, total: UInt64)?

    func setRunning(_ run: Bool) {
        if run, timer == nil {
            sample()
            let t = Timer(timeInterval: 2, repeats: true) { _ in
                Task { @MainActor in SystemMonitor.shared.sample() }
            }
            t.tolerance = 0.5
            RunLoop.main.add(t, forMode: .common)
            timer = t
        } else if !run {
            timer?.invalidate()
            timer = nil
            lastTicks = nil
            lastNetTime = nil
        }
    }

    private func sample() {
        // Nobody can see the gauges (covered, hidden or faded out): skip the work.
        guard WidgetManager.shared.anyVisible else { return }
        if let ticks = Self.cpuTicks() {
            if let last = lastTicks, ticks.total > last.total {
                cpu = Double(ticks.busy - last.busy) / Double(ticks.total - last.total)
            }
            lastTicks = ticks
        }
        if let m = Self.memoryUsed() { memory = m }
        let b = Self.readBattery()
        if b != battery { battery = b }
        sampleNetwork()
        if tick % 15 == 0 { sampleDisk() }
        tick += 1
    }

    private func sampleNetwork() {
        let now = Date()
        let counters = Self.interfaceCounters()
        if let last = lastNetTime {
            let dt = now.timeIntervalSince(last)
            var rx: UInt64 = 0, tx: UInt64 = 0
            for (name, c) in counters {
                guard let old = lastNet[name] else { continue }
                rx += UInt64(c.rx &- old.rx) // counters are 32-bit and wrap
                tx += UInt64(c.tx &- old.tx)
            }
            if dt > 0 {
                downRate = Double(rx) / dt
                upRate = Double(tx) / dt
            }
        }
        lastNet = counters
        lastNetTime = now
    }

    private func sampleDisk() {
        let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [
            .volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey,
        ])
        diskFree = values?.volumeAvailableCapacityForImportantUsage ?? 0
        diskTotal = Int64(values?.volumeTotalCapacity ?? 0)
    }

    private static func interfaceCounters() -> [String: (rx: UInt32, tx: UInt32)] {
        var result: [String: (rx: UInt32, tx: UInt32)] = [:]
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0 else { return result }
        defer { freeifaddrs(head) }
        var cursor = head
        while let ifa = cursor {
            let entry = ifa.pointee
            if let addr = entry.ifa_addr, addr.pointee.sa_family == UInt8(AF_LINK), let data = entry.ifa_data {
                let name = String(cString: entry.ifa_name)
                if !name.hasPrefix("lo") {
                    let d = data.assumingMemoryBound(to: if_data.self).pointee
                    result[name] = (d.ifi_ibytes, d.ifi_obytes)
                }
            }
            cursor = entry.ifa_next
        }
        return result
    }

    private static func cpuTicks() -> (busy: UInt64, total: UInt64)? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let user = UInt64(info.cpu_ticks.0), system = UInt64(info.cpu_ticks.1)
        let idle = UInt64(info.cpu_ticks.2), nice = UInt64(info.cpu_ticks.3)
        return (user + system + nice, user + system + nice + idle)
    }

    /// Roughly Activity Monitor's "Memory Used": app memory, wired and compressed.
    private static func memoryUsed() -> Double? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let page = UInt64(vm_kernel_page_size)
        let app = UInt64(stats.internal_page_count) - UInt64(stats.purgeable_count)
        let used = (app + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)) * page
        return min(1, Double(used) / Double(ProcessInfo.processInfo.physicalMemory))
    }

    private static func readBattery() -> Battery? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in list {
            guard let desc = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  desc[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let current = desc[kIOPSCurrentCapacityKey] as? Int,
                  let max = desc[kIOPSMaxCapacityKey] as? Int, max > 0 else { continue }
            let minutes = desc[kIOPSTimeToEmptyKey] as? Int
            return Battery(percent: Int((Double(current) / Double(max) * 100).rounded()),
                           charging: desc[kIOPSIsChargingKey] as? Bool ?? false,
                           onAC: desc[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue,
                           minutesLeft: minutes.flatMap { $0 > 0 ? $0 : nil })
        }
        return nil
    }
}
