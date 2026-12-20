"""Check that docs, both Apple projects and (optionally) packaged files agree."""
import argparse
import hashlib
from html.parser import HTMLParser
import json
from pathlib import Path
import plistlib
import re
from urllib.parse import unquote, urlsplit
from zipfile import ZipFile


ROOT = Path(__file__).resolve().parents[2]
DOCS = ROOT / "docs"
REPO = "https://github.com/12kareem2323-png/aether-omni"
SITE = "https://12kareem2323-png.github.io/aether-omni/"


class References(HTMLParser):
    def __init__(self):
        super().__init__()
        self.targets = set()
        self.refs = set()
        self.anchor = None
        self.package_sizes = {}

    def handle_starttag(self, tag, attrs):
        if tag == "a":
            self.anchor = dict(attrs).get("href")
        for key, val in attrs:
            if key == "id":
                self.targets.add(val)
            if key in ("src", "href", "poster") and val:
                self.refs.add(val)

    def handle_endtag(self, tag):
        if tag == "a":
            self.anchor = None

    def handle_data(self, data):
        if self.anchor and self.anchor.endswith(".zip") and data.strip().endswith(" MB"):
            assert self.anchor not in self.package_sizes, self.anchor
            self.package_sizes[self.anchor] = data.strip()


def check_website():
    text = (DOCS / "index.html").read_text(encoding="utf-8")
    readme = (ROOT / "README.md").read_text(encoding="utf-8")
    refs = References()
    refs.feed(text)
    for url in refs.refs:
        address = urlsplit(url)
        if address.scheme or address.netloc:
            continue
        if address.path:
            file = (DOCS / unquote(address.path)).resolve()
            if address.path == "./":
                file /= "index.html"
            assert file.is_relative_to(DOCS) and file.is_file(), url
        elif address.fragment:
            assert unquote(address.fragment) in refs.targets, url

    metadata = json.loads(text.split('<script type="application/ld+json">', 1)[1].split("</script>", 1)[0])
    app = next(node for node in metadata["@graph"] if node["@type"] == "SoftwareApplication")
    version = app["softwareVersion"]
    assert re.fullmatch(r"\d+\.\d+\.\d+", version)
    assert app["downloadUrl"] == f"{REPO}/releases/tag/v{version}"
    share = f"assets/screens/aether-{version}.jpg"
    assert (DOCS / share).is_file() and SITE + share in text and "docs/" + share in readme
    for image in re.findall(r'docs/(assets/screens/[\w.-]+)', readme):
        assert (DOCS / image).is_file(), image

    mac = (ROOT / "scripts/build_mac_demo.sh").read_text()
    build = re.search(r"<key>CFBundleVersion</key><string>(\d+)</string>", mac)[1]
    assert f"<key>CFBundleShortVersionString</key><string>{version}</string>" in mac
    project = ROOT / "apps/apple/Companion"
    for key, value in (("MARKETING_VERSION", version), ("CURRENT_PROJECT_VERSION", build)):
        assert f"{key}: {value}" in (project / "project.yml").read_text()
        props = re.findall(key + r" = ([\d.]+);", (project / "Aether.xcodeproj/project.pbxproj").read_text())
        assert props and set(props) == {value}, (key, props, value)
    assert f"Mac preview {version} · Build {build}" in text
    assert f"{version} · Build {build}" in readme

    release = f"{REPO}/releases/download/v{version}/"
    for line in [text, readme, (DOCS / "Mac-release.md").read_text()]:
        for tag in re.findall(re.escape(REPO) + r"/(?:releases/(?:download|tag)|blob)/v([\d.]+)", line):
            assert tag == version, tag
    for url in refs.refs:
        prefix = f"{REPO}/blob/v{version}/"
        if url.startswith(prefix):
            assert (ROOT / urlsplit(url[len(prefix):]).path).is_file(), url
    packages = {f"Aether-Omni-{version}-build-{build}-macOS-{arch}.zip" for arch in ("arm64", "x86_64")}
    sizes = {name: refs.package_sizes.get(release + name, "") for name in packages}
    for name, size in sizes.items():
        assert re.fullmatch(r"\d+\.\d MB", size), f"Missing or invalid Mac ZIP size for {name}: {size}"
    downloads = packages | {name + ".sha256" for name in packages}
    downloads |= {"Aether-Omni-in-60-seconds.mp4", "Aether-Omni-60s-Feed.mp4",
                  "Aether-Omni-in-60-seconds.srt", "Aether-Beam-Lab.zip"}
    expected = {release + item for item in downloads}
    actual = {url for url in refs.refs if url.startswith(release)}
    assert actual == expected, actual ^ expected
    downloads.add("Aether-Physics-Studio.zip")
    for item in downloads:
        assert release + item in readme, item
    print(f"Version {version}, build {build} · {len(refs.refs)} page references · {len(downloads)} release files")
    return version, build, downloads, sizes


def check_archives(folder, version, build, downloads, sizes):
    for name in sorted(downloads):
        file = folder / name
        assert file.stat().st_size > 0
        if name in sizes:
            expected = f"{file.stat().st_size / 1_000_000:.1f} MB"
            assert sizes[name] == expected, f"{name} shows {sizes[name]}, expected {expected}"
            h = hashlib.sha256()
            with file.open("rb") as data:
                for part in iter(lambda: data.read(1024 * 1024), b""):
                    h.update(part)
            assert (folder / (name + ".sha256")).read_text().strip() == f"{h.hexdigest()}  {name}"
            with ZipFile(file) as app:
                meta = plistlib.loads(app.read("Aether Omni.app/Contents/Info.plist"))
                assert meta["CFBundleVersion"] == build and meta["CFBundleShortVersionString"] == version
        elif name.endswith(".zip"):
            if name == "Aether-Physics-Studio.zip":
                assert file.read_bytes() == (DOCS / "assets" / name).read_bytes(), name
            with ZipFile(file) as kit:
                assert kit.testzip() is None
                for member in kit.namelist():
                    path = Path(member)
                    assert not path.is_absolute() and all(not p.startswith(".") for p in path.parts)
                if name == "Aether-Beam-Lab.zip":
                    notes = [f for f in kit.namelist() if f.endswith(".md")]
                    assert len(notes) == 3
                    sketch = kit.read("Beam Lab/Mechanics/Balancing a beam.md").decode()
                    asset = re.search(r"!\[Sketch\]\(([^)]+)\)", sketch)[1]
                    assert kit.read("Beam Lab/Mechanics/" + asset).startswith(b"\x89PNG")
                    assert kit.read("Beam Lab/Mechanics/" + asset.replace(".png", ".drawing"))
    print("Release ZIP metadata, download sizes, samples and checksums agree.")


if __name__ == "__main__":
    args = argparse.ArgumentParser()
    args.add_argument("--archives", type=Path)
    folder = args.parse_args().archives
    manifest = check_website()
    if folder:
        check_archives(folder, *manifest)
