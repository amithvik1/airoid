# Airoid

**[Website and downloads: amithvik1.github.io/airoid](https://amithvik1.github.io/airoid/)**

Use your Android phone from your Mac: calls, texts, notifications, files, clipboard and screen.
An open-source (GPL-3.0) alternative to LinkMyMac. Everything goes directly between your two devices. There is no account and no server.

> **Early software.** It is developed against one phone (realme Narzo 70 Pro, Android 16) and one Mac (Apple M5, macOS 27.2).
> Several features have only been built and unit-tested, not yet tried between real devices. Expect rough edges, and please report them.

"Airoid" is a working name and may change.

## Features

### Calls
- Incoming call banner with the caller's name and number: answer, decline, hang up
- Dial from the Mac by number or contact search
- Talk and listen on the Mac over Wi-Fi, with echo cancellation
- Mute, hold, keypad tones, and moving the sound back to the phone
- Microphone picker, and a choice of ringtone (or none)
- Contacts, and recent calls recorded by the Mac

### Notifications and messages
- Phone notifications as Mac notifications, with reply and clear
- Per-app allow list or block list
- Pause on the Mac, and silence while the phone is on Do Not Disturb
- Read your SMS, and (if you switch it on) reply to them

### Screen and apps
- View the phone's screen over Wi-Fi, no debugging needed
- Control it with mouse and keyboard through [scrcpy](https://github.com/Genymobile/scrcpy)
- Open any phone app in its own Mac window

### Files and clipboard
- Send files both ways; drop them on the Mac window or use Android's share sheet
- Send folders either way (they arrive as a zip)
- Copy text and pictures between devices
- Send a link to the other device

### Connection and looks
- Pair once by scanning a QR code; reconnects by itself
- Phone battery on the Mac, Mac battery on the phone
- Light, dark or system appearance, pastel colours or your own

### Add-ons (off until you switch them on, in Settings on the Mac)

| Add-on | What it does | Also needs |
|---|---|---|
| Photos | Browse the phone's pictures and save them | **Photos** on the phone |
| Phone files | Browse the phone's storage and download from it | **Phone storage** on the phone (all-files access) |
| Clipboard history | Recent copied text with pins, Option-Command-V | |
| Automatic clipboard to phone | Copy on the Mac, paste on the phone | |
| Media remote | Play, pause and skip from the Mac | Notification access; **Media controls** on the phone |
| Phone controls | Do Not Disturb and wallpaper from the Mac | **Phone controls** on the phone |
| Connect over USB | Works over a cable without shared Wi-Fi | USB debugging |
| Camera and sound | Phone camera in a window, phone mic or sound on the Mac | Debugging |
| Quick ring | Floating button for dropping files and quick actions | |
| Earbud switching | Connect your headphones to the Mac, or let them go | |
| Google Messages, WhatsApp | Their web apps as tabs in Messages | Your own sign-in |

## Requirements

- macOS 15 or later
- Android 12 or later (call sound on the Mac needs Android 13)
- Both on the same Wi-Fi network (or a USB cable, with the add-on)

Some features also need Android's developer tools on the Mac:

| For | Needs |
|---|---|
| Call sound | `adb`, and USB or Wireless debugging on the phone |
| Screen control, app windows, camera and sound | `adb`, debugging, and `scrcpy` |

```sh
brew install android-platform-tools scrcpy
```

## Install

Download both apps from the [website](https://amithvik1.github.io/airoid/) or the
[latest release](https://github.com/amithvik1/airoid/releases/latest). The Mac build is for Apple silicon and is not notarised: after opening it once,
choose **Open Anyway** in System Settings > Privacy & Security.

### Build from source

You need Xcode (Swift 6), JDK 17, and the Android SDK with platform 34 and build-tools 34.0.0.

```sh
git clone https://github.com/amithvik1/airoid.git
cd airoid
```

**Mac app**

```sh
sh mac/build-app.sh install      # builds, copies to /Applications and opens it
```

The script expects the Android SDK in `~/Library/Android/sdk`; set `ANDROID_HOME` if yours is elsewhere.
It is not notarised (there is no paid Apple developer account behind it). If you copy a build from another Mac and macOS blocks it,
open **System Settings > Privacy & Security** and choose **Open Anyway**.

**Android app**

```sh
cd android
echo "sdk.dir=$HOME/Library/Android/sdk" > local.properties
./gradlew assembleDebug
adb install -r app/build/outputs/apk/debug/app-debug.apk
```

## First run

1. Open Airoid on the Mac. It shows a QR code.
2. Open Airoid on the phone and scan it.
3. On the Mac, allow **Microphone**, **Local Network** and **Notifications** when asked.
4. On the phone, allow calls, notifications and unrestricted battery use, then switch on what you want to share in the side menu.
5. For call sound, turn on **Developer options > Wireless debugging** and connect the Mac once:
   `adb pair <ip>:<port>`, then `adb connect <ip>:<port>`, with the values the phone shows.

## Troubleshooting

- **The phone never finds the Mac:** allow Airoid in System Settings > Privacy & Security > Local Network. A rebuilt app may need it again.
- **Caller hears themselves:** on some phones (ColorOS, realme UI) you must also switch on **Disable permission monitoring** in
  Developer options, so Airoid can mute the phone's microphone during calls.
- **No "share screen" prompt or link notification:** allow notifications for Airoid on the phone.
- **A sideloaded app cannot get a permission:** open the app's info page and choose **Allow restricted settings**.

## Limits

- Call audio cannot use Bluetooth: macOS 26 and later refuse the audio channel. It goes over Wi-Fi instead.
- Call sound has only been confirmed on one phone. Other phones may need a different method.
- Automatic clipboard works only from Mac to phone, because Android hides the clipboard from background apps.
- Only SMS is readable; RCS chats and picture messages are not.
- Interrupted file transfers start again from the beginning.
- No system-wide webcam or microphone, no iPad app, and one phone pairs with one Mac.

## Privacy and security

- The connection is TLS, and each side pins the other's certificate at pairing.
- Nothing is sent to any server of ours, because there is none. The optional Google Messages and WhatsApp tabs connect to those services.
- Every kind of sharing has its own switch on the phone. Sensitive ones (sending texts, photos, storage, phone controls) start off.
- USB and Wireless debugging give a computer wide access to your phone. Only authorise Macs you trust, and turn it off when you don't need it.

## Development

```sh
cd mac && swift build && swift test
cd android && ./gradlew testDebugUnitTest assembleDebug
```

- `mac/` Swift app: `Sources/AiroidCore` (connection, files, audio) and `Sources/Airoid` (interface)
- `android/` Kotlin app
- `spike/` experiments, including the phone helper that carries call sound (the Mac build uses it)

## Licence

GPL-3.0.

## Credits

Airoid owes its way of carrying call audio over adb to [AndroMac](https://github.com/anilmetin0/AndroMac) by
[anilmetin0](https://github.com/anilmetin0) (GPL-3.0). Thank you.

Also used: [SpeexDSP](https://www.speex.org) for echo cancellation (BSD licence, in `mac/Sources/CSpeex`) and
[scrcpy](https://github.com/Genymobile/scrcpy) for screen control.
