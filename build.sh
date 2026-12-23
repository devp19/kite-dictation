#!/bin/sh
# Builds build/Kite.app. Needs Xcode 26 command line tools, Rust and CMake.
set -eu
cd "$(dirname "$0")"

# No path of the Mac it was built on ends up in the app.
c=${CARGO_HOME:-$HOME/.cargo}
export RUSTFLAGS="--remap-path-prefix=$PWD=kite --remap-path-prefix=$c=cargo"
export CFLAGS="-ffile-prefix-map=$PWD=kite -ffile-prefix-map=$c=cargo"
export CXXFLAGS="$CFLAGS"
cargo build --release -p kite-core --lib --examples

app=build/Kite.app/Contents
rm -rf build/Kite.app
mkdir -p "$app/MacOS" "$app/Resources"
cp app/Resources/Info.plist "$app/Info.plist"
cp NOTICE licences/LFM-1.0.txt licences/SCOWL.txt licences/transcribe.cpp.txt "$app/Resources/"
swiftc -O -wmo -swift-version 6 -target "$(uname -m)-apple-macos26.0" \
  -import-objc-header app/kite.h app/*/*.swift \
  target/release/libkite.a -lc++ -framework Accelerate -framework Metal -framework MetalKit \
  -Xlinker -dead_strip -o "$app/MacOS/Kite"
strip -x "$app/MacOS/Kite"
xcrun actool app/Resources/Kite.icon --compile "$app/Resources" --app-icon Kite --platform macosx \
  --minimum-deployment-target 26.0 --output-partial-info-plist build/icon.plist > /dev/null

# macOS ties permissions to the signature. A stable identity keeps them across rebuilds.
identity=${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/Apple Development/ { print $2; exit }')}
HOME=${SIGN_HOME:-$HOME} codesign --force --options runtime --entitlements app/Resources/Kite.entitlements --sign "${identity:--}" build/Kite.app
codesign -dv build/Kite.app 2>&1 | grep -q "^Identifier=io.github.devp19.kite$"
du -sh build/Kite.app
