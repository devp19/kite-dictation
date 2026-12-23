#!/bin/sh
# Dictates recordings into the real app and model, without microphone, keyboard, speakers or clipboard.
# tests/dictation/run.sh <models dir>
set -e
cd "$(dirname "$0")/../.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
tab=$(printf '\t')
say -o "$out/short.aiff" "Um, hi Maria, can we move lunch to Thursday, no wait, Friday at one?"
say -o "$out/ask.aiff" "What is the capital of France?"
say -o "$out/edit.aiff" "Kite, make this friendlier."
say -o "$out/names.aiff" "Can you ask Grok Bot why the Supabase migration failed?"
say -v Moira -o "$out/hard.aiff" "Siobhán and Saoirse are looking at the numbers with Joaquín this afternoon."
say -o "$out/list.aiff" "I want the following deliverables, like, number one, do the landing page, number two, fix the login, number three, write the docs."
say -o "$out/long.aiff" "So I wanted to walk you through what happened on Tuesday. The first thing we noticed was that the page took nine seconds to load. \
Maria looked into it and it turned out the images were never compressed. She fixed that before lunch. Then we saw a second problem with the payment form. \
If you typed a postcode with a space in it, the form just refused it. Nobody in London could buy anything for two hours. Omar wrote a patch and we shipped it at ten past three. \
After that the numbers looked a lot better, and we had around four hundred orders by the evening. My question is whether we should review this or just move on. \
I think a review is worth it, because the same thing happened in March. Back then it was the search page, and nobody wrote anything down. \
The next topic is the office. The new place is on the third floor and it has two meeting rooms instead of four. The movers come on the twentieth. \
Please do not leave plants on the windowsill, they broke three of them last time."
{ echo "$out/short.aiff${tab}${tab}${tab}Friday${tab}!Thursday${tab}!wait"; echo "$out/ask.aiff${tab}${tab}${tab}capital of France?"
  echo "$out/list.aiff${tab}${tab}${tab}1. ${tab}2. ${tab}3. ${tab}!umber"
  echo "$out/names.aiff${tab}${tab}Grok Bot|Supabase|Kubernetes|Siobhán${tab}Grok Bot${tab}Supabase"
  echo "$out/hard.aiff${tab}${tab}Kubernetes|Saoirse|Wojciech|Siobhán|Joaquín|Nguyễn${tab}Siobhán${tab}Saoirse${tab}Joaquín${tab}looking at the numbers"
  echo "$out/edit.aiff${tab}Send me the report today.${tab}${tab}report${tab}!Send me the report today.${tab}!friendlier"; echo "$out/long.aiff${tab}${tab}${tab}images were never compressed${tab}by the evening${tab}windowsill"; } > "$out/cases.tsv"
swiftc -O -swift-version 6 -parse-as-library -target arm64-apple-macos26.0 -import-objc-header app/kite.h -o "$out/check" tests/dictation/check.swift \
  $(ls app/*/*.swift | grep -v -E "/(Main|Hands|Context|Eyes)\.swift") target/release/libkite.a -lc++ -framework Accelerate -framework Metal -framework MetalKit -Xlinker -dead_strip
"$out/check" "$1" "$out/cases.tsv"
