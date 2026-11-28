<p align="center">
  <img src="docs/icon.png" width="128" alt="Kumo icon">
</p>

<h1 align="center">Kumo</h1>

<p align="center">
  <b>Live wallpapers for macOS.</b> Anime, aesthetic and game themes, 10,000+ wallpapers from MotionBGs,<br>
  and a <b>live lock screen</b> on macOS 26 and later. Native Swift, tiny on battery.
</p>

<p align="center">
  <a href="https://github.com/ItzSudhan/kumo/releases/latest/download/Kumo.zip"><b>Download Kumo</b></a>
  ·
  <a href="https://github.com/ItzSudhan/kumo/releases">Releases</a>
  ·
  <a href="#build-from-source">Build from source</a>
</p>

<p align="center">
  <img src="docs/scenes.jpg" alt="Kumo's built-in live scenes" width="900">
</p>

## Features

- **9 built-in live scenes**, drawn in real time at any resolution with no video files:
  - Anime: Sakura Twilight, Neon Rain, Starry Wish
  - Aesthetic: Vapor Sunset, Aurora, Pastel Dream
  - Games: Pixel Quest, Hyperdrive, Code Rain
- **MotionBGs browser** with a featured hero, carousels, search and topic chips (Anime, Games, Japan, Space and more). Hover any card to preview it, then click **Download & Set** in 4K or HD.
- **Live lock screen (macOS 26+)**. Video wallpapers are handed to macOS as a native Aerial, so the system itself plays them on your desktop and lock screen, even when Kumo is closed.
- **Bring your own** MP4, MOV, GIF or image files. Drag them onto the window.
- **Battery friendly**: pauses when the screen is locked or asleep, when windows or full-screen apps cover the desktop, and optionally on battery. 24, 30 or 60 fps.
- Multiple displays, every Space, sits below your desktop icons and lets clicks through.
- Favorites, shuffle, auto-rotate (every 15 minutes to 3 hours), launch at login and a menu bar menu.
- **Automatic updates** from GitHub Releases.

## Install

1. Download [**Kumo.zip**](https://github.com/ItzSudhan/kumo/releases/latest/download/Kumo.zip) and unzip it.
2. Move **Kumo.app** to your **Applications** folder. Updates need it to live there.
3. Open it. Kumo isn't notarized by Apple yet, so the first launch is blocked. Allow it once with either of these:
   - **System Settings → Privacy & Security**, scroll down and click **Open Anyway** next to Kumo, or
   - in Terminal: `xattr -dr com.apple.quarantine /Applications/Kumo.app`

Kumo lives in the menu bar. Close the window any time and reopen it from the menu bar icon.

**Requirements:** macOS 14 Sonoma or later. The live lock screen needs macOS 26 or later. Universal build for Apple silicon and Intel.

## How the live lock screen works

macOS doesn't let apps draw on the lock screen. From macOS 26 on, the lock screen always shows the desktop wallpaper, and Apple's Aerial wallpapers are videos the system plays live. So Kumo registers your video as an extra Aerial:

1. The video is converted to HEVC (video only) and saved next to Apple's Aerials in `~/Library/Application Support/com.apple.wallpaper/aerials/videos/`.
2. It is added to an Aerial catalog under a **Kumo** category. On macOS 27 Kumo writes its own catalog (Apple's list plus the Kumo entry) and points the system at it with the `com.apple.wallpaper.aerial` preferences `AerialManifestLocalPathOverride` and `AerialManifestForceLocal`.
3. The system wallpaper is set to that Aerial and the wallpaper service is restarted.

Everything is reversible. Your original settings are backed up to `~/Library/Application Support/Kumo/Backups`, and picking a scene, turning off **Live Lock Screen** in Settings, or clicking **Restore Original Wallpaper** removes every change. If you pick another wallpaper in System Settings, Kumo steps aside instead of switching it back. Scenes and still images put a high-resolution still on the lock screen instead.

No admin password, private frameworks or system file edits are involved. Only files in your own user Library.

## Automatic updates

Kumo checks this repo's [latest release](https://github.com/ItzSudhan/kumo/releases/latest) at launch and every 6 hours. When there's a newer version it downloads `Kumo.zip` in the background, checks it against `Kumo.zip.sha256`, confirms it's a valid Kumo build, and shows **Restart to update** in the top bar and menu bar. You can turn automatic downloads off or check manually in **Settings → Updates**.

## Build from source

You need Xcode 16 or later (Swift 6 toolchain).

```bash
git clone https://github.com/ItzSudhan/kumo.git
cd kumo
./build.sh            # builds build/Kumo.app (universal)
./build.sh --install  # also copies it to /Applications and launches it
```

`swift run` works for quick iteration, but some features (launch at login, updates) need the `.app` bundle.

## Releasing

```bash
scripts/release.sh 1.1.0 "What's new in this version"
```

This bumps `VERSION`, builds, zips `Kumo.app`, writes the SHA-256 checksum, tags `v1.1.0`, pushes, and publishes a GitHub Release with `Kumo.zip` and `Kumo.zip.sha256`. Every installed copy picks it up automatically. Requires the [GitHub CLI](https://cli.github.com) (`gh auth login`).

## Project layout

```
Sources/Kumo/
  KumoApp.swift      App entry, menu bar menu
  Scenes/            Built-in live scenes (pure functions of time, drawn with SwiftUI Canvas)
  Engine/            Desktop windows and pausing (WallpaperEngine), library and imports,
                     video/GIF playback, lock screen still (SystemWallpaper),
                     live lock screen (NativeAerial), auto-updater (Updater)
  Online/            MotionBGs client (listing, search, paging) and download store
  UI/                Top bar and tabs, Home, Explore, Library, shared cards, Settings
Resources/           Info.plist and the app icon
scripts/             release.sh, make_icon.swift
```

To add a scene, add a case to `SceneKind` and write a `static func draw(_ ctx: inout GraphicsContext, _ size: CGSize, _ t: Double)`. Run `Kumo --render-previews <dir>` to export a PNG of every scene.

## Privacy

No accounts, analytics or tracking. Kumo only talks to `motionbgs.com` (browsing and downloads, with a `Kumo/1.0` user agent) and `api.github.com` / `github.com` (update checks).

## Credits

Online wallpapers come from [MotionBGs](https://motionbgs.com). Their artwork belongs to its creators and is for personal use. Kumo is not affiliated with MotionBGs or Apple.

## License

[MIT](LICENSE)
