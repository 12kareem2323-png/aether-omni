"""Exercise the same local server as the Finder launcher, without opening a tab."""
from http.client import HTTPConnection
from pathlib import Path
import sys
import tempfile
from threading import Thread
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts"))
from preview_studio import Preview, ThreadingHTTPServer, site_files


class PreviewTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.path = Path(tmp.name) / "docs"
        assets = self.path / "assets"
        assets.mkdir(parents=True)
        (self.path / "index.html").write_bytes(b"home")
        (self.path / "demo.js").write_bytes(b"script")
        (assets / "film.mp4").write_bytes(b"0123456789")
        (assets / ".hidden").write_bytes(b"private")
        private = self.path.parent / "notes.md"
        private.write_bytes(b"private")
        (assets / "link.txt").symlink_to(private)
        self.http = ThreadingHTTPServer(("127.0.0.1", 0), Preview)
        self.http.files = site_files(self.path)
        thread = Thread(target=self.http.serve_forever, args=(0.05,), daemon=True)
        thread.start()
        self.addCleanup(self.http.server_close)
        self.addCleanup(thread.join, 1)
        self.addCleanup(self.http.shutdown)

    def get(self, path, method="GET", **extra):
        connection = HTTPConnection(*self.http.server_address, timeout=4)
        try:
            connection.request(method, path, headers=extra)
            response = connection.getresponse()
            return response.status, response.headers, response.read()
        finally:
            connection.close()

    def test_host_and_paths(self):
        self.assertEqual(self.get("/")[2], b"home")
        self.assertEqual(self.get("/demo.js?version=4")[2], b"script")
        self.assertEqual(self.get("/", Host="example.invalid")[0], 403)
        for path in ("/assets/", "/../notes.md", "/%2e%2e/notes.md", "/assets/link.txt", "/assets/.hidden"):
            self.assertEqual(self.get(path)[0], 404)
        script = self.path / "demo.js"
        script.unlink()
        script.symlink_to(self.path.parent / "notes.md")
        self.assertEqual(self.get("/demo.js")[0], 404)

    def test_seek(self):
        film = "/assets/film.mp4"
        status, meta, body = self.get(film, "HEAD")
        self.assertEqual((status, meta["Content-Type"], meta["Content-Length"], body), (200, "video/mp4", "10", b""))
        self.assertEqual(self.get(film)[2], b"0123456789")
        for value, expected in [("1-3", b"123"), ("-2", b"89"), ("9-", b"9"), ("8-50", b"89")]:
            code, info, block = self.get(film, Range="bytes=" + value)
            self.assertEqual((code, int(info["Content-Length"]), block), (206, len(expected), expected))
            self.assertTrue(info["Content-Range"].endswith("/10"))
        for value in ("11-", "-0", "7-3", "1-2,3-4", "5--3", "-", "x"):
            code, info, _ = self.get(film, Range="bytes=" + value)
            self.assertEqual((code, info["Content-Range"]), (416, "bytes */10"))


if __name__ == "__main__":
    unittest.main()
