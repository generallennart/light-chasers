"""Cuts the six pictures of the FIELD POST sheet out of the shots of post_shots.sh."""
import os
import sys
from PIL import Image

src, out = sys.argv[1:]
os.makedirs(out, exist_ok=True)
DARK = (8, 11, 17)
CARD = (15, 20, 31)      # the yard's own plate


def cut(name, box):
    return Image.open(f"{src}/{name}.png").convert("RGB").crop(box)


def stack(*rows, gap=6, back=DARK):
    """The rows under each other, each in the middle."""
    im = Image.new("RGB", (max(r.width for r in rows), sum(r.height for r in rows) + gap * (len(rows) - 1)), back)
    y = 0
    for r in rows:
        im.paste(r, ((im.width - r.width) // 2, y))
        y += r.height + gap
    return im


# The yard's card: its plan beside its name, its price and its button.
plan = cut("kit_1yard", (362, 178, 482, 498))
side = stack(cut("kit_1yard", (542, 160, 872, 196)), cut("kit_1yard", (542, 360, 872, 420)), cut("kit_1yard", (542, 466, 872, 520)), gap=30, back=CARD)
buy = Image.new("RGB", (plan.width + side.width + 40, plan.height + 10), CARD)
buy.paste(plan, (10, 5))
buy.paste(side, (plan.width + 26, (buy.height - side.height) // 2))
buy.save(f"{out}/buy.png")
line = cut("kit_3why_not", (450, 93, 830, 117))
for y in range(17, line.height):   # another line of the screen shows through under this one
    for x in range(line.width):
        if max(line.getpixel((x, y))) < 120:
            line.putpixel((x, y), DARK)
# The map with ore marks and the dashed ring round a gate, and the helm's line there.
stack(cut("kit_4map", (560, 248, 942, 420)), cut("kit_4map", (343, 84, 565, 102)), line).save(f"{out}/place.png")
stack(cut("s_frame_close", (320, 150, 960, 500)), cut("s_frame", (488, 51, 792, 79)).resize((456, 42), Image.LANCZOS)).save(f"{out}/unfold.png")
cut("kit_9plate_grown", (545, 180, 1055, 510)).save(f"{out}/use.png")
cut("s_stands1_close", (120, 230, 1160, 700)).save(f"{out}/site.png")
cut("kit_12rebuild", (440, 270, 940, 650)).save(f"{out}/take.png")

# MINING AND TRADE, the card MONEY AT HOME: the yard's market row, its three parts under each other.
stack(cut("kit_1yard", (136, 84, 330, 130)), cut("kit_1yard", (350, 82, 682, 111)), cut("kit_1yard", (690, 82, 1022, 111)), gap=8, back=(11, 15, 23)).save(f"{out}/../mining/home.png")
