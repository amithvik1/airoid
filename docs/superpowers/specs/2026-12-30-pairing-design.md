# Slice 1: pair the phone with the Mac and stay connected

Status: approved 2026-12-30, built without a separate plan.

## Goal
Scan a QR code once; afterwards the phone reconnects to the Mac silently. Both apps show
"Connected". No calls yet. Needed whatever happens with call audio.

## Flow
1. Mac creates its certificate on first launch and listens (TLS + WebSocket), advertised as
   `_openlinkmac._tcp`.
2. Mac window shows a QR code: certificate SHA-256 + one-time token.
3. Phone creates its own certificate (Android Keystore), scans, finds the Mac by mDNS,
   accepts only that fingerprint, and sends the token.
4. Mac stores the phone's fingerprint and discards the token. Later connections are accepted
   only from the two stored fingerprints.

## Approach
- Mac: Network.framework (TLS and WebSocket built in), CoreImage for the QR, `/usr/bin/openssl`
  for the certificate. No dependencies.
- Android: `NsdManager`, Keystore, OkHttp (WebSocket), zxing-android-embedded (QR scanning,
  works without Google services, so F-Droid is fine). Two dependencies.
- Rejected: own framing over a raw TLS socket (no OkHttp, but more code to get wrong);
  Google code scanner (needs Play services).

## Decided
The Mac's private key: the brief says Keychain, but unsigned builds make Keychain prompt again
after every update. Chosen: a file readable only by the user (0600) in Application Support.

## Not in this slice
CompanionDeviceManager, background reconnect after reboot, calls, contacts.

## Done when
Pairing works on the realme; killing and reopening either app reconnects without a QR code;
a wrong token or unknown certificate is refused (tested on the Mac side).
