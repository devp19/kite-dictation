#!/bin/sh
# Shows the first run with pretended permissions and a drawn System Settings, off screen, and saves pictures of
# our own windows only. Asks macOS for nothing and opens nothing.
#   tests/welcome/run.sh <folder for the pictures>      REDUCE=1: with Reduce Motion
set -e
cd "$(dirname "$0")/../.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
mkdir -p "$1"
swiftc -O -swift-version 6 -parse-as-library -target "$(uname -m)-apple-macos26.0" -o "$out/demo" \
  app/Welcome/*.swift app/App/Keys.swift app/Overlay/*.swift tests/welcome/check.swift
"$out/demo" "$1"
