#!/bin/sh
# Publishes a version on GitHub: ./release.sh 0.2.0   Needs a clean checkout, uv, the release certificate and the GitHub
# command line, signed in.
set -eu
cd "$(dirname "$0")"
version=${1:?version, such as 0.2.0}
[ -z "$(git status --porcelain)" ] || { echo "Commit your changes first." >&2; exit 1; }
[ "$(plutil -extract CFBundleShortVersionString raw app/Resources/Info.plist)" = "$version" ] || { echo "Set the version in app/Resources/Info.plist first." >&2; exit 1; }
# Every version carries the same certificate, made by tools/certificate.sh with no name but Kite's. macOS keeps the permissions
# because of it, and Kite takes no update without it. Never change the line below: everyone would have to start over.
known='certificate leaf = H"e45da6959870202476cfc22726ad34d0b5f2b865"'
keys=${KITE_KEYS:-$HOME/.kite-release}
security unlock-keychain -p "$(cat "$keys/password")" "$keys/home/Library/Keychains/kite.keychain-db"
SIGN_HOME=$keys/home SIGN_IDENTITY=Kite ./build.sh
codesign --verify --strict "-R=identifier \"io.github.devp19.kite\" and $known" build/Kite.app
if strings - build/Kite.app/Contents/MacOS/Kite | grep -q "$HOME"; then echo "The app holds paths of this Mac." >&2; exit 1; fi
rm -f build/Kite.zip build/Kite.dmg
ditto -c -k --keepParent build/Kite.app build/Kite.zip    # for install.sh
uvx dmgbuild==1.6.5 -s tools/dmg/settings.py -D app=build/Kite.app -D here=tools/dmg Kite build/Kite.dmg    # for people
gh release create "v$version" build/Kite.dmg build/Kite.zip install.sh --title "Kite $version" --generate-notes --target "$(git rev-parse HEAD)"
