# SimplePTZ for iPhone

SimplePTZ connects directly to cameras on your local network. You can save multiple cameras in one list, mix HiSilicon (including the JAIOT Y03-W) and SMTAV models, and switch which camera receives pan, tilt, zoom, and focus commands. Live H.264 preview over HTTP is available for HiSilicon only. No CocoaPods, FFmpeg, or transcoding server is required. The app does not play arbitrary RTSP streams.

## Run on your iPhone

1. Open [SimplePTZ.xcodeproj](./SimplePTZ/SimplePTZ.xcodeproj) in Xcode 27.
2. In the **SimplePTZ** target's **Signing & Capabilities**, select your team. A free Apple Account signed into Xcode can provide a **Personal Team** for testing on your own phone.
3. Connect and select your iPhone (iOS 17 or later), enable Developer Mode if prompted, and press **Cmd+R**.
4. Put the iPhone on the cameras' Wi-Fi network. In the app, open **Camera Settings** to edit an existing camera or add one with **+**. Enter its name, protocol, host, HTTP port, and credentials. Swipe a camera row to delete it.
5. Use the **Camera** picker to switch cameras. Tap **Start Preview** for a HiSilicon camera. Allow Local Network access when prompted.

An existing single-camera setup appears as **Camera 1** and keeps its settings and password. The defaults are HTTP port `80`, HiSilicon stream path `/livestream/11`, username `admin`, and a blank password. Passwords are stored separately in Keychain. Camera requests use Basic authentication over unencrypted HTTP; use the app only on a trusted LAN.

## Build without signing

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -project SimplePTZ/SimplePTZ.xcodeproj -scheme SimplePTZ \
  -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```
