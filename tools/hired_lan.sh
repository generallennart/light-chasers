#!/usr/bin/env bash
# LAN guard: buying a crewmate, leaving the helm (scripts/dev/hired_lan_test.gd). Host
# and client on this machine, headless. Usage: tools/hired_lan.sh [godot-binary]
set -uo pipefail
GODOT="${1:-godot}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"$GODOT" --headless --path "$ROOT" -- --host --galaxy --bots=0 --name=HostBot --hired-lan=host --ready-loads > /tmp/lc_hired_host.log 2>&1 &
HOST=$!
for _ in $(seq 60); do grep -q "economy on" /tmp/lc_hired_host.log && break; sleep 0.5; done; sleep 2
timeout 120 "$GODOT" --headless --path "$ROOT" -- --play --name=ClientBot --hired-lan=client > /tmp/lc_hired_client.log 2>&1
CS=$?
for _ in $(seq 20); do kill -0 $HOST 2>/dev/null || break; sleep 1; done; kill $HOST 2>/dev/null; wait $HOST 2>/dev/null
grep -h "^HIRED\|SCRIPT ERROR" -A1 /tmp/lc_hired_host.log /tmp/lc_hired_client.log
if [[ $CS -ne 0 ]] || ! grep -q "^HIRED HOST PASS" /tmp/lc_hired_host.log || ! grep -q "^HIRED CLIENT PASS" /tmp/lc_hired_client.log; then echo "HIRED LAN TEST FAILED"; exit 1; fi
echo "HIRED LAN TEST PASSED"
