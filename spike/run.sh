#!/bin/sh
# Build and launch the audio spike; log goes to spike/build/spike.log
set -e
cd "$(dirname "$0")"
app=build/AiroidSpike.app
mkdir -p $app/Contents/MacOS
cp Info.plist $app/Contents/
swiftc -parse-as-library -swift-version 5 -target arm64-apple-macos15 Spike.swift -o $app/Contents/MacOS/AiroidSpike
codesign -f -s - $app
open --stdout "$PWD/build/spike.log" --stderr "$PWD/build/spike.log" $app
