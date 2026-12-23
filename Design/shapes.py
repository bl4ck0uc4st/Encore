"""Encore's mark and icon, drawn from a few numbers.

The mark is a play button cut into an E, with the same play button echoing behind it. Everything
lives in a box 100 high.
"""
import math

SUNSET = ("#FF7A5C", "#E7376A", "#A5186B")
NEAR, FAR = "#FFC27E", "#FF8F5A"


def rounded(points, radii):
    """A polygon with true circular corners, as an SVG path."""
    out, n = [], len(points)
    for i, (x, y) in enumerate(points):
        (px, py), (nx, ny) = points[i - 1], points[(i + 1) % n]
        a, b = math.hypot(px - x, py - y), math.hypot(nx - x, ny - y)
        angle = math.acos(max(-1, min(1, ((px - x) * (nx - x) + (py - y) * (ny - y)) / (a * b))))
        cut = min(radii[i] / math.tan(angle / 2), a / 2, b / 2)
        r = cut * math.tan(angle / 2)
        sx, sy = x + (px - x) * cut / a, y + (py - y) * cut / a
        ex, ey = x + (nx - x) * cut / b, y + (ny - y) * cut / b
        turn = 1 if (x - px) * (ny - y) - (y - py) * (nx - x) > 0 else 0
        out.append(f"{'L' if i else 'M'}{sx:.2f} {sy:.2f}A{r:.2f} {r:.2f} 0 0 {turn} {ex:.2f} {ey:.2f}")
    return "".join(out) + "Z"


LEFT, TOP, BOTTOM, TIP, ROUND, POINT = 4, 7, 93, 82, 12, 9


def play(shift=0):
    return rounded([(LEFT + shift, TOP), (TIP + shift, 50), (LEFT + shift, BOTTOM)], [ROUND, POINT, ROUND])


def play_e(stem=22, gap=7.5, arm=15.5, inner=3, ends=2.6):
    """The play button with two notches, so three arms are left."""
    half = (BOTTOM - TOP) / 2
    edge = lambda y: LEFT + (TIP - LEFT) * (1 - abs(y - 50) / half)
    a, b = 50 - arm / 2 - gap, 50 - arm / 2
    c, d, s = 100 - b, 100 - a, LEFT + stem
    points = [(LEFT, TOP), (edge(a), a), (s, a), (s, b), (edge(b), b), (TIP, 50), (edge(c), c), (s, c), (s, d), (edge(d), d), (LEFT, BOTTOM)]
    return rounded(points, [ROUND, ends, inner, inner, ends, POINT, ends, inner, inner, ends, ROUND])


def tile(inset, box=1024):
    """The rounded square of a Mac icon, with corners that ease in and out."""
    w = box - 2 * inset
    r, x, y, X, Y = w * .225, inset, inset, inset + w, inset + w
    corner = [("L", (1.52866483, 0)), ("C", (1.08849296, 0, .86840694, 0, .63149379, .07491139)),
              ("C", (.37282383, .16905956, .16905956, .37282383, .07491139, .63149379)), ("C", (0, .86840694, 0, 1.08849296, 0, 1.52866498))]
    turns = [lambda a, b: (X - a, y + b), lambda a, b: (X - b, Y - a), lambda a, b: (x + a, Y - b), lambda a, b: (x + b, y + a)]
    out = ""
    for turn in turns:
        for letter, q in corner:
            out += letter + " ".join("%.2f %.2f" % turn(q[i] * r, q[i + 1] * r) for i in range(0, len(q), 2))
    return "M" + out[1:] + "Z"


def icon(size, grid=1024):
    """The app icon for one size in pixels. Small ones get a bigger mark with less in it."""
    if size >= 128:
        inset, scale, echoes, front, soft = 100, 6.0, [(10, NEAR), (20, FAR)], play_e(), True
    elif size > 20:
        inset, scale, echoes, front, soft = 60, 7.4, [(13, NEAR)], play_e(gap=9.5, arm=15, inner=2, ends=2), False
    else:
        inset, scale, echoes, front, soft = 60, 7.4, [(13, NEAR)], play(), False
    wide = LEFT + TIP + echoes[-1][0]
    left = 512 - wide / 2 * scale + (6 if soft else 0)
    shade = ' filter="url(#paper)"' if soft else ""
    sheets = "".join(f'<path d="{play(shift)}" fill="{colour}"{shade}/>' for shift, colour in reversed(echoes))
    body = tile(inset)
    return f"""<svg xmlns="http://www.w3.org/2000/svg" width="{grid}" height="{grid}" viewBox="0 0 1024 1024"><defs>
<linearGradient id="sun" x1=".1" y1="0" x2=".9" y2="1"><stop stop-color="{SUNSET[0]}"/><stop offset=".5" stop-color="{SUNSET[1]}"/><stop offset="1" stop-color="{SUNSET[2]}"/></linearGradient>
<linearGradient id="rim" x1="0" y1="0" x2="0" y2="1"><stop stop-color="#fff" stop-opacity=".45"/><stop offset=".3" stop-color="#fff" stop-opacity="0"/></linearGradient>
<filter id="drop" x="-20%" y="-20%" width="140%" height="150%"><feDropShadow dx="0" dy="12" stdDeviation="14" flood-color="#2a0a2a" flood-opacity=".28"/></filter>
<filter id="paper" x="-20%" y="-20%" width="150%" height="150%"><feDropShadow dx="1" dy="1" stdDeviation="1.8" flood-color="#5a0a3a" flood-opacity=".32"/></filter></defs>
<path d="{body}" fill="url(#sun)"{' filter="url(#drop)"' if soft else ''}/>{f'<path d="{body}" fill="none" stroke="url(#rim)" stroke-width="3"/>' if soft else ''}
<g transform="translate({left:.1f} {512 - 50 * scale:.1f}) scale({scale})">{sheets}<path d="{front}" fill="#fff"{shade}/></g></svg>"""


def mark(height=100, light=False):
    """The mark on its own, in colour or in white for dark and bright backgrounds."""
    near, far = ("#FF9152", "#FFC57F") if not light else (NEAR, "#FF9A66")
    front = "url(#echo)" if not light else "#fff"
    return f"""<svg xmlns="http://www.w3.org/2000/svg" width="{height * 1.08:.0f}" height="{height}" viewBox="0 0 108 100"><defs><linearGradient id="echo" x1="0" y1="0" x2=".8" y2="1"><stop stop-color="#FF6A55"/><stop offset="1" stop-color="#CF2470"/></linearGradient></defs><path d="{play(20)}" fill="{far}"/><path d="{play(10)}" fill="{near}"/><path d="{play_e()}" fill="{front}"/></svg>"""
