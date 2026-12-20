"""Input-based checks for Studio controls. Use clean, unrelated browser profiles."""
from argparse import ArgumentParser
from functools import partial
from http.server import ThreadingHTTPServer
import os
from pathlib import Path
from threading import Thread

from playwright.sync_api import expect, sync_playwright
from studio_motion import Site


def controls(browser, url):
    ctx = browser.new_context(viewport={"width": 1360, "height": 930}, reduced_motion="no-preference")
    page, other = ctx.new_page(), ctx.new_page()
    errors = []
    try:
        for current in (other, page):
            current.on("pageerror", lambda error: errors.append(str(error)))
            current.goto(url, wait_until="load")
            current.evaluate("document.fonts.ready")
        page.bring_to_front()
        loc = page.locator
        page.wait_for_function("!!window.AetherMotion?.surface")
        launch = loc(".demo-launch")
        if page.evaluate('matchMedia("(any-hover:hover) and (any-pointer:fine)").matches'):
            bounds = launch.bounding_box()
            launch.hover(position={"x": 12, "y": 15})
            page.wait_for_function('document.querySelector(".demo-launch").style.getPropertyValue("--pull-x") !== ""')
            delta = launch.evaluate('n => parseFloat(n.style.getPropertyValue("--pull-x"))')
            assert abs(delta) <= 4 and delta < 0
            assert launch.bounding_box() == bounds, (bounds, launch.bounding_box())
            page.mouse.move(1, 1)
            page.wait_for_function('!document.querySelector(".demo-launch").style.getPropertyValue("--pull-x")')
        assert page.evaluate("""() => {
            const control = document.querySelector("#studio-toggle");
            control.click();
            const wave = control.querySelector(".tactile-wave");
            return wave && wave.getAttribute("aria-hidden")==="true" && getComputedStyle(wave).pointerEvents==="none";
        }""")
        expect(loc(".tactile-wave")).to_have_count(0)
        page.evaluate('document.querySelector("#notebook").scrollIntoView({behavior:"instant"})')
        expect(loc('#nav-links a[aria-current="location"]')).to_have_attribute("href", "#notebook")
        # Rapid note changes must not animate, replace the selection in, or fade
        # the live text field. The examples stay entirely in this test tab.
        assert page.evaluate("""() => {
            const field = document.querySelector("#note-blocks textarea");
            field.focus({preventScroll: true});
            field.setSelectionRange(2, 6, 'backward');
            const sample = field.value.slice(2,6);
            for (const k of ['pendulum', 'lab', 'pendulum', 'lab']) {
              document.querySelector('[data-page="'+k+'"]').click();
              for (let n = document.querySelector("#note-blocks textarea"); n; n = n.parentElement) {
                if (n.getAnimations().some(a => a.effect?.getKeyframes().some(f => f.opacity === '0'))) return false;
              }
            }
            const edited = document.querySelector("#note-blocks textarea");
            const ok = edited.selectionStart===2 && edited.selectionEnd===6 && edited.value.slice(2,6)===sample;
            edited.dispatchEvent(new Event("compositionstart", {bubbles:true}));
            return ok && !document.querySelector(".note-meta").getAnimations().length;
        }""")
        if not loc(".desk-tabs").is_visible():
            loc("#tools-toggle").click()
        expect(loc(".desk-tabs")).to_be_visible()
        result = page.evaluate("""() => {
            for (const key of ["style","find","insert","find"]) {
                document.querySelector('[data-tool="'+key+'"]').click();
            }
            const slides = document.querySelectorAll(".selection-glide");
            return [slides.length, slides[0]?.parentElement.dataset.tool,
                    !!document.activeElement.closest('[data-tool-panel="find"]')];
        }""")
        assert result == [1, "find", True], result
        expect(loc(".gliding")).to_have_count(0)
        assert page.evaluate("""() => {
            document.querySelector('[data-tool="style"]').click();
            document.querySelector('.quiet-toggle').click();
            return !document.querySelector(".selection-glide,.tactile-wave") && deskMotion.reduce.matches;
        }""")
        expect(other.locator("html")).to_have_attribute("data-quiet", "")
        page.reload(wait_until="load")
        expect(loc(".quiet-toggle")).to_have_attribute("aria-pressed", "true")
        assert not page.evaluate('!!window.AetherMotion.surface')
        assert page.evaluate("""() => {
            const tab = document.querySelector('#tab-import');
            tab.click();
            return !document.querySelector(".gliding") && tab.getAttribute("aria-selected")==="true";
        }""")
        loc(".quiet-toggle").click()
        expect(other.locator("html")).not_to_have_attribute("data-quiet", "")
        page.emulate_media(reduced_motion="reduce")
        expect(loc(".quiet-toggle")).to_be_hidden()
        assert not errors, errors
        print(browser.browser_type.name, "controls, safe press target, interrupted transitions, persistent and system motion PASS", flush=True)
    finally:
        ctx.close()


def task_safety(browser, url):
    """Check the UTF-16 offsets used by the checklist against live note text."""
    ctx = browser.new_context(viewport={"width": 843, "height": 870})
    page, errors = ctx.new_page(), []
    page.on("pageerror", lambda exc: errors.append(str(exc)))
    try:
        page.goto(url + "#notebook", wait_until="load")
        page.locator("#new-note").click()
        field = page.locator("#note-blocks textarea").first
        content = ("⚙️ Forces 📐\n~~~~md\n- [ ] This is a code sample\n~~~~\n"
                   "- [ ] Take moments\n2. [X] Check the result\n- [ ]no space\n")
        field.fill(content)
        tray = page.locator("#note-tasks")
        tray.locator("summary").click()
        tasks = tray.get_by_role("checkbox")
        expect(tasks).to_have_count(2)
        expect(tray.locator(".task-total")).to_have_text("1 of 2")
        before = field.evaluate("""n => {
            const begin = n.value.indexOf("Take moments");
            n.setSelectionRange(begin, begin + 12, "backward");
            return [n.selectionStart, n.selectionEnd, n.selectionDirection];
        }""")
        tasks.first.press("Space")
        done = content.replace("- [ ] Take", "- [x] Take")
        expect(field).to_have_value(done)
        expect(tray.locator(".task-total")).to_have_text("2 of 2")
        assert field.evaluate("n => [n.selectionStart,n.selectionEnd,n.selectionDirection]") == before
        # Input can change before the timer refreshes the projection. Clicking an
        # old task must never replace a code unit at a now-unrelated position.
        field.evaluate("""n => {
            const old = document.querySelector("#note-tasks [role=checkbox]");
            n.value = "new text\\n" + n.value;
            n.dispatchEvent(new Event("input", { bubbles:true }));
            old.click();
        }""")
        expect(field).to_have_value("new text\n" + done)
        expect(tray.locator(".task-update")).to_contain_text("changed")
        field.fill("\n".join(f"- [ ] Check {i}" for i in range(51)))
        expect(tasks).to_have_count(50)
        tray.locator(".more-tasks").click()
        expect(tasks).to_have_count(51)
        expect(tasks.last).to_be_focused()
        field.fill("No tasks")
        expect(tray).to_be_hidden()
        # A dialog inside the expanded notebook must return focus to the pen.
        page.locator("#keep-beam").click()
        page.locator("#expand-notebook").click()
        modal = page.locator("#notebook-window")
        modal.locator(".pen-presets").click()
        expect(modal.locator(".pen-wheel[open]")).to_be_visible()
        page.keyboard.press("Escape")
        expect(modal.locator(".pen-presets")).to_be_focused()
        expect(modal).to_be_visible()
        page.keyboard.press("Escape")
        expect(modal).not_to_be_visible()
        expect(page.locator("#expand-notebook")).to_have_attribute("aria-label", "Expand notebook")
        assert not errors, errors
        print(browser.browser_type.name, "checklist fidelity, rapid edits, paging and nested pen dialog PASS", flush=True)
    finally:
        ctx.close()


def main():
    args = ArgumentParser()
    args.add_argument("--browser", choices=["chromium", "webkit"])
    opts = args.parse_args()
    docs = Path(__file__).resolve().parents[2] / "docs"
    with ThreadingHTTPServer(("127.0.0.1", 0), partial(Site, directory=docs)) as server, sync_playwright() as pw:
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            for name in [opts.browser] if opts.browser else ["chromium", "webkit"]:
                browser = pw.webkit.launch() if name == "webkit" else pw.chromium.launch(
                    executable_path=os.getenv("PLAYWRIGHT_CHROMIUM_EXECUTABLE"))
                try:
                    url = f"http://127.0.0.1:{server.server_port}/"
                    controls(browser, url)
                    task_safety(browser, url)
                finally:
                    browser.close()
        finally:
            server.shutdown()


if __name__ == "__main__":
    main()
