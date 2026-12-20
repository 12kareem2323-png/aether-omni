"""Verify the product photos, their full-size links and the static site fallback."""
from argparse import ArgumentParser
from functools import partial
from http.server import ThreadingHTTPServer
from os import environ
from pathlib import Path
from threading import Thread
from urllib.parse import urljoin

from playwright.sync_api import expect, sync_playwright

from studio_motion import Site


def gallery(browser, url, width, js, out=None):
    ctx = browser.new_context(viewport={"width": width, "height": 900},
                              java_script_enabled=js, reduced_motion="no-preference")
    try:
        page = ctx.new_page()
        errors = []
        page.on("pageerror", lambda exc: errors.append(str(exc)))
        page.on("response", lambda r: errors.append(f"{r.status} {r.url}") if r.status >= 400 else None)
        page.goto(urljoin(url, "#screens"), wait_until="load")
        root = page.locator("#screens")
        title = page.locator("html")
        page.evaluate("document.fonts.ready")
        selector = root.locator(".devices")
        expect(root.get_by_role("group", name="Preview a device")).to_be_visible()
        active = root.locator(".device:visible")
        expect(active).to_have_count(1)
        for studio in (["blue", "sticker"] if js else ["static"]):
            if studio == "sticker":
                page.locator("#studio-toggle").click()
                expect(title).to_have_attribute("data-studio", "sticker")
                page.locator(".quiet-toggle").click()
                expect(title).to_have_attribute("data-quiet", "")
            for key in ["mac", "pad", "phone", "watch"]:
                control = selector.locator(f"#see-{key}")
                button = selector.locator(f'label[for="see-{key}"]')
                button.click()
                expect(control).to_be_checked()
                expect(selector.locator(f".device-{key}")).to_be_visible()
                expect(active).to_have_count(1)
                images = active.locator("img:visible")
                expect(images).to_have_count(1 if key in ("mac", "pad") else 2)
                if js:
                    root.evaluate('el => el.scrollIntoView({behavior: "instant"})')
                    for image in images.all():
                        image.evaluate("n => n.decode()")
                else:
                    images.first.scroll_into_view_if_needed()
                assert button.bounding_box()["height"] >= 44
                if js:
                    assert root.evaluate("n => n.scrollWidth <= n.clientWidth + 1")
                    assert page.evaluate("document.documentElement.scrollWidth <= window.innerWidth+1")
                    for image in images.all():
                        expected = image.evaluate("""img => img.complete && img.naturalWidth > 0 &&
                            img.naturalWidth === +img.getAttribute("width") &&
                            img.naturalHeight === +img.getAttribute("height") &&
                            img.alt.length > 10 && img.parentNode.href === img.src""")
                        assert expected, image.get_attribute("src")
                    if key == "mac":
                        file = "mac-sticker.webp" if studio == "sticker" else "mac.webp"
                        assert images.first.get_attribute("src").endswith("/" + file)
                    if studio == "sticker":
                        assert not active.evaluate("el=>el.getAnimations({subtree:true}).length")
                if out and width in (320, 1360) and js:
                    root.screenshot(path=out / f"{browser.browser_type.name}-{width}-{studio}-{key}.png",
                                    animations="disabled")
        if js:
            watch = root.locator("#see-watch")
            watch.focus()
            watch.press("ArrowLeft")
            expect(root.locator("#see-phone")).to_be_checked()
            expect(root.locator(".device-phone")).to_be_visible()
        assert not errors, errors
        print(browser.browser_type.name, width, "live" if js else "no JS", "PASS", flush=True)
    finally:
        ctx.close()


def main():
    args = ArgumentParser()
    args.add_argument("--browser", choices=["chromium", "webkit"], default="chromium")
    args.add_argument("--output", type=Path)
    args.add_argument("--site")
    opts = args.parse_args()
    docs = Path(__file__).resolve().parents[2] / "docs"
    if opts.output:
        opts.output.mkdir(parents=True, exist_ok=True)
    with ThreadingHTTPServer(("127.0.0.1", 0), partial(Site, directory=docs)) as server, sync_playwright() as pw:
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            url = opts.site or f"http://127.0.0.1:{server.server_port}/"
            browser = pw.webkit.launch() if opts.browser == "webkit" else pw.chromium.launch(
                executable_path=environ.get("PLAYWRIGHT_CHROMIUM_EXECUTABLE"))
            try:
                for width in (1360, 820, 390, 320):
                    gallery(browser, url, width, True, opts.output)
                gallery(browser, url, 390, False)
            finally:
                browser.close()
        finally:
            server.shutdown()


if __name__ == "__main__":
    main()
