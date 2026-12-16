"""Exercise the real website on local files or a deployed GitHub Pages URL."""
import os
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from threading import Thread
from urllib.parse import urlsplit

from playwright.sync_api import expect, sync_playwright


class Handler(SimpleHTTPRequestHandler):
    def log_message(self, *args):
        pass


def check(browser, url):
    page = browser.new_page(viewport={"width": 1360, "height": 920}, reduced_motion="reduce")
    page.set_default_timeout(5500)
    errors, requests = [], []
    page.on("pageerror", lambda error: errors.append(str(error)))
    page.on("response", lambda r: errors.append(f"{r.status} {r.url}") if r.status >= 400 else None)
    page.on("request", lambda r: requests.append(r.url))
    page.goto(url)
    page.evaluate("document.fonts.ready")
    loc = page.locator
    expect(loc("html")).to_have_attribute("data-quiet", "")
    expect(loc(".quiet-toggle")).to_be_hidden()
    widths = (320, 375, 390, 600, 768, 850, 900, 901, 940, 941, 1024, 1280, 1440)
    for width in widths:
        page.set_viewport_size({"width": width, "height": 880})
        page.evaluate("new Promise(resolve => requestAnimationFrame(()=>requestAnimationFrame(resolve)))")
        assert page.evaluate("document.documentElement.scrollWidth <= innerWidth + 1"), width
        for selector in (".nav", ".hero-copy", ".actions", ".atlas-stage", "#download", "#notebook"):
            box = loc(selector).first.bounding_box()
            assert box and box["x"] >= -1 and box["x"] + box["width"] <= width+1, (width, selector, box)
        if width in (320, 390) and loc(".nav-menu").is_visible():
            loc(".nav-menu").click()
            expect(loc('#nav-links a[href="#notebook"]')).to_be_visible()
            page.keyboard.press("Escape")
            expect(loc(".nav-menu")).to_have_attribute("aria-expanded", "false")
            expect(loc(".nav-menu")).to_be_focused()
            loc(".nav-menu").press("Enter")
            expect(loc('#nav-links a[href="#notebook"]')).to_be_focused()
            page.keyboard.press("Escape")
            expect(loc(".nav-menu")).to_be_focused()
            loc(".nav-menu").click()
            loc('#nav-links a[href="#map"]').click()
            expect(loc(".nav-menu")).to_have_attribute("aria-expanded", "false")
            expect(page).to_have_url(url+"#map")
            loc(".mast .brand").click()
            expect(page).to_have_url(url)
    print("Checked layout and keyboard navigation at", len(widths), "widths", flush=True)

    loc("#new-note").click()
    loc("#personal-title").fill("Practical 1")
    loc("#personal-title").press("Enter")
    loc("#demo-text").fill("Observe the trolley.")
    loc("#page-icon").click()
    icon = loc("#icon-picker button").filter(has_text="🚀")
    icon.click()
    active = loc('#personal-list button[aria-pressed="true"]')
    expect(active).to_have_accessible_name("Practical 1")
    expect(active).to_have_accessible_description("Observe the trolley.")
    loc("#page-cover").click()
    expect(loc("#cover-options [data-art]")).to_have_count(8)
    loc('[data-art="fjord"]').click()
    expect(loc("#cover-banner img")).to_have_attribute("src", "assets/covers/fjord.webp")
    expect(loc("#local-save-state")).to_have_text("Saved in this browser")
    page.reload()
    expect(loc("#personal-title")).to_have_value("Practical 1")
    expect(loc("#page-icon")).to_contain_text("🚀")
    expect(loc("#cover-banner img")).to_have_attribute("src", "assets/covers/fjord.webp")
    loc("#demo-text").fill("Observe the trolley.\n/whiteboard")
    loc("#demo-text").press("Enter")
    below = loc("#note-blocks textarea").last
    below.fill("Measure with a timer.")
    loc("#expand-notebook").click()
    loc("#notebook-window [data-open-map]").click()
    expect(loc("#map-find")).to_be_focused()
    expect(loc("#notebook-window")).to_be_hidden()
    loc("#map-find").select_option("force")
    loc("#map-link").click()
    expect(below).to_have_value("Measure with a timer.\n\n[[Force and motion]]")
    loc("#map-link").click()
    expect(below).to_have_value("Measure with a timer.")
    expect(loc("#note-blocks textarea")).to_have_count(2)
    loc('button[data-layout="network"]').click()
    expect(loc(".atlas")).to_have_attribute("data-layout", "network")
    for depth in ("1", "2", "0"):
        loc(f'[data-hops="{depth}"]').click()
        expect(loc(f'[data-hops="{depth}"]')).to_have_attribute("aria-pressed", "true")
    dot = loc('.atlas-nodes [data-key="force"]')
    dot.scroll_into_view_if_needed()
    before = dot.bounding_box()
    x, y = before["x"]+before["width"]/2, before["y"]+before["height"]/2
    page.mouse.move(x, y)
    page.mouse.down()
    page.mouse.move(x+50, y-28, steps=10)
    page.mouse.up()
    assert abs(dot.bounding_box()["x"]-before["x"]) > 8
    loc(".atlas-reset").click()
    assert abs(dot.bounding_box()["x"]-before["x"]) < 2
    loc("#map-open").click()
    expect(loc("#notebook-title")).to_have_text("Force and motion")
    loc('[data-tool="find"]').click()
    loc("#find-line").fill("What causes acceleration?")
    loc("#found-passages button").filter(has_text="Force and motion").first.click()
    expect(loc("#demo-text")).to_be_focused()
    print("Personalisation, live board, map link/undo, drag, reset, paragraph search passed", flush=True)
    for tone in ("dark", "light"):
        if tone == "light":
            loc("#theme-light").click()
        seen = set()
        for group in loc("#theme-sets button").all():
            group.click()
            for style in loc("#theme-covers button").all():
                theme = style.get_attribute("data-style")
                name = style.locator("strong").inner_text()
                caption = style.locator("span").inner_text()
                expect(style).to_have_accessible_name(f"{name} {caption}")
                expect(style).to_have_accessible_description(f"Apply this {tone} theme")
                style.click()
                expect(loc("#page-theme")).to_have_value(theme)
                assert loc("#notebook").evaluate("e => e.style.colorScheme") == tone
                assert style.locator("img").evaluate("img => img.decode().then(() => img.naturalWidth > 0)")
                seen.add(theme)
        assert len(seen) == 28, seen
    page.reload()
    expect(loc("#page-theme")).to_have_value(theme)
    assert loc("#notebook").evaluate("e => e.style.colorScheme") == "light"
    page.emulate_media(reduced_motion="no-preference")
    loc(".quiet-toggle").click()
    expect(loc("html")).to_have_attribute("data-quiet", "")
    page.reload()
    expect(loc(".quiet-toggle")).to_have_attribute("aria-pressed", "true")
    loc(".quiet-toggle").click()
    expect(loc("html")).not_to_have_attribute("data-quiet", "")
    # Simulate an animation reading the preference before a queued change
    # callback has run. The class, toggle and drawing code must still agree.
    for preference in ("reduce", "no-preference", "reduce"):
        page.emulate_media(reduced_motion=preference)
        page.evaluate("() => deskMotion.reduce.matches")
        if preference == "reduce":
            expect(loc("html")).to_have_attribute("data-quiet", "")
            expect(loc(".quiet-toggle")).to_be_hidden()
        else:
            expect(loc("html")).not_to_have_attribute("data-quiet", "")
            expect(loc(".quiet-toggle")).to_be_visible()
        assert page.evaluate("() => deskMotion.reduce.matches") == (preference == "reduce")
    assert not errors, errors
    assert not [r for r in requests if r.startswith("http") and urlsplit(r).netloc != urlsplit(url).netloc]
    print("28 themes in both modes, stored preferences, motion override and same-origin requests passed")
    page.close()


if __name__ == "__main__":
    root = Path(__file__).resolve().parents[2]/"docs"
    with ThreadingHTTPServer(("127.0.0.1", 0), partial(Handler, directory=root)) as http, sync_playwright() as pw:
        Thread(target=http.serve_forever, daemon=True).start()
        browser = pw.chromium.launch(executable_path=os.environ.get("PLAYWRIGHT_CHROMIUM_EXECUTABLE"))
        try:
            check(browser, os.environ.get("TEST_SITE", f"http://127.0.0.1:{http.server_port}/"))
        finally:
            browser.close()
            http.shutdown()
