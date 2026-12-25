#!/usr/bin/env python3
"""Makes every drawn picture in the app and the disk image. Needs Pillow and Playwright with Chromium.

    python3 Design/make_art.py

It writes the app icon, the player's meadow and the window of the disk image.
"""
import base64
import io
import struct
from pathlib import Path

from PIL import Image
from playwright.sync_api import sync_playwright

import shapes
from meadow import H, W, meadow, svg

HERE = Path(__file__).resolve().parent
RESOURCES = HERE.parent / "Resources"
# The same places as in scripts/dmg_layout.py.
WINDOW, CANVAS = (660, 420), (760, 520)
ENCORE, APPLICATIONS = (172, 226), (488, 226)


class Easel:
    """Draws web pages and SVG as pictures."""

    def __enter__(self):
        self.play = sync_playwright().start()
        self.browser = self.play.chromium.launch()
        return self

    def __exit__(self, *problem):
        self.browser.close()
        self.play.stop()

    def draw(self, html, width, height, scale=1.0, clear=True):
        page = self.browser.new_page(viewport={"width": width, "height": height}, device_scale_factor=scale)
        page.set_content(f'<body style="margin:0;overflow:hidden">{html}', wait_until="load")
        page.evaluate("document.fonts.ready")
        data = page.screenshot(omit_background=clear)
        page.close()
        return Image.open(io.BytesIO(data)).convert("RGBA" if clear else "RGB")


def embedded(file, kind):
    return f"data:{kind};base64," + base64.b64encode(Path(file).read_bytes()).decode()


def font(weight="Bold", css_weight=None):
    style = f"font-weight:{css_weight};" if css_weight else ""
    return f'@font-face{{font-family:"DM Sans";{style}src:url("{embedded(RESOURCES / "Fonts" / f"DMSans-{weight}.ttf", "font/ttf")}")}}'


# MARK: The icon

def png(picture):
    data = io.BytesIO()
    picture.save(data, "PNG", optimize=True)
    return data.getvalue()


def packed(channel):
    """The run-length code of the oldest icon formats. Finder shows PNGs garbled at the smallest sizes."""
    out, i, n = bytearray(), 0, len(channel)
    while i < n:
        run = 1
        while i + run < n and run < 130 and channel[i + run] == channel[i]:
            run += 1
        if run >= 3:
            out += bytes([run + 125, channel[i]])
            i += run
            continue
        start = i
        while i < n and i - start < 128 and not (i + 2 < n and channel[i] == channel[i + 1] == channel[i + 2]):
            i += 1
        out += bytes([i - start - 1]) + channel[start:i]
    return bytes(out)


def write_icon(easel):
    # Each size is drawn at eight times its pixels or at 1024, then brought down once.
    def at(pixels):
        whole = easel.draw(shapes.icon(pixels), 1024, 1024)
        return whole if pixels == 1024 else whole.resize((pixels, pixels), Image.LANCZOS)

    sizes = {pixels: at(pixels) for pixels in (16, 32, 64, 128, 256, 512, 1024)}
    entries = [(b"ic12", png(sizes[64])), (b"ic07", png(sizes[128])), (b"ic13", png(sizes[256])), (b"ic08", png(sizes[256])),
               (b"ic14", png(sizes[512])), (b"ic09", png(sizes[512])), (b"ic11", png(sizes[32])), (b"ic10", png(sizes[1024]))]
    for name, pixels in ((b"ic04", 16), (b"ic05", 32)):
        red, green, blue, alpha = (band.tobytes() for band in sizes[pixels].split())
        entries.insert(4, (name, b"ARGB" + b"".join(map(packed, (alpha, red, green, blue)))))
    body = b"".join(name + struct.pack(">I", len(data) + 8) + data for name, data in entries)
    (RESOURCES / "AppIcon.icns").write_bytes(b"icns" + struct.pack(">I", len(body) + 8) + body)
    sizes[1024].save(RESOURCES / "AppIcon-1024.png", optimize=True)


# MARK: The disk image

def disk_window():
    """A sunset with a step of the mark's echo for each part of the way to Applications."""
    from meadow import f, hill, pine

    trees = "".join(pine(x, b, h, 30 + i, "#5A1B4F", "#7A2A60", .21) for i, (x, b, h) in
                    enumerate([(18, 452, 150), (58, 460, 190), (100, 466, 130), (640, 456, 140), (690, 452, 200), (738, 450, 170)]))
    arrow = "".join(f'<path transform="translate({x} {y}) scale({s})" d="{shapes.play()}" fill="#fff" opacity="{o}"/>'
                    for x, y, s, o in ((280, 200, .46, .42), (311, 200, .46, .66), (342, 200, .46, 1)))
    glow = "".join(f'<circle cx="{x}" cy="{y}" r="118" fill="url(#pool)"/>' for x, y in (ENCORE, APPLICATIONS))
    art = f"""<svg xmlns="http://www.w3.org/2000/svg" width="{CANVAS[0]}" height="{CANVAS[1]}" viewBox="0 0 {CANVAS[0]} {CANVAS[1]}"><defs>
<linearGradient id="sky" x1="0" y1="0" x2="0" y2="1"><stop stop-color="#FF9A62"/><stop offset=".32" stop-color="#F4586A"/><stop offset=".62" stop-color="#C93C74"/><stop offset="1" stop-color="#8E2A6B"/></linearGradient>
<radialGradient id="pool"><stop stop-color="#FFE0B8" stop-opacity=".55"/><stop offset=".55" stop-color="#FFC48E" stop-opacity=".20"/><stop offset="1" stop-color="#FFB27A" stop-opacity="0"/></radialGradient>
<linearGradient id="a" x1="0" y1="0" x2="0" y2="1"><stop stop-color="#B23A73"/><stop offset="1" stop-color="#A8336F"/></linearGradient>
<linearGradient id="b" x1="0" y1="0" x2="0" y2="1"><stop stop-color="#96296A"/><stop offset="1" stop-color="#6B1D58"/></linearGradient></defs>
<rect width="100%" height="100%" fill="url(#sky)"/>{glow}
<path d="M-10 330C120 292 230 300 380 322S640 312 780 290V530H-10Z" fill="url(#a)"/>
<path d="M-10 420C140 392 260 398 400 410S660 400 780 382V530H-10Z" fill="url(#b)"/>{trees}{arrow}</svg>"""
    # Finder supplies the two icons and their labels. Keep the middle of the window clear.
    return f"""<style>{font("Bold", 700)}{font("Medium", 500)}</style>
<div style="position:relative;width:{CANVAS[0]}px;height:{CANVAS[1]}px">{art}
<div style="position:absolute;left:0;top:31px;width:{WINDOW[0]}px;text-align:center;color:#39152e;font-family:'DM Sans'">
  <div style="font-size:31px;font-weight:700;line-height:1.2;letter-spacing:-.035em">Drag Encore to Applications</div>
  <div style="margin-top:8px;font-size:16px;font-weight:500">When the copy finishes, open Encore from Applications.</div>
</div>
<div style="position:absolute;left:48px;top:329px;width:{WINDOW[0]-96}px;padding:12px 0;border-radius:17px;background:#401238e0;
            box-shadow:inset 0 0 0 1px #ffffff38;text-align:center;color:white;font:500 14px/21px 'DM Sans'">
  If macOS can’t verify Encore and you trust this copy, go to
  <div style="font-weight:700;font-size:16px;line-height:25px">System Settings &nbsp;›&nbsp; Privacy &amp; Security &nbsp;›&nbsp; Open Anyway</div>
</div></div>"""


def main():
    with Easel() as easel:
        write_icon(easel)
        (RESOURCES / "Scene").mkdir(exist_ok=True)
        easel.draw(svg(meadow()), W, H, 1.75).save(RESOURCES / "Scene" / "meadow.png", optimize=True)
        for scale, suffix in ((1, ""), (2, "@2x")):
            easel.draw(disk_window(), *CANVAS, scale, clear=False).save(HERE / f"disk-image{suffix}.png", dpi=(72 * scale, 72 * scale), optimize=True)
        (HERE / "mark.svg").write_text(shapes.mark())


if __name__ == "__main__":
    main()
