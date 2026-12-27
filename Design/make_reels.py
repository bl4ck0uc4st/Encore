"""Makes the little pictures on the timeline in the README, and the upright ones for Instagram: python3 Design/make_reels.py

Every reel is one sheet of 5 by 5 frames, the way YouTube stores them. They're cut from the pictures in Demo and
coloured to look like a whole evening or morning.
"""
from pathlib import Path

import numpy as np
from PIL import Image

DEMO = Path(__file__).resolve().parent.parent / "Demo"
WIDE, HIGH = 320, 180


def blend(a, b, share):
    return a * (1 - share) + b * share


def light_up(picture, top, bottom, strength):
    """Light from the sky, stronger towards the horizon."""
    rows = np.linspace(0, 1, picture.shape[0])[:, None, None] ** 1.4
    glow = (np.array(top) * (1 - rows) + np.array(bottom) * rows) / 255
    return 1 - (1 - picture) * (1 - glow * strength)


def frame(picture, zoom, x, y):
    """A closer look at one place, from 0 to 1 across the picture."""
    height, width = picture.shape[:2]
    w, h = width / zoom, height / zoom
    left, top = (width - w) * x, (height - h) * y
    image = Image.fromarray((np.clip(picture, 0, 1) * 255).astype(np.uint8))
    return image.resize((WIDE, HIGH), Image.LANCZOS, box=(left, top, left + w, top + h))


def sheet(frames, name):
    page = Image.new("RGB", (WIDE * 5, HIGH * 5))
    for number, picture in enumerate(frames):
        page.paste(picture, (number % 5 * WIDE, number // 5 * HIGH))
    page.save(DEMO / name, quality=84, optimize=True)


def one_night():
    base = np.asarray(Image.open(DEMO / "v1.jpg").convert("RGB")).astype(float) / 255
    grey = base.mean(axis=2, keepdims=True)
    dark = np.concatenate([grey * 0.42, grey * 0.52, grey * 0.86], axis=2)
    # How strong the lights are, from sunset to dawn, and where the camera looks.
    lights = [0, 0, 0, 0.04, 0.1, 0.18, 0.3, 0.42, 0.5, 0.72, 0.9, 1, 1.12, 1, 0.92, 1.05, 0.8, 0.62, 0.7, 0.5, 0.34, 0.2, 0.08, 0, 0]
    looks = [(1, 0, 0), (1.7, 0.2, 0.3), (1.25, 0.6, 0.4), (2.1, 0.85, 0.55), (1, 0, 0), (1.5, 0.5, 0.1), (1.9, 0.25, 0.35), (1, 0, 0), (1.6, 0.7, 0.9),
             (1.3, 0.4, 0), (1, 0, 0), (1.8, 0.62, 0.12), (1.15, 0.3, 0), (2.2, 0.6, 0.95), (1.4, 0.2, 0.2), (1, 0, 0), (1.7, 0.35, 0.85), (1.2, 0.8, 0.3),
             (2.0, 0.22, 0.3), (1, 0, 0), (1.5, 0.9, 0.5), (1.3, 0.5, 0.6), (1.8, 0.1, 0.45), (1.1, 0.5, 0.5), (1, 0, 0)]
    frames = []
    for number, (light, look) in enumerate(zip(lights, looks)):
        picture = blend(dark, base, min(1, light)) * (1 + max(0, light - 1))
        evening, morning = max(0, 1 - number / 5), max(0, (number - 20) / 4)
        picture = light_up(picture, (70, 72, 150), (255, 138, 92), 0.72 * evening)
        picture = light_up(picture, (92, 128, 190), (255, 178, 160), 0.7 * morning)
        frames.append(frame(picture, *look))
    sheet(frames, "reel1.jpg")


def one_morning():
    base = np.asarray(Image.open(DEMO / "v3.jpg").convert("RGB")).astype(float) / 255
    grey = base.mean(axis=2, keepdims=True)
    early = np.concatenate([grey * 0.5, grey * 0.48, grey * 0.88], axis=2)
    looks = [(1, 0, 0), (1.9, 0.95, 0.35), (1.4, 0.9, 0.3), (2.6, 0.93, 0.42), (1, 0, 0), (1.6, 0.2, 0.9), (1.8, 0.35, 0.3), (1.2, 0.7, 0.3), (2.3, 0.94, 0.38),
             (1, 0, 0), (1.5, 0.5, 1), (2.0, 0.3, 0.32), (1.3, 0.95, 0.2), (1, 0, 0), (2.8, 0.9, 0.4), (1.7, 0.75, 0.8), (1.2, 0.3, 0.2), (2.1, 0.92, 0.45),
             (1, 0, 0), (1.6, 0.1, 0.6), (1.9, 0.33, 0.28), (1.4, 0.9, 0.5), (1, 0, 0), (2.4, 0.95, 0.36), (1.1, 0.5, 0.5)]
    frames = []
    for number, look in enumerate(looks):
        day = min(1, number / 9)
        picture = blend(early, base, day)
        picture = light_up(picture, (120, 178, 220), (255, 226, 190), 0.5 * max(0, (number - 13) / 11))
        frames.append(frame(picture, *look))
    sheet(frames, "reel3.jpg")


def upright():
    """A tall piece out of the wide pictures. The number says how far from the left it's cut, in parts of the free space."""
    for number, place in {1: 0.77, 3: 0.92, 4: 0.165, 6: 0.21}.items():
        picture = Image.open(DEMO / f"v{number}.jpg").convert("RGB")
        width = picture.height * 9 / 16
        left = (picture.width - width) * place
        picture.resize((720, 1280), Image.LANCZOS, box=(left, 0, left + width, picture.height)).save(DEMO / f"u{number}.jpg", quality=86, optimize=True)


if __name__ == "__main__":
    one_night()
    one_morning()
    upright()
