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


def check_workspace_capture(browser, url):
    page = browser.new_page(reduced_motion="reduce")
    page.goto(url + "/#field-lab")
    first = page.locator("#demo-text")
    first.fill("Original notes")
    slider = page.locator("#string-length")
    slider.press("Home")
    page.locator("[data-record]").click()
    assert "0.40 m\nPredicted period: 1.27 s" in first.input_value()

    page.locator("#add-board").click()
    page.locator(".board-surface").press("Enter")
    page.keyboard.type("A second prediction")
    page.locator("#return-to-workspace").click()
    slider.press("End")
    page.locator("[data-record]").click()
    assert page.locator(".inline-board").count() == 1
    assert page.locator("#note-blocks textarea").last.input_value().startswith(
        "A second prediction\n\nString length: 1.20 m\nPredicted period: 2.20 s"
    )

    page.locator("#tab-study").click()
    page.locator("[data-recap]").click()
    page.locator("[data-keep-recap]").click()
    assert page.locator("#notebook-title").inner_text() == "Mechanics class brief"
    assert all(stamp in first.input_value() for stamp in ("38:12", "40:46", "41:52"))
    page.get_by_role("button", name="Lab notes", exact=True).click()
    assert first.input_value() == "Original notes"
    page.close()


if __name__ == "__main__":
    docs = Path(__file__).resolve().parents[2] / "docs"
    with ThreadingHTTPServer(("127.0.0.1", 0), partial(SimpleHTTPRequestHandler, directory=docs)) as server:
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            with sync_playwright() as playwright:
                browser = playwright.chromium.launch(executable_path=os.getenv("PLAYWRIGHT_CHROMIUM_EXECUTABLE"))
                url = f"http://127.0.0.1:{server.server_port}"
                check_draft(browser, url)
                check_workspace_capture(browser, url)
                browser.close()
        finally:
            server.shutdown()
