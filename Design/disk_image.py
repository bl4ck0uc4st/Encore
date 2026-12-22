#!/usr/bin/env python3
"""Draws the window of the disk image: two pools of light on the curtain and an arrow between them.

    python3 Design/disk_image.py             writes disk-image.png and disk-image@2x.png next to itself
    python3 Design/disk_image.py --preview   also writes build/disk-image-preview.png with the app icon in place

scripts/dmg_layout.py puts the real icons at ENCORE and APPLICATIONS, so change them in both places.
"""
import sys

from PIL import Image

from stage import HERE, Stage

WINDOW = (660, 420)
# The picture is larger than the window, so a taller title bar or a small resize never shows an edge.
CANVAS = (760, 520)
ENCORE = (172, 226)
APPLICATIONS = (488, 226)


def draw(scale):
    stage = Stage(*CANVAS, scale=scale, folds=9.6)
    stage.dim(top=.52, middle=.16, bottom=.42)
    for x, y in (ENCORE, APPLICATIONS):
        lean = -60 if x < WINDOW[0] / 2 else 60
        stage.beam(x + lean, -90, x, y + 12, spread=112, strength=.085)
        stage.pool(x, y + 12, 112)
    stage.arrow(300, 364, ENCORE[1] + 4)
    stage.write("Drag Encore to Applications", 40, centre=WINDOW[0] / 2, baseline=70)
    return stage


def main():
    for scale, suffix in ((1, ""), (2, "@2x")):
        stage = draw(scale)
        stage.picture().save(HERE / f"disk-image{suffix}.png", dpi=(72 * scale, 72 * scale), optimize=True)
    if "--preview" in sys.argv:
        stage = draw(2)
        icon = Image.open(HERE.parent / "Resources" / "AppIcon-1024.png")
        stage.place(icon, *ENCORE, 128)
        picture = stage.picture().crop((0, 0, WINDOW[0] * 2, WINDOW[1] * 2))
        folder = HERE.parent / "build"
        folder.mkdir(exist_ok=True)
        picture.save(folder / "disk-image-preview.png")


if __name__ == "__main__":
    main()
