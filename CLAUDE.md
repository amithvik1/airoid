# Airoid

Open-source (GPL-3.0) alternative to LinkMyMac: connects an Android phone to a Mac.
A real product for strangers to install, not a personal script. "Airoid" is a working
name (close to "AirDroid"), so keep it easy to rename before public release.

The owner is new to the Bluetooth stack: explain HFP/SCO/RFCOMM concepts briefly when they come up.

## Status

Pairing and the call popup work on the realme. **Now:** dialling, contacts, mute, speaker, Mac
ringtone choice and the always-on link are built (branch `calls`); none tried on the realme yet,
nor call audio on a real call.
The popup copies macOS's iPhone call banner (owner's choice), not `docs/design/ui.html`; like it, it swipes off to the
right, leaving a small tab that brings it back.

## Audio spike result: Bluetooth call audio FAILS

Tested on macOS 27.2, Apple M5, realme Narzo 70 Pro. HFP control works (connect, incoming
call state, answer). `connectSCO` / `transferAudioToComputer` fail with `kIOReturnUnsupported`
(0xe00002c7), ringing and during an active call. Do not retry SCO on macOS 26+.

Owner's decision (2026-12-30): call audio goes over Wi-Fi through adb wireless debugging
(see Voice below). On the realme (Android API 36) the Mac hears the caller, with no noticeable delay after
late audio is dropped. Mac-to-caller works with methods 1 and 2 (`spike/calltest/run.sh ways`). Method 0
(`setCallRedirectionMode`) is accepted but **silent**, and code cannot detect that, so other
phones may need a test call to pick a method. Live two-way audio works with method 1: clear,
good delay. The app must also silence the phone's own call sound while the call is on the Mac
(the spike does not). On the realme, stream mute does nothing and volume 0 becomes 1 (still
audible on loudspeaker). `device_mute` and vendor keys do not mute it either. The helper moves the
call to the earpiece at minimum volume (near silent there; unconfirmed in the app).
Caller-hears-themselves echo (2026-12-31, realme): the helper's `setMicrophoneMute` did not hold;
the phone's own mute button did. So `CallMuter` (InCallService) presses it, which needs
`appops set dev.airoid.app MANAGE_ONGOING_CALLS allow` over adb. ColorOS refuses that unless
"Disable permission monitoring" is on in Developer options. Worked on a real call: echo barely noticeable.
Speaker echo on the Mac is removed by `EchoCanceller` (SpeexDSP, vendored in `mac/Sources/CSpeex`),
which subtracts what the Mac plays from its mic: on the MacBook's own speakers about 25 dB after a few
seconds, 8 dB in the first two (measured 2026-12-31). Speex's leftover-echo stage only runs with
its denoise flag on (noise suppression is set to 0 dB); off, the caller heard a distorted echo. Do not go back to turning the mic down while
the caller talks (the user's loudness jumped) or Apple voice processing (sounded bad, swallowed the
first words). The mic is read through `AVAudioSinkNode`: a tap delivers 100 ms lumps.
The phone helper's report for the last call is in `~/Library/Application Support/Airoid/call.log`.
The caller's voice is equalised on the Mac (`VoiceIO.clearer`): calls are often narrowband (the owner's recording,
2027-01-01) and sounded muffled.
Next to it, `levels.log` keeps mic, sent and caller loudness every 10 s of each call, for complaints
such as "it got worse after three minutes" (seen 2026-12-31, cause not found: phone stayed muted, its
route unchanged, nothing dropped on the link; mic and speaker clocks do not drift). No sound is kept.
For audio bugs, check AndroMac first. **Never place calls from the owner's phone to test.**

Reference: https://github.com/anilmetin0/AndroMac (GPL-3.0, NOTICE has attribution terms).
On macOS 26+ it carries call audio over Wi-Fi through adb (`macos/CallLine/CallLine.java`);
Bluetooth is control only there. Keep attribution if any code is reused.

## Stack

| Side    | Choice |
|---------|--------|
| Mac     | Swift, macOS 15+, menu bar item + popup **and** a full window |
| Android | Kotlin, Android 12+ (API 31; call audio on the Mac 13+), all vendors (realme is only the test phone) |

## Planes

**Control (Wi-Fi):** persistent TLS WebSocket. Mac is the server, advertised over
Bonjour/mDNS as `_openlinkmac._tcp`. Carries pairing, dialing, call state, contact search,
and later clipboard, notifications, chunked file transfer.

**Voice (Wi-Fi through adb):** during a call the Mac runs a small helper on the phone as the
adb shell user, which streams 16 kHz mono PCM both ways. Android gives call audio to the shell,
not to normal apps. The user must turn on Wireless debugging; audio needs Android 13+.

**Bluetooth Classic (HFP):** control only. Use `IOBluetooth`, never `CoreBluetooth`/BLE.

**Without Wi-Fi:** answer, hang up and dial still work over Bluetooth HFP, with voice on the
phone. Contacts and everything else need Wi-Fi.

## Pairing and trust

- First launch: Mac generates a self-signed TLS certificate and shows a QR code with its
  SHA-256 fingerprint and a one-time pairing token. The phone scans it.
- Both sides pin each other's certificate and store it long-term (Mac: a 0600 file in
  Application Support, because unsigned builds re-prompt on Keychain; phone: Android Keystore).
  Reconnect is silent: no re-login, including after reboots and app updates.
- 1 phone <-> 1 Mac.

## Android background behaviour

- `CallService` is a `connectedDevice` foreground service that runs whenever the phone is paired
  (started by the app, a `PHONE_STATE` broadcast, boot and app update), so the Mac can dial and
  read contacts with the app closed.
- Owner asked for that link (2026-12-31), replacing "no permanent notification": its notification
  is `IMPORTANCE_MIN`.
- `CompanionDeviceManager` is still unused; try it if a vendor kills the service.
- Asking the user for unrestricted battery usage is acceptable.
- Verify on the realme with the app swiped away and the screen off.

## Version 1 scope (calls)

- Incoming call popup on the Mac with caller number and name; answer, reject, hang up.
- Dial from the Mac by number or contact search.
- Audio uses the Mac's system default mic and speaker.

Added since at the owner's request: mute, ringtone choice including none, keypad tones in a call
(`CallMuter`), hold and "Sound to phone" behind an arrow on the
call banner (only mute and hang up are always shown; the owner's choice), and Recents, which the Mac records itself from the calls it sees (`recents.json`; not
the phone's call log). Contacts are merged by name, numbers matched on their last 10 digits
(`People.swift`). No speaker button: call sound follows the Mac's system output.

**File transfer** (both ways, over the control WebSocket): protocol in `FileShare.swift`, phone side in
`Files.kt`. 32 KB pieces; the Mac accepts 128 KB messages because JSON escaping can double a piece.
Mac saves to Downloads (quarantined), phone to Downloads/Airoid. Folders and resuming are not supported.

**Clipboard** goes both ways, always on a tap or click. Phone -> Mac: `Clip.kt` (Android hides the clipboard from
background apps). Mac -> phone: menu bar or the Home block (`copyToPhone`); writing it from the background is allowed.

**Notifications** are phone -> Mac (`NotificationMirror.kt`; "Notification access" is the on/off switch, and a sideloaded
app may first need "Allow restricted settings" in App info). From the Mac banner the owner can reply or clear on the phone;
Mac notifications are not sent to the phone. Calls, ongoing ones and group summaries are left out (`mirrored`).

**Text messages** are on the Mac (`SmsMirror.kt` -> `MessagesView`): the latest 200 SMS, sent when the Mac opens
Messages and again on changes, never saved. `READ_SMS` is opt-in from the phone's menu. RCS chats are not readable.
Sending from the Mac needs its own switch (`Share.REPLIES`, off by default, `SEND_SMS`). **Never send texts from the owner's phone to test.**
Google Messages and WhatsApp are optional add-ons (Settings, off by default): their own web apps in `WebChat.swift`.

**Add-ons** (`Addons.swift`, all off until switched on in Mac Settings): Photos and Phone files (`Browse.kt`; each also has a
phone switch and permission: media images, all-files access; paths are kept inside shared storage), Clipboard history (pins in
UserDefaults), automatic Mac -> phone clipboard (skips pasteboard entries marked concealed), Google Messages, WhatsApp.
New extras belong here. Pictures copy both ways through the file transfer (`"clip"`), links open on the other side
(`"open"`, http and https only; on the Mac only after a click on its banner, because any phone app can send one, and text,
pictures and files arriving from the phone get a banner too), folders go either way as a zip. File messages carry `"use"` ("clip", "wall").
Also add-ons: Media remote (`Remote.kt`, polled only while Home shows it; needs Notification access), Phone controls (DND,
wallpaper), Connect over USB (`adb -d reverse`; the phone tries 127.0.0.1 when its last address fails), Camera and sound
(scrcpy; microphone and sound feeds stop when a call starts), Quick ring, Earbud switching (Mac side `IOBluetooth` only).
Settings has a microphone picker.

**Quiet:** "Pause notifications" on the Mac, and (on by default) no banners while the phone is on Do Not Disturb
(`"dnd"` in the phone status message). Home still lists them; calls still ring.

**What is shared** is switched per feature in the phone's menu (`Share.kt`: calls, contacts, texts, notifications), and
notifications per app (all except / only these, `NotificationAppsActivity`).

**Screen mirroring** comes two ways, both in the Mac sidebar. Plain: view only over Wi-Fi, no debugging (`MirrorService.kt`
MediaProjection H.264 in binary WebSocket messages -> `ScreenMirror.swift`); Android asks the user every time.
**Advanced** is scrcpy (`brew install scrcpy`), launched by `Mirror.swift` over adb with `--no-audio` so it cannot take
call sound, and with `ADB` set so it does not restart the adb server under a call.

**Apps** (Mac sidebar): the phone sends its launcher apps with icons (`Apps.kt`, `{"type":"apps"}`); a click opens that app in its
own window with `scrcpy --new-display --start-app`, so it needs debugging. Worked by hand on the realme. The Wi-Fi mirror
follows the phone's rotation (`MirrorService.onConfigurationChanged` resizes the one virtual display).

**Themes:** both apps have System/Light/Dark and a soft accent (seven pastels or the owner's own; default pastel lime, also the icon; not the old neon).
The accent is nudged until readable (`Tint.swift` / `Look.kt`, same sums). Phone: `Look.kt` overrides the colour resources per
activity with Material's `ColorResourcesOverride`, which also adds white placeholder theme colours, so the app theme is re-applied after it.

**Menu bar** is a panel (`MenuPanel.swift`, the owner's choice): small neutral buttons with icons in the accent (the owner rejected
mixed colours), nothing tucked into a "..." menu, then apps, media, recent clipboard and notifications. "Ring Phone" (`Find.kt`) rings as an alarm for 30 s and can be stopped on either side.
Choices of a few use `Segments` (`Theme.swift`), not the system segmented control. The Files page takes Command-V.

**Mac battery** is sent to the phone (`Power.swift`, `{"type":"mac"}`) when it connects and changes.

The sidebar holds the pages and the actions (mirroring, clipboard, files). The Mac window opens on `HomeView` (phone notifications and latest calls; it must not repeat the sidebar's items); the sidebar's foot shows the phone's own name and charge.
`phoneName` stays the model code because adb matching uses it; `State.title` is what to show.

**Audio rule:** voice follows where the call was answered. Answered on Mac: Mac.
Answered on phone: phone or earbuds.

**The failure to avoid is "breaks normal phone use"**: stealing call audio or draining battery.

## Roadmap after calls

1. Automatic Mac -> phone clipboard, if the owner asks.
2. Dismissing on one side clearing the other automatically.

## Constraints

- No root, no Shizuku. adb (wireless debugging) is used only for call audio, because nothing else works, and screen mirroring.
- Distribution: GitHub APK / F-Droid, not Google Play (so call log permission is usable).
- No paid Apple Developer account and none planned: Mac builds are unsigned/un-notarized,
  so the README must explain the Gatekeeper override or building from source.

## Layout

One repo, rooted here: `mac/` and `android/` (create when first needed).

## Releases

Website: `index.html` and `site/` at the root (GitHub Pages, `main`). Its download links and stable asset names
`Airoid-mac.dmg` (`sh mac/build-app.sh dmg`) and `Airoid-android.apk` go to the latest release. The APK is signed with `~/.android/airoid-release.jks`
(outside the repo; losing it means nobody can update). Bump `versionName`, `versionCode` and `Info.plist` together.

## Commands

- Bluetooth spike: `sh spike/run.sh` (log: `spike/build/spike.log`)
- Call audio test: `sh spike/calltest/run.sh` during a phone call (phone on `adb`)
- Mac: `cd mac && swift build && swift test`; app bundle: `sh mac/build-app.sh open`
- If the phone never finds the Mac: allow Airoid in System Settings > Privacy & Security >
  Local Network (macOS silently hides the announcement; a rebuild may need it again)
- On the owner's Wi-Fi the phone's broadcasts do not reach the Mac (mDNS and ARP fail) until the
  Mac sends to the phone, so the Mac nudges the phone's last address and listens on port 47653.
- Phone logs: `adb logcat -s Airoid`
- UI: Mac is graphite in the dark, paper in the light, with a translucent sidebar, flat surfaces, no gradients, one accent for selection and primary actions,
  green only to call, no scroll bars (owner rejected both the stock macOS look and black-with-gradients; 2027-01-01).
  The call banner copies macOS's own. Tokens: `Theme.swift`. The phone uses Material 3 (Material Components) with a side menu.
- Android: `cd android && ./gradlew testDebugUnitTest assembleDebug` (needs `local.properties` with `sdk.dir`)

## Git

Commit locally. **Never push**: the owner pushes to GitHub manually.
