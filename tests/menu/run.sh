#!/bin/sh
# Opens the panel of the menu bar off screen with pretended permissions, presses what is on it, and saves pictures.
# Puts nothing in the menu bar, makes no sound and leaves the clipboard and the login items alone.
#   tests/menu/run.sh <folder for the pictures>      REDUCE=1: with Reduce Motion
set -e
cd "$(dirname "$0")/../.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
mkdir -p "$1"
swiftc -O -swift-version 6 -parse-as-library -target "$(uname -m)-apple-macos26.0" -o "$out/kite-menu-$$" \
  app/Welcome/*.swift app/App/Keys.swift app/App/Menu*.swift app/App/NamesPage.swift app/Screen/Names.swift app/App/Update.swift app/App/Home.swift app/Overlay/*.swift tests/menu/check.swift
"$out/kite-menu-$$" "$1"
