"""Tileable weathered-metal detail texture for ship parts (multiplied over the
part colour by StandardMaterial3D triplanar mapping, 1 tile = 1 ship cell).
R,G,B = same grey (albedo multiplier, mean ~0.93): soft blotches, grime, fine
scratches, panel seams at the tile edge and across the middle (1.5 m plates)
with rivets. Run: bvenv/bin/python make_grime.py OUT.png"""
import sys, numpy as np
from PIL import Image
N = 512
rng = np.random.default_rng(7)


def fbm(octaves=5, base=4):
    out = np.zeros((N, N))
    amp = 1.0
    for o in range(octaves):
        f = base * 2 ** o
        g = rng.random((f, f))
        # tileable bilinear upsample via wrap
        x = np.linspace(0, f, N, endpoint=False)
        i0 = np.floor(x).astype(int); t = x - i0; i1 = (i0 + 1) % f
        t = t * t * (3 - 2 * t)
        a = g[i0][:, i0] * (1 - t)[None, :] + g[i0][:, i1] * t[None, :]
        b = g[i1][:, i0] * (1 - t)[None, :] + g[i1][:, i1] * t[None, :]
        out += amp * (a * (1 - t)[:, None] + b * t[:, None])
        amp *= 0.5
    return (out - out.min()) / (out.max() - out.min())


v = np.ones((N, N))
blot = fbm(5, 3)
v *= 0.9 + 0.1 * blot                                  # broad tonal variation
grime = fbm(4, 8)
v *= 1.0 - 0.14 * np.clip((grime - 0.55) * 3, 0, 1)    # dirty patches
# scratches: short random lines, slightly bright
img = Image.fromarray(np.zeros((N, N), np.uint8))
from PIL import ImageDraw
d = ImageDraw.Draw(img)
for _ in range(140):
    x, y = rng.random(2) * N
    a = rng.normal(0.3, 0.6)
    l = rng.random() * 40 + 6
    d.line([x, y, x + np.cos(a) * l, y + np.sin(a) * l], fill=int(rng.random() * 90 + 40), width=1)
sc = np.asarray(img).astype(float) / 255
sc = np.maximum(sc, np.roll(sc, N // 2, 0))  # wrap-ish
v *= 1.0 + 0.1 * sc
# panel seams at the tile edge and the middle, with rivet rows
yy, xx = np.mgrid[0:N, 0:N]
for c in (0, N // 2):
    dx = np.minimum(np.abs(xx - c), N - np.abs(xx - c))
    dy = np.minimum(np.abs(yy - c), N - np.abs(yy - c))
    v *= 1.0 - 0.32 * np.exp(-(dx / 1.6) ** 2) - 0.32 * np.exp(-(dy / 1.6) ** 2)
    v *= 1.0 + 0.08 * np.exp(-((dx - 3) / 1.5) ** 2) + 0.08 * np.exp(-((dy - 3) / 1.5) ** 2)  # lit edge
for c in (0, N // 2):
    for k in range(16):
        p = k * N // 16 + N // 32
        for (rx, ry) in ((c + 9, p), (p, c + 9)):
            r2 = ((xx - rx) % N - 0) ** 2
            dd = np.sqrt(np.minimum(np.abs(xx - rx), N - np.abs(xx - rx)) ** 2 + np.minimum(np.abs(yy - ry), N - np.abs(yy - ry)) ** 2)
            v *= 1.0 - 0.18 * np.clip(1.0 - dd / 3.0, 0, 1)
v = np.clip(v, 0, 1)
print("mean", v.mean().round(3), "min", v.min().round(3))
Image.fromarray((v * 255).astype(np.uint8)).convert("RGB").save(sys.argv[1])
