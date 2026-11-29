import AppKit
import SwiftUI

/// System-wide Now Playing: whatever app is playing audio or video (Spotify, Music,
/// a browser tab, podcasts, VLC…), the same source Control Center uses.
@MainActor
final class NowPlaying: ObservableObject {
    static let shared = NowPlaying()

    struct Track: Equatable {
        var title: String
        var artist: String
        var album: String
        var playing: Bool
        var duration: Double?
        var elapsed: Double?
        var rate: Double
        var timestamp: Date?
        var pid: Int32

        /// Current position, extrapolated from the last report while playing.
        func position(at now: Date) -> Double? {
            guard let elapsed else { return nil }
            guard playing, let timestamp else { return elapsed }
            let p = elapsed + now.timeIntervalSince(timestamp) * (rate > 0 ? rate : 1)
            return duration.map { min(p, $0) } ?? p
        }
    }

    @Published private(set) var track: Track?
    @Published private(set) var artwork: NSImage?
    @Published private(set) var appName: String?
    @Published private(set) var appIcon: NSImage?

    private var process: Process?
    private var input: Pipe? // held open; the helper quits when it closes
    private var buffer = Data()
    private var wanted = false
    private var restarts = 0

    func setRunning(_ run: Bool) {
        wanted = run
        if run { launch() } else { stop() }
    }

    // MARK: Commands (not restricted, sent directly)

    enum Command: Int32 {
        case play = 0, pause = 1, togglePlayPause = 2, next = 4, previous = 5
    }

    func send(_ command: Command) {
        _ = Self.sendCommand?(command.rawValue, nil)
    }

    /// Jumps to a position in the current track.
    func seek(to seconds: Double) {
        guard Self.setElapsed != nil else { return }
        Self.setElapsed?(seconds)
        // Show the new position right away; the next report from the player confirms it.
        if var t = track {
            t.elapsed = seconds
            t.timestamp = Date()
            track = t
        }
    }

    private typealias SetElapsed = @convention(c) (Double) -> Void
    private static let setElapsed: SetElapsed? = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW),
              let sym = dlsym(handle, "MRMediaRemoteSetElapsedTime") else { return nil }
        return unsafeBitCast(sym, to: SetElapsed.self)
    }()

    func openPlayer() {
        guard let pid = track?.pid, let app = NSRunningApplication(processIdentifier: pid) else { return }
        app.activate()
    }

    private typealias SendCommand = @convention(c) (Int32, CFDictionary?) -> Bool
    private static let sendCommand: SendCommand? = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW),
              let sym = dlsym(handle, "MRMediaRemoteSendCommand") else { return nil }
        return unsafeBitCast(sym, to: SendCommand.self)
    }()

    // MARK: Reader process

    private static let perlScript = """
    use DynaLoader;
    my $lib = DynaLoader::dl_load_file($ARGV[0], 0) or die DynaLoader::dl_error();
    my $sym = DynaLoader::dl_find_symbol($lib, "kumo_now_playing_run") or die "missing symbol";
    DynaLoader::dl_install_xsub("main::run", $sym);
    main::run();
    """

    /// The helper is copied out of the app bundle first, so a quarantined download never
    /// makes macOS block perl from loading it.
    private static func helperPath() -> String? {
        guard let bundled = Bundle.main.url(forResource: "KumoNowPlaying", withExtension: "dylib"),
              let data = try? Data(contentsOf: bundled) else { return nil }
        let dest = Library.baseDir.appendingPathComponent("KumoNowPlaying.dylib")
        if (try? Data(contentsOf: dest)) != data {
            try? data.write(to: dest, options: .atomic)
        }
        return dest.path
    }

    private func launch() {
        guard process == nil, let path = Self.helperPath() else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        p.arguments = ["-e", Self.perlScript, path]
        let out = Pipe()
        p.standardOutput = out
        let input = Pipe()
        p.standardInput = input
        self.input = input
        p.standardError = FileHandle.nullDevice
        out.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            Task { @MainActor in NowPlaying.shared.receive(data) }
        }
        p.terminationHandler = { _ in
            Task { @MainActor in NowPlaying.shared.helperExited() }
        }
        do {
            try p.run()
            process = p
        } catch {
            process = nil
        }
    }

    private func stop() {
        process?.terminate()
        process = nil
        input = nil
        buffer.removeAll()
    }

    private func helperExited() {
        process = nil
        guard wanted, restarts < 5 else { return }
        restarts += 1
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            if self?.wanted == true { self?.launch() }
        }
    }

    private func receive(_ data: Data) {
        guard !data.isEmpty else { return }
        buffer.append(data)
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<newline]
            buffer.removeSubrange(buffer.startIndex...newline)
            if let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any] {
                apply(obj)
            }
        }
    }

    private func apply(_ obj: [String: Any]) {
        restarts = 0
        let title = obj["title"] as? String ?? ""
        let pid = (obj["pid"] as? NSNumber)?.int32Value ?? 0
        guard !title.isEmpty || pid != 0 else {
            track = nil; artwork = nil; appName = nil; appIcon = nil
            return
        }
        if let art = obj["artwork"] as? String, let data = Data(base64Encoded: art) {
            artwork = NSImage(data: data)
        } else if (obj["artworkId"] as? NSNumber)?.intValue == 0 {
            artwork = nil
        }
        if pid != track?.pid {
            let app = NSRunningApplication(processIdentifier: pid)
            appName = app?.localizedName
            appIcon = app?.icon
        }
        track = Track(
            title: title,
            artist: obj["artist"] as? String ?? "",
            album: obj["album"] as? String ?? "",
            playing: obj["playing"] as? Bool ?? false,
            duration: (obj["duration"] as? NSNumber)?.doubleValue,
            elapsed: (obj["elapsed"] as? NSNumber)?.doubleValue,
            rate: (obj["rate"] as? NSNumber)?.doubleValue ?? 1,
            timestamp: (obj["timestamp"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) },
            pid: pid
        )
    }
}
