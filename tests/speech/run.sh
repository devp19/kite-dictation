#!/bin/sh
# Plays recordings of people into Ears, never the microphone, and prints the word error rate per set.
# tests/speech/run.sh <recordings dir> [speed, 20 by default; 1 for honest timing] [set,set] [clips per set]
# With MODELS=<model folder>: as Kite types it. Without: what macOS hears, which is what shows while you talk.
#
# Needs uv, Xcode 26 command line tools and 1.5 GB of recordings, which are not part of Kite. In <recordings dir>:
#   ls-clean/, ls-other/   test-clean.tar.gz and test-other.tar.gz from https://www.openslr.org/12, unpacked (CC BY 4.0)
#   ami/test0.parquet      huggingface.co/datasets/edinburghcstr/ami, 46f28f2, ihm/test-00000-of-00004.parquet (CC BY 4.0)
#   edacc/test4.parquet    huggingface.co/datasets/edinburghcstr/edacc, d9ae7bd, data/test-00004-of-00010-806407c9bc68112a.parquet
#   ctxe22/test.parquet    huggingface.co/datasets/argmaxinc/contextual-earnings22, 59d7f94, data/test-00000-of-00001.parquet
# The say-jargon set is made here with the Mac's own voices. It tells about names, not about how people are understood.
set -e
from=$(cd "$1" && pwd)
cd "$(dirname "$0")/../.."
python="uv run --quiet --no-project --python 3.12 --with pyarrow,soundfile,soxr,jiwer,whisper-normalizer python"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
[ -f "$from/sets/sets.jsonl" ] || $python tests/speech/make-sets.py "$from" "$from/sets"
cargo build --release -q -p kite-core --lib
swiftc -O -swift-version 6 -parse-as-library -target arm64-apple-macos26.0 -import-objc-header app/kite.h -o "$out/play" tests/speech/play.swift app/Speech/*.swift app/Welcome/Permissions.swift \
  target/release/libkite.a -lc++ -framework Accelerate -framework Metal -framework MetalKit -Xlinker -dead_strip
"$out/play" "$from/sets/sets.jsonl" "${2:-20}" ${3:+"$3"} ${4:+"$4"} > "$out/ears.jsonl"
$python tests/speech/score.py "$from/sets/sets.jsonl" "$out/ears.jsonl"
