#!/bin/bash
# Builds a universal (Apple silicon + Intel) Kumo.app into ./build.
# Usage: ./build.sh [--install]
set -euo pipefail
cd "$(dirname "$0")"

VERSION="$(cat VERSION)"
BUILD_NUMBER="$(git rev-list --count HEAD 2>/dev/null || echo 1)"

swift build -c release --arch arm64 --arch x86_64
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/Kumo"
APP="build/Kumo.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Kumo"
cp Resources/Info.plist "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$APP/Contents/Info.plist"

# Now Playing helper, loaded into /usr/bin/perl (see Helpers/KumoNowPlaying.m)
clang -dynamiclib -O2 -fobjc-arc -arch arm64 -arch x86_64 -mmacosx-version-min=14.0 \
  -framework Foundation Helpers/KumoNowPlaying.m -o "$APP/Contents/Resources/KumoNowPlaying.dylib"

# App icon from Resources/AppIcon.png (1024x1024)
ICONSET="build/AppIcon.iconset"
rm -rf "$ICONSET" && mkdir -p "$ICONSET"
for size in 16 32 128 256 512; do
  sips -z $size $size Resources/AppIcon.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
  sips -z $((size * 2)) $((size * 2)) Resources/AppIcon.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

codesign --force --deep --sign - "$APP"
echo "Built $APP ($VERSION, build $BUILD_NUMBER)"

if [[ "${1:-}" == "--install" ]]; then
  pkill -x Kumo 2>/dev/null || true
  rm -rf /Applications/Kumo.app
  cp -R "$APP" /Applications/
  echo "Installed to /Applications/Kumo.app"
  open /Applications/Kumo.app
fi
