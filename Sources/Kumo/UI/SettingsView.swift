import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var engine: WallpaperEngine

    @AppStorage(Settings.fps) private var fps = 30
    @AppStorage(Settings.speed) private var speed = 1.0
    @AppStorage(Settings.videoFill) private var videoFill = true
    @AppStorage(Settings.syncSystemWallpaper) private var syncSystem = true
    @AppStorage(Settings.pauseOnBattery) private var pauseOnBattery = false
    @AppStorage(Settings.pauseWhenCovered) private var pauseWhenCovered = true
    @AppStorage(Settings.rotateMinutes) private var rotateMinutes = 0
    @AppStorage(Settings.nativeLockScreen) private var nativeLockScreen = true

    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section("Playback") {
                Picker("Frame rate", selection: $fps) {
                    Text("24 fps (lightest)").tag(24)
                    Text("30 fps").tag(30)
                    Text("60 fps (smoothest)").tag(60)
                }
                LabeledContent("Animation speed") {
                    HStack {
                        Slider(value: $speed, in: 0.25...2, step: 0.25)
                            .frame(maxWidth: 220)
                        Text(String(format: "%.2g×", speed))
                            .monospacedDigit()
                            .frame(width: 40, alignment: .trailing)
                    }
                }
                Toggle("Fill the screen (crop videos & GIFs)", isOn: $videoFill)
            }

            Section {
                Toggle("Pause when the desktop is covered by windows or full-screen apps", isOn: $pauseWhenCovered)
                Toggle("Pause on battery power", isOn: $pauseOnBattery)
            } header: {
                Text("Battery & Performance")
            } footer: {
                Text("Kumo always pauses while the screen is locked or asleep.")
            }

            if NativeAerial.isSupported {
                Section {
                    Toggle("Live lock screen for video wallpapers", isOn: $nativeLockScreen)
                    if engine.nativeActive {
                        Label("Playing natively on your desktop and lock screen", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else if engine.preparingNative {
                        Label("Preparing video for the lock screen…", systemImage: "hourglass")
                    }
                } header: {
                    Text("Live Lock Screen")
                } footer: {
                    Text("Video wallpapers (MotionBGs downloads and your imported videos) are added to macOS as a native Aerial named \"Kumo\", so the system itself plays them on the desktop and the lock screen, even when Kumo is closed. Your original wallpaper settings are backed up and come back with Restore Original Wallpaper.")
                }
            }

            Section {
                Toggle("Keep lock screen & desktop picture in sync", isOn: $syncSystem)
                HStack {
                    Button("Update Lock Screen Now") { engine.syncLockScreen() }
                    Button("Restore Original Wallpaper") { engine.restoreOriginalWallpaper() }
                }
            } header: {
                Text("Lock Screen")
            } footer: {
                Text("For live scenes and still images, Kumo sets a high-resolution still of the current wallpaper as your system picture. It shows on the lock screen, the login window, in Mission Control and whenever Kumo isn't running.")
            }

            Section("Rotation") {
                Picker("Change wallpaper automatically", selection: $rotateMinutes) {
                    Text("Never").tag(0)
                    Text("Every 15 minutes").tag(15)
                    Text("Every 30 minutes").tag(30)
                    Text("Every hour").tag(60)
                    Text("Every 3 hours").tag(180)
                }
            }

            UpdatesSection()

            Section("General") {
                Toggle("Launch Kumo at login", isOn: $launchAtLogin)
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.red)
                }
                LabeledContent("Library folder") {
                    Button("Show in Finder") { NSWorkspace.shared.open(Library.baseDir) }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Settings")
        .onChange(of: videoFill) { engine.reloadContent() }
        .onChange(of: speed) { reloadIfMedia() }
        .onChange(of: pauseOnBattery) { engine.updatePause() }
        .onChange(of: pauseWhenCovered) { engine.updatePause() }
        .onChange(of: rotateMinutes) { engine.rescheduleRotation() }
        .onChange(of: nativeLockScreen) { if let wp = engine.current { engine.applyLockScreen(wp) } }
        .onChange(of: launchAtLogin) { _, on in
            do {
                if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                loginError = nil
            } catch {
                loginError = "Couldn't change login item: \(error.localizedDescription). Move Kumo to /Applications and try again."
                launchAtLogin = SMAppService.mainApp.status == .enabled
            }
        }
    }

    /// Scenes pick up speed changes live; videos and GIFs need their player rebuilt.
    private func reloadIfMedia() {
        if engine.current?.isCustom == true { engine.reloadContent() }
    }
}

struct UpdatesSection: View {
    @ObservedObject private var updater = Updater.shared

    var body: some View {
        Section {
            LabeledContent("Version", value: updater.currentVersion)
            Toggle("Download updates automatically", isOn: Binding(
                get: { updater.automaticallyDownloads },
                set: { updater.automaticallyDownloads = $0 }))
            HStack {
                switch updater.state {
                case .checking:
                    ProgressView().controlSize(.small)
                    Text("Checking…").foregroundStyle(.secondary)
                case .downloading(let v, let p):
                    ProgressView(value: p).frame(width: 140)
                    Text("Downloading \(v)").foregroundStyle(.secondary)
                case .ready(let r):
                    Text("Kumo \(r.version) is ready.").foregroundStyle(.secondary)
                    Spacer()
                    Button("Restart to Update") { updater.installAndRelaunch() }
                        .buttonStyle(.borderedProminent)
                case .upToDate:
                    Label("You're up to date", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                case .failed(let msg):
                    Text(msg).foregroundStyle(.red).font(.caption)
                case .idle:
                    EmptyView()
                }
                if updater.readyRelease == nil {
                    Spacer()
                    Button("Check Now") { Task { await updater.check(userInitiated: true) } }
                }
            }
        } header: {
            Text("Updates")
        } footer: {
            Text("Kumo checks GitHub Releases (github.com/\(Updater.repo)) at launch and every 6 hours. Updates are verified against their SHA-256 checksum before installing.")
        }
    }
}
