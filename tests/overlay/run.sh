#!/bin/sh
# Checks that Kite fits her picture in every pose. Opens no window.
set -e
cd "$(dirname "$0")/../.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
swiftc -O -swift-version 6 -parse-as-library -o "$out/check" tests/overlay/check.swift app/Overlay/Sprite.swift
"$out/check"
