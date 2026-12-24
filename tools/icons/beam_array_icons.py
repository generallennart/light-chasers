#!/usr/bin/env python3
"""The beam array's three room symbols: a sun (source), an open triangle
(prism), an arrow leaving a barrel (muzzle). Told apart at 14 px and in grey.
Writes icon_ (with the floor ring) and bare_ (without) into assets/icons/rooms,
and the tile of the ready-made array. Same shapes as ArrayView.symbol()."""
import math, os
from PIL import Image, ImageDraw

OUT = os.path.join(os.path.dirname(__file__), "../../assets/icons/rooms")
K = 4   # drawn four times as big, then shrunk
W = (255, 255, 255, 255)


def symbol(d, kind, cx, cy, r):
    p = lambda x, y: (cx + x * r, cy + y * r)
    w = int(r * 0.2)
    if kind == "emitter":
        d.ellipse([*p(-.42, -.42), *p(.42, .42)], fill=W)
        for a in range(8):
            c, s = math.cos(a * math.pi / 4), math.sin(a * math.pi / 4)
            d.line([p(c * .62, s * .62), p(c * .98, s * .98)], fill=W, width=w)
    elif kind == "prism":
        t = [p(0, -.92), p(1, .8), p(-1, .8)]
        d.polygon(t, fill=W)
        d.polygon([p(0, -.42), p(.6, .56), p(-.6, .56)], fill=(0, 0, 0, 0))
    else:
        for x in (-.72, .72):
            d.line([p(x, .95), p(x, -.1)], fill=W, width=w)
        d.line([p(0, .85), p(0, -.5)], fill=W, width=w)
        d.polygon([p(0, -1), p(.5, -.3), p(-.5, -.3)], fill=W)


for kind in ("emitter", "prism", "aperture"):
    for ring in (True, False):
        im = Image.new("RGBA", (128 * K, 128 * K), (255, 255, 255, 0))
        d = ImageDraw.Draw(im)
        if ring:
            d.ellipse([6 * K, 6 * K, 122 * K, 122 * K], outline=W, width=5 * K)
        symbol(d, kind, 64 * K, 64 * K, (36 if ring else 54) * K)
        im.resize((128, 128), Image.LANCZOS).save("%s/%s_%s.png" % (OUT, "icon" if ring else "bare", kind))

im = Image.new("RGBA", (128 * K, 128 * K), (255, 255, 255, 0))
d = ImageDraw.Draw(im)
for kind, x, y in (("aperture", 1, 0), ("prism", 1, 1), ("prism", 1, 2), ("emitter", 0, 2), ("emitter", 2, 2)):
    d.rectangle([(x * 42 + 2) * K, (y * 42 + 2) * K, (x * 42 + 40) * K, (y * 42 + 40) * K], outline=W, width=2 * K)
    symbol(d, kind, (x * 42 + 21) * K, (y * 42 + 21) * K, 13 * K)
im.resize((128, 128), Image.LANCZOS).save(OUT + "/array_kit.png")
