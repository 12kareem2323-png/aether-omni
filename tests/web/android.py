"""Exercise Android distribution links and screen controls on the static site."""
import argparse
from functools import partial
from http.server import ThreadingHTTPServer
from os import environ
from pathlib import Path
from threading import Thread
from urllib.parse import urljoin

from playwright.sync_api import expect, sync_playwright

from studio_motion import Site


ROOT = Path(__file__).resolve().parents[2]
REPO = "https://github.com/12kareem2323-png/aether-omni"
BASE = REPO + "/releases/download/android-v0.12.0/"
FILES = {"Android": 54688494, "Android-Lite": 2956164, "WearOS": 2840001}
SCREENS = {"phone": (540, 1200), "tablet": (1568, 980), "fold": (884, 1104), "wear": (384, 384)}


def check_privacy(browser, url):
    """The Play listing needs a public, script-free policy on small and large screens."""
    for width, theme in [(320, "light"), (1280, "dark")]:
        page = browser.new_page(viewport={"width": width, "height": 800},
                                java_script_enabled=False, color_scheme=theme)
        try:
            result = page.goto(urljoin(url, "android-privacy.html"))
            assert result and result.ok and "text/html" in result.headers["content-type"]
            expect(page.get_by_role("heading", level=1, name="Privacy policy")).to_be_visible()
            expect(page.get_by_text("Camera and watch codes")).to_be_visible()
            expect(page.get_by_text("How to erase your data")).to_be_visible()
            expect(page.get_by_role("link", name="12kareem2323@gmail.com")).to_have_attribute(
                "href", "mailto:12kareem2323@gmail.com")
            expect(page.locator("script, form, iframe")).to_have_count(0)
            assert page.evaluate("document.documentElement.scrollWidth <= innerWidth")
            expect(page.get_by_role("link", name="Android downloads")).to_have_attribute(
                "href", "./#android-downloads")
        finally:
            page.close()


def check_press_during_reveal(browser, url):
    """Focus may finish an entrance while the pointer is still down."""
    ctx = browser.new_context(viewport={"width": 320, "height": 780}, reduced_motion="no-preference")
    try:
        page = ctx.new_page()
        # Hold the Android intro at its first frame so a fast runner cannot
        # accidentally wait out the focus/press race. Keep the actual keyframes.
        page.add_init_script("""(() => {
          const play = Element.prototype.animate;
          Element.prototype.animate = function(...args) {
            const animation = play.apply(this, args);
            if (this.matches('#android .section-intro')) {
              animation.pause();
              animation.currentTime = 0;
              this.dataset.holding = "true";
            }
            return animation;
          };
        })()""")
        page.goto(url, wait_until="load")
        page.evaluate("document.fonts.ready")
        jump = page.locator("#android .droid-jump")
        jump.evaluate('el => el.scrollIntoView({behavior: "instant", block: "center"})')
        expect(page.locator("#android .section-intro")).to_have_attribute("data-holding", "true")
        expect(jump).to_be_in_viewport(ratio=1)
        initial = jump.bounding_box()
        page.mouse.move(initial["x"] + initial["width"] / 2, initial["y"] + initial["height"] / 2)
        page.mouse.down()
        pressed = jump.bounding_box()
        page.mouse.up()
        assert abs(initial["y"] - pressed["y"]) < 1, (initial, pressed)
        expect(page).to_have_url(urljoin(url, "#android-downloads"))
        expect(page.locator("#android-downloads")).to_be_focused()
        print("A press during the first frame opens the installer choices")
    finally:
        ctx.close()


def check(browser, url, width, js, output):
    ctx = browser.new_context(viewport={"width": width, "height": 900}, java_script_enabled=js,
                              reduced_motion="reduce" if width == 390 else "no-preference")
    try:
        page = ctx.new_page()
        errors = []
        page.on("pageerror", lambda exc: errors.append(str(exc)))
        page.goto(urljoin(url, "#android"), wait_until="load")
        section = page.locator("#android")
        expect(section).to_be_visible()
        expect(page.locator('.compatibility a[href="#android"]')).to_be_visible()
        expect(page.locator('#screens a[href="#android"]')).to_be_visible()
        expect(page.locator('#download a[href="#android-downloads"]')).to_be_visible()
        expect(section.get_by_role("group", name="Preview Android screens")).to_be_visible()
        expect(section.locator("#show-tablet")).to_be_checked()
        files = section.locator("a.droid-file")
        expect(files).to_have_count(3)
        for index, (name, size) in enumerate(FILES.items()):
            target = BASE + f"Aether-Omni-0.12.0-{name}.apk"
            expect(files.nth(index)).to_have_attribute("href", target)
            expect(files.nth(index)).to_contain_text(f"{size / 1e6:.1f} MB")
            for document in [ROOT / "README.md", ROOT / "docs" / "Android.md"]:
                assert target in document.read_text(), (target, document)
        expect(section.get_by_role("link", name="Privacy policy")).to_have_attribute(
            "href", "android-privacy.html")
        expect(section.get_by_text("SHA-256 checksums")).to_have_attribute("href", BASE + "SHA256SUMS.txt")
        expect(section.get_by_text("Installation guide")).to_have_attribute(
            "href", REPO + "/blob/android-v0.12.0/docs/Android.md")
        page.evaluate("document.fonts.ready")
        # Finish the initial deep-link scroll before pressing keys in the gallery.
        section.evaluate('el => el.scrollIntoView({behavior: "instant", block: "start"})')
        section.locator("#show-tablet").focus()
        page.keyboard.press("ArrowRight")
        expect(section.locator("#show-fold")).to_be_checked()
        for theme in (["blue", "sticker"] if js else ["static"]):
            if theme == "sticker":
                page.locator("#studio-toggle").click()
                expect(page.locator("html")).to_have_attribute("data-studio", "sticker")
                if width != 390:
                    page.locator(".quiet-toggle").click()
                    expect(page.locator("html")).to_have_attribute("data-quiet", "")
            handoff = section.get_by_role("button", name="Open on phone")
            jump = section.get_by_role("link", name="Choose a download")
            if width > 940:
                expect(jump).to_have_count(0)
                handoff.focus()
                page.keyboard.press("Enter")
                dialog = page.get_by_role("dialog", name="Open on your phone")
                expect(dialog).to_be_visible()
                code = dialog.locator("img")
                expect(code).to_have_attribute("src", "assets/android-downloads.png")
                code.evaluate("el => el.decode()")
                assert code.evaluate("el => el.naturalWidth == 360 && el.naturalHeight == 360")
                if output:
                    output.mkdir(exist_ok=True, parents=True)
                    dialog.screenshot(path=output / f"qr-{width}-{theme}.png")
                done = dialog.get_by_role("button", name="Done")
                expect(done).to_be_focused()
                page.keyboard.press("Escape" if theme == "blue" else "Enter")
                expect(dialog).to_be_hidden()
                expect(handoff).to_be_focused()
                # WebKit does not move keyboard focus to a pointer-activated button.
                handoff.click()
                done.click()
                expect(dialog).to_be_hidden()
            else:
                expect(handoff).to_have_count(0)
                # Switching the gallery or theme can move this target. Start each
                # real click at rest, including when the URL already has this hash.
                jump.evaluate('el => el.scrollIntoView({behavior: "instant", block: "center"})')
                expect(jump).to_be_in_viewport(ratio=1)
                jump.click()
                expect(page).to_have_url(urljoin(url, "#android-downloads"))
                expect(section.locator("#android-downloads")).to_be_focused()
                expect(files.first).to_be_in_viewport()
                section.evaluate('el => el.scrollIntoView({behavior: "instant", block: "start"})')
            for kind, dimensions in SCREENS.items():
                section.locator(f'label[for="show-{kind}"]').click()
                expect(section.locator(".droid-view:visible")).to_have_count(1)
                photo = section.locator(f".droid-{kind} img:visible")
                expect(photo).to_be_visible()
                photo.scroll_into_view_if_needed()
                photo.evaluate("el => el.decode()")
                assert photo.evaluate("el => [el.naturalWidth, el.naturalHeight]") == list(dimensions)
                assert photo.get_attribute("alt")
                href = f"assets/screens/android-{kind}.webp"
                expect(photo).to_have_attribute("src", href)
                expect(section.locator(f".droid-{kind} a:visible")).to_have_attribute("href", href)
                if theme == "sticker" or width == 390:
                    assert photo.evaluate("el => getComputedStyle(el.parentElement).animationName") == "none"
                assert section.evaluate("el => el.scrollWidth <= el.clientWidth + 1"), (width, theme, kind)
                assert page.evaluate("document.documentElement.scrollWidth <= innerWidth + 1"), (width, theme)
                if kind == "fold":
                    for position, name, shape in (("cover", "cover", [442, 1104]),
                                                  ("table", "tabletop", [1104, 884]),
                                                  ("open", "fold", [884, 1104])):
                        section.locator(f'label[for="fold-{position}"]').click()
                        expect(photo).to_have_count(1)
                        photo.scroll_into_view_if_needed()
                        photo.evaluate("el => el.decode()")
                        assert photo.evaluate("el => [el.naturalWidth, el.naturalHeight]") == shape
                        expect(section.locator(".fold-stage a:visible")).to_have_attribute(
                            "href", f"assets/screens/android-{name}.webp")
                        assert section.evaluate("el => el.scrollWidth <= el.clientWidth + 1"), (width, position)
                        if js and output and width in (1360, 390):
                            output.mkdir(exist_ok=True, parents=True)
                            section.locator(".droid-stage").screenshot(
                                path=output / f"fold-{width}-{theme}-{position}.png", animations="disabled")
                if output and js and ((kind == "tablet" and width >= 820) or (kind == "phone" and width < 820)):
                    output.mkdir(exist_ok=True, parents=True)
                    section.screenshot(path=output / f"android-{width}-{theme}.png", animations="disabled")
        assert not errors, errors
        print(f"Android screenshots and downloads OK · {width}px · JS {js}")
    finally:
        ctx.close()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--browser", choices=["chromium", "webkit"], default="chromium")
    parser.add_argument("--site")
    parser.add_argument("--output", type=Path)
    options = parser.parse_args()
    with ThreadingHTTPServer(("127.0.0.1", 0), partial(Site, directory=ROOT / "docs")) as server, sync_playwright() as pw:
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            url = options.site or f"http://127.0.0.1:{server.server_port}/"
            browser = pw.webkit.launch() if options.browser == "webkit" else pw.chromium.launch(
                executable_path=environ.get("PLAYWRIGHT_CHROMIUM_EXECUTABLE"))
            try:
                check_privacy(browser, url)
                check_press_during_reveal(browser, url)
                for width in (1360, 960, 820, 390, 320):
                    check(browser, url, width, True, options.output)
                check(browser, url, 390, False, None)
            finally:
                browser.close()
        finally:
            server.shutdown()


if __name__ == "__main__":
    main()
