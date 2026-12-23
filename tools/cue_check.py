#!/usr/bin/env python3
"""Guard for event cues (vision, 2026-12-23): small speakers and good/bad news.
usage: tools/cue_check.py [assets/sfx]      (standard library only)
- Every cue below, every take: a 200 Hz high-pass costs under 3 dB.
- Every <name>_good / <name>_bad pair: the bad one's spectral centre is at
  least a quarter lower, over the whole sound and over its first second.
"""
import array, cmath, glob, math, os, sys, wave

CUES = ["jump_lost", "hook_bite", "tractor_grab", "door_broken",
        "core_grab", "core_drop", "core_handoff", "core_set", "core_break"]
MAX_LOSS = 3.0    # dB
MIN_APART = 0.25
N = 4096


def load(path):
    w = wave.open(path)
    if w.getsampwidth() != 2:
        raise SystemExit("%s: want 16-bit PCM" % path)
    a = array.array("h", w.readframes(w.getnframes()))
    if sys.byteorder == "big":
        a.byteswap()
    ch = w.getnchannels()
    return [sum(a[i:i + ch]) / (32768.0 * ch) for i in range(0, len(a), ch)], w.getframerate()


def fft(x):
    n = len(x)
    if n == 1:
        return x
    e, o = fft(x[0::2]), fft(x[1::2])
    t = [cmath.exp(-2j * math.pi * k / n) * o[k] for k in range(n // 2)]
    return [e[k] + t[k] for k in range(n // 2)] + [e[k] - t[k] for k in range(n // 2)]


def spectrum(x):
    """Power per bin, summed over half-overlapping Hann windows."""
    p = [0.0] * (N // 2)
    win = [0.5 - 0.5 * math.cos(2 * math.pi * i / N) for i in range(N)]
    x = [0.0] * (N // 2) + x + [0.0] * N
    for s in range(0, len(x) - N, N // 2):
        f = fft([a * b for a, b in zip(x[s:s + N], win)])
        for k in range(N // 2):
            p[k] += abs(f[k]) ** 2
    return p


def centre(p, sr):
    return sum(k * sr / N * v for k, v in enumerate(p)) / sum(p)


def loss(p, sr):
    """What a 4th-order Butterworth high-pass at 200 Hz takes off (dB)."""
    kept = sum(v / (1.0 + (200.0 / (k * sr / N)) ** 8) for k, v in enumerate(p) if k > 0)
    return 10.0 * math.log10(sum(p) / kept)


def main():
    root = sys.argv[1] if len(sys.argv) > 1 else "assets/sfx"
    fails = 0

    def check(ok, text):
        nonlocal fails
        fails += not ok
        print("%s %s" % ("ok  " if ok else "FAIL", text))

    pairs = sorted(os.path.basename(p)[:-9] for p in glob.glob(os.path.join(root, "*_good.wav")))
    check(bool(pairs), "%d good/bad pairs found" % len(pairs))
    for name in CUES + [p + m for p in pairs for m in ("_good", "_bad")]:
        takes = [p for p in [os.path.join(root, name + ".wav")] + sorted(glob.glob(os.path.join(root, name + "~*.wav"))) if os.path.exists(p)]
        check(bool(takes), "%s exists" % name)
        for path in takes:
            x, sr = load(path)
            d = loss(spectrum(x), sr)
            check(d < MAX_LOSS, "%s loses %.1f dB to a 200 Hz high-pass" % (os.path.basename(path), d))
    for name in pairs:
        (g, sr), (b, sb) = (load(os.path.join(root, name + m + ".wav")) for m in ("_good", "_bad"))
        for what, cg, cb in (("whole", centre(spectrum(g), sr), centre(spectrum(b), sb)),
                             ("first second", centre(spectrum(g[:sr]), sr), centre(spectrum(b[:sb]), sb))):
            check(cb <= cg * (1.0 - MIN_APART), "%s, %s: good %d Hz, bad %d Hz (%.0f%% lower)" % (name, what, cg, cb, 100.0 * (1.0 - cb / cg)))
    print("FAILS: %d" % fails)
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
