import esbuild from 'esbuild';
import path from 'path';
import { fileURLToPath } from 'url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));

const isProduction = process.env.NODE_ENV === 'production';

async function build() {
  try {
    // Build main FFmpeg preview module with FFmpeg bundled
    await esbuild.build({
      entryPoints: [path.join(__dirname, 'src/ffmpeg-preview.js')],
      bundle: true,
      outfile: path.join(__dirname, 'app/ffmpeg-preview.bundle.js'),
      platform: 'browser',
      format: 'esm',
      minify: isProduction,
      sourcemap: !isProduction,
      external: [],
    });

    console.log('✓ Build complete (ESM with FFmpeg bundled, main thread only)');
  } catch (err) {
    console.error('Build failed:', err);
    process.exit(1);
  }
}

build();
