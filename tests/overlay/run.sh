#!/bin/sh
# Checks that Kite fits her picture in every pose, and that she comes up on the desktop in front. Nothing is seen on screen.
set -e
cd "$(dirname "$0")/../.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
swiftc -O -swift-version 6 -parse-as-library -o "$out/check" tests/overlay/check.swift app/Overlay/Sprite.swift
"$out/check"
swiftc -O -swift-version 6 -parse-as-library -o "$out/desktops" tests/overlay/desktops.swift app/Overlay/*.swift
"$out/desktops"
