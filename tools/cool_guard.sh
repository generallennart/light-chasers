#!/usr/bin/env bash
# The six cool things still do what their labels say (vision 23 Dec), flown by
# scripted ships: the string carries, the hole slings, the rogue planet hides
# and carries, the plate charges, the comet's tail hides, the trap is towed,
# emptied and still goes off. Three at a time, about 3 minutes.
# Usage: tools/cool_guard.sh [godot]
GODOT=${1:-godot}
T=$(mktemp -d)
one() {   # name, system type, kind, seed
	timeout 400 "$GODOT" --headless --fixed-fps 60 --path . -- --offline --galaxy --spectate --pirates=0 --no-bot-teams \
		--systems=5 --seed="$4" --system-types="$2,$2,$2,$2" --cool-kind="$3" --cool-bench > "$T/$1.log" 2>&1
	echo $? > "$T/$1.code"
}
one string rogue cosmic_string 4 & one hole blue_giant wandering_bh 6 & one planet rogue rogue_planet 4 & wait
one plate common dyson_plates 4 & one comet rich comet 4 & one trap rich antimatter 4 & wait
BAD=0
for n in string hole planet plate comet trap; do
	grep -a "^COOL DONE\|^COOL FAILED" "$T/$n.log" | sed "s/^/$n: /"
	[ "$(cat "$T/$n.code")" = 0 ] && grep -aq "^COOL DONE" "$T/$n.log" && ! grep -a "SCRIPT ERROR" "$T/$n.log" || BAD=$((BAD + 1))
done
[ "$BAD" -eq 0 ] && echo "COOL GUARD PASS" || { echo "COOL GUARD FAIL ($BAD of 6, logs in $T)"; exit 1; }
