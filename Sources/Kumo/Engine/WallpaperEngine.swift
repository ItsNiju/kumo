import AppKit
import IOKit.ps

/// A borderless window that sits at desktop level: above the system wallpaper,
/// below desktop icons and every app window, on every Space.
final class DesktopWindow: NSWindow {
    let state = PlaybackState()
    var occluded = false
    /// The display allowed to play sound (the one with the menu bar).
    var isPrimary = false
    private var wallpaperView: NSView?
    private var dimView: NSView?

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

    func show(_ wp: Wallpaper, video: WallpaperVideo?) {
        let container = NSView(frame: NSRect(origin: .zero, size: frame.size))
        let view = WallpaperViewFactory.make(wp, state: state, video: video)
        view.frame = container.bounds
        view.autoresizingMask = [.width, .height]
        container.addSubview(view)

        // Dimming sits above the wallpaper so desktop icons and widgets stay readable.
        let dim = NSView(frame: container.bounds)
        dim.wantsLayer = true
        dim.layer?.backgroundColor = NSColor.black.cgColor
        dim.autoresizingMask = [.width, .height]
        container.addSubview(dim)

        wallpaperView = view
        dimView = dim
        contentView = container
        applyLiveSettings()
    }

    func applyLiveSettings() {
        let amount = UserDefaults.standard.double(forKey: Settings.dim)
        dimView?.alphaValue = amount
        dimView?.isHidden = amount <= 0.001
        (wallpaperView as? LiveAdjustable)?.applyLiveSettings()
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
    /// The one decoder for the current video, shared by every display.
    private var video: WallpaperVideo?
    private var videoSpec: VideoSpec?
    @Published private(set) var optimizing = false

    private var windows: [CGDirectDisplayID: DesktopWindow] = [:]
    private var screensAsleep = false
    private var screenLocked = false
    private var onBattery = false
    private var lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
    private var rotateTimer: Timer?
    private var batteryTimer: Timer?
    private var started = false

    private init() {}

    func start() {
        guard !started else { return }
        started = true
        Settings.registerDefaults()
        SystemWallpaper.rememberOriginals()
        onBattery = Self.isOnBattery()
        VideoOptimizer.prune()
        observeSystem()
        rebuildWindows()

        let saved = UserDefaults.standard.string(forKey: Settings.currentID)
        if let wp = Library.shared.all.first(where: { $0.id == saved }) {
            apply(wp, syncSystem: false)
        } else {
            refreshWindowVisibility() // nothing picked yet: stay out of the way
        }

        batteryTimer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { _ in
            Task { @MainActor in
                let engine = WallpaperEngine.shared
                let now = Self.isOnBattery()
                if now != engine.onBattery { engine.onBattery = now; engine.powerSourceChanged() }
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
        loadContent(wp)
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

    /// Re-creates the content views (e.g. after changing quality or frame rate).
    func reloadContent() {
        guard let current else { return }
        loadContent(current, keepPosition: true)
        updatePause()
    }

    /// Builds the player (videos) and puts the wallpaper on every display. Videos play from an
    /// optimized copy that matches the display; if it isn't made yet, the original plays meanwhile.
    private func loadContent(_ wp: Wallpaper, keepPosition: Bool = false) {
        let resume = keepPosition && video != nil ? video?.currentTime : nil
        video?.stop()
        video = nil
        videoSpec = nil
        if case .video = wp.source {
            let spec = VideoSpec.current(onBattery: onBattery)
            if let (url, optimized) = VideoOptimizer.playableURL(wp, spec) {
                let fps = optimized ? 0 : spec.fps
                // AVPlayer is only needed for sound; silent wallpapers use the lighter frame pump.
                video = UserDefaults.standard.bool(forKey: Settings.sound)
                    ? SharedVideo(url: url, capFPS: fps, startAt: resume)
                    : FrameVideo(url: url, capFPS: fps, startAt: resume)
                videoSpec = spec
            }
            if VideoOptimizer.needsCopy(wp, spec) {
                optimizing = true
                VideoOptimizer.prepare(wp, spec) { made in
                    let engine = WallpaperEngine.shared
                    engine.optimizing = false
                    if made, engine.current?.id == wp.id, engine.videoSpec == spec { engine.reloadContent() }
                }
            }
        }
        for window in windows.values { window.show(wp, video: video) }
        updatePause()
    }

    /// Battery mode can switch the video to a lighter copy.
    private func powerSourceChanged() {
        guard let current, case .video = current.source else { updatePause(); return }
        if VideoSpec.current(onBattery: onBattery) != videoSpec { reloadContent() } else { updatePause() }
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

    /// Used by "Delete all downloads".
    func removeAllWallpapers() {
        if let current { handleRemoved(current) }
        Library.shared.removeAll()
        NativeAerial.clearPreparedCopies()
    }

    /// The current wallpaper was deleted: give the desktop back to macOS.
    func handleRemoved(_ wp: Wallpaper) {
        guard current?.id == wp.id else { return }
        nativeTask?.cancel()
        current = nil
        UserDefaults.standard.removeObject(forKey: Settings.currentID)
        windows.values.forEach { $0.contentView = nil }
        video?.stop()
        video = nil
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
            Task { @MainActor in WallpaperEngine.shared.rotate() }
        }
    }

    /// Auto-rotation, optionally limited to favorites.
    func rotate() {
        let source = RotateSource(rawValue: UserDefaults.standard.string(forKey: Settings.rotateSource) ?? "") ?? .all
        var pool = Library.shared.all.filter { $0.id != current?.id }
        if source == .favorites {
            pool = pool.filter { Favorites.shared.contains(.local($0)) }
        }
        if let next = pool.randomElement() { apply(next) }
    }

    // MARK: Windows

    /// Scaling, dimming and sound apply instantly without restarting playback.
    func applyLiveSettings() {
        // Turning sound on or off switches between the two players.
        if let video, (video is SharedVideo) != UserDefaults.standard.bool(forKey: Settings.sound) {
            reloadContent()
        }
        windows.values.forEach { $0.applyLiveSettings() }
        video?.applyLiveSettings()
    }

    /// Re-reads the "which displays" setting.
    func refreshDisplays() { rebuildWindows() }

    private func rebuildWindows() {
        let all = NSScreen.screens
        let mode = DisplayMode(rawValue: UserDefaults.standard.string(forKey: Settings.displays) ?? "") ?? .all
        let screens = mode == .main ? Array(all.prefix(1)) : all
        let primaryID = all.first.map(SystemWallpaper.displayID)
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
                if window.isPrimary != (id == primaryID) {
                    window.isPrimary = id == primaryID
                }
                continue
            }
            let window = DesktopWindow(screen: screen)
            window.isPrimary = id == primaryID
            NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main) { note in
                Task { @MainActor in
                    guard let w = note.object as? DesktopWindow else { return }
                    w.occluded = !w.occlusionState.contains(.visible)
                    WallpaperEngine.shared.updatePause()
                }
            }
            windows[id] = window
            if let current { window.show(current, video: video) }
            if windowsShouldShow { window.orderFront(nil) }
        }
        if let current, case .video = current.source, VideoSpec.current(onBattery: onBattery) != videoSpec {
            reloadContent() // a different display size wants a different copy
        }
        updatePause()
    }

    // MARK: Pausing (saves battery when nobody can see the wallpaper)

    func updatePause() {
        let defaults = UserDefaults.standard
        let global = userPaused || screensAsleep || screenLocked || steppedAside
            || (lowPowerMode && defaults.bool(forKey: Settings.pauseOnLowPower))
            || (onBattery && defaults.string(forKey: Settings.batteryMode) == BatteryMode.pause.rawValue)
        let respectCover = defaults.bool(forKey: Settings.pauseWhenCovered)
        var anyPlaying = false
        for window in windows.values {
            let paused = global || (respectCover && window.occluded)
            if window.state.paused != paused { window.state.paused = paused }
            if !paused { anyPlaying = true }
        }
        video?.setPlaying(anyPlaying)
        isEffectivelyPaused = !anyPlaying
    }

    private func observeSystem() {
        let ws = NSWorkspace.shared.notificationCenter
        NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { _ in
            Task { @MainActor in
                let engine = WallpaperEngine.shared
                engine.lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
                engine.updatePause()
            }
        }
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
        // Scriptable controls, e.g. from Shortcuts or a terminal.
        for (name, paused) in [("app.kumo.pause", true), ("app.kumo.resume", false)] {
            dnc.addObserver(forName: .init(name), object: nil, queue: .main) { _ in
                Task { @MainActor in WallpaperEngine.shared.userPaused = paused }
            }
        }
        dnc.addObserver(forName: .init("app.kumo.toggle"), object: nil, queue: .main) { _ in
            Task { @MainActor in WallpaperEngine.shared.userPaused.toggle() }
        }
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
