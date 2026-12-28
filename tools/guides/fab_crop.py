"""Cuts the four pictures of the FABRICATOR sheet out of the game's own stills:
  godot --path . --resolution 1280x720 -- --offline --galaxy --seed=3 --no-loading --fab-shots=DIR/f
  python3 tools/guides/fab_crop.py DIR assets/guides/fabricator
The machine above, below it the line the screen says at that moment."""
import os
import sys
from PIL import Image

src, out = sys.argv[1:]
os.makedirs(out, exist_ok=True)
DARK = (8, 11, 17)


def card(name, shot, line):
    full = Image.open(f"{src}/f_{shot}.png").convert("RGB")
    scene, words = full.crop((402, 132, 872, 478)), full.crop(line)
    im = Image.new("RGB", (max(scene.width, words.width), scene.height + words.height + 6), DARK)
    im.paste(scene, ((im.width - scene.width) // 2, 0))
    im.paste(words, ((im.width - words.width) // 2, scene.height + 6))
    im.save(f"{out}/{name}.png")


card("makes", "working", (546, 645, 732, 677))
card("feed", "holding", (440, 646, 836, 708))
card("ready", "ready", (430, 679, 848, 707))
card("hit", "hit", (462, 645, 818, 676))
