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


def glyph(name, ringed=True):
    img = canvas()
    d = ImageDraw.Draw(img)
    if ringed:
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
    elif name == "gun_desk":      # its desk from above, a gun's cross on it
        c = [(.36, .24), (.64, .24), (.76, .36), (.76, .64), (.64, .76), (.36, .76), (.24, .64), (.24, .36)]
        line(d, c + c[:2], .055)
        circ(d, .5, .5, .1, fill=None, outline=W, width=int(.04 * S))
        for p, q in (((.5, .32), (.5, .43)), ((.5, .57), (.5, .68)), ((.32, .5), (.43, .5)), ((.57, .5), (.68, .5))):
            line(d, [p, q], .04)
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
    elif name == "vault":         # the Core's crystal between two claws
        poly(d, [(.5, .19), (.63, .43), (.63, .53), (.5, .72), (.37, .53), (.37, .43)])
        poly(d, [(.5, .24), (.525, .44), (.5, .66), (.475, .44)], fill=(0, 0, 0, 0))
        line(d, [(.27, .46), (.27, .66), (.38, .78), (.62, .78), (.73, .66), (.73, .46)], .055)
    elif name == "jump":          # warp ring
        circ(d, .5, .5, .22, fill=None, outline=W, width=int(.06 * S))
        circ(d, .5, .5, .1, fill=None, outline=W, width=int(.035 * S))
        circ(d, .5, .5, .03)
    # --- rooms-allin r5: every room type its own symbol (vision) ---
    elif name == "teleporter":    # figure between thick dashed columns
        circ(d, .5, .32, .08)
        poly(d, [(.4, .44), (.6, .44), (.58, .68), (.42, .68)])
        rect(d, .28, .72, .72, .78, r=.02)
        for x in (.24, .76):
            for y in (.26, .48):
                rect(d, x - .05, y, x + .05, y + .14, r=.01)
    elif name == "emitter":       # beam emitter: block firing a straight beam
        rect(d, .24, .38, .44, .62, r=.03)
        rect(d, .44, .46, .78, .54)
        for y in (.36, .64):
            line(d, [(.5, y), (.74, y)], .02)
    elif name == "prism":         # solid triangle: one thick ray in, two out
        poly(d, [(.46, .24), (.68, .68), (.24, .68)])
        line(d, [(.12, .5), (.36, .5)], .07)
        line(d, [(.6, .46), (.86, .32)], .07)
        line(d, [(.62, .58), (.86, .7)], .07)
    elif name == "ward":          # plain hexagon outline (barrier)
        pts = [(.5 + .27 * math.cos(math.radians(a)), .5 + .27 * math.sin(math.radians(a))) for a in range(30, 390, 60)]
        hole = [(.5 + .19 * math.cos(math.radians(a)), .5 + .19 * math.sin(math.radians(a))) for a in range(30, 390, 60)]
        poly(d, pts)
        poly(d, hole, fill=(0, 0, 0, 0))
    elif name == "dock":          # docking ring: round, open in the middle
        circ(d, .5, .5, .2, fill=None, outline=W, width=int(.09 * S))
        for a in range(45, 360, 90):   # diagonal lugs: never the laser's cardinal ticks
            r = math.radians(a)
            rect(d, .5 + .27 * math.cos(r) - .04, .5 + .27 * math.sin(r) - .04, .5 + .27 * math.cos(r) + .04, .5 + .27 * math.sin(r) + .04)
    elif name == "yard":          # crane hook over a hull outline
        line(d, [(.3, .2), (.62, .2), (.62, .32)], .04)
        d.arc([.55 * S, .3 * S, .69 * S, .44 * S], 330, 210, fill=W, width=int(.035 * S))
        line(d, [(.24, .58), (.66, .58), (.78, .66), (.66, .74), (.24, .74), (.24, .58)], .045)
    elif name == "drones":        # one drone, front view: body, two arms, an eye
        d.ellipse([.3 * S, .36 * S, .7 * S, .62 * S], fill=W)
        circ(d, .5, .49, .06, fill=(0, 0, 0, 0))
        line(d, [(.34, .58), (.24, .74)], .05)
        line(d, [(.66, .58), (.76, .74)], .05)
        rect(d, .46, .26, .54, .36)
        rect(d, .36, .23, .64, .28, r=.02)
    elif name == "bay_mend":      # the four drone bays say the job: a spanner
        line(d, [(.36, .66), (.6, .42)], .12)
        circ(d, .64, .37, .145)
        circ(d, .34, .68, .085)
        poly(d, [(.60, .36), (.655, .41), (.83, .26), (.74, .17)], fill=(0, 0, 0, 0))
    elif name == "bay_watch":     # a boot: against boarders
        poly(d, [(.36, .22), (.56, .22), (.56, .5), (.70, .56), (.76, .62), (.76, .68), (.36, .68)])
        rect(d, .36, .72, .76, .78)
        rect(d, .33, .22, .59, .28)
    elif name == "bay_guard":     # a small shield
        poly(d, [(.5, .22), (.72, .3), (.70, .54), (.5, .78), (.30, .54), (.28, .3)])
        poly(d, [(.5, .32), (.63, .365), (.615, .51), (.5, .66)], fill=(0, 0, 0, 0))
    elif name == "bay_fight":     # a crosshair
        circ(d, .5, .5, .19, fill=None, outline=W, width=int(.055 * S))
        circ(d, .5, .5, .045)
        for x, y in ((0, -1), (0, 1), (-1, 0), (1, 0)):
            line(d, [(.5 + x * .13, .5 + y * .13), (.5 + x * .29, .5 + y * .29)], .055)
    elif name == "cloak":         # a ship from above: whole astern, stripes towards the bow
        poly(d, [(.5, .1), (.59, .27), (.63, .5), (.86, .69), (.86, .84), (.67, .78), (.61, .89), (.39, .89), (.33, .78), (.14, .84), (.14, .69), (.37, .5), (.41, .27)])
        for y, h in ((.49, .065), (.345, .075), (.2, .075)):
            rect(d, 0, y, 1, y + h, fill=(0, 0, 0, 0))
    elif name == "mines":         # a horned ball
        for a in range(0, 360, 45):
            r = math.radians(a)
            line(d, [(.5 + .2 * math.cos(r), .5 + .2 * math.sin(r)), (.5 + .33 * math.cos(r), .5 + .33 * math.sin(r))], .06)
            circ(d, .5 + .335 * math.cos(r), .5 + .335 * math.sin(r), .042)
        circ(d, .5, .5, .235)
        circ(d, .43, .43, .055, fill=(0, 0, 0, 0))
    elif name == "saw":           # a toothed disc with its hub open
        pts = []
        for k in range(9):        # slanted teeth: they say which way it turns
            for da, rr in ((0, .37), (6, .25)):
                r = math.radians(k * 40 + da * 1.0)
                pts.append((.5 + rr * math.cos(r), .5 + rr * math.sin(r)))
        poly(d, pts)
        circ(d, .5, .5, .1, fill=(0, 0, 0, 0))
    elif name == "grinder":       # a mouth: two jaws, their teeth facing each other
        for y, way in ((.17, 1), (.83, -1)):
            rect(d, .1, y - .07, .9, y + .07, r=.03)
            n = 3 if way > 0 else 2     # the lower teeth stand in the gaps of the upper
            for k in range(n):
                x = .5 + (k - (n - 1) / 2) * .27
                poly(d, [(x - .12, y + way * .06), (x + .12, y + way * .06), (x, y + way * .31)])
    elif name == "charge":        # battery with a bolt
        d.rounded_rectangle([.3 * S, .3 * S, .66 * S, .7 * S], radius=.03 * S, outline=W, width=int(.04 * S))
        rect(d, .66, .43, .72, .57)
        poly(d, [(.5, .34), (.4, .52), (.48, .52), (.44, .66), (.56, .46), (.48, .46)])
    elif name == "ram":           # the blow: a sharp solid prow, impact lines fanning
        poly(d, [(.16, .3), (.46, .3), (.66, .5), (.46, .7), (.16, .7)])
        for a in (-55, 0, 55):
            r = math.radians(a)
            line(d, [(.72 + .02 * math.cos(r), .5 + .02 * math.sin(r)), (.72 + .16 * math.cos(r), .5 + .16 * math.sin(r))], .055)
    elif name == "dock_spike":    # long diagonal spike through a small ring
        line(d, [(.18, .82), (.7, .3)], .07)
        poly(d, [(.62, .22), (.84, .16), (.78, .38)])
        circ(d, .42, .58, .12, fill=None, outline=W, width=int(.05 * S))
    elif name == "collector":     # bucket catching falling rocks
        poly(d, [(.28, .48), (.72, .48), (.64, .76), (.36, .76)])
        poly(d, [(.35, .53), (.65, .53), (.6, .71), (.4, .71)], fill=(0, 0, 0, 0))
        for x, y, r in ((.42, .3, .05), (.58, .24, .045), (.54, .4, .04)):
            circ(d, x, y, r)
    elif name == "refinery":      # funnel over a bar
        poly(d, [(.26, .26), (.74, .26), (.56, .5), (.56, .6), (.44, .6), (.44, .5)])
        rect(d, .3, .66, .7, .76, r=.02)
    elif name == "fabricator":    # press head over a hexagon
        rect(d, .3, .2, .7, .34, r=.02)
        rect(d, .46, .34, .54, .44)
        poly(d, [(.5 + .2 * math.cos(math.radians(a)), .64 + .2 * math.sin(math.radians(a))) for a in range(0, 360, 60)])
    elif name == "mining":        # a clear drill cone, two grooves, pointing sideways
        rect(d, .14, .36, .28, .64)
        poly(d, [(.28, .26), (.28, .74), (.84, .5)])
        for x in (.38, .52):
            d.line([(x * S, .3 * S), ((x + .07) * S, .7 * S)], fill=(0, 0, 0, 0), width=int(.035 * S))
    elif name == "seeder":        # spiral seed
        pts = [(.5 + (.02 + .012 * t) * math.cos(t * .5), .5 + (.02 + .012 * t) * math.sin(t * .5)) for t in range(0, 22)]
        line(d, pts, .04)
        circ(d, .5, .5, .04)
    elif name == "tractor":       # U magnet with pull lines
        d.arc([.24 * S, .24 * S, .6 * S, .6 * S], 90, 270, fill=W, width=int(.08 * S))
        rect(d, .42, .24, .56, .32)
        rect(d, .42, .52, .56, .6)
        for y in (.32, .42, .52):
            line(d, [(.62, y + .02), (.78, y + .02)], .025)
    elif name == "hook":          # grapple hook on a line
        line(d, [(.5, .2), (.5, .55)], .04)
        d.arc([.32 * S, .4 * S, .68 * S, .76 * S], 0, 180, fill=W, width=int(.06 * S))
        poly(d, [(.3, .58), (.38, .5), (.4, .6)])
        poly(d, [(.7, .58), (.62, .5), (.6, .6)])
    elif name == "ion":           # bolt cut out of a filled disc (never a naked bolt)
        circ(d, .5, .5, .27)
        poly(d, [(.56, .26), (.38, .54), (.49, .54), (.43, .76), (.64, .46), (.53, .46), (.6, .26)], fill=(0, 0, 0, 0))
    elif name == "emp":           # broken ring with a fat bolt in the middle
        d.arc([.22 * S, .22 * S, .78 * S, .78 * S], 40, 320, fill=W, width=int(.07 * S))
        poly(d, [(.56, .28), (.38, .54), (.49, .54), (.43, .74), (.64, .46), (.53, .46), (.6, .28)])
    elif name == "stunner":       # 8 thin equal rays round a small dot
        for a in range(0, 360, 45):
            r = math.radians(a + 22.5)
            line(d, [(.5 + .1 * math.cos(r), .5 + .1 * math.sin(r)), (.5 + .27 * math.cos(r), .5 + .27 * math.sin(r))], .03)
        circ(d, .5, .5, .05)
    elif name == "aperture":      # iris blades
        circ(d, .5, .5, .24, fill=None, outline=W, width=int(.04 * S))
        for a in range(0, 360, 60):
            r = math.radians(a)
            line(d, [(.5 + .22 * math.cos(r), .5 + .22 * math.sin(r)), (.5 + .1 * math.cos(r + 1.6), .5 + .1 * math.sin(r + 1.6))], .035)
    elif name == "firebomb":      # bomb with a flame
        circ(d, .46, .56, .17)
        rect(d, .52, .32, .6, .42)
        poly(d, [(.62, .2), (.7, .3), (.66, .36), (.6, .34), (.6, .28)])
    elif name == "breachbomb":    # the crack itself: a plate split apart
        poly(d, [(.22, .26), (.5, .26), (.44, .4), (.52, .5), (.42, .62), (.48, .74), (.22, .74)])
        poly(d, [(.58, .26), (.78, .26), (.78, .74), (.56, .74), (.5, .62), (.6, .5), (.52, .4)])
    elif name == "probe":         # probe body with one antenna
        rect(d, .36, .44, .64, .66, r=.04)
        line(d, [(.5, .44), (.5, .24)], .03)
        circ(d, .5, .23, .04)
        rect(d, .26, .5, .36, .6)
        rect(d, .64, .5, .74, .6)
    elif name == "probe2":        # probe with two antennae
        rect(d, .36, .44, .64, .66, r=.04)
        line(d, [(.44, .44), (.36, .24)], .03)
        line(d, [(.56, .44), (.64, .24)], .03)
        circ(d, .36, .23, .04)
        circ(d, .64, .23, .04)
    elif name == "booster":       # one chevron with a flame under it
        poly(d, [(.26, .26), (.5, .4), (.74, .26), (.74, .36), (.5, .5), (.26, .36)])
        poly(d, [(.5, .52), (.62, .66), (.58, .8), (.5, .74), (.42, .8), (.38, .66)])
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


def bare(name, pad=0.06):
    """Bar / card size (vision r5): the glyph without its ring, filling the
    tile (the tile frames it)."""
    img = glyph(name, ringed=False)
    box = img.getbbox()
    g = img.crop(box)
    side = max(g.size)
    sq = Image.new("RGBA", (side, side), (0, 0, 0, 0))
    sq.paste(g, ((side - g.size[0]) // 2, (side - g.size[1]) // 2))
    out = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    inner = int(S * (1 - 2 * pad))
    out.paste(sq.resize((inner, inner), Image.LANCZOS), (int(S * pad), int(S * pad)))
    return out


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


OLD_ROOMS = ["helm", "reactor", "engine", "shield", "laser", "cannon", "rocket", "pd", "medbay", "clone", "pod",
             "o2", "scanner", "control", "extinguisher", "hatch", "cargo", "jump", "vault"]
NEW_R5 = ["teleporter", "emitter", "prism", "ward", "dock", "yard", "drones", "charge", "ram", "dock_spike",
          "collector", "refinery", "mining", "seeder", "tractor", "hook", "ion", "emp", "stunner", "aperture",
          "firebomb", "breachbomb", "probe", "probe2", "booster", "fabricator"]
MELEE = ["cloak", "mines", "saw", "grinder"]
BAYS = ["bay_mend", "bay_watch", "bay_guard", "bay_fight"]
ALL_ROOMS = OLD_ROOMS + NEW_R5

if __name__ == "__main__":
    import sys
    os.makedirs(OUT, exist_ok=True)
    if "--bays" in sys.argv:   # only the drone bays' signs
        for g in BAYS:
            save(glyph(g), "icon_" + g)
            save(bare(g), "bare_" + g)
        sys.exit(0)
    if "--desk" in sys.argv:
        save(glyph("gun_desk"), "icon_gun_desk")
        save(bare("gun_desk"), "bare_gun_desk")
        sys.exit(0)
    if "--melee" in sys.argv:   # only these four
        for g in MELEE:
            save(glyph(g), "icon_" + g)
            save(bare(g), "bare_" + g)
        sys.exit(0)
    if "--r5" in sys.argv:   # only the r5 symbols (keeps the other icons and textures untouched)
        for g in NEW_R5:
            save(glyph(g), "icon_" + g)
        for g in ALL_ROOMS:
            save(bare(g), "bare_" + g)
        print("ok r5")
        sys.exit(0)
    for g in ["helm", "reactor", "engine", "shield", "laser", "cannon", "rocket", "pd", "medbay", "clone", "pod",
              "o2", "o2_2", "o2_1", "o2_0", "scanner", "control", "extinguisher", "hatch", "cargo", "jump", "vault", "gear"] + NEW_R5 + BAYS + MELEE + ["wrench", "flame", "crack"]:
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
