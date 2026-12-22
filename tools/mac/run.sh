#!/bin/sh
# Renders the laptop pictures for the website into site/mac: tools/mac/run.sh [open,keys,wallpaper] [draft]
# Needs Blender 4.5 (BLENDER), cwebp, and the folder with Inter's .ttf files (INTER, from github.com/rsms/inter).
set -e
cd "$(dirname "$0")/../.."
exec nice -n 15 "${BLENDER:-blender}" -b --factory-startup --python-exit-code 1 -P tools/mac/mac.py -- \
  "${OUT:-$PWD/site/mac}" "${WORK:-/tmp/kite-mac}" "${INTER:?Set INTER to the folder with Inter-Medium.ttf}" "${1:-open,keys,wallpaper}" $2
