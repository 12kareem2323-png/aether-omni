"""Keep text and ink in document order on insertion, page switches and export.

Run with Playwright's Chromium installed, or set PLAYWRIGHT_CHROMIUM_EXECUTABLE.
"""

import os
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from threading import Thread
from xml.etree import ElementTree
from zipfile import ZipFile

from playwright.sync_api import sync_playwright


def check_draft(browser, url):
    page = browser.new_page(reduced_motion="reduce")
    page.goto(url)
    first = page.locator("#demo-text")
    first.fill("Before\n/whiteboard\nAfter")
    first.evaluate("e => { const at = e.value.indexOf('\\nAfter'); e.setSelectionRange(at, at); }")
    first.press("Enter")
    blocks = page.locator("#note-blocks")
    assert first.input_value() == "Before"
    assert blocks.locator("textarea").last.input_value() == "After"

    surface = blocks.locator(".board-surface")
    for key in ["Space", "ArrowRight", "ArrowDown", "Space", "Enter"]:
        surface.press(key)
    page.keyboard.type("Observation. ")
    ink = blocks.locator("polyline")
    points = ink.get_attribute("points")
    assert ink.evaluate("line => line.getTotalLength()") > 10
    page.get_by_role("button", name="Journal", exact=True).click()
    assert surface.count() == 0
    page.get_by_role("button", name="Lab notes", exact=True).click()
    assert ink.get_attribute("points") == points
    assert blocks.locator("textarea").last.input_value() == "Observation. After"

    with page.expect_download() as result:
        page.locator("#export-page").click()
    with ZipFile(result.value.path()) as archive:
        svg = ElementTree.fromstring(archive.read("drawings/whiteboard-1.svg"))
        assert svg.find(".//{http://www.w3.org/2000/svg}polyline").get("points") == points
        markdown = archive.read("Timing the trials.md").decode("utf-8")
        assert markdown == "# Timing the trials\n\nBefore\n\n![Whiteboard 1](drawings/whiteboard-1.svg)\n\nObservation. After\n"

    blocks.locator("[data-undo]").click()
    blocks.locator("[data-remove-board]").click()
    assert first.input_value() == "Before\nObservation. After"
    assert blocks.locator(".inline-board").count() == 0
    page.close()


if __name__ == "__main__":
    docs = Path(__file__).resolve().parents[2] / "docs"
    with ThreadingHTTPServer(("127.0.0.1", 0), partial(SimpleHTTPRequestHandler, directory=docs)) as server:
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            with sync_playwright() as playwright:
                browser = playwright.chromium.launch(executable_path=os.getenv("PLAYWRIGHT_CHROMIUM_EXECUTABLE"))
                check_draft(browser, f"http://127.0.0.1:{server.server_port}")
                browser.close()
        finally:
            server.shutdown()
