"""The game's own mark: start picture and window icon. python3 assets/src/brand.py FONT.ttf
Font: Oxanium (SIL OFL 1.1), only its drawn letters are in the pictures."""
import sys, numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont
FONT = sys.argv[1]
BG = (5, 6, 10)

def comet(size, head, tail, width, col):
    """A chaser: a bright head and a tail that thins out and fades."""
    w, h = size
    y, x = np.mgrid[0:h, 0:w].astype(np.float32)
    d = np.array(tail, float) - np.array(head, float)
    ln = np.hypot(*d); d /= ln
    along = (x - head[0]) * d[0] + (y - head[1]) * d[1]
    off = np.abs(-(x - head[0]) * d[1] + (y - head[1]) * d[0])
    t = np.clip(along / ln, 0, 1)
    wid = width * (1 - t) ** 0.8 + 0.6
    core = np.exp(-(off / wid) ** 2) * (1 - t) ** 1.6 * (along >= 0)
    glow = np.exp(-(off / (wid * 4)) ** 2) * (1 - t) ** 2.4 * (along >= 0) * 0.35
    r = np.hypot(x - head[0], y - head[1])
    ball = np.exp(-(r / width) ** 2) + 0.4 * np.exp(-(r / (width * 4)) ** 2)
    white = np.clip(core * (1 - t * 1.4) + np.exp(-(r / width) ** 2), 0, 1)[..., None]
    a = np.clip(core + glow + ball, 0, 1.4)[..., None]
    return a * ((1 - white) * np.array(col, np.float32) + white * 255)

def ship(d, x, y, s, col):
    """The hull: a plain dart, nose up, that still reads at 16 pixels."""
    d.polygon([(x, y - s), (x + .62 * s, y + .72 * s), (x, y + .36 * s), (x - .62 * s, y + .72 * s)], fill=col)

# --- the start picture
W, H, S = 1600, 900, 2
im = np.zeros((H * S, W * S, 3), np.float32) + BG
rng = np.random.default_rng(7)
for _ in range(420):
    x, y, b = rng.integers(2, W * S - 3), rng.integers(2, H * S - 3), rng.random() ** 3
    im[y:y + 2 + int(b * 2), x:x + 2 + int(b * 2)] += np.array([190, 210, 255]) * (0.15 + 0.8 * b)
im += comet((W * S, H * S), (1130 * S, 372 * S), (330 * S, 372 * S), 3.2 * S, (255, 178, 74))
im += comet((W * S, H * S), (1010 * S, 350 * S), (420 * S, 350 * S), 1.8 * S, (110, 185, 255))
pic = Image.fromarray(np.clip(im, 0, 255).astype(np.uint8))
f = ImageFont.truetype(FONT, 92 * S)
f.set_variation_by_axes([600])
text, gap = "LIGHT CHASERS", 12 * S
wide = sum(f.getlength(c) + gap for c in text) - gap
glow = Image.new("RGB", pic.size); layer = Image.new("L", pic.size)
d = ImageDraw.Draw(layer); x = (W * S - wide) / 2
for c in text:
    d.text((x, 410 * S), c, font=f, fill=255); x += f.getlength(c) + gap
soft = np.asarray(layer.filter(ImageFilter.GaussianBlur(16 * S)), np.float32)[..., None] / 255
out = np.asarray(pic, np.float32) + soft * np.array([40, 90, 150])
m = np.asarray(layer, np.float32)[..., None] / 255
out = out * (1 - m) + m * np.array([238, 244, 255])
Image.fromarray(np.clip(out, 0, 255).astype(np.uint8)).resize((W, H), Image.LANCZOS).save("assets/textures/brand/start.png", optimize=True)

# --- the name alone, for the menu: light on nothing, so it lies over any picture
cut = [int((W * S - wide) / 2) - 14 * S, 340 * S, int((W * S + wide) / 2) + 30 * S, 516 * S]
lit = comet((W * S, H * S), (1130 * S, 372 * S), (330 * S, 372 * S), 3.2 * S, (255, 178, 74)) \
    + comet((W * S, H * S), (1010 * S, 350 * S), (420 * S, 350 * S), 1.8 * S, (110, 185, 255)) + soft * np.array([40, 90, 150])
lit = lit * (1 - m) + m * np.array([238, 244, 255])
al = np.clip(lit.max(axis=2) / 255, 0, 1)
rgb = np.clip(lit / np.maximum(al, 1e-4)[..., None], 0, 255)
Image.fromarray(np.dstack([rgb, al * 255]).astype(np.uint8), "RGBA").crop(cut).resize(((cut[2] - cut[0]) // S, (cut[3] - cut[1]) // S), Image.LANCZOS).save("assets/textures/brand/title.png", optimize=True)

# --- the window icon
N = 1024
im = np.zeros((N, N, 3), np.float32)
y, x = np.mgrid[0:N, 0:N] / N
im += (np.array([10, 16, 34]) * (1 - y[..., None]) + np.array([24, 48, 92]) * y[..., None])
im += comet((N, N), (N * .60, N * .40), (N * .08, N * .92), N * .062, (255, 170, 60))
pic = Image.fromarray(np.clip(im, 0, 255).astype(np.uint8))
lay = Image.new("RGBA", (N, N)); ship(ImageDraw.Draw(lay), N / 2, N / 2, N * .30, (240, 246, 255, 255))
lay = lay.rotate(-45, resample=Image.BICUBIC, translate=(int(N * .13), int(-N * .13)))
pic.paste(lay, (0, 0), lay)
mask = Image.new("L", (N, N)); ImageDraw.Draw(mask).rounded_rectangle([0, 0, N - 1, N - 1], N * .2, fill=255)
pic.putalpha(mask)
pic.resize((256, 256), Image.LANCZOS).save("assets/textures/brand/icon.png", optimize=True)
