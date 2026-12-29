# Tables from scripts/dev/long_watch.gd: python3 -I tools/long_read.py LOG...
import sys, json, re
MARKS = (2, 10, 15, 30, 45, 60, 74, 75)
for path in sys.argv[1:]:
    rows, pics = {}, {}
    for l in open(path, errors="replace"):
        try:
            if l.startswith("[long picture] "):
                d = json.loads(l[15:]); pics.setdefault(d["min"], {}).update(d)
            elif l.startswith("[long] {"):
                d = json.loads(l[7:]); rows[d["min"]] = d
        except ValueError:
            pass
    if not rows:
        print("==", path, "nothing"); continue
    last = max(rows)
    print("==", path, "to minute", last)
    print(" min   step  frame calib  step at speed 6 | ships alive  nodes objects orphans   MB | seen ms calls | home ms calls")
    for m in sorted(rows):
        if m not in MARKS and m != last:
            continue
        near = [rows[k] for k in range(m - 2, m + 3) if k in rows]   # five minutes, the middle one
        mid = lambda f: sorted(f(r) for r in near)[len(near) // 2]
        r, p = rows[m], pics.get(m, {})
        print("%4d %6.1f %6.1f %5.1f %10.1f       | %5d %5d %6d %7d %7d %4d | %s | %s" % (m, mid(lambda r: r["step"]), mid(lambda r: r["frame"]), mid(lambda r: r["calib"]),
            mid(lambda r: 6 * r["step"] / r["calib"]), r["ships"], r["alive"], r["nodes"], r["objects"], r["orphans"], r["mb"],
            "%4d %5d" % tuple(p["seen"][:2]) if "seen" in p else "", "%4d %5d" % tuple(p["with home"][:2]) if "with home" in p else ""))
    # what only ever grows: larger at every fifth of the match, and much larger at its end
    at = sorted(rows)
    marks = [at[int((len(at) - 1) * k / 6)] for k in range(1, 7)]
    for what in ("sizes", "by"):
        keys = set().union(*(rows[m][what] for m in marks))
        grown = []
        for k in keys:
            v = [rows[m][what].get(k, 0) for m in marks]
            if all(b >= a for a, b in zip(v, v[1:])) and v[-1] >= max(1.3 * v[0], v[0] + 30):
                grown.append((v[-1] - v[0], k, v))
        print("only ever grows,", "lists" if what == "sizes" else "nodes", "at minutes", marks)
        for d, k, v in sorted(grown, reverse=True)[:22]:
            print("   %-52s %s" % (k, v))
