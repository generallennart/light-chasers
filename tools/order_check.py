#!/usr/bin/env python3
"""Is what matters more also what is heard more? (specs/sound-galaxy-mix-plan.md)

  order_check.py PROBE.jsonl assets/sfx

Vision's four classes: 1 a ship's death, 2 what kills you, 3 what costs you,
4 work. For every cue of the classes 1 to 3 its first 0.6 s are held against
the loudest cue of each lower class sounding at that moment:
  quieter = it stands under that cue, lost = that class alone hides it in every band.
Things beside your own ship only (near, or at the ear); far shots have no class.
"""
import json, sys, collections
import numpy as np
from mix_check import power, covered, MARGIN, NEAR

CLASS = {
    1: ("death_bam", "death_wave", "strange_take", "reactor_blast"),
    2: ("hit_hull", "hit_missile", "hit_heavy", "hit_laser", "alert_", "low_air", "alarm_hit_on_you", "rocket_rattle", "warhead_roar", "strange_near", "strange_top", "mine_tick", "ui_lock", "fire_loop", "breach_loop"),
    3: ("base_blow", "post_blow", "shield_down", "break_", "power_off", "low_energy", "shield_drain", "take_"),
    4: ("mine_rock", "mine_metal", "mine_piece", "bin_", "hold_full", "dock_", "yard_"),
}


def cls(name):
    return next((k for k, v in CLASS.items() if name.startswith(v)), 0)


def main():
    cues = {}
    for l in open(sys.argv[1]):
        if not l.strip().endswith("}"):
            continue
        st = json.loads(l)
        rows = []
        for pid, file, at, db, bus, cut, pitch, dist, damp, *_ in st["p"]:
            name = file.split(".")[0].split("~")[0]
            pw = power(sys.argv[2], file, at, db + bus, cut, pitch, damp) if cls(name) and dist < NEAR else None
            if pw is not None:
                rows.append((pid, name, cls(name), pw))
        for pid, name, k, pw in rows:
            c = cues.setdefault(pid, [name, k, st["t"], []])
            if k < 4 and len(c[3]) < 6:
                c[3].append((pw, [(r[1], r[2], r[3]) for r in rows if r[2] > k]))
    out = collections.defaultdict(lambda: [0, 0, 0, collections.Counter()])
    for name, k, t, steps in cues.values():
        for low in range(k + 1, 5):
            met = [(pw, [r for r in rs if r[1] == low]) for pw, rs in steps]
            met = [m for m in met if m[1]]
            if not met:
                continue
            o = out[(k, low, name)]
            o[0] += 1
            own = max(m[0].sum() for m in met)
            top = max((r[2].sum(), r[0]) for m in met for r in m[1])
            if own < top[0]:
                o[1] += 1
                o[3]["%s by %d dB" % (top[1], round(10 * np.log10(top[0] / own)))] += 1
            o[2] += all((10 * np.log10(np.maximum(pw, 1e-12) / covered(sum(r[2] for r in rs)))).max() < MARGIN for pw, rs in met)
    print("%-7s %-22s %5s %8s %5s  %s" % ("class", "cue", "met", "quieter", "lost", "louder than it"))
    for (k, low, name), o in sorted(out.items()):
        print("%d > %d   %-22s %5d %8d %5d  %s" % (k, low, name, o[0], o[1], o[2], ", ".join("%s (%d)" % x for x in o[3].most_common(3))))


if __name__ == "__main__":
    main()
