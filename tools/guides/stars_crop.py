"""Cuts the pictures of the SLEEPING STARS sheet out of the bench's stills:
xvfb, --fixed-fps 20, --wake-guard --wake-look=DIR/SPOT with SPOTS=shoot, leave,
steps, sight and map, one after the other (scripts/dev/wake_guard.gd names the
rest). Usage: stars_crop.py DIR OUT"""
import sys
from PIL import Image

src, out = sys.argv[1:]


def cut(name, box):
    return Image.open(f"{src}/{name}.png").convert("RGB").crop(box)


def stack(*rows):
    """Under each other, narrow ones in the middle: the words of that moment beside its scene."""
    im = Image.new("RGB", (max(r.width for r in rows), sum(r.height for r in rows)), (8, 11, 17))
    y = 0
    for r in rows:
        im.paste(r, ((im.width - r.width) // 2, y))
        y += r.height
    return im


def big(im, k):
    return im.resize((round(im.width * k), round(im.height * k)), Image.LANCZOS)


stack(cut("shoot/shoot_14.2", (410, 36, 870, 310)), big(cut("shoot/shoot_14.2", (552, 638, 726, 666)), 1.4)).save(f"{out}/wake.png")
stack(big(cut("leave/leave_700_50", (446, 50, 834, 102)), 1.3), cut("leave/leave_700_50", (400, 156, 1020, 530))).save(f"{out}/off.png")
stack(big(cut("steps/step_022.4", (400, 74, 880, 100)), 1.3), cut("steps/step_022.4", (360, 156, 1080, 530))).save(f"{out}/light.png")
cut("sight/sight_01.2", (252, 70, 900, 520)).save(f"{out}/call.png")
cut("map/map", (370, 262, 810, 442)).save(f"{out}/sleep.png")
