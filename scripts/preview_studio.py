#!/usr/bin/env python3
"""Serve just the static Aether preview on loopback, with media seeking."""
import argparse
import mimetypes
import re
import webbrowser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import unquote, urlsplit


def site_files(folder):
    root = folder.resolve(strict=True)
    # Never map requests into the surrounding project or a linked vault.
    files = {}
    for path in root.rglob("*"):
        item = path.relative_to(root)
        if any(part.startswith(".") for part in item.parts):
            continue
        if item.parts[0] != "assets" and not (
            len(item.parts) == 1 and (item.name == "index.html" or item.suffix in {".css", ".js"})
        ):
            continue
        if path.is_file() and path.resolve() == path:
            files["/" + item.as_posix()] = path
    files["/"] = files["/index.html"]
    return files


def bounds(header, size):
    if not header:
        return 0, size
    match = re.fullmatch(r"bytes=(\d*)-(\d*)", header.strip())
    if not match or not any(match.groups()):
        raise ValueError
    start, last = match.groups()
    if not start:
        start, end = max(0, size - int(last)), size
    else:
        start, end = int(start), min(size, int(last) + 1) if last else size
    if start >= end:
        raise ValueError
    return start, end


class Preview(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_HEAD(self):
        self.do_GET()

    def do_GET(self):
        if self.headers.get("Host") != "127.0.0.1:%d" % self.server.server_port:
            self.send_error(403)
            return
        resource = self.server.files.get(unquote(urlsplit(self.path).path))
        if resource is None or not resource.is_file() or resource.resolve() != resource:
            self.send_error(404)
            return
        size = resource.stat().st_size
        requested = self.headers.get("Range")
        try:
            start, end = bounds(requested, size)
        except ValueError:
            self.send_response(416)
            self.send_header("Content-Range", "bytes */%d" % size)
            self.end_headers()
            return
        kind = {".js": "text/javascript", ".vtt": "text/vtt", ".woff2": "font/woff2"}.get(resource.suffix)
        self.send_response(206 if requested else 200)
        self.send_header("Content-Type", kind or mimetypes.guess_type(str(resource))[0] or "application/octet-stream")
        self.send_header("Content-Length", str(end - start))
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("Cache-Control", "no-cache")
        self.send_header("Cross-Origin-Resource-Policy", "same-origin")
        self.send_header("X-Content-Type-Options", "nosniff")
        if requested:
            self.send_header("Content-Range", "bytes %d-%d/%d" % (start, end - 1, size))
        self.end_headers()
        if self.command == "HEAD":
            return
        try:
            with resource.open("rb") as stream:
                stream.seek(start)
                while start < end:
                    chunk = stream.read(min(end - start, 65536))
                    if not chunk:
                        break
                    self.wfile.write(chunk)
                    start += len(chunk)
        except (ConnectionResetError, BrokenPipeError):
            pass  # The browser can seek or dismiss the film during transfer.


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--site", type=Path, default=Path(__file__).resolve().parents[1] / "docs")
    parser.add_argument("--port", type=int, default=46440)
    parser.add_argument("--open", action="store_true")
    options = parser.parse_args()
    try:
        server = ThreadingHTTPServer(("127.0.0.1", options.port), Preview)
    except OSError as error:
        parser.error(f"Could not open port {options.port}. {error.strerror}. Try --port 46441.")
    with server:
        server.files = site_files(options.site)
        url = f"http://127.0.0.1:{server.server_port}/"
        print(f"Aether Studio   {url}\nPress Control-C to stop the preview.", flush=True)
        if options.open:
            webbrowser.open(url)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass


if __name__ == "__main__":
    main()
