#!/usr/bin/env bash
# One fight seen from both computers: a host with ships that shoot each other to
# pieces (step_bench.gd, brawl) and a joined friend on this machine, both headless.
# Every half second both write down each ship (lan_watch.gd); the two lists must
# agree, and on both every part must wear the paint its state asks for
# (paint_guard.gd). Run it alone. Usage: tools/lan_fight.sh [godot] [seconds] [seed]
# JOIN=20: the friend comes in the middle of the fight.
set -uo pipefail
GODOT="${1:-godot}"; SECS="${2:-40}"; SEED="${3:-3}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
D=$(mktemp -d); PIDS=()
trap 'kill -9 "${PIDS[@]}" 2>/dev/null; rm -rf "$D"' EXIT
"$GODOT" --headless --path "$ROOT" -- --host --galaxy --economy --bot-teams --bots=2 --quality=0 --no-loading --seed="$SEED" --name=Hanna \
	--step-bench=12 --step-scene=brawl --step-warm=12 --step-secs="$SECS" --lan-watch --paint-guard > "$D/host.log" 2>&1 & HOST=$!; PIDS+=($HOST)
sleep "${JOIN:-4}"
"$GODOT" --headless --path "$ROOT" -- --join=127.0.0.1 --name=Bob --lan-watch --paint-guard > "$D/friend.log" 2>&1 & PIDS+=($!)
for _ in $(seq $((SECS + 90))); do kill -0 $HOST 2>/dev/null || break; sleep 1; done
grep -h '"event":"join"' "$D/host.log" | tail -2 | cut -c1-160
grep -h '\[step\] \(ships\|parts\|a step\)' "$D/host.log"
grep -ah "SCRIPT ERROR" -A2 "$D"/*.log | head -8
grep -ah "^\[paint\] FAULT" "$D"/*.log | head -8 | cut -c1-240
for f in "$D"/*.log; do grep -a "^\[paint\] [0-9]" "$f" | tail -1 | grep -v " 0 parts" | grep -q " 0 faults" || { echo "LAN FIGHT FAILED: paint"; exit 1; }; done
[ -n "${KEEP:-}" ] && cp "$D"/*.log "$KEEP"/
python3 -I - "$D" <<'P' && echo "LAN FIGHT PASSED" || { echo "LAN FIGHT FAILED"; exit 1; }
import json, sys
def read(n):
    return {w["beat"]: w["ships"] for w in (json.loads(l[8:]) for l in open(f"{sys.argv[1]}/{n}.log", errors="replace") if l.startswith("[watch] {") and l.rstrip().endswith("}"))}
h, f = read("host"), read("friend")
beats = [b for b in sorted(f) if b in h and b - 1 in h and b - 2 in h]
assert len(beats) > 30, "the two were hardly in one match: %d moments" % len(beats)
beats = beats[6:]   # a friend who has just come still gets the first states
same = {}
far, seen, hurt = [], 0, 0
for b in beats:
    for i, s in f[b].items():
        was = [h[k][i] for k in (b, b - 1, b - 2) if i in h[k]]   # it may know a thing up to a second late
        if not was:
            continue
        seen += 1
        hurt += any(x <= 0 for x in s["hp"])
        for k in ("alive", "wreck", "sys", "types", "hp", "on", "store", "arcs", "target", "kinds", "sees", "thrust"):
            same.setdefault(k, []).append(any(w[k] == s[k] for w in was))
        ps = [w["p"] for w in was if w["sys"] == s["sys"]]
        d = lambda a, c: sum((x - y) ** 2 for x, y in zip(a, c)) ** .5
        if len(ps) > 1:   # how far off the way the host's ship flew
            best = 1e9
            for a, c in zip(ps, ps[1:]):
                n = sum((y - x) ** 2 for x, y in zip(a, c))
                k = max(0, min(1, sum((q - x) * (y - x) for q, x, y in zip(s["p"], a, c)) / n)) if n else 0
                best = min(best, d(s["p"], [x + (y - x) * k for x, y in zip(a, c)]))
            far.append(best)
far.sort()
print("%d moments, %d ships looked at, %d of them with lost parts" % (len(beats), seen, hurt))
print("the friend knows the same (%): " + ", ".join("%s %.1f" % (k, 100 * sum(v) / len(v)) for k, v in same.items()))
print("off the host's way: median %.2f m, 95 of 100 under %.2f m, most %.1f m" % (far[len(far) // 2], far[int(len(far) * .95)], far[-1]))
assert hurt > 20, "nothing was shot to pieces"
bad = [k for k in ("alive", "sys", "types", "hp", "on", "kinds") if sum(same[k]) < 0.98 * len(same[k])]
assert not bad, "the friend sees something else: %s" % bad
assert far[int(len(far) * .95)] < 5.0, "ships are not where they are"
P
