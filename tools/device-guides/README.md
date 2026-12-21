# Device guide production

Aether Omni has [nine illustrated tutorials](../../docs/Device-guides.md). Each has the same exercise on GitHub, on the [website](https://12kareem2323-png.github.io/aether-omni/guides.html) and in the printable booklet.

## Update a lesson

Edit `lessons.json`. Keep the device ID stable because existing links and printed QR codes use it. Check actions and minimum operating systems against the tagged builds in `catalog.py`. Keep a source preview distinct from an installable download.

Use real screens with sample notes. The Mac lesson uses the existing desktop walkthrough. The eight shorter clips advance through the screenshots and carry the instructions on screen. The companion screens came from Xcode Simulator, the Android and Wear OS screens from emulators and the web demo from Chrome. Use the right label if you replace a capture. A foldable emulator cannot verify the hinge or pen on a physical Galaxy device.

Store new WebP screenshots under `docs/assets/guides/`. For a reused screenshot from `docs/assets/screens/`, prefix its stem with `screens/`. Give each step meaningful alternative text and describe exactly what is on screen. Keep private notes, account details and signing credentials out of the capture. Check the screenshot at its actual size and the slide at phone width before publishing.

## Build from the repository root

Use Python 3.12, FFmpeg with libx264, and Chromium. The static post build uses only the Python standard library. Rendering movies, the banner and the booklet is an offline authoring step. The site sends no video data until a visitor requests a clip.

```sh
python3 -m venv .venv
. .venv/bin/activate
python -m pip install playwright==1.66.0 segno==1.6.6
python -m playwright install chromium
# A single clip, or omit --device to rebuild the eight illustrated clips.
python tools/device-guides/render.py --device iphone
python tools/device-guides/cover.py
python tools/device-guides/build.py
python tools/device-guides/booklet.py
```

Use `--frames-only --frames /tmp/guide-stills` with `render.py` to review the slides first. The clip and its English WebVTT track share timings. The Mac MP4 and its WebVTT file stay under `docs/assets/`. Rebuild the post and HTML after updating the clips so the durations match. The website uses static HTML, CSS and optional JavaScript. Keep it readable with scripts disabled.

## Check and package

```sh
python tools/device-guides/build.py --check
python tests/web/device_guides.py
DEST=$(mktemp -d)
python tools/device-guides/package_guides.py "$DEST"
python -m zipfile -e "$DEST/"*.zip "$DEST/extracted"
python tests/web/device_guides.py --offline "$DEST/extracted/Aether Omni device guides/Start here.html"
```

For Safari engine checks, install Playwright WebKit and add `--browser webkit`. For a local Chrome or Chromium with H.264 playback, set `PLAYWRIGHT_CHROMIUM_EXECUTABLE` to its full path. Use `--base https://12kareem2323-png.github.io/aether-omni/` to check the deployed guide.

The offline ZIP uses an explicit file list. It embeds the caption text for browsers that restrict local file access and retains separate VTTs for external players. Check all nine PDF pages, scan the codes and verify the download checksums before sharing a new edition. The ZIP contains tutorials only. Software downloads stay on their own release pages.
