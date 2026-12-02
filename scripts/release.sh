#!/bin/bash
# Publishes a new Kumo release on GitHub. Installed copies built from this fork pick it up automatically.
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

BRANCH="$(git rev-parse --abbrev-ref HEAD)"
if [[ "$BRANCH" != "main" ]]; then
  echo "Releases must be cut from main (current branch: $BRANCH)." >&2
  exit 1
fi

if git rev-parse "$TAG" >/dev/null 2>&1; then
  echo "Tag $TAG already exists." >&2
  exit 1
fi

if ! ORIGIN_URL="$(git remote get-url origin 2>/dev/null)"; then
  echo "No 'origin' remote found." >&2
  exit 1
fi

REPO="$(printf '%s\n' "$ORIGIN_URL" \
  | sed -E 's#^git@[^:]+:##; s#^ssh://[^/]+/##; s#^git://[^/]+/##; s#^https?://[^/]+/##; s#/$##; s#\.git$##')"

if [[ ! "$REPO" =~ ^[^/]+/[^/]+$ ]]; then
  echo "Could not derive owner/repo from origin: $ORIGIN_URL" >&2
  exit 1
fi

echo "Target repo: $REPO"
echo "Version:     $VERSION ($TAG)"
echo "Origin:      $ORIGIN_URL"

read -r -p "Push, tag and publish this release to $REPO? [y/N] " ANSWER || ANSWER=""
case "$ANSWER" in
  [yY]|[yY][eE][sS]) ;;
  *)
    echo "Release cancelled." >&2
    exit 1
    ;;
esac

echo "$VERSION" > VERSION
git add VERSION
git commit -m "Release $VERSION" >/dev/null || true

./build.sh

# The updater looks for exactly these two asset names.
rm -f build/Kumo.zip build/Kumo.zip.sha256
ditto -c -k --sequesterRsrc --keepParent build/Kumo.app build/Kumo.zip
(cd build && shasum -a 256 Kumo.zip > Kumo.zip.sha256)

scripts/make_dmg.sh

git tag -a "$TAG" -m "Kumo $VERSION"
git push origin main
git push origin "$TAG"
gh release create "$TAG" build/Kumo.zip build/Kumo.zip.sha256 build/Kumo.dmg --repo "$REPO" --title "Kumo $VERSION" --notes "$NOTES"
echo "Released $TAG on $REPO"
