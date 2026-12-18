"""Crops builder screenshots (1600x900) into the six BUILDING AT A GLANCE
pictures. Usage: building_glance.py SHOTDIR OUTDIR"""
import sys, os
from PIL import Image

src, out = sys.argv[1], sys.argv[2]
os.makedirs(out, exist_ok=True)
W, H = 640, 340          # every picture: same size, letterboxed on dark
BG = (5, 8, 13)


def fit(im):
    im = im.copy()
    im.thumbnail((W, H), Image.LANCZOS)
    c = Image.new("RGB", (W, H), BG)
    c.paste(im, ((W - im.width) // 2, (H - im.height) // 2))
    return c


def crop(name, box):
    return Image.open(os.path.join(src, name)).convert("RGB").crop(box)


def side_by_side(a, b, gap=10):
    h = max(a.height, b.height)
    c = Image.new("RGB", (a.width + b.width + gap, h), BG)
    c.paste(a, (0, (h - a.height) // 2))
    c.paste(b, (a.width + gap, (h - b.height) // 2))
    return c


def stack(a, b, gap=8):
    w = max(a.width, b.width)
    c = Image.new("RGB", (w, a.height + b.height + gap), BG)
    c.paste(a, ((w - a.width) // 2, 0))
    c.paste(b, ((w - b.width) // 2, a.height + gap))
    return c


pics = [
    # 1 place parts: the catalogue next to the grid with a part held
    side_by_side(crop("place.png", (10, 140, 335, 560)), crop("place.png", (560, 170, 1020, 590))),
    # 2 decks: deck buttons over the side view
    stack(crop("van.png", (355, 15, 1000, 55)), crop("van.png", (352, 690, 975, 845))),
    # 3 doors, hatches and walk routes
    crop("van.png", (560, 150, 1010, 590)),
    # 4 checks: the mark on the grid and the list on the right
    side_by_side(crop("cold.png", (700, 210, 930, 580)), crop("cold.png", (1205, 350, 1580, 610))),
    # 5 who fires it + Command Points
    side_by_side(crop("lancer.png", (10, 715, 335, 830)),
                 stack(crop("lancer.png", (565, 180, 985, 380)), crop("lancer.png", (1205, 700, 1580, 738)))),
    # 6 test flight: the live 3D preview and the fly button
    stack(crop("lancer.png", (1210, 18, 1572, 272)), crop("lancer.png", (930, 852, 1590, 898))),
]
for i, p in enumerate(pics):
    fit(p).save(os.path.join(out, "%d.png" % (i + 1)))
print("wrote", len(pics), "pictures to", out)
