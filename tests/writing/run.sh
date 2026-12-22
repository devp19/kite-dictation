#!/bin/sh
# tests/writing/run.sh <folder with the model> [tune|check|all]   Needs Node and what build.sh needs.
set -e
models=$(cd "${1:?folder with the model}" && pwd)
cd "$(dirname "$0")/../.."
cargo build --release --example eval
node tests/writing/write.mjs target/release/examples/eval "$models" "${2:-all}"
