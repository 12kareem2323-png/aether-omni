"""Check every published tutorial through the same controls a visitor uses."""

import argparse
import json
import os
from functools import partial
from http.server import ThreadingHTTPServer
from pathlib import Path
from threading import Thread
from urllib.parse import unquote, urlsplit

from playwright.sync_api import expect, sync_playwright
from tutorial import MediaHandler

ROOT = Path(__file__).resolve().parents[2]
DOCS = ROOT / "docs"
LESSONS = json.loads((ROOT / "tools/device-guides/lessons.json").read_text())
IDS = [item["id"] for item in LESSONS]
SITE = "https://12kareem2323-png.github.io/aether-omni/"


def page_for(browser, base, width, js=True):
    page = browser.new_page(
        viewport={"width": width, "height": 840},
        java_script_enabled=js,
        reduced_motion="reduce",
    )
    errors, requests = [], []
    page.set_default_timeout(12000)
    page.on("pageerror", lambda error: errors.append(str(error)))
    page.on(
        "response",
        lambda r: errors.append((r.status, r.url)) if r.status >= 400 else None,
    )
    page.on("request", lambda r: requests.append(r.url))
    if base.startswith("file:"):
        page.context.set_offline(True)
        page.on(
            "request",
            lambda r: (
                errors.append(r.url) if r.url.startswith(("https:", "http:")) else None
            ),
        )
    page.goto(base)
    return page, errors, requests


def checks(lesson):
    """All printed and GitHub instructions must have equivalent web actions."""
    readme = (ROOT / "README.md").read_text(encoding="utf-8")
    post = (DOCS / "Device-guides.md").read_text(encoding="utf-8")
    home = (DOCS / "index.html").read_text(encoding="utf-8")
    release = "https://github.com/12kareem2323-png/aether-omni/releases/tag/device-guides-0.12.0"
    assert release in readme and release in home
    for key in IDS:
        route = "guides.html#" + key
        assert SITE + route in readme and SITE + route in post and route in home
    assert (
        (DOCS / "assets/guides/Aether-Omni-Device-Guides.pdf")
        .read_bytes()
        .startswith(b"%PDF")
    )
    assert len(IDS) == len(set(IDS)) == 9
    assert lesson == sum(len(d["steps"]) for d in LESSONS)


def desktop(browser, base):
    page, errors, requests = page_for(browser, base + "#iphone", 1366)
    loc = page.locator
    expect(loc(".lesson:visible")).to_have_id("iphone")
    expect(loc(".chooser")).to_be_hidden()
    expect(loc(".rail [aria-current]")).to_have_attribute("href", "#iphone")
    checks(loc(".step").count())
    root = (
        Path(unquote(urlsplit(base).path)).parent if base.startswith("file:") else DOCS
    )
    for href in set(
        loc("[href]").evaluate_all('els => els.map(e=>e.getAttribute("href"))')
    ):
        u = urlsplit(href)
        assert u.scheme in ("", "https")
        if not u.scheme and u.path:
            assert (root / u.path).is_file(), href
        if not u.path and u.fragment:
            assert loc("#" + u.fragment).count() == 1
    assert not any(".mp4" in x or ".vtt" in x for x in requests), (
        "Fetched media before play"
    )
    for d in LESSONS:
        key = d["id"]
        loc('.rail nav a[href="#' + key + '"]').click()
        panel = loc("#" + key)
        expect(panel).to_be_visible()
        expect(page).to_have_url(base + "#" + key)
        expect(panel.locator("h2")).to_be_focused()
        expect(loc("article:visible")).to_have_count(1)
        assert panel.locator("ol a").count() == len(d["steps"])
        for s, step in zip(d["steps"], panel.locator(".step").all()):
            expect(step.locator(".step-title")).to_have_text(s["title"])
            step.click()
            expect(step).to_have_attribute("aria-current", "step")
            photo = panel.locator(".focus-photo img")
            photo.evaluate("i=>i.decode()")
            assert (
                photo.evaluate("i=>i.naturalWidth>200")
                and photo.get_attribute("alt") == s["alt"]
            )
            assert step.evaluate("a => a.href") == photo.evaluate("i => i.src")
        panel.locator(".focus-photo").press("Enter")
        expect(loc("dialog img")).to_be_visible()
        page.keyboard.press("Escape")
        expect(loc("dialog")).to_be_hidden()
        assert not errors, errors
    page.go_back()
    expect(loc(".lesson:visible")).to_have_id("wear-os")
    page.go_forward()
    expect(loc(".lesson:visible")).to_have_id("browser")
    assert not any(".mp4" in x or ".vtt" in x for x in requests)
    assert not errors, errors
    page.close()
    print(
        "All nine direct links, full-size screenshots, keyboard, history and lazy video",
        flush=True,
    )


def small(browser, base):
    page, errors, _ = page_for(browser, base + "#apple-watch", 390)
    select = page.locator("select")
    expect(select).to_have_value("apple-watch")
    expect(page.locator("#apple-watch .setup p")).to_be_hidden()
    page.locator("#apple-watch summary").press("Enter")
    expect(page.locator("#apple-watch .setup p")).to_be_visible()
    for key in IDS:
        select.select_option(value=key)
        expect(page.locator(".lesson:visible")).to_have_id(key)
        expect(page.locator(".rail nav")).to_be_hidden()
        click = page.locator("#" + key + " .step").first
        click.click()
        expect(page.locator("dialog img")).to_be_visible()
        expect(page.locator(".stage p")).to_have_text(
            click.locator(".instruction").inner_text()
        )
        page.locator(".dismiss").click()
        expect(click).to_be_focused()
        assert not errors, errors
    for w in (320, 390, 610, 760, 761, 820, 965, 966, 1024, 1360):
        page.set_viewport_size({"width": w, "height": 740})
        # Check every article including the ones with the longest labels.
        for key in IDS:
            if w <= 965:
                select.select_option(value=key)
            else:
                page.locator(f'.rail nav a[href="#{key}"]').click()
            assert page.evaluate(
                "document.documentElement.scrollWidth <= innerWidth+1"
            ), (key, w)
    assert not errors, errors
    page.close()
    print(
        "Nine guides across ten widths, compact controls, reduced motion and image viewer",
        flush=True,
    )


def switch_media(page):
    # Closing a modal queues a close event for a later frame. Reopen it in
    # the same turn so the previous event can't erase the new photo or clip.
    result = page.evaluate("""async () => {
        const modal = document.querySelector('dialog');
        const lesson = document.querySelector('.lesson:not([hidden])');
        const photo = lesson.querySelector('.focus-photo');
        const play = lesson.querySelector('.watch');
        const swap = next => new Promise(resolve => {
          modal.addEventListener('close', () => {
            requestAnimationFrame(() => resolve(modal.querySelector('.stage > *')?.tagName));
          }, {once: true});
          modal.close();
          next.click();
        });
        photo.click();
        const first = await swap(play);
        const video = modal.querySelector('video');
        const second = await swap(photo);
        return [first, second, video?.paused, video?.hasAttribute('src')];
    }""")
    assert result == ["VIDEO", "IMG", True, False], result
    page.keyboard.press("Escape")
    expect(page.locator("dialog")).to_be_hidden()
    expect(page.locator("dialog .stage > *")).to_have_count(0)
    print("Rapid photo, video and photo changes preserve the latest view", flush=True)


def video(browser, base):
    page, errors, _ = page_for(browser, base + "#mac", 1280)
    switch_media(page)
    for d in LESSONS:
        key = d["id"]
        page.locator(f'.rail nav a[href="#{key}"]').click()
        play = page.locator(".watch:visible")
        play.click()
        v = page.locator("video")
        expect(v).to_be_visible()
        page.wait_for_function("""() => {
            const v=document.querySelector("video");
            return v && v.currentTime>0 && v.videoWidth>0 && Number.isFinite(v.duration);
        }""")
        v.evaluate('v=>{ v.pause(); v.textTracks[0].mode="showing" }')
        page.wait_for_function(
            'document.querySelector("video").textTracks[0]?.cues?.length>1'
        )
        result = v.evaluate("""v => {
            const a=[...v.textTracks[0].cues];
            return { times:[a[0],a[Math.floor(a.length/2)],a[a.length-1]].map(c=>(c.startTime+c.endTime)/2),
              gap:Math.abs(v.duration-a[a.length-1].endTime),
              ordered:a.every((c,i)=>c.startTime<c.endTime && (!i || c.startTime>=a[i-1].endTime)) };
        }""")
        assert result["ordered"] and result["gap"] < 0.055, (key, result)
        for time in result["times"]:
            v.evaluate("(v,time) => {v.currentTime=time}", time)
            page.wait_for_function(
                """time=>{
              const v=document.querySelector("video"), c=v.textTracks[0].activeCues?.[0];
              return !v.seeking && v.readyState>=2 && c && c.startTime<=time && time<c.endTime;
            }""",
                arg=time,
            )
        page.keyboard.press("Escape")
        expect(v).to_have_count(0)
        expect(play).to_be_focused()
        assert not errors, errors
        print(key, "playback, seek, captions and close", flush=True)
    page.close()


def run(browser, base, skip_video=False):
    desktop(browser, base)
    small(browser, base)
    if not skip_video:
        video(browser, base)
    plain, errors, requests = page_for(browser, base + "#wear-os", 320, False)
    expect(plain.locator("article:visible")).to_have_count(len(IDS))
    wear_mp4 = (
        "Videos/08-wear-os.mp4"
        if base.startswith("file:")
        else "assets/guides/wear-os.mp4"
    )
    expect(plain.locator("#wear-os .watch")).to_have_attribute("href", wear_mp4)
    expect(plain.locator(".rail nav")).to_be_visible()
    assert plain.evaluate("document.documentElement.scrollWidth<=innerWidth+1")
    assert not errors, errors
    assert not any(".mp4" in x for x in requests)
    plain.close()
    print("No-script instructions, links and images", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--browser", choices=("chromium", "webkit"), default="chromium")
    source = parser.add_mutually_exclusive_group()
    source.add_argument(
        "--base", help="Serve from an existing site, including its final slash"
    )
    source.add_argument(
        "--offline",
        type=Path,
        help="Open the extracted Start here.html with network disabled",
    )
    parser.add_argument(
        "--skip-video", action="store_true", help="For engines built without H.264"
    )
    args = parser.parse_args()
    with (
        ThreadingHTTPServer(
            ("127.0.0.1", 0), partial(MediaHandler, directory=str(DOCS))
        ) as srv,
        sync_playwright() as pw,
    ):
        Thread(target=srv.serve_forever, daemon=True).start()
        try:
            engine = (
                pw.webkit.launch()
                if args.browser == "webkit"
                else pw.chromium.launch(
                    executable_path=os.getenv("PLAYWRIGHT_CHROMIUM_EXECUTABLE")
                )
            )
            try:
                base = (
                    args.offline.resolve().as_uri()
                    if args.offline
                    else (args.base or f"http://127.0.0.1:{srv.server_port}/")
                    + "guides.html"
                )
                run(engine, base, args.skip_video)
            finally:
                engine.close()
        finally:
            srv.shutdown()
