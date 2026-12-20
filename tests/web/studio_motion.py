"""Run with Python + Playwright. Exercises the built static site, including failed imports."""
import argparse
from base64 import b64encode
from functools import partial
from http.server import ThreadingHTTPServer
import json
import os
from pathlib import Path
from threading import Thread
from urllib.parse import urlsplit
from zipfile import ZipFile

from playwright.sync_api import expect, sync_playwright
from tutorial import MediaHandler


class Site(MediaHandler):
    def log_request(self, *args, **kwargs):
        pass


def check(browser, origin, width, height, out, mode="live"):
    quiet = mode == "calm"
    page = browser.new_page(viewport={"width": width, "height": height},
                            reduced_motion="reduce" if quiet else "no-preference", color_scheme="dark")
    page.set_default_timeout(8000)
    tag = f"{browser.browser_type.name}-{width}-{mode}"
    req, errors = [], []
    loc = page.locator
    page.on("pageerror", lambda e: errors.append(str(e)))
    page.on("request", lambda r: req.append(r.url))
    if mode == "failed":
        page.route("**/assets/motion/*", lambda route: route.abort())
    def image(name):
        # A successful click does not prove the composited page was visible.
        # Inspect the captured pixels as well as the underlying HTML.
        shot = page.screenshot(path=out / f"{tag}-{name}.png" if out else None)
        variation = page.evaluate("""async src => {
          const img = new Image();
          img.src = 'data:image/png;base64,' + src;
          await img.decode();
          const ctx = document.createElement('canvas').getContext('2d');
          ctx.drawImage(img, 0, 0, 128, 96);
          const data = ctx.getImageData(0, 0, 128, 96).data;
          let low = 255, high = 0;
          for (let i = 0; i < data.length; i += 4) {
            low = Math.min(low, data[i+1]);
            high = Math.max(high, data[i+1]);
          }
          return high - low;
        }""", b64encode(shot).decode("ascii"))
        assert variation >= 48, (tag, name, "blank render", variation)
    def loaded():
        return {urlsplit(url).path.rsplit("/", 1)[-1] for url in req if "/assets/motion/" in url}
    def centre(target):
        target.evaluate("el => el.scrollIntoView({block:'center', behavior:'instant'})")
    def check_layout():
        assert page.evaluate("document.documentElement.scrollWidth <= innerWidth + 1"), tag
        for control in ("#studio-toggle", ".nav-menu", ".quiet-toggle"):
            el = loc(control)
            if el.is_visible():
                b = el.bounding_box()
                assert b["x"] >= 0 and b["x"] + b["width"] <= width, b
    try:
        page.goto(origin, wait_until="load")
        page.evaluate("document.fonts.ready")
        expect(loc("#keep-beam")).to_be_enabled()
        expect(loc("html")).to_have_attribute("data-studio", "blue")
        check_layout()
        if not quiet and mode != "failed":
            page.wait_for_function("!!window.AetherMotion?.surface")
        assert not any("moments.mp4" in url for url in req), req[-2:]
        assert loaded() == (set() if quiet else {"surface.js"}), loaded()
        loc("#studio-toggle").click()
        expect(loc("html")).to_have_attribute("data-studio", "sticker")
        check_layout()
        page.reload(wait_until="load")
        expect(loc("html")).to_have_attribute("data-studio", "sticker")
        centre(loc("#load-distance"))
        expect(loc("#load-distance")).to_be_in_viewport()
        loc("#load-distance").focus()
        loc("#load-distance").press("Home")
        for tick in range(2, 19):
            if tick != 2:
                loc("#load-distance").press("ArrowRight")
            expect(loc("#beam-readout")).to_have_text(f"{tick / 10:.1f} m")
            expect(loc("#left-force")).to_have_text(f"{120-6*tick} N")
            expect(loc("#right-force")).to_have_text(f"{6*tick} N")
            expect(loc("#beam-working")).to_contain_text(f"{12*tick} N·m")
            expect(loc("#beam-arrow")).to_have_attribute("transform", f"translate({40+20*tick} 0)")
            ratios = page.locator(".force-share i").evaluate_all("""marks =>
                marks.map(mark => new DOMMatrix(getComputedStyle(mark).transform).a)""")
            assert len(ratios)==2 and abs(ratios[0]+ratios[1]-1) < .0001, ratios
            assert abs(ratios[1] - tick/20) < .0001, ratios
        if quiet:
            assert not loc(".balance-desk").evaluate("n => n.getAnimations({subtree:true}).length")
        image("lesson")
        loc("#balance-reset").click()
        expect(loc("#beam-readout")).to_have_text("1.0 m")
        if quiet:
            expect(loc("#balance-play")).to_be_hidden()
            assert not loaded()
        else:
            loc("#balance-play").click()
            if mode == "failed":
                expect(loc("#balance-status")).to_contain_text("Playback unavailable")
            else:
                expect(loc("#beam-readout")).not_to_have_text("1.0 m")
                assert "beam.js" in loaded()
                loc("#load-distance").press("Home")
                expect(loc("#balance-play")).to_have_text("Play")
                loc("#balance-play").click()
                page.emulate_media(reduced_motion="reduce")
                expect(loc("#balance-play")).to_be_hidden()
                expect(loc("#balance-play")).to_have_attribute("aria-pressed", "false")
                page.emulate_media(reduced_motion="no-preference")
                expect(loc("#balance-play")).to_be_visible()
        loc("#load-distance").press("End")
        expect(loc("#beam-readout")).to_have_text("1.8 m")
        # The silent example is fixed at 0.5 m and mustn't change the selected live problem.
        if mode == "live":
            loc("#beam-lesson summary").click()
            film = loc("#beam-lesson video")
            if film.evaluate("v => Boolean(v.canPlayType('video/mp4'))"):
                film.evaluate("v => { v.muted=true; return v.play(); }")
                page.wait_for_function("document.querySelector('#beam-lesson video').currentTime > 0")
                assert abs(film.evaluate("v => v.duration") - 17) < .05
            loc("#beam-lesson summary").click()
            expect(film).to_have_js_property("paused", True)
            expect(loc("#beam-readout")).to_have_text("1.8 m")
        if loc("#beam-gif").is_visible() and mode != "failed":
            centre(loc("#beam-gif"))
            # A real cancel and retry, even on a machine that can finish a
            # very small GIF before a second Playwright request is scheduled.
            assert page.evaluate("""() => {
                const run = document.querySelector("#beam-gif");
                const progress = document.querySelector("#beam-export");
                run.click();
                if (!run.disabled || progress.hidden) return false;
                document.querySelector("#beam-cancel").click();
                const gauge = progress.querySelector("[role=progressbar]");
                window.__exportTotals = [];
                new MutationObserver(() => window.__exportTotals.push(+gauge.getAttribute("aria-valuenow")))
                  .observe(gauge, {attributeFilter:["aria-valuenow"]});
                return !run.disabled && progress.hidden && document.activeElement === run;
            }""")
            expect(loc("#balance-status")).to_have_text("Animation cancelled.")
            with page.expect_download(timeout=20000) as event:
                loc("#beam-gif").click()
            gif = event.value
            readings = page.evaluate("window.__exportTotals")
            assert len(readings) >= 17 and readings == sorted(readings) and readings[-1] == 100, readings
            expect(loc("#beam-export")).to_be_hidden()
            if not quiet:
                expect(loc("#balance-status svg")).to_be_attached()
            raw = gif.path().read_bytes()
            assert raw.startswith(b"GIF89a") and raw.endswith(b";"), raw[:10]
            assert int.from_bytes(raw[6:8], "little") == 600 and int.from_bytes(raw[8:10], "little") == 336
            assert raw.count(bytes.fromhex("21f904")) >= 17
            assert "encode-worker.js" in loaded()
            assert ("confirm.js" in loaded()) == (not quiet)
            if out:
                gif.save_as(out / (tag + ".gif"))
            expect(loc("#balance-status svg")).to_have_count(0)
            print(tag, "GIF", len(raw), "bytes", flush=True)
        loc("#keep-beam").click()
        expect(loc("#personal-title")).to_have_value("Balancing a beam · 1.8 m")
        expect(loc(".board-surface")).to_have_count(1)
        tail = loc("#note-blocks textarea").last
        assert "216 N·m" in tail.input_value()
        surface = loc(".board-surface")
        centre(surface)
        preset = loc(".pen-presets")
        preset.click()
        wheel = loc(".pen-wheel[open]")
        expect(wheel).to_be_visible()
        expect(wheel.get_by_role("button")).to_have_count(7)
        for choice in wheel.get_by_role("button").all():
            expect(choice).to_be_in_viewport()
            assert choice.evaluate("""b => {
                const r = b.getBoundingClientRect();
                return r.height >= 44 && r.width >= 44 && b.contains(document.elementFromPoint(
                  r.x+r.width/2,r.y+r.height/2));
            }""")
        page.keyboard.press("Escape")
        expect(preset).to_be_focused()
        preset.press("Enter")
        image("pen-wheel")
        wheel.locator('[data-recipe="Label"]').focus()
        page.keyboard.press("ArrowRight")
        expect(wheel.locator('[data-recipe="Title"]')).to_be_focused()
        page.keyboard.press("Enter")
        expect(wheel).to_have_count(0)
        expect(loc("[data-pen-width]")).to_have_value("6")
        expect(loc('.board-palette [data-ink="blue"]')).to_have_attribute("aria-pressed","true")
        surface.focus()
        surface.press("Space")
        surface.press("ArrowRight")
        surface.press("Space")
        expect(loc(".board-lines polyline")).to_have_attribute("stroke-width","6")
        expect(loc(".board-lines polyline")).to_have_attribute("data-ink","blue")
        tail.fill(tail.input_value() + "\nThe larger reaction is at B. [[Support notes]]")
        expect(loc("#local-save-state")).to_have_text("Saved in this browser")
        centre(surface)
        page.evaluate("""async () => {
          await document.fonts.ready;
          await new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(() => resolve())));
        }""")
        expect(surface).to_be_in_viewport()
        image("drawing")
        centre(tail)
        checklist = loc("#note-tasks")
        expect(checklist).to_be_visible()
        checklist.locator("summary").click()
        expect(checklist.locator(".task-total")).to_have_text("0 of 2")
        items = checklist.get_by_role("checkbox")
        before = tail.input_value()
        items.first.click()
        expect(checklist.locator(".task-total")).to_have_text("1 of 2")
        expect(items.first).to_have_attribute("aria-checked", "true")
        expect(tail).to_have_value(before.replace("- [ ]", "- [x]", 1))
        expect(loc("#local-save-state")).to_have_text("Saved in this browser")
        centre(checklist)
        image("checklist")
        loc("#studio-toggle").click()
        expect(loc("html")).to_have_attribute("data-studio", "blue")
        assert "larger reaction" in tail.input_value()
        with page.expect_download() as event:
            loc("#save-for-mac").click()
        if out:
            event.value.save_as(out / (tag + ".zip"))
        with ZipFile(event.value.path()) as archive:
            assert archive.testzip() is None
            body = archive.read("text.md").decode()
            assert "larger reaction" in body and "12 N upwards" in body and "108 N upwards" in body
            objects = json.loads(archive.read("_assets/Whiteboards/board-1.engboard"))["elements"]
            labels = {obj["text"] for obj in objects if obj["kind"] == "text"}
            assert labels.issuperset({"120 N", "12 N", "108 N", "2 m span"}), labels
            assert sum(obj["kind"] == "stroke" for obj in objects) == 1, [o["kind"] for o in objects]
            assert not any(obj["locked"] for obj in objects)
        page.reload(wait_until="load")
        if not loc("#personal-title").is_visible():
            page.get_by_text("Balancing a beam · 1.8 m", exact=True).first.click()
        expect(loc(".board-surface")).to_have_count(1)
        assert "Support notes" in tail.input_value()
        expect(loc("[data-pen-width]")).to_have_value("6")
        expect(loc(".board-lines polyline")).to_have_attribute("stroke-width","6")
        expect(checklist.locator(".task-total")).to_have_text("1 of 2")
        if width > 920:
            loc('[data-tool="find"]').click()
            for scope in ("drawings", "tasks", "links"):
                loc("#desk-scope").select_option(scope)
                loc("#find-line").fill("larger reaction")
                # Multi-word search ranks exact phrases above partial matches.
                expect(loc("#found-passages button").first).to_contain_text("The larger reaction")
                loc("#find-line").fill("larger")
                expect(loc("#found-passages button")).to_have_count(1)
                expect(loc("#found-passages")).to_contain_text("Balancing a beam")
                loc("#find-line").fill("")
                expect(loc("#found-passages")).to_contain_text("Balancing a beam")
            image("filter")
        assert not errors, errors
        assert not [url for url in req if url.startswith("http") and not url.startswith(origin)]
        print(tag, "PASS · manual steps, theme, export, keyboard ink, persistence and isolation", flush=True)
    except Exception:
        image("problem")
        print(tag, "JS errors", errors, "chunks", loaded(), flush=True)
        raise
    finally:
        page.close()


def main():
    opts = argparse.ArgumentParser()
    opts.add_argument("--browser", choices=["chromium", "webkit"], default="chromium")
    opts.add_argument("--evidence", type=Path)
    opts.add_argument("--case", choices=["live", "calm", "failed"])
    args = opts.parse_args()
    if args.evidence:
        args.evidence.mkdir(parents=True, exist_ok=True)
    docs = Path(__file__).resolve().parents[2] / "docs"
    with ThreadingHTTPServer(("127.0.0.1", 0), partial(Site, directory=docs)) as http, sync_playwright() as pw:
        Thread(target=http.serve_forever, daemon=True).start()
        browser = (pw.webkit.launch() if args.browser == "webkit" else
                   pw.chromium.launch(executable_path=os.getenv("PLAYWRIGHT_CHROMIUM_EXECUTABLE")))
        try:
            for w, h, mode in [(1360, 880, "live"), (390, 844, "calm"), (320, 720, "failed")]:
                if not args.case or args.case == mode:
                    check(browser, f"http://127.0.0.1:{http.server_port}/", w, h, args.evidence, mode)
        finally:
            browser.close()
            http.shutdown()


if __name__ == "__main__":
    main()
