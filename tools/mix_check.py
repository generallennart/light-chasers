#!/usr/bin/env python3
"""What drowns what in a played fight.

  mix_check.py PROBE.jsonl assets/sfx [--times CUE] [--gain "CUE near=-3,CUE=2"]

PROBE.jsonl comes from the qa playtest with --mix-probe= (scripts/dev/mix_probe.gd).
Every sound is rebuilt on its own from its file, level, buses and distance, split
into bands a third of an octave wide, and held against everything else that
sounded at the same time (but not against more of the same cue). A cue counts as HEARD in a 0.1 s step when it stands at
least MARGIN over the rest in one band or more (the ear needs about -4 dB in a
band), and is above the quiet floor. Its first 0.6 s are what tells you what it is.
Voices of one cue within half a second are one event. --gain tries
other levels on the same fight. Low sounds also cover the bands above them (8 dB less per band).
"""
import json, sys, os, collections
import numpy as np
import soundfile as sf

STEP = 0.1
MARGIN = -4.0
FLOOR = -62.0      # dB in a band: under this nobody hears it anyway
NEAR = 120.0       # m: nearer than this it happens to your own ship (or beside you)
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


def power(sfx, file, at, db, cut, pitch, damp):
    """What one playing sound gives each band at the ear, None = over."""
    path = os.path.join(sfx, file)
    if not os.path.exists(path):
        return None
    b = bands(path)
    i = int(at / (STEP / 2))
    if i >= len(b):
        return None
    # The probe looks every STEP: what began since its last look counts from its start.
    now = b[:i + 1].max(0) if at < STEP else b[i]
    # pitch moves the bands; the low-pass is Godot's 12 dB an octave
    shift = np.log2(max(pitch, 0.01)) * 3
    pw = np.interp(np.arange(len(MIDS)) - shift, np.arange(len(MIDS)), now * 10 ** (db / 10))
    if cut < 20000:
        pw = pw / (1 + (MIDS / cut) ** 4)
    if damp < -0.5:
        pw = pw * np.where(MIDS > 5000, 10 ** (damp / 10), 1.0)
    return pw


def covered(rest):
    """What the rest hides in each band: its own power, and that of lower bands."""
    mask = np.maximum(rest, 1e-12)
    for j in range(1, len(mask)):
        mask[j] = max(mask[j], mask[j - 1] * 10 ** (-SPREAD / 10))
    return np.maximum(mask, 10 ** (FLOOR / 10))


def db_of(r, name, gains):
    return r[3] + r[4] + gains.get(name, 0.0) + gains.get(name + (" near" if r[7] < NEAR else " far"), 0.0)


def main():
    probe, sfx = sys.argv[1], sys.argv[2]
    steps = [json.loads(l) for l in open(probe) if l.strip().endswith("}")]
    gains = {}
    if "--gain" in sys.argv:
        for g in sys.argv[sys.argv.index("--gain") + 1].split(","):
            gains[g.split("=")[0]] = float(g.split("=")[1])
    cues = {}       # id -> {name, t0, own: [bands per step], over: [margin per step]}
    yours = {r[0] for st in steps for r in st["p"] if len(r) > 9 and r[9]}
    for st in steps:
        rows = []
        for pid, file, at, db, bus, cut, pitch, dist, damp, *mine in st["p"]:
            name = file.split(".")[0].split("~")[0]
            pw = power(sfx, file, at, db_of([pid, file, at, db, bus, cut, pitch, dist], name, gains), cut, pitch, damp)
            if pw is None:
                continue
            rows.append((pid, name, at, pw, dist, file))
        total = sum(r[3] for r in rows) if rows else 0
        for k, (pid, name, at, pw, dist, file) in enumerate(rows):
            # a volley of one weapon is one thing to hear, not many hiding each other
            rest = np.maximum(total - sum(r[3] for r in rows if r[1] == name), 1e-12)
            m = 10 * np.log10(np.maximum(pw, 1e-12) / covered(rest))
            c = cues.setdefault(pid, {"name": name + (" yours" if pid in yours else ""), "t0": st["t"], "dist": dist, "rows": []})
            j = int(np.argmax(m))
            others = [(r[3][j], r[1]) for r in rows if r[1] != name]
            top = max(others)[1] if others else "-"
            # A slow machine writes a sound down only some tenths after it began, and what
            # tells you what it is was over by then: its first tenths are held against what sounds now.
            if not c["rows"] and not name.endswith("_loop"):
                r = next(q for q in st["p"] if q[0] == pid)
                for q in range(min(int(at / STEP), 5)):
                    was = power(sfx, file, q * STEP + 0.01, db_of(r, name, gains), r[5], r[6], r[8])
                    if was is not None:
                        w = 10 * np.log10(np.maximum(was, 1e-12) / covered(rest))
                        c["rows"].append((float(w.max()), 10 * np.log10(was.sum() + 1e-12), top, 10 * np.log10(rest.sum() + 1e-12)))
            c["rows"].append((float(m.max()), 10 * np.log10(pw.sum() + 1e-12), top, 10 * np.log10(rest.sum() + 1e-12)))
    by = collections.defaultdict(list)
    for c in sorted(cues.values(), key=lambda c: c["t0"]):
        loop = c["name"].endswith("_loop") or c["name"].startswith("ambient")
        r = c["rows"] if loop else c["rows"][:6]
        peak = max(x[1] for x in r)
        live = [x for x in r if x[1] > peak - 15]      # the tail may go under
        e = {"t": c["t0"], "dist": c["dist"], "heard": float(np.mean([x[0] >= MARGIN for x in live])),
             "best": max(x[0] for x in live), "db": peak, "rest": float(np.median([x[3] for x in live])),
             "by": collections.Counter(x[2] for x in live if x[0] < MARGIN)}
        side = "" if loop or c["dist"] == 0 else (" near" if c["dist"] < NEAR else " far")
        l = by[c["name"] + side]
        # One volley is one event: it counts as heard when any of it is.
        if l and not loop and e["t"] - l[-1]["t"] < 0.5:
            o = l[-1]
            if e["best"] > o["best"]:
                e["t"] = o["t"]
                e["by"] += o["by"]
                l[-1] = e
            else:
                o["by"] += e["by"]
            continue
        l.append(e)
    if "--times" in sys.argv:
        for c in by[sys.argv[sys.argv.index("--times") + 1]]:
            print("%7.1f s  %4d m  heard %3d %%  best %5.1f dB  own %5.1f  rest %5.1f  %s" % (c["t"], c["dist"], 100 * c["heard"], c["best"], c["db"], c["rest"], dict(c["by"].most_common(3))))
        return
    print("%-26s %6s %5s %7s %6s %6s  %s" % ("cue", "events", "lost", "heard%", "own", "rest", "covered by"))
    out = []
    for name, l in by.items():
        cov = collections.Counter()
        for c in l:
            cov.update(c["by"])
        lost = sum(c["best"] < MARGIN for c in l)
        out.append((1 - lost / len(l), np.mean([c["heard"] for c in l]), name, len(l), lost, np.median([c["db"] for c in l]), np.median([c["rest"] for c in l]), cov))
    for _, h, name, n, lost, db, rest, cov in sorted(out, key=lambda o: o[:3]):
        s = sum(cov.values()) or 1
        print("%-26s %6d %5d %6d%% %6.1f %6.1f  %s" % (name, n, lost, 100 * h, db, rest, ", ".join("%s %d%%" % (k, 100 * v / s) for k, v in cov.most_common(4))))


if __name__ == "__main__":
    main()
