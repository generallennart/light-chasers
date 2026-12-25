#!/usr/bin/env bash
# LAN guard: buying an addition to the Outpost (scripts/dev/roof_lan_test.gd). Host
# and client on this machine, headless. Usage: tools/roof_lan.sh [godot-binary]
set -uo pipefail
GODOT="${1:-godot}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"$GODOT" --headless --path "$ROOT" -- --host --galaxy --seed=3 --bots=0 --pirates=0 --outpost-additions --name=HostBot --roof-lan=host > /tmp/lc_roof_host.log 2>&1 &
HOST=$!
for _ in $(seq 60); do grep -q "economy on" /tmp/lc_roof_host.log && break; sleep 0.5; done; sleep 2
timeout 120 "$GODOT" --headless --path "$ROOT" -- --play --name=ClientBot --roof-lan=client > /tmp/lc_roof_client.log 2>&1
CS=$?
for _ in $(seq 20); do kill -0 $HOST 2>/dev/null || break; sleep 1; done; kill $HOST 2>/dev/null; wait $HOST 2>/dev/null
grep -h "^ROOF\|SCRIPT ERROR" -A1 /tmp/lc_roof_host.log /tmp/lc_roof_client.log
if [[ $CS -ne 0 ]] || ! grep -q "^ROOF HOST PASS" /tmp/lc_roof_host.log || ! grep -q "^ROOF CLIENT PASS" /tmp/lc_roof_client.log; then echo "ROOF LAN TEST FAILED"; exit 1; fi
echo "ROOF LAN TEST PASSED"
