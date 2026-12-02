import AppKit
import CryptoKit
import Foundation

/// Self-updater backed by GitHub Releases.
///
/// Every release publishes `Kumo.zip` (the signed app) and `Kumo.zip.sha256`. Kumo checks
/// `releases/latest` on launch and every 6 hours, downloads a newer build in the background,
/// verifies its checksum, bundle identifier and version, then swaps the app bundle in place
/// and relaunches when the user clicks "Restart to Update".
@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()
    /// Forks should change this to their own `owner/repo` so builds update from their releases.
    static let repo = "ItsNiju/kumo"
    static let assetName = "Kumo.zip"

    struct Release: Equatable {
        let version: String
        let notes: String
        let zipURL: URL
        let checksumURL: URL?
        let pageURL: URL
    }

    enum State: Equatable {
        case idle
        case checking
        case upToDate
        case downloading(version: String, progress: Double)
        case ready(Release)
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var lastChecked: Date?

    private let autoKey = "autoUpdate"
    private var timer: Timer?
    private var stagedApp: URL?
    private var progressObservation: NSKeyValueObservation?

    var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    }

    var automaticallyDownloads: Bool {
        get { UserDefaults.standard.object(forKey: autoKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: autoKey); objectWillChange.send() }
    }

    var readyRelease: Release? {
        if case .ready(let r) = state { return r }
        return nil
    }

    private init() {}

    func start() {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return } // not when run from `swift run`
        Task { await check(userInitiated: false) }
        timer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { _ in
            Task { @MainActor in await Updater.shared.check(userInitiated: false) }
        }
    }

    // MARK: Checking

    func check(userInitiated: Bool) async {
        switch state {
        case .checking, .downloading, .ready: return
        default: break
        }
        state = .checking
        do {
            let release = try await fetchLatest()
            lastChecked = Date()
            guard Self.isNewer(release.version, than: currentVersion) else {
                state = userInitiated ? .upToDate : .idle
                return
            }
            if automaticallyDownloads || userInitiated {
                await download(release)
            } else {
                state = .idle
                promptManualDownload(release)
            }
        } catch {
            state = userInitiated ? .failed("Couldn't check for updates: \(error.localizedDescription)") : .idle
        }
    }

    private func fetchLatest() async throws -> Release {
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(Self.repo)/releases/latest")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Kumo/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String,
              let page = (json["html_url"] as? String).flatMap(URL.init(string:)),
              let assets = json["assets"] as? [[String: Any]] else {
            throw URLError(.badServerResponse)
        }
        func asset(_ name: String) -> URL? {
            assets.first { $0["name"] as? String == name }
                .flatMap { $0["browser_download_url"] as? String }
                .flatMap(URL.init(string:))
        }
        guard let zip = asset(Self.assetName) else { throw URLError(.resourceUnavailable) }
        return Release(version: tag.trimmingCharacters(in: CharacterSet(charactersIn: "vV")),
                       notes: json["body"] as? String ?? "",
                       zipURL: zip,
                       checksumURL: asset(Self.assetName + ".sha256"),
                       pageURL: page)
    }

    /// Numeric dotted-version comparison: 1.10.0 > 1.9.3.
    nonisolated static func isNewer(_ a: String, than b: String) -> Bool {
        let pa = a.split(separator: ".").map { Int($0) ?? 0 }
        let pb = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0, y = i < pb.count ? pb[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    // MARK: Downloading

    private func download(_ release: Release) async {
        state = .downloading(version: release.version, progress: 0)
        var zip: URL?
        do {
            let downloaded = try await downloadFile(release.zipURL, version: release.version)
            zip = downloaded
            if let checksumURL = release.checksumURL {
                let (data, _) = try await URLSession.shared.data(from: checksumURL)
                let expected = String(decoding: data, as: UTF8.self)
                    .split(whereSeparator: { $0.isWhitespace }).first.map(String.init)?.lowercased() ?? ""
                let actual = SHA256.hash(data: try Data(contentsOf: downloaded)).map { String(format: "%02x", $0) }.joined()
                guard !expected.isEmpty, expected == actual else { throw UpdateError.checksum }
            }
            let app = try unpackAndValidate(downloaded, expecting: release.version)
            // The archive isn't needed once the app has been unpacked.
            try? FileManager.default.removeItem(at: downloaded)
            zip = nil
            stagedApp = app
            state = .ready(release)
        } catch {
            if let zip { try? FileManager.default.removeItem(at: zip) }
            discardStagedUpdate()
            state = .failed((error as? UpdateError)?.message ?? "Update download failed: \(error.localizedDescription)")
        }
    }

    private func downloadFile(_ url: URL, version: String) async throws -> URL {
        try await withCheckedThrowingContinuation { cont in
            let task = URLSession.shared.downloadTask(with: url) { tmp, response, error in
                guard let tmp, (response as? HTTPURLResponse)?.statusCode == 200 else {
                    cont.resume(throwing: error ?? URLError(.badServerResponse)); return
                }
                let dest = FileManager.default.temporaryDirectory.appendingPathComponent("Kumo-update-\(UUID().uuidString).zip")
                do { try FileManager.default.moveItem(at: tmp, to: dest); cont.resume(returning: dest) }
                catch { cont.resume(throwing: error) }
            }
            progressObservation = task.progress.observe(\.fractionCompleted) { p, _ in
                let value = p.fractionCompleted
                Task { @MainActor in Updater.shared.state = .downloading(version: version, progress: value) }
            }
            task.resume()
        }
    }

    private func unpackAndValidate(_ zip: URL, expecting version: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Kumo-update-\(UUID().uuidString)")
        var unpacked = false
        defer { if !unpacked { try? FileManager.default.removeItem(at: dir) } }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try run("/usr/bin/ditto", ["-x", "-k", zip.path, dir.path])
        let app = dir.appendingPathComponent("Kumo.app")
        guard let bundle = Bundle(url: app),
              bundle.bundleIdentifier == (Bundle.main.bundleIdentifier ?? "app.kumo.livewallpaper"),
              bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String == version else {
            throw UpdateError.invalidBundle
        }
        try run("/usr/bin/codesign", ["--verify", "--deep", app.path])
        unpacked = true
        return app
    }

    // MARK: Installing

    /// Replaces the running bundle with the staged one after Kumo quits, then reopens it.
    func installAndRelaunch() {
        guard let staged = stagedApp else { return }
        let target = Bundle.main.bundleURL
        if target.path.contains("/AppTranslocation/") {
            discardStagedUpdate()
            state = .failed("Move Kumo to your Applications folder first, then try again.")
            return
        }
        guard FileManager.default.isWritableFile(atPath: target.deletingLastPathComponent().path) else {
            discardStagedUpdate()
            state = .failed("Kumo can't write to \(target.deletingLastPathComponent().path). Move it to Applications.")
            return
        }
        let script = """
        #!/bin/bash
        while kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null; do sleep 0.2; done
        TARGET="\(target.path)"
        STAGED="\(staged.path)"
        rm -rf "$TARGET.old"
        if mv "$TARGET" "$TARGET.old" && /usr/bin/ditto "$STAGED" "$TARGET"; then
          rm -rf "$TARGET.old"
        else
          rm -rf "$TARGET"; mv "$TARGET.old" "$TARGET"
        fi
        /usr/bin/xattr -dr com.apple.quarantine "$TARGET" 2>/dev/null
        /usr/bin/open "$TARGET"
        """
        let scriptURL = FileManager.default.temporaryDirectory.appendingPathComponent("kumo-update.sh")
        do {
            try script.write(to: scriptURL, atomically: true, encoding: .utf8)
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/bash")
            p.arguments = [scriptURL.path]
            try p.run()
        } catch {
            discardStagedUpdate()
            state = .failed("Couldn't start the updater: \(error.localizedDescription)")
            return
        }
        NSApp.terminate(nil)
    }

    /// Deletes the unpacked app for an update that won't be installed.
    private func discardStagedUpdate() {
        if let staged = stagedApp {
            try? FileManager.default.removeItem(at: staged.deletingLastPathComponent())
        }
        stagedApp = nil
    }

    private func promptManualDownload(_ release: Release) {
        let alert = NSAlert()
        alert.messageText = "Kumo \(release.version) is available"
        alert.informativeText = "You have \(currentVersion). Download and install it now?"
        alert.addButton(withTitle: "Download")
        alert.addButton(withTitle: "Later")
        if alert.runModal() == .alertFirstButtonReturn {
            Task { await download(release) }
        }
    }

    private func run(_ tool: String, _ args: [String]) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw UpdateError.tool(URL(fileURLWithPath: tool).lastPathComponent) }
    }

    enum UpdateError: Error {
        case checksum, invalidBundle, tool(String)
        var message: String {
            switch self {
            case .checksum: "The downloaded update didn't match its checksum, so it was discarded."
            case .invalidBundle: "The downloaded update isn't a valid Kumo build, so it was discarded."
            case .tool(let t): "Couldn't unpack the update (\(t) failed)."
            }
        }
    }
}
