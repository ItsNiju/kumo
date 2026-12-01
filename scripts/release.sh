#!/bin/bash
# Publishes a new Kumo release on GitHub. Installed copies of Kumo pick it up automatically.
# Usage: scripts/release.sh 1.1.0 "What changed in this release"
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:?usage: scripts/release.sh <version> [notes]}"
NOTES="${2:-Kumo $VERSION}"
TAG="v$VERSION"

if [[ -n "$(git status --porcelain)" ]]; then
  echo "Commit or stash your changes first." >&2
  exit 1
fi
if git rev-parse "$TAG" >/dev/null 2>&1; then
  echo "Tag $TAG already exists." >&2
  exit 1
fi

echo "$VERSION" > VERSION
git add VERSION
git commit -m "Release $VERSION" >/dev/null || true

./build.sh
scripts/make_dmg.sh

# The updater looks for exactly these two asset names.
rm -f build/Kumo.zip build/Kumo.zip.sha256
ditto -c -k --sequesterRsrc --keepParent build/Kumo.app build/Kumo.zip
(cd build && shasum -a 256 Kumo.zip > Kumo.zip.sha256)

git tag -a "$TAG" -m "Kumo $VERSION"
git push
git push origin "$TAG"
gh release create "$TAG" build/Kumo.zip build/Kumo.zip.sha256 build/Kumo.dmg --title "Kumo $VERSION" --notes "$NOTES"
echo "Released $TAG"
