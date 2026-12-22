#!/bin/sh
# Installs Kite, or updates her: fetches the latest release, puts it in Applications and opens it.
#   curl -fsSL https://github.com/devp19/kite-dictation/releases/latest/download/install.sh | sh
set -eu
repo=devp19/kite-dictation
[ "$(uname -m)" = arm64 ] || { echo "Kite needs a Mac with Apple silicon." >&2; exit 1; }
[ "$(sw_vers -productVersion | cut -d. -f1)" -ge 26 ] || { echo "Kite needs macOS 26 or later." >&2; exit 1; }
if [ -e /Applications/Kite.app ] && [ "$(defaults read /Applications/Kite.app/Contents/Info CFBundleIdentifier 2> /dev/null)" != io.github.devp19.kite ]; then
  echo "There is another app called Kite in your Applications folder. Move or rename it first." >&2; exit 1
fi

new=$(mktemp -d)
trap 'rm -rf "$new"' EXIT
echo "Fetching Kite…"
# Without the public address, as in a private fork, the GitHub command line knows who you are.
curl -fsSL -o "$new/Kite.zip" "https://github.com/$repo/releases/latest/download/Kite.zip" 2> /dev/null ||
  gh release download -R "$repo" -p Kite.zip -D "$new" --clobber
ditto -x -k "$new/Kite.zip" "$new"
codesign --verify --strict "$new/Kite.app"

# Not by asking: until 0.1.6 a Kite that was fetching her model quit only when she had all of it, and her curl lived on.
pkill -f '^/Applications/Kite\.app/Contents/MacOS/Kite' || true
pkill -f '^/usr/bin/curl .*LFM3-VL-2B-QAD-Q4_0\.gguf\.part' || true
sleep 1
# macOS ties permissions to the signature. Next to one signed differently they would look switched on and do nothing: start afresh.
signature=$(codesign -d -r- "$new/Kite.app" 2> /dev/null | sed 's/^.*designated => //')
if [ -e /Applications/Kite.app ] && ! codesign --verify "-R=$signature" /Applications/Kite.app 2> /dev/null; then
  tccutil reset All io.github.devp19.kite > /dev/null || true
fi
rm -rf /Applications/Kite.app
ditto "$new/Kite.app" /Applications/Kite.app
open /Applications/Kite.app
echo "Kite is in your Applications folder, and says hello now."
