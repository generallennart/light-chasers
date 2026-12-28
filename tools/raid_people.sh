#!/bin/bash
# The Outpost raid flown by people (dev): lines "NAME SEED args" on stdin, three at a time.
#   echo "V5 7 --qa-ship=Vanguard" | tools/raid_people.sh OUTDIR
# args: --qa-ship= --qa-crew=N (gunners) --qa-carry=N (-1: the last gunner fetches)
#       --qa-wing=Ranger:2 --qa-wing-carry=N --qa-near=200 --qa-home
export OUT=${1:-/tmp/raid}; export ROOT=$(cd "$(dirname "$0")/.." && pwd); mkdir -p "$OUT"
run() {
	n=$1; s=$2; shift 2; mkdir -p "$OUT/$n"; cd "$ROOT"
	timeout ${LIMIT:-2400} xvfb-run -a -s "-screen 0 1280x720x24" godot --rendering-driver opengl3 --fixed-fps 20 --path . --resolution 1280x720 -- \
		--offline --quality=0 --qa-dark --galaxy --seed=$s --pirates=0 --no-bot-teams --no-loading --bots=0 --qa-ticks=20 "$@" \
		--playtest=qa --qa-scene=raid --qa-core-near --qa-secs=${SECS:-600} --qa-near=200 --shots="$OUT/$n/s" > "$OUT/$n.log" 2>&1
	echo "$n: $(grep -E '"core_state"' "$OUT/$n.log" | grep -oE '"since_first_shot":[-0-9.]+,"state":"[a-z_]+"' | tr '\n' ' ')"
}
export -f run
xargs -P${P:-3} -L1 bash -c 'run "$@"' _
