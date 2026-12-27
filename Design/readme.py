#!/usr/bin/env python3
"""Makes the pictures for the README and for link previews from real screenshots.

    python3 Design/readme.py <folder with screenshots>

The screenshots come from scripts/snapshots.sh. Results go to docs/images. Needs the same as make_art.py.
"""
import sys
from pathlib import Path

from PIL import Image

import shapes
from make_art import HERE, RESOURCES, Easel, embedded, font
from meadow import lights, pine

OUT = HERE.parent / "docs" / "images"
# Which screenshot becomes which picture, and how wide it is.
PLAIN = {"home": 1640, "home-dark": 1640, "video": 1640, "audio": 1640, "trim": 1960, "trim-parts": 1640, "trim-words": 1640, "spotify": 1640, "instagram": 1640, "instagram-sound": 1640, "instagram-post": 1640, "downloads": 1640, "search": 1640, "player": 1960, "film": 1640,
         "player-list": 1640, "phone": 1300, "update": 860, "setup": 900, "uninstall": 900, "move": 860}


def valley(width, height, ground, seed=20, left=1.0):
    """A sunset valley with room for a window in the middle and firs in front of its corners.
    `left` makes the firs on that side smaller, for words above them."""
    def y(part):
        return ground + (height - ground) * part

    def trees(places, dark, lit):
        return "".join(pine(x * width, y(b), h * height * (left if x < .5 else 1), seed + i, dark, lit, .2) for i, (x, b, h) in enumerate(places))

    back = f"""<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" viewBox="0 0 {width} {height}"><defs>
<linearGradient id="sky" x1="0" y1="0" x2="0" y2="1"><stop stop-color="#FFDDB6"/><stop offset=".42" stop-color="#FFB886"/><stop offset=".72" stop-color="#F68F7C"/><stop offset="1" stop-color="#D8708A"/></linearGradient>
<radialGradient id="glow"><stop stop-color="#FFC070" stop-opacity=".62"/><stop offset=".35" stop-color="#FF9A50" stop-opacity=".2"/><stop offset="1" stop-color="#FF8A40" stop-opacity="0"/></radialGradient></defs>
<rect width="100%" height="100%" fill="url(#sky)"/>
<g transform="translate({width * .82} {height * .24})"><circle r="{height * .105}" fill="#FFEDBE"/><g fill="none" stroke="#FFF3D6" stroke-width="1.5">{"".join(f'<circle r="{height * (.125 + .026 * i)}" opacity="{.6 - .09 * i}"/>' for i in range(6))}</g></g>
<path d="M0 {y(-.55)}C{width * .16} {y(-.95)} {width * .3} {y(-.8)} {width * .46} {y(-.5)}S{width * .8} {y(-.62)} {width} {y(-.98)}V{height}H0Z" fill="#C9667F"/>
<path d="M0 {y(-.12)}C{width * .2} {y(-.42)} {width * .36} {y(-.24)} {width * .56} {y(-.06)}S{width * .84} {y(-.2)} {width} {y(-.42)}V{height}H0Z" fill="#8F4A78"/>
{trees([(.09, .1, .2), (.13, .12, .15), (.885, .06, .19), (.925, .1, .15)], "#6E3466", "#84436F")}</svg>"""
    front = f"""<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" viewBox="0 0 {width} {height}"><defs>
<radialGradient id="glow"><stop stop-color="#FFC070" stop-opacity=".75"/><stop offset=".35" stop-color="#FF9A50" stop-opacity=".25"/><stop offset="1" stop-color="#FF8A40" stop-opacity="0"/></radialGradient></defs>
<path d="M0 {y(.62)}C{width * .22} {y(.44)} {width * .4} {y(.66)} {width * .6} {y(.7)}S{width * .86} {y(.5)} {width} {y(.42)}V{height}H0Z" fill="#4A2354"/>
{trees([(.015, .8, .46), (.062, .92, .36), (.112, 1.0, .25), (.985, .74, .5), (.94, .9, .37), (.89, 1.0, .24)], "#341640", "#4B2355")}
{lights((width * -.01, y(-.75)), (width * .062, y(-.42)), 12, 5, 3) + lights((width * .062, y(-.42)), (width * .125, y(.1)), 10, 4, 4) if left == 1 else ""}{lights((width * 1.01, y(-.9)), (width * .94, y(-.46)), 12, 5, 5)}{lights((width * .94, y(-.46)), (width * .876, y(.08)), 10, 4, 6)}</svg>"""
    return back, front


def style(extra=""):
    return f"<style>{font()}*{{margin:0;box-sizing:border-box}}body{{font-family:'DM Sans';-webkit-font-smoothing:antialiased}}.layer{{position:absolute;inset:0}}{extra}</style>"


def shot(folder, name):
    return embedded(folder / f"{name}.png", "image/png")


SHADOW = "filter:drop-shadow(0 26px 40px rgba(60,16,60,.42)) drop-shadow(0 3px 8px rgba(60,16,60,.28))"


def hero(easel, folder):
    w, h = 1000, 690
    back, front = valley(w, h, 600)
    page = f"""{style()}<div style="position:relative;width:{w}px;height:{h}px;overflow:hidden"><div class="layer">{back}</div>
<div style="position:absolute;top:30px;left:0;right:0;display:flex;justify-content:center;align-items:center;gap:13px;color:#2a1631;font-size:54px;letter-spacing:-.055em;line-height:1">{shapes.mark(50)}Encore</div>
<img src="{shot(folder, 'home')}" style="position:absolute;left:125px;top:104px;width:750px;{SHADOW}"><div class="layer">{front}</div></div>"""
    return easel.draw(page, w, h, 2, clear=False)


def social(easel, folder):
    w, h = 1280, 640
    back, front = valley(w, h, 556, left=.42)
    page = f"""{style()}<div style="position:relative;width:{w}px;height:{h}px;overflow:hidden"><div class="layer">{back}</div>
<img src="{shot(folder, 'player')}" style="position:absolute;left:600px;top:74px;width:830px;{SHADOW}">
<div class="layer">{front}</div>
<div style="position:absolute;left:80px;top:84px;color:#2a1631;width:500px"><div style="width:132px;height:132px;margin:0 0 22px -14px">{shapes.icon(1024).replace('width="1024" height="1024"', 'width="132" height="132"')}</div>
<p style="font-size:92px;letter-spacing:-.06em;line-height:1">Encore</p><p style="font-size:29px;letter-spacing:-.03em;line-height:1.22;margin-top:14px">YouTube videos, reels<br>and Spotify playlists,<br>saved on your Mac</p></div></div>"""
    return easel.draw(page, w, h, 1, clear=False)


def button(easel):
    w, h = 264, 64
    page = f"""{style()}<div style="width:{w}px;height:{h}px;border-radius:17px;background:#d3275a;color:#fff;display:flex;align-items:center;justify-content:center;gap:12px;font-size:20px;letter-spacing:-.025em">
<svg width="23" height="23" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><path d="M12 3v13m-6-6 6 6 6-6M5 21h14"/></svg>Download for Mac</div>"""
    return easel.draw(page, w, h, 3)


def disk(easel):
    """The window of the disk image as Finder shows it."""
    from make_art import APPLICATIONS, ENCORE, WINDOW, disk_window
    ground = easel.draw(disk_window(), 760, 520, 2, clear=False).crop((0, 0, WINDOW[0] * 2, WINDOW[1] * 2)).convert("RGBA")
    app = Image.open(RESOURCES / "AppIcon-1024.png").resize((256, 256), Image.LANCZOS)
    ground.alpha_composite(app, (ENCORE[0] * 2 - 128, ENCORE[1] * 2 - 128))
    folder = """<svg width="128" height="128" viewBox="0 0 128 128"><defs><linearGradient id="f" x1="0" y1="0" x2="0" y2="1"><stop stop-color="#7CC7F2"/><stop offset="1" stop-color="#3E9BDC"/></linearGradient></defs>
<path d="M12 30a8 8 0 0 1 8-8h26c3 0 5 1 7 3l5 5h50a8 8 0 0 1 8 8v10H12z" fill="#3B8FCB"/><rect x="12" y="38" width="104" height="70" rx="9" fill="url(#f)"/>
<path d="M64 52 46 88M64 52l18 36M42 78h44" stroke="#2C79B4" stroke-width="7" stroke-linecap="round" fill="none"/></svg>"""
    ground.alpha_composite(easel.draw(folder, 128, 128, 2), (APPLICATIONS[0] * 2 - 128, APPLICATIONS[1] * 2 - 128))
    names = "".join(f'<p style="position:absolute;left:{x - 80}px;top:{y + 68}px;width:160px;text-align:center;font:500 13px/18px \'DM Sans\';color:#fff">{n}</p>' for (x, y), n in ((ENCORE, "Encore"), (APPLICATIONS, "Applications")))
    ground.alpha_composite(easel.draw(f"{style()}{names}", *WINDOW, 2))
    return ground.convert("RGB")


def main():
    folder = Path(sys.argv[1]).resolve()
    OUT.mkdir(parents=True, exist_ok=True)
    with Easel() as easel:
        hero(easel, folder).save(OUT / "hero.jpg", quality=90)
        social(easel, folder).save(OUT / "social-preview.png", optimize=True)
        button(easel).save(OUT / "download.png", optimize=True)
        disk(easel).save(OUT / "disk-image.png", optimize=True)
    for name, width in PLAIN.items():
        picture = Image.open(folder / f"{name}.png").convert("RGBA")
        width = min(width, picture.width)
        picture.resize((width, round(picture.height * width / picture.width)), Image.LANCZOS).save(OUT / f"{name}.webp", quality=88, method=6)
    page = Image.open(folder / "phone-page.png").convert("RGB")
    page.resize((640, round(page.height * 640 / page.width)), Image.LANCZOS).save(OUT / "phone-page.webp", quality=88, method=6)


if __name__ == "__main__":
    main()
