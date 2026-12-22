#!/bin/sh
# Opens a stand-in for Kite from a disk image and checks that it moves into a scratch Applications folder and starts there.
# No windows. Your own Applications folder is not touched.
set -eu
cd "$(dirname "$0")/../.."
out=$(cd "$(mktemp -d)" && pwd -P)
trap 'hdiutil detach -quiet "$out/disk" 2>/dev/null || true; rm -rf "$out"' EXIT
mkdir "$out/image" "$out/disk" "$out/apps"
failed=0
expect() { if [ "$2" = "$3" ]; then echo "  ok    $1"; else echo "  FAIL  $1: got '$2', wanted '$3'"; failed=1; fi; }

swiftc -O -swift-version 6 -parse-as-library -o "$out/check" app/App/Home.swift tests/home/check.swift

# make <path> <bundle id> <build number>
make() {
  mkdir -p "$1/Contents/MacOS"
  cp "$out/check" "$1/Contents/MacOS/Check"
  cat > "$1/Contents/Info.plist" <<P
<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>$2</string><key>CFBundleExecutable</key><string>Check</string>
<key>CFBundlePackageType</key><string>APPL</string><key>CFBundleVersion</key><string>$3</string><key>LSUIElement</key><true/>
<key>Folder</key><string>$out/apps</string><key>Log</key><string>$out/log</string></dict></plist>
P
  codesign -s - --force "$1" 2>/dev/null
}
build() { plutil -extract CFBundleVersion raw "$out/apps/Kite.app/Contents/Info.plist"; }
# Opens the copy on the disk image and waits until one of them has written down where it runs.
start() {
  rm -f "$out/log"
  open -g -n "$out/disk/Kite.app"
  i=0; while [ ! -s "$out/log" ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
  sed 's|^/var/|/private/var/|' "$out/log" 2>/dev/null || echo "nothing ran"
}

make "$out/image/Kite.app" test.kite.home 5
hdiutil create -quiet -srcfolder "$out/image" -volname KiteTest -format UDZO "$out/kite.dmg"
hdiutil attach -quiet -nobrowse -readonly -mountpoint "$out/disk" "$out/kite.dmg"

expect "moves in and starts there" "$(start)" "$out/apps/Kite.app"
expect "keeps its signature" "$(codesign --verify --strict "$out/apps/Kite.app" 2>&1 && echo valid)" valid

rm -rf "$out/apps/Kite.app"; make "$out/apps/Kite.app" test.kite.home 4
expect "replaces an older one" "$(start) $(build)" "$out/apps/Kite.app 5"

rm -rf "$out/apps/Kite.app"; make "$out/apps/Kite.app" test.kite.home 10
expect "opens a newer one instead" "$(start) $(build)" "$out/apps/Kite.app 10"

rm -rf "$out/apps/Kite.app"; make "$out/apps/Kite.app" test.other 1
expect "leaves another app with her name alone" "$(start) $(build)" "$out/disk/Kite.app 1"

rm -rf "$out/apps/Kite.app"; chmod 555 "$out/apps"
expect "stays where it is without the right to write" "$(start)" "$out/disk/Kite.app"
chmod 755 "$out/apps"

make "$out/loose/Kite.app" test.kite.home 5
xattr -w com.apple.quarantine "00c1;0;Test;" "$out/loose/Kite.app"
swiftc -O -swift-version 6 -parse-as-library -o "$out/copy" app/App/Home.swift tests/home/copy.swift
"$out/copy" "$out/loose/Kite.app" "$out/apps"
expect "macOS doesn’t ask a second time" "$(xattr -r "$out/apps/Kite.app" | grep -c quarantine || true)" 0
[ $failed = 0 ] && echo "All good"
exit $failed
