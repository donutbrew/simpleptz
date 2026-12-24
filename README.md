# SimplePTZ for iPhone

SimplePTZ connects directly to the JAIOT Y03-W over your local network. It plays the camera's HiSilicon H.264 stream over HTTP and sends pan, tilt, zoom, and focus commands to the camera. No CocoaPods, FFmpeg, or transcoding server is required. The app does not play arbitrary RTSP streams.

## Run on your iPhone

1. Open [SimplePTZ.xcodeproj](./SimplePTZ/SimplePTZ.xcodeproj) in Xcode 27.
2. In the **SimplePTZ** target's **Signing & Capabilities**, select your team. A free Apple Account signed into Xcode can provide a **Personal Team** for testing on your own phone.
3. Connect and select your iPhone (iOS 17 or later), enable Developer Mode if prompted, and press **Cmd+R**.
4. Put the iPhone on the camera's Wi-Fi network. In the app, check **Camera Settings** and tap **Start Preview**. Allow Local Network access when prompted.

The defaults are HTTP port `80`, path `/livestream/11`, username `admin`, and a blank password. If the address changed, update **Camera host**. The password is stored in Keychain. The camera expects Basic authentication over unencrypted HTTP; use it only on a trusted LAN.

## Build without signing

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -project SimplePTZ/SimplePTZ.xcodeproj -scheme SimplePTZ \
  -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```
