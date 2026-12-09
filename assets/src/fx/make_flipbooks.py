"""Explosion and smoke flipbooks (8x8 frames) by raymarching a noisy volume.

Writes assets/textures/fx/explosion_8x8.png and smoke_8x8.png, RGBA with
PREMULTIPLIED alpha: rgb = light the volume gives off or reflects, a = how
much it hides what is behind. Original, script-made (see assets/LICENSES.md).
Run: python assets/src/fx/make_flipbooks.py   (numpy, scipy, pillow)
"""
import numpy as np
from scipy.ndimage import map_coordinates
from PIL import Image

N = 8            # 8x8 frames
PX = 192         # pixels per frame (1536 px sheet)
STEPS = 64
rng = np.random.default_rng(7)
GRID = rng.random((48, 48, 48)).astype(np.float32)


def noise(p):
    # p: (3, n) in lattice units; trilinear value noise, wraps.
    return map_coordinates(GRID, p, order=1, mode="grid-wrap")


def fbm(p, oct=5):
    v = np.zeros(p.shape[1], np.float32)
    a, f = 0.5, 1.0
    for _ in range(oct):
        v += a * noise(p * f)
        a *= 0.5
        f *= 2.03
    return v


def rays():
    y, x = np.mgrid[0:PX, 0:PX].astype(np.float32)
    u = (x + 0.5) / PX * 2 - 1
    v = 1 - (y + 0.5) / PX * 2
    return u.ravel(), v.ravel()


def ramp_fire(t):
    # temperature 0..1 -> emitted colour (white-hot, yellow, orange, deep red)
    keys = np.array([0.0, 0.25, 0.5, 0.75, 1.0])
    cols = np.array([[0.0, 0.0, 0.0], [0.45, 0.06, 0.01], [1.0, 0.35, 0.05], [1.0, 0.75, 0.3], [1.0, 0.97, 0.85]])
    return np.stack([np.interp(t, keys, cols[:, c]) for c in range(3)], 1)


def blobs(kind):
    """Sub-spheres (lobes) that make the silhouette irregular: (centre dir,
    distance at end, radius share, speed)."""
    r = np.random.default_rng(11 if kind == "explosion" else 23)
    out = [(np.zeros(3), 0.0, 0.62, 1.0)]
    for _ in range(9 if kind == "explosion" else 6):
        d = r.normal(size=3)
        d /= np.linalg.norm(d)
        out.append((d, r.uniform(0.3, 0.55), r.uniform(0.28, 0.45), r.uniform(0.7, 1.3)))
    return out


def render(kind):
    u, v = rays()
    n = u.size
    zs = np.linspace(-1, 1, STEPS).astype(np.float32)
    dz = zs[1] - zs[0]
    sheet = np.zeros((N * PX, N * PX, 4), np.float32)
    light = np.array([0.45, 0.75, 0.5], np.float32)
    light /= np.linalg.norm(light)
    lobes = blobs(kind)

    def field(p, t, grow, oct=5):
        warp = np.stack([fbm(p * 2.0 + 5.0 + t, 3), fbm(p * 2.0 + 9.0 - t, 3), fbm(p * 2.0 + 13.0, 3)]) - 0.5
        q = p + warp * 0.35
        d = fbm((q * 3.0 + 3.0 + np.array([[0], [-1.5 * t], [0.6 * t]], np.float32)) * 1.6, oct)
        best = np.full(p.shape[1], -9.0, np.float32)
        for c, dist, rad, spd in lobes:
            cc = (c * dist * min(1.0, grow * spd)).astype(np.float32)[:, None]
            rr = np.linalg.norm(q - cc, axis=0)
            best = np.maximum(best, rad * grow * 0.95 * (0.65 + 0.7 * d) - rr)
        return best, d

    for fi in range(N * N):
        t = fi / (N * N - 1)
        if kind == "explosion":
            grow = 0.35 + 0.75 * (1 - (1 - t) ** 3)
            heat_t = max(0.0, 1.0 - t * 1.5) ** 0.8
            dens_k = 14.0
            fade = 1.0 if t < 0.65 else max(0.0, 1 - (t - 0.65) / 0.35) ** 1.5
        else:
            grow = 0.75 + 0.35 * t
            heat_t = 0.0
            dens_k = 7.0
            fade = np.sin(np.pi * min(1.0, 0.08 + t * 1.05)) ** 0.7
        T = np.ones(n, np.float32)
        C = np.zeros((n, 3), np.float32)
        for z in zs:
            p = np.stack([u, v, np.full(n, z, np.float32)])
            shell, d = field(p, t, grow)
            dens = np.clip(shell * dens_k, 0, None) * fade * np.clip(d * 1.8 - 0.35, 0.05, 1.5)
            if not (dens > 1e-3).any():
                continue
            a = 1 - np.exp(-dens * dz * 7.0)
            core = np.clip(shell / (0.35 * grow), 0, 1)       # 1 deep inside
            heat = np.clip(heat_t * (core * 1.4 + (d - 0.45) * 1.2), 0, 1)
            emit = ramp_fire(heat) * (2.6 * heat[:, None] ** 1.3)
            sh = np.ones(n, np.float32)
            for k in (0.1, 0.25):
                sl, dl = field(p + light[:, None] * k, t, grow, 3)
                sh *= np.exp(-np.clip(sl * dens_k, 0, None) * 1.1)
            amb = 0.10 if kind == "explosion" else 0.12
            smoke = (amb + 0.55 * sh)[:, None] * np.array([1.0, 0.95, 0.9], np.float32) * (0.75 + 0.5 * d[:, None])
            col = smoke * (1 - np.clip(heat * 2.2, 0, 1))[:, None] + emit
            C += (T * a)[:, None] * col
            T *= 1 - a
        rgba = np.concatenate([C, (1 - T)[:, None]], 1).reshape(PX, PX, 4)
        gy, gx = divmod(fi, N)
        sheet[gy * PX:(gy + 1) * PX, gx * PX:(gx + 1) * PX] = rgba
    sheet = np.clip(sheet, 0, 1)
    img = Image.fromarray((sheet * 255 + 0.5).astype(np.uint8), "RGBA")
    img.save(f"assets/textures/fx/{kind}_8x8.png")
    print("saved", kind)


if __name__ == "__main__":
    render("explosion")
    render("smoke")
