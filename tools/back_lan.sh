#!/usr/bin/env bash
# LAN guard (QA round 48): a friend whose game crashed and who joins again
# under the same name, before the old connection ran out, gets the old team,
# ship and seat, and nobody counts twice. Usage: tools/back_lan.sh [godot]
set -uo pipefail
GODOT="${1:-godot}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
D=$(mktemp -d); PIDS=()
trap 'kill -9 "${PIDS[@]}" 2>/dev/null; rm -rf "$D"' EXIT
joins() { grep -a '"event":"join"' "$D/host.log" | grep -c "\"who\":\"$1\""; }
until_joined() { for _ in $(seq 200); do [ "$(joins "$1")" -ge "$2" ] && return 0; sleep 0.3; done; return 1; }
"$GODOT" --headless --path "$ROOT" -- --host --scenario=0 --name=Hanna > "$D/host.log" 2>&1 & PIDS+=($!)
sleep 4
"$GODOT" --headless --path "$ROOT" -- --join=127.0.0.1 --name=Ann > "$D/ann.log" 2>&1 & PIDS+=($!)
until_joined Ann 1
"$GODOT" --headless --path "$ROOT" -- --join=127.0.0.1 --name=Bob > "$D/bob.log" 2>&1 & BOB=$!; PIDS+=($BOB)
until_joined Bob 1
sleep 4   # its game is up and speaks
kill -9 $BOB; sleep 2
"$GODOT" --headless --path "$ROOT" -- --join=127.0.0.1 --name=Bob > "$D/bob2.log" 2>&1 & PIDS+=($!)
until_joined Bob 2
sleep 1
grep -a '"event":"join"' "$D/host.log"
grep -ah "SCRIPT ERROR" -A2 "$D"/*.log | head -8
python3 - "$D/host.log" <<'P' && echo "BACK LAN TEST PASSED" || { echo "BACK LAN TEST FAILED"; exit 1; }
import json, re, sys
j = [json.loads(re.search(r"\{.*\}", l)[0]) for l in open(sys.argv[1], errors="replace") if '"event":"join"' in l]
b = [e for e in j if e["who"] == "Bob"]
assert len(b) == 2, "Bob never came back"
assert b[1]["back"] and all(b[0][k] == b[1][k] for k in ("team", "ship", "seat")), "Bob did not get the old place"
assert b[1]["players"] == 3, "somebody counts twice"
P
