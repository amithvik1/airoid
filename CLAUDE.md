# Airoid

Open-source (GPL-3.0) alternative to LinkMyMac: connects an Android phone to a Mac.
A real product for strangers to install, not a personal script. "Airoid" is a working
name (close to "AirDroid"), so keep it easy to rename before public release.

The owner is new to the Bluetooth stack: explain HFP/SCO/RFCOMM concepts briefly when they come up.

## Status

Empty Mac and Android skeletons build. The audio spike is done (below); **next: choose the call audio path**. Do not build app features before it passes or fails.

## Audio spike result: Bluetooth call audio FAILS

Tested on macOS 27.2, Apple M5, realme Narzo 70 Pro. HFP control works (connect, incoming
call state, answer). `connectSCO` / `transferAudioToComputer` fail with `kIOReturnUnsupported`
(0xe00002c7), ringing and during an active call. Do not retry SCO on macOS 26+.

The voice plane below is therefore **not buildable on macOS 26+**. The replacement is the
owner's decision and is still open.

Reference: https://github.com/anilmetin0/AndroMac (GPL-3.0, NOTICE has attribution terms).
On macOS 26+ it carries call audio over Wi-Fi through adb (`macos/CallLine/CallLine.java`);
Bluetooth is control only there. Keep attribution if any code is reused.

## Stack

| Side    | Choice |
|---------|--------|
| Mac     | Swift, macOS 15+, menu bar item + popup **and** a full window |
| Android | Kotlin, Android 12+ (API 31), all vendors (realme is only the test phone) |

## Planes

**Control (Wi-Fi):** persistent TLS WebSocket. Mac is the server, advertised over
Bonjour/mDNS as `_openlinkmac._tcp`. Carries pairing, dialing, call state, contact search,
and later clipboard, notifications, chunked file transfer.

**Voice (Bluetooth Classic):** Mac = Hands-Free unit, Android = Audio Gateway.
- Use `IOBluetooth`. **Never `CoreBluetooth`/BLE for voice.**
- Android's own OS is the Audio Gateway, so the app should need no Bluetooth audio code.
- Swift imports `IOBluetooth` directly; add a C/ObjC bridging header only if something is not exposed.

**Without Wi-Fi:** answer, hang up and dial still work over Bluetooth HFP.
Contacts and everything else need Wi-Fi.

## Pairing and trust

- First launch: Mac generates a self-signed TLS certificate and shows a QR code with its
  SHA-256 fingerprint and a one-time pairing token. The phone scans it.
- Both sides pin each other's certificate and store it long-term (Keychain / Android Keystore).
  Reconnect is silent: no re-login, including after reboots and app updates.
- 1 phone <-> 1 Mac.

## Android background behaviour

- Register the Mac through `CompanionDeviceManager` and use `CompanionDeviceService`
  presence, so Android keeps the app bound while the Mac is connected over Bluetooth.
- **No permanent notification.** Show a foreground notification only during a call, then remove it.
- Accepted: Mac out of Bluetooth range or Bluetooth off means the app is not connected,
  even on the same Wi-Fi.
- Asking the user for unrestricted battery usage is acceptable.
- Binding does not guarantee the process survives: verify on the realme.

## Version 1 scope (calls)

- Incoming call popup on the Mac with caller number and name; answer, reject, hang up.
- Dial from the Mac by number or contact search.
- Audio uses the Mac's system default mic and speaker.

Not in v1: mute, keypad (DTMF), hold, call history, mic/speaker picker, Mac<->phone audio switch button.

**Audio rule:** voice follows where the call was answered. Answered on Mac: Mac.
Answered on phone: phone or earbuds.

**The failure to avoid is "breaks normal phone use"**: stealing call audio or draining battery.

## Roadmap after calls

1. Clipboard sync (Mac -> phone automatic; phone -> Mac needs a tap, because Android 10+
   blocks background clipboard reads).
2. Notifications, chunked file transfer (order not decided).

## Constraints

- No root, no Shizuku. USB debugging features only later, and only if truly necessary.
- Distribution: GitHub APK / F-Droid, not Google Play (so call log permission is usable).
- No paid Apple Developer account and none planned: Mac builds are unsigned/un-notarized,
  so the README must explain the Gatekeeper override or building from source.

## Layout

One repo, rooted here: `mac/` and `android/` (create when first needed).

## Commands

- Audio spike: `sh spike/run.sh` (log: `spike/build/spike.log`)
- Mac: `cd mac && swift build` (`swift run` to launch)
- Android: `cd android && ./gradlew assembleDebug` (needs `local.properties` with `sdk.dir`)

## Git

Commit locally. **Never push**: the owner pushes to GitHub manually.
