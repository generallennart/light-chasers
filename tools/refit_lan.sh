#!/usr/bin/env bash
# LAN guard: the ship the second player is aboard is changed (scripts/dev/refit_lan_test.gd). Host
# and client on this machine, headless. Usage: tools/refit_lan.sh [godot-binary]
set -uo pipefail
GODOT="${1:-godot}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"$GODOT" --headless --path "$ROOT" -- --host --scenario=0 --bots=0 --name=HostBot --refit-lan=host > /tmp/lc_refit_host.log 2>&1 &
HOST=$!
sleep ${LAN_WAIT:-3}   # the host is up (a busy machine needs more)
timeout 120 "$GODOT" --headless --path "$ROOT" -- --play --name=ClientBot --refit-lan=client > /tmp/lc_refit_client.log 2>&1
CS=$?
for _ in $(seq 20); do kill -0 $HOST 2>/dev/null || break; sleep 1; done; kill $HOST 2>/dev/null; wait $HOST 2>/dev/null
grep -h "^REFITLAN\|SCRIPT ERROR" -A6 /tmp/lc_refit_host.log /tmp/lc_refit_client.log
if [[ $CS -ne 0 ]] || ! grep -q "^REFITLAN HOST PASS" /tmp/lc_refit_host.log || ! grep -q "^REFITLAN CLIENT PASS" /tmp/lc_refit_client.log; then echo "REFIT LAN TEST FAILED"; exit 1; fi
echo "REFIT LAN TEST PASSED"
