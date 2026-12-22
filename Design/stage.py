"""Encore's stage as a picture: a velvet curtain, pools of warm light, and lettering.

disk_image.py and social_preview.py build on this. It needs numpy and Pillow:

    pip3 install numpy pillow

All sizes are in points. `scale` turns them into pixels, so the same picture can be drawn
for ordinary and for Retina displays.
"""
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

HERE = Path(__file__).resolve().parent
HEADLINE = HERE / "fonts" / "ArchivoCondensed-Black.ttf"
PLAIN = HERE / "fonts" / "Archivo-Medium.ttf"

CREAM = (255, 241, 228)
LIGHT = (255, 201, 138)
SHADE = (18, 4, 10)

# Shades across one fold of the curtain, from shadow to ridge and back. The first set hangs in
# the dark, the second is the same cloth under the follow spot. Both come from the app icon.
DARK = [(0, 0x36040F), (.24, 0x7D0E2A), (.46, 0xB11A3E), (.62, 0x8F1231), (.86, 0x4C0718), (1, 0x36040F)]
LIT = [(0, 0xD2443F), (.22, 0xF27D4F), (.46, 0xFFBD7D), (.62, 0xFF9F66), (.84, 0xE25A48), (1, 0xD2443F)]


def colour(value):
    return np.array([value >> 16 & 255, value >> 8 & 255, value & 255], np.float32)


def smooth(low, high, value):
    t = np.clip((value - low) / (high - low), 0, 1)
    return t * t * (3 - 2 * t)


class Stage:
    def __init__(self, width, height, scale=1, folds=9.0, seed=3):
        self.width, self.height, self.scale = width, height, scale
        w, h = round(width * scale), round(height * scale)
        y, x = np.mgrid[0:h, 0:w].astype(np.float32)
        self.x, self.y = (x + .5) / scale, (y + .5) / scale
        self._hang(folds, seed)
        self.art = self.cloth(DARK)

    # Cloth

    def _hang(self, folds, seed):
        """Where every point falls across its fold. The folds sway a little and vary in width."""
        drop = self.y / self.height
        fold = self.x / self.width * folds
        fold = fold + .16 * np.sin(drop * 2.4 + fold * .9) * (.35 + drop) + .13 * np.sin(fold * 2.1 + .6) + .05 * np.sin(fold * 5.3)
        self.fold = fold
        self.phase = fold - np.floor(fold)
        # Some folds hang further forward than others.
        self.depth = .92 + .13 * np.sin(fold * .73 + 1.3)
        # The pile of the velvet: hair-thin upright streaks, fixed to the cloth.
        rng = np.random.default_rng(seed)
        hairs = np.convolve(rng.normal(0, 1, 4096), np.ones(3) / 3, "same")
        place = (fold * 97) % 4095
        low = place.astype(np.int32)
        self.pile = hairs[low] + (hairs[low + 1] - hairs[low]) * (place - low)

    def cloth(self, shades, pile=.022):
        stops = [at for at, _ in shades]
        out = np.empty(self.phase.shape + (3,), np.float32)
        for channel in range(3):
            values = [colour(value)[channel] for _, value in shades]
            out[..., channel] = np.interp(self.phase, stops, values)
        return out * (self.depth * (1 + pile * self.pile))[..., None]

    # Light

    def mix(self, layer, amount):
        self.art += (np.asarray(layer, np.float32) - self.art) * np.asarray(amount, np.float32)[..., None]

    def add(self, tint, amount):
        self.art += np.asarray(tint, np.float32) * np.asarray(amount, np.float32)[..., None]

    def dim(self, top=.55, middle=.10, bottom=.45):
        """The curtain falls into shadow towards the top and the floor."""
        k = self.y / self.height
        self.mix(SHADE, np.interp(k, [0, .34, 1], [top, middle, bottom]))

    def vignette(self, amount=.45):
        u = (self.x / self.width - .5) * 2
        v = (self.y / self.height - .5) * 2
        self.mix(SHADE, amount * smooth(.55, 1.5, np.hypot(u * .95, v * .75)))

    def shine(self, inside, distance, glow, core=None, warmth=.62):
        """Lights the cloth where `inside` is 1. `distance` is how far away the lit shape is."""
        self.add(LIGHT, warmth * .30 * np.exp(-np.maximum(distance, 0) / glow) * (1 - inside))
        self.mix(self.cloth(LIT, pile=.012), inside)
        if core is not None:
            self.mix((255, 246, 222), inside * core)

    def pool(self, cx, cy, radius, edge=3.5, glow=20, core=.72, warmth=.62, squash=1.0):
        away = np.hypot(self.x - cx, (self.y - cy) / squash)
        inside = 1 - smooth(radius - edge, radius + edge, away)
        falloff = core * np.clip(1 - away / radius, 0, 1) ** .8 + .10
        self.shine(inside, away - radius, glow, falloff, warmth)

    def beam(self, fx, fy, tx, ty, spread, strength=.10):
        """Faint light in the air between a lamp above the stage and its pool."""
        dx, dy = tx - fx, ty - fy
        length = np.hypot(dx, dy)
        along = ((self.x - fx) * dx + (self.y - fy) * dy) / length
        across = np.abs((self.x - fx) * dy - (self.y - fy) * dx) / length
        k = np.clip(along / length, 0, 1)
        half = 4 + (spread - 4) * k
        haze = np.clip(1 - across / half, 0, 1) ** .7 * (1 - k) ** .5 * (along > 0)
        self.add(LIGHT, strength * haze)

    def arrow(self, x0, x1, y, thickness=13, head=25, glow=9):
        """An arrow of light, shaped like the play button in the icon."""
        tip = x1
        base = x1 - head * 1.55
        shaft = box(self.x, self.y, (x0 + base + 4) / 2, y, (base + 4 - x0) / 2, thickness / 2, thickness / 2)
        point = triangle(self.x, self.y, (base + 6, y - head + 6), (tip - 7, y), (base + 6, y + head - 6)) - 6
        distance = np.minimum(shaft, point)
        inside = 1 - smooth(-.9, .9, distance)
        self.shine(inside, distance, glow, np.full_like(inside, .62), warmth=.75)

    # Lettering and pictures

    def write(self, text, size, centre=None, left=None, baseline=0, font=HEADLINE, fill=CREAM, shadow=.75, tracking=0):
        s = self.scale
        face = ImageFont.truetype(str(font), size * s)
        width = face.getlength(text) + tracking * s * (len(text) - 1)
        x = centre * s - width / 2 if centre is not None else left * s
        mask = Image.new("L", (self.art.shape[1], self.art.shape[0]))
        draw = ImageDraw.Draw(mask)
        if tracking:
            for index, letter in enumerate(text):
                before = face.getlength(text[:index + 1]) - face.getlength(letter)
                draw.text((x + before + tracking * s * index, baseline * s), letter, font=face, fill=255, anchor="ls")
        else:
            draw.text((x, baseline * s), text, font=face, fill=255, anchor="ls")
        soft = mask.filter(ImageFilter.GaussianBlur(size * .16 * s))
        self.mix(SHADE, np.clip(np.asarray(soft, np.float32) / 255 * 1.5, 0, 1) * shadow)
        self.mix(fill, np.asarray(mask, np.float32) / 255)
        return width / s

    def place(self, picture, cx, cy, size):
        """Pastes a square picture with transparency, centred on a point."""
        side = round(size * self.scale)
        small = np.asarray(picture.convert("RGBA").resize((side, side), Image.LANCZOS), np.float32)
        left, top = round(cx * self.scale - side / 2), round(cy * self.scale - side / 2)
        area = self.art[top:top + side, left:left + side]
        alpha = small[..., 3:] / 255
        area += (small[..., :3] - area) * alpha

    def picture(self, grain=.8, seed=11):
        """The finished picture. A trace of grain keeps the dark gradients from showing steps."""
        noise = np.random.default_rng(seed).uniform(-grain, grain, self.art.shape[:2])[..., None]
        return Image.fromarray(np.clip(np.rint(self.art + noise), 0, 255).astype(np.uint8), "RGB")


# Distances to simple shapes, negative inside

def box(x, y, cx, cy, half_width, half_height, radius):
    qx = np.abs(x - cx) - half_width + radius
    qy = np.abs(y - cy) - half_height + radius
    return np.hypot(np.maximum(qx, 0), np.maximum(qy, 0)) + np.minimum(np.maximum(qx, qy), 0) - radius


def triangle(x, y, a, b, c):
    nearest = np.full(x.shape, np.inf, np.float32)
    sign = np.full(x.shape, np.inf, np.float32)
    turn = np.sign((b[0] - a[0]) * (a[1] - c[1]) - (b[1] - a[1]) * (a[0] - c[0]))
    for (px, py), (qx, qy) in ((a, b), (b, c), (c, a)):
        ex, ey = qx - px, qy - py
        vx, vy = x - px, y - py
        t = np.clip((vx * ex + vy * ey) / (ex * ex + ey * ey), 0, 1)
        nearest = np.minimum(nearest, (vx - ex * t) ** 2 + (vy - ey * t) ** 2)
        sign = np.minimum(sign, turn * (vx * ey - vy * ex))
    return -np.sqrt(nearest) * np.sign(sign)
