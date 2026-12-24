# FFmpeg.wasm Integration Guide

## Overview
This guide explains how to use the serverless FFmpeg.wasm implementation for real-time H.264→JPEG video transcoding in the Simple PTZ app.

## Architecture

### How It Works
1. **FFmpeg.wasm Bundled** - `ffmpeg-preview.bundle.js` contains all FFmpeg code and runs entirely in the browser
2. **No Server-Side Transcoding** - Video processing happens entirely in JavaScript/WASM on your device
3. **Main Thread Processing** - Transcoding runs on the main thread (no Web Workers) to avoid complexity with WASM module loading
4. **CDN WASM Core** - The actual WASM bytecode is loaded from CDN but cached by browser

### File Structure
```
app/
  ffmpeg-preview.bundle.js     # Bundled FFmpeg + our preview class (~20KB)
  ffmpeg-integration.js        # Hooks into the existing UI
  index.html                   # Main app (unchanged)
```

## How to Use

### Enable Video Preview
1. Open the app: http://localhost:8080
2. Configure a camera:
   - Protocol: **HiSilicon** (required for WASM preview)
   - IP: Your camera IP (e.g., 192.168.0.177)
   - User: `admin`
   - Password: (from camera)
3. Toggle "Preview" on in settings
4. Watch console for logs: `[FFmpeg]`, `[Preview]`

### Testing

#### Browser Console Test
1. Open Developer Tools (F12)
2. Go to Console tab
3. Test FFmpeg availability:
   ```javascript
   window.FFmpegPreview.init()
     .then(() => console.log('✓ FFmpeg ready'))
     .catch(err => console.log('✗ Error:', err.message))
   ```

#### Dedicated Test Page
- Visit http://localhost:8080/test-ffmpeg.html
- Logs appear below the heading in real-time
- Shows step-by-step loading progress

## Troubleshooting

### "FFmpegPreview is not available"
- **Cause**: Bundle didn't load
- **Fix**: 
  - Hard refresh browser (Ctrl+Shift+R or Cmd+Shift+R)
  - Check Network tab for 404s
  - Verify ffmpeg-preview.bundle.js exists: `curl http://localhost:8080/ffmpeg-preview.bundle.js`

### "FFmpeg WASM loaded successfully" but then fails
- **Cause**: Usually CDN fetch fails
- **Fix**:
  - Check internet connectivity
  - Try: `curl https://cdn.jsdelivr.net/npm/@ffmpeg/core@0.12.6/dist/esm/ffmpeg-core.wasm -I`
  - If blocked, may need to configure network

### "Transcoding error" with blank preview
- **Cause**: Camera stream fetch fails (usually CORS or authentication)
- **Fix**:
  - Verify camera IP and credentials are correct
  - Check camera is on same network
  - Look for "Refused to connect" or "401" errors
  - Try accessing camera directly: `http://192.168.0.177/livestream/11`

### Preview hangs / doesn't update
- **Cause**: FFmpeg.exec() taking too long or stuck
- **Fix**:
  - Increase `frameInterval` in ffmpeg-integration.js (default 500ms)
  - Lower video resolution (currently 640x480)
  - Check browser memory usage (might be GC pauses)

## Performance Notes

### Current Settings
- **Resolution**: 640x480 (downscaled from camera)
- **Format**: JPEG frames (not streaming MJPEG)
- **Interval**: ~500ms between frames (2 FPS)
- **Quality**: q:v=5 (decent quality, good compression)

### Optimization Ideas
- Reduce resolution further for faster transcoding
- Increase frameInterval to reduce CPU usage
- Skip transcoding entirely and fetch directly if camera supports MJPEG
- Use Worker threads if browser hangs during transcoding

## Technical Details

### FFmpeg Commands
Each frame uses this FFmpeg pipeline:
```bash
ffmpeg \
  -i input.h264                    # H.264 stream from camera
  -vf scale=640:480                # Downscale video
  -frames:v 1                       # Extract single frame
  -q:v 5                            # JPEG quality
  -f image2 frame.jpg               # Output as JPEG
```

### How the Integration Works

1. **ffmpeg-preview.bundle.js** exports `window.FFmpegPreview` class:
   - `init()` - Load and initialize FFmpeg.wasm
   - `startStream(id, ip, user, pass, options)` - Begin transcoding
   - `setFrameCallback(id, fn)` - Set handler for each frame
   - `stopStream(id)` - Stop transcoding for a stream

2. **ffmpeg-integration.js** patches the UI:
   - Hooks `applyVideoPreview()` to use WASM instead of server
   - Handles camera selection and preview toggle
   - Updates image element with JPEG frames

3. **Flow**:
   ```
   User clicks "Preview" on
      ↓
   applyVideoPreviewWasm() called
      ↓
   FFmpegPreview.init() - load WASM
      ↓
   FFmpegPreview.startStream() - begin fetch+transcode loop
      ↓
   Each frame:
     - Fetch camera stream chunk
     - Write to FFmpeg VFS
     - Run ffmpeg -i input.h264 → frame.jpg
     - Read JPEG output
     - Display in <img>
   ```

## Development

### Rebuild After Changes
```bash
source /Users/clint/miniconda3/bin/activate nodejs
npm run build
```

### Add Logging
Edit src/ffmpeg-preview.js and look for console.log() calls tagged with `[Preview]` or `[FFmpeg]`.

### Source Files
- `src/ffmpeg-preview.js` - Main FFmpeg class (not worker version)
- `esbuild.config.js` - Build configuration
- `app/ffmpeg-integration.js` - UI integration

## Known Limitations

1. **Main Thread Only**: Transcoding blocks UI for ~100-200ms per frame
2. **Single Stream**: Only one camera preview at a time
3. **H.264 Only**: Camera must provide H.264 stream (most HiSilicon cameras do)
4. **Network Required**: FFmpeg.wasm core downloaded from CDN on first load (~32MB)
5. **iOS**: Requires app to be installed as PWA for Web Workers to function properly

## Related Files

- Checkpoint: `/Users/clint/.copilot/session-state/412f50ad-1373-4fcc-85f1-1d4eefac6571/checkpoints/001-ffmpeg-wasm-bundling-and-mobile.md`
- Original issue: User wanted serverless app without Python FFmpeg server

## Next Steps

1. **Test in browser**: Visit http://localhost:8080 with preview enabled
2. **Watch console**: Look for `[FFmpeg]` and `[Preview]` log messages
3. **If broken**: Check troubleshooting section above
4. **If working**: Try on iPhone as PWA (add to home screen)
5. **For deployment**: Build as iOS app with Capacitor or PWA distribution

## URLs for Quick Testing

- Main app: http://localhost:8080
- Test page: http://localhost:8080/test-ffmpeg.html
- CDN check: https://cdn.jsdelivr.net/npm/@ffmpeg/core@0.12.6/dist/esm/ffmpeg-core.wasm
