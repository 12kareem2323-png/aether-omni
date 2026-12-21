"""Offline production of captioned screen guides. Nothing runs in the app."""

import argparse
import os
import subprocess
import tempfile
from html import escape
from pathlib import Path

from catalog import DOCS, HERE, data, film, literal, markup, photo
from playwright.sync_api import sync_playwright

FPS = 30
DISSOLVE = 0.4

SHOW = """async frame => {
 const q = selector => document.querySelector(selector);
 q('#device').textContent = frame.name;
 q('.kicker').textContent = frame.label;
 q('h1').innerHTML = frame.heading;
 q('p').innerHTML = frame.body;
 q('#track').replaceChildren(...Array.from({length:frame.total},(_,i)=>{
   const part = document.createElement('i');
   if(i < frame.step) part.className = 'read';
   return part;
 }));
 q('#origin').textContent = frame.capture;
 const picture = q('#image');
 picture.src = frame.path;
 await picture.decode();
 await document.fonts.ready;
 const ratio = picture.naturalWidth / picture.naturalHeight;
 document.body.className = ratio >= 1.1 ? 'wide' : frame.shape;
 const box = sel => q(sel).getBoundingClientRect();
 const safeText = box('header').bottom+8 < box('.copy').top &&
    box('.copy').bottom+8 < box('footer').top && q('p').scrollWidth <= q('p').clientWidth+1;
 const safePic = box('#image').top >= 18 && box('#image').bottom <= 882;
 if(!safeText || !safePic) throw Error('Outside frame '+frame.path+ ' '+JSON.stringify([box('.copy'),box('#image')]));
}"""


def split_caption(text):
    """Prefer sentence ends and keep labels, numbers and units together."""
    words = text.split()

    def cuts(text_words, limit):
        for i in range(1, len(text_words)):
            left, right = " ".join(text_words[:i]), " ".join(text_words[i:])
            if max(len(left), len(right)) > limit:
                continue
            stop = left[-1] in ".?!" and not text_words[i][0].isdigit()
            awkward = right.split()[0] in {
                "N",
                "m",
                "N·m",
                "→",
                "×",
                "=",
            } or text_words[i - 1] in {
                "a",
                "an",
                "at",
                "the",
                "to",
                "your",
                "and",
                "or",
                "of",
                "→",
                "×",
                "=",
            }
            penalty = abs(len(left) - len(right)) + 65 * awkward
            yield penalty - (43 if stop else 17 if left[-1] == "," else 0), i

    # Each step is short enough for at most two two-line cues.
    if len(text) <= 70:
        phrases = [words]
    else:
        _, cut = min(cuts(words, 78))
        phrases = [words[:cut], words[cut:]]
    for i, phrase in enumerate(phrases):
        if len(" ".join(phrase)) > 42:
            _, at = min(cuts(phrase, 42))
            phrases[i] = [" ".join(phrase[:at]) + "\n" + " ".join(phrase[at:])]
    return [" ".join(phrase) for phrase in phrases]


def stamp(ms):
    return (
        f"{ms // 3600000:02}:{ms // 60000 % 60:02}:{ms // 1000 % 60:02}.{ms % 1000:03}"
    )


def captions(steps):
    result = ["WEBVTT", ""]
    durations = []
    now = 0
    for step in steps:
        cues = split_caption(literal(step["body"]))
        lengths = [max(2400, ((len(cue) * 65 + 99) // 100) * 100) for cue in cues]
        # Allow enough time to read and look at the UI, even on the shortest cards.
        if sum(lengths) < 7000:
            lengths[-1] += 7000 - sum(lengths)
        durations.append(sum(lengths) / 1000)
        for cue, length in zip(cues, lengths):
            result += [
                f"{stamp(now)} --> {stamp(now + length)}",
                escape(cue, quote=False),
                "",
            ]
            now += length
    return "\n".join(result), durations


def render_frames(page, item, stage):
    frames = []
    for i, step in enumerate(item["steps"], start=1):
        first, last = escape(step["title"]).rsplit(" ", 1)
        shape = {"apple-watch": "wrist", "wear-os": "round"}.get(item["id"], "")
        if step["photo"] in ("wear-receive", "wear-task"):
            shape = ""
        page.evaluate(
            SHOW,
            {
                "name": item["name"],
                "step": i,
                "total": len(item["steps"]),
                "label": f"Step {i:02} of {len(item['steps']):02}",
                "heading": f"{first} <b>{last}</b>",
                "body": markup(step["body"]),
                "path": (DOCS / photo(step["photo"])).as_uri(),
                "shape": shape,
                "capture": item["from"],
            },
        )
        image = stage / f"{item['id']}-{i}.png"
        page.screenshot(path=image)
        frames.append(image)
    return frames


def encode(frames, durations, dest):
    cmd = ["ffmpeg", "-nostdin", "-y", "-v", "error", "-filter_complex_threads", "3"]
    graph, time = [], 0
    for i, (frame, duration) in enumerate(zip(frames, durations)):
        # Decode each still once. Duplicate frames after conversion in the filter.
        cmd.extend(["-i", str(frame)])
        n = (
            round((time + duration) * FPS)
            - round(time * FPS)
            + (round(FPS * DISSOLVE) if i != len(frames) - 1 else 0)
        )
        graph.append(
            f"[{i}:v]format=yuv444p,loop=loop={n - 1}:size=1:start=0,settb=1/{FPS},setpts=N,fps={FPS}[i{i}]"
        )
        if i:
            graph.append(
                f"[out{i - 1}][i{i}]xfade=transition=fade:duration={DISSOLVE}:offset={time}[out{i}]"
            )
        else:
            graph.append("[i0]null[out0]")
        time += duration
    graph.append(f"[out{len(frames) - 1}]format=yuv420p[v]")
    cmd += [
        "-filter_complex",
        ";".join(graph),
        "-map",
        "[v]",
        "-an",
        "-c:v",
        "libx264",
        "-threads",
        "4",
        "-preset",
        "veryfast",
        "-crf",
        "17",
        "-pix_fmt",
        "yuv420p",
        "-movflags",
        "+faststart",
        "-frames:v",
        str(round(time * FPS)),
        str(dest),
    ]
    subprocess.run(cmd, check=True)


def main():
    args = argparse.ArgumentParser()
    args.add_argument("--device", action="append", default=[])
    args.add_argument("--frames-only", action="store_true")
    args.add_argument("--frames", type=Path)
    opt = args.parse_args()
    items = [
        d
        for d in data()
        if d["id"] != "mac" and (not opt.device or d["id"] in opt.device)
    ]
    if not items:
        args.error("Choose a companion, Android or browser guide")
    if opt.frames_only and not opt.frames:
        args.error("--frames-only requires --frames DIRECTORY")
    with tempfile.TemporaryDirectory() as tmp, sync_playwright() as api:
        stage = opt.frames or Path(tmp)
        stage.mkdir(parents=True, exist_ok=True)
        browser = api.chromium.launch(
            executable_path=os.getenv("PLAYWRIGHT_CHROMIUM_EXECUTABLE")
        )
        page = browser.new_page(viewport={"width": 1600, "height": 900})
        page.goto((HERE / "scene.html").as_uri())
        work = [(item, render_frames(page, item, stage)) for item in items]
        browser.close()
        for item, frames in work:
            track, seconds = captions(item["steps"])
            if not opt.frames_only:
                name = DOCS / film(item)
                encode(frames, seconds, name.with_suffix(".mp4"))
                name.with_suffix(".vtt").write_text(track, encoding="utf-8")
            print(item["id"], len(frames), "slides", sum(seconds), "s", flush=True)


if __name__ == "__main__":
    main()
