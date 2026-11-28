import AppKit
import IOKit.ps

/// A borderless window that sits at desktop level: above the system wallpaper,
/// below desktop icons and every app window, on every Space.
final class DesktopWindow: NSWindow {
    let state = PlaybackState()
    var occluded = false

    init(screen: NSScreen) {
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        ignoresMouseEvents = true
        isOpaque = true
        hasShadow = false
        backgroundColor = .black
        isReleasedWhenClosed = false
        animationBehavior = .none
        setFrame(screen.frame, display: false)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func show(_ wp: Wallpaper) {
        let view = WallpaperViewFactory.make(wp, state: state)
        view.frame = NSRect(origin: .zero, size: frame.size)
        view.autoresizingMask = [.width, .height]
        contentView = view
    }
}

@MainActor
final class WallpaperEngine: ObservableObject {
    static let shared = WallpaperEngine()

    @Published private(set) var current: Wallpaper?
    @Published var userPaused = false { didSet { updatePause() } }
    @Published private(set) var statusMessage: String?
    @Published private(set) var isEffectivelyPaused = false
    /// True while the current video is also registered with macOS as a native Aerial, which the
    /// system plays live on the lock screen. macOS freezes Aerials to a still on the desktop, so
    /// Kumo keeps playing the video there itself.
    @Published private(set) var nativeActive = false
    @Published private(set) var preparingNative = false
    /// The user picked a different wallpaper in System Settings; Kumo stays out of the way
    /// until they choose something in Kumo again.
    @Published private(set) var steppedAside = false
    private var nativeTask: Task<Void, Never>?

    private var windows: [CGDirectDisplayID: DesktopWindow] = [:]
    private var screensAsleep = false
    private var screenLocked = false
    private var onBattery = false
    private var rotateTimer: Timer?
    private var batteryTimer: Timer?
    private var started = false

    private init() {}

    func start() {
        guard !started else { return }
        started = true
        Settings.registerDefaults()
        SystemWallpaper.rememberOriginals()
        observeSystem()
        rebuildWindows()

        let saved = UserDefaults.standard.string(forKey: Settings.currentID)
        if let wp = Library.shared.all.first(where: { $0.id == saved }) {
            apply(wp, syncSystem: false)
        } else {
            refreshWindowVisibility() // nothing picked yet: stay out of the way
        }

        onBattery = Self.isOnBattery()
        batteryTimer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { _ in
            Task { @MainActor in
                let engine = WallpaperEngine.shared
                let now = Self.isOnBattery()
                if now != engine.onBattery { engine.onBattery = now; engine.updatePause() }
                // macOS sometimes refreshes the Aerial catalog or resets the store; put ours back.
                if engine.nativeActive && !engine.preparingNative && NativeAerial.verify() == .lost {
                    engine.stepAside()
                }
            }
        }
        rescheduleRotation()
    }

    // MARK: Applying

    func apply(_ wp: Wallpaper, syncSystem: Bool = true) {
        current = wp
        steppedAside = false
        UserDefaults.standard.set(wp.id, forKey: Settings.currentID)
        for window in windows.values { window.show(wp) }
        refreshWindowVisibility()
        updatePause()
        applyLockScreen(wp, syncSystem: syncSystem)
    }

    /// Picks the best lock screen route for `wp`:
    /// videos on macOS 26+ become a native Aerial (live lock screen); everything else gets a still.
    func applyLockScreen(_ wp: Wallpaper, syncSystem: Bool = true) {
        nativeTask?.cancel()
        let defaults = UserDefaults.standard
        let wantsNative = NativeAerial.isSupported && defaults.bool(forKey: Settings.nativeLockScreen)
            && NativeAerial.canInstall(wp)

        guard wantsNative else {
            preparingNative = false
            if NativeAerial.isActive { NativeAerial.deactivate() }
            setNative(false)
            if syncSystem && defaults.bool(forKey: Settings.syncSystemWallpaper) { syncLockScreen() }
            return
        }
        if NativeAerial.isActive(for: wp), NativeAerial.verify() != .lost {
            setNative(true)
            return
        }
        preparingNative = true
        flash("Preparing live lock screen…")
        nativeTask = Task {
            do {
                try await NativeAerial.install(wp)
                if self.current?.id == wp.id {
                    self.setNative(true)
                    self.flash("Live on your lock screen too")
                } else if let now = self.current {
                    self.applyLockScreen(now) // user switched while we were preparing
                }
            } catch {
                self.flash(error.localizedDescription)
                if self.current?.id == wp.id { self.syncLockScreen() }
            }
            self.preparingNative = false
        }
    }

    /// Hides Kumo's desktop windows and stops managing the system wallpaper.
    func stepAside() {
        nativeActive = false
        steppedAside = true
        refreshWindowVisibility()
        updatePause()
        flash("Wallpaper changed in System Settings, so Kumo stepped aside")
    }

    private func setNative(_ on: Bool) {
        nativeActive = on
        refreshWindowVisibility()
        updatePause()
    }

    /// Kumo's desktop windows show whenever a wallpaper is set (unless the user picked something else
    /// in System Settings).
    private var windowsShouldShow: Bool { current != nil && !steppedAside }

    private func refreshWindowVisibility() {
        for window in windows.values {
            if windowsShouldShow { window.orderFront(nil) } else { window.orderOut(nil) }
        }
    }

    /// Re-creates the content views (e.g. after changing video fill or speed).
    func reloadContent() {
        guard let current else { return }
        for window in windows.values { window.show(current) }
        updatePause()
    }

    func shuffle() {
        let pool = Library.shared.all.filter { $0.id != current?.id }
        if let next = pool.randomElement() { apply(next) }
    }

    func step(_ delta: Int) {
        let all = Library.shared.all
        guard !all.isEmpty else { return }
        let i = all.firstIndex { $0.id == current?.id } ?? 0
        apply(all[(i + delta + all.count) % all.count])
    }

    func syncLockScreen() {
        guard let wp = current else { return }
        Task {
            let msg = await SystemWallpaper.sync(wp)
            self.flash(msg)
        }
    }

    func restoreOriginalWallpaper() {
        NativeAerial.deactivate()
        setNative(false)
        flash(SystemWallpaper.restoreOriginals())
    }

    /// The current wallpaper was deleted: give the desktop back to macOS.
    func handleRemoved(_ wp: Wallpaper) {
        guard current?.id == wp.id else { return }
        nativeTask?.cancel()
        current = nil
        UserDefaults.standard.removeObject(forKey: Settings.currentID)
        windows.values.forEach { $0.contentView = nil }
        if NativeAerial.isActive { NativeAerial.deactivate() }
        nativeActive = false
        refreshWindowVisibility()
        updatePause()
        flash(SystemWallpaper.restoreOriginals())
    }

    private func flash(_ msg: String) {
        statusMessage = msg
        Task {
            try? await Task.sleep(for: .seconds(4))
            if self.statusMessage == msg { self.statusMessage = nil }
        }
    }

    // MARK: Rotation

    func rescheduleRotation() {
        rotateTimer?.invalidate()
        rotateTimer = nil
        let minutes = UserDefaults.standard.integer(forKey: Settings.rotateMinutes)
        guard minutes > 0 else { return }
        rotateTimer = Timer.scheduledTimer(withTimeInterval: TimeInterval(minutes * 60), repeats: true) { _ in
            Task { @MainActor in WallpaperEngine.shared.shuffle() }
        }
    }

    // MARK: Windows

    private func rebuildWindows() {
        let screens = NSScreen.screens
        let ids = Set(screens.map(SystemWallpaper.displayID))
        for (id, window) in windows where !ids.contains(id) {
            window.orderOut(nil)
            window.contentView = nil
            windows[id] = nil
        }
        for screen in screens {
            let id = SystemWallpaper.displayID(screen)
            if let window = windows[id] {
                window.setFrame(screen.frame, display: true)
                continue
            }
            let window = DesktopWindow(screen: screen)
            NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main) { note in
                Task { @MainActor in
                    guard let w = note.object as? DesktopWindow else { return }
                    w.occluded = !w.occlusionState.contains(.visible)
                    WallpaperEngine.shared.updatePause()
                }
            }
            windows[id] = window
            if let current { window.show(current) }
            if windowsShouldShow { window.orderFront(nil) }
        }
        updatePause()
    }

    // MARK: Pausing (saves battery when nobody can see the wallpaper)

    func updatePause() {
        let defaults = UserDefaults.standard
        let global = userPaused || screensAsleep || screenLocked || steppedAside
            || (onBattery && defaults.bool(forKey: Settings.pauseOnBattery))
        let respectCover = defaults.bool(forKey: Settings.pauseWhenCovered)
        var anyPlaying = false
        for window in windows.values {
            let paused = global || (respectCover && window.occluded)
            if window.state.paused != paused { window.state.paused = paused }
            if !paused { anyPlaying = true }
        }
        isEffectivelyPaused = !anyPlaying
    }

    private func observeSystem() {
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in WallpaperEngine.shared.screensAsleep = true; WallpaperEngine.shared.updatePause() }
        }
        ws.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in WallpaperEngine.shared.screensAsleep = false; WallpaperEngine.shared.updatePause() }
        }
        ws.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in
                let engine = WallpaperEngine.shared
                engine.refreshWindowVisibility()
            }
        }
        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { _ in
            Task { @MainActor in WallpaperEngine.shared.screenLocked = true; WallpaperEngine.shared.updatePause() }
        }
        dnc.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { _ in
            Task { @MainActor in WallpaperEngine.shared.screenLocked = false; WallpaperEngine.shared.updatePause() }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in WallpaperEngine.shared.rebuildWindows() }
        }
    }

    nonisolated static func isOnBattery() -> Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() else { return false }
        return (type as String) == "Battery Power"
    }
}
