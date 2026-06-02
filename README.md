# QCode Scanning Gun App

English version first. For Chinese, see [README.zh.md](README.zh.md).

LAN barcode scanner / receiver app built with Flutter.

The app has two roles:

- `scanner`: Android camera mode. It scans 1D barcodes or QR codes and sends the decoded text over the local network.
- `receiver`: Linux / Windows desktop mode. It receives scan payloads over HTTP, copies the text to clipboard, and tries to paste it into the focused app.

## Features

- UDP LAN discovery for peers on the same subnet.
- HTTP delivery of scan payloads.
- Automatic receiver selection on the scanner side.
- Manual send button on Android, sized like a capture button.
- Desktop receiver mode with clipboard plus paste shortcut fallback.

## Current network ports

- Discovery: UDP `44555`
- Receiver HTTP: TCP `47222`

If `47222` is occupied, the receiver falls back to an ephemeral port and advertises the real bound port.

## Requirements

- Flutter SDK managed by FVM.
- Android device on the same LAN as the desktop receiver.
- Camera permission on Android.
- On Linux, a desktop session capable of showing the Flutter window.

## Run

Use FVM for all Flutter commands:

```bash
fvm flutter pub get
fvm flutter run -d linux
fvm flutter run -d <android-device-id>
```

If you want to check connected devices:

```bash
fvm flutter devices
```

## How to use

1. Start the desktop app on Linux or Windows.
2. Keep the desktop app in `receiver` mode.
3. Start the Android app in `scanner` mode.
4. Wait for discovery to find the receiver.
5. Point the camera at a barcode or QR code.
6. Press the large send button to transmit the decoded text.

## Troubleshooting

- If the receiver does not appear on Android, confirm both devices are on the same LAN and that the desktop app is still running.
- If sending works but nothing is pasted on the desktop, check whether another app currently owns focus.
- If Android build fails after changing Flutter versions, clear generated artifacts and rebuild with the matching FVM SDK.
- If Linux or Windows layout changes, make sure the platform runner files under `android/`, `linux/`, and `windows/` are still generated from the current Flutter toolchain.

## Implementation notes

- Linux receiver startup avoids blocking the UI and binds the real port before advertising it.
- Discovery packets include the receiver host and bound port.
- Android acquires a Wi-Fi multicast lock so LAN discovery packets are not dropped by the device.
- The scanner UI keeps the manual send button below the camera preview so it does not cover the viewfinder.
