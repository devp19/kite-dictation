#!/bin/sh
# Scores core/src/terms.rs on cases.tsv. run.sh [tune|held|fresh|all] [-v] [speed] [prose=file]
set -e
cd "$(dirname "$0")/../.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
rustc --edition 2024 -O -A dead_code -o "$out/check" tests/spelling/check.rs
"$out/check" tests/spelling/cases.tsv "$@"
