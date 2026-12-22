#!/bin/sh
# Updates a stand-in for Kite from a pretended GitHub on this Mac: a real new version, and everything that must be refused.
# No windows, no internet. Its certificates are made for the test and thrown away.
set -eu
cd "$(dirname "$0")/../.."
root=$PWD
out=$(cd "$(mktemp -d)" && pwd -P)
trap 'kill $server 2>/dev/null || true; for c in ours other; do security delete-keychain "$out/$c/home/Library/Keychains/kite.keychain-db" 2>/dev/null || true; done; rm -rf "$out"' EXIT
failed=0
expect() { if [ "$2" = "$3" ]; then echo "  ok    $1"; else echo "  FAIL  $1: got '$2', wanted '$3'"; failed=1; fi; }

mkdir "$out/web" "$out/apps"
tools/certificate.sh "$out/ours" > /dev/null
tools/certificate.sh "$out/other" > /dev/null
swiftc -O -swift-version 6 -parse-as-library -o "$out/check" app/App/Home.swift app/App/Update.swift tests/update/check.swift
/usr/bin/python3 tests/update/server.py "$out/web" & server=$!
while [ ! -s "$out/web/port" ]; do sleep 0.1; done
port=$(cat "$out/web/port")

# make <path> <version> <build> <ours, other or none>
make() {
  rm -rf "$1"; mkdir -p "$1/Contents/MacOS" "$1/Contents/Resources"
  cp "$out/check" "$1/Contents/MacOS/Check"
  echo hello > "$1/Contents/Resources/note"
  cat > "$1/Contents/Info.plist" <<P
<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>test.kite.update</string><key>CFBundleExecutable</key><string>Check</string>
<key>CFBundlePackageType</key><string>APPL</string><key>CFBundleShortVersionString</key><string>$2</string><key>CFBundleVersion</key><string>$3</string>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict><key>Releases</key><string>http://127.0.0.1:$port</string></dict></plist>
P
  if [ "$4" = none ]; then codesign -s - --force "$1" 2> /dev/null; else
    HOME=$out/$4/home codesign --force --options runtime --sign Kite "$1" 2> /dev/null
  fi
}
# offer <tag>: what lies in new/ is on the web now
offer() { mkdir -p "$out/web/download/$1"; rm -f "$out/web/download/$1/Kite.zip"; ditto -c -k --keepParent "$out/new/Kite.app" "$out/web/download/$1/Kite.zip"; echo "$1" > "$out/web/tag"; }
run() { "$out/apps/Kite.app/Contents/MacOS/Check"; }
build() { plutil -extract CFBundleVersion raw "$out/apps/Kite.app/Contents/Info.plist"; }

make "$out/apps/Kite.app" 0.9.0 9 ours
was=$(codesign -d -r- "$out/apps/Kite.app" 2> /dev/null)
make "$out/new/Kite.app" 0.10.0 10 ours; offer v0.10.0
expect "takes a newer one" "$(run) $(build)" "installed 10"
expect "macOS sees the same app as before" "$(codesign -d -r- "$out/apps/Kite.app" 2> /dev/null)" "$was"
expect "and an unbroken one" "$(codesign --verify --strict "$out/apps/Kite.app" 2>&1 && echo valid)" valid
expect "then there is nothing new" "$(run)" "nothing new"

make "$out/new/Kite.app" 0.11.0 11 other; offer v0.11.0
expect "refuses another certificate with the same name" "$(run) $(build)" "notOurs 10"
make "$out/new/Kite.app" 0.11.0 11 none; offer v0.11.0
expect "refuses one that nobody signed" "$(run) $(build)" "notOurs 10"
make "$out/new/Kite.app" 0.11.0 11 ours; echo bye > "$out/new/Kite.app/Contents/Resources/note"; offer v0.11.0
expect "refuses one that was changed" "$(run) $(build)" "notOurs 10"
make "$out/new/Kite.app" 0.8.0 8 ours; offer v0.11.0
expect "refuses an old one under a new number" "$(run) $(build)" "notNewer 10"
rm "$out/web/download/v0.11.0/Kite.zip"
expect "says so when the file is missing" "$(run) $(build)" "download 10"
expect "leaves nothing lying about" "$(ls -A "$out/apps")" Kite.app

make "$out/apps/Kite.app" 0.9.0 9 none
expect "a copy you built yourself has no updates" "$(run)" "nothing new"
make "$out/apps/Kite.app" 0.9.0 9 ours
kill $server
expect "stays quiet without the internet" "$(run)" "nothing new"
[ $failed = 0 ] && echo "All good"
exit $failed
