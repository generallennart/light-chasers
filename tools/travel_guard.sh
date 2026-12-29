#!/usr/bin/env bash
# Travel guard (QA R18 item 4, vision 2026-12-23): big ships are slow to turn
# and slow in a fight, not slow to travel. Every offered preset flies from the
# home Outpost to its farthest home gate in at most 1.5x the Dart's time.
# Fails when Galaxy.cruise_floor is gone (EXTRA=--no-cruise-floor shows it:
# Vanguard 3.7x, Citadel 4.6x).
# Shut-in home (way round with 8 corners): tools/travel_guard.sh godot 6 Dart,Ranger,Lancer,Vanguard
# fails when a cloud slows ships outside its drawn shape (Ranger, Lancer 2.0x).
# Usage: tools/travel_guard.sh [godot] [seeds, comma list] [presets, comma list or "all"]
# Full round (vision's rule): tools/travel_guard.sh godot 2,3,5,7,8,9,10,11,12,34 all
GODOT=${1:-godot}
SEEDS=${2:-3,10,12}
SHIPS=${3:-all}
ONLY=()
[ "$SHIPS" != all ] && ONLY=("--travel-only=$SHIPS")
T=$(mktemp -d)
i=0
for sd in ${SEEDS//,/ }; do
	(timeout 2400 "$GODOT" --headless --path . --fixed-fps 60 -- --offline --galaxy --spectate --pirates=0 --seed=$sd --travel-bench --travel-secs=900 --travel-quick "${ONLY[@]}" $EXTRA > "$T/$sd.log" 2>&1) &
	i=$((i + 1))
	if ((i % 3 == 0)); then wait; fi
done
wait
FAIL=0
for sd in ${SEEDS//,/ }; do
	grep -h "^TRAVEL" "$T/$sd.log" | grep -v "^TRAVEL t " | cut -c1-200
	if ! grep -q "^TRAVEL DONE .* 0 of \|^TRAVEL DONE .* SKIPPED" "$T/$sd.log"; then
		FAIL=$((FAIL + 1)); echo "TRAVEL GUARD seed $sd FAILED"; grep -h "SCRIPT ERROR" "$T/$sd.log" | head -3
	fi
done
[ "$FAIL" -eq 0 ] && echo "TRAVEL GUARD PASS" || { echo "TRAVEL GUARD FAIL"; exit 1; }
