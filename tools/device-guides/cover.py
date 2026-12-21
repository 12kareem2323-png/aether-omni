"""Render the announcement cover from the same screenshots as the guides."""

import os

from catalog import HERE, MEDIA
from playwright.sync_api import sync_playwright


def cover():
    with sync_playwright() as api:
        browser = api.chromium.launch(
            executable_path=os.getenv("PLAYWRIGHT_CHROMIUM_EXECUTABLE")
        )
        page = browser.new_page(viewport={"width": 1760, "height": 810})
        page.goto((HERE / "cover.html").as_uri())
        page.evaluate("""async () => {
          await Promise.all([...document.images].map(img => img.decode()));
          await document.fonts.ready;
        }""")
        page.screenshot(path=MEDIA / "desk-to-wrist.jpg", quality=93)
        browser.close()


if __name__ == "__main__":
    cover()
