#!/usr/bin/env python3
"""Yellow on screen means the yellow team and nothing else (vision, 23 Dec
2026), also in the training sheets' pictures.

pale_rings.py            exit 1 if a picture still has a yellow callout ring
pale_rings.py --repaint  give the drawn-in rings of old pictures the pale
                         look (sheet_crop.py draws new ones pale by itself)
Only the callouts drawn by sheet_crop.py are found, by their exact colour.
"""
import colorsys
import sys
from pathlib import Path
from PIL import Image

GUIDES = Path(__file__).resolve().parents[2] / "assets/guides"
OLD = (240, 228, 66)
PALE = (255, 251, 232)     # Clarity.ACT
FEW = 200                  # px: fewer is a word or a part's paint, not a ring
# Mixed with the game's own old yellow: repainting would leave half words.
# They are shot again on a build with the new HUD.
RESHOOT = set()
# Shot from the builder, which marks its advice in this very yellow
# (Marks.ADVICE_COLOR): nothing here was drawn in. Vision, 24 Dec 2026: NOT
# JOINED may keep the builder's advice yellow. Repainting would show a mark the
# builder does not have. Goes when the builder's advice changes colour.
BUILDER = {"beams/joined.png"}


def ring_pixels(im):
    px = im.load()
    return [(x, y) for y in range(im.height) for x in range(im.width) if px[x, y] == OLD]


def repaint(im, ring):
    px = im.load()
    near = {(x + dx, y + dy) for x, y in ring for dx in range(-2, 3) for dy in range(-2, 3)}
    for x, y in near:
        if 0 <= x < im.width and 0 <= y < im.height:
            h, s, v = colorsys.rgb_to_hsv(*(c / 255 for c in px[x, y]))
            if 40 <= h * 360 <= 68 and s >= 0.3 and v >= 0.12:
                k = min(1.0, v / (OLD[0] / 255))
                px[x, y] = tuple(round(c * k) for c in PALE)


def main():
    left = 0
    for f in sorted(GUIDES.rglob("*.png")):
        name = f.relative_to(GUIDES).as_posix()
        if name in BUILDER:
            continue
        im = Image.open(f).convert("RGB")
        ring = ring_pixels(im)
        if len(ring) < FEW:
            continue
        if "--repaint" in sys.argv and name not in RESHOOT:
            repaint(im, ring)
            im.save(f)
            print("repainted", name)
        elif name in RESHOOT:
            print("note:", name, "waits to be shot again")
        else:
            left += 1
            print("yellow ring:", name)
    print("PALE RINGS %s (%d)" % ("PASS" if left == 0 else "FAIL", left))
    return 1 if left else 0


if __name__ == "__main__":
    sys.exit(main())
