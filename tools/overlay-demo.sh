#!/bin/sh
# Plays a scripted session on the real Stage, prints frame statistics and exits.
#   tools/overlay-demo.sh            watch it
#   SHOTS=dir tools/overlay-demo.sh  also save each of our windows (never the desktop) at key moments
#   DARK=1, REDUCE=1             dark mode, Reduce Motion
set -e
cd "$(dirname "$0")/.."
out="${TMPDIR:-/tmp}/kite-stage-demo"
swiftc -O -swift-version 6 -parse-as-library -o "$out" \
    app/Overlay/*.swift tools/overlay-demo.swift
exec "$out"
