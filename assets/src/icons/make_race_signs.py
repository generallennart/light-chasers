"""Eight flat race signs for HUD's crew chips: head and shoulders from the
front, white on nothing, 64 x 64 (vision passed the figures they come from).
Gaps are at least 6 px wide so they survive at 16 px.
    python3 -I assets/src/icons/make_race_signs.py assets/icons/races"""
import sys
from PIL import Image, ImageDraw
K = 8  # drawn eight times as big

class Sign:
    def __init__(s): s.im = Image.new("L", (64 * K, 64 * K), 0); s.d = ImageDraw.Draw(s.im)
    def poly(s, pts, on=1): s.d.polygon([(x * K, y * K) for x, y in pts], fill=255 * on)
    def oval(s, x, y, rx, ry, on=1): s.d.ellipse([(x - rx) * K, (y - ry) * K, (x + rx) * K, (y + ry) * K], fill=255 * on)
    def box(s, x0, y0, x1, y1, r=0, on=1): s.d.rounded_rectangle([x0 * K, y0 * K, x1 * K, y1 * K], r * K, fill=255 * on)
    def line(s, a, b, w, on=1):
        s.d.line([a[0] * K, a[1] * K, b[0] * K, b[1] * K], fill=255 * on, width=int(w * K))
        for p in (a, b): s.oval(p[0], p[1], w / 2, w / 2, on)
    def both(s, f):
        for m in (lambda x: x, lambda x: 64 - x): f(m)

def human(s):   # a big round helmet, wide visor
    s.oval(32, 23, 22, 22); s.box(18, 17, 46, 31, 7, 0)
    s.box(6, 49, 58, 80, 12)
def engi(s):    # a flat wide box on a thin neck, a bar for shoulders
    s.box(6, 4, 58, 28, 3); s.box(14, 12, 50, 20, 1, 0); s.box(28, 28, 36, 46)
    s.box(10, 44, 54, 53, 1); s.box(28, 53, 36, 64)
def mantis(s):  # a wedge with two big eyes, feelers, elbows high on both sides
    s.poly([(12, 14), (52, 14), (36, 48), (28, 48)])
    s.both(lambda m: (s.oval(m(13), 21, 11, 12), s.oval(m(13), 21, 4.5, 5.5, 0), s.line((m(25), 14), (m(20), 3), 5),
        s.line((m(5), 42), (m(20), 61), 7)))
    s.poly([(24, 64), (27, 53), (37, 53), (40, 64)])
def zoltan(s):  # tall and narrow, a line of light, the ring begins below
    s.oval(32, 23, 13, 23); s.box(28.5, 7, 35.5, 36, 3, 0); s.oval(32, 73, 27, 25); s.oval(32, 73, 15, 14, 0)
def slug(s):    # two eye stalks, a soft body
    s.both(lambda m: (s.line((m(24), 34), (m(14), 10), 8), s.oval(m(13), 10, 10, 10), s.oval(m(13), 10, 3.6, 3.6, 0)))
    s.oval(32, 40, 15, 13); s.oval(32, 68, 25, 19)
def lanius(s):  # crest, long beak pointing down, plates standing apart
    s.poly([(32, 0), (44, 20), (32, 52), (20, 20)]); s.poly([(32, 11), (36, 21), (28, 21)], 0)
    s.both(lambda m: (s.poly([(m(2), 24), (m(16), 30), (m(24), 50), (m(8), 44)]), s.poly([(m(4), 51), (m(22), 56), (m(24), 64), (m(6), 64)])))
def rock(s):    # a small block sunk between square shoulders
    s.box(18, 8, 46, 40, 3); s.box(23, 18, 41, 25, 1, 0); s.box(2, 24, 62, 64, 4)
    s.box(12, 24, 18, 40, 0, 0); s.box(46, 24, 52, 40, 0, 0); s.box(12, 34, 52, 40, 0, 0)
def crystal(s): # an open crown of spikes, the head between
    s.both(lambda m: (s.poly([(m(0), 22), (m(19), 40), (m(10), 50)]), s.poly([(m(8), 3), (m(25), 34), (m(14), 40)])))
    s.poly([(32, 12), (41, 24), (39, 42), (25, 42), (23, 24)]); s.poly([(4, 64), (14, 46), (50, 46), (60, 64)])

if __name__ == "__main__":
    for f in (human, engi, mantis, zoltan, slug, lanius, rock, crystal):
        s = Sign(); f(s)
        a = s.im.resize((64, 64), Image.LANCZOS)
        out = Image.new("RGBA", (64, 64), (255, 255, 255, 0)); out.putalpha(a)
        out.save("%s/%s.png" % (sys.argv[1], f.__name__))
