#!/bin/sh
# Checks listening, typing and the key without the microphone, keyboard, speakers or the real clipboard.
set -e
cd "$(dirname "$0")/../.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
say -o "$out/ask.aiff" "What is this part of the diagram actually doing, and why does it need more than one head?"
cargo build --release -q -p kite-core --lib
swiftc -O -swift-version 6 -parse-as-library -target arm64-apple-macos26.0 -import-objc-header app/kite.h -o "$out/check" tests/platform/check.swift \
  app/Welcome/Permissions.swift app/App/Keys.swift app/Speech/*.swift app/Screen/Hands.swift \
  target/release/libkite.a -lc++ -framework Accelerate -framework Metal -framework MetalKit -Xlinker -dead_strip
"$out/check" "$out/ask.aiff"
