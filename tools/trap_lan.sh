#!/usr/bin/env bash
# An antimatter trap that was towed and half emptied is the same on every
# machine, also for a friend who joins late.
# Usage: tools/trap_lan.sh [godot-binary]
GODOT="${1:-godot}"
cd "$(dirname "$0")/.." || exit 1
T=$(mktemp -d)
A="--galaxy --trap-lan --pirates=0"
timeout 110 "$GODOT" --headless --path . -- --host --name=HostBot $A --no-bot-teams --systems=4 --seed=4 --system-types=rich,rich,rich,rich --cool-kind=antimatter > "$T/host.log" 2>&1 &
for i in $(seq 60); do grep -q "^\[trap\]" "$T/host.log" && break; sleep 1; done
sleep 4
timeout 70 "$GODOT" --headless --path . -- --play --name=LateBot --trap-lan > "$T/late.log" 2>&1 &
wait
H=$(grep "^\[trap\]" "$T/host.log" | tail -n 1); L=$(grep "^\[trap\]" "$T/late.log" | tail -n 1); F=$(grep "^\[trap\]" "$T/late.log" | sed -n 2p)
echo "host: $H"; echo "friend first: $F"; echo "friend last: $L"
if [ -n "$H" ] && [ "$H" = "$L" ] && echo "$H" | grep -q "left 2" && echo "$F" | grep -q "left 3"; then echo "TRAP LAN PASS"; else echo "TRAP LAN FAIL (logs in $T)"; exit 1; fi
