import { FFmpeg } from '@ffmpeg/ffmpeg';
import { toBlobURL } from '@ffmpeg/util';

let ffmpeg = null;

// Initialize FFmpeg when worker starts
async function initFFmpeg() {
  if (ffmpeg) return;

  try {
    ffmpeg = new FFmpeg();
    const baseURL = 'https://cdn.jsdelivr.net/npm/@ffmpeg/core@0.12.6/dist/esm/';
    
    await ffmpeg.load({
      coreURL: await toBlobURL(`${baseURL}ffmpeg-core.js`, 'text/javascript'),
      wasmURL: await toBlobURL(`${baseURL}ffmpeg-core.wasm`, 'application/wasm'),
    });

    console.log('[Worker] FFmpeg initialized');
  } catch (err) {
    console.error('[Worker] Failed to initialize FFmpeg:', err);
    throw err;
  }
}

// Message handler
self.onmessage = async (event) => {
  const { type, streamId, data } = event.data;

  try {
    if (type === 'TRANSCODE_STREAM') {
      await initFFmpeg();
      
      const { streamUrl, auth, duration } = data;
      
      // Fetch H.264 stream chunk
      const response = await fetch(streamUrl, {
        headers: { Authorization: `Basic ${auth}` }
      });
      
      const arrayBuffer = await response.arrayBuffer();
      const buffer = new Uint8Array(arrayBuffer);
      
      // Write input to FFmpeg filesystem
      ffmpeg.writeFile('input.h264', buffer);
      
      // Run FFmpeg command to convert H.264 to MJPEG frame
      await ffmpeg.exec([
        '-i', 'input.h264',
        '-vf', 'scale=640:480',
        '-frames:v', '1',
        '-f', 'image2',
        'frame.jpg'
      ]);
      
      // Read output frame
      const frameData = ffmpeg.readFile('frame.jpg');
      
      // Send frame back to main thread
      self.postMessage({
        type: 'FRAME_READY',
        streamId,
        data: frameData
      }, [frameData.buffer]);
      
      // Clean up
      ffmpeg.deleteFile('input.h264');
      ffmpeg.deleteFile('frame.jpg');
    }
  } catch (err) {
    self.postMessage({
      type: 'ERROR',
      streamId,
      error: err.message
    });
  }
};

