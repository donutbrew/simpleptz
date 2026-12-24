// node_modules/@ffmpeg/ffmpeg/dist/esm/const.js
var CORE_VERSION = "0.13.0";
var CORE_URL = `https://cdn.jsdelivr.net/npm/@ffmpeg/core@${CORE_VERSION}/dist/umd/ffmpeg-core.js`;
var CORE_JSPI_URL = CORE_URL.replace(/\.js$/, "-jspi.js");
var CORE_MT_URL = CORE_URL.replace("@ffmpeg/core@", "@ffmpeg/core-mt@");
var FFMessageType;
(function(FFMessageType2) {
  FFMessageType2["LOAD"] = "LOAD";
  FFMessageType2["EXEC"] = "EXEC";
  FFMessageType2["FFPROBE"] = "FFPROBE";
  FFMessageType2["OPEN"] = "OPEN";
  FFMessageType2["READ"] = "READ";
  FFMessageType2["WRITE"] = "WRITE";
  FFMessageType2["CLOSE"] = "CLOSE";
  FFMessageType2["WRITE_FILE"] = "WRITE_FILE";
  FFMessageType2["READ_FILE"] = "READ_FILE";
  FFMessageType2["DELETE_FILE"] = "DELETE_FILE";
  FFMessageType2["RENAME"] = "RENAME";
  FFMessageType2["CREATE_DIR"] = "CREATE_DIR";
  FFMessageType2["LIST_DIR"] = "LIST_DIR";
  FFMessageType2["DELETE_DIR"] = "DELETE_DIR";
  FFMessageType2["ERROR"] = "ERROR";
  FFMessageType2["DOWNLOAD"] = "DOWNLOAD";
  FFMessageType2["PROGRESS"] = "PROGRESS";
  FFMessageType2["LOG"] = "LOG";
  FFMessageType2["MOUNT"] = "MOUNT";
  FFMessageType2["UNMOUNT"] = "UNMOUNT";
})(FFMessageType || (FFMessageType = {}));

// node_modules/@ffmpeg/ffmpeg/dist/esm/utils.js
var getMessageID = /* @__PURE__ */ (() => {
  let messageID = 0;
  return () => messageID++;
})();
var toTransferList = (data, transfer = true) => transfer && data instanceof Uint8Array && data.buffer instanceof ArrayBuffer && data.byteOffset === 0 && data.byteLength === data.buffer.byteLength ? [data.buffer] : [];

// node_modules/@ffmpeg/ffmpeg/dist/esm/errors.js
var ERROR_UNKNOWN_MESSAGE_TYPE = new Error("unknown message type");
var ERROR_NOT_LOADED = new Error("ffmpeg is not loaded, call `await ffmpeg.load()` first");
var ERROR_TERMINATED = new Error("called FFmpeg.terminate()");
var ERROR_IMPORT_FAILURE = new Error("failed to import ffmpeg-core.js");
var ERROR_NOT_ISOLATED = new Error("@ffmpeg/core-mt needs SharedArrayBuffer: serve the page with the headers Cross-Origin-Opener-Policy: same-origin and Cross-Origin-Embedder-Policy: require-corp (or credentialless), or use the single-threaded @ffmpeg/core");
var ERROR_WORKER = new Error("ffmpeg worker failed, most likely its script could not be loaded (network, CORS/CORP or 404)");
var ERROR_CRASHED = new Error("ffmpeg-core crashed; call load() to start a new one");

// node_modules/@ffmpeg/ffmpeg/dist/esm/classes.js
var canShareMemory = () => typeof SharedArrayBuffer !== "undefined" && (typeof globalThis.crossOriginIsolated === "boolean" ? globalThis.crossOriginIsolated : true);
var FFmpeg = class {
  #worker = null;
  /**
   * #resolves and #rejects tracks Promise resolves and rejects to
   * be called when we receive message from web worker.
   */
  #resolves = {};
  #rejects = {};
  #logEventCallbacks = [];
  #progressEventCallbacks = [];
  loaded = false;
  /**
   * register worker message event handlers.
   */
  #registerHandlers = () => {
    if (this.#worker) {
      this.#worker.onmessage = ({ data: { id, type, data } }) => {
        switch (type) {
          case FFMessageType.LOAD:
            this.loaded = true;
            this.#resolves[id](data);
            break;
          case FFMessageType.MOUNT:
          case FFMessageType.UNMOUNT:
          case FFMessageType.EXEC:
          case FFMessageType.FFPROBE:
          case FFMessageType.OPEN:
          case FFMessageType.READ:
          case FFMessageType.WRITE:
          case FFMessageType.CLOSE:
          case FFMessageType.WRITE_FILE:
          case FFMessageType.READ_FILE:
          case FFMessageType.DELETE_FILE:
          case FFMessageType.RENAME:
          case FFMessageType.CREATE_DIR:
          case FFMessageType.LIST_DIR:
          case FFMessageType.DELETE_DIR:
            this.#resolves[id](data);
            break;
          case FFMessageType.LOG:
            this.#logEventCallbacks.forEach((f) => f(data));
            break;
          case FFMessageType.PROGRESS:
            this.#progressEventCallbacks.forEach((f) => f(data));
            break;
          case FFMessageType.ERROR: {
            const error = data instanceof Error ? data : new Error(typeof data === "string" ? data : JSON.stringify(data));
            this.#rejects[id](error);
            if (error.name === "RuntimeError" || error.message.startsWith("RuntimeError")) {
              this.#terminate(ERROR_CRASHED);
            }
            break;
          }
        }
        delete this.#resolves[id];
        delete this.#rejects[id];
      };
      this.#worker.onerror = (event) => {
        event.preventDefault();
        this.#terminate(event.message ? new Error(`worker failed: ${event.message}`) : ERROR_WORKER);
      };
    }
  };
  /**
   * Generic function to send messages to web worker.
   */
  #send = ({ type, data }, trans = [], signal, onAbort) => {
    if (!this.#worker) {
      return Promise.reject(ERROR_NOT_LOADED);
    }
    if (signal?.aborted) {
      return Promise.reject(new DOMException("Message was aborted", "AbortError"));
    }
    let handleAbort;
    return new Promise((resolve, reject) => {
      const id = getMessageID();
      this.#resolves[id] = resolve;
      this.#rejects[id] = reject;
      if (signal) {
        handleAbort = () => {
          onAbort?.();
          reject(new DOMException(`Message # ${id} was aborted`, "AbortError"));
        };
        signal.addEventListener("abort", handleAbort, { once: true });
      }
      this.#worker?.postMessage({ id, type, data }, trans);
    }).finally(() => {
      if (handleAbort)
        signal?.removeEventListener("abort", handleAbort);
    });
  };
  /**
   * Listen to log or progress events from `ffmpeg.exec()`.
   *
   * @example
   * ```ts
   * ffmpeg.on("log", ({ type, message }) => {
   *   // ...
   * })
   * ```
   *
   * @example
   * ```ts
   * ffmpeg.on("progress", ({ progress, time }) => {
   *   // ...
   * })
   * ```
   *
   * @remarks
   * - log includes output to stdout and stderr.
   * - The progress events are accurate only when the length of
   * input and output video/audio file are the same.
   *
   * @category FFmpeg
   */
  // Arrow functions like the other methods, so they still reach the #private
  // fields when called through a Proxy such as Vue's reactive() (#687).
  on = (event, callback) => {
    if (event === "log") {
      this.#logEventCallbacks.push(callback);
    } else if (event === "progress") {
      this.#progressEventCallbacks.push(callback);
    }
  };
  /**
   * Unlisten to log or progress events from `ffmpeg.exec()`.
   *
   * @category FFmpeg
   */
  off = (event, callback) => {
    if (event === "log") {
      this.#logEventCallbacks = this.#logEventCallbacks.filter((f) => f !== callback);
    } else if (event === "progress") {
      this.#progressEventCallbacks = this.#progressEventCallbacks.filter((f) => f !== callback);
    }
  };
  createWorker(classWorkerURL) {
    if (!classWorkerURL) {
      return new Worker(new URL("./worker.js", import.meta.url), { type: "module" });
    }
    const url = /^([a-z]+:|\/)/i.test(classWorkerURL) ? classWorkerURL : new URL(classWorkerURL, new URL(".", import.meta.url).href).href;
    return new Worker(url, { type: "module" });
  }
  /**
   * Loads ffmpeg-core inside web worker. It is required to call this method first
   * as it initializes WebAssembly and other essential variables.
   *
   * @category FFmpeg
   * @returns `true` if ffmpeg core is loaded for the first time.
   */
  load = ({ classWorkerURL, ...config } = {}, { signal } = {}) => {
    if (!this.#worker) {
      this.#worker = this.createWorker(classWorkerURL);
      this.#registerHandlers();
    }
    return this.#send({
      type: FFMessageType.LOAD,
      data: config
    }, void 0, signal);
  };
  /**
   * Execute ffmpeg command.
   *
   * @remarks
   * To avoid common I/O issues, ["-nostdin", "-y"] are prepended to the args
   * by default.
   *
   * @example
   * ```ts
   * const ffmpeg = new FFmpeg();
   * await ffmpeg.load();
   * await ffmpeg.writeFile("video.avi", ...);
   * // ffmpeg -i video.avi video.mp4
   * await ffmpeg.exec(["-i", "video.avi", "video.mp4"]);
   * const data = ffmpeg.readFile("video.mp4");
   * ```
   *
   * @returns `0` if no error, `!= 0` if timeout (1) or error.
   * @category FFmpeg
   */
  exec = (args, timeout = -1, { signal } = {}) => {
    const abortFlag = signal && canShareMemory() ? new Int32Array(new SharedArrayBuffer(4)) : void 0;
    return this.#send({
      type: FFMessageType.EXEC,
      data: { args, timeout, abortFlag }
    }, void 0, signal, abortFlag ? () => Atomics.store(abortFlag, 0, 1) : void 0);
  };
  /**
   * Execute ffprobe command.
   *
   * @example
   * ```ts
   * const ffmpeg = new FFmpeg();
   * await ffmpeg.load();
   * await ffmpeg.writeFile("video.avi", ...);
   * // Getting duration of a video in seconds: ffprobe -v error -show_entries format=duration -of default=noprint_wrappers=1:nokey=1 video.avi -o output.txt
   * await ffmpeg.ffprobe(["-v", "error", "-show_entries", "format=duration", "-of", "default=noprint_wrappers=1:nokey=1", "video.avi", "-o", "output.txt"]);
   * const data = ffmpeg.readFile("output.txt");
   * ```
   *
   * @returns `0` if no error, `!= 0` if timeout (1) or error.
   * @category FFmpeg
   */
  ffprobe = (args, timeout = -1, { signal } = {}) => {
    const abortFlag = signal && canShareMemory() ? new Int32Array(new SharedArrayBuffer(4)) : void 0;
    return this.#send({
      type: FFMessageType.FFPROBE,
      data: { args, timeout, abortFlag }
    }, void 0, signal, abortFlag ? () => Atomics.store(abortFlag, 0, 1) : void 0);
  };
  /**
   * Terminate all ongoing API calls and terminate web worker.
   * `FFmpeg.load()` must be called again before calling any other APIs.
   *
   * @category FFmpeg
   */
  terminate = () => this.#terminate(ERROR_TERMINATED);
  #terminate = (reason) => {
    const rejects = Object.values(this.#rejects);
    this.#rejects = {};
    this.#resolves = {};
    rejects.forEach((reject) => reject(reason));
    if (this.#worker) {
      this.#worker.terminate();
      this.#worker = null;
      this.loaded = false;
    }
  };
  /**
   * Write data to ffmpeg.wasm.
   *
   * @example
   * ```ts
   * const ffmpeg = new FFmpeg();
   * await ffmpeg.load();
   * await ffmpeg.writeFile("video.avi", await fetchFile("../video.avi"));
   * await ffmpeg.writeFile("text.txt", "hello world");
   * ```
   *
   * @category File System
   */
  writeFile = (path, data, { signal, transfer = true } = {}) => (
    // Transferring moves the data to the worker without a copy, which leaves
    // the caller's Uint8Array empty; { transfer: false } copies it (#911).
    this.#send({
      type: FFMessageType.WRITE_FILE,
      data: { path, data }
    }, toTransferList(data, transfer), signal)
  );
  mount = (fsType, options, mountPoint) => {
    const trans = [];
    return this.#send({
      type: FFMessageType.MOUNT,
      data: { fsType, options, mountPoint }
    }, trans);
  };
  unmount = (mountPoint) => {
    const trans = [];
    return this.#send({
      type: FFMessageType.UNMOUNT,
      data: { mountPoint }
    }, trans);
  };
  /**
   * Read data from ffmpeg.wasm.
   *
   * @example
   * ```ts
   * const ffmpeg = new FFmpeg();
   * await ffmpeg.load();
   * const data = await ffmpeg.readFile("video.mp4");
   * ```
   *
   * @category File System
   */
  readFile = (path, encoding = "binary", { signal } = {}) => this.#send({
    type: FFMessageType.READ_FILE,
    data: { path, encoding }
  }, void 0, signal);
  /**
   * Open a file to read or write it in chunks, e.g. to stream a large download
   * into the file system. `flags` are Node.js-style: "r", "r+", "w", "w+",
   * "a", "a+". Resolves to a file descriptor for read(), write() and close().
   *
   * @example
   * ```ts
   * const fd = await ffmpeg.open("input.mp4", "w");
   * for await (const chunk of response.body) await ffmpeg.write(fd, chunk);
   * await ffmpeg.close(fd);
   * ```
   *
   * @category File System
   */
  open = (path, flags, { signal } = {}) => this.#send({ type: FFMessageType.OPEN, data: { path, flags } }, void 0, signal);
  /**
   * Read up to `length` bytes, from `position` or where the last read or write
   * ended. Resolves to the bytes read: fewer than `length`, and empty, at the
   * end of the file.
   *
   * @category File System
   */
  read = (fd, length, position, { signal } = {}) => this.#send({ type: FFMessageType.READ, data: { fd, length, position } }, void 0, signal);
  /**
   * Write `data` at `position` or where the last read or write ended.
   * Resolves to the number of bytes written. Like writeFile(), `data` is
   * transferred (left empty) unless `{ transfer: false }`.
   *
   * @category File System
   */
  write = (fd, data, position, { signal, transfer = true } = {}) => this.#send({ type: FFMessageType.WRITE, data: { fd, data, position } }, toTransferList(data, transfer), signal);
  /**
   * Close a file opened with open().
   *
   * @category File System
   */
  close = (fd, { signal } = {}) => this.#send({ type: FFMessageType.CLOSE, data: { fd } }, void 0, signal);
  /**
   * Delete a file.
   *
   * @category File System
   */
  deleteFile = (path, { signal } = {}) => this.#send({
    type: FFMessageType.DELETE_FILE,
    data: { path }
  }, void 0, signal);
  /**
   * Rename a file or directory.
   *
   * @category File System
   */
  rename = (oldPath, newPath, { signal } = {}) => this.#send({
    type: FFMessageType.RENAME,
    data: { oldPath, newPath }
  }, void 0, signal);
  /**
   * Create a directory.
   *
   * @category File System
   */
  createDir = (path, { signal } = {}) => this.#send({
    type: FFMessageType.CREATE_DIR,
    data: { path }
  }, void 0, signal);
  /**
   * List directory contents.
   *
   * @category File System
   */
  listDir = (path, { signal } = {}) => this.#send({
    type: FFMessageType.LIST_DIR,
    data: { path }
  }, void 0, signal);
  /**
   * Delete an empty directory.
   *
   * @category File System
   */
  deleteDir = (path, { signal } = {}) => this.#send({
    type: FFMessageType.DELETE_DIR,
    data: { path }
  }, void 0, signal);
};

// node_modules/@ffmpeg/ffmpeg/dist/esm/types.js
var FFFSType;
(function(FFFSType2) {
  FFFSType2["MEMFS"] = "MEMFS";
  FFFSType2["NODEFS"] = "NODEFS";
  FFFSType2["NODERAWFS"] = "NODERAWFS";
  FFFSType2["IDBFS"] = "IDBFS";
  FFFSType2["WORKERFS"] = "WORKERFS";
  FFFSType2["PROXYFS"] = "PROXYFS";
})(FFFSType || (FFFSType = {}));

// node_modules/@ffmpeg/util/dist/esm/errors.js
var ERROR_RESPONSE_BODY_READER = new Error("failed to get response body reader");
var ERROR_INCOMPLETED_DOWNLOAD = new Error("failed to complete download");

// node_modules/@ffmpeg/util/dist/esm/const.js
var HeaderContentLength = "Content-Length";

// node_modules/@ffmpeg/util/dist/esm/index.js
var httpError = (url, resp) => new Error(`Failed to fetch ${String(url)}: ${resp.status}${resp.statusText ? ` ${resp.statusText}` : ""}`);
var downloadWithProgress = async (url, cb) => {
  const resp = await fetch(url);
  if (!resp.ok) {
    throw httpError(url, resp);
  }
  const fallback = resp.clone();
  let buf;
  try {
    const total = parseInt(resp.headers.get(HeaderContentLength) || "-1");
    const reader = resp.body?.getReader();
    if (!reader)
      throw ERROR_RESPONSE_BODY_READER;
    const chunks = [];
    let received = 0;
    for (; ; ) {
      const { done, value } = await reader.read();
      const delta = value ? value.length : 0;
      if (done) {
        if (total != -1 && total !== received)
          throw ERROR_INCOMPLETED_DOWNLOAD;
        cb?.({ url, total, received, delta, done });
        break;
      }
      chunks.push(value);
      received += delta;
      cb?.({ url, total, received, delta, done });
    }
    const data = new Uint8Array(received);
    let position = 0;
    for (const chunk of chunks) {
      data.set(chunk, position);
      position += chunk.length;
    }
    buf = data.buffer;
  } catch (e) {
    console.log(`failed to send download progress event: `, e);
    buf = await fallback.arrayBuffer();
    cb?.({
      url,
      total: buf.byteLength,
      received: buf.byteLength,
      delta: 0,
      done: true
    });
  }
  return buf;
};
var toBlobURL = async (url, mimeType, progress = false, cb) => {
  let buf;
  if (progress) {
    buf = await downloadWithProgress(url, cb);
  } else {
    const resp = await fetch(url);
    if (!resp.ok) {
      throw httpError(url, resp);
    }
    buf = await resp.arrayBuffer();
  }
  const blob = new Blob([buf], { type: mimeType });
  return URL.createObjectURL(blob);
};

// src/ffmpeg-preview.js
var FFmpegPreview = class {
  constructor() {
    this.isInitialized = false;
    this.isInitializing = false;
    this.activeStreams = /* @__PURE__ */ new Map();
    this.ffmpeg = null;
  }
  async init() {
    if (this.isInitialized || this.isInitializing) return;
    this.isInitializing = true;
    try {
      console.log("FFmpegPreview: Initializing FFmpeg...");
      const ffmpeg = new FFmpeg();
      console.log("Loading FFmpeg WASM core...");
      const baseURL = "https://cdn.jsdelivr.net/npm/@ffmpeg/core@0.12.6/dist/esm/";
      await ffmpeg.load({
        coreURL: await toBlobURL(`${baseURL}ffmpeg-core.js`, "text/javascript"),
        wasmURL: await toBlobURL(`${baseURL}ffmpeg-core.wasm`, "application/wasm")
      });
      console.log("FFmpeg WASM loaded successfully");
      this.ffmpeg = ffmpeg;
      this.isInitialized = true;
      console.log("FFmpegPreview initialized successfully");
    } catch (err) {
      console.error("Failed to initialize FFmpeg:", err);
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
    this._transcodingLoop(streamId);
  }
  async _transcodingLoop(streamId) {
    const stream = this.activeStreams.get(streamId);
    if (!stream || !stream.isRunning) return;
    try {
      console.log(`[${streamId}] Fetching stream...`);
      const response = await fetch(stream.streamUrl, {
        headers: { Authorization: `Basic ${stream.auth}` }
      });
      if (!response.ok) {
        throw new Error(`Stream fetch failed: ${response.status}`);
      }
      const arrayBuffer = await response.arrayBuffer();
      const buffer = new Uint8Array(arrayBuffer);
      console.log(`[${streamId}] Transcoding ${buffer.byteLength} bytes...`);
      this.ffmpeg.writeFile("input.h264", buffer);
      await this.ffmpeg.exec([
        "-i",
        "input.h264",
        "-vf",
        "scale=640:480",
        "-frames:v",
        "1",
        "-q:v",
        "5",
        "-f",
        "image2",
        "frame.jpg"
      ]);
      const frameData = this.ffmpeg.readFile("frame.jpg");
      console.log(`[${streamId}] Frame ready: ${frameData.byteLength} bytes`);
      if (stream.onFrame) {
        stream.onFrame(frameData);
      }
      this.ffmpeg.deleteFile("input.h264");
      this.ffmpeg.deleteFile("frame.jpg");
      if (stream.isRunning) {
        setTimeout(() => this._transcodingLoop(streamId), stream.frameInterval);
      }
    } catch (err) {
      console.error(`[${streamId}] Transcoding error:`, err);
      if (stream.isRunning) {
        setTimeout(() => this._transcodingLoop(streamId), 2e3);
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
    for (const [streamId] of this.activeStreams) {
      this.stopStream(streamId);
    }
    this.activeStreams.clear();
    this.isInitialized = false;
  }
};
window.FFmpegPreview = new FFmpegPreview();
//# sourceMappingURL=ffmpeg-preview.bundle.js.map
