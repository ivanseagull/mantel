#!/usr/bin/env bash
# Builds a release app and wraps it in a disk image.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
version="${1:-0.0.0}"
staging="$root/build/dmg"
image="$root/build/Mantel-$version.dmg"

# Only the path to the image goes to stdout, so a caller can capture it.
"$root/scripts/build-app.sh" release >&2

# The version comes from the tag, so the bundle is stamped after it is built.
plist="$root/build/Mantel.app/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $version" "$plist" >&2
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $version" "$plist" >&2

rm -rf "$staging" "$image"
mkdir -p "$staging"
cp -R "$root/build/Mantel.app" "$staging/"
# The usual shortcut, so the image can be used by dragging.
ln -s /Applications "$staging/Applications"

hdiutil create \
  -volname "Mantel" \
  -srcfolder "$staging" \
  -ov -format UDZO \
  "$image" >/dev/null

rm -rf "$staging"
echo "$image"
