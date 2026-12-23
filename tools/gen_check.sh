#!/usr/bin/env bash
# Generator check in parallel shards (tools/variety_gen_check.gd): the seed
# sweep in 3 parts, the standout-never-repeats guard and tangled space in one.
# Usage: tools/gen_check.sh [godot] [seeds]
GODOT=${1:-godot}
N=${2:-200}
T=$(mktemp -d)
P=$(( (N + 2) / 3 ))
for k in 0 1 2; do
	GEN_PART=sweep GEN_FROM=$((k * P)) GEN_SEEDS=$P timeout 5000 "$GODOT" --headless --path . -s tools/variety_gen_check.gd > "$T/sweep$k.log" 2>&1 &
done
( for p in cool tangle; do GEN_PART=$p timeout 5000 "$GODOT" --headless --path . -s tools/variety_gen_check.gd > "$T/$p.log" 2>&1; done ) &
wait
BAD=0
for f in "$T"/*.log; do
	grep -aE "^FAIL|^COVERAGE|^HOMES|^belts:|^avoid_cool|^tangle:" "$f" | sed "s/^/$(basename "$f" .log): /"
	grep -aq "VARIETY GEN .*PASSED\|VARIETY GEN OK" "$f" || BAD=$((BAD + 1))
done
[ "$BAD" -eq 0 ] && echo "GEN CHECK PASS ($N seeds)" || { echo "GEN CHECK FAIL ($BAD parts, logs in $T)"; exit 1; }
