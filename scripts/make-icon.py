#!/usr/bin/env python3
"""Draws the SystemInfo app icon: the menu bar, the history and the live values in one view.

The history line runs from the left into the live meters on the right, under a menu bar
with SystemInfo's item in it. 32 px and 16 px use simplified drawings with fewer, thicker shapes.

Writes scripts/assets/icon.svg, icon-small.svg and icon-tiny.svg, the PNGs in the asset catalog,
and scripts/assets/icon-1024.png and SystemInfo.icns, which build-release.sh uses for the DMG.
Needs: pip install playwright pillow && playwright install chromium
"""
import io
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


def icon(detail="full"):
    if detail == "full":
        bar_height, line_width = 150, 40
        history = [(90, 690), (185, 600), (280, 660), (380, 500), (478, 590), (570, 430)]
        meters, meter_width = [(630, 400, "#FFD75E"), (716, 250, "#5CF0D0"), (802, 330, "#FF86A8")], 62
        item = '''<rect x="560" y="138" width="270" height="74" rx="37" fill="#3A1FB8"/>
    <circle cx="612" cy="175" r="15" fill="#FFF"/><rect x="646" y="162" width="136" height="26" rx="13" fill="#FFF"/>'''
    elif detail == "small":
        bar_height, line_width = 156, 64
        history = [(80, 700), (240, 560), (360, 650), (530, 440)]
        meters, meter_width = [(612, 400, "#FFD75E"), (740, 260, "#5CF0D0")], 96
        item = '<rect x="580" y="146" width="250" height="68" rx="34" fill="#3A1FB8"/>'
    else:
        bar_height, line_width = 192, 100
        history = [(80, 740), (290, 580), (500, 480)]
        meters, meter_width = [(612, 400, "#FFD75E"), (740, 250, "#5CF0D0")], 128
        item = ""

    bars = ""
    for x, height, color in meters:
        size = f'x="{x}" width="{meter_width}" rx="{0 if detail == "tiny" else meter_width / 2}"'
        if detail != "tiny":
            bars += f'<rect {size} y="330" height="500" fill="#FFF" fill-opacity=".2"/>'
        bars += f'<rect {size} y="{830 - height}" height="{height}" fill="{color}"/>'
    line = curve(history)
    return f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" fill="none">
  <defs>
    <linearGradient id="panel" x1="0" y1="100" x2="0" y2="924" gradientUnits="userSpaceOnUse">
      <stop stop-color="#6A5BFF"/><stop offset="1" stop-color="#3A1FB8"/>
    </linearGradient>
    <linearGradient id="area" x1="0" y1="430" x2="0" y2="900" gradientUnits="userSpaceOnUse">
      <stop stop-color="#FFD75E" stop-opacity=".53"/><stop offset="1" stop-color="#FFD75E" stop-opacity="0"/>
    </linearGradient>
    <clipPath id="tile"><path d="{tile()}"/></clipPath>
    <filter id="shadow" x="0" y="0" width="1024" height="1024" filterUnits="userSpaceOnUse">
      <feDropShadow dx="0" dy="10" stdDeviation="10" flood-color="#000" flood-opacity=".3"/>
    </filter>
  </defs>
  <path d="{tile()}" fill="url(#panel)" filter="url(#shadow)"/>
  <g clip-path="url(#tile)">
    <rect x="100" y="100" width="824" height="{bar_height}" fill="#F4F2FF"/>
    {item}
    <path d="{line}V960H80Z" fill="url(#area)"/>
    <path d="{line}" stroke="#FFD75E" stroke-width="{line_width}" stroke-linecap="round"/>
    {bars}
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
