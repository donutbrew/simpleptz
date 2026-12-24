const inputName = 'camera.input';
const outputName = 'preview.mp4';
const sampleLimit = 4 * 1024 * 1024;
const previewRate = 15;
const previewFrames = 12;

function unpackCamera(publish) {
  let mode;
  let pending = new Uint8Array();
  let payloadType;
  let frames = [];
  let size = 0;
  let frameCount = 0;
  let publishedFrames = 0;
  const publishLatest = () => {
    if (!size || frameCount <= publishedFrames) return;
    const clip = new Uint8Array(size);
    let offset = 0;
    for (const frame of frames) {
      clip.set(frame, offset);
      offset += frame.length;
    }
    const startFrame = Math.max(publishedFrames, frameCount - previewFrames);
    publishedFrames = frameCount;
    publish({ input: clip, startFrame });
  };
  return sample => {
      if (mode === 'raw') return publish({ input: sample });
      const data = new Uint8Array(pending.length + sample.length);
      data.set(pending);
      data.set(sample, pending.length);
      let offset = 0;
      if (!mode || mode === 'header') {
        const prefix = new TextDecoder().decode(data.subarray(0, 1024));
        if (!mode && !'session:'.startsWith(prefix.toLowerCase()) && !/^session:/i.test(prefix)) {
          mode = 'raw';
          pending = new Uint8Array();
          return publish({ input: data });
        }
        mode = 'header';
        const end = prefix.indexOf('\r\n\r\n');
        if (end < 0) {
          if (data.length >= 1024) throw new Error('Invalid HiSilicon stream header');
          pending = data;
          return;
        }
        const video = /^m=video (\d+) H264\//im.exec(prefix.slice(0, end));
        if (!video) throw new Error('HiSilicon stream does not advertise H.264');
        payloadType = Number(video[1]);
        offset = end + 4;
        mode = 'hisi';
      }
      const view = new DataView(data.buffer);
      while (offset + 8 <= data.length) {
        const packetSize = view.getUint32(offset + 4);
        if (data[offset] !== 36 || packetSize < 12 || packetSize > sampleLimit) {
          throw new Error('Invalid HiSilicon packet framing');
        }
        const end = offset + 8 + packetSize;
        if (end > data.length) break;
        const rtp = offset + 8;
        if ((data[rtp] >> 6) === 2 && (data[rtp + 1] & 127) === payloadType) {
          let start = rtp + 12 + (data[rtp] & 15) * 4;
          if ((data[rtp] & 16) && start + 4 <= end) start += 4 + view.getUint16(start + 2) * 4;
          const limit = end - ((data[rtp] & 32) ? data[end - 1] : 0);
          const payload = data.subarray(Math.min(start, limit), limit);
          let keyframe = false;
          let picture = false;
          for (let index = 2; index + 1 < payload.length; index++) {
            if (payload[index] === 1 && payload[index - 1] === 0 && payload[index - 2] === 0) {
              const type = payload[index + 1] & 31;
              if (type === 1 || type === 5) picture = true;
              if (type === 5) keyframe = true;
            }
          }
          if (keyframe) {
            frames = [];
            size = 0;
            frameCount = 0;
            publishedFrames = 0;
          }
          if (keyframe || size) {
            if (size + payload.length <= sampleLimit) {
              frames.push(payload.slice());
              size += payload.length;
              if (picture) frameCount++;
            } else {
              frames = [];
              size = 0;
            }
          }
        }
        offset = end;
      }
      pending = data.slice(offset);
      publishLatest();
  };
}

async function readSamples(reader, publish) {
  const header = new Uint8Array(4);
  const length = new DataView(header.buffer);
  let headerOffset = 0;
  let sample;
  let sampleOffset = 0;
  while (true) {
    const { value, done } = await reader.read();
    if (done) return;
    let offset = 0;
    while (offset < value.length) {
      if (!sample) {
        const count = Math.min(header.length - headerOffset, value.length - offset);
        header.set(value.subarray(offset, offset + count), headerOffset);
        headerOffset += count;
        offset += count;
        if (headerOffset < header.length) continue;
        const size = length.getUint32(0);
        if (!size || size > sampleLimit) throw new Error('Invalid camera sample');
        sample = new Uint8Array(size);
        headerOffset = 0;
      }
      const count = Math.min(sample.length - sampleOffset, value.length - offset);
      sample.set(value.subarray(offset, offset + count), sampleOffset);
      sampleOffset += count;
      offset += count;
      if (sampleOffset === sample.length) {
        publish(sample);
        sample = undefined;
        sampleOffset = 0;
      }
    }
  }
}

async function* cameraSamples(camera, signal) {
  const response = await fetch(new URL('preview', import.meta.url), {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ ip: camera.ip, user: camera.user || 'admin', pass: camera.pass || '' }),
    cache: 'no-store',
    signal,
  });
  if (!response.ok || !response.body) throw new Error('Camera stream unavailable');
  const reader = response.body.getReader();
  let latest;
  let ended = false;
  let readError;
  let wake = () => {};
  const unpacker = unpackCamera(sample => {
    latest = sample;
    wake();
  });
  const reading = readSamples(reader, unpacker).catch(error => {
    readError = error;
  }).finally(() => {
    ended = true;
    wake();
  });
  try {
    while (!signal.aborted) {
      if (latest) {
        const sample = latest;
        latest = undefined;
        yield sample;
      } else if (ended) {
        throw readError || new Error('Camera stream disconnected');
      } else {
        await new Promise(resolve => { wake = resolve; });
      }
    }
  } finally {
    await reader.cancel().catch(() => {});
    await reading;
  }
}

async function transcode(ffmpeg, { input, startFrame }) {
  let url;
  const rawH264 = startFrame !== undefined;
  const filters = ['scale=min(640\\,iw):-2'];
  if (rawH264) filters.unshift(`trim=start_frame=${startFrame}`, 'setpts=PTS-STARTPTS');
  try {
    await ffmpeg.writeFile(inputName, input);
    const result = await ffmpeg.exec([
      '-abort_on', 'empty_output', '-threads', '2',
      ...(rawH264 ? ['-f', 'h264', '-framerate', String(previewRate)] : []),
      '-i', inputName, '-map', '0:v:0', '-an', '-sn',
      '-vf', filters.join(','), '-r', String(previewRate), '-t', '3',
      '-c:v', 'libx264', '-threads', '2', '-preset', 'ultrafast',
      '-pix_fmt', 'yuv420p', '-movflags', '+faststart', outputName,
    ], 10000);
    if (result !== 0) throw new Error('Could not decode camera stream');
    const bytes = await ffmpeg.readFile(outputName);
    if (!bytes.length) throw new Error('Camera stream contained no video');
    url = URL.createObjectURL(new Blob([bytes], { type: 'video/mp4' }));
  } finally {
    await Promise.allSettled([ffmpeg.deleteFile(inputName), ffmpeg.deleteFile(outputName)]);
  }
  return url;
}

function prepareClip(player, url, signal) {
  return new Promise((resolve, reject) => {
    const finish = error => {
      clearTimeout(timer);
      player.removeEventListener('loadeddata', ready);
      player.removeEventListener('error', failed);
      signal.removeEventListener('abort', aborted);
      if (error) reject(error);
      else resolve();
    };
    const ready = () => finish();
    const failed = () => finish(new Error('Could not load preview clip'));
    const aborted = () => finish(signal.reason);
    const timer = setTimeout(failed, 1500);
    player.addEventListener('loadeddata', ready);
    player.addEventListener('error', failed);
    signal.addEventListener('abort', aborted, { once: true });
    player.src = url;
  });
}

export async function runPreview(camera, video, status, signal) {
  let FFmpeg;
  try {
    ({ FFmpeg } = await import('./vendor/ffmpeg/index.js'));
  } catch {
    throw new Error('FFmpeg assets missing. Run python app.py --install-preview on the server.');
  }
  if (signal.aborted) return;
  const ffmpeg = new FFmpeg();
  const core = new URL('./vendor/core-mt/', import.meta.url);
  const surface = document.createElement('canvas');
  const context = surface.getContext('2d', { alpha: false });
  if (!context) throw new Error('Could not initialize the camera preview');
  surface.setAttribute('role', 'img');
  surface.setAttribute('aria-label', 'Camera preview');
  surface.hidden = true;
  const standby = video.cloneNode(false);
  standby.removeAttribute('id');
  standby.removeAttribute('src');
  video.after(standby, surface);
  let active;
  let currentUrl;
  let nextUrl;
  let cancelPaint = () => {};
  const paint = player => {
    if (surface.width !== player.videoWidth || surface.height !== player.videoHeight) {
      surface.width = player.videoWidth;
      surface.height = player.videoHeight;
    }
    context.drawImage(player, 0, 0);
  };
  const playOnSurface = player => {
    const schedule = player.requestVideoFrameCallback
      ? callback => player.requestVideoFrameCallback(callback)
      : callback => requestAnimationFrame(callback);
    const cancel = player.cancelVideoFrameCallback
      ? id => player.cancelVideoFrameCallback(id)
      : id => cancelAnimationFrame(id);
    let frame;
    const draw = () => {
      if (player !== active || signal.aborted) return;
      if (player.readyState >= HTMLMediaElement.HAVE_CURRENT_DATA) paint(player);
      frame = schedule(draw);
    };
    cancelPaint = () => cancel(frame);
    frame = schedule(draw);
    player.play().catch(() => {});
  };
  const reset = player => {
    player.hidden = true;
    player.pause();
    player.removeAttribute('src');
    player.load();
  };
  const stop = () => {
    ffmpeg.terminate();
    cancelPaint();
    reset(video);
    reset(standby);
    standby.remove();
    surface.remove();
  };
  const showRetry = error => {
    status.textContent = currentUrl ? 'Reconnecting...' : `${error.message}. Retrying...`;
    status.hidden = false;
  };
  signal.addEventListener('abort', stop, { once: true });
  try {
    await ffmpeg.load({
      coreURL: new URL('ffmpeg-core.js', core).href,
      wasmURL: new URL('ffmpeg-core.wasm', core).href,
      workerURL: new URL('ffmpeg-core.worker.js', core).href,
    });
    while (!signal.aborted) {
      try {
        for await (const sample of cameraSamples(camera, signal)) {
          const player = active === video ? standby : video;
          try {
            nextUrl = await transcode(ffmpeg, sample);
            if (signal.aborted) break;
            player.autoplay = false;
            player.muted = true;
            player.preload = 'auto';
            player.hidden = false;
            await prepareClip(player, nextUrl, signal);
            if (signal.aborted) break;
            paint(player);
          } catch (error) {
            if (signal.aborted) break;
            reset(player);
            if (nextUrl) URL.revokeObjectURL(nextUrl);
            nextUrl = undefined;
            showRetry(error);
            continue;
          }
          if (signal.aborted) break;
          cancelPaint();
          surface.hidden = false;
          surface.classList.add('preview-current');
          if (active) reset(active);
          active = player;
          status.hidden = true;
          if (currentUrl) URL.revokeObjectURL(currentUrl);
          currentUrl = nextUrl;
          nextUrl = undefined;
          playOnSurface(active);
        }
      } catch (error) {
        if (signal.aborted) break;
        showRetry(error);
        await new Promise(resolve => setTimeout(resolve, 1000));
      }
    }
  } finally {
    if (!signal.aborted) stop();
    signal.removeEventListener('abort', stop);
    if (currentUrl) URL.revokeObjectURL(currentUrl);
    if (nextUrl) URL.revokeObjectURL(nextUrl);
  }
}