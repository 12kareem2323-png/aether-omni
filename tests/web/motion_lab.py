"""Check the private adapter lab in its intended local file context."""
from pathlib import Path
import argparse
import os

from playwright.sync_api import expect, sync_playwright


def exercise(browser, folder, capture, width, quiet):
    p = browser.new_page(viewport={"width": width, "height": 890},
                         reduced_motion="reduce" if quiet else "no-preference")
    p.set_default_timeout(5500)
    name = f"lab-{browser.browser_type.name}-{width}"
    errors, network = [], []
    p.on("pageerror", lambda exc: errors.append(str(exc)))
    p.on("console", lambda msg: print("Console", msg.text[:180]) if msg.type in ("error", "warning") else None)
    p.on("request", lambda req: network.append(req.url) if not req.url.startswith("file:") else None)
    p.goto((folder / "index.html").as_uri())
    articles = p.locator("article")
    expect(articles).to_have_count(15)
    assert len(p.frames) == 1
    p.locator("input").fill("GIF")
    expect(articles).to_have_count(2)
    expect(articles.locator("h2")).to_have_text(["Lottie", "gifenc"])
    p.select_option("#runtime", "worker")
    expect(articles).to_have_count(1)
    expect(articles.locator("h2")).to_have_text("gifenc")
    p.locator("#clear").click()
    p.select_option("#verdict", "CORE")
    expect(articles).to_have_count(2)
    p.select_option("#runtime", "browser")
    expect(articles).to_have_count(2)
    p.locator("#clear").click()
    p.select_option("#sort", "score")
    expect(articles.first.locator("h2")).to_have_text("Motion")
    if quiet:
        p.locator("#style").click()
    assert p.evaluate("document.documentElement.scrollWidth <= innerWidth")
    if capture:
        p.screenshot(path=capture / (name+".png"))
    p.locator("#only").click()
    expect(articles).to_have_count(6)
    for engine in ["konva", "two", "shifty", "tween", "ola", "lume"]:
        control = p.locator(f'[data-engine="{engine}"]')
        control.click()
        f = p.frame_locator("iframe")
        slider = f.locator("input")
        ready = f.locator("body")
        expect(slider).to_be_visible()
        result = ready.get_attribute("data-ready")
        assert result == "yes" or (engine == "lume" and result == "fallback"), (name, engine, result, errors)
        slider.focus()
        slider.press("Home")
        expect(f.locator("output")).to_have_text("0.2 m · left 108 N · right 12 N")
        slider.press("End")
        expect(f.locator("output")).to_have_text("1.8 m · left 12 N · right 108 N")
        if engine in {"shifty", "tween", "ola"}:
            cue = f.locator("#stage span")
            if quiet:
                assert cue.get_attribute("data-position") == "18.000"
            expect(cue).to_have_attribute("data-position", "18.000")
        if engine == "two":
            expect(f.locator("#stage svg")).to_have_count(1)
        if engine == "konva":
            canvas = f.locator("canvas").first
            expect(canvas).to_be_visible()
            if width > 600:
                box = canvas.bounding_box()
                p.mouse.move(box["x"]+254, box["y"]+45)
                p.mouse.down()
                p.mouse.move(box["x"]+150, box["y"]+45, steps=8)
                p.mouse.up()
                expect(slider).to_have_value("10")
        if engine == "lume" and result == "yes":
            expect(f.locator("lume-box").last).to_have_attribute("position","104 3 0")
        if capture:
            p.wait_for_timeout(380)
            p.locator("dialog").screenshot(path=capture / (name+"-"+engine+".png"))
        print(name, engine, result, flush=True)
        p.keyboard.press("Escape")
        expect(p.locator("iframe")).to_have_count(0)
        expect(control).to_be_focused()
    assert not errors and not network, (errors, network)
    p.close()


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("dist", type=Path)
    ap.add_argument("--evidence", type=Path)
    ap.add_argument("--browser", choices=["chromium", "webkit"], default="chromium")
    args = ap.parse_args()
    if args.evidence:
        args.evidence.mkdir(exist_ok=True, parents=True)
    with sync_playwright() as driver:
        config = {}
        if args.browser == "chromium" and os.getenv("PLAYWRIGHT_CHROMIUM_EXECUTABLE"):
            config["executable_path"] = os.environ["PLAYWRIGHT_CHROMIUM_EXECUTABLE"]
        app = getattr(driver, args.browser).launch(**config)
        for screen in [1240, 375]:
            exercise(app, args.dist.resolve(), args.evidence, screen, screen == 375)
        app.close()
