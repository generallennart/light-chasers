#!/usr/bin/env bash
# LAN guard (QA r16, vision): when the host ends the game the client's menu
# says "The host ended the game."; when the host vanishes (killed) it says
# "Lost connection to the host.". Usage: tools/host_leave_lan.sh [godot]
set -uo pipefail
GODOT="${1:-godot}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FAIL=0
"$GODOT" --headless --path "$ROOT" -- --host --name=HostBot --host-leave-test=host > /tmp/lc_hl_host.log 2>&1 &
HOST=$!
sleep 2
timeout 150 "$GODOT" --headless --path "$ROOT" -- --play --name=ClientBot --host-leave-test=ended > /tmp/lc_hl_client.log 2>&1 || FAIL=1
wait $HOST
grep -h "HOSTLEAVE" /tmp/lc_hl_host.log /tmp/lc_hl_client.log
# Host killed: no goodbye, the client times out.
"$GODOT" --headless --path "$ROOT" -- --host --name=HostBot > /tmp/lc_hl_host2.log 2>&1 &
HOST=$!
sleep 2
timeout 150 "$GODOT" --headless --path "$ROOT" -- --play --name=ClientBot --host-leave-test=lost > /tmp/lc_hl_client2.log 2>&1 &
CLIENT=$!
sleep 15
kill -9 $HOST 2>/dev/null
wait $CLIENT || FAIL=1
grep -h "HOSTLEAVE" /tmp/lc_hl_client2.log
if [[ $FAIL -ne 0 ]]; then echo "HOST LEAVE TEST FAILED"; exit 1; fi
echo "HOST LEAVE TEST PASSED"
