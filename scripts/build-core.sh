#!/usr/bin/env bash
# Builds the core as a static library and regenerates the Swift bindings.
# Xcode runs this before it compiles the app.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
profile="${1:-debug}"
generated="$root/app/Generated"

# An empty array trips set -u on the bash that ships with macOS.
if [[ $profile == release ]]; then
  cargo build --manifest-path "$root/Cargo.toml" -p mantel-ffi --release
else
  cargo build --manifest-path "$root/Cargo.toml" -p mantel-ffi
fi

# The generated sources mirror the library, so they are rebuilt, never edited.
rm -rf "$generated"
mkdir -p "$generated"

cargo run --quiet --manifest-path "$root/Cargo.toml" -p mantel-ffi --bin uniffi-bindgen-swift -- \
  --swift-sources --headers --modulemap --module-name mantel_ffiFFI \
  "$root/target/$profile/libmantel_ffi.a" "$generated"
