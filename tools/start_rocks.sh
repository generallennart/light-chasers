#!/bin/bash
# No bot may fly into a rock in the first 25 s of a match (QA round 43: in
# galaxy 57 a Dart did so at 166 m/s, every time; it saw rocks 80 m ahead only).
#   tools/start_rocks.sh [SEED...]
cd "$(dirname "$0")/.."
GODOT=${GODOT:-godot}
bad=0
for s in ${@:-57 1 2}; do
	log=$(mktemp)
	timeout 280 "$GODOT" --headless --fixed-fps 60 --quit-after 1500 --path . -- --offline --galaxy --spectate --seed="$s" > "$log" 2>&1
	if ! grep -q '"event":"team_spawned"' "$log"; then
		echo "START ROCKS seed $s: the match never began"; tail -5 "$log"; bad=1
	elif grep '"event":"rock_impact"' "$log"; then
		echo "START ROCKS seed $s: FAILED"; bad=1
	else
		echo "START ROCKS seed $s: ok"
	fi
	rm -f "$log"
done
exit $bad
