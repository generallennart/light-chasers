#!/usr/bin/env bash
# Travel guard (QA R18 item 4, vision 2026-12-23): big ships are slow to turn
# and slow in a fight, not slow to travel. Every offered preset flies from the
# home Outpost to its farthest home gate in at most 1.5x the Dart's time.
# Fails when Galaxy.cruise_floor is gone (Vanguard 3.7x, Citadel 4.6x).
# Usage: tools/travel_guard.sh [godot] [seeds, comma list] [presets, comma list or "all"]
# Full round (vision's rule): tools/travel_guard.sh godot 1,2,3,4,5,6,7,8,9,10 all
GODOT=${1:-godot}
SEEDS=${2:-1,2,34}
SHIPS=${3:-Dart,Vanguard,Citadel,Wasp,Anvil,Mallet,Tug}
ONLY=()
[ "$SHIPS" != all ] && ONLY=("--travel-only=$SHIPS")
T=$(mktemp -d)
i=0
for sd in ${SEEDS//,/ }; do
	(timeout 2400 "$GODOT" --headless --path . --fixed-fps 60 -- --offline --galaxy --spectate --pirates=0 --seed=$sd --travel-bench --travel-secs=900 "${ONLY[@]}" > "$T/$sd.log" 2>&1) &
	i=$((i + 1))
	if ((i % 3 == 0)); then wait; fi
done
wait
FAIL=0
for sd in ${SEEDS//,/ }; do
	grep -h "^TRAVEL" "$T/$sd.log" | grep -v "^TRAVEL t " | cut -c1-200
	if ! grep -q "^TRAVEL DONE .* 0 of " "$T/$sd.log"; then
		FAIL=$((FAIL + 1)); echo "TRAVEL GUARD seed $sd FAILED"; grep -h "SCRIPT ERROR" "$T/$sd.log" | head -3
	fi
done
[ "$FAIL" -eq 0 ] && echo "TRAVEL GUARD PASS" || { echo "TRAVEL GUARD FAIL"; exit 1; }
