#!/usr/bin/env bash
# Builds a release app and wraps it in a laid out disk image.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
version="${1:-0.0.0}"
build="$root/build"
staging="$build/dmg"
volume="/Volumes/Mantel"
writable="$build/Mantel-rw.dmg"
image="$build/Mantel-$version.dmg"

# Only the path to the image goes to stdout, so a caller can capture it.
"$root/scripts/build-app.sh" release >&2

# The version comes from the tag, so the bundle is stamped after it is built.
plist="$build/Mantel.app/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $version" "$plist" >&2
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $version" "$plist" >&2

rm -rf "$staging" "$writable" "$image"
mkdir -p "$staging/.background"
cp -R "$build/Mantel.app" "$staging/"
# The usual shortcut, so the image can be used by dragging.
ln -s /Applications "$staging/Applications"

# The background is drawn by a script, like the icon, and carries both
# densities so the window is not blurry on a retina screen.
swift "$root/scripts/make-dmg-background.swift" "$build/dmg-background" "$version" >&2
tiffutil -cathidpicheck \
  "$build/dmg-background/background.png" \
  "$build/dmg-background/background@2x.png" \
  -out "$staging/.background/background.tiff" >&2

# Finder saves the window layout into the image, so it has to be writable
# first and compressed afterwards.
megabytes=$(( $(du -sm "$staging" | cut -f1) + 32 ))
hdiutil create -volname Mantel -srcfolder "$staging" -fs HFS+ \
  -format UDRW -size "${megabytes}m" -ov "$writable" >&2

if [[ -d $volume ]]; then
  hdiutil detach "$volume" -force >&2 || true
fi
hdiutil attach "$writable" -readwrite -noverify -noautoopen >&2

# A build machine without a usable Finder still produces an image, it is just
# an unarranged one, so the layout is allowed to fail.
if ! osascript >&2 <<'APPLESCRIPT'
tell application "Finder"
  tell disk "Mantel"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set bounds of container window to {240, 160, 880, 560}
    set theViewOptions to the icon view options of container window
    set arrangement of theViewOptions to not arranged
    set icon size of theViewOptions to 128
    set text size of theViewOptions to 12
    set background picture of theViewOptions to file ".background:background.tiff"
    try
      set position of item "Mantel.app" to {168, 200}
    on error
      set position of item "Mantel" to {168, 200}
    end try
    set position of item "Applications" to {472, 200}
    close
    open
    update without registering applications
    delay 2
  end tell
end tell
APPLESCRIPT
then
  echo "package: Finder would not lay the window out, the image is plain" >&2
fi

# The volume takes the icon of the app it carries. It goes on last: Finder
# swallows the file whenever it refreshes the window after this.
cp "$build/Mantel.app/Contents/Resources/Mantel.icns" "$volume/.VolumeIcon.icns"
SetFile -c icnC "$volume/.VolumeIcon.icns"
SetFile -a C "$volume"

sync
hdiutil detach "$volume" >&2

hdiutil convert "$writable" -format UDZO -imagekey zlib-level=9 -o "$image" >&2

rm -rf "$staging" "$writable" "$build/dmg-background"
echo "$image"
