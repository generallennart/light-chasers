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


def beside(*parts):
    """Parts beside each other, all as high as the highest."""
    h = max(p.height for p in parts)
    parts = [p.resize((round(p.width * h / p.height), h), Image.LANCZOS) for p in parts]
    im = Image.new("RGB", (sum(p.width + 6 for p in parts) - 6, h), DARK)
    x = 0
    for p in parts:
        im.paste(p, (x, 0))
        x += p.width + 6
    return im


card("dock", cut("dock", (12, 4, 412, 64)), cut("dock", (440, 295, 840, 540)), cut("dock", (20, 541, 290, 557)))
card("pick", beside(cut("pick", (587, 145, 867, 297)), cut("pick", (880, 287, 1146, 494))))
card("wait", beside(cut("wait_fly", (12, 120, 252, 358)), cut("wait_fly", (476, 350, 856, 540))), cut("wait_fly", (12, 374, 464, 402)))
card("take", cut("take", (126, 517, 400, 570)), cut("aboard", (450, 396, 830, 540)))
# A lesson has no builder: these two are cut from a match (tools/refit_play_lan.sh with pictures, 1280x720).
here = os.path.dirname(os.path.abspath(__file__)) + "/src/"
button = Image.open(here + "yard_change.png").convert("RGB")
fit = Image.open(here + "yard_fit.png").convert("RGB")
right = Image.new("RGB", (385, 212), (13, 18, 28))
right.paste(button.resize((292, 65), Image.LANCZOS), (46, 14))
right.paste(fit.crop((4, 446, 384, 520)), (3, 118))
card("change", beside(fit.crop((140, 0, 384, 212)), right).resize((952, 318), Image.LANCZOS))
