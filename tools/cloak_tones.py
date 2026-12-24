#!/usr/bin/env python3
"""Makes the cloak's two tones (Cloak): cloak_go falls for as long as the ship
fades (3 s), cloak_back rises for as long as its hull comes back (1 s). Both
stay above 200 Hz, so a laptop speaker carries them.
usage: tools/cloak_tones.py assets/sfx       (standard library only)"""
import array, math, random, sys, wave

RATE = 44100


def tone(secs, f0, f1, rise, fall, seed):
    rnd = random.Random(seed)
    out, ph, air = array.array("h"), [0.0] * 4, 0.0
    n = int(secs * RATE)
    for i in range(n):
        t = i / n
        f = f0 * (f1 / f0) ** (t ** 1.15)
        s = 0.0
        # A glassy chord that beats a little against itself.
        for k, (mul, amp) in enumerate([(1.0, 0.5), (1.006, 0.35), (2.0, 0.22), (3.01, 0.10)]):
            ph[k] += 2 * math.pi * f * mul / RATE
            s += amp * math.sin(ph[k])
        air += 0.35 * (rnd.uniform(-1, 1) - air)
        s += 0.10 * air * (1.0 - t if f1 < f0 else t)
        env = min(1.0, i / RATE / rise) * min(1.0, (n - i) / RATE / fall)
        out.append(int(max(-1, min(1, s * 0.62 * env * env)) * 32000))
    return out


for name, args in {"cloak_go": (3.0, 1150.0, 330.0, 0.08, 0.9, 1), "cloak_back": (1.0, 330.0, 990.0, 0.05, 0.35, 2)}.items():
    with wave.open(f"{sys.argv[1]}/{name}.wav", "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(tone(*args).tobytes())
