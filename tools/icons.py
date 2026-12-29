"""Draws the add-on's icons: python3 tools/icons.py writes QuestiesBesties/Media/*.tga and docs/logo.png (400x400).

Everything is drawn from plain shapes at 1024x1024 and scaled down. The icon must stay round with clear corners, and
its rim as thin as it is: on the minimap the game's own ring goes over it. "--sheet file.png" draws the candidates side by side instead, large and at game size.
"""
import math
import os
import sys

from PIL import Image, ImageChops, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
N = 1024
GOLD, GOLD_LIGHT, GOLD_DARK = (255, 205, 64), (255, 236, 150), (150, 96, 22)
RED, TEAL, INK = (226, 58, 76), (84, 206, 196), (44, 26, 14)


def layer():
    return Image.new("RGBA", (N, N), (0, 0, 0, 0))


def medallion(inner, outer):
    """A round plate with a gold rim, a little lighter in the middle."""
    im = layer()
    d = ImageDraw.Draw(im)
    d.ellipse((12, 12, N - 12, N - 12), fill=GOLD_DARK + (255,))
    d.ellipse((30, 30, N - 30, N - 30), fill=GOLD + (255,))
    d.ellipse((74, 74, N - 74, N - 74), fill=GOLD_DARK + (255,))

    for i in range(60):
        t = i / 59
        r = 424 * (1 - t * .85)
        d.ellipse((N / 2 - r, N / 2 - r - 40 * t, N / 2 + r, N / 2 + r - 40 * t), fill=tuple(round(a + (b - a) * t) for a, b in zip(outer, inner)) + (255,))

    return im


def grow(mask, by):
    """A mask made wider all round (narrower when by is negative). Worked out at a quarter of the size, which is plenty."""
    small = mask.resize((N // 4, N // 4), Image.LANCZOS)
    size = round(abs(by) / 4) * 2 + 1

    return small.filter(ImageFilter.MaxFilter(size) if by > 0 else ImageFilter.MinFilter(size)).resize((N, N), Image.BICUBIC)


def outlined(shape, fill, edge=22, ink=INK):
    """A one-colour shape (an "L" mask) with a dark outline."""
    im = layer()
    im.paste(ink + (255,), (0, 0), grow(shape, edge))
    im.paste(fill + (255,), (0, 0), shape)

    return im


def bang(cx, top, h, w):
    """An exclamation mark: a tapered bar with round ends, and a dot."""
    m = Image.new("L", (N, N), 0)
    d = ImageDraw.Draw(m)
    r1, r2, dot = w / 2, w * .22, w * .36
    y1, y2 = top + r1, top + h - dot * 2 - w * .2 - r2
    d.ellipse((cx - r1, y1 - r1, cx + r1, y1 + r1), fill=255)
    d.ellipse((cx - r2, y2 - r2, cx + r2, y2 + r2), fill=255)
    d.polygon([(cx - r1, y1), (cx + r1, y1), (cx + r2, y2), (cx - r2, y2)], fill=255)
    d.ellipse((cx - dot, top + h - dot * 2, cx + dot, top + h), fill=255)

    return m


def query(cx, top, h, w):
    """A question mark: a round hook, a short stem, and a dot."""
    m = Image.new("L", (N, N), 0)
    d = ImageDraw.Draw(m)
    dot, t = w * .235, w * .4
    r = w * .62
    cy = top + r
    pts = [(cx + (r - t / 2) * math.cos(math.radians(a)), cy + (r - t / 2) * math.sin(math.radians(a))) for a in range(-190, 62, 3)]
    pts += [(cx + w * .02, cy + r * .98), (cx, cy + r * 1.22)]

    for (x1, y1), (x2, y2) in zip(pts, pts[1:]):
        d.line((x1, y1, x2, y2), fill=255, width=round(t))
        d.ellipse((x1 - t / 2, y1 - t / 2, x1 + t / 2, y1 + t / 2), fill=255)

    x, y = pts[-1]
    d.ellipse((x - t / 2, y - t / 2, x + t / 2, y + t / 2), fill=255)
    d.ellipse((cx - dot, top + h - dot * 2, cx + dot, top + h), fill=255)

    return m


def heart(cx, cy, s):
    m = Image.new("L", (N, N), 0)
    pts = []

    for a in range(0, 360, 3):
        t = math.radians(a)
        pts.append((cx + s * 16 * math.sin(t) ** 3 / 17, cy - s * (13 * math.cos(t) - 5 * math.cos(2 * t) - 2 * math.cos(3 * t) - math.cos(4 * t)) / 17))

    ImageDraw.Draw(m).polygon(pts, fill=255)

    return m


def tilt(mask, angle, center):
    return mask.rotate(angle, resample=Image.BICUBIC, center=center)


def marks():
    """A quest's ! and ? leaning on each other, with a heart above."""
    im = medallion((116, 62, 150), (52, 24, 84))
    im.alpha_composite(outlined(tilt(bang(360, 300, 510, 200), -9, (360, 560)), GOLD))
    im.alpha_composite(outlined(tilt(query(648, 304, 506, 232), 9, (648, 560)), GOLD))
    im.alpha_composite(outlined(heart(500, 214, 112), RED, 18))

    return im


def besties():
    """Two happy ! side by side."""
    im = medallion((58, 108, 158), (20, 44, 84))

    for cx, angle, color in ((344, -5, GOLD), (680, 5, TEAL)):
        body = layer()
        body.alpha_composite(outlined(bang(cx, 206, 640, 280), color))
        d = ImageDraw.Draw(body)

        for ex in (-52, 52):
            d.ellipse((cx + ex - 21, 306, cx + ex + 21, 360), fill=INK + (255,))

        d.arc((cx - 60, 322, cx + 60, 426), 20, 160, fill=INK + (255,), width=22)
        im.alpha_composite(body.rotate(angle, resample=Image.BICUBIC, center=(cx, 560)))

    return im


def heartquest():
    """A quest's ! inside a heart."""
    im = medallion((64, 122, 104), (18, 56, 52))
    im.alpha_composite(outlined(heart(512, 500, 372), RED, 26))
    im.alpha_composite(outlined(bang(512, 268, 430, 180), GOLD, 20))

    return im


def star():
    m = Image.new("L", (N, N), 0)
    pts = [(N / 2 + r * math.sin(math.radians(a)), N / 2 + 40 - r * math.cos(math.radians(a))) for i in range(10) for r, a in [((490, 222)[i % 2], i * 36)]]
    ImageDraw.Draw(m).polygon(pts, fill=255)

    return white(m)


def white(mask):
    im = layer()
    im.paste((255, 255, 255, 255), (0, 0), mask)

    return im


def eye(off=False):
    """An almond eye with a pupil; crossed out when off."""
    r, dy = 560, 300
    a, b = Image.new("L", (N, N), 0), Image.new("L", (N, N), 0)
    ImageDraw.Draw(a).ellipse((N / 2 - r, N / 2 - r + dy, N / 2 + r, N / 2 + r + dy), fill=255)
    ImageDraw.Draw(b).ellipse((N / 2 - r, N / 2 - r - dy, N / 2 + r, N / 2 + r - dy), fill=255)
    outer = ImageChops.darker(a, b)
    m = ImageChops.subtract(outer, grow(outer, -62))
    d = ImageDraw.Draw(m)
    d.ellipse((N / 2 - 122, N / 2 - 122, N / 2 + 122, N / 2 + 122), fill=255)

    if off:
        d.line((250, 830, 830, 250), fill=0, width=190)
        d.line((190, 834, 834, 190), fill=255, width=84)

    return white(m)


def save(im, name, size):
    """Uncompressed 32-bit TGA, rows from the top: the plain kind the game reads."""
    r, g, b, a = im.resize((size, size), Image.LANCZOS).split()
    head = bytes([0, 0, 2] + [0] * 9 + [size, 0, size, 0, 32, 0x28])

    with open(os.path.join(ROOT, "QuestiesBesties", "Media", name + ".tga"), "wb") as f:
        f.write(head + Image.merge("RGBA", (b, g, r, a)).tobytes())


ICONS = {"marks": marks, "besties": besties, "heartquest": heartquest}
CHOSEN = "besties"

if len(sys.argv) == 3 and sys.argv[1] == "--sheet":
    sheet = Image.new("RGB", (40 + 300 * len(ICONS), 400), (38, 33, 27))

    for i, make in enumerate(ICONS.values()):
        im = make()
        x = 20 + i * 300

        for size, dx, y in ((256, 14, 16), (64, 40, 300), (32, 136, 316), (16, 200, 324)):
            small = im.resize((size, size), Image.LANCZOS)
            sheet.paste(small, (x + dx, y), small)

    sheet.save(sys.argv[2])
elif len(sys.argv) == 1:
    icon = ICONS[CHOSEN]()
    save(icon, "icon", 64)
    save(icon, "portrait", 128)     # the round corner of the main window
    save(star(), "star", 32)
    save(eye(), "eye", 32)
    save(eye(True), "eye-off", 32)
    icon.resize((400, 400), Image.LANCZOS).save(os.path.join(ROOT, "docs", "logo.png"))
else:
    sys.exit(__doc__)
