"""Procedural sound effects for Light Chasers -> assets/sfx/*.wav

Every sound is synthesised from scratch here (sine, FM, filtered noise), so
they are original and carry no third-party licence (see assets/LICENSES.md).
Deterministic: same script, same files. Run with numpy + scipy:
    python assets/src/sfx/make_sfx.py
Design rules: weapons say WHAT fired by timbre (laser zap, cannon thump,
rocket whoosh); hits on you have a harsh low buzz nothing else uses; "volley
ready" is a soft rising two-tone chime. Loops end where they start.
"""
import os
import wave

import numpy as np
from scipy import signal

SR = 44100
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "sfx")
rng = np.random.default_rng(1977)


def t_(d):
    return np.arange(int(SR * d)) / SR


def env(n, a=0.005, d=None, curve=4.0):
    """Attack then exponential decay over n samples."""
    t = np.arange(n) / SR
    att = np.clip(t / max(a, 1e-4), 0, 1)
    dur = n / SR if d is None else d
    return att * np.exp(-curve * t / dur)


def noise(d):
    return rng.standard_normal(int(SR * d))


def lp(x, f, order=2):
    b, a = signal.butter(order, min(f, SR / 2 - 100) / (SR / 2), "low")
    return signal.lfilter(b, a, x)


def hp(x, f, order=2):
    b, a = signal.butter(order, f / (SR / 2), "high")
    return signal.lfilter(b, a, x)


def bp(x, lo, hi, order=2):
    b, a = signal.butter(order, [lo / (SR / 2), min(hi, SR / 2 - 100) / (SR / 2)], "band")
    return signal.lfilter(b, a, x)


def sweep(f0, f1, d, kind="exp"):
    t = t_(d)
    if kind == "exp":
        f = f0 * (f1 / f0) ** (t / d)
    else:
        f = f0 + (f1 - f0) * t / d
    return np.sin(2 * np.pi * np.cumsum(f) / SR)


def tv_lp(x, f_start, f_end):
    """Time-varying low-pass (block-wise), for opening/closing whooshes."""
    out = np.zeros_like(x)
    blocks = 64
    n = len(x)
    zi = None
    for i in range(blocks):
        s, e = i * n // blocks, (i + 1) * n // blocks
        f = f_start * (f_end / f_start) ** (i / (blocks - 1))
        b, a = signal.butter(2, min(f, SR / 2 - 200) / (SR / 2), "low")
        if zi is None:
            zi = signal.lfilter_zi(b, a) * 0
        out[s:e], zi = signal.lfilter(b, a, x[s:e], zi=zi)
    return out


def pad(x, d):
    return np.concatenate([x, np.zeros(int(SR * d))])


def mix(*parts):
    n = max(len(p) for p in parts)
    out = np.zeros(n)
    for p in parts:
        out[: len(p)] += p
    return out


def at(x, delay):
    return np.concatenate([np.zeros(int(SR * delay)), x])


def norm(x, peak=0.9):
    m = np.max(np.abs(x))
    return x * (peak / m) if m > 0 else x


def fade(x, fin=0.002, fout=0.02):
    n = len(x)
    a, b = int(SR * fin), int(SR * fout)
    if a:
        x[:a] *= np.linspace(0, 1, a)
    if b:
        x[-b:] *= np.linspace(1, 0, b)
    return x


def loopify(x, xfade=0.25):
    """Crossfade the tail into the head so the file loops seamlessly."""
    n = int(SR * xfade)
    head, body, tail = x[:n], x[n:-n], x[-n:]
    w = np.linspace(0, 1, n)
    return np.concatenate([tail * (1 - w) + head * w, body])


def save(name, x, peak=0.9):
    x = norm(np.asarray(x, dtype=np.float64), peak)
    data = (np.clip(x, -1, 1) * 32767).astype("<i2")
    os.makedirs(OUT, exist_ok=True)
    with wave.open(os.path.join(OUT, name + ".wav"), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(data.tobytes())
    print("sfx", name, round(len(x) / SR, 2), "s")


# --- weapons -----------------------------------------------------------------

def laser_fire():
    d = 0.32
    t = t_(d)
    car = sweep(2600, 320, d)
    mod = np.sin(2 * np.pi * np.cumsum(1800 * (0.2 + t / d)) / SR)
    zap = np.sin(2 * np.pi * np.cumsum(2400 * (320 / 2600) ** (t / d) * (1 + 0.35 * mod)) / SR)
    body = 0.6 * zap + 0.4 * car
    body *= env(len(t), 0.002, d, 3.5)
    crack = hp(noise(0.03), 3000) * env(int(SR * 0.03), 0.001, 0.03, 5)
    return fade(mix(body, 0.5 * crack))


def cannon_fire():
    d = 0.9
    t = t_(d)
    thump = np.sin(2 * np.pi * np.cumsum(110 * (40 / 110) ** (t / 0.25).clip(0, 1)) / SR) * env(len(t), 0.002, 0.5, 4)
    blast = lp(noise(d), 900) * env(len(t), 0.001, 0.35, 5)
    crack = hp(noise(0.05), 1500) * env(int(SR * 0.05), 0.0005, 0.05, 6)
    tail = lp(noise(d), 300) * env(len(t), 0.05, 0.9, 3) * 0.4
    return fade(mix(1.0 * thump, 0.8 * blast, 0.5 * crack, tail))


def rocket_launch():
    d = 1.1
    n = noise(d)
    whoosh = tv_lp(n, 400, 5000) * np.minimum(1, t_(d) / 0.08) * np.exp(-1.6 * t_(d))
    ign = lp(noise(0.15), 1200) * env(int(SR * 0.15), 0.001, 0.15, 4)
    hiss = hp(noise(d), 4000) * env(int(SR * d), 0.1, d, 2) * 0.25
    return fade(mix(ign, whoosh, hiss), 0.001, 0.15)


def pd_fire():
    out = np.zeros(int(SR * 0.22))
    for i in range(4):
        c = bp(noise(0.02), 1500, 6000) * env(int(SR * 0.02), 0.0005, 0.02, 5)
        s = int(SR * 0.05 * i)
        out[s:s + len(c)] += c * (1 - 0.15 * i)
    return fade(out)


def pod_launch():
    d = 1.2
    clunk = lp(noise(0.12), 500) * env(int(SR * 0.12), 0.001, 0.12, 5)
    thud = np.sin(2 * np.pi * 70 * t_(0.25)) * env(int(SR * 0.25), 0.001, 0.25, 5)
    hiss = bp(noise(d), 800, 7000) * np.minimum(1, t_(d) / 0.1) * np.exp(-2.2 * t_(d))
    return fade(mix(clunk, thud, at(0.7 * hiss, 0.08)))


# --- hits --------------------------------------------------------------------

def metal_ring(d, freqs, decay):
    t = t_(d)
    return sum(np.sin(2 * np.pi * f * t + rng.uniform(0, 6)) * np.exp(-t * decay * (1 + i * 0.4)) / (1 + i)
               for i, f in enumerate(freqs))


def hit_hull():
    d = 0.6
    clank = lp(noise(0.06), 3000) * env(int(SR * 0.06), 0.0005, 0.06, 5)
    ring = metal_ring(d, [523, 1187, 1720, 2633], 9.0) * 0.5
    thud = np.sin(2 * np.pi * 95 * t_(0.2)) * env(int(SR * 0.2), 0.001, 0.2, 5)
    return fade(mix(clank, ring, thud))


def hit_shield():
    d = 0.55
    t = t_(d)
    shim = sum(np.sin(2 * np.pi * f * t * (1 - 0.15 * t / d)) for f in (660, 990, 1485)) / 3
    shim *= env(len(t), 0.003, d, 4)
    fizz = bp(noise(d), 2500, 9000) * env(len(t), 0.001, 0.25, 4) * 0.5
    return fade(mix(shim, fizz))


def shield_down():
    d = 1.0
    t = t_(d)
    tones = sum(np.sin(2 * np.pi * np.cumsum(f * (0.45) ** (t / d)) / SR) for f in (880, 1108, 1320)) / 3
    tones *= env(len(t), 0.005, d, 2.5)
    shatter = hp(noise(0.4), 3000) * env(int(SR * 0.4), 0.001, 0.4, 4) * 0.6
    return fade(mix(tones, shatter))


def part_destroyed():
    d = 0.9
    crunch = bp(noise(d), 200, 3000) * env(int(SR * d), 0.001, 0.5, 4)
    thud = np.sin(2 * np.pi * np.cumsum(90 * (45 / 90) ** (t_(0.5) / 0.5)) / SR) * env(int(SR * 0.5), 0.001, 0.5, 4)
    sizzle = hp(noise(d), 5000) * env(int(SR * d), 0.05, d, 2) * 0.15
    return fade(mix(crunch, thud, sizzle))


# --- explosions (size = stakes) -------------------------------------------------

def boom(d, low, rumble_k, crackles, seed_shift=0.0):
    t = t_(d)
    body = lp(noise(d), low) * env(len(t), 0.003, d * 0.6, 3.0)
    sub = np.sin(2 * np.pi * np.cumsum(60 * (28 / 60) ** np.clip(t / (d * 0.5), 0, 1)) / SR) * env(len(t), 0.002, d * 0.7, 3)
    rumble = lp(noise(d), 120) * env(len(t), 0.05, d, 2.0) * rumble_k
    out = mix(1.0 * body, 1.1 * sub, rumble)
    for _ in range(crackles):
        c = bp(noise(0.08), 800, 5000) * env(int(SR * 0.08), 0.001, 0.08, 5) * rng.uniform(0.2, 0.5)
        out = mix(out, at(c, rng.uniform(0.05, d * 0.6)))
    return out


def explosion_small():
    return fade(boom(1.0, 1500, 0.4, 4), 0.001, 0.2)


def explosion_large():
    return fade(boom(2.6, 900, 1.0, 12), 0.001, 0.5)


def explosion_huge():
    """Behemoth death: a cook-off of popping parts, then the heart going up
    with a long, chest-deep rumble that rolls on for seconds."""
    pops = np.zeros(int(SR * 3.0))
    for i in range(14):
        p = boom(0.6, 1800, 0.2, 1) * rng.uniform(0.25, 0.55)
        pops = mix(pops, at(p, 0.2 * i + rng.uniform(0, 0.12)))
    big = boom(7.0, 700, 1.8, 30)
    whine = sweep(300, 2400, 0.5) * np.linspace(0, 1, int(SR * 0.5)) ** 2 * 0.25
    return fade(mix(pops, at(whine, 2.4), at(1.6 * big, 2.9)), 0.001, 1.0)


def reactor_blast():
    whine = sweep(400, 3200, 0.6) * np.linspace(0, 1, int(SR * 0.6)) ** 2 * 0.3
    return fade(mix(whine, at(boom(3.2, 1000, 1.4, 16) * 1.4, 0.55)), 0.001, 0.6)


# --- ui and alarms ---------------------------------------------------------------

def tone(f, d, shape=6):
    t = t_(d)
    return (np.sin(2 * np.pi * f * t) + 0.25 * np.sin(4 * np.pi * f * t)) * env(len(t), 0.004, d, shape)


def ui_volley_ready():
    return fade(mix(tone(880, 0.16), at(tone(1320, 0.22), 0.09)) * 0.8)


def alarm_hit_on_you():
    t = t_(0.14)
    buzz = signal.sawtooth(2 * np.pi * 150 * t) * env(len(t), 0.002, 0.14, 2)
    buzz = lp(buzz, 1800)
    return fade(mix(buzz, at(buzz * 0.9, 0.17)))


def ui_lock():
    return fade(mix(tone(1200, 0.07, 4), at(tone(1600, 0.09, 4), 0.08)) * 0.7)


def ui_click():
    c = bp(noise(0.015), 2000, 7000) * env(int(SR * 0.015), 0.0003, 0.015, 5)
    return fade(mix(c, tone(1800, 0.03, 8) * 0.3))


def incoming_warning():
    t = t_(0.5)
    f = 700 + 250 * np.sign(np.sin(2 * np.pi * 8 * t))
    x = np.sin(2 * np.pi * np.cumsum(f) / SR) * env(len(t), 0.005, 0.5, 1.5)
    return fade(x * 0.7)


def door():
    hiss = bp(noise(0.35), 1500, 8000) * env(int(SR * 0.35), 0.01, 0.35, 3)
    thunk = lp(noise(0.08), 400) * env(int(SR * 0.08), 0.001, 0.08, 5)
    return fade(mix(hiss * 0.6, at(thunk, 0.28)))


# --- loops ---------------------------------------------------------------------

def thruster_loop():
    d = 2.5
    x = lp(noise(d), 700) + 0.3 * bp(noise(d), 1000, 3000)
    t = t_(d)
    x *= 1 + 0.15 * np.sin(2 * np.pi * 7 * t)
    return loopify(x)


def fire_loop():
    d = 3.0
    base = lp(noise(d), 500) * 0.5
    crack = np.zeros(int(SR * d))
    for _ in range(60):
        c = hp(noise(0.012), 2000) * env(int(SR * 0.012), 0.0003, 0.012, 5) * rng.uniform(0.2, 1.0)
        s = rng.integers(0, len(crack) - len(c))
        crack[s:s + len(c)] += c
    return loopify(base + crack)


def breach_loop():
    d = 2.5
    x = bp(noise(d), 1200, 9000) * (1 + 0.2 * np.sin(2 * np.pi * 3 * t_(d)))
    return loopify(x)


def repair_loop():
    d = 2.0
    x = np.zeros(int(SR * d))
    for _ in range(90):
        c = bp(noise(0.02), 2500, 9000) * env(int(SR * 0.02), 0.0005, 0.02, 4) * rng.uniform(0.3, 1.0)
        s = rng.integers(0, len(x) - len(c))
        x[s:s + len(c)] += c
    x += 0.25 * np.sin(2 * np.pi * 120 * t_(d)) * (0.5 + 0.5 * np.sin(2 * np.pi * 2 * t_(d)))
    return loopify(x)


def ambient_space():
    d = 12.0
    t = t_(d)
    drone = sum(np.sin(2 * np.pi * f * t + p) * (0.6 + 0.4 * np.sin(2 * np.pi * r * t))
                for f, p, r in ((55, 0, 0.05), (82.5, 1, 0.07), (110.2, 2, 0.033), (164.8, 3, 0.09)))
    air = lp(noise(d), 300) * 0.4
    return loopify(drone * 0.5 + air, 1.5)


SOUNDS = {
    "laser_fire": laser_fire, "cannon_fire": cannon_fire, "rocket_launch": rocket_launch,
    "pd_fire": pd_fire, "pod_launch": pod_launch, "hit_hull": hit_hull, "hit_shield": hit_shield,
    "shield_down": shield_down, "part_destroyed": part_destroyed, "explosion_small": explosion_small,
    "explosion_large": explosion_large, "explosion_huge": explosion_huge, "reactor_blast": reactor_blast,
    "ui_volley_ready": ui_volley_ready, "alarm_hit_on_you": alarm_hit_on_you, "ui_lock": ui_lock,
    "ui_click": ui_click, "incoming_warning": incoming_warning, "door": door,
    "thruster_loop": thruster_loop, "fire_loop": fire_loop, "breach_loop": breach_loop,
    "repair_loop": repair_loop, "ambient_space": ambient_space,
}

# --- weapon sizes (S, M, L): same family voice, heavier as they grow --------------

def laser_sized(k):
    """k = 0 small, 1 medium, 2 large."""
    d = (0.22, 0.32, 0.55)[k]
    f0, f1 = (3200, 2600, 1700)[k], (520, 320, 140)[k]
    t = t_(d)
    car = sweep(f0, f1, d)
    zap = np.sin(2 * np.pi * np.cumsum(f0 * (f1 / f0) ** (t / d) * (1 + 0.35 * np.sin(2 * np.pi * 90 * (1 + k) * t))) / SR)
    body = (0.6 * zap + 0.4 * car) * env(len(t), 0.002, d, 3.5)
    crack = hp(noise(0.03), 3000) * env(int(SR * 0.03), 0.001, 0.03, 5)
    parts = [body, 0.5 * crack]
    if k == 2:
        parts.append(np.sin(2 * np.pi * 70 * t_(0.35)) * env(int(SR * 0.35), 0.002, 0.35, 4) * 0.8)
    return fade(mix(*parts))


def cannon_sized(k):
    d = (0.6, 0.9, 1.6)[k]
    t = t_(d)
    hi, lo = (160, 110, 70)[k], (60, 40, 26)[k]
    thump = np.sin(2 * np.pi * np.cumsum(hi * (lo / hi) ** (t / (0.25 + 0.1 * k)).clip(0, 1)) / SR) * env(len(t), 0.002, 0.35 + 0.2 * k, 4)
    blast = lp(noise(d), (1400, 900, 650)[k]) * env(len(t), 0.001, 0.25 + 0.15 * k, 5)
    crack = hp(noise(0.05), 1500) * env(int(SR * 0.05), 0.0005, 0.05, 6)
    tail = lp(noise(d), 250) * env(len(t), 0.05, d, 3) * (0.3 + 0.2 * k)
    return fade(mix(1.0 * thump, 0.8 * blast, (0.6, 0.5, 0.35)[k] * crack, tail))


def missile_sized(k):
    d = (0.8, 1.1, 1.7)[k]
    n = noise(d)
    whoosh = tv_lp(n, 400, (6000, 5000, 3500)[k]) * np.minimum(1, t_(d) / 0.08) * np.exp(-(2.2, 1.6, 1.1)[k] * t_(d))
    ign = lp(noise(0.15 + 0.05 * k), 1200 - 300 * k) * env(int(SR * (0.15 + 0.05 * k)), 0.001, 0.15 + 0.05 * k, 4)
    hiss = hp(noise(d), 4000) * env(int(SR * d), 0.1, d, 2) * 0.25
    parts = [ign, whoosh, hiss]
    if k == 2:   # big launcher: a mechanical clunk before the ignition
        clunk = lp(noise(0.08), 500) * env(int(SR * 0.08), 0.001, 0.08, 5)
        parts = [clunk] + [at(x, 0.07) for x in parts]
    return fade(mix(*parts), 0.001, 0.15)


for _k, _s in enumerate("sml"):
    SOUNDS["laser_fire_" + _s] = (lambda k: lambda: laser_sized(k))(_k)
    SOUNDS["cannon_fire_" + _s] = (lambda k: lambda: cannon_sized(k))(_k)
    SOUNDS["missile_launch_" + _s] = (lambda k: lambda: missile_sized(k))(_k)


if __name__ == "__main__":
    for name, fn in SOUNDS.items():
        save(name, fn(), 0.6 if name == "ambient_space" else 0.9)
