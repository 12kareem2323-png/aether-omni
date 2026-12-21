"""Print the no-script view in A4, one device per page, retaining public links."""

import argparse
import os
from pathlib import Path

import segno
from catalog import BOOK, DOCS, MEDIA, SITE, data
from playwright.sync_api import sync_playwright


def export(file):
    file.parent.mkdir(parents=True, exist_ok=True)
    with sync_playwright() as api:
        browser = api.chromium.launch(
            executable_path=os.getenv("PLAYWRIGHT_CHROMIUM_EXECUTABLE")
        )
        p = browser.new_page(java_script_enabled=False)
        p.emulate_media(media="print")
        p.goto((DOCS / "guides.html").as_uri())
        # Keep offline PDFs portable. No printed link points to a local checkout.
        codes = {
            d["id"]: segno.make_qr(
                SITE + "guides.html#" + d["id"], error="m"
            ).png_data_uri(scale=9)
            for d in data()
        }
        p.evaluate(
            """async ([site,codes]) => {
          for (const [key, url] of Object.entries(codes)) {
            const link = document.querySelector('#'+key+' .print-url a');
            const code = new Image();
            code.alt = 'Scan for the online tutorial';
            code.src = url;
            code.className = 'code';
            link.replaceChildren(code,'Video and screenshots');
          }
          for (const link of document.links) {
            link.href = new URL(link.getAttribute('href'),site + 'guides.html').href;
          }
          await Promise.all([...document.images].map(i => {i.loading='eager';return i.decode()}));
          await document.fonts.ready;
        }""",
            [SITE, codes],
        )
        assert p.locator(".lesson").count() == 9
        p.pdf(
            path=file,
            format="A4",
            print_background=True,
            prefer_css_page_size=True,
            tagged=True,
            outline=True,
        )
        browser.close()


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", type=Path, default=MEDIA / BOOK)
    export(parser.parse_args().output)
