"""Cuts the four pictures of the THRESHER sheet out of the shots of thresher_shots.sh.
Three of them: the scene above, and below it the line the screen says at that moment."""
import os
import sys
from PIL import Image

src, out = sys.argv[1:]
os.makedirs(out, exist_ok=True)


def cut(name, box):
    return Image.open(f"{src}/{name}.png").convert("RGB").crop(box)


def words(name, row=(620, 672)):
    """The line under the gun bar, cut to its words."""
    im = cut(name, (300, row[0], 1040, row[1]))
    lit = im.convert("L").point(lambda v: 255 if v > 110 else 0).getbbox()
    return im.crop((max(0, lit[0] - 12), max(0, lit[1] - 8), min(im.width, lit[2] + 12), min(im.height, lit[3] + 8)))


def card(name, scene, line, below):
    scale = scene.width / max(line.width, scene.width * 0.6)
    line = line.resize((round(line.width * min(scale, 1.25)), round(line.height * min(scale, 1.25))), Image.LANCZOS)
    im = Image.new("RGB", (scene.width, scene.height + line.height + 6), below)
    im.paste(scene, (0, 0))
    im.paste(line, ((scene.width - line.width) // 2, scene.height + 3))
    im.save(f"{out}/{name}.png")


DARK = (8, 11, 17)
card("grind", cut("meal_close_1", (270, 150, 830, 440)), words("meal_later"), DARK)
card("hot", cut("meal_hot", (500, 296, 1045, 500)), words("meal_hot"), DARK)
card("catch", cut("line_close_0", (384, 262, 968, 500)), words("line_words"), DARK)
cut("suit_hooked", (340, 130, 940, 510)).save(f"{out}/hooked.png")
