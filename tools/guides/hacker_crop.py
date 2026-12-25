"""Cuts the four pictures of the HACKER sheet out of the shots of hacker_shots.sh."""
import sys
from PIL import Image

src, out = sys.argv[1:]


def cut(name, box):
    return Image.open(f"{src}/{name}.png").convert("RGB").crop(box)


cut("choose", (330, 415, 950, 672)).save(f"{out}/choose.png")
cut("probe_014_3works", (0, 60, 880, 430)).save(f"{out}/sticks.png")
halves = [cut(n, (330, 170, 760, 510)) for n in ("shield_comes", "shield_stops")]
pair = Image.new("RGB", (866, 340), (230, 238, 248))   # a pale line between before and after
pair.paste(halves[0], (0, 0))
pair.paste(halves[1], (436, 0))
pair.save(f"{out}/shield.png")
cut("yours", (400, 300, 940, 530)).save(f"{out}/yours.png")
