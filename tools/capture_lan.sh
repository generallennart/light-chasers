#!/usr/bin/env bash
# LAN guard: a take over the network (scripts/dev/capture_lan_test.gd). Host
# and client on this machine, headless. Usage: tools/capture_lan.sh [godot-binary] [--economy]
set -uo pipefail
GODOT="${1:-godot}"
MODE="${2:-}"   # --economy: the same with parts that cost material
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"$GODOT" --headless --path "$ROOT" -- --host --scenario=0 --bots=0 --name=HostBot --capture-lan=host $MODE > /tmp/lc_cap_host.log 2>&1 &
HOST=$!
sleep ${LAN_WAIT:-3}   # the host is up (a busy machine needs more)
timeout 270 "$GODOT" --headless --path "$ROOT" -- --play --name=ClientBot --race=slug --capture-lan=client $MODE > /tmp/lc_cap_client.log 2>&1
CS=$?
for _ in $(seq 20); do kill -0 $HOST 2>/dev/null || break; sleep 1; done; kill $HOST 2>/dev/null; wait $HOST 2>/dev/null
grep -h "^CAPTURE\|SCRIPT ERROR" -A1 /tmp/lc_cap_host.log /tmp/lc_cap_client.log
if [[ $CS -ne 0 ]] || ! grep -q "^CAPTURE HOST PASS" /tmp/lc_cap_host.log || ! grep -q "^CAPTURE CLIENT PASS" /tmp/lc_cap_client.log; then echo "CAPTURE LAN TEST FAILED"; exit 1; fi
echo "CAPTURE LAN TEST PASSED"
