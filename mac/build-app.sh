#!/bin/sh
# Builds mac/build/Airoid.app (ad-hoc signed). `sh mac/build-app.sh open` also launches it.
set -e
cd "$(dirname "$0")"
swift build -c release
app=build/Airoid.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/"
cp Resources/Airoid.icns "$app/Contents/Resources/"
cp "$(swift build -c release --show-bin-path)/Airoid" "$app/Contents/MacOS/"
codesign -f -s - "$app"
if [ "$1" = open ]; then open "$app"; fi
