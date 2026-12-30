#!/bin/sh
# Live two-way call test over adb, 30 seconds. Start a phone call first; wear headphones.
set -e
cd "$(dirname "$0")"
sh run.sh build
swiftc -parse-as-library -swift-version 5 -target arm64-apple-macos15 Live.swift -o build/live
[ "$1" = build ] && exit 0
adb push build/calltest.jar /data/local/tmp/airoid-calltest.jar >/dev/null
./build/live
