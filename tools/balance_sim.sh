#!/usr/bin/env bash
# Runs a headless bot-vs-bot battle much faster than real time and prints
# median time-to-kill per ship class. Usage: tools/balance_sim.sh [godot] [seconds]
set -euo pipefail
GODOT="${1:-godot}"; SECS="${2:-1200}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"$GODOT" --headless --fixed-fps 60 --path "$ROOT" -- --host --sim="$SECS" 2>/dev/null \
  | grep '"time_to_kill"' | sed 's/^\[fight\] //' \
  | python3 -c '
import json, sys, statistics as st
by = {}
for line in sys.stdin:
    d = json.loads(line); by.setdefault(d["ship"], []).append(d["seconds"])
for ship, v in sorted(by.items()):
    print(f"{ship:20s} kills={len(v):3d}  median TTK={st.median(v):6.1f}s  (min {min(v):.1f}, max {max(v):.1f})")
'
