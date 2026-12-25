#!/usr/bin/env bash
# LAN guard: what a pirate nest holds, told and loaded (scripts/dev/nest_lan_test.gd). Host
# and client on this machine, headless. Usage: tools/nest_lan.sh [godot-binary]
set -uo pipefail
GODOT="${1:-godot}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"$GODOT" --headless --path "$ROOT" -- --host --galaxy --seed=3 --bots=0 --name=HostBot --nest-lan=host > /tmp/lc_nest_host.log 2>&1 &
HOST=$!
for _ in $(seq 60); do grep -q "economy on" /tmp/lc_nest_host.log && break; sleep 0.5; done; sleep 2
timeout 120 "$GODOT" --headless --path "$ROOT" -- --play --name=ClientBot --nest-lan=client > /tmp/lc_nest_client.log 2>&1
CS=$?
for _ in $(seq 20); do kill -0 $HOST 2>/dev/null || break; sleep 1; done; kill $HOST 2>/dev/null; wait $HOST 2>/dev/null
grep -h "^NEST\|SCRIPT ERROR" -A1 /tmp/lc_nest_host.log /tmp/lc_nest_client.log
if [[ $CS -ne 0 ]] || ! grep -q "^NEST HOST PASS" /tmp/lc_nest_host.log || ! grep -q "^NEST CLIENT PASS" /tmp/lc_nest_client.log; then echo "NEST LAN TEST FAILED"; exit 1; fi
echo "NEST LAN TEST PASSED"
