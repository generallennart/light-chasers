#!/usr/bin/env bash
# LAN guard: a guest is told which Cores stand in the ship they walk in, and in no other (scripts/dev/core_lan_test.gd). Host
# and client on this machine, headless. Usage: tools/core_lan.sh [godot-binary]
set -uo pipefail
GODOT="${1:-godot}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"$GODOT" --headless --path "$ROOT" -- --host --galaxy --seed=3 --bots=0 --pirates=0 --name=HostBot --core-lan=host > /tmp/lc_corelan_host.log 2>&1 &
HOST=$!
for _ in $(seq 60); do grep -q "economy on" /tmp/lc_corelan_host.log && break; sleep 0.5; done; sleep 2
timeout 120 "$GODOT" --headless --path "$ROOT" -- --play --name=ClientBot --core-lan=client > /tmp/lc_corelan_client.log 2>&1
CS=$?
for _ in $(seq 20); do kill -0 $HOST 2>/dev/null || break; sleep 1; done; kill $HOST 2>/dev/null; wait $HOST 2>/dev/null
grep -h "^CORE\|SCRIPT ERROR" -A1 /tmp/lc_corelan_host.log /tmp/lc_corelan_client.log
if [[ $CS -ne 0 ]] || ! grep -q "^CORE HOST PASS" /tmp/lc_corelan_host.log || ! grep -q "^CORE CLIENT PASS" /tmp/lc_corelan_client.log; then echo "CORE LAN TEST FAILED"; exit 1; fi
echo "CORE LAN TEST PASSED"
