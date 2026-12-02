#!/bin/bash
# Builds build/Kumo.dmg, a drag-to-Applications installer.
# Uses create-dmg when available and falls back to hdiutil.
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/Kumo.app"
DMG="build/Kumo.dmg"
VOLUME_NAME="Kumo"

# Always rebuild so the DMG can never package a stale app.
rm -rf "$APP"
echo "Building $APP with ./build.sh..."
./build.sh
if [[ ! -d "$APP" ]]; then
  echo "error: $APP was not created." >&2
  exit 1
fi

STAGE="$(mktemp -d "${TMPDIR:-/tmp}/kumo-dmg.XXXXXX")"
cleanup() {
  rm -rf "$STAGE"
}
trap cleanup EXIT

ditto "$APP" "$STAGE/Kumo.app"
rm -f "$DMG"

make_with_hdiutil() {
  echo "Creating $DMG with hdiutil..."
  ln -sfn /Applications "$STAGE/Applications"
  hdiutil create -volname "$VOLUME_NAME" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
}

if command -v create-dmg >/dev/null 2>&1; then
  echo "Creating $DMG with create-dmg..."
  if ! create-dmg \
    --volname "$VOLUME_NAME" \
    --window-size 540 380 \
    --icon-size 110 \
    --icon "Kumo.app" 140 190 \
    --hide-extension "Kumo.app" \
    --app-drop-link 400 190 \
    "$DMG" "$STAGE"
  then
    echo "create-dmg failed; falling back to hdiutil." >&2
    rm -f "$DMG"
    make_with_hdiutil
  fi
else
  echo "create-dmg is not installed; install it with: brew install create-dmg" >&2
  echo "Falling back to hdiutil. The DMG will contain Kumo.app and an Applications shortcut, but not the styled Finder window." >&2
  make_with_hdiutil
fi

if [[ ! -f "$DMG" ]]; then
  echo "error: $DMG was not created." >&2
  exit 1
fi
echo "Created $DMG"
