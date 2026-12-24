#!/usr/bin/env bash
# Straight costs at most 3.3 clear ways, nobody dies or stands on it, and the
# clear way costs no hull, in every system type (vision 24 Dec 2026). A Dart
# flies both from gate to gate; a flight takes a few minutes, four at a time.
# Usage: tools/cross_guard.sh [godot] [seeds, comma list] [types, comma list or "all"]
GODOT=${1:-godot}
SEEDS=${2:-1}
TYPES=${3:-all}
# No way to judge in two of them: the lone black hole is what a devourer leaves
# (its gates are dead), tangled space is a chain of hollows.
if [ "$TYPES" = all ]; then
	TYPES=$(grep -E '^	"[a-z_]+": \{"name".*"group"' scripts/galaxy/system_types.gd | grep -v '"lone_bh"\|"tangle"' | sed -E 's/^	"([a-z_]+)".*/\1/' | paste -sd,)
fi
T=$(mktemp -d)
fly() {
	timeout 1200 "$1" --headless --fixed-fps 60 --path . -- --offline --galaxy --spectate --pirates=0 --no-bot-teams \
		--systems=3 --seed="$3" --system-types="common,$4,common" --cross-bench=all > "$2/$4.$3.log" 2>&1
	local c=$?
	grep -h "CROSS WAYS\|CROSS BOTS\|CROSS FAILED" "$2/$4.$3.log" || echo "CROSS WAYS OVER $4 seed $3: no result (exit $c)"
}
export -f fly
for s in ${SEEDS//,/ }; do for t in ${TYPES//,/ }; do echo "$s $t"; done; done |
	xargs -P 4 -L 1 bash -c 'fly "$0" "$1" "$2" "$3"' "$GODOT" "$T" | tee "$T/all"
if grep -q "OVER\|FAILED" "$T/all" || ! [ -s "$T/all" ]; then echo "CROSS GUARD FAIL"; exit 1; fi
echo "CROSS GUARD PASS"
