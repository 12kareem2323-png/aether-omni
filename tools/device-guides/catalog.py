"""Single source for the GitHub post, interactive guide and illustrated clips."""

import json
import re
from html import escape
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
DOCS = ROOT / "docs"
MEDIA = DOCS / "assets" / "guides"
REPO = "https://github.com/12kareem2323-png/aether-omni"
SITE = "https://12kareem2323-png.github.io/aether-omni/"
VERSION = "0.12.0"
APPLE = "v" + VERSION
ANDROID = "android-" + APPLE
TOUR = "device-guides-" + VERSION
BOOK = "Aether-Omni-Device-Guides.pdf"
MAC = REPO + "/blob/" + APPLE + "/"
DROID = REPO + "/blob/" + ANDROID + "/docs/Android.md"
LINKS = {
    "mac": REPO + "/releases/tag/" + APPLE,
    "macVerify": MAC + "docs/Mac-release.md#check-an-archive",
    "macManual": MAC + "apps/apple/Demo/README.md",
    "apple": MAC + "docs/Mobile.md#run-the-companion",
    "appleSrc": REPO + "/archive/refs/tags/" + APPLE + ".zip",
    "appleWatch": MAC + "docs/Mobile.md#capture-a-thought-from-your-wrist",
    "appleSketch": MAC + "docs/Mobile.md#try-one-class",
    "appleLab": MAC + "docs/Mobile.md#make-a-beam-note",
    "android": REPO + "/releases/tag/" + ANDROID,
    "install": DROID + "#install-on-a-phone-tablet-or-foldable",
    "editions": DROID + "#choose-a-download",
    "watchInstall": DROID + "#install-on-a-watch",
    "wearApk": REPO
    + "/releases/download/"
    + ANDROID
    + "/Aether-Omni-"
    + VERSION
    + "-WearOS.apk",
    "androidTests": DROID + "#what-was-tested",
    "beamZip": REPO + "/releases/download/" + APPLE + "/Aether-Beam-Lab.zip",
    "webDemo": SITE + "#notebook",
    "webLab": SITE + "#beam",
}


def markup(text):
    """Only the three inline styles used in lessons.json. Treat everything else as text."""
    text = escape(text)
    text = re.sub(r"\*\*(.+?)\*\*", r"<strong>\1</strong>", text)
    text = re.sub(r"\*(.+?)\*", r"<em>\1</em>", text)
    return re.sub(r"`(.+?)`", r"<code>\1</code>", text)


def literal(text):
    return re.sub(r"[*`]", "", text)


def photo(name):
    return "assets/" + (name if "/" in name else "guides/" + name) + ".webp"


def film(item):
    return (
        "assets/aether-in-60-seconds"
        if item["id"] == "mac"
        else "assets/guides/" + item["id"]
    )


def data():
    lessons = json.loads((HERE / "lessons.json").read_text(encoding="utf-8"))
    for lesson in lessons:
        for step in lesson["steps"]:
            for name in (lesson["hero"], step["photo"]):
                if not (DOCS / photo(name)).is_file():
                    raise FileNotFoundError(name)
        if "heroAlt" not in lesson:
            lesson["heroAlt"] = next(
                s["alt"] for s in lesson["steps"] if s["photo"] == lesson["hero"]
            )
        for label, key in lesson["links"]:
            if not label or key not in LINKS:
                raise ValueError(key)
    return lessons
