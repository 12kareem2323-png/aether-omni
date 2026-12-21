"""Make a portable guide archive. Use an explicit allowlist and no app binaries."""

import argparse
from html import escape
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile

from catalog import BOOK, DOCS, ROOT, SITE, VERSION, data, film, photo

NAME = "Aether-Omni-" + VERSION + "-Device-Guides"
FOLDER = "Aether Omni device guides/"
INTRO = (
    """Aether Omni · Device guides

Open Start here.html in your browser after extracting the entire folder.
Pick a device to read the steps or watch its video. You can also open
the nine MP4s in Videos, or print Aether-Omni-Device-Guides.pdf.
The English caption files sit beside their films. The companion and
browser guides have written instructions in the video itself.

The guides work offline. App downloads, the online demo, source projects
and installation documents require an internet connection.
This folder contains teaching materials only. For app downloads visit
"""
    + SITE
    + "guides.html\n"
)


def package(directory):
    directory.mkdir(exist_ok=True, parents=True)
    target = directory / (NAME + ".zip")
    lessons = data()
    page = (DOCS / "guides.html").read_text(encoding="utf-8")
    # file:// pages cannot always read sibling WebVTT files. Use a local
    # text track in the offline edition and keep the original VTTs for players.
    tracks = []
    files = {
        f: DOCS / f
        for f in (
            "guides.js",
            "guides.css",
            "assets/icon.png",
            "assets/northern-lights.webp",
            "assets/dm-sans.woff2",
            "assets/instrument-serif-italic.woff2",
            "assets/DM-Sans-OFL.txt",
            "assets/Instrument-Serif-OFL.txt",
            "assets/guides/desk-to-wrist.jpg",
        )
    }
    files["LICENSE"] = ROOT / "LICENSE"
    files[BOOK] = DOCS / "assets" / "guides" / BOOK
    page = page.replace("assets/guides/" + BOOK, BOOK)
    for i, lesson in enumerate(lessons, 1):
        for image in [lesson["hero"]] + [s["photo"] for s in lesson["steps"]]:
            files[photo(image)] = DOCS / photo(image)
        src = film(lesson)
        name = f"Videos/{i:02}-{lesson['id']}"
        for ext in [".mp4", ".vtt"]:
            page = page.replace(src + ext, name + ext)
            files[name + ext] = DOCS / (src + ext)
        caption = files[name + ".vtt"].read_text(encoding="utf-8")
        tracks.append(f'<template data-vtt="{name}.vtt">{escape(caption)}</template>')
    page = page.replace("</body>", "\n".join(tracks) + "\n</body>")
    assert "file:///" not in page and "/Users/" not in page
    with ZipFile(target, "w", compression=ZIP_DEFLATED, compresslevel=6) as archive:
        archive.writestr(FOLDER + "Start here.html", page)
        archive.writestr(FOLDER + "Read me.txt", INTRO)
        for name, src in sorted(files.items()):
            assert src.is_file() and src.resolve().is_relative_to(ROOT), src
            archive.write(src, FOLDER + name)
    with ZipFile(target) as archive:
        assert archive.testzip() is None
        assert len(
            [name for name in archive.namelist() if name.endswith(".mp4")]
        ) == len(lessons)
        print(
            target.name,
            len(archive.namelist()),
            "files,",
            target.stat().st_size,
            "bytes",
        )


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("directory", type=Path)
    package(parser.parse_args().directory)
