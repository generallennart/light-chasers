#!/usr/bin/env bash
# The big systems do what their words say (variety bench): the merging holes'
# gas, the devourer's stream, the boson star's halo, the white hole's thrown
# rock. Usage: tools/big_names.sh [godot]
GODOT=${1:-godot}
BAD=0
one() {   # type, checks
	local log; log=$(mktemp)
	timeout 700 "$GODOT" --headless --fixed-fps 20 --path . -- --offline --spectate --no-bot-teams --pirates=0 --seed=5 \
		"--system-types=,$1," "--variety-bench=$2" > "$log" 2>&1
	grep -a "VARIETY BENCH" "$log"
	if grep -aq "VARIETY BENCH .* FAIL$" "$log" || ! grep -aqE "VARIETY BENCH DONE ([1-9][0-9]*)/\1" "$log"; then
		echo "BIG NAMES FAILED at $1"; BAD=1
	fi
}
one white_hole thrown,erupt
one boson halo
one merging_bh gas
one devourer gas
[ $BAD -eq 0 ] && echo "BIG NAMES PASS"
exit $BAD
