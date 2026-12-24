#!/usr/bin/env bash
# What every kind of system costs to draw, on each graphics level, against the
# same view with nothing in it (scripts/dev/system_cost.gd). Two runs at a time,
# each on its own two processor cores: about an hour for all of it.
# tools/system_cost.sh godot OUT.txt [levels] [types] [spot: gate, centre, inside, belt]
set -u
GODOT="${1:-godot}"; OUT="${2:-/tmp/system_cost.txt}"; LEVELS="${3:-0 1 2}"   # Low, Medium, High
TYPES="${4:-common rich brown_dwarf red_giant binary dwarf nebula rogue blue_giant flare wolf_rayet pulsar magnetar blackhole white_hole strange shattered cepheid carbon_star protoplanetary planetary_nebula cataclysmic lbv microquasar red_dwarf quiet_nebula wide_binary boson tangle tzo black_widow devourer binary_bh merging_bh colliding_wind lone_bh}"
SPOT="${5:-}"
cd "$(dirname "$0")/.."
one() { # cores level a b (the slots between them can be homes, where not every kind may stand)
	local w; w=$(mktemp -d)
	LP_NUM_THREADS=2 timeout 900 taskset -c "$1" xvfb-run -a -s "-screen 0 1280x720x24" "$GODOT" --path . --rendering-driver opengl3 --resolution 1280x720 --fixed-fps 20 -- \
		--offline --galaxy --quality="$2" --pirates=0 --no-bot-teams --systems=5 --seed=1 --system-types="common,$3,common,$4,common" --system-cost="$3,$4" ${SPOT:+--system-cost-at=$SPOT} > "$w/log" 2>&1
	grep "^SYSTEM COST" "$w/log" >> "$OUT" || echo "NO RESULT $2 $3 $4: $w/log" >> "$OUT"
}
lane() { # cores, which of two
	local k=0
	for level in $LEVELS; do
		set -- "$1" "$2"
		local list=($TYPES)
		for ((i = 0; i < ${#list[@]}; i += 2)); do
			if ((k++ % 2 == $2)); then one "$1" "$level" "${list[i]}" "${list[i+1]:-common}"; fi
		done
	done
}
lane 0,1 0 & lane 2,3 1 & wait
