import argparse
import base64
import functools
import hashlib
import http.client
import http.server
import io
import json
from pathlib import Path
import socket
import ssl
import subprocess
import tarfile
import threading
import time
import urllib.error
import urllib.request
import webbrowser


APP_DIR = Path(__file__).resolve().parent / "app"
PREVIEW_SAMPLE_SECONDS = 0.75
PREVIEW_SAMPLE_LIMIT = 4 * 1024 * 1024
PREVIEW_PACKAGES = {
    "ffmpeg": ("0.12.15", "1C8Obr4GsN3xw+/1Ww6PFM84wSQAGsdoTuTWPOj2OizsRDLT4CXTaVjPhkw6ARyDus1B9X/L2LiXHqYYsGnRFw=="),
    "core-mt": ("0.12.10", "atyRTOpa58bLCIgd6GXBZAXWyWD3AUoQyzxqjvGhp9MuSzdILtOTI62ffLswBsCnLq15lQ8IETHUpm1oe4V9FQ=="),
}


def install_preview():
    for package, (version, integrity) in PREVIEW_PACKAGES.items():
        url = f"https://registry.npmjs.org/@ffmpeg/{package}/-/{package}-{version}.tgz"
        print(f"Downloading @ffmpeg/{package}@{version}...")
        with urllib.request.urlopen(url, timeout=30) as response:
            archive_bytes = response.read()
        digest = base64.b64encode(hashlib.sha512(archive_bytes).digest()).decode("ascii")
        if digest != integrity:
            raise ValueError(f"Integrity check failed for @ffmpeg/{package}")
        destination = APP_DIR / "vendor" / package
        destination.mkdir(parents=True, exist_ok=True)
        with tarfile.open(fileobj=io.BytesIO(archive_bytes), mode="r:gz") as archive:
            for member in archive:
                path = Path(member.name)
                if member.isfile() and path.parent == Path("package/dist/esm") and path.suffix in {".js", ".wasm"}:
                    with archive.extractfile(member) as asset:
                        (destination / path.name).write_bytes(asset.read())


def get_ip():
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
        try:
            s.connect(("8.8.8.8", 80))
        except OSError:
            return None
        return s.getsockname()[0]


def launch_edge_app(url: str):
    """
    Launch Microsoft Edge in app mode and return the Popen object.
    Returns None if Edge couldn't be launched this way.
    """
    candidates = [
        "msedge",  # if on PATH
        r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
        r"C:\Program Files\Microsoft\Edge\Application\msedge.exe",
    ]

    for exe in candidates:
        try:
            # --app launches a dedicated app-style window/process
            return subprocess.Popen([exe, f"--app={url}"])
        except FileNotFoundError:
            continue
        except Exception as e:
            print(f"Failed launching Edge via {exe}: {e}")
            continue

    return None


class PTZHandler(http.server.SimpleHTTPRequestHandler):
    extensions_map = {**http.server.SimpleHTTPRequestHandler.extensions_map, ".wasm": "application/wasm"}

    def end_headers(self):
        self.send_header("Cross-Origin-Opener-Policy", "same-origin")
        self.send_header("Cross-Origin-Embedder-Policy", "require-corp")
        super().end_headers()

    def preview_stream(self):
        try:
            length = int(self.headers.get("Content-Length", "0"))
            if not 0 < length <= 4096:
                raise ValueError
            settings = json.loads(self.rfile.read(length))
            host = settings["ip"].strip()
            if not host or any(char in host for char in "/\\@?#") or any(char.isspace() for char in host):
                raise ValueError
            credentials = base64.b64encode(
                f"{settings.get('user', 'admin')}:{settings.get('pass', '')}".encode("utf-8")
            ).decode("ascii")
            request = urllib.request.Request(
                f"http://{host}/livestream/11",
                headers={"Authorization": f"Basic {credentials}"},
            )
        except (ValueError, KeyError, TypeError, AttributeError):
            self.send_error(400, "Invalid camera request")
            return

        try:
            stream = urllib.request.urlopen(request, timeout=5)
        except (OSError, http.client.HTTPException):
            self.send_error(502, "Camera stream unavailable")
            return

        with stream:
            try:
                self.connection.settimeout(5)
                self.send_response(200)
                self.send_header("Content-Type", "application/octet-stream")
                self.send_header("X-Content-Type-Options", "nosniff")
                self.send_header("Cache-Control", "no-store, no-transform")
                self.end_headers()
                sample = bytearray()
                deadline = time.monotonic() + PREVIEW_SAMPLE_SECONDS
                while True:
                    chunk = stream.read1(min(65536, PREVIEW_SAMPLE_LIMIT - len(sample)))
                    sample.extend(chunk)
                    if not chunk or len(sample) == PREVIEW_SAMPLE_LIMIT or time.monotonic() >= deadline:
                        if sample:
                            self.wfile.write(len(sample).to_bytes(4, "big"))
                            self.wfile.write(sample)
                            sample.clear()
                        deadline = time.monotonic() + PREVIEW_SAMPLE_SECONDS
                    if not chunk:
                        break
            except (OSError, http.client.HTTPException):
                pass

    def do_POST(self):
        if self.path == "/preview":
            self.preview_stream()
            return
        if self.path != "/ptz":
            self.send_error(404)
            return

        try:
            length = int(self.headers.get("Content-Length", "0"))
            request = json.loads(self.rfile.read(length).decode("utf-8"))
            ip = str(request.get("ip", "")).strip()
            path = str(request.get("path", "")).strip()
            user = str(request.get("user", "admin"))
            password = str(request.get("pass", ""))

            if not ip or not path.startswith("/"):
                self.send_error(400, "Invalid camera request")
                return

            credentials = base64.b64encode(f"{user}:{password}".encode("utf-8")).decode("ascii")
            proxy_request = urllib.request.Request(
                f"http://{ip}{path}",
                headers={"Authorization": f"Basic {credentials}"},
                method="GET",
            )
            try:
                with urllib.request.urlopen(proxy_request, timeout=3) as response:
                    status = response.status
            except urllib.error.HTTPError as error:
                status = error.code

            body = json.dumps({"ok": 200 <= status < 400, "status": status}).encode("utf-8")
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        except Exception as error:
            body = json.dumps({"ok": False, "error": str(error)}).encode("utf-8")
            self.send_response(502)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)


parser = argparse.ArgumentParser()
parser.add_argument("--server", action="store_true", help="Only start server.")
parser.add_argument("--install-preview", action="store_true", help="Download and verify the browser preview assets, then exit.")
parser.add_argument("--cert", help="Trusted HTTPS certificate for LAN access.")
parser.add_argument("--key", help="Private key for the HTTPS certificate.")
args = parser.parse_args()

if args.install_preview:
    install_preview()
    parser.exit(message="Browser preview assets installed.\n")
if bool(args.cert) != bool(args.key):
    parser.error("--cert and --key must be supplied together")

scheme = "https" if args.cert else "http"
lan_ip = get_ip()
lan_url = f"{scheme}://{lan_ip}:8080" if lan_ip else None
url = lan_url if args.cert and lan_url else f"{scheme}://localhost:8080"
handler = functools.partial(PTZHandler, directory=APP_DIR)
httpd = http.server.ThreadingHTTPServer(("0.0.0.0", 8080), handler)
if args.cert:
    tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    tls.load_cert_chain(args.cert, args.key)
    httpd.socket = tls.wrap_socket(httpd.socket, server_side=True)

print(f"Open SimplePTZ by pointing your browser to \033[1m{url}\033[0m")
if lan_url and url != lan_url:
    print(f"LAN controls without video preview: {lan_url}")
print("Press Ctrl+C to stop.")

if args.server:
    # Server-only mode: existing behavior
    try:
        httpd.serve_forever()
    except KeyboardInterrupt:
        print("\nExiting.")
    finally:
        httpd.server_close()
else:
    # App mode: run server in background, open Edge app, stop server when app exits
    server_thread = threading.Thread(target=httpd.serve_forever, daemon=True)
    server_thread.start()

    edge_proc = launch_edge_app(url)

    if edge_proc is None:
        print("Could not launch Edge app mode. Falling back to default browser.")
        webbrowser.open(url)
        print("Press Ctrl+C to stop.")
        try:
            while True:
                # Keep process alive while server runs
                server_thread.join(timeout=1)
        except KeyboardInterrupt:
            print("\nExiting.")
        finally:
            httpd.shutdown()
            httpd.server_close()
    else:
        print("Opened Edge app window. Server will stop when app window exits.")
        try:
            edge_proc.wait()
        except KeyboardInterrupt:
            print("\nInterrupted; closing.")
            try:
                edge_proc.terminate()
            except Exception:
                pass
        finally:
            httpd.shutdown()
            httpd.server_close()
            print("Edge app exited. Server stopped.")
