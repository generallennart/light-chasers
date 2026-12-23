#!/usr/bin/env bash
# Dust guard (QA R17 + vision): a new player holding Shift from each home
# Outpost straight at each home gate is never killed (cruise drops out at a
# dust edge, under grit speed). Legs with dust within 2 km of the line are
# flown; the rest print CLEAR. N seeds (default 50), 4 runs in parallel.
# Usage: tools/dust_guard.sh [godot] [seeds] [first seed]
GODOT=${1:-godot}
N=${2:-50}
S0=${3:-0}
T=$(mktemp -d)
run() {
	local sd=$1
	timeout 2400 "$GODOT" --headless --path . --fixed-fps 60 -- --offline --galaxy --seed=$sd --systems=$((3 + sd % 3)) --pirates=0 --no-bot-teams --dust-guard > "$T/$sd.log" 2>&1
	echo "exit $?" >> "$T/$sd.log"
}
for ((i = 0; i < N; i++)); do
	run $((S0 + i)) &
	if (( (i + 1) % 4 == 0 )); then wait; fi
done
wait
FAIL=0
for f in "$T"/*.log; do
	if ! grep -q "DUST DONE fails 0" "$f" || grep -q "DUST LINE GUARD FAIL\|CLEAR WAY GUARD FAIL" "$f"; then
		FAIL=$((FAIL + 1)); echo "DUST GUARD seed $(basename "$f" .log) FAILED:"; grep -h "^DUST\|SCRIPT ERROR\|^exit" "$f" | tail -6
	fi
done
FLOWN=$(grep -h "^DUST .* cruise gate" "$T"/*.log | wc -l)
CLEAR=$(grep -h "CLEAR line" "$T"/*.log | wc -l)
grep -h "^DUST .* cruise gate" "$T"/*.log
echo "DUST GUARD: $N seeds, $FLOWN legs flown near dust, $CLEAR clear legs, $FAIL failed seeds"
[ "$FAIL" -eq 0 ] && echo "DUST GUARD PASS" || { echo "DUST GUARD FAIL"; exit 1; }
