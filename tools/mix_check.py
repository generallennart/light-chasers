#!/usr/bin/env python3
"""What drowns what in a played fight.

  mix_check.py PROBE.jsonl assets/sfx [--list] [--times CUE]

PROBE.jsonl comes from the qa playtest with --mix-probe= (scripts/dev/mix_probe.gd).
Every sound is rebuilt on its own from its file, level, buses and distance, split
into bands a third of an octave wide, and held against everything else that
sounded at the same time. A cue counts as HEARD in a 0.1 s step when it stands at
least MARGIN over the rest in one band or more (the ear needs about -4 dB in a
band), and is above the quiet floor. Its first 0.6 s are what tells you what it is.
Low sounds also cover the bands above them (8 dB less per band).
"""
import json, sys, os, collections
import numpy as np
import soundfile as sf

STEP = 0.1
MARGIN = -4.0
FLOOR = -62.0      # dB in a band: under this nobody hears it anyway
SPREAD = 8.0       # dB a masker falls per third-octave band upwards
EDGES = 200 * 2 ** (np.arange(0, 19) / 3.0)      # 200 Hz to 12.8 kHz: G's speakers
MIDS = np.sqrt(EDGES[:-1] * EDGES[1:])
_cache = {}


def bands(path):
    """dB power per step and band of a file (mono sum of both channels)."""
    if path not in _cache:
        x, r = sf.read(path, always_2d=True)
        n = int(r * STEP)
        rows = []
        win = np.hanning(n)
        f = np.fft.rfftfreq(n, 1 / r)
        idx = [np.where((f >= a) & (f < b))[0] for a, b in zip(EDGES[:-1], EDGES[1:])]
        for i in range(0, max(1, len(x)), n // 2):
            seg = x[i:i + n]
            if len(seg) < n:
                seg = np.vstack([seg, np.zeros((n - len(seg), x.shape[1]))])
            pw = (np.abs(np.fft.rfft(seg * win[:, None], axis=0)) ** 2).mean(1) / (win ** 2).sum() / n * 2
            rows.append([pw[k].sum() if len(k) else 0.0 for k in idx])
        _cache[path] = np.array(rows)
    return _cache[path]


def main():
    probe, sfx = sys.argv[1], sys.argv[2]
    steps = [json.loads(l) for l in open(probe) if l.strip().endswith("}")]
    cues = {}       # id -> {name, t0, own: [bands per step], over: [margin per step]}
    for st in steps:
        rows = []
        for pid, file, at, db, bus, cut, pitch, dist, damp in st["p"]:
            path = os.path.join(sfx, file)
            if not os.path.exists(path):
                continue
            b = bands(path)
            i = int(at / (STEP / 2))
            if i >= len(b):
                continue
            pw = b[i] * 10 ** ((db + bus) / 10)
            # pitch moves the bands; the low-pass is Godot's 12 dB an octave
            shift = np.log2(max(pitch, 0.01)) * 3
            pw = np.interp(np.arange(len(pw)) - shift, np.arange(len(pw)), pw)
            if cut < 20000:
                pw = pw / (1 + (MIDS / cut) ** 4)
            if damp < -0.5:
                pw = pw * np.where(MIDS > 5000, 10 ** (damp / 10), 1.0)
            rows.append((pid, file.split(".")[0].split("~")[0], at, pw))
        total = sum(r[3] for r in rows) if rows else 0
        for k, (pid, name, at, pw) in enumerate(rows):
            rest = np.maximum(total - pw, 1e-12)
            mask = rest.copy()
            for j in range(1, len(mask)):
                mask[j] = max(mask[j], mask[j - 1] * 10 ** (-SPREAD / 10))
            m = 10 * np.log10(np.maximum(pw, 1e-12) / np.maximum(mask, 10 ** (FLOOR / 10)))
            c = cues.setdefault(pid, {"name": name, "t0": st["t"], "at0": at, "rows": []})
            j = int(np.argmax(m))
            others = [(r[3][j], r[1]) for n, r in enumerate(rows) if n != k]
            top = max(others)[1] if others else "-"
            c["rows"].append((float(m.max()), 10 * np.log10(pw.sum() + 1e-12), top, 10 * np.log10(rest.sum() + 1e-12)))
    by = collections.defaultdict(list)
    for c in cues.values():
        loop = c["name"].endswith("_loop") or c["name"].startswith("ambient")
        r = c["rows"] if loop else c["rows"][:6]
        peak = max(x[1] for x in r)
        live = [x for x in r if x[1] > peak - 15]      # the tail may go under
        heard = float(np.mean([x[0] >= MARGIN for x in live]))
        best = max(x[0] for x in live)
        cover = collections.Counter(x[2] for x in live if x[0] < MARGIN)
        by[c["name"]].append({"t": c["t0"], "heard": heard, "best": best, "db": peak, "rest": float(np.median([x[3] for x in live])), "by": cover, "n": len(live)})
    if "--times" in sys.argv:
        for c in by[sys.argv[sys.argv.index("--times") + 1]]:
            print("%7.1f s  heard %3d %%  best %5.1f dB  own %5.1f  rest %5.1f  %s" % (c["t"], 100 * c["heard"], c["best"], c["db"], c["rest"], dict(c["by"].most_common(3))))
        return
    print("%-24s %5s %6s %7s %6s %6s  %s" % ("cue", "times", "lost", "heard%", "own", "rest", "covered by"))
    out = []
    for name, l in by.items():
        lost = sum(c["best"] < MARGIN for c in l)
        cov = collections.Counter()
        for c in l:
            cov.update(c["by"])
        w = [c["n"] for c in l]
        out.append((np.average([c["heard"] for c in l], weights=w), name, len(l), lost, np.median([c["db"] for c in l]), np.median([c["rest"] for c in l]), cov))
    for h, name, n, lost, db, rest, cov in sorted(out):
        s = sum(cov.values()) or 1
        print("%-24s %5d %6d %6d%% %6.1f %6.1f  %s" % (name, n, lost, 100 * h, db, rest, ", ".join("%s %d%%" % (k, 100 * v / s) for k, v in cov.most_common(4))))


main()
