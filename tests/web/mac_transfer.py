"""Check the download people get from a class exercise or personal demo note."""
import hashlib
import json
import os
from functools import partial
from http.server import ThreadingHTTPServer
from pathlib import Path
from threading import Thread
from urllib.parse import urlsplit
from uuid import UUID
from zipfile import ZipFile

from playwright.sync_api import expect, sync_playwright
from study_desk import Handler


def check_share(browser, base):
    # Exercise the OS picker boundary without sending a student's files anywhere.
    page = browser.new_page(viewport={"width": 375, "height": 812}, reduced_motion="reduce",
                            accept_downloads=True, has_touch=True)
    page.set_default_timeout(10000)
    problems = []
    page.on("pageerror", lambda e: problems.append(str(e)))
    page.add_init_script("""
        window.handoffs = [];
        window.shareMode = "ready";
        Object.defineProperty(navigator, "canShare", {value: ({files}) => {
            if (shareMode === "unsupported") return false;
            if (shareMode === "restricted") throw new DOMException("blocked", "NotAllowedError");
            return files.length === 1 && files[0].type === "application/zip";
        }});
        Object.defineProperty(navigator, "share", {value: async data => {
            const file = data.files[0];
            if (shareMode === "cancel") throw new DOMException("user cancelled", "AbortError");
            if (shareMode === "denied") throw new DOMException("no permission", "NotAllowedError");
            if (shareMode === "pending") return new Promise((_, reject) => { window.rejectShare = reject; });
            const digest = await crypto.subtle.digest("SHA-256", await file.arrayBuffer());
            handoffs.push({name: file.name, keys: Object.keys(data),
                hash: Array.from(new Uint8Array(digest), b => b.toString(16).padStart(2, "0")).join("")});
        }});
    """)
    page.goto(base + "#practice")
    loc = page.locator
    loc("#new-note").click()
    loc("#personal-title").fill("Notebook on my phone")
    loc("#demo-text").fill("Practise my sketch")
    loc("#add-board").click()
    loc("[data-diagram]").first.select_option("graph")
    send = loc("#share-mac-zip")
    panel = loc(".mac-transfer")

    def prepare(mode):
        page.evaluate("mode => window.shareMode = mode", mode)
        with page.expect_download() as event:
            loc("#save-for-mac").click()
        expect(loc("#mac-result")).to_contain_text("All Notes")
        assert event.value.failure() is None
        return event.value

    for mode in ("unsupported", "restricted"):
        prepare(mode)
        expect(send).to_be_hidden()
    downloaded = prepare("ready")
    expect(send).to_be_visible()
    assert page.evaluate("handoffs.length") == 0
    assert page.evaluate("document.documentElement.scrollWidth <= innerWidth + 1")
    zip_hash = hashlib.sha256(downloaded.path().read_bytes()).hexdigest()
    send.click()
    page.wait_for_function("handoffs.length === 1")
    assert page.evaluate("handoffs[0]") == {"name": downloaded.suggested_filename, "keys": ["files"],
                                            "hash": zip_hash}
    page.evaluate("shareMode = 'cancel'")
    send.click()
    expect(send).to_be_enabled()
    expect(loc("#share-mac-status")).to_be_empty()
    page.evaluate("shareMode = 'denied'")
    send.click()
    expect(loc("#share-mac-status")).to_contain_text("Downloads")
    loc("#note-blocks textarea").last.fill("New revision")
    expect(panel).to_be_hidden()
    prepare("pending")
    send.click()
    expect(send).to_be_disabled()
    loc("#new-note").click()
    expect(panel).to_be_hidden()
    prepare("ready")
    page.evaluate("window.rejectShare(new Error('old picker'))")
    expect(loc("#share-mac-status")).to_be_empty()
    expect(send).to_be_enabled()
    loc("#personal-title").fill("Fresh sheet")
    expect(panel).to_be_hidden()
    loc("#expand-notebook").click()
    expect(loc("#notebook-window")).to_be_visible()
    prepare("ready")
    loc(".transfer-actions a").click()
    expect(loc("#notebook-window")).to_be_hidden()
    expect(loc("#download")).to_be_in_viewport(timeout=5000)
    expect(loc("#download")).to_be_focused()
    assert urlsplit(page.url).fragment == "download"
    assert not problems, problems
    page.close()
    print("File share boundary passed. Matching ZIP, explicit action, fallback, cancellation and page changes.")


def check(browser, base, width, output=None):
    page = browser.new_page(viewport={"width": width, "height": 874}, reduced_motion="reduce",
                            accept_downloads=True)
    problems, requests = [], []
    page.on("pageerror", lambda e: problems.append(str(e)))
    page.on("request", lambda r: requests.append(r.url))
    page.set_default_timeout(9000)
    page.goto(base + "#practice")
    loc = page.locator
    canonical = loc('link[rel="canonical"]').get_attribute("href")
    assert canonical == loc('meta[property="og:url"]').get_attribute("content")
    for key in ("title", "description", "image", "image:alt"):
        value = loc(f'meta[property="og:{key}"]').get_attribute("content")
        assert value and value == loc(f'meta[name="twitter:{key}"]').get_attribute("content")
    # Inspect the deployed asset relative to the test origin. This also works on localhost.
    app = loc('script[type="application/ld+json"]').evaluate(
        "s => JSON.parse(s.textContent)['@graph'].find(r => r['@type'] === 'SoftwareApplication')")
    card = f"assets/screens/aether-{app['softwareVersion']}.jpg"
    assert loc('meta[property="og:image"]').get_attribute("content") == canonical + card
    assert app["image"] == canonical + "assets/screens/mac.webp"
    dimensions = page.evaluate("""async src => {
        const image = new Image()
        image.src = src
        await image.decode()
        return [image.naturalWidth, image.naturalHeight]
    }""", card)
    assert dimensions == [1200, 630]
    loc("#new-note").click()
    loc("#demo-text").fill("A private second page")
    expect(loc("#local-save-state")).to_have_text("Saved in this browser")

    def download():
        with page.expect_download() as event:
            loc("#save-for-mac").click()
        expect(loc("#mac-result")).to_contain_text("All Notes")
        assert page.evaluate("document.documentElement.scrollWidth <= innerWidth + 1")
        assert event.value.failure() is None
        return event.value

    # No media from another note is included, even if the title contains a path.
    loc("#personal-title").fill("../My page? 🔬")
    plain = download()
    assert "/" not in plain.suggested_filename and "?" not in plain.suggested_filename
    with ZipFile(plain.path()) as archive:
        assert set(archive.namelist()) == {"text.md", "info.json"}
        assert archive.read("text.md").decode() == "# ../My page? 🔬\n\nA private second page\n"
    loc("#practice-note").click()
    expect(loc(".mac-transfer")).to_be_hidden()
    loc("#personal-title").fill("Balanced forces")
    loc(".board-palette [data-ink='blue']").click()
    loc("[data-pen-width]").select_option("6")
    primary = loc(".board-surface").first
    for key in ("Space", "ArrowRight", "ArrowDown", "Space"):
        primary.press(key)
    loc("[data-write]").first.click()
    answer = loc("#note-blocks textarea").last
    answer.fill("The trolley keeps a constant velocity. Δv = 0.")
    expect(loc("#local-save-state")).to_have_text("Saved in this browser")
    lesson = download()
    assert lesson.suggested_filename == "Balanced forces - Aether.zip"
    if output:
        lesson.save_as(output / "Lesson.zip")
        page.screenshot(path=output / f"mac-export-{width}.png")
    with ZipFile(lesson.path()) as archive:
        assert archive.testzip() is None
        path = "_assets/Whiteboards/board-1.engboard"
        assert set(archive.namelist()) == {"text.md", "info.json", path}
        contents = archive.read("text.md").decode()
        assert contents == ("# Balanced forces\n\nWhen forces balance, acceleration is zero.\n\n"
                            f"[Whiteboard](<{path}>)\n\nThe trolley keeps a constant velocity. Δv = 0.\n")
        assert json.loads(archive.read("info.json"))["local.aetheromni.notes"]["boards"] == 1
        board = json.loads(archive.read(path))
        ids = [UUID(item["id"]) for item in board["elements"]]
        assert len(ids) == len(set(ids)) == 10
        assert [el["kind"] for el in board["elements"]] == ["rectangle"] + 4 * ["arrow"] + 4 * ["text"] + ["stroke"]
        stroke = board["elements"][-1]
        assert stroke["width"] == 12 and stroke["color"]["b"] == .85
        assert [(pt["x"], pt["y"]) for pt in stroke["points"]] == [(600, 280), (600.2, 280), (616, 280), (616, 296)]
        assert all(not el["locked"] for el in board["elements"])
    page.get_by_role("button", name="Dismiss Mac export instructions").click()
    expect(loc("#save-for-mac")).to_be_focused()

    # Multiple boards, pen widths and blank paper stay independent. The
    # pre-existing SVG download still works after the new Mac download.
    for kind in ("graph", "beam", ""):
        answer.focus()
        answer.press("Control+End")
        answer.evaluate("t=>t.setSelectionRange(t.value.length,t.value.length)")
        loc("#add-board").click()
        loc("[data-diagram]").last.select_option(kind)
        answer.fill("Under " + (kind or "blank"))
    all_boards = download()
    if output:
        all_boards.save_as(output / "Four boards.zip")
    with ZipFile(all_boards.path()) as archive:
        files = [f"_assets/Whiteboards/board-{i}.engboard" for i in range(1, 5)]
        drawings = [json.loads(archive.read(f)) for f in files]
        text = archive.read("text.md").decode()
        assert "A private second page" not in text
        assert len({d["id"] for d in drawings}) == 4
        assert text.count("[Whiteboard]") == 4
        for i in range(1, 4):
            assert text.index(files[i - 1]) < text.index(files[i]) < text.index("Under " + ["", "graph", "beam", "blank"][i])
        assert [e["text"] for e in drawings[1]["elements"] if e["kind"] == "text"] == ["x", "y", "0"]
        assert sum(e["kind"] == "ellipse" for e in drawings[2]["elements"]) == 3
        assert drawings[3]["elements"] == []
    with page.expect_download() as result:
        loc("#export-page").click()
    with ZipFile(result.value.path()) as archive:
        assert len(archive.namelist()) == 5
        assert "Balanced forces.md" in archive.namelist()
        assert b"Roller" in archive.read("drawings/whiteboard-3.svg")
    page.reload()
    loc("#practice-note").click()
    expect(loc(".board-surface")).to_have_count(4)
    assert not problems, problems
    assert not [u for u in requests if u.startswith("http") and urlsplit(u).netloc != urlsplit(base).netloc]
    print(f"{width}px · isolated Markdown, four editable boards, SVG export, keyboard focus and persistence passed.")
    page.close()


if __name__ == "__main__":
    root = Path(__file__).resolve().parents[2] / "docs"
    output = Path(os.environ["TRANSFER_CHECK_DIR"]) if "TRANSFER_CHECK_DIR" in os.environ else None
    if output:
        output.mkdir(parents=True, exist_ok=True)
    with ThreadingHTTPServer(("127.0.0.1", 0), partial(Handler, directory=root)) as http, sync_playwright() as pw:
        Thread(target=http.serve_forever, daemon=True).start()
        browser = pw.webkit.launch() if os.getenv("TEST_WEBKIT") else pw.chromium.launch(
            executable_path=os.getenv("PLAYWRIGHT_CHROMIUM_EXECUTABLE"))
        try:
            base = os.getenv("TEST_SITE", f"http://127.0.0.1:{http.server_port}/")
            for width in (1360, 820, 390, 320):
                check(browser, base, width, output)
            check_share(browser, base)
        finally:
            browser.close()
            http.shutdown()
