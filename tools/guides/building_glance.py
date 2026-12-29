"""Makes the six BUILDING AT A GLANCE pictures from builder and flight
screenshots (1600x900): crops that fill the frame, plus one or two callout
marks each (vision 2026-12-18: pictures fill their frame, no small print to
read, callouts point at what the caption names).
Usage: building_glance.py SHOTDIR OUTDIR"""
import sys, os
from PIL import Image, ImageDraw, ImageFont

src, out = sys.argv[1], sys.argv[2]
os.makedirs(out, exist_ok=True)
W, H = 640, 340
MARK = (255, 251, 232)       # fffbe8 = Clarity.ACT (callouts); yellow is only the yellow team
STOP = (230, 120, 20)        # must-fix orange
DARK = (5, 8, 13)
FONT = None
for f in ["/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", "/usr/share/fonts/truetype/freefont/FreeSansBold.ttf"]:
    if os.path.exists(f):
        FONT = f
        break


def font(size):
    return ImageFont.truetype(FONT, size) if FONT else ImageFont.load_default()


def shot(name):
    return Image.open(os.path.join(src, name)).convert("RGB")


def cover(im, box):
    """Crop box, widened or narrowed to the frame's shape round its centre, scaled to fill."""
    x0, y0, x1, y1 = box
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    w, h = x1 - x0, y1 - y0
    if w / h > W / H:
        h = w * H / W
    else:
        w = h * W / H
    return im.crop((int(cx - w / 2), int(cy - h / 2), int(cx + w / 2), int(cy + h / 2))).resize((W, H), Image.LANCZOS)


def ring(d, x, y, r, col=MARK):
    d.ellipse((x - r - 2, y - r - 2, x + r + 2, y + r + 2), outline=(0, 0, 0), width=6)
    d.ellipse((x - r, y - r, x + r, y + r), outline=col, width=3)


def label(d, x, y, text, col=MARK, size=20, anchor="la", plate=True):
    """Callout words on a dark backing plate, so they never mix with the
    picture's own labels (vision 2026-12-18)."""
    f = font(size)
    if plate:
        b = d.textbbox((x, y), text, font=f, anchor=anchor)
        d.rounded_rectangle((b[0] - 6, b[1] - 4, b[2] + 6, b[3] + 5), radius=5, fill=(4, 6, 10), outline=(70, 70, 40), width=1)
    d.text((x, y), text, font=f, fill=col, stroke_width=0 if plate else 4, stroke_fill=(0, 0, 0), anchor=anchor)


def arrow(d, x0, y0, x1, y1, col=MARK):
    d.line((x0, y0, x1, y1), fill=(0, 0, 0), width=7)
    d.line((x0, y0, x1, y1), fill=col, width=3)
    import math
    a = math.atan2(y1 - y0, x1 - x0)
    pts = [(x1, y1), (x1 - 14 * math.cos(a - 0.45), y1 - 14 * math.sin(a - 0.45)), (x1 - 14 * math.cos(a + 0.45), y1 - 14 * math.sin(a + 0.45))]
    d.polygon(pts, fill=col, outline=(0, 0, 0))


def outline(d, x, y, r, col):
    pts = [(x, y - r), (x + r, y + r * 0.8), (x - r, y + r * 0.8), (x, y - r), (x + r, y + r * 0.8)]
    d.line(pts, fill=(0, 0, 0), width=9, joint="curve")
    d.line(pts, fill=col, width=4, joint="curve")


def triangle(d, x, y, r, col):
    d.polygon([(x, y - r), (x + r, y + r * 0.8), (x - r, y + r * 0.8)], fill=col, outline=(0, 0, 0))


def inset(base, im, x, y, scale=1.0, border=MARK):
    if scale != 1.0:
        im = im.resize((int(im.width * scale), int(im.height * scale)), Image.LANCZOS)
    d = ImageDraw.Draw(base)
    d.rectangle((x - 4, y - 4, x + im.width + 3, y + im.height + 3), fill=DARK, outline=border, width=2)
    base.paste(im, (x, y))
    return im.size


pics = []

# 1 PLACE PARTS: the held part's ghost on the grid, mirrored on both sides.
p = cover(shot("place.png"), (420, 170, 1040, 530))
d = ImageDraw.Draw(p)
ring(d, 190, 293, 42)
ring(d, 546, 293, 42)
label(d, 12, 14, "the part you hold,")
label(d, 12, 46, "on both sides (Mirror)")
arrow(d, 110, 78, 172, 248)
pics.append(p)

# 2 DECKS: building on DECK +1, the CREW DECK shaded under it.
p = cover(shot("van1.png"), (500, 100, 1100, 419))
d = ImageDraw.Draw(p)
ring(d, 193, 293, 26)
label(d, 14, 14, "CREW DECK below")
arrow(d, 110, 46, 184, 262)
label(d, 626, 14, "you build on DECK +1", anchor="ra")
arrow(d, 500, 46, 412, 124)
pics.append(p)

# 3 ROOMS, DOORS, ROUTES: a door and a walk route called out.
p = cover(shot("van.png"), (555, 131, 1005, 370))
d = ImageDraw.Draw(p)
ring(d, 170, 188, 14)
label(d, 14, 14, "crew walk route")
arrow(d, 100, 46, 160, 172)
ring(d, 370, 136, 14)
label(d, 570, 14, "door")
arrow(d, 590, 46, 390, 131)
pics.append(p)

# 4 CHECKS: the mark on the grid, and what the two shapes mean.
p = cover(shot("cold.png"), (630, 390, 1070, 624))
d = ImageDraw.Draw(p)
d.rectangle((440, 0, W, H), fill=DARK)
triangle(d, 468, 110, 22, STOP)
label(d, 468, 116, "1", (255, 255, 255), 18, "mm", plate=False)
label(d, 498, 86, "won't work")
label(d, 498, 112, "well: fix it", MARK, 18)
outline(d, 468, 220, 20, MARK)
label(d, 498, 198, "advice:")
label(d, 498, 224, "could be", MARK, 18)
label(d, 498, 246, "better", MARK, 18)
pics.append(p)

# 5 CREW AND COMMAND POINTS: a pilot gun, a gunner's gun, the CP bar.
# Cropped with the quiet space above the bow, so callouts sit on nothing.
p = cover(shot("lancer.png"), (555, 105, 995, 339))
d = ImageDraw.Draw(p)
ring(d, 208, 114, 18)
label(d, 14, 14, "P: the pilot fires it")
arrow(d, 110, 46, 192, 98)
ring(d, 461, 215, 18)
label(d, 626, 14, "1: gunner 1 fires it", MARK, 20, "ra")
arrow(d, 560, 46, 474, 196)
cp = shot("lancer_tall.png").crop((1100, 1030, 1568, 1080))
inset(p, cp, 12, H - 54, 0.8)
label(d, 400, H - 50, "< Command Points")
pics.append(p)

# 6 TEST FLIGHT: your own ship in flight, its keys, and the button that starts it.
# The flight frame is a fixed, checked still (tools/guides/src/fly.png, shot at
# 1600x850 with no enemies so no target window or brackets cross the ship). The
# crop keeps the ship, the SHIFT/SPACE row, the volley bar and the key row; the
# TEST FLIGHT inset and its words sit in one row on the empty sky above the ship.
p = cover(Image.open(os.path.join(os.path.dirname(__file__), "src", "fly.png")).convert("RGB"), (379, 402, 1222, 850))
d = ImageDraw.Draw(p)
btn = shot("lancer.png").crop((1378, 856, 1522, 895))
bw, bh = inset(p, btn, 14, 10, 1.1)
label(d, 14 + bw + 18, 10 + bh // 2, "T: fly it now, like this", anchor="lm")
pics.append(p)

for i, p in enumerate(pics):
    p.save(os.path.join(out, "%d.png" % (i + 1)))
print("wrote", len(pics), "pictures to", out)
