#!/bin/sh
# Publishes a version on GitHub: ./release.sh 0.2.0   Needs a clean checkout, uv and the GitHub command line, signed in.
set -eu
cd "$(dirname "$0")"
version=${1:?version, such as 0.2.0}
[ -z "$(git status --porcelain)" ] || { echo "Commit your changes first." >&2; exit 1; }
[ "$(plutil -extract CFBundleShortVersionString raw app/Resources/Info.plist)" = "$version" ] || { echo "Set the version in app/Resources/Info.plist first." >&2; exit 1; }
# Signed by nobody, so that no name ends up in the app. macOS then asks for the permissions again after an update.
SIGN_IDENTITY=- ./build.sh
if strings - build/Kite.app/Contents/MacOS/Kite | grep -q "$HOME"; then echo "The app holds paths of this Mac." >&2; exit 1; fi
rm -f build/Kite.zip build/Kite.dmg
ditto -c -k --keepParent build/Kite.app build/Kite.zip    # for install.sh
uvx dmgbuild==1.6.5 -s tools/dmg/settings.py -D app=build/Kite.app -D here=tools/dmg Kite build/Kite.dmg    # for people
gh release create "v$version" build/Kite.dmg build/Kite.zip install.sh --title "Kite $version" --generate-notes --target "$(git rev-parse HEAD)"
