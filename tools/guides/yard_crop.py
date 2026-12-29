"""Cuts the four pictures of THE YARD's sheet out of the shots of yard_shots.sh:
the scene, and with it the very words the screen says at that moment."""
import os
import sys
from PIL import Image

src, out = sys.argv[1:]
os.makedirs(out, exist_ok=True)
DARK = (8, 11, 17)


def cut(name, box):
    return Image.open(f"{src}/{name}.png").convert("RGB").crop(box)


def card(name, *rows):
    """Rows under each other, all as wide as the widest."""
    wide = max(r.width for r in rows)
    rows = [r.resize((wide, round(r.height * wide / r.width)), Image.LANCZOS) for r in rows]
    im = Image.new("RGB", (wide, sum(r.height + 4 for r in rows) - 4), DARK)
    y = 0
    for r in rows:
        im.paste(r, (0, y))
        y += r.height + 4
    im.save(f"{out}/{name}.png")


card("dock", cut("dock", (12, 4, 412, 64)), cut("dock", (440, 295, 840, 540)), cut("dock", (20, 541, 290, 557)))
card("pick", cut("pick", (586, 148, 1150, 528)))
card("wait", cut("wait_fly", (468, 235, 920, 540)), cut("wait_fly", (12, 374, 464, 402)))
card("take", cut("parked", (262, 250, 742, 548)), cut("take", (126, 545, 536, 598)))
