import argparse
import base64
import functools
import http.server
import json
import socket
import subprocess
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
import webbrowser


def get_ip():
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
        s.connect(("8.8.8.8", 80))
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
    def do_GET(self):
        parsed = urllib.parse.urlparse(self.path)
        if parsed.path != "/preview":
            super().do_GET()
            return

        params = urllib.parse.parse_qs(parsed.query)
        ip = params.get("ip", [""])[0].strip()
        user = params.get("user", ["admin"])[0]
        password = params.get("pass", [""])[0]
        if not ip:
            self.send_error(400, "Missing camera IP")
            return

        credentials = base64.b64encode(f"{user}:{password}".encode("utf-8")).decode("ascii")
        command = [
            "ffmpeg", "-hide_banner", "-loglevel", "error",
            "-fflags", "nobuffer", "-timeout", "5000000",
            "-reconnect", "1", "-reconnect_streamed", "1", "-reconnect_delay_max", "5",
            "-headers", f"Authorization: Basic {credentials}\r\n",
            "-i", f"http://{ip}/livestream/11",
            "-an", "-sn", "-vf", "scale=640:-2", "-r", "15", "-q:v", "5",
            "-f", "mjpeg", "pipe:1",
        ]

        try:
            subprocess.Popen(["ffmpeg", "-version"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).wait(timeout=2)
        except FileNotFoundError:
            self.send_error(500, "FFmpeg is required for video preview")
            return

        self.send_response(200)
        self.send_header("Content-Type", "multipart/x-mixed-replace; boundary=frame")
        self.send_header("Cache-Control", "no-store")
        self.end_headers()

        process = None
        try:
            while True:
                try:
                    process = subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
                except OSError:
                    break

                buffer = b""
                try:
                    while process.poll() is None:
                        chunk = process.stdout.read(4096)
                        if not chunk:
                            break
                        buffer += chunk
                        while True:
                            start = buffer.find(b"\xff\xd8")
                            end = buffer.find(b"\xff\xd9", start + 2)
                            if start < 0 or end < 0:
                                break
                            frame = buffer[start:end + 2]
                            buffer = buffer[end + 2:]
                            self.wfile.write(b"--frame\r\nContent-Type: image/jpeg\r\nContent-Length: " + str(len(frame)).encode("ascii") + b"\r\n\r\n")
                            self.wfile.write(frame + b"\r\n")
                            self.wfile.flush()
                except (BrokenPipeError, ConnectionResetError):
                    break

                process.wait()
                time.sleep(2)
        finally:
            if process is not None and process.poll() is None:
                process.terminate()
                try:
                    process.wait(timeout=2)
                except subprocess.TimeoutExpired:
                    process.kill()

    def do_POST(self):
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
args = parser.parse_args()

url = f"http://{get_ip()}:8080"
handler = functools.partial(PTZHandler, directory="app")
httpd = http.server.ThreadingHTTPServer(("0.0.0.0", 8080), handler)

print(f"Open SimplePTZ by pointing your browser to \033[1m{url}\033[0m")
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
