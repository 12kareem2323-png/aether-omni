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

from playwright.sync_api import expect, sync_playwright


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


def check_personal_notes(browser, url, narrow=False):
    context = browser.new_context(viewport={"width": 390 if narrow else 1280, "height": 850},
                                  reduced_motion="reduce" if narrow else "no-preference")
    page = context.new_page()
    errors = []
    page.on("pageerror", lambda error: errors.append(str(error)))
    page.goto(url + "/#notebook")
    new = page.get_by_role("button", name="New note", exact=True)
    title = page.get_by_role("textbox", name="Note title")
    saved = page.locator("#local-save-state")
    new.click()
    expect(title).to_be_focused()
    title.fill("Beam / trial")
    title.press("Enter")
    body = page.locator("#demo-text")
    expect(body).to_be_focused()
    body.fill("Support at each end.\n/whiteboard")
    body.press("Enter")
    page.get_by_role("button", name="Expand notebook", exact=True).click()
    expect(page.get_by_role("dialog", name="Expanded notebook")).to_be_visible()
    board = page.locator(".board-surface")
    for key in ["Space", "ArrowRight", "ArrowDown", "Space", "Enter"]:
        board.press(key)
    below = page.locator("#note-blocks textarea").last
    below.fill("Measure the deflection.")
    below.evaluate("e => e.setSelectionRange(8, 11)")
    points = page.locator(".board-lines polyline").get_attribute("points")
    page.keyboard.press("Escape")
    expect(page.get_by_role("button", name="Expand notebook", exact=True)).to_be_focused()
    expect(page.get_by_role("dialog", name="Expanded notebook")).to_have_count(0)
    expect(saved).to_have_text("Saved in this browser")

    new.click()
    title.fill("Materials")
    title.press("Enter")
    body.fill("Use aluminium.")
    expect(saved).to_have_text("Saved in this browser")
    row = page.get_by_role("button", name="Beam / trial", exact=True)
    row.click()
    expect(below).to_have_value("Measure the deflection.")
    assert below.evaluate("e => [e.selectionStart, e.selectionEnd]") == [8, 11]
    row.press("Enter")
    expect(below).to_be_focused()
    assert page.locator(".board-lines polyline").get_attribute("points") == points
    assert page.locator("#notebook").get_attribute("data-paper") == "ink"
    page.reload()
    expect(title).to_have_value("Beam / trial")
    expect(body).to_have_value("Support at each end.")
    expect(below).to_have_value("Measure the deflection.")
    assert page.locator(".board-lines polyline").get_attribute("points") == points

    with page.expect_download() as result:
        page.locator("#export-page").click()
    assert result.value.suggested_filename == "Beam - trial.zip"
    with ZipFile(result.value.path()) as archive:
        assert archive.read("Beam - trial.md").decode() == (
            "# Beam / trial\n\nSupport at each end.\n\n"
            "![Whiteboard 1](drawings/whiteboard-1.svg)\n\nMeasure the deflection.\n")
        svg = ElementTree.fromstring(archive.read("drawings/whiteboard-1.svg"))
        assert svg.find(".//{http://www.w3.org/2000/svg}polyline").get("points") == points
    materials = page.get_by_role("button", name="Materials", exact=True)
    row.press("ArrowUp")
    expect(materials).to_be_focused()
    expect(body).to_have_value("Use aluminium.")
    page.once("dialog", lambda dialog: dialog.dismiss())
    page.locator("#delete-note").click()
    expect(materials).to_be_visible()
    page.once("dialog", lambda dialog: dialog.accept())
    page.locator("#delete-note").click()
    expect(materials).to_have_count(0)
    expect(title).to_have_value("Beam / trial")
    page.reload()
    expect(title).to_have_value("Beam / trial")
    expect(materials).to_have_count(0)
    assert page.evaluate("document.documentElement.scrollWidth <= innerWidth")
    assert not errors, errors
    context.close()


def check_whiteboard_pens(browser, url, width=1200):
    page = browser.new_page(viewport={"width": width, "height": 840}, reduced_motion="reduce")
    page.goto(url)
    # A real first-release board consisted of an array of unstyled point strings.
    page.evaluate("""async () => {
        const db = await openNoteLibrary();
        await writePersonalNote(db, {id: "note-" + crypto.randomUUID(), revision: crypto.randomUUID(),
            created: 1, title: "Load diagram", parts: ["Supports", ["20,80 300,80"], "Add the weight."]});
        db.close();
    }""")
    page.reload()
    open_note = page.get_by_role("button", name="Load diagram", exact=True)
    open_note.click()
    board = page.locator(".inline-board")
    surface = board.locator(".board-surface")
    lines = board.locator(".board-lines polyline")
    saved = page.locator("#local-save-state")
    redo = board.get_by_role("button", name="Redo stroke")
    blue = board.get_by_role("button", name="Blue ink")
    expect(lines).to_have_count(1)
    expect(lines.first).to_have_attribute("points", "20,80 300,80")
    expect(lines.first).to_have_attribute("data-ink", "paper")
    expect(lines.first).to_have_attribute("stroke-width", "3")

    # Change tools using the keyboard and add a second stroke with a different width.
    blue.focus()
    blue.press("Space")
    board.get_by_role("combobox", name="Pen width").select_option(label="Bold")
    for key in ["Space", "ArrowRight", "ArrowDown", "Space"]:
        surface.press(key)
    expect(lines).to_have_count(2)
    expect(lines.last).to_have_attribute("data-ink", "blue")
    expect(lines.last).to_have_attribute("stroke-width", "6")
    points = lines.last.get_attribute("points")
    surface.press("Meta+z")
    expect(lines).to_have_count(1)
    page.get_by_role("button", name="Journal", exact=True).click()
    open_note.click()
    expect(redo).to_be_enabled()
    redo.click()
    expect(lines.last).to_have_attribute("points", points)
    surface.press("Control+z")
    surface.press("Control+y")
    expect(lines).to_have_count(2)
    expect(saved).to_have_text("Saved in this browser")
    page.reload()
    expect(page.locator("#personal-title")).to_have_value("Load diagram")
    expect(blue).to_have_attribute("aria-pressed", "true")
    expect(board.get_by_role("combobox", name="Pen width")).to_have_value("6")
    expect(lines.last).to_have_attribute("points", points)
    expect(page.locator("#note-blocks textarea").last).to_have_value("Add the weight.")

    colour = lambda: lines.last.evaluate("line => getComputedStyle(line).stroke")
    dark_blue = colour()
    page.get_by_role("button", name="Linen paper").click()
    assert colour() != dark_blue
    with page.expect_download() as result:
        page.locator("#export-page").click()
    with ZipFile(result.value.path()) as archive:
        svg = ElementTree.fromstring(archive.read("drawings/whiteboard-1.svg"))
        exported = svg.findall(".//{http://www.w3.org/2000/svg}polyline")
        assert [line.get("stroke-width") for line in exported] == ["3", "6"]
        assert exported[1].get("points") == points
        assert exported[1].get("stroke") == colour() != exported[0].get("stroke")
    surface.press("Control+z")
    board.get_by_role("button", name="Coral ink").click()
    board.get_by_role("combobox", name="Pen width").select_option(label="Fine")
    for key in ["Space", "ArrowLeft", "Space"]:
        surface.press(key)
    expect(redo).to_be_disabled()
    expect(lines.last).to_have_attribute("stroke-width", "1.5")
    expect(lines.last).to_have_attribute("data-ink", "coral")

    # A second board has independent tools and history.
    page.locator("#note-blocks textarea").last.press("End")
    page.locator("#add-board").click()
    second = page.locator(".inline-board").last
    expect(second.get_by_role("button", name="Paper ink")).to_have_attribute("aria-pressed", "true")
    expect(second.get_by_role("button", name="Undo stroke")).to_be_disabled()
    assert page.evaluate("document.documentElement.scrollWidth <= innerWidth")
    page.close()


def check_pending_delete(browser, url):
    """Hold the browser write to prove that the note only vanishes after commit."""
    page = browser.new_page(reduced_motion="reduce")
    problems = []
    page.on("pageerror", lambda e: problems.append(str(e)))
    page.goto(url + "/#notebook")
    saved = page.locator("#local-save-state")
    for title in ("Keep", "Materials"):
        page.locator("#new-note").click()
        page.locator("#personal-title").fill(title)
        page.locator("#demo-text").fill(title + " text")
        expect(saved).to_have_text("Saved in this browser")
    row = page.get_by_role("button", name="Materials", exact=True)
    page.evaluate("""() => {
      const write = window.writePersonalNote;
      window.writePersonalNote = (db, note, base, remove) => {
        if (!remove) return write(db, note, base);
        return new Promise((resolve, reject) => {
          window.finishDelete = () => resolve(write(db, note, base, true));
          window.cancelDelete = () => reject(new Error("Storage unavailable"));
        });
      };
    }""")
    page.on("dialog", lambda dialog: dialog.accept())
    page.locator("#delete-note").click()
    expect(row).to_be_disabled()
    expect(row).to_have_attribute("aria-busy", "true")
    expect(page.locator("#personal-title")).to_have_value("Keep")
    page.locator("#demo-text").fill("Continue writing during a slow delete")
    expect(saved).to_have_text("Saved in this browser")
    page.evaluate("window.cancelDelete()")
    expect(row).to_be_enabled()
    expect(page.locator("#demo-text")).to_have_value("Continue writing during a slow delete")
    row.click()
    expect(page.locator("#demo-text")).to_have_value("Materials text")
    expect(saved).to_contain_text("Couldn’t delete")
    page.locator("#delete-note").click()
    expect(row).to_be_disabled()
    page.evaluate("window.finishDelete()")
    expect(row).to_have_count(0)
    page.reload()
    expect(page.locator("#personal-title")).to_have_value("Keep")
    expect(page.locator("#demo-text")).to_have_value("Continue writing during a slow delete")
    expect(row).to_have_count(0)
    assert not problems, problems
    page.close()


def check_concurrent_edits(browser, url):
    context = browser.new_context()
    one = context.new_page()
    one.goto(url)
    one.locator("#new-note").click()
    one.locator("#personal-title").fill("Shared draft")
    one.locator("#demo-text").fill("Original")
    expect(one.locator("#local-save-state")).to_have_text("Saved in this browser")
    two = context.new_page()
    two.goto(url)
    two.get_by_role("button", name="Shared draft", exact=True).click()
    one.locator("#demo-text").fill("First tab's revision")
    expect(one.locator("#local-save-state")).to_have_text("Saved in this browser")
    two.locator("#demo-text").fill("Second tab's revision")
    expect(two.locator("#local-save-state")).to_have_text("Saved in this browser")
    two.get_by_role("button", name="Shared draft (another tab)", exact=True).click()
    expect(two.locator("#demo-text")).to_have_value("First tab's revision")
    two.get_by_role("button", name="Shared draft", exact=True).click()
    expect(two.locator("#demo-text")).to_have_value("Second tab's revision")
    # The first tab is stale. Removing its older draft must preserve the
    # other tab's newer text in the same IndexedDB transaction.
    one.once("dialog", lambda dialog: dialog.accept())
    one.locator("#delete-note").click()
    expect(one.get_by_role("button", name="Shared draft", exact=True)).to_have_count(0)
    copy = one.get_by_role("button", name="Shared draft (another tab)", exact=True)
    expect(copy).to_have_count(1)
    copy.click()
    expect(one.locator("#demo-text")).to_have_value("Second tab's revision")
    one.reload()
    expect(one.locator("#demo-text")).to_have_value("Second tab's revision")
    expect(one.get_by_role("button", name="Shared draft", exact=True)).to_have_count(0)
    context.close()


if __name__ == "__main__":
    docs = Path(__file__).resolve().parents[2] / "docs"
    with ThreadingHTTPServer(("127.0.0.1", 0), partial(SimpleHTTPRequestHandler, directory=docs)) as server:
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            with sync_playwright() as playwright:
                browser = playwright.chromium.launch(executable_path=os.getenv("PLAYWRIGHT_CHROMIUM_EXECUTABLE"))
                url = f"http://127.0.0.1:{server.server_port}"
                if os.getenv("TEST_SITE"):
                    url = os.environ["TEST_SITE"].rstrip("/")
                check_draft(browser, url)
                check_workspace_capture(browser, url)
                check_personal_notes(browser, url)
                check_personal_notes(browser, url, narrow=True)
                check_whiteboard_pens(browser, url)
                check_whiteboard_pens(browser, url, width=320)
                check_pending_delete(browser, url)
                check_concurrent_edits(browser, url)
                browser.close()
        finally:
            server.shutdown()
