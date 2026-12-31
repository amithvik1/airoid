# Slice 2: incoming call popup on the Mac

Scope: popup with name and number; Answer, Decline, Hang up. Voice stays on the phone.
Next slices: call audio over adb, then dialling and contact search.

- Phone -> Mac: `{"type":"call","state":"ringing|active|idle","name":"","number":""}`
- Mac -> phone: `{"type":"answer"}`, `{"type":"end"}`
- A call answered on the phone closes the Mac popup.
- Phone wakes through a `PHONE_STATE` manifest receiver, then a foreground service holds the
  connection until the call ends. The only notification is during the call.
- Not used yet: `CompanionDeviceManager`. Add it if the receiver proves unreliable on a vendor.
- The phone also tries the Mac's last address, in case mDNS is slow with the screen off.
