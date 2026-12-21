"""Generate the public Markdown and HTML from the same tested device lessons."""

import argparse
import difflib
import re
from html import escape
from itertools import groupby

from catalog import BOOK, DOCS, LINKS, REPO, SITE, VERSION, data, film, markup, photo

PAGE = SITE + "guides.html"
MARKDOWN = REPO + "/blob/main/docs/Device-guides.md"
BANNER = "assets/guides/desk-to-wrist.jpg"
ART = (
    "Aether on Mac and Android alongside the task screens for Apple Watch and Wear OS."
)
INTRO = (
    "Write a class note on Mac, sketch on a phone or tablet, or save a task on your watch. "
    "Each guide pairs a real screen with a short exercise and a captioned video."
)
ACCESS = (
    "GitHub has the Mac ZIPs and the Android and Wear OS APKs. "
    "The iPhone, iPad and Apple Watch companions are Xcode projects. "
    "You can also use the browser demo without installing anything."
)
CREDIT = (
    "The Mac images come from the desktop app and its walkthrough. "
    "Apple mobile screens come from Xcode Simulator. Android uses phone, tablet, book-style foldable and Wear OS emulators. "
    "The Galaxy guides describe layouts for compatible hardware. Physical Samsung devices were not used for these captures."
)
PERSONAL = (
    "Each device keeps its own notes. Use the export and import tools for copies. "
    "Watch delivery is specific to each platform. There is no shared live notebook across all devices."
)

ICONS = {
    "desktop": '<rect x="2.5" y="4" width="19" height="13" rx="2"/><path d="M12 17v4m-4 0h8"/>',
    "phone": '<rect x="6" y="2" width="12" height="20" rx="3"/><path d="M11 18.7h2"/>',
    "tablet": '<rect x="4" y="2" width="16" height="20" rx="2.5"/><path d="M10.6 18.9h2.8"/>',
    "landscape": '<rect x="2" y="4" width="20" height="16" rx="2.5"/><path d="M18.8 11v2"/>',
    "wrist": '<rect x="5" y="5" width="14" height="14" rx="4"/><path d="M8 5l1-3h6l1 3M8 19l1 3h6l1-3m5-10v2"/>',
    "fold": '<rect x="2" y="3" width="20" height="18" rx="2.5"/><path d="M12 3v18M18.5 6h.1"/>',
    "round": '<circle cx="12" cy="12" r="7.5"/><path d="M7.5 6l1-4h7l1 4M7.5 18l1 4h7l1-4M12 8v4l2 1"/>',
    "web": '<circle cx="12" cy="12" r="9.5"/><ellipse cx="12" cy="12" rx="4" ry="9.5"/><path d="M2.5 12h19"/>',
    "play": '<path d="M7 4v16l13-8-13-8Z" fill="currentColor"/>',
    "close": '<path d="m6 6 12 12M6 18 18 6"/>',
    "link": '<path d="M5 19 19 5M6 5h13v13"/>',
    "zoom": '<circle cx="10" cy="10" r="6.7"/><path d="m15 15 6 6M10 7v6m-3-3h6"/>',
    "down": '<path d="M12 2v13m-5-5 5 5 5-5M4 16v4h16v-4"/>',
    "next": '<path d="M3 12h18m-7-7 7 7-7 7"/>',
}


def glyph(key):
    return (
        '<svg width="21" height="21" viewBox="0 0 24 24" aria-hidden="true" '
        'fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" '
        'stroke-linejoin="round">' + ICONS[key] + "</svg>"
    )


def seconds(item):
    stamps = re.findall(
        r"--> (\d+):(\d+):(\d+)\.(\d+)", (DOCS / (film(item) + ".vtt")).read_text()
    )
    h, m, s, ms = map(int, stamps[-1])
    return h * 3600 + m * 60 + s + int(ms >= 500)


def markdown(lessons):
    out = [
        "# Aether Omni from desk to wrist",
        f"[![{ART}]({BANNER})]({PAGE})",
        INTRO,
        ACCESS,
        (
            f"**[Open the interactive tutorials]({PAGE})** · "
            f"[Print all nine guides](assets/guides/{BOOK}) · [Try a note]({SITE}#notebook)"
        ),
        "## Pick a device",
        "| Device | What you’ll do | How to get it |\n| --- | --- | --- |\n"
        + "\n".join(
            f"| [{x['name']}](#{x['id']}) | {x['title']} | {x['kind']} · {x['req']} |"
            for x in lessons
        ),
        PERSONAL,
        "## Screens and instructions",
        CREDIT
        + " The browser lesson uses screenshots from Chrome. These guides cover the "
        + VERSION
        + " previews.",
    ]
    for d in lessons:
        key = d["id"]
        out += [
            f'<a name="{key}"></a>\n\n### {d["name"]} · {d["title"]}',
            f"**{d['req']} · {d['kind']}**<br>\n{d['intro']}",
            " · ".join(f"[{label}]({LINKS[url]})" for label, url in d["links"]),
            d["setup"],
            (
                f'<a href="{PAGE}#{key}"><img src="{photo(d["hero"])}" width="{preview_width(d)}" '
                f'alt="{escape(d["heroAlt"])}"></a>\n\n*{d["from"]}* · '
                f"[Open the steps and video]({PAGE}#{key}) · [MP4]({SITE}{film(d)}.mp4) · "
                f"[English captions]({film(d)}.vtt)"
            ),
            "\n".join(
                f"{i}. **[{s['title']}]({photo(s['photo'])})**<br>\n   {s['body']}"
                for i, s in enumerate(d["steps"], 1)
            ),
            d["tip"],
            "[Back to the device list](#pick-a-device)",
        ]
    return "\n\n".join(out) + "\n"


def preview_width(d):
    return {
        "desktop": 780,
        "tablet": 380,
        "landscape": 780,
        "phone": 250,
        "fold": 385,
        "round": 255,
        "wrist": 236,
        "web": 720,
    }[d["icon"]]


def device_nav(items):
    result = []
    for name, group in groupby(items, key=lambda i: i["group"]):
        links = [
            f'<a href="#{d["id"]}">{glyph(d["icon"])}<span>{d["name"]}</span></a>'
            for d in group
        ]
        result.append(f"<div><h2>{name}</h2>{''.join(links)}</div>")
    return "\n".join(result)


def lesson(d, following, index):
    key = d["id"]
    src = film(d)
    t = seconds(d)
    action, url = d["links"][0]
    also = "".join(
        f'<a href="{LINKS[ref]}">{escape(name)} {glyph("link")}</a>'
        for name, ref in d["links"][1:]
    )
    steps = []
    for n, s in enumerate(d["steps"], 1):
        steps.append(f'''          <li><a class="step" href="{photo(s["photo"])}" data-alt="{escape(s["alt"])}">
            <span class="number" aria-hidden="true">{n}</span>
            <span><span class="step-title">{escape(s["title"])}</span>
              <span class="instruction">{markup(s["body"])}</span></span>
          </a></li>''')
    first, last = escape(d["title"]).rsplit(" ", 1)
    return f'''    <article id="{key}" class="lesson" aria-labelledby="{key}-title">
      <div class="print-header">Aether Omni / Device guides <span>{index:02} &nbsp; / &nbsp; 09</span></div>
      <div class="lesson-heading">
        <div>
          <p class="kicker">{d["name"]} · {d["req"]} · {d["kind"]}</p>
          <h2 id="{key}-title" tabindex="-1">{first} <em>{last}</em></h2>
          <p class="intro">{escape(d["intro"])}</p>
        </div>
        <div class="actions">
          <a class="primary watch" href="{src}.mp4" data-caption="{src}.vtt" data-device="{d["name"]}">
            {glyph("play")} Watch <span>{t // 60}:{t % 60:02}</span>
          </a>
          <a class="platform" href="{LINKS[url]}">{escape(action)} {glyph("link")}</a>
        </div>
      </div>
      <details class="setup" open><summary>Before you start</summary><p>{markup(d["setup"])}</p>
        <div class="support">{also}</div>
      </details>
      <div class="lesson-body">
        <div class="viewer">
          <figure>
            <a class="focus-photo" href="{photo(d["hero"])}" aria-label="Enlarge {d["name"]} screenshot">
              <img src="{photo(d["hero"])}" alt="{escape(d["heroAlt"])}" loading="lazy" decoding="async">
              <span>{glyph("zoom")}</span>
            </a>
            <figcaption>{escape(d["from"])}</figcaption>
          </figure>
          <div class="media-row">
            <a class="save" href="{src}.mp4" download>{glyph("down")} Save MP4</a>
            <a class="save" href="{src}.vtt" download>{glyph("down")} Captions</a>
          </div>
          <p class="print-url"><a href="{PAGE}#{key}">Open the video and screenshots ↗</a></p>
        </div>
        <div class="directions">
          <h3>Follow along <span>{len(steps)} steps</span></h3>
          <p class="hint">Select a step to see its screenshot.</p>
          <ol>
{chr(10).join(steps)}
          </ol>
          <div class="tip"><h3>Good to know</h3><p>{markup(d["tip"])}</p></div>
        </div>
      </div>
      <div class="after">
        <a href="#devices" class="back">All devices</a>
        <a href="#{following["id"]}" class="next">Next guide · {following["name"]} {glyph("next")}</a>
      </div>
    </article>'''


def html(items):
    options = "\n".join(
        f'<option value="{d["id"]}">{d["name"]}</option>' for d in items
    )
    sections = "\n".join(
        lesson(d, items[i % len(items)], i) for i, d in enumerate(items, 1)
    )
    return f'''<!doctype html>
<!-- Generated by tools/device-guides/build.py from lessons.json. -->
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <meta name="color-scheme" content="dark">
  <meta name="theme-color" content="#14151f">
  <title>Device guides · Aether Omni</title>
  <meta name="description" content="Try Aether Omni on Mac, iPhone, iPad, Apple Watch, Android phones and tablets, Galaxy Z Fold, Wear OS and the web. Follow illustrated steps or watch a captioned tutorial.">
  <link rel="canonical" href="{PAGE}">
  <meta property="og:title" content="Aether Omni · From desk to wrist">
  <meta property="og:description" content="{INTRO}">
  <meta property="og:image" content="{SITE}{BANNER}">
  <meta property="og:image:alt" content="{ART}">
  <meta property="og:url" content="{PAGE}">
  <meta name="twitter:card" content="summary_large_image">
  <link rel="icon" href="assets/icon.png">
  <link rel="stylesheet" href="guides.css">
  <script defer src="guides.js"></script>
</head>
<body>
  <a class="skip" href="#devices">Choose a device</a>
  <header class="top">
    <div>
      <a class="brand" href="{SITE}"><img src="assets/icon.png" alt="" width="38" height="38">Aether Omni</a>
      <h1>Device guides</h1>
      <nav aria-label="Resources">
        <a href="{MARKDOWN}">GitHub {glyph("link")}</a>
        <a href="assets/guides/{BOOK}" class="print-link" download>{glyph("down")} <span>Save </span>PDF</a>
      </nav>
    </div>
  </header>
  <main>
    <div class="rail" id="devices" tabindex="-1">
      <label class="chooser" hidden>Device
        <select>{options}</select>
      </label>
      <nav aria-label="Device tutorials">
{device_nav(items)}
      </nav>
      <a class="app-link" href="{SITE}#notebook">Try the notebook {glyph("link")}</a>
    </div>
    <div class="content">
{sections}
    </div>
  </main>
  <footer>
    <p><strong>About these guides · {VERSION}</strong> {CREDIT} The browser demo uses Chrome.</p>
    <p>{PERSONAL}</p>
    <a href="{REPO}/issues">Report a problem {glyph("link")}</a>
  </footer>
  <dialog aria-labelledby="viewer-name">
    <div class="dialog-head">
      <h2 id="viewer-name"></h2>
      <a class="original" href="#" target="_blank" rel="noopener">Full size {glyph("link")}</a>
      <button class="dismiss" aria-label="Close viewer">{glyph("close")}</button>
    </div>
    <div class="stage"></div>
  </dialog>
</body>
</html>
'''


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    items = data()
    failed = False
    for path, content in [
        (DOCS / "Device-guides.md", markdown(items)),
        (DOCS / "guides.html", html(items)),
    ]:
        if args.check:
            current = path.read_text(encoding="utf-8") if path.is_file() else ""
            if content != current:
                failed = True
                print("Stale", path.name)
                print(
                    "".join(
                        difflib.unified_diff(
                            current.splitlines(True), content.splitlines(True)
                        )
                    )[:1000]
                )
        else:
            path.write_text(content, encoding="utf-8")
    if failed:
        raise SystemExit(
            "Regenerate the guides with python3 tools/device-guides/build.py"
        )
    print(len(items), "guides,", sum(len(d["steps"]) for d in items), "steps")


if __name__ == "__main__":
    main()
