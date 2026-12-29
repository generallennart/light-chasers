"""Cuts the six pictures of the GETTING ACROSS sheet out of the shots of across_shots.sh:
the scene above, and below it the line the screen says at that moment."""
import os
import sys
from PIL import Image

src, out = sys.argv[1:]
os.makedirs(out, exist_ok=True)
DARK = (8, 11, 17)


def cut(name, box):
    return Image.open(f"{src}/{name}.png").convert("RGB").crop(box)


def words(name):
    """The key row at the bottom: its dark plate, from the middle of the picture outwards."""
    im = cut(name, (0, 677, 1280, 708))
    top = im.convert("L").crop((0, 1, 1280, 2))
    x0 = x1 = 640
    while x0 > 0 and top.getpixel((x0 - 1, 0)) < 40:
        x0 -= 1
    while x1 < 1280 and top.getpixel((x1, 0)) < 40:
        x1 += 1
    return im.crop((x0, 0, x1, im.height))


def pair(a, b):
    """Two scenes beside each other, as high as the lower one."""
    h = min(a.height, b.height)
    a, b = [p.resize((round(p.width * h / p.height), h), Image.LANCZOS) for p in (a, b)]
    im = Image.new("RGB", (a.width + b.width + 4, h), DARK)
    im.paste(a, (0, 0))
    im.paste(b, (a.width + 4, 0))
    return im


def card(name, *rows):
    """Rows under each other, each as wide as the first or at most 1.5 times its size."""
    wide = rows[0].width
    rows = [rows[0]] + [r.resize((round(r.width * k), round(r.height * k)), Image.LANCZOS)
                        for r in rows[1:] for k in [min(1.5, wide / r.width)]]
    im = Image.new("RGB", (wide, sum(r.height + 4 for r in rows) - 4), DARK)
    y = 0
    for r in rows:
        im.paste(r, ((wide - r.width) // 2, y))
        y += r.height + 4
    im.save(f"{out}/{name}.png")


card("pod", pair(cut("lands", (470, 170, 740, 520)), cut("lands", (822, 360, 1266, 650))), words("lands"))
card("flight", cut("lands_flight", (400, 56, 880, 106)), cut("lands_flight", (400, 276, 880, 486)),
     cut("lands_flight", (470, 626, 810, 672)))
card("guard", cut("guard", (829, 206, 1262, 460)))
card("beam", pair(cut("beam", (450, 270, 690, 560)), cut("beam_in", (400, 190, 740, 480))), words("beam"))
card("blocked", pair(cut("beam_shield", (450, 270, 690, 560)), cut("shield_out_0", (380, 235, 950, 625))), words("beam_shield"))
card("spike", cut("spike_out_2", (230, 220, 1000, 600)).resize((570, 281), Image.LANCZOS), words("spike_open"))
