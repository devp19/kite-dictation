#!/bin/sh
# Checks that holding a talk key lasts as long as the finger does.
set -e
cd "$(dirname "$0")/../.."
out="${TMPDIR:-/tmp}/kite-keys-check"
swiftc -O -swift-version 6 -parse-as-library -o "$out" app/App/Keys.swift tests/keys/check.swift
exec "$out"
