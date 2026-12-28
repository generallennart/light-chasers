#!/usr/bin/env python3
"""Every line the screen shows beside every sound that began with it
(specs/sound-places-plan.md, item 4). Nobody hears the game for us, so we count.

  word_check.py PROBE.jsonl [more.jsonl ...]        probe written with --mix-probe= --mix-words

A sound belongs to a line if it starts between 0.6 s before and 0.9 s after the line comes.
What sounds all the time anyway (beds, guns, hits, steps) is named only in brackets: a line
with nothing else is SILENT. Second list: single sounds over RINGS times in ten minutes.
Both lists are for a person to judge; most lines are right to be silent.
"""
import collections, json, re, sys

BEFORE, AFTER, RINGS, FIRST = 0.6, 0.9, 6, 1.0
COMMON = re.compile(r"^(?!alert_)(sp_|ambient|ship_hum|interior_hum|flight_|thruster|hulk_hum|.*_loop|.*_fire|.*_fire_.*|hit_|explosion|break_|footstep|mine_piece|shield_hit|impact|pd_|missile_launch|missile_ignite|shot_intercept)")


def cue(f):
    return re.sub(r"(~\d+)?\.wav$", "", f)


def main():
    lines, rings, total = collections.OrderedDict(), collections.Counter(), 0.0
    for path in sys.argv[1:]:
        starts, words, seen, t = [], [], set(), 0.0
        for l in open(path):
            if not l.strip().endswith("}"):
                continue
            st = json.loads(l)
            t = st["t"]
            for pid, file, at, *_ in st["p"]:
                if (pid, file) not in seen:
                    seen.add((pid, file))
                    starts.append((t - min(at, 0.1), cue(file)))
            words += [(t, who, w) for who, w in st.get("w", [])]
        total += t
        last = {}
        for at, c in starts:
            if not COMMON.match(c) and at - last.get(c, -9) > 0.5:
                rings[c] += 1
            last[c] = at
        for at, who, w in words:
            key = re.sub(r"\d+", "#", w)
            e = lines.setdefault(key, [0, who, collections.Counter(), collections.Counter(), at, w])
            e[0] += 1
            for c in {c for s, c in starts if at - BEFORE <= s <= at + AFTER}:
                e[3 if COMMON.match(c) else 2][c] += 1
    start = [k for k in lines if lines[k][4] < FIRST and lines[k][0] == 1]
    for k in start:
        del lines[k]
    print("%.1f minutes, %d different lines (%d more stood there from the start)" % (total / 60, len(lines), len(start)))
    for title, silent in (("SILENT", True), ("WITH A SOUND", False)):
        print("\n== %s" % title)
        for k, (n, who, own, common, at, w) in lines.items():
            if (not own) == silent:
                print("%3d x  %6.1f s  [%s]  %s   %s %s" % (n, at, who, w.replace("\n", " / ")[:150], " ".join("%s:%d" % x for x in own.most_common(4)),
                      "(%s)" % " ".join(c for c, _ in common.most_common(3)) if common else ""))
    print("\n== RINGS OVER %d TIMES IN TEN MINUTES" % RINGS)
    for c, n in rings.most_common():
        if n / max(total, 1.0) * 600 > RINGS:
            print("%5.1f  %s" % (n / total * 600, c))


if __name__ == "__main__":
    main()
