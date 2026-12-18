#!/usr/bin/env python3
"""Sheet pictures (vision 2026-12-18): crop each drill still tight on what
its card is about, at near-real size (a third of the screen at most), and
bake in one or two callout rings on a dark plate.

Usage: sheet_crop.py SRC_DIR DST_DIR
SRC_DIR holds <step>.png from --sheet-shots and, for steps with a
sheet_focus, <step>.json: {"size": [w, h], "points": [[x, y, r], ...]}.
The first point is the crop centre; every point gets a ring. Without a json
the whole frame is kept (scaled to 800x450)."""
import json, os, sys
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
        pts = json.load(open(meta)).get("points", [])
        cw = round(W * CROP_FRAC)
        ch = round(cw * 9 / 16)
        if pts:
            cx, cy = pts[0][0], pts[0][1]
            # Keep every ring inside when they fit, else centre on the first.
            xs = [p[0] for p in pts]
            ys = [p[1] for p in pts]
            if max(xs) - min(xs) < cw * 0.8 and max(ys) - min(ys) < ch * 0.8:
                cx, cy = (max(xs) + min(xs)) / 2, (max(ys) + min(ys)) / 2
        else:
            cx, cy = W / 2, H / 2
        x0 = int(min(max(cx - cw / 2, 0), W - cw))
        y0 = int(min(max(cy - ch / 2, 0), H - ch))
        crop = im.crop((x0, y0, x0 + cw, y0 + ch))
        d = ImageDraw.Draw(crop)
        for p in pts[:2]:
            ring(d, p, x0, y0)
        crop.save(os.path.join(dst, f), optimize=True)
        print("sheet picture %s: crop %dx%d at %d,%d, %d ring(s)" % (f, cw, ch, x0, y0, min(len(pts), 2)))


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
