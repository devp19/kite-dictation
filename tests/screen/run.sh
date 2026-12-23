#!/bin/sh
# Checks what is read from the screen on a transparent, off-screen window of its own and, with --apps, on the apps that are open.
# Of those it prints counts and timings, never what they show, and changes nothing in them.
set -e
cd "$(dirname "$0")/../.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cargo build --release -q -p kite-core --lib
swiftc -O -swift-version 6 -parse-as-library -target arm64-apple-macos26.0 -import-objc-header app/kite.h -o "$out/check" \
  tests/screen/check.swift app/Screen/*.swift app/Welcome/Permissions.swift \
  target/release/libkite.a -lc++ -framework Accelerate -framework Metal -framework MetalKit -Xlinker -dead_strip
"$out/check" "$@"
