#!/usr/bin/env python3
"""Which sound becomes a nag in a long match (specs/sound-galaxy-mix-plan.md).

  nag_check.py PROBE.jsonl assets/sfx [--from SECONDS] [--to SECONDS]

PROBE.jsonl comes from --mix-match=long with --mix-probe= (scripts/dev/mix_match.gd).
For every cue: the share of the time it is heard, its longest stretch without a
second's pause, starts per minute in its busiest five minutes, how often the same
recording came back within ten seconds, and its level over the bed of space.
SUSPECT = a loop heard over 25 % of the time, or 90 s on end and over 6 dB above the
bed; a single sound over 4 times a minute for five minutes; the same recording again
within 10 s, ten times. Suspects are for an ear to judge: the numbers convict nobody.
"""
import json, sys, collections
import numpy as np
from mix_check import power, covered, MARGIN, STEP

BED = ("sp_", "ambient", "ship_hum", "interior_hum", "flight_", "thruster_loop")
VOLLEY = 0.5      # s: starts of one cue closer than this are one


def main():
    probe, sfx = sys.argv[1], sys.argv[2]
    opt = lambda n, d: float(sys.argv[sys.argv.index(n) + 1]) if n in sys.argv else d
    t0, t1 = opt("--from", 0.0), opt("--to", 1e9)
    heard = collections.defaultdict(list)     # cue -> times it was heard
    starts = collections.defaultdict(list)    # cue -> [time, file]
    over = collections.defaultdict(list)
    level = collections.defaultdict(list)
    seen, steps = set(), 0
    for l in open(probe):
        if not l.strip().endswith("}"):
            continue
        st = json.loads(l)
        t = st["t"]
        if t < t0 or t > t1:
            continue
        steps += 1
        by = {}
        for pid, file, at, db, bus, cut, pitch, dist, damp, *_ in st["p"]:
            pw = power(sfx, file, at, db + bus, cut, pitch, damp)
            if pw is None:
                continue
            name = file.split(".")[0].split("~")[0]
            by[name] = by.get(name, 0) + pw
            if pid not in seen:
                seen.add(pid)
                if not starts[name] or t - starts[name][-1][0] >= VOLLEY:
                    starts[name].append((t, file))
        if not by:
            continue
        total = sum(by.values())
        bed = sum((p for n, p in by.items() if n.startswith(BED)), np.full(len(total), 1e-7))
        for n, p in by.items():
            if (10 * np.log10(np.maximum(p, 1e-12) / covered(np.maximum(total - p, 0)))).max() >= MARGIN:
                heard[n].append(t)
                level[n].append(10 * np.log10(p.sum()))
                over[n].append(10 * np.log10(p.sum() / bed.sum()))
    print("%.1f minutes" % (steps * STEP / 60))
    print("%-24s %6s %8s %7s %6s %6s %6s  %s" % ("cue", "heard%", "stretch", "per min", "again", "level", "over", ""))
    out = []
    for n, h in heard.items():
        h = np.array(h)
        cut = np.where(np.diff(h) > 1.0)[0]
        ends = np.concatenate([[-1], cut, [len(h) - 1]])
        stretch = max(h[ends[i + 1]] - h[ends[i] + 1] for i in range(len(ends) - 1)) + STEP
        s = starts[n]
        busy = max((sum(1 for u in s if a[0] <= u[0] < a[0] + 300) for a in s), default=0) / 5.0
        last, again = {}, 0
        for u, f in s:
            again += f in last and u - last[f] < 10.0
            last[f] = u
        share = len(h) / max(steps, 1)
        o, loop, bed = float(np.median(over[n])), n.endswith("_loop"), n.startswith(BED)
        why = []
        if loop and not bed and share > 0.25:
            why.append("heard %d %% of the time" % (100 * share))
        if loop and not bed and stretch > 90 and o > 6:
            why.append("%d s on end" % stretch)
        if not loop and busy > 4:
            why.append("%.1f a minute" % busy)
        if not loop and again >= 10:
            why.append("same recording again %d times" % again)
        out.append((bool(why), share, "%-24s %5.1f%% %7.1fs %7.1f %6d %6.1f %6.1f  %s" % (n, 100 * share, stretch, busy, again, np.median(level[n]), o, "SUSPECT: " + ", ".join(why) if why else "")))
    for r in sorted(out, reverse=True):
        print(r[2])


if __name__ == "__main__":
    main()
