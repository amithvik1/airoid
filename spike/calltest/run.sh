#!/bin/sh
# Call audio test over adb. Start a phone call first, then: sh spike/calltest/run.sh
# `sh spike/calltest/run.sh build` only compiles.
# `sh spike/calltest/run.sh quiet` tries ways to silence the phone's own earpiece during a call.
# `sh spike/calltest/run.sh ways` says a different number to the caller with each of the three methods.
set -e
cd "$(dirname "$0")"
sdk=${ANDROID_HOME:-$HOME/Library/Android/sdk}
jar=$sdk/platforms/android-34/android.jar

rm -rf build && mkdir -p build/classes
javac --release 17 -nowarn -cp "$jar" -d build/classes CallTest.java
"$sdk/build-tools/34.0.0/d8" --min-api 31 --lib "$jar" --output build/calltest.jar build/classes/*.class
[ "$1" = build ] && exit 0

if [ "$1" = quiet ]; then
    adb push build/calltest.jar /data/local/tmp/airoid-calltest.jar >/dev/null
    echo "Keep the other person talking and hold this phone to your ear."
    adb shell -T CLASSPATH=/data/local/tmp/airoid-calltest.jar app_process / CallTest quiet </dev/null
    exit 0
fi

# readframes: the sentence without the wav header
speak() {
    say -o build/say.wav --data-format=LEI16@16000 "$1"
    python3 -I -c 'import sys,wave; sys.stdout.buffer.write(wave.open(sys.argv[1]).readframes(10**7))' build/say.wav > build/say.pcm
}

if [ "$1" = ways ]; then
    adb push build/calltest.jar /data/local/tmp/airoid-calltest.jar >/dev/null
    n=0
    for word in one two three; do
        speak "This is method $word. Method $word. Method $word."
        echo "Method $word: ask the other person what they hear."
        adb shell -T CLASSPATH=/data/local/tmp/airoid-calltest.jar app_process / CallTest way$n < build/say.pcm > /dev/null
        n=$((n + 1))
    done
    exit 0
fi

speak "Airoid test. If you can hear this sentence, the Mac can talk to you. Airoid test."

adb push build/calltest.jar /data/local/tmp/airoid-calltest.jar >/dev/null
echo "Running for about 10 seconds. Keep talking on the OTHER phone."
adb shell -T CLASSPATH=/data/local/tmp/airoid-calltest.jar app_process / CallTest < build/say.pcm > build/caller.pcm

[ -s build/caller.pcm ] || { echo "No caller audio captured."; exit 1; }
python3 -I -c 'import sys,wave; w=wave.open(sys.argv[2],"wb"); w.setnchannels(1); w.setsampwidth(2); w.setframerate(16000); w.writeframes(open(sys.argv[1],"rb").read())' build/caller.pcm build/caller.wav
echo "Playing what the caller said:"
afplay build/caller.wav
