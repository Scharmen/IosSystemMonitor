#!/usr/bin/env python3
"""Draws the background of the DMG window, matching the app icon.

The sky and hills come from the icon, and the arrow from the app to the Applications folder has
the shape and color of its gauge. The labels under the two icons are Finder's own dark text, so the sky behind them stays light.

Writes scripts/assets/dmg-background.png and dmg-background@2x.png. The positions of the icons
and the size of the window are in dmg-window.py. The picture is larger than the window, so that it
still fills it when someone enlarges it.
Needs: pip install playwright && playwright install chromium, and the font Inter
"""
from pathlib import Path

from playwright.sync_api import sync_playwright

ASSETS = Path(__file__).resolve().parent / "assets"
WIDTH, HEIGHT = 1600, 1000

BACK, MIDDLE, FRONT = "#E58A7B", "#8E4A78", "#3A2456"
HILLS = [
    (BACK, [(-60, 345), (70, 318), (190, 362), (320, 326), (450, 368), (590, 312), (730, 360),
            (900, 316), (1060, 364), (1230, 320), (1400, 366), (1640, 318)]),
    (MIDDLE, [(-60, 392), (110, 360), (240, 396), (390, 356), (530, 398), (670, 362), (840, 398),
              (1010, 358), (1180, 396), (1370, 360), (1640, 394)]),
    (FRONT, [(-60, 400), (60, 410), (220, 385), (370, 412), (540, 388), (710, 414), (900, 386),
             (1090, 412), (1290, 386), (1640, 412)]),
]


def curve(points):
    """A smooth line through the points, flat at each of them."""
    path = f"M{points[0][0]} {points[0][1]}"
    for (x1, y1), (x2, y2) in zip(points, points[1:]):
        middle = (x1 + x2) / 2
        path += f"C{middle} {y1} {middle} {y2} {x2} {y2}"
    return path


def background():
    ridges = "".join(f'<path d="{curve(points)}V{HEIGHT}H-60Z" fill="{color}"/>' for color, points in HILLS)
    return f'''<svg xmlns="http://www.w3.org/2000/svg" width="{WIDTH}" height="{HEIGHT}" fill="none">
  <defs>
    <linearGradient id="sky" x1="0" y1="0" x2="0" y2="400" gradientUnits="userSpaceOnUse">
      <stop stop-color="#FFF1DC"/><stop offset="1" stop-color="#FFC9A3"/>
    </linearGradient>
  </defs>
  <rect width="{WIDTH}" height="{HEIGHT}" fill="url(#sky)"/>
  <g font-family="Inter" text-anchor="middle" fill="{FRONT}">
    <text x="330" y="52" font-size="22" font-weight="700" letter-spacing="-.3">Install System &amp; Power Monitor</text>
    <text x="330" y="77" font-size="13.5" fill="{MIDDLE}">Drag the app onto the Applications folder</text>
  </g>
  <path d="M272 213A66 66 0 0 1 388 213M394 187L388 213L363 204" stroke="#F0502E"
        stroke-width="11" stroke-linecap="round" stroke-linejoin="round"/>
  {ridges}
</svg>
'''


def main():
    with sync_playwright() as p:
        browser = p.chromium.launch()
        for scale, name in ((1, "dmg-background.png"), (2, "dmg-background@2x.png")):
            page = browser.new_page(viewport={"width": WIDTH, "height": HEIGHT}, device_scale_factor=scale)
            page.set_content(f"<style>body{{margin:0}}svg{{display:block}}</style>{background()}")
            page.screenshot(path=ASSETS / name)
        browser.close()


if __name__ == "__main__":
    main()
