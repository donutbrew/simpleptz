# SimplePTZ iOS

Native iOS app for RTSP camera control — direct connection, no server required.

## Overview

SimplePTZ iOS is a Swift/SwiftUI application that connects directly to PTZ cameras via RTSP protocol. All video decoding happens on-device using iOS hardware acceleration.

**Supported:** JAIOT Y03-W (HiSilicon chipset) or any camera with RTSP streaming.

## Features

- ✅ **Direct RTSP Connection** — No server transcoding needed
- ✅ **Live H.264 Video** — Hardware-accelerated decoding
- ✅ **Pan/Tilt/Zoom Controls** — 8-way directional control + zoom slider
- ✅ **Focus Adjustment** — Manual focus slider
- ✅ **Camera Settings** — Persistent IP/username/password config
- ✅ **Dark Mode UI** — Native iOS design
- ✅ **Local Network Only** — All communication stays on LAN

## Quick Start

### Prerequisites
- Xcode 14+ (with iOS 14+ SDK)
- CocoaPods
- Mac with Command Line Tools

### Setup

1. **Create Xcode Project**
   ```bash
   cd /path/to/simpleptz
   ```
   - In Xcode: File → New → Project → iOS App
   - Product Name: `SimplePTZ`
   - Language: Swift, Interface: SwiftUI
   - Save location: `/path/to/simpleptz` (same folder as Podfile)

2. **Install Dependencies**
   ```bash
   pod install
   ```
   This installs `ffmpeg-kit-ios` for RTSP support.

3. **Configure Bridging Header**
   - In Xcode: Project → SimplePTZ target → Build Settings
   - Search "Bridging Header"
   - Set to: `SimplePTZ-Bridging-Header.h`

4. **Add Swift Files to Xcode**
   - Drag these files into Xcode's Project Navigator:
     - `SimplePTZApp.swift` (at root level)
     - `Models/` folder
     - `Networking/` folder
     - `Video/` folder
     - `UI/` folder
   - Or: File → Add Files to SimplePTZ... and select each folder

5. **Build & Run**
   ```bash
   open SimplePTZ.xcworkspace
   # Then: Xcode → Play button (or Cmd+R)
   ```

## Camera Configuration

Default settings (pre-configured for JAIOT Y03-W):
- **IP:** `192.168.0.177`
- **Port:** `554` (RTSP standard)
- **Username:** `admin`
- **Password:** (empty — no auth needed)
- **Stream:** `/livestream/11`

**To change:** Tap gear icon in app → edit fields → Done

Connection string: `rtsp://admin:@192.168.0.177:554/livestream/11`

## Project Structure

```
simpleptz/
├── Podfile                              (Dependencies)
├── README.md                            (This file)
├── SimplePTZ-Bridging-Header.h         (C/FFmpeg bridge)
├── SimplePTZApp.swift                  (Entry point)
│
├── Models/
│   └── CameraSettings.swift            (Config storage)
│
├── Networking/
│   ├── RTSPClient.swift                (RTSP connection)
│   └── FFmpegManager.swift             (FFmpeg wrapper)
│
├── Video/
│   └── VideoFrameView.swift            (Video display)
│
└── UI/
    ├── ContentView.swift               (Main screen)
    ├── PTZControlsView.swift           (Pan/Tilt/Zoom)
    └── SettingsView.swift              (Camera config)
```

## Architecture

### RTSPClient
- Manages RTSP connection via AVFoundation
- Reads H.264 frames from camera
- Handles Basic Auth (username:password)
- Automatic reconnection on settings change

### VideoFrameView
- Displays video using AVSampleBufferDisplayLayer
- Hardware H.264 decoding on iOS
- Real-time frame updates

### PTZControlsView
- Pan/Tilt buttons (8 directions + center stop)
- Zoom slider (1x–10x)
- Focus slider (0–100%)

### CameraSettings
- Persistent storage via UserDefaults
- Auto-load on app launch
- Save/reset options

## Implementation Status

- [x] RTSP streaming UI
- [x] H.264 frame display
- [x] Pan/Tilt/Zoom UI controls
- [x] Focus adjustment slider
- [x] Camera settings persistence
- [ ] HTTP API for PTZ commands (needs camera API documentation)
- [ ] Video snapshot capture
- [ ] Video recording

## Camera API Integration

To implement actual PTZ commands, you'll need your camera's HTTP API documentation. Example integration point in `PTZControlsView.swift`:

```swift
private func sendCommand(_ command: String, value: Double) {
    // Replace with your camera's HTTP API endpoint
    // Example: http://admin:@192.168.0.177/api/ptz?pan=50&tilt=0
    print("Command: \(command), Value: \(value)")
}
```

## Troubleshooting

**"No Stream" / connection fails**
- Verify camera IP is reachable: `ping 192.168.0.177`
- Check iPhone is on same network as camera
- Verify username/password are correct
- Try restarting both app and camera

**Build errors**
- Run `pod install` again
- Clean: Xcode → Product → Clean Build Folder (Cmd+Shift+K)
- Delete Derived Data: `rm -rf ~/Library/Developer/Xcode/DerivedData/*`

**Video not displaying**
- Verify RTSP endpoint is correct
- Confirm camera supports H.264 codec
- Check camera is powered on and streaming

## Development Notes

### Why Native iOS?
- RTSP protocol has no browser support (would require server transcoding)
- Native app can use OS-level RTSP libraries and hardware decoders
- Direct camera connection on LAN without cloud dependency

### Dependencies
- **ffmpeg-kit-ios/full** — RTSP client + H.264 decoding
- **AVFoundation** — Video playback framework (built-in iOS)
- **SwiftUI** — Modern iOS UI framework (built-in iOS 14+)
- **Combine** — Reactive state management (built-in iOS 13+)

### Hardware Requirements
- iOS 14+ (iPhone/iPad)
- Local network access to camera
- Same WiFi network as PTZ camera

## References
- [AVFoundation Documentation](https://developer.apple.com/documentation/avfoundation)
- [ffmpeg-kit-ios GitHub](https://github.com/tanersener/ffmpeg-kit)
- [RTSP Protocol RFC 7826](https://tools.ietf.org/html/rfc7826)
- [SwiftUI Documentation](https://developer.apple.com/documentation/swiftui)

---

**Branch:** `ios-native-app` — Native iOS only, no web/server files
