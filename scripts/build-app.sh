#!/usr/bin/env bash
# Builds the app bundle: the core first, then the Swift around it.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
profile="${1:-debug}"
bundle="$root/build/Mantel.app"

# Without a target, swiftc stamps the binary with the version of whatever SDK
# the machine happens to have, and a build made on a newer Xcode refuses to
# launch on anything older. The number is the one Info.plist claims.
deployment="14.0"
export MACOSX_DEPLOYMENT_TARGET="$deployment"

"$root/scripts/build-core.sh" "$profile"

rm -rf "$bundle"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
cp "$root/app/Info.plist" "$bundle/Contents/Info.plist"
# The app carries the shell plugin, so the pill works without touching zshrc.
cp "$root/shell/mantel.zsh" "$bundle/Contents/Resources/mantel.zsh"

# The icon is drawn by a script rather than kept as a binary in the repository.
swift "$root/scripts/make-icon.swift" "$root/build/Mantel.iconset"
iconutil -c icns "$root/build/Mantel.iconset" -o "$bundle/Contents/Resources/Mantel.icns"

# The generated bridge compiles into the app rather than into a module of its own.
swiftc \
  -target "arm64-apple-macos$deployment" \
  -module-name Mantel \
  -parse-as-library \
  -I "$root/app/Generated" \
  -Xcc -fmodule-map-file="$root/app/Generated/mantel_ffi.modulemap" \
  "$root/app/Generated/mantel_ffi.swift" \
  "$root"/app/Sources/Mantel/*.swift \
  -L "$root/target/$profile" -lmantel_ffi \
  -o "$bundle/Contents/MacOS/Mantel"

echo "built $bundle"
