"""Cuts the four pictures of the FABRICATOR sheet out of the game's own stills:
  godot --path . --resolution 1280x720 -- --offline --galaxy --seed=3 --no-loading --fab-shots=DIR/f
  the same with --fab-fight=DIR/f --fab-tile
  python3 tools/guides/fab_crop.py DIR assets/guides/fabricator
The machine above, below it the line the screen says at that moment."""
import os
import sys
from PIL import Image

src, out = sys.argv[1:]
os.makedirs(out, exist_ok=True)
DARK = (8, 11, 17)


def full(shot):
    return Image.open(f"{src}/f_{shot}.png").convert("RGB")


def card(name, scene, words):
    """The scene, and below it the line, made as wide as the scene if it is wider."""
    if words.width > scene.width:
        words = words.resize((scene.width, round(words.height * scene.width / words.width)), Image.LANCZOS)
    im = Image.new("RGB", (scene.width, scene.height + words.height + 6), DARK)
    im.paste(scene, (0, 0))
    im.paste(words, ((im.width - words.width) // 2, scene.height + 6))
    im.save(f"{out}/{name}.png")


# What it makes: the press at work, and the shells in a gun's tile.
card("makes", full("working").crop((402, 140, 872, 400)), full("gun_tile_dense").crop((474, 610, 808, 652)))
card("feed", full("holding").crop((402, 140, 792, 470)), full("holding").crop((440, 646, 836, 708)))
card("ready", full("ready").crop((492, 220, 872, 500)), full("ready").crop((430, 679, 848, 707)))
card("hit", full("hit").crop((402, 132, 872, 450)), full("hit").crop((462, 645, 818, 676)))
