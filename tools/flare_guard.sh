#!/usr/bin/env bash
# Flare guard (vision 23 Dec): 14 points on a binary hole's routes and in its
# rock ring. A ship that reaches shade within the warning is unhurt, one that
# does not loses hull but never the ship. Dart and Gleaner, hiding and not.
# Usage: tools/flare_guard.sh [godot]
GODOT=${1:-godot}
T=$(mktemp -d)
for d in Dart Gleaner; do
	for f in "" --shelter-fly; do
		timeout 1200 "$GODOT" --headless --path . --fixed-fps 30 -- --offline --galaxy --spectate --seed=3 --system-types=binary_bh,binary_bh,binary_bh --no-bot-teams --pirates=0 --flare-shelter --shelter-design=$d $f > "$T/$d$f.log" 2>&1 &
	done
done
wait
# Bigger blasts (nova, giant eruption): nobody hides, nobody dies.
for c in "cataclysmic 2" "lbv 3"; do
	set -- $c
	timeout 1200 "$GODOT" --headless --path . --fixed-fps 30 -- --offline --galaxy --spectate --seed=$2 --system-types=$1,$1,$1 --no-bot-teams --pirates=0 --flare-shelter --shelter-design=Dart --shelter-fly > "$T/$1.log" 2>&1 &
done
# G: shields protect the hull. A Vanguard nose-on keeps its hull in a flare.
timeout 1200 "$GODOT" --headless --path . --fixed-fps 30 -- --offline --galaxy --spectate --seed=3 --system-types=binary_bh,binary_bh,binary_bh --no-bot-teams --pirates=0 --flare-shelter --shelter-design=Vanguard --shelter-face --shelter-points=4 > "$T/face.log" 2>&1 &
wait
BAD=0
for f in "$T"/*.log; do
	grep -h "^SHELTER BAD\|^SHELTER seconds\|^SHELTER DONE" "$f"
	grep -q "^SHELTER DONE.*: 0 of" "$f" || BAD=$((BAD + 1))
done
[ "$BAD" -eq 0 ] && echo "FLARE GUARD PASS" || { echo "FLARE GUARD FAIL ($BAD runs, logs in $T)"; exit 1; }
