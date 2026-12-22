#!/usr/bin/env python3
"""Draws the pictures at the top of the README and for link previews from real screenshots.

    python3 Design/readme_art.py <folder with screenshots>

The screenshots come from scripts/snapshots.sh. Results go to docs/images.
"""
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter

from stage import HERE, Stage, box, triangle

ICON = HERE.parent / "Resources" / "AppIcon-1024.png"
OUT = HERE.parent / "docs" / "images"


def window(stage, picture, left, top, width, shadow=.62):
    """Sets a screenshot on the stage with the soft shadow of a real window."""
    s = stage.scale
    w = round(width * s)
    shot = picture.convert("RGBA")
    h = round(shot.height * w / shot.width)
    shot = shot.resize((w, h), Image.LANCZOS)
    x, y = round(left * s), round(top * s)
    pad = round(70 * s)
    mask = Image.new("L", (w + 2 * pad, h + 2 * pad))
    mask.paste(shot.getchannel("A"), (pad, pad))
    soft = np.asarray(mask.filter(ImageFilter.GaussianBlur(26 * s)), np.float32) / 255 * shadow
    tight = np.asarray(mask.filter(ImageFilter.GaussianBlur(5 * s)), np.float32) / 255 * .35
    over(stage, np.zeros(mask.size[::-1] + (3,), np.float32) + (10, 2, 6), np.maximum(soft, tight), x - pad, y - pad + round(22 * s))
    pixels = np.asarray(shot, np.float32)
    over(stage, pixels[..., :3], pixels[..., 3] / 255, x, y)
    return h / s


def over(stage, colour, alpha, x, y):
    height, width = stage.art.shape[:2]
    x0, y0, x1, y1 = max(0, x), max(0, y), min(width, x + alpha.shape[1]), min(height, y + alpha.shape[0])
    if x1 <= x0 or y1 <= y0:
        return
    part = alpha[y0 - y:y1 - y, x0 - x:x1 - x, None]
    area = stage.art[y0:y1, x0:x1]
    area += (colour[y0 - y:y1 - y, x0 - x:x1 - x] - area) * part


def hero(shots):
    """The name in lights, with the app on stage."""
    stage = Stage(1000, 700, scale=2, folds=13.5)
    stage.dim(top=.42, middle=.14, bottom=.5)
    stage.beam(500, -160, 500, 250, spread=330, strength=.10)
    stage.pool(500, 262, 330, edge=5, glow=34, core=.62)
    icon = Image.open(ICON)
    stage.place(icon, 500, 78, 96)
    stage.write("Encore", 92, centre=500, baseline=196, fill=(58, 6, 20), shadow=0, tracking=-1)
    window(stage, Image.open(shots / "video.png"), 130, 224, 740)
    return stage.picture()


def social(shots):
    """1280 by 640, the size GitHub shows when someone shares the link."""
    stage = Stage(1280, 640, scale=1, folds=15)
    stage.dim(top=.45, middle=.18, bottom=.42)
    stage.beam(300, -120, 330, 330, spread=250, strength=.09)
    stage.pool(330, 330, 232, edge=4, glow=30, core=.62)
    stage.place(Image.open(ICON), 330, 236, 168)
    stage.write("Encore", 104, centre=330, baseline=414, fill=(58, 6, 20), shadow=0)
    stage.write("Save videos, songs", 21, centre=330, baseline=452, font=HERE / "fonts" / "Archivo-Medium.ttf", fill=(58, 6, 20), shadow=0)
    stage.write("and whole playlists", 21, centre=330, baseline=479, font=HERE / "fonts" / "Archivo-Medium.ttf", fill=(58, 6, 20), shadow=0)
    window(stage, Image.open(shots / "video.png"), 640, 92, 760)
    return stage.picture()


def button():
    """The download button: a strip of the curtain with the light on it."""
    width, height, scale = 264, 62, 3
    stage = Stage(width, height, scale=scale, folds=5.4)
    stage.pool(width / 2, height * .42, width * .62, edge=30, glow=20, core=.40)
    stage.write("Download for Mac", 25, centre=width / 2 + 13, baseline=40, font=HERE / "fonts" / "ArchivoCondensed-Black.ttf", fill=(51, 4, 15), shadow=0, tracking=.2)
    # A down arrow in the same ink, left of the words.
    x, y = 40, 31
    stem = box(stage.x, stage.y, x, y - 4, 2.1, 7.4, 1.2)
    head = triangle(stage.x, stage.y, (x - 6.6, y + 1.6), (x + 6.6, y + 1.6), (x, y + 8.4)) - 1.6
    stage.mix((51, 4, 15), np.clip(.5 - np.minimum(stem, head) * scale, 0, 1))
    away = box(stage.x, stage.y, width / 2, height / 2, width / 2 - .5, height / 2 - .5, height / 2)
    # A thin dark rim keeps the edge crisp on light and dark pages.
    stage.mix((122, 26, 30), np.clip(.5 - np.abs(away + .7) * scale + .9 * scale, 0, 1) * .55)
    picture = stage.picture(grain=.5).convert("RGBA")
    picture.putalpha(Image.fromarray(np.clip((.5 - away * scale) * 255, 0, 255).astype(np.uint8)))
    return picture


def main():
    shots = Path(sys.argv[1])
    OUT.mkdir(parents=True, exist_ok=True)
    button().save(OUT / "download.png")
    hero(shots).save(OUT / "hero.jpg", quality=90, subsampling=0, optimize=True)
    social(shots).save(OUT / "social-preview.png")


if __name__ == "__main__":
    main()
