#!/usr/bin/env bash
# A whole bot match with scripts/dev/long_watch.gd: what it weighs, minute by minute.
# About twice as long as the match itself: fly it on GitHub (branch long-match-soak).
# tools/long_match.sh GODOT OUTDIR SEED [teams] [minutes] [friend's minute: joins then, stays 4]
set -u
GODOT="$1"; OUT="$2"; SEED="$3"; TEAMS="${4:-4}"; MIN="${5:-75}"; FRIEND="${6:-}"
cd "$(dirname "$0")/.."; mkdir -p "$OUT"
run() { xvfb-run -a -s "-screen 0 1280x720x24" "$GODOT" "${F[@]}" --rendering-driver opengl3 --path . --resolution 1280x720 -- "$@"; }
WAY=--offline; [ -n "$FRIEND" ] && WAY=--host
F=(--fixed-fps 30)
run $WAY --galaxy --economy --no-loading --bot-teams --bots=1 --teams="$TEAMS" --systems=5 --quality=0 \
	--seed="$SEED" --long-watch="$MIN" --long-pictures > "$OUT/host.log" 2>&1 & HOST=$!
if [ -n "$FRIEND" ]; then
	while kill -0 $HOST 2>/dev/null && ! grep -aq "^\[long\] .*\"min\":$FRIEND," "$OUT/host.log"; do sleep 2; done
	F=()
	run --join=127.0.0.1 --name=Bob --no-loading --quality=0 --lan-watch --lan-pace --long-watch=999 > "$OUT/friend.log" 2>&1 &
fi
wait $HOST
pkill -f -- --name=Bob
grep -a '^\[long' "$OUT/host.log" | grep -ao '"min":[0-9]*\|"step":[0-9.]*\|"frame":[0-9.]*\|"calib":[0-9.]*\|"alive":[0-9]*\|"mb":[0-9]*\|"nodes":[0-9]*\|"seen":.*\|"with home":.*' | paste -sd' ' | sed 's/"alive"/\n&/g'
grep -ah 'SCRIPT ERROR' -A2 "$OUT"/*.log | sort | uniq -c | sort -rn | head -8
