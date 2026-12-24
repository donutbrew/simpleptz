// Integration module - waits for FFmpegPreview to initialize
// Patches the preview UI to use WASM-based transcoding instead of server streaming

import('./ffmpeg-preview.bundle.js').then(() => {
  console.log('[FFmpeg] Integration loaded, waiting for FFmpegPreview...');

  // Wait for FFmpegPreview to initialize
  async function waitForFFmpeg() {
    let attempts = 0;
    while (!window.FFmpegPreview && attempts < 50) {
      await new Promise(r => setTimeout(r, 100));
      attempts++;
    }
    if (window.FFmpegPreview) {
      console.log('[FFmpeg] FFmpegPreview ready');
      return true;
    }
    console.error('[FFmpeg] FFmpegPreview failed to load');
    return false;
  }

  waitForFFmpeg().then((ready) => {
    if (!ready) return;

    // Track active preview stream
    window.FFmpegStreamId = null;

    // Replace applyVideoPreview with WASM version
    window.applyVideoPreviewWasm = async function() {
      const enabled = localStorage.getItem('ptz_preview') === '1';
      const panel = document.getElementById('videoPreview');
      const image = document.getElementById('previewImage');
      const placeholder = document.getElementById('previewPlaceholder');
      const c = cameras[selectedCam];

      console.log('[Preview] enabled:', enabled, 'camera:', c?.name, 'protocol:', c?.protocol);

      panel.classList.toggle('visible', enabled);

      if (enabled && c && c.protocol === 'hisilicon') {
        // Camera is HiSilicon - use WASM preview
        
        // Stop previous stream if any
        if (window.FFmpegStreamId) {
          console.log('[Preview] Stopping previous stream:', window.FFmpegStreamId);
          window.FFmpegPreview.stopStream(window.FFmpegStreamId);
        }

        placeholder.style.display = 'block';
        placeholder.textContent = 'Initializing FFmpeg...';
        image.style.display = 'none';

        try {
          // Initialize FFmpeg
          console.log('[Preview] Initializing FFmpeg...');
          await window.FFmpegPreview.init();
          console.log('[Preview] FFmpeg ready');

          // Create stream
          const streamId = `cam-${selectedCam}`;
          window.FFmpegStreamId = streamId;

          console.log('[Preview] Starting stream:', streamId, 'from', c.ip);
          
          // Set frame callback to display frames
          window.FFmpegPreview.setFrameCallback(streamId, (frameData) => {
            try {
              const blob = new Blob([frameData], { type: 'image/jpeg' });
              const url = URL.createObjectURL(blob);
              
              // Revoke previous URL to free memory
              const prevUrl = image.dataset.prevUrl;
              if (prevUrl && prevUrl !== url) {
                URL.revokeObjectURL(prevUrl);
              }
              
              image.src = url;
              image.style.display = 'block';
              placeholder.style.display = 'none';
              image.dataset.prevUrl = url;
            } catch (err) {
              console.error('[Preview] Frame display error:', err);
            }
          });

          // Start the stream
          window.FFmpegPreview.startStream(
            streamId,
            c.ip,
            c.user || 'admin',
            c.pass || '',
            { duration: 1, frameInterval: 500 }
          );

          placeholder.textContent = 'Loading video...';
        } catch (err) {
          console.error('[Preview] WASM preview error:', err);
          placeholder.textContent = `Error: ${err.message}`;
          placeholder.style.display = 'block';
          image.style.display = 'none';
        }
      } else {
        // Preview disabled or camera doesn't support
        console.log('[Preview] Disabling preview');
        
        if (window.FFmpegStreamId) {
          window.FFmpegPreview.stopStream(window.FFmpegStreamId);
          window.FFmpegStreamId = null;
        }

        image.style.display = 'none';
        image.removeAttribute('src');
        
        if (!enabled) {
          placeholder.style.display = 'none';
        } else {
          placeholder.style.display = 'block';
          placeholder.textContent = c?.protocol !== 'hisilicon'
            ? 'Camera type not supported (requires HiSilicon)'
            : 'No camera selected';
        }
      }
    };

    // Hook camera selection
    if (window.selectCamera) {
      const original = window.selectCamera;
      window.selectCamera = function(idx) {
        console.log('[Preview] Camera selected:', idx);
        original(idx);
        
        // Update preview if enabled
        if (localStorage.getItem('ptz_preview') === '1' && window.applyVideoPreviewWasm) {
          setTimeout(() => window.applyVideoPreviewWasm(), 100);
        }
      };
    }

    // Hook preview toggle
    if (window.setVideoPreview) {
      const original = window.setVideoPreview;
      window.setVideoPreview = function(on) {
        console.log('[Preview] Toggle preview:', on);
        localStorage.setItem('ptz_preview', on ? '1' : '0');
        if (window.applyVideoPreviewWasm) {
          window.applyVideoPreviewWasm();
        }
      };
    }

    // Also update the original applyVideoPreview if it exists
    if (window.applyVideoPreview) {
      window.applyVideoPreview = function() {
        if (window.applyVideoPreviewWasm) {
          window.applyVideoPreviewWasm();
        }
      };
    }

    // Re-apply preview on load if it was enabled
    if (localStorage.getItem('ptz_preview') === '1' && window.applyVideoPreviewWasm) {
      console.log('[Preview] Re-enabling preview on load');
      setTimeout(() => window.applyVideoPreviewWasm(), 500);
    }

    console.log('[FFmpeg] Integration ready');
  });
}).catch(err => {
  console.error('[FFmpeg] Failed to load integration:', err);
});
