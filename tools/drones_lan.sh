#!/usr/bin/env bash
# LAN guard: drones flying outside, seen and shot at by the second player (scripts/dev/drones_lan_test.gd). Host
# and client on this machine, headless. Usage: tools/drones_lan.sh [godot-binary]
set -uo pipefail
GODOT="${1:-godot}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"$GODOT" --headless --path "$ROOT" -- --host --scenario=0 --bots=0 --name=HostBot --drones-lan=host > /tmp/lc_dron_host.log 2>&1 &
HOST=$!
sleep ${LAN_WAIT:-3}   # the host is up (a busy machine needs more)
timeout 270 "$GODOT" --headless --path "$ROOT" -- --play --name=ClientBot --drones-lan=client > /tmp/lc_dron_client.log 2>&1
CS=$?
for _ in $(seq 20); do kill -0 $HOST 2>/dev/null || break; sleep 1; done; kill $HOST 2>/dev/null; wait $HOST 2>/dev/null
grep -h "^DRONES\|SCRIPT ERROR" -A1 /tmp/lc_dron_host.log /tmp/lc_dron_client.log
if [[ $CS -ne 0 ]] || ! grep -q "^DRONES HOST PASS" /tmp/lc_dron_host.log || ! grep -q "^DRONES CLIENT PASS" /tmp/lc_dron_client.log; then echo "DRONES LAN TEST FAILED"; exit 1; fi
echo "DRONES LAN TEST PASSED"
