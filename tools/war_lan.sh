#!/usr/bin/env bash
# LAN guard: a joined player buys an antimatter warhead at the dock, sees each
# step and switches to it (warhead_dock.gd). Host and client on this machine, headless; no other Godot
# may run (shared discovery port). Usage: tools/war_lan.sh [godot-binary]
set -uo pipefail
GODOT="${1:-godot}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"$GODOT" --headless --path "$ROOT" -- --host --galaxy --name=HostBot --war-test=host > /tmp/lc_war_host.log 2>&1 &
HOST=$!
sleep ${LAN_WAIT:-3}   # the host is up (a busy machine needs more)
timeout 200 "$GODOT" --headless --path "$ROOT" -- --play --name=ClientBot --war-test=client > /tmp/lc_war_client.log 2>&1
kill $HOST 2>/dev/null; wait $HOST 2>/dev/null
grep -h "WAR" /tmp/lc_war_client.log
grep -h "SCRIPT ERROR" -A2 /tmp/lc_war_host.log /tmp/lc_war_client.log | head -12
if grep -q "WAR CLIENT PASS" /tmp/lc_war_client.log && ! grep -q "SCRIPT ERROR" /tmp/lc_war_host.log /tmp/lc_war_client.log; then
  echo "WAR TEST PASSED"
else
  echo "WAR TEST FAILED"; exit 1
fi
