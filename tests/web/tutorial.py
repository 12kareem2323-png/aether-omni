"""Check the actual Mac film on the web player, both cold and after a seek."""
import io
import json
import os
from functools import partial
from http.server import ThreadingHTTPServer
from pathlib import Path
from threading import Thread
from urllib.parse import urlsplit
from xml.etree import ElementTree
from zipfile import ZipFile

from playwright.sync_api import expect, sync_playwright
from study_desk import Handler


class MediaHandler(Handler):
    # Match a browser's single-range media requests to a static site.
    def do_GET(self):
        if self.path.endswith(".mp4") and self.headers.get("Range", "").startswith("bytes="):
            data = Path(self.translate_path(self.path)).read_bytes()
            start, _, end = self.headers["Range"][6:].partition("-")
            first, last = int(start or 0), min(len(data)-1, int(end or len(data)-1))
            if not 0 <= first <= last:
                self.send_error(416)
                return
            self.send_response(206)
            self.send_header("Content-Type", "video/mp4")
            self.send_header("Accept-Ranges", "bytes")
            self.send_header("Content-Range", f"bytes {first}-{last}/{len(data)}")
            self.send_header("Content-Length", str(last-first+1))
            self.end_headers()
            try:
                self.wfile.write(data[first:last+1])
            except (ConnectionResetError, BrokenPipeError):
                pass  # Chromium released this range when the user sought elsewhere.
            return
        super().do_GET()


def check_downloads(page):
    """Every link advertised for this release must agree with its metadata."""
    graph = json.loads(page.locator('script[type="application/ld+json"]').text_content())["@graph"]
    app = next(record for record in graph if record["@type"] == "SoftwareApplication")
    version = app["softwareVersion"]
    prefix = "https://github.com/12kareem2323-png/aether-omni/releases/"
    tag = prefix + "tag/v" + version
    assert app["downloadUrl"] == tag
    downloads = page.locator("#download")
    expect(downloads.get_by_role("link", name="Release notes and checksums")).to_have_attribute("href", tag)
    expect(downloads.get_by_role("link", name="Download for Android or Wear OS")).to_have_attribute("href", "#android-downloads")
    info = page.locator("#download p").filter(has_text="Mac preview").inner_text()
    assert f"Mac preview {version} · Build " in info
    expect(page.locator("#performance a")).to_have_attribute(
        "href", f"https://github.com/12kareem2323-png/aether-omni/blob/v{version}/docs/Performance.md"
    )
    expect(page.locator("#performance")).to_contain_text("Use lighter effects")
    expect(page.locator("#performance")).to_contain_text("keep glass at the top")
    expect(page.locator("#performance")).to_contain_text("Page Tools")
    build = info.split("Build ")[1].split()[0]
    assert build.isdecimal()
    origin = f"{prefix}download/v{version}/"
    verification = page.locator("#download .download-check")
    summary = verification.locator("summary")
    expect(summary).to_have_text("Verify your download")
    summary.press("Enter")
    expect(verification.locator("a[download]")).to_have_count(2)
    expect(verification.get_by_role("link", name="verification steps")).to_have_attribute(
        "href", f"https://github.com/12kareem2323-png/aether-omni/blob/v{version}/docs/Mac-release.md#check-an-archive"
    )
    for kind, arch in (("primary", "arm64"), ("intel", "x86_64")):
        asset = f"Aether-Omni-{version}-build-{build}-macOS-{arch}.zip"
        expect(page.locator(f"#download a.{kind}")).to_have_attribute("href", origin + asset)
        name = "Apple silicon" if arch == "arm64" else "Intel"
        checksum = verification.get_by_role("link", name=f"{name} SHA-256", exact=True)
        expect(checksum).to_be_visible()
        expect(checksum).to_have_attribute("href", origin + asset + ".sha256")
    assert page.evaluate("document.documentElement.scrollWidth <= innerWidth")
    summary.press("Space")
    expect(verification.locator("a[download]").first).to_be_hidden()
    return origin


def exercise(browser, base, width):
    page = browser.new_page(viewport={"width": width, "height": 812}, reduced_motion="reduce")
    page.set_default_timeout(20000)
    errors, requests = [], []
    page.on("pageerror", lambda e: errors.append(str(e)))
    page.on("response", lambda r: errors.append(f"{r.status} {r.url}") if r.status >= 400 else None)
    page.on("request", lambda r: requests.append(r.url))
    page.goto(base)
    origin = check_downloads(page)
    player = page.locator("#mac-film")
    controls = page.locator(".film-chapters button")
    watch = page.get_by_role("link", name="Watch 1 min", exact=True)
    expect(watch).to_be_visible()
    watch.press("Enter")
    expect(page).to_have_url(base + "#tutorial")
    expect(controls).to_have_count(7)
    expect(page.locator(".film-play")).to_have_accessible_name("Play tutorial")
    downloads = page.locator("#video-files a[download]")
    expect(downloads).to_have_count(3)
    for idx, filename in enumerate(("Aether-Omni-60s-Feed.mp4", "Aether-Omni-in-60-seconds.mp4",
                                    "Aether-Omni-in-60-seconds.srt")):
        asset = downloads.nth(idx)
        expect(asset).to_be_visible()
        assert asset.get_attribute("href") == origin + filename
        assert asset.evaluate("a => a.getBoundingClientRect().height >= 44 && a.scrollWidth <= a.clientWidth+1")
    assert page.evaluate("document.documentElement.scrollWidth<=innerWidth+1")
    assert not any(urlsplit(url).path.endswith(".mp4") for url in requests), requests
    assert player.evaluate("el=>el.paused && el.preload==='none' && !el.autoplay")
    player.evaluate("el=>el.muted=true")
    if width < 500:
        # Metadata hasn't loaded. A chapter click still needs to reach 47.5s.
        controls.last.click()
    else:
        page.locator(".film-play").press("Enter")
    page.wait_for_function("() => {const v=document.querySelector('video#mac-film'); return v.readyState>=2 && !v.paused && v.currentTime>0}")
    assert player.evaluate("v=>v.controls && Math.abs(v.duration-60)<.06")
    dimensions = player.evaluate("v=>[v.videoWidth, v.videoHeight]")
    assert dimensions == ([864, 1080] if width < 500 else [1600, 900]), dimensions
    films = {urlsplit(url).path.split("/")[-1] for url in requests if urlsplit(url).path.endswith(".mp4")}
    assert films == ({"aether-on-phone.mp4"} if width < 500 else {"aether-in-60-seconds.mp4"}), films
    if width < 500:
        page.wait_for_function("document.getElementById('mac-film').currentTime >= 47.45")
        expect(controls.last).to_have_attribute("aria-current","step")
    player.evaluate("v=>v.textTracks[0].mode='showing'")
    page.wait_for_function("document.querySelector('#mac-film track').readyState===2")
    assert player.evaluate("v=>v.textTracks[0].cues.length===16")
    for i in (4, 2, 6, 0, 1, 3, 5):
        btn = controls.nth(i)
        btn.click()
        seconds = float(btn.get_attribute("data-at"))
        page.wait_for_function("""start=>{
          const el=document.getElementById('mac-film')
          return !el.seeking && !el.paused && el.currentTime>=start-.06 &&
                 el.currentTime < start+3 && el.readyState>=2
        }""", arg=seconds)
        expect(btn).to_have_attribute("aria-current", "step")
        assert page.locator('.film-chapters [aria-current="step"]').count()==1
    if width < 500:
        # Rotation must not reload the media or lose the current chapter.
        page.set_viewport_size({"width": 844, "height": 390})
        expect(controls.nth(5)).to_have_attribute("aria-current", "step")
        assert player.evaluate("v=>v.videoWidth===864 && v.currentTime>=40 && !v.paused")
        page.set_viewport_size({"width": width, "height": 812})
    player.evaluate("v=>v.currentTime=59.4")
    page.wait_for_function("document.getElementById('mac-film').ended")
    expect(page.locator('.film-chapters [aria-current]')).to_have_count(0)
    page.locator(".film-transcript summary").click()
    expect(page.locator(".film-transcript li")).to_have_count(7)
    expect(page.locator(".film-transcript li").last).to_be_visible()
    with page.expect_download() as d:
        page.locator(".film-example a").click()
    download = d.value
    assert download.suggested_filename == "Aether-Physics-Studio.zip"
    with ZipFile(io.BytesIO(download.path().read_bytes())) as example:
        assert example.testzip() is None and len(example.namelist()) == 17
        assert all(name.startswith("Physics Studio/") and ".." not in name for name in example.namelist())
        note = example.read("Physics Studio/Balanced forces.md").decode()
        assert "[[Newton’s first law]]" in note
        board = note.split("[Whiteboard](<")[1].split(">)")[0]
        drawing = json.loads(example.read("Physics Studio/" + board))
        assert len(drawing["elements"]) == 15
    page.locator("#watch-sketch").click()
    page.wait_for_function("""() => {
        const film = document.querySelector("#mac-film");
        return !film.paused && film.currentTime >= 17.4 && film.currentTime < 24;
    }""")
    expect(player).to_be_in_viewport()
    page.locator("#practice-note").click()
    assert player.evaluate("v => v.paused")
    assert not errors, errors
    assert not [url for url in requests if url.startswith("http") and urlsplit(url).netloc!=urlsplit(base).netloc]
    print(f"{width}px. No autoplay or initial video fetch. Playback, 7 chapters, captions, end, transcript and sample passed")
    page.close()


def check_practice(browser, base, width):
    page = browser.new_page(viewport={"width":width, "height":855}, reduced_motion="reduce")
    problems, requests = [], []
    page.on("pageerror", lambda e: problems.append(str(e)))
    page.on("request", lambda r: requests.append(r.url))
    page.set_default_timeout(16000)
    page.goto(base + "#practice")
    loc = page.locator
    save = loc("#local-save-state")
    loc("#new-note").click()
    loc("#personal-title").fill("Balanced forces")
    loc("#demo-text").fill("My own text")
    expect(save).to_have_text("Saved in this browser")
    original = loc("#notebook").get_attribute("data-note")
    start = loc("#practice-note")
    expect(start).to_have_text("Start practice")
    expect(loc(".practice-sketch")).to_be_visible()
    assert loc(".track-marks").evaluate("element => element.getAnimations().length === 0")
    start.click()
    expect(page).to_have_url(base + "#notebook")
    expect(start).to_have_text("Resume practice")
    expect(loc("#personal-list button")).to_have_count(2)
    rows = loc("#personal-list").get_by_role("button", name="Balanced forces", exact=True)
    expect(rows).to_have_count(2)
    expect(rows.first).to_have_accessible_description("When forces balance, acceleration is zero.")
    expect(rows.last).to_have_accessible_description("My own text")
    lesson = loc("#notebook").get_attribute("data-note")
    assert lesson != original
    expect(loc("#demo-text")).to_have_value("When forces balance, acceleration is zero.")
    diagram = loc("[data-diagram]")
    expect(diagram).to_have_value("forces")
    expect(loc(".board-guide text")).to_have_text(["Support", "Weight", "Drag", "Push"])
    surface = loc(".board-surface")
    expect(surface).to_be_focused()
    for key in ("ArrowRight", "Space", "ArrowDown", "Space"):
        surface.press(key)
    stroke = loc(".board-lines polyline")
    points = stroke.get_attribute("points")
    for kind, count in (("graph", 3), ("beam", 3), ("", 0), ("forces", 4)):
        diagram.select_option(kind)
        expect(loc(".board-guide text")).to_have_count(count)
        expect(stroke).to_have_attribute("points", points)
    loc("[data-undo]").click()
    expect(stroke).to_have_count(0)
    expect(loc(".board-guide text")).to_have_count(4)
    loc("[data-redo]").click()
    loc("[data-write]").click()
    answer = loc("#note-blocks textarea").last
    expect(answer).to_be_focused()
    explanation = loc("#practice-check")
    expect(explanation).to_be_hidden()
    expect(answer).to_have_attribute("placeholder", "What happens to the moving trolley?")
    answer.fill("Velocity stays constant.")
    explanation.locator("summary").click()
    expect(explanation.locator("p")).to_be_visible()
    expect(explanation.locator("p")).to_contain_text("acceleration is zero")
    diagram.select_option("beam")
    expect(explanation).to_be_hidden()
    expect(answer).to_have_attribute("placeholder", "Continue writing…")
    diagram.select_option("forces")
    expect(explanation).to_be_visible()
    expect(explanation.locator("p")).to_be_hidden()
    loc("#personal-title").fill("My lesson")
    expect(save).to_have_text("Saved in this browser")
    loc(f'[data-page="{original}"]').click()
    expect(loc("#demo-text")).to_have_value("My own text")
    expect(explanation).to_be_hidden()
    page.reload()
    expect(start).to_have_text("Resume practice")
    start.click()
    expect(loc("#personal-title")).to_have_value("My lesson")
    expect(loc("#personal-list button")).to_have_count(2)
    expect(answer).to_have_value("Velocity stays constant.")
    expect(stroke).to_have_attribute("points", points)
    expect(diagram).to_have_value("forces")
    assert page.evaluate("document.documentElement.scrollWidth<=innerWidth+1")
    explanation.locator("summary").click()
    with page.expect_download() as d:
        loc("#export-page").click()
    with ZipFile(d.value.path()) as archive:
        text = archive.read("My lesson.md").decode()
        assert "To slow the trolley" not in text
        assert text.index("acceleration") < text.index("whiteboard-1.svg") < text.index("Velocity")
        graphic = ElementTree.fromstring(archive.read("drawings/whiteboard-1.svg"))
        assert len(graphic.findall(".//{*}path")) == 5
        assert len(graphic.findall(".//{*}text")) == 4
        assert graphic.find(".//{*}polyline").get("points") == points
        assert all(child.get("stroke","").startswith("rgb") for child in graphic.findall(".//{*}path"))
    if width > 1100:
        loc("[data-open-map]").click()
        loc("#map-find").select_option("inertia")
        expect(loc("#map-preview h3")).to_contain_text("Newton’s first law")
        loc("#map-link").click()
        expect(answer).to_have_value("Velocity stays constant.\n\n[[Newton’s first law]]")
        expect(save).to_have_text("Saved in this browser")
        start.click()
    page.once("dialog", lambda dialog: dialog.accept())
    loc("#delete-note").click()
    expect(start).to_have_text("Start practice")
    expect(loc("#demo-text")).to_have_value("My own text")
    expect(loc("#personal-list button")).to_have_count(1)
    assert not any(urlsplit(url).path.endswith(".mp4") for url in requests)
    assert not [url for url in requests if url.startswith("http") and urlsplit(url).netloc!=urlsplit(base).netloc]
    assert not problems, problems
    page.close()
    print(width, "Practice, ink, diagrams, resume, save, export, original note and removal passed")


def check_share(browser, base):
    public = "https://12kareem2323-png.github.io/aether-omni/"
    p = browser.new_page(viewport={"width":390, "height":844}, reduced_motion="reduce")
    p.set_default_timeout(20000)
    # Intercept copy inside this page to avoid touching the system clipboard.
    p.add_init_script("""Object.defineProperty(navigator, 'clipboard', {
        value: {writeText: async text => { window.copied = text }}
    })""")
    requests = []
    p.on("request", lambda r: requests.append(r.url))
    p.goto(base + "?step=whiteboard&campaign=test#tutorial")
    player = p.locator("#mac-film")
    chapter = p.locator('[data-step="whiteboard"]')
    expect(chapter).to_have_attribute("aria-current", "step")
    expect(p.locator(".film-play")).to_contain_text("Play from 0:17")
    p.set_viewport_size({"width": 1280, "height": 800})
    expect(player).to_have_attribute("poster","assets/tutorial-poster.webp")
    p.set_viewport_size({"width": 390, "height": 844})
    expect(player).to_have_attribute("poster","assets/tutorial-phone.webp")
    assert not any(urlsplit(url).path.endswith(".mp4") for url in requests)
    p.locator(".film-share").click()
    expect(p.locator(".film-share-status")).to_have_text("Chapter link copied.")
    assert p.evaluate("window.copied") == public + "?step=whiteboard#tutorial"
    player.evaluate("v=>v.muted=true")
    p.locator(".film-play").click()
    p.wait_for_function("""() => {
      const v = document.querySelector('#mac-film')
      return !v.paused && !v.seeking && v.readyState >= 2 && v.currentTime >= 17.45 && v.currentTime < 20.5
    }""")
    expect(chapter).to_have_attribute("aria-current", "step")
    p.locator('[data-step="vault-map"]').click()
    expect(p.locator('[data-step="vault-map"]')).to_have_attribute("aria-current", "step")
    player.evaluate("v=>v.pause()")
    p.evaluate("() => { navigator.clipboard.writeText = async () => { throw Error('Unavailable') } }")
    p.locator(".film-share").click()
    expect(p.locator(".film-url")).to_have_value(public + "?step=vault-map#tutorial")
    expect(p.locator(".film-url")).to_be_focused()
    p.get_by_role("button", name="Copy exercise link").click()
    expect(p.locator(".practice-url")).to_have_value(public + "#practice")
    expect(p.locator(".practice-url")).to_be_focused()
    p.goto(base + "?step=invalid#tutorial")
    expect(p.locator(".film-play")).to_contain_text("Play tutorial")
    p.locator(".film-share").click()
    expect(p.locator(".film-share-status")).to_have_text("Tutorial link copied.")
    assert p.evaluate("window.copied") == public + "#tutorial"
    # An existing draft and a private URL parameter must both stay on this device.
    p.goto(base + "?user=private&step=whiteboard#practice")
    p.locator("#practice-note").click()
    p.locator("#personal-title").fill("My private forces answer")
    p.get_by_role("button", name="Copy exercise link").click()
    expect(p.locator(".practice-link-status")).to_contain_text("Exercise link copied.")
    assert p.evaluate("window.copied") == public + "#practice"
    expect(p.locator("#personal-title")).to_have_value("My private forces answer")
    # Open all seven links, including the initial chapter, without hitting Play.
    for slug in ("quick-class", "key-ideas", "whiteboard", "forces", "writing", "auto-link", "vault-map"):
        p.goto(base + "?step=" + slug + "#tutorial")
        expect(p.locator(f'[data-step="{slug}"]')).to_have_attribute("aria-current", "step")
        assert player.evaluate("video => video.paused")
        p.locator(".film-share").click()
        expect(p.locator(".film-share-status")).to_have_text("Chapter link copied.")
        assert p.evaluate("window.copied") == public + "?step=" + slug + "#tutorial"
    p.close()
    bare = browser.new_page(java_script_enabled=False, viewport={"width":390,"height":844})
    bare.goto(base + "#tutorial")
    expect(bare.locator(".film-share")).to_be_hidden()
    expect(bare.locator(".practice-link")).to_be_hidden()
    expect(bare.locator(".film-play")).to_be_hidden()
    assert bare.locator("#mac-film").get_attribute("controls") is not None
    bare.locator(".film-transcript summary").click()
    expect(bare.locator(".film-transcript li").first).to_be_visible()
    bare.close()
    print("Direct chapter links, viewport changes, manual copy and script-free playback controls passed")


if __name__ == "__main__":
    root = Path(__file__).resolve().parents[2] / "docs"
    with ThreadingHTTPServer(("127.0.0.1", 0), partial(MediaHandler, directory=root)) as http, sync_playwright() as pw:
        Thread(target=http.serve_forever, daemon=True).start()
        browser = pw.chromium.launch(executable_path=os.environ.get("PLAYWRIGHT_CHROMIUM_EXECUTABLE"))
        try:
            url = os.environ.get("TEST_SITE", f"http://127.0.0.1:{http.server_port}/")
            for size in (1360, 390):
                exercise(browser, url, size)
            check_share(browser, url)
            for size in (1360, 390, 320):
                check_practice(browser, url, size)
        finally:
            browser.close()
            http.shutdown()
