#!/bin/sh
# Checks app/Screen/Context.swift on a transparent, off-screen window of its own and, with --apps, on the apps that are open.
# Of those it prints counts and timings, never what they show, and changes nothing in them.
set -e
cd "$(dirname "$0")/../.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
rustc --edition 2024 -O --crate-type staticlib -A dead_code -o "$out/libterms.a" tests/screen/shim.rs
echo '#include <stdbool.h>
bool kite_ordinary(const char *word);' > "$out/shim.h"
swiftc -O -swift-version 6 -parse-as-library -import-objc-header "$out/shim.h" -o "$out/check" \
  tests/screen/check.swift app/Screen/Context.swift app/Screen/Eyes.swift app/Welcome/Permissions.swift "$out/libterms.a"
"$out/check" "$@"
