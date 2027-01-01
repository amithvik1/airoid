#!/bin/sh
# Builds mac/build/Airoid.app (ad-hoc signed). `sh mac/build-app.sh open` also launches it;
# `install` moves it to /Applications and launches it from there; `dmg` packs it into build/Airoid-mac.dmg.
set -e
cd "$(dirname "$0")"
swift build -c release
app=build/Airoid.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/"
cp Resources/Airoid.icns "$app/Contents/Resources/"
cp Sources/CSpeex/COPYING "$app/Contents/Resources/SpeexDSP-LICENSE.txt"  # its BSD licence asks for this
cp ../LICENSE "$app/Contents/Resources/"
# shortcut: the phone helper still lives with the audio test; give it its own folder before release.
sh ../spike/calltest/run.sh build
cp ../spike/calltest/build/calltest.jar "$app/Contents/Resources/"
cp "$(swift build -c release --show-bin-path)/Airoid" "$app/Contents/MacOS/"
codesign -f -s - "$app"
if [ "$1" = open ]; then open "$app"; fi
if [ "$1" = dmg ]; then
    rm -rf build/dmg && mkdir build/dmg
    cp -R "$app" build/dmg/
    ln -s /Applications build/dmg/Applications  # to drag the app onto
    hdiutil create -quiet -ov -volname Airoid -srcfolder build/dmg -format UDZO build/Airoid-mac.dmg
    rm -rf build/dmg
fi
if [ "$1" = install ]; then
    rm -rf /Applications/Airoid.app
    mv "$app" /Applications/
    open /Applications/Airoid.app
fi
