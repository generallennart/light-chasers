#!/usr/bin/env bash
# Saved galaxies over the network: the host plays a galaxy from a code, a
# friend without any file joins LATE, both have built the same map and the
# friend's shipyard knows the team's Scrip.
# Usage: tools/galaxy_lan.sh [godot-binary] [galaxy code]   Env: MORE="--off=landing_sites" (both get it)
GODOT="${1:-godot}"
cd "$(dirname "$0")/.." || exit 1
CODE="${2:-$(GEN_SEEDS=1 GEN_FROM=5 RECIPE_CODE=1 timeout 200 "$GODOT" --headless --path . -s tools/recipe_check.gd 2>/dev/null | sed -n 's/^CODE //p')}"
[ -z "$CODE" ] && { echo "GALAXY LAN FAIL: no code"; exit 1; }
T=$(mktemp -d)
timeout 100 "$GODOT" --headless --path . -- --host --name=HostBot --galaxy "--galaxy-code=$CODE" --map-hash $MORE > "$T/host.log" 2>&1 &
for i in $(seq 60); do grep -q "^\[galaxy\] map" "$T/host.log" && break; sleep 1; done
sleep 5
timeout 60 "$GODOT" --headless --path . -- --play --name=LateBot --map-hash $MORE > "$T/late.log" 2>&1 &
for i in $(seq 55); do grep -q "^\[galaxy\] map" "$T/late.log" && break; sleep 1; done
for i in $(seq 20); do grep -q "^\[survey\] purse" "$T/late.log" && break; sleep 1; done
kill %1 %2 2>/dev/null
A=$(sed -n 's/^\[galaxy\] map //p' "$T/host.log"); B=$(sed -n 's/^\[galaxy\] map //p' "$T/late.log")
grep -h "^\[galaxy\] built" "$T"/*.log
# The merchants live on the host: a friend's shipyard once showed -9223372036854775808 Scrip.
P=$(sed -n 's/^\[survey\] purse //p' "$T/late.log" | head -1)
case "$P" in ""|*[!0-9]*) echo "GALAXY LAN FAIL: the friend's shipyard shows '$P' Scrip (logs in $T)"; exit 1;; esac
# A friend once read 60 s, no jump fuel, with two free jumps in the tanks.
J=$(sed -n 's/^\[survey\] jump //p' "$T/late.log" | head -1)
[ "$J" = "25 s" ] || { echo "GALAXY LAN FAIL: a full ship's emergency jump takes '$J' on the friend's screen (logs in $T)"; exit 1; }
if [ -n "$A" ] && [ "$A" = "$B" ]; then echo "GALAXY LAN PASS (map $A on both)"; else echo "GALAXY LAN FAIL: host '$A', friend '$B' (logs in $T)"; exit 1; fi
