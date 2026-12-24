import { FFmpeg } from '@ffmpeg/ffmpeg';
import { toBlobURL } from '@ffmpeg/util';

// Main FFmpeg preview handler
// Manages video transcoding and streaming

class FFmpegPreview {
  constructor() {
    this.isInitialized = false;
    this.isInitializing = false;
    this.activeStreams = new Map();
    this.ffmpeg = null;
  }

  async init() {
    if (this.isInitialized || this.isInitializing) return;
    this.isInitializing = true;

    try {
      console.log('FFmpegPreview: Initializing FFmpeg...');
      
      // Create FFmpeg instance
      const ffmpeg = new FFmpeg();
      
      // Load FFmpeg WASM
      console.log('Loading FFmpeg WASM core...');
      const baseURL = 'https://cdn.jsdelivr.net/npm/@ffmpeg/core@0.12.6/dist/esm/';
      
      await ffmpeg.load({
        coreURL: await toBlobURL(`${baseURL}ffmpeg-core.js`, 'text/javascript'),
        wasmURL: await toBlobURL(`${baseURL}ffmpeg-core.wasm`, 'application/wasm'),
      });

      console.log('FFmpeg WASM loaded successfully');
      this.ffmpeg = ffmpeg;
      this.isInitialized = true;
      console.log('FFmpegPreview initialized successfully');
    } catch (err) {
      console.error('Failed to initialize FFmpeg:', err);
      this.isInitializing = false;
      throw err;
    }
  }

  async startStream(streamId, cameraIp, user, password, options = {}) {
    if (!this.isInitialized) {
      await this.init();
    }

    const auth = btoa(`${user}:${password}`);
    const streamUrl = `http://${cameraIp}/livestream/11`;
    const { duration = 1, frameInterval = 500 } = options;

    // Create stream container
    this.activeStreams.set(streamId, {
      cameraIp,
      user,
      password,
      auth,
      streamUrl,
      duration,
      frameInterval,
      isRunning: true,
      onFrame: null
    });

    // Start continuous transcoding loop
    this._transcodingLoop(streamId);
  }

  async _transcodingLoop(streamId) {
    const stream = this.activeStreams.get(streamId);
    if (!stream || !stream.isRunning) return;

    try {
      console.log(`[${streamId}] Fetching stream...`);
      
      // Fetch H.264 stream chunk
      const response = await fetch(stream.streamUrl, {
        headers: { Authorization: `Basic ${stream.auth}` }
      });
      
      if (!response.ok) {
        throw new Error(`Stream fetch failed: ${response.status}`);
      }

      const arrayBuffer = await response.arrayBuffer();
      const buffer = new Uint8Array(arrayBuffer);
      
      console.log(`[${streamId}] Transcoding ${buffer.byteLength} bytes...`);
      
      // Write input to FFmpeg filesystem
      this.ffmpeg.writeFile('input.h264', buffer);
      
      // Run FFmpeg command to convert H.264 to JPEG frame
      await this.ffmpeg.exec([
        '-i', 'input.h264',
        '-vf', 'scale=640:480',
        '-frames:v', '1',
        '-q:v', '5',
        '-f', 'image2',
        'frame.jpg'
      ]);
      
      // Read output frame
      const frameData = this.ffmpeg.readFile('frame.jpg');
      
      console.log(`[${streamId}] Frame ready: ${frameData.byteLength} bytes`);
      
      // Call frame callback
      if (stream.onFrame) {
        stream.onFrame(frameData);
      }
      
      // Clean up
      this.ffmpeg.deleteFile('input.h264');
      this.ffmpeg.deleteFile('frame.jpg');

      // Schedule next frame
      if (stream.isRunning) {
        setTimeout(() => this._transcodingLoop(streamId), stream.frameInterval);
      }
    } catch (err) {
      console.error(`[${streamId}] Transcoding error:`, err);
      if (stream.isRunning) {
        setTimeout(() => this._transcodingLoop(streamId), 2000);
      }
    }
  }

  stopStream(streamId) {
    const stream = this.activeStreams.get(streamId);
    if (stream) {
      stream.isRunning = false;
      this.activeStreams.delete(streamId);
    }
  }

  setFrameCallback(streamId, callback) {
    const stream = this.activeStreams.get(streamId);
    if (stream) {
      stream.onFrame = callback;
    }
  }

  dispose() {
    // Stop all streams
    for (const [streamId] of this.activeStreams) {
      this.stopStream(streamId);
    }
    this.activeStreams.clear();
    this.isInitialized = false;
  }
}

// Export globally
window.FFmpegPreview = new FFmpegPreview();
