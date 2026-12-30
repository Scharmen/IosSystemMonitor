#!/usr/bin/env python3
"""Draws the SystemInfo app icon: a landscape of past and present values.

The hills are the history charts, and the sun above them is a gauge with the live value.
32 px uses fewer hills and a thicker gauge; at 16 px the gauge is a plain sun.

Writes scripts/assets/icon.svg, icon-small.svg and icon-tiny.svg, the PNGs in the asset catalog,
and scripts/assets/icon-1024.png and SystemInfo.icns, which build-release.sh uses for the DMG.
Needs: pip install playwright pillow && playwright install chromium
"""
import io
import math
from pathlib import Path

from PIL import Image
from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parent.parent
ASSETS = ROOT / "scripts/assets"
ICONSET = ROOT / "SystemInfo/Assets.xcassets/AppIcon.appiconset"


def tile(origin=100, side=824, r=185.4):
    """Apple's rounded rectangle with continuous corners, on the 1024 px icon grid."""
    # Corner points as (distance from the vertical edge, distance from the horizontal edge) / r.
    corner = [(1.52866, 0), (1.08849, 0), (.86841, 0), (.63149, .07491),
              (.37282, .16906), (.16906, .37282), (.07491, .63149),
              (0, .86841), (0, 1.08849), (0, 1.52866)]
    far = origin + side
    corners = [
        [(far - a * r, origin + b * r) for a, b in corner],
        [(far - a * r, far - b * r) for a, b in reversed(corner)],
        [(origin + a * r, far - b * r) for a, b in corner],
        [(origin + a * r, origin + b * r) for a, b in reversed(corner)],
    ]
    path = ""
    for i, points in enumerate(corners):
        p = [f"{x:.1f} {y:.1f}" for x, y in points]
        path += f"{'L' if i else 'M'}{p[0]}C{' '.join(p[1:4])}C{' '.join(p[4:7])}C{' '.join(p[7:])}"
    return path + "Z"


def curve(points):
    """A smooth line through the points, flat at each of them."""
    path = f"M{points[0][0]} {points[0][1]}"
    for (x1, y1), (x2, y2) in zip(points, points[1:]):
        middle = (x1 + x2) / 2
        path += f"C{middle} {y1} {middle} {y2} {x2} {y2}"
    return path


def arc(cx, cy, r, fraction):
    """A gauge arc that starts at the lower left and covers `fraction` of 270 degrees."""
    def point(degrees):
        a = math.radians(degrees)
        return f"{cx + r * math.cos(a):.1f} {cy + r * math.sin(a):.1f}"
    sweep = 270 * fraction
    return f"M{point(135)}A{r} {r} 0 {int(sweep > 180)} 1 {point(135 + sweep)}"


BACK, MIDDLE, FRONT = "#E58A7B", "#8E4A78", "#3A2456"


def icon(detail="full"):
    if detail == "full":
        cy, radius, width, sun = 440, 190, 58, 104
        hills = [
            (BACK, [(60, 640), (190, 570), (330, 690), (480, 610), (640, 720), (800, 560), (964, 640)]),
            (MIDDLE, [(60, 760), (220, 700), (370, 790), (540, 690), (700, 800), (850, 710), (964, 750)]),
            (FRONT, [(60, 850), (240, 880), (420, 800), (600, 880), (780, 810), (964, 870)]),
        ]
    elif detail == "small":
        cy, radius, width, sun = 430, 210, 76, 104
        hills = [
            (BACK, [(60, 660), (230, 590), (500, 710), (780, 580), (964, 660)]),
            (FRONT, [(60, 830), (320, 740), (620, 850), (964, 750)]),
        ]
    else:
        cy, radius, width, sun = 420, 0, 0, 200
        hills = [
            (BACK, [(60, 600), (260, 560), (520, 700), (800, 560), (964, 600)]),
            (FRONT, [(60, 800), (320, 720), (620, 830), (964, 740)]),
        ]

    gauge = "" if detail == "tiny" else f'''<g stroke-width="{width}" stroke-linecap="round">
      <path d="{arc(512, cy, radius, 1)}" stroke="#F4B48F"/>
      <path d="{arc(512, cy, radius, .7)}" stroke="#F0502E"/>
    </g>'''
    ridges = "".join(f'<path d="{curve(points)}V960H60Z" fill="{color}"/>' for color, points in hills)
    return f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" fill="none">
  <defs>
    <linearGradient id="sky" x1="0" y1="100" x2="0" y2="924" gradientUnits="userSpaceOnUse">
      <stop stop-color="#FFF1DC"/><stop offset="1" stop-color="#FFC9A3"/>
    </linearGradient>
    <clipPath id="tile"><path d="{tile()}"/></clipPath>
    <filter id="shadow" x="0" y="0" width="1024" height="1024" filterUnits="userSpaceOnUse">
      <feDropShadow dx="0" dy="10" stdDeviation="10" flood-color="#000" flood-opacity=".3"/>
    </filter>
  </defs>
  <path d="{tile()}" fill="url(#sky)" filter="url(#shadow)"/>
  <g clip-path="url(#tile)">
    {gauge}
    <circle cx="512" cy="{cy}" r="{sun}" fill="#F0502E"/>
    {ridges}
  </g>
</svg>
'''


def main():
    drawings = {"icon": icon(), "icon-small": icon("small"), "icon-tiny": icon("tiny")}
    images = {}
    with sync_playwright() as p:
        browser = p.chromium.launch()
        for size in (16, 32, 64, 128, 256, 512, 1024):
            svg = drawings["icon-tiny" if size == 16 else "icon-small" if size == 32 else "icon"]
            page = browser.new_page(viewport={"width": 1024, "height": 1024})
            page.set_content(f"<style>body{{margin:0}}svg{{display:block}}</style>{svg}")
            png = page.screenshot(omit_background=True)
            page.close()
            image = Image.open(io.BytesIO(png)).convert("RGBA")
            images[size] = image if size == 1024 else image.resize((size, size), Image.LANCZOS)
        browser.close()

    for name, svg in drawings.items():
        (ASSETS / f"{name}.svg").write_text(svg)
    for size, image in images.items():
        image.save(ICONSET / f"icon_{size}.png", optimize=True)
    images[1024].save(ASSETS / "icon-1024.png", optimize=True)
    images[1024].save(ASSETS / "SystemInfo.icns",
                      append_images=[images[s] for s in (32, 64, 128, 256, 512)])


if __name__ == "__main__":
    main()
