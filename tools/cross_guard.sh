#!/usr/bin/env bash
# Straight costs at most 3.3 clear ways, nobody dies or stands on it, and the
# clear way costs no hull, in every system type (vision 24 Dec 2026). A Dart
# flies both from gate to gate; a flight takes a few minutes, four at a time.
# Usage: tools/cross_guard.sh [godot] [seeds, comma list] [types, comma list or "all", or "more": only the maps below]
GODOT=${1:-godot}
SEEDS=${2:-1}
TYPES=${3:-all}
# No way to judge in two of them: the lone black hole is what a devourer leaves
# (its gates are dead), tangled space is a chain of hollows.
if [ "$TYPES" = all ]; then
	TYPES=$(grep -E '^	"[a-z_]+": \{"name".*"group"' scripts/galaxy/system_types.gd | grep -v '"lone_bh"\|"tangle"' | sed -E 's/^	"([a-z_]+)".*/\1/' | paste -sd,)
fi
# Maps where a type once cost too much and the usual three systems do not show it:
# an orange dwarf among five (4 to 5 clear ways), a broken planet between four gates.
MORE=
if [ "${3:-all}" = all ] || [ "$TYPES" = more ]; then
	MORE="10 rich 5 common,shattered,common,shattered,rich
1 shattered 5 common,common,common,common,shattered --teams=4 --cross-gates=0,1"
fi
[ "$TYPES" = more ] && TYPES=
T=$(mktemp -d)
fly() {
	local n=${5:-3}
	timeout 1200 env CROSS_ONLY="$4" "$1" --headless --fixed-fps 60 --path . -- --offline --galaxy --spectate --pirates=0 --no-bot-teams \
		--systems="$n" --seed="$3" --system-types="${6:-common,$4,common}" --cross-bench=all "${@:7}" > "$2/$4.$3.$n.log" 2>&1
	local c=$?
	grep -h "CROSS WAYS\|CROSS BOTS\|CROSS FAILED" "$2/$4.$3.$n.log" || echo "CROSS WAYS OVER $4 seed $3: no result (exit $c)"
}
export -f fly
{ for s in ${SEEDS//,/ }; do for t in ${TYPES//,/ }; do echo "$s $t"; done; done; [ -n "$MORE" ] && echo "$MORE"; } |
	xargs -P 4 -L 1 bash -c 'fly "$0" "$@"' "$GODOT" "$T" | tee "$T/all"
if grep -q "OVER\|FAILED" "$T/all" || ! [ -s "$T/all" ]; then echo "CROSS GUARD FAIL"; exit 1; fi
echo "CROSS GUARD PASS"
