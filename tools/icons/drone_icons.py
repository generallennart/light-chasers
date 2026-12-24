#!/usr/bin/env python3
"""Room signs of the two walking drone bays: the drone, and beside it what it
does (a spanner, a boot). Writes assets/icons/rooms/{icon,bare}_drone_*.png.
The drone itself is cut from bare_drones.png, so all bays share one body."""
from pathlib import Path
from PIL import Image, ImageChops, ImageDraw, ImageFilter

OUT = Path(__file__).resolve().parents[2] / "assets/icons/rooms"
S = 1024


def spanner() -> Image.Image:
    m = Image.new("L", (S, S), 0)
    d = ImageDraw.Draw(m)
    d.rounded_rectangle((420, 300, 604, 860), 60, fill=255)      # handle
    d.ellipse((262, 40, 762, 540), fill=255)                      # head
    d.polygon([(412, 0), (612, 0), (612, 270), (512, 340), (412, 270)], fill=0)  # jaw
    d.ellipse((332, 700, 692, 1010), fill=255)                    # ring end
    d.ellipse((432, 780, 592, 930), fill=0)
    return m.rotate(-40, Image.BICUBIC)


def boot() -> Image.Image:
    m = Image.new("L", (S, S), 0)
    d = ImageDraw.Draw(m)
    d.rounded_rectangle((230, 90, 600, 760), 50, fill=255)        # shaft
    d.rounded_rectangle((230, 500, 930, 780), 130, fill=255)      # foot
    d.rectangle((230, 600, 400, 780), fill=255)
    d.rectangle((190, 830, 960, 930), fill=255)                   # sole
    d.rectangle((190, 830, 400, 990), fill=255)                   # heel
    d.rectangle((190, 210, 640, 260), fill=0)                     # cuff line
    return m


def glyph(sign: Image.Image) -> Image.Image:
    """White glyph mask, S x S: drone up left, sign down right with a gap."""
    body = Image.open(OUT / "bare_drones.png").getchannel("A")
    body = body.crop(body.getbbox())
    k = 660 / max(body.size)
    body = body.resize((round(body.width * k), round(body.height * k)), Image.LANCZOS)
    m = Image.new("L", (S, S), 0)
    m.paste(body, (0, 40))
    s = sign.crop(sign.getbbox())
    k = 600 / max(s.size)
    s = s.resize((round(s.width * k), round(s.height * k)), Image.LANCZOS)
    top = Image.new("L", (S, S), 0)
    top.paste(s, (S - s.width, S - s.height))
    gap = top.filter(ImageFilter.MaxFilter(9)).filter(ImageFilter.GaussianBlur(26)).point(lambda v: 255 if v > 24 else 0)
    return ImageChops.lighter(ImageChops.subtract(m, gap), top)


def save(name: str, mask: Image.Image) -> None:
    im = Image.new("RGBA", mask.size, (255, 255, 255, 0))
    im.putalpha(mask)
    im.resize((128, 128), Image.LANCZOS).save(OUT / name)


for job, sign in (("mend", spanner()), ("watch", boot())):
    g = glyph(sign)
    save(f"bare_drone_{job}.png", g)
    ring = Image.new("L", (S, S), 0)
    ImageDraw.Draw(ring).ellipse((44, 44, S - 44, S - 44), outline=255, width=44)
    small = g.resize((590, 590), Image.LANCZOS)
    ring.paste(small, ((S - 590) // 2, (S - 590) // 2), small)
    save(f"icon_drone_{job}.png", ring)
