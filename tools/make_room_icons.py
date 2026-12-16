"""Draws the FTL-style room floor icons and soft particle sprites used inside
ships (scripts/interior/room_art.gd). White glyphs on transparent; the game
tints them by state. Run: python3 tools/make_room_icons.py (needs Pillow)."""
import math, os, random
from PIL import Image, ImageDraw, ImageFilter

OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "icons", "rooms")
S = 512          # drawn at 4x, saved at 128
W = (255, 255, 255, 255)


def canvas():
    return Image.new("RGBA", (S, S), (0, 0, 0, 0))


def ring(d, w=22):
    d.ellipse([w, w, S - w, S - w], outline=W, width=w)


def save(img, name, size=128):
    img.resize((size, size), Image.LANCZOS).save(os.path.join(OUT, name + ".png"))


def poly(d, pts, fill=W):
    d.polygon([(x * S, y * S) for x, y in pts], fill=fill)


def rect(d, x0, y0, x1, y1, fill=W, r=0):
    d.rounded_rectangle([x0 * S, y0 * S, x1 * S, y1 * S], radius=r * S, fill=fill)


def circ(d, cx, cy, r, fill=W, outline=None, width=0):
    d.ellipse([(cx - r) * S, (cy - r) * S, (cx + r) * S, (cy + r) * S], fill=fill, outline=outline, width=width)


def line(d, pts, w):
    d.line([(x * S, y * S) for x, y in pts], fill=W, width=int(w * S), joint="curve")


def glyph(name):
    img = canvas()
    d = ImageDraw.Draw(img)
    ring(d)
    if name == "helm":            # steering wheel
        circ(d, .5, .5, .24, fill=None, outline=W, width=int(.06 * S))
        circ(d, .5, .5, .06)
        for a in range(0, 360, 60):
            r = math.radians(a)
            line(d, [(.5, .5), (.5 + .3 * math.cos(r), .5 + .3 * math.sin(r))], .045)
    elif name == "reactor":       # atom-ish core with bolt
        circ(d, .5, .5, .14)
        for a in (0, 60, 120):
            e = Image.new("RGBA", (S, S), (0, 0, 0, 0))
            ImageDraw.Draw(e).ellipse([.2 * S, .4 * S, .8 * S, .6 * S], outline=W, width=int(.035 * S))
            img.alpha_composite(e.rotate(a, center=(S / 2, S / 2)))
    elif name == "engine":        # three chevrons (thrust)
        for k in range(3):
            y = .28 + k * .15
            poly(d, [(.28, y), (.5, y + .12), (.72, y), (.72, y + .07), (.5, y + .19), (.28, y + .07)])
    elif name == "shield":        # shield crest
        poly(d, [(.5, .22), (.74, .3), (.71, .55), (.5, .78), (.29, .55), (.26, .3)])
        poly(d, [(.5, .3), (.66, .35), (.64, .53), (.5, .69)], fill=(0, 0, 0, 0))
    elif name == "laser":         # crosshair + beam
        circ(d, .5, .5, .2, fill=None, outline=W, width=int(.05 * S))
        for a, b in (((.5, .22), (.5, .38)), ((.5, .62), (.5, .78)), ((.22, .5), (.38, .5)), ((.62, .5), (.78, .5))):
            line(d, [a, b], .05)
        circ(d, .5, .5, .05)
    elif name == "cannon":        # shell
        rect(d, .38, .4, .62, .74, r=.02)
        poly(d, [(.38, .41), (.5, .2), (.62, .41)])
        rect(d, .34, .74, .66, .79)
    elif name == "rocket":        # missile
        rect(d, .43, .3, .57, .7)
        poly(d, [(.43, .31), (.5, .17), (.57, .31)])
        poly(d, [(.43, .58), (.32, .76), (.43, .7)])
        poly(d, [(.57, .58), (.68, .76), (.57, .7)])
    elif name == "pd":            # small turret dots
        for x, y in ((.38, .38), (.62, .38), (.38, .62), (.62, .62)):
            circ(d, x, y, .08)
        line(d, [(.38, .38), (.62, .62)], .03)
        line(d, [(.62, .38), (.38, .62)], .03)
    elif name == "medbay":        # cross
        rect(d, .42, .25, .58, .75, r=.02)
        rect(d, .25, .42, .75, .58, r=.02)
    elif name == "clone":         # person in a vat
        circ(d, .5, .34, .08)
        poly(d, [(.38, .48), (.62, .48), (.6, .72), (.4, .72)])
        d.rounded_rectangle([.3 * S, .2 * S, .7 * S, .8 * S], radius=.1 * S, outline=W, width=int(.035 * S))
    elif name == "pod":           # pod arrow into a hull
        poly(d, [(.3, .3), (.62, .5), (.3, .7), (.38, .5)])
        rect(d, .66, .25, .72, .75)
    elif name == "o2":            # O2 bubbles
        circ(d, .42, .5, .16, fill=None, outline=W, width=int(.055 * S))
        circ(d, .64, .64, .07, fill=None, outline=W, width=int(.04 * S))
        circ(d, .65, .33, .05)
    elif name.startswith("o2_"):  # air level: fewer, emptier bubbles; struck at 0
        k = int(name[3:])
        if k >= 2:
            circ(d, .42, .52, .15, fill=None, outline=W, width=int(.05 * S))
            circ(d, .64, .34, .07, fill=None, outline=W, width=int(.04 * S))
        elif k == 1:
            circ(d, .5, .52, .13, fill=None, outline=W, width=int(.04 * S))
        else:
            circ(d, .5, .5, .16, fill=None, outline=W, width=int(.035 * S))
            line(d, [(.27, .73), (.73, .27)], .07)
    elif name == "scanner":       # radar sweep
        circ(d, .5, .5, .24, fill=None, outline=W, width=int(.035 * S))
        circ(d, .5, .5, .12, fill=None, outline=W, width=int(.035 * S))
        line(d, [(.5, .5), (.69, .34)], .045)
        circ(d, .6, .6, .035)
    elif name == "control":       # monitor wall: four screens
        for (x, y) in [(.27, .3), (.52, .3), (.27, .53), (.52, .53)]:
            rect(d, x, y, x + .21, y + .17, r=.02)
        rect(d, .44, .74, .56, .8)
    elif name == "extinguisher":  # bottle + spray
        rect(d, .38, .36, .56, .76, r=.04)
        rect(d, .43, .27, .51, .36)
        line(d, [(.47, .29), (.64, .25)], .035)
        for k in range(3):
            circ(d, .68 + k * .03, .2 + k * .05, .02)
    elif name == "hatch":         # door with an out arrow
        d.rectangle([.28 * S, .25 * S, .52 * S, .75 * S], outline=W, width=int(.05 * S))
        poly(d, [(.56, .42), (.7, .42), (.7, .34), (.8, .5), (.7, .66), (.7, .58), (.56, .58)])
    elif name == "cargo":         # crate
        d.rectangle([.28 * S, .3 * S, .72 * S, .7 * S], outline=W, width=int(.05 * S))
        line(d, [(.28, .3), (.72, .7)], .04)
        line(d, [(.72, .3), (.28, .7)], .04)
    elif name == "jump":          # warp ring
        circ(d, .5, .5, .22, fill=None, outline=W, width=int(.06 * S))
        circ(d, .5, .5, .1, fill=None, outline=W, width=int(.035 * S))
        circ(d, .5, .5, .03)
    elif name == "gear":          # generic system
        for a in range(0, 360, 45):
            r = math.radians(a)
            cx, cy = .5 + .22 * math.cos(r), .5 + .22 * math.sin(r)
            circ(d, cx, cy, .06)
        circ(d, .5, .5, .22)
        circ(d, .5, .5, .09, fill=(0, 0, 0, 0))
    # --- the three kinds of trouble (FTL): never share a shape ---
    elif name == "wrench":        # BROKEN
        line(d, [(.33, .67), (.6, .4)], .09)
        circ(d, .64, .36, .13)
        poly(d, [(.64, .36), (.78, .24), (.8, .3), (.7, .42)], fill=(0, 0, 0, 0))
        circ(d, .31, .69, .07)
    elif name == "flame":         # FIRE
        poly(d, [(.5, .18), (.66, .42), (.7, .58), (.62, .74), (.5, .8), (.38, .74), (.3, .58), (.36, .44), (.42, .52), (.44, .36)])
        poly(d, [(.52, .46), (.6, .6), (.56, .72), (.48, .74), (.43, .64)], fill=(0, 0, 0, 0))
    elif name == "crack":         # BREACH
        line(d, [(.3, .22), (.45, .4), (.38, .5), (.56, .62), (.5, .72), (.66, .8)], .055)
        line(d, [(.45, .4), (.62, .34)], .04)
        line(d, [(.56, .62), (.72, .58)], .04)
        line(d, [(.38, .5), (.26, .56)], .035)
    return img


def disc():
    img = canvas()
    d = ImageDraw.Draw(img)
    d.ellipse([10, 10, S - 10, S - 10], fill=(0, 0, 0, 150))
    return img


def soft(name, noise=0.0, seed=1):
    random.seed(seed)
    n = 128
    img = Image.new("RGBA", (n, n))
    px = img.load()
    for y in range(n):
        for x in range(n):
            dx, dy = (x - n / 2) / (n / 2), (y - n / 2) / (n / 2)
            r = math.hypot(dx, dy)
            a = max(0.0, 1.0 - r) ** 1.6
            px[x, y] = (255, 255, 255, int(255 * a))
    if noise > 0:
        blobs = Image.new("L", (n, n), 0)
        bd = ImageDraw.Draw(blobs)
        for _ in range(28):
            cx, cy, r = random.uniform(.2, .8) * n, random.uniform(.2, .8) * n, random.uniform(.08, .2) * n
            bd.ellipse([cx - r, cy - r, cx + r, cy + r], fill=255)
        blobs = blobs.filter(ImageFilter.GaussianBlur(6))
        a = img.getchannel("A")
        a = Image.composite(a, Image.new("L", (n, n), 0), blobs)
        img.putalpha(a.point(lambda v: int(min(255, v * 1.3))))
    img.save(os.path.join(OUT, name + ".png"))


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    for g in ["helm", "reactor", "engine", "shield", "laser", "cannon", "rocket", "pd", "medbay", "clone", "pod",
              "o2", "o2_2", "o2_1", "o2_0", "scanner", "control", "extinguisher", "hatch", "cargo", "jump", "gear", "wrench", "flame", "crack"]:
        save(glyph(g), "icon_" + g)
    save(disc(), "disc")
    soft("soft_glow")
    soft("smoke_puff", noise=1.0, seed=3)
    print("ok")


def floor_plate(path, seed=7):
    """Grey deck plating for room floors: 2x2 plates, seams, rivets, wear."""
    random.seed(seed)
    n = 256
    img = Image.new("RGB", (n, n), (150, 152, 156))
    d = ImageDraw.Draw(img)
    for _ in range(2200):   # fine grain
        x, y = random.randrange(n), random.randrange(n)
        v = random.randint(-14, 14)
        d.point((x, y), fill=(150 + v, 152 + v, 156 + v))
    for k in (0, n // 2):
        d.line([(k, 0), (k, n)], fill=(70, 72, 78), width=4)
        d.line([(0, k), (n, k)], fill=(70, 72, 78), width=4)
        d.line([(k + 3, 0), (k + 3, n)], fill=(185, 187, 192), width=1)
        d.line([(0, k + 3), (n, k + 3)], fill=(185, 187, 192), width=1)
    for px in (0, n // 2):
        for py in (0, n // 2):
            for rx, ry in ((14, 14), (n // 2 - 14, 14), (14, n // 2 - 14), (n // 2 - 14, n // 2 - 14)):
                cx, cy = px + rx, py + ry
                d.ellipse([cx - 4, cy - 4, cx + 4, cy + 4], fill=(110, 112, 118))
                d.ellipse([cx - 2, cy - 3, cx + 2, cy + 1], fill=(190, 192, 196))
    # diamond tread on one plate
    for y in range(n // 2 + 12, n - 10, 14):
        for x in range(n // 2 + 12, n - 10, 14):
            d.line([(x, y), (x + 7, y + 5)], fill=(120, 122, 128), width=2)
    img = img.filter(ImageFilter.GaussianBlur(0.6))
    img.save(path)


def corridor_plate(path):
    n = 256
    img = Image.new("RGB", (n, n), (95, 97, 102))
    d = ImageDraw.Draw(img)
    for y in range(0, n, 16):   # grating
        d.line([(0, y), (n, y)], fill=(60, 62, 66), width=5)
    for x in (0, n - 4):
        d.rectangle([x, 0, x + 4, n], fill=(55, 57, 61))
    img.save(path)


if __name__ == "__main__":
    tdir = os.path.join(os.path.dirname(__file__), "..", "assets", "textures", "interior")
    os.makedirs(tdir, exist_ok=True)
    floor_plate(os.path.join(tdir, "floor_plate.png"))
    corridor_plate(os.path.join(tdir, "corridor_grate.png"))
