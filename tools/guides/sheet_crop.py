#!/usr/bin/env python3
"""Sheet pictures (vision 2026-12-18): crop each drill still tight on what
its card is about, at near-real size (a third of the screen at most), and
bake in one or two callout rings on a dark plate.

Usage: sheet_crop.py SRC_DIR DST_DIR
SRC_DIR holds <step>.png from --sheet-shots and, for steps with a
sheet_focus, <step>.json: {"size": [w, h], "points": [[x, y, r], ...]}.
The first point is the crop centre; every point gets a ring. Without a json
the whole frame is kept (scaled to 800x450)."""
import json
import math, os, sys
from PIL import Image, ImageDraw

CROP_FRAC = 1.0 / 3.0      # crop width as a share of the frame width
RING = (240, 228, 66)      # f0e442, the look-here yellow
PLATE = (0, 0, 0)


def ring(d, p, x0, y0):
    """A callout: a ring round a point, or a box round a panel, yellow on a
    dark plate (a wider black stroke under it)."""
    x, y = p[0] - x0, p[1] - y0
    if len(p) >= 3 and p[2] < 0:
        return   # crop target only, no callout
    if len(p) >= 5 and p[2] == 0:
        w, h = p[3] / 2, p[4] / 2
        for wd, col in ((8, PLATE), (3, RING)):
            d.rounded_rectangle((x - w, y - h, x + w, y + h), radius=6, outline=col, width=wd)
        return
    r = p[2]
    for wd, col in ((8, PLATE), (3, RING)):
        d.ellipse((x - r, y - r, x + r, y + r), outline=col, width=wd)


def path(d, p, x0, y0):
    """A drawn path (an orbit round a target): dashed, arrow at the end,
    yellow over a dark under-stroke like every callout."""
    pts = [(x - x0, y - y0) for x, y in p["path"]]
    for wd, col in ((8, PLATE), (3, RING)):
        for k in range(0, len(pts) - 1, 2):   # every other segment: dashed
            d.line((pts[k], pts[k + 1]), fill=col, width=wd)
        (ax, ay), (bx, by) = pts[-2], pts[-1]
        ang = math.atan2(by - ay, bx - ax)
        size = 16 if wd == 3 else 20
        tip = (bx, by)
        l = (bx - size * math.cos(ang - 0.5), by - size * math.sin(ang - 0.5))
        r = (bx - size * math.cos(ang + 0.5), by - size * math.sin(ang + 0.5))
        d.polygon((tip, l, r), fill=col)


def xy(p):
    """Every screen point a callout covers (a path: all its points)."""
    if isinstance(p, dict):
        return p["path"]
    return [(p[0], p[1])]


def extent(p):
    """The screen box a callout needs: [x0, y0, x1, y1]."""
    if isinstance(p, dict):
        xs = [q[0] for q in p["path"]]
        ys = [q[1] for q in p["path"]]
        return [min(xs) - 14, min(ys) - 14, max(xs) + 14, max(ys) + 14]
    if len(p) >= 5:
        return [p[0] - p[3] / 2 - 6, p[1] - p[4] / 2 - 6, p[0] + p[3] / 2 + 6, p[1] + p[4] / 2 + 6]
    r = abs(p[2]) if len(p) >= 3 and p[2] != 0 else 20
    return [p[0] - r - 8, p[1] - r - 8, p[0] + r + 8, p[1] + r + 8]


def drawn(im, a):
    """A recorded HUD rect that shows anything at all (a hidden row can leave
    a stale record): some bright pixels inside it."""
    W, H = im.size
    box = (max(0, int(a[0])), max(0, int(a[1])), min(W, int(a[0] + a[2])), min(H, int(a[1] + a[3])))
    if box[2] - box[0] < 2 or box[3] - box[1] < 2:
        return False
    g = im.crop(box).convert("L")
    hist = g.histogram()
    bright = sum(hist[150:])
    return bright > 0.01 * (box[2] - box[0]) * (box[3] - box[1])


def crosses(cx, cy, r, a):
    """The ring's line runs through the rect a (a label under the ring)."""
    nx = min(max(cx, a[0]), a[0] + a[2]); ny = min(max(cy, a[1]), a[1] + a[3])
    near = math.hypot(cx - nx, cy - ny)
    far = max(math.hypot(cx - x, cy - y) for x in (a[0], a[0] + a[2]) for y in (a[1], a[1] + a[3]))
    return near < r + 4 and far > r - 4


def fit_ring(p, avoid):
    """Vision: a callout never lies over a label. Shrink a ring until it
    clears every label (down to 45 %); None = leave the ring out."""
    if isinstance(p, dict) or len(p) < 3 or p[2] <= 0 or len(p) >= 5:
        return p
    for k in (1.0, 0.85, 0.7, 0.55, 0.45):
        r = p[2] * k
        if not any(crosses(p[0], p[1], r, a) for a in avoid):
            return [p[0], p[1], r]
    return None


def cut_area(x0, y0, cw, ch, avoid):
    """HUD elements the crop would cut through (partly inside): their
    inside area. 0 = every element is whole or out (vision: no cut text)."""
    total = 0
    for a in avoid:
        ax0, ay0, ax1, ay1 = a[0], a[1], a[0] + a[2], a[1] + a[3]
        ix = min(ax1, x0 + cw) - max(ax0, x0)
        iy = min(ay1, y0 + ch) - max(ay0, y0)
        if ix <= 0 or iy <= 0:
            continue
        if ax0 >= x0 and ay0 >= y0 and ax1 <= x0 + cw and ay1 <= y0 + ch:
            continue
        total += ix * iy
    return total


def place(pts, avoid, W, H, cw, ch):
    """The crop holding every callout, cutting the fewest HUD elements,
    nearest the callouts' centre; it may grow up to 1.4x to stop a cut."""
    if not pts:
        return int((W - cw) / 2), int((H - ch) / 2), cw, ch, 0
    ex = [extent(p) for p in pts]
    bx0 = min(e[0] for e in ex); by0 = min(e[1] for e in ex)
    bx1 = max(e[2] for e in ex); by1 = max(e[3] for e in ex)
    cx, cy = (bx0 + bx1) / 2, (by0 + by1) / 2
    best = None
    for grow in (1.0, 1.1, 1.2, 1.3, 1.4):
        w, h = round(cw * grow), round(ch * grow)
        if w > W or h > H:
            break
        xs = range(int(max(0, bx1 - w)), int(min(W - w, bx0)) + 1, 4) if bx1 - bx0 <= w else [int(min(max(cx - w / 2, 0), W - w))]
        ys = range(int(max(0, by1 - h)), int(min(H - h, by0)) + 1, 4) if by1 - by0 <= h else [int(min(max(cy - h / 2, 0), H - h))]
        for x in xs:
            for y in ys:
                c = cut_area(x, y, w, h, avoid)
                d = abs(x + w / 2 - cx) + abs(y + h / 2 - cy)
                key = (c, grow, d)
                if best is None or key < best[0]:
                    best = (key, x, y, w, h)
        if best and best[0][0] == 0:
            break
    if best is None:   # the crop is bigger than the frame: whole frame
        return 0, 0, min(cw, W), min(ch, H), 0
    (c, _, _), x, y, w, h = best
    return x, y, w, h, int(c)


def main(src, dst):
    os.makedirs(dst, exist_ok=True)
    for f in sorted(os.listdir(src)):
        if not f.endswith(".png"):
            continue
        im = Image.open(os.path.join(src, f)).convert("RGB")
        W, H = im.size
        meta = os.path.join(src, f[:-4] + ".json")
        if not os.path.exists(meta):
            im.resize((800, 450), Image.LANCZOS).save(os.path.join(dst, f), optimize=True)
            print("sheet picture (whole frame, no focus)", f)
            continue
        js = json.load(open(meta))
        pts = js.get("points", [])
        scale = float(js.get("scale", 1.0))
        out_w = round(W * CROP_FRAC)
        out_h = round(out_w * 9 / 16)
        cw = round(out_w * scale)
        ch = round(out_h * scale)
        avoid = [a for a in js.get("avoid", []) if drawn(im, a)]
        x0, y0, cw, ch, cut = place(pts, avoid, W, H, cw, ch)
        crop = im.crop((x0, y0, x0 + cw, y0 + ch))
        d = ImageDraw.Draw(crop)
        for p in pts[:2]:
            p = fit_ring(p, avoid)
            if p is None:
                print("  ring left out (it would lie over a label):", f)
                continue
            if isinstance(p, dict):
                path(d, p, x0, y0)
            else:
                ring(d, p, x0, y0)
        if scale != 1.0:
            crop = crop.resize((out_w, out_h), Image.LANCZOS)
        crop.save(os.path.join(dst, f), optimize=True)
        print("sheet picture %s: crop %dx%d at %d,%d, %d ring(s)%s" % (f, cw, ch, x0, y0, min(len(pts), 2),
              "" if cut == 0 else "  CUTS HUD (%d px2): check it" % cut))


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
