#!/usr/bin/env python3
"""Draws the SystemInfo app icon: a night owl that watches over the Mac.

The eyes are two gauges, the beak is a power bolt, the chest feathers are a history bar chart.
32 px uses a simplified drawing without the chest and with thicker gauges; at 16 px the
eyes are plain colored discs.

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


def arc(cx, cy, r, fraction):
    """A gauge arc that starts at the lower left and covers `fraction` of 270 degrees."""
    def point(degrees):
        a = math.radians(degrees)
        return f"{cx + r * math.cos(a):.1f} {cy + r * math.sin(a):.1f}"
    sweep = 270 * fraction
    return f"M{point(135)}A{r} {r} 0 {int(sweep > 180)} 1 {point(135 + sweep)}"


def eye(cx, color, fraction, small, tiny):
    if tiny:
        return f'''
    <circle cx="{cx}" cy="510" r="150" fill="{color}"/>
    <circle cx="{cx}" cy="510" r="66" fill="#141A38"/>'''
    cy, r, width = (520, 138, 56) if small else (510, 138, 38)
    iris, pupil = (92, 54) if small else (98, 56)
    svg = f'''
    <path d="{arc(cx, cy, r, 1)}" stroke="#46507F" stroke-width="{width}"/>
    <path d="{arc(cx, cy, r, fraction)}" stroke="{color}" stroke-width="{width}"/>
    <circle cx="{cx}" cy="{cy}" r="{iris}" fill="#FFF6E3"/>
    <circle cx="{cx}" cy="{cy}" r="{pupil}" fill="#141A38"/>'''
    if not small:
        svg += f'<circle cx="{cx + 20}" cy="{cy - 22}" r="17" fill="#FFF6E3"/>'
    return svg


def icon(small=False, tiny=False):
    chest = ""
    if not small:
        for i, height in enumerate([62, 92, 74, 104, 88, 58, 78]):
            chest += f'<rect x="{302 + i * 62}" y="{924 - height}" width="48" height="{height + 40}" rx="24"/>'
        chest = f'<g fill="#46507F">{chest}</g>'
    bolt = ("M540 590L446 716H506L484 820L580 688H520Z" if small
            else "M534 612L464 708H508L490 786L562 684H518Z")
    return f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" fill="none">
  <defs>
    <linearGradient id="sky" x1="0" y1="100" x2="0" y2="924" gradientUnits="userSpaceOnUse">
      <stop stop-color="#FFC24A"/><stop offset="1" stop-color="#FF7A45"/>
    </linearGradient>
    <linearGradient id="owl" x1="0" y1="200" x2="0" y2="924" gradientUnits="userSpaceOnUse">
      <stop stop-color="#2F3868"/><stop offset="1" stop-color="#1B2146"/>
    </linearGradient>
    <clipPath id="tile"><path d="{tile()}"/></clipPath>
    <filter id="shadow" x="0" y="0" width="1024" height="1024" filterUnits="userSpaceOnUse">
      <feDropShadow dx="0" dy="10" stdDeviation="10" flood-color="#000" flood-opacity=".3"/>
    </filter>
  </defs>
  <path d="{tile()}" fill="url(#sky)" filter="url(#shadow)"/>
  <g clip-path="url(#tile)">
    <path fill="url(#owl)" d="M60 960C120 860 164 740 164 520C164 410 176 300 204 212C208 196 224 192 238 202C300 250 380 304 512 304C644 304 724 250 786 202C800 192 816 196 820 212C848 300 860 410 860 520C860 740 904 860 964 960Z"/>
    {chest}
  </g>
  <g stroke-linecap="round">{eye(350, "#3FE0C5", .62, small, tiny)}{eye(674, "#FF7D5C", .84, small, tiny)}
  </g>
  <path d="{bolt}" fill="#FFD04A" stroke="#FFD04A" stroke-width="16" stroke-linejoin="round"/>
</svg>
'''


def main():
    drawings = {"icon": icon(), "icon-small": icon(small=True),
                "icon-tiny": icon(small=True, tiny=True)}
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
