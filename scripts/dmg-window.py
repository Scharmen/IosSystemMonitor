#!/usr/bin/env python3
"""Sets up the Finder window of the mounted, writable DMG: size, background and icon positions.

Writes the .DS_Store file directly instead of scripting Finder, so the build needs no permission
to control other apps and doesn't open a window. build-release.sh runs this.

Usage: dmg-window.py <mount point> <volume name>
Needs: ds_store and mac_alias (build-release.sh installs them in build/venv).
"""
import sys
from pathlib import Path

from ds_store import DSStore
from mac_alias import Alias

# The picture in make-dmg-background.py is drawn for this window.
WIDTH, HEIGHT, TITLE_BAR = 660, 420, 32
ICON_SIZE = 128
# Centers of the icons. The hidden files only show up for people who have Finder display them.
POSITIONS = {
    "System & Power Monitor.app": (170, 200),
    "Applications": (490, 200),
    ".background.tiff": (170, 620),
    ".VolumeIcon.icns": (490, 620),
}


def main():
    mount, volume = Path(sys.argv[1]), sys.argv[2]

    background = Alias.for_file(str(mount / ".background.tiff"))
    # If another DMG with this name is open during the build, this one is mounted as "<name> 1".
    background.volume.posix_path = f"/Volumes/{volume}"

    with DSStore.open(str(mount / ".DS_Store"), "w+") as store:
        store["."]["vSrn"] = ("long", 1)
        store["."]["bwsp"] = {
            "WindowBounds": f"{{{{240, 240}}, {{{WIDTH}, {HEIGHT + TITLE_BAR}}}}}",
            "ContainerShowSidebar": False,
            "PreviewPaneVisibility": False,
            "ShowPathbar": False,
            "ShowSidebar": False,
            "ShowStatusBar": False,
            "ShowTabView": False,
            "ShowToolbar": False,
            "SidebarWidth": 180,
        }
        store["."]["icvp"] = {
            "viewOptionsVersion": 1,
            "backgroundType": 2,
            "backgroundImageAlias": background.to_bytes(),
            "backgroundColorRed": 1.0,
            "backgroundColorGreen": 1.0,
            "backgroundColorBlue": 1.0,
            "arrangeBy": "none",
            "gridOffsetX": 0.0,
            "gridOffsetY": 0.0,
            "gridSpacing": 100.0,
            "iconSize": float(ICON_SIZE),
            "labelOnBottom": True,
            "scrollPositionX": 0.0,
            "scrollPositionY": 0.0,
            "showIconPreview": True,
            "showItemInfo": False,
            "textSize": 13.0,
        }
        store["."]["icvl"] = ("type", "icnv")
        for name, position in POSITIONS.items():
            store[name]["Iloc"] = position


if __name__ == "__main__":
    main()
