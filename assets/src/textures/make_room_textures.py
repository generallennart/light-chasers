"""Room surface textures for ship interiors (crew thread, rooms-allin).

All original, made from noise here. Writes assets/textures/rooms/:
  deck.png / deck_n.png      room floor detail, one 2 m tile: fine tread,
                             scuffs, grime toward the edges (albedo is a
                             near-white multiplier; the material tints it)
  wall.png / wall_n.png      inner wall: panel seams, a rail, small vents
  lid.png / lid_n.png        top of hull/armour blocks seen from above:
                             greebled plating, darker
  ao_edge.png                soft dark falloff for contact shadows (alpha)
Run: python3 assets/src/textures/make_room_textures.py
"""
import os
import sys
import numpy as np
from PIL import Image

OUT = os.path.abspath(os.path.join(os.path.dirname(__file__), "../../textures/rooms"))
rng = np.random.default_rng(7)


def noise(n, scale, octaves=4, seed=0):
    r = np.random.default_rng(seed)
    out = np.zeros((n, n))
    amp = 1.0
    tot = 0.0
    for o in range(octaves):
        s = max(2, int(n / scale * 2 ** o))
        g = r.random((s + 1, s + 1))
        g[-1, :] = g[0, :]
        g[:, -1] = g[:, 0]
        xs = np.linspace(0, s, n, endpoint=False)
        i = xs.astype(int)
        f = xs - i
        f = f * f * (3 - 2 * f)
        a = g[i][:, i]
        b = g[i + 1][:, i]
        c = g[i][:, i + 1]
        d = g[i + 1][:, i + 1]
        fy = f[:, None]
        fx = f[None, :]
        v = (a * (1 - fy) + b * fy) * (1 - fx) + (c * (1 - fy) + d * fy) * fx
        out += v * amp
        tot += amp
        amp *= 0.5
    return out / tot


def normal_from_height(h, strength):
    gy, gx = np.gradient(h)
    nx = -gx * strength
    ny = -gy * strength
    nz = np.ones_like(h)
    l = np.sqrt(nx * nx + ny * ny + nz * nz)
    rgb = np.stack([nx / l, ny / l, nz / l], -1) * 0.5 + 0.5
    return Image.fromarray((rgb * 255).astype(np.uint8))


def save(name, arr):
    arr = np.clip(arr, 0, 1)
    if arr.ndim == 2:
        Image.fromarray((arr * 255).astype(np.uint8), "L").convert("RGB").save(os.path.join(OUT, name))
    else:
        Image.fromarray((arr * 255).astype(np.uint8)).save(os.path.join(OUT, name))


def rect(h, x0, y0, x1, y1, v):
    h[y0:y1, x0:x1] = v


def deck(n=512):
    # One tile; the plate seams are geometry, so this is surface only.
    y, x = np.mgrid[0:n, 0:n] / n
    h = np.zeros((n, n))
    # Diamond tread, very fine, low: reads as "deck plate" up close only.
    k = 40
    u = (x + y) * k
    v = (x - y) * k
    tread = (np.abs(((u % 1) - 0.5)) < 0.12) & (np.abs(((v % 1) - 0.5)) < 0.32)
    tread |= (np.abs(((v % 1) - 0.5)) < 0.12) & (np.abs(((u % 1) - 0.5)) < 0.32)
    h += tread * 0.35
    n1 = noise(n, 64, 5, 1)
    n2 = noise(n, 16, 3, 2)
    # Grime gathers toward the plate edges (4 plates per tile).
    px = np.abs(((x * 2) % 1) - 0.5) * 2
    py = np.abs(((y * 2) % 1) - 0.5) * 2
    edge = np.clip((np.maximum(px, py) - 0.7) / 0.3, 0, 1) ** 2
    alb = 0.9 - 0.10 * n1 - 0.06 * edge * (0.6 + 0.8 * n2) - 0.04 * tread
    # Sparse scuffs (lighter streaks).
    for _ in range(14):
        cx, cy = rng.random(2)
        ang = rng.random() * np.pi
        dx, dy = np.cos(ang), np.sin(ang)
        d = np.abs((x - cx) * dy - (y - cy) * dx)
        t = (x - cx) * dx + (y - cy) * dy
        m = (d < 0.003) & (np.abs(t) < rng.random() * 0.08 + 0.02)
        alb[m] += 0.05
    save("deck.png", alb)
    normal_from_height(h * 0.6 + n2 * 0.4, 4.0).save(os.path.join(OUT, "deck_n.png"))


def wall(n=512):
    # 2 m wide x 1.5 m tall panel mapped on the whole wall face.
    y, x = np.mgrid[0:n, 0:n] / n
    h = np.full((n, n), 0.5)
    alb = np.full((n, n), 0.8)
    # Two panels with a seam in the middle and at the edges.
    for sx in (0.0, 0.5, 1.0):
        m = np.abs(x - sx) < 0.006
        h[m] = 0.1
        alb[m] = 0.45
    # Horizontal rail at 60% height.
    m = np.abs(y - 0.42) < 0.018
    h[m] = 0.9
    alb[m] = 0.62
    m = np.abs(y - 0.42 + 0.022) < 0.004
    alb[m] = 0.4
    # Kick zone: darker, scuffed.
    kick = y > 0.82
    alb[kick] *= 0.78
    # Vent slots on alternating panels.
    for cx in (0.25,):
        for k in range(6):
            yy = 0.58 + k * 0.03
            m = (np.abs(x - cx) < 0.09) & (np.abs(y - yy) < 0.006)
            h[m] = 0.15
            alb[m] = 0.3
    # Small label plate on the other panel.
    m = (np.abs(x - 0.75) < 0.05) & (np.abs(y - 0.24) < 0.03)
    alb[m] = 0.55
    n1 = noise(n, 48, 5, 3)
    alb = alb - 0.08 * n1 - 0.05 * (y ** 3)
    save("wall.png", alb)
    normal_from_height(h + n1 * 0.05, 6.0).save(os.path.join(OUT, "wall_n.png"))


def lid(n=512):
    # Top of a hull / armour block: plates of mixed size, bolts, a vent.
    y, x = np.mgrid[0:n, 0:n] / n
    h = np.full((n, n), 0.5)
    alb = np.full((n, n), 0.7)
    cuts = [(0, 0, 0.62, 0.38), (0.62, 0, 1, 0.55), (0, 0.38, 0.38, 1), (0.38, 0.38, 0.62, 0.7), (0.38, 0.7, 0.62, 1), (0.62, 0.55, 1, 1)]
    for (x0, y0, x1, y1) in cuts:
        inner = (x > x0 + 0.01) & (x < x1 - 0.01) & (y > y0 + 0.01) & (y < y1 - 0.01)
        shade = 0.62 + rng.random() * 0.14
        alb[inner] = shade
        h[inner] = 0.6
        for (bx, by) in ((x0 + 0.035, y0 + 0.035), (x1 - 0.035, y0 + 0.035), (x0 + 0.035, y1 - 0.035), (x1 - 0.035, y1 - 0.035)):
            m = (x - bx) ** 2 + (y - by) ** 2 < 0.008 ** 2
            h[m] = 0.85
            alb[m] = 0.82
    # Vent grille.
    for k in range(7):
        m = (np.abs(x - 0.5) < 0.07) & (np.abs(y - (0.44 + k * 0.034)) < 0.007)
        h[m] = 0.3
        alb[m] = 0.3
    n1 = noise(n, 40, 5, 4)
    alb = alb - 0.1 * n1
    save("lid.png", alb)
    normal_from_height(h + n1 * 0.05, 6.0).save(os.path.join(OUT, "lid_n.png"))


def ao_edge(n=256):
    # Alpha falloff across the strip: dark at v=0 (the wall), clear at v=1.
    y, x = np.mgrid[0:n, 0:n] / n
    a = (1.0 - y) ** 2.2
    img = np.zeros((n, n, 4))
    img[..., 3] = a
    Image.fromarray((img * 255).astype(np.uint8), "RGBA").save(os.path.join(OUT, "ao_edge.png"))


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    deck()
    wall()
    lid()
    ao_edge()
    print("wrote", OUT)


def wear_textures(out):
    """scuff.png: a worn walking path (white, alpha = wear; tinted dark in
    game), hazard.png: diagonal yellow / black stripes (tiles along u)."""
    import numpy as np
    from PIL import Image
    rng = np.random.default_rng(7)
    w, h = 256, 64
    v = np.linspace(-1, 1, h)[:, None]
    across = np.clip(1 - np.abs(v) ** 1.6, 0, 1)
    streak = rng.random((h, w))
    for _ in range(3):   # smear along the path
        streak = (streak + np.roll(streak, 1, 1) + np.roll(streak, -1, 1) + np.roll(streak, 2, 1)) / 4
    blot = rng.random((h // 8, w // 16))
    blot = np.kron(blot, np.ones((8, 16)))
    a = across * (0.35 + 0.65 * streak) * (0.55 + 0.45 * blot)
    a = np.clip(a * 1.2, 0, 1)
    img = np.zeros((h, w, 4), np.uint8)
    img[..., :3] = 255
    img[..., 3] = (a * 255).astype(np.uint8)
    Image.fromarray(img, "RGBA").save(f"{out}/scuff.png")
    hw, hh = 64, 16
    x = np.arange(hw)[None, :]
    y = np.arange(hh)[:, None]
    band = ((x + y) // 8) % 2
    col = np.where(band[..., None] == 0, np.array([216, 168, 26]), np.array([26, 26, 30]))
    wear = rng.random((hh, hw))[..., None]
    col = (col * (0.85 + 0.15 * wear)).astype(np.uint8)
    Image.fromarray(col.astype(np.uint8), "RGB").save(f"{out}/hazard.png")


if __name__ == "__main__" and "--wear" in sys.argv:
    wear_textures(os.path.join(os.path.dirname(__file__), "../../textures/rooms"))
