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
        if pts:
            first = xy(pts[0])
            cx = sum(q[0] for q in first) / len(first)
            cy = sum(q[1] for q in first) / len(first)
            # Keep every ring inside when they fit, else centre on the first.
            allq = [q for p in pts for q in xy(p)]
            xs = [q[0] for q in allq]
            ys = [q[1] for q in allq]
            if max(xs) - min(xs) < cw * 0.8 and max(ys) - min(ys) < ch * 0.8:
                cx, cy = (max(xs) + min(xs)) / 2, (max(ys) + min(ys)) / 2
        else:
            cx, cy = W / 2, H / 2
        x0 = int(min(max(cx - cw / 2, 0), W - cw))
        y0 = int(min(max(cy - ch / 2, 0), H - ch))
        crop = im.crop((x0, y0, x0 + cw, y0 + ch))
        d = ImageDraw.Draw(crop)
        for p in pts[:2]:
            if isinstance(p, dict):
                path(d, p, x0, y0)
            else:
                ring(d, p, x0, y0)
        if scale != 1.0:
            crop = crop.resize((out_w, out_h), Image.LANCZOS)
        crop.save(os.path.join(dst, f), optimize=True)
        print("sheet picture %s: crop %dx%d at %d,%d, %d ring(s)" % (f, cw, ch, x0, y0, min(len(pts), 2)))


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
