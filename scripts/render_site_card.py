"""Regenerate the website sharing card from this release's local product captures."""
from base64 import b64encode
from html import escape
from os import getenv
from pathlib import Path
import json
import re

from playwright.sync_api import sync_playwright


def render():
    docs = Path(__file__).resolve().parents[1] / "docs"
    page = (docs / "index.html").read_text(encoding="utf-8")
    meta = json.loads(page.split('<script type="application/ld+json">', 1)[1].split("</script>", 1)[0])
    app = next(rec for rec in meta["@graph"] if rec["@type"] == "SoftwareApplication")
    version = app["softwareVersion"]
    assert re.fullmatch(r"\d+\.\d+\.\d+", version)
    dest = docs / "assets/screens" / ("aether-" + version + ".jpg")
    # Inline the allowlisted assets. No server and no support for remote URLs.
    assets = {"dm-sans.woff2": "font/woff2", "studio/blue-hour.webp": "image/webp",
              "icon.png": "image/png", "screens/mac.webp": "image/webp", "screens/lab.webp": "image/webp"}
    with sync_playwright() as pw:
        browser = pw.chromium.launch(executable_path=getenv("PLAYWRIGHT_CHROMIUM_EXECUTABLE"))
        try:
            view = browser.new_page(viewport={"width": 1200, "height": 630}, device_scale_factor=1)
            card = """
<!doctype html><html lang="en"><meta charset="utf-8">
<style>
@font-face { font-family: Aether; src: url('dm-sans.woff2') format('woff2'); font-weight:100 1000; }
* { box-sizing:border-box; }
body { margin:0; background:#171721; font:400 26px/1.4 Aether; color:#ededf3; }
.mountains { position:absolute; inset:0; width:100%; height:100%; object-fit:cover; opacity:.36; }
header,main,footer { position:absolute; left:62px; }
header { top:63px; display:flex; gap:16px; align-items:center; font-weight:530; letter-spacing:-.02em; }
header img { width:52px; height:52px; }
main { top:197px; }
h1 { margin:0; font-size:73px; line-height:1.03; font-weight:480; letter-spacing:-.035em; }
p { font-size:23px; line-height:1.44; margin:26px 0 0; color:#ededf3; }
footer { bottom:66px; font-size:20px; font-weight:480; }
.mac { position:absolute; top:102px; left:438px; width:842px; }
.phone { position:absolute; top:232px; right:48px; width:162px; border:5px solid #272735; border-radius:25px; }
</style>
<img class="mountains" src="studio/blue-hour.webp" alt="">
<header><img src="icon.png" alt="">Aether Omni</header>
<main><h1>Think on<br>the page.</h1><p>Write, sketch and connect<br>your class notes.</p></main>
<footer>Mac preview · """ + escape(version) + """</footer>
<img class="mac" src="screens/mac.webp" alt="">
<img class="phone" src="screens/lab.webp" alt="">
</html>"""
            for name, mime in assets.items():
                data = b64encode((docs / "assets" / name).read_bytes()).decode()
                card = card.replace(name, f"data:{mime};base64,{data}")
            view.set_content(card, timeout=8000)
            view.evaluate("Promise.all([...Array.from(document.images, i => i.decode()),document.fonts.ready])")
            assert view.evaluate("document.fonts.check('480 73px Aether')")
            view.screenshot(path=dest, type="jpeg", quality=95)
            print(dest.name)
        finally:
            browser.close()


if __name__ == "__main__":
    render()
