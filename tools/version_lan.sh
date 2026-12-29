#!/usr/bin/env bash
# LAN guard: a friend with another version is told so and does not get into the match,
# one with the same version does. Headless. Usage: tools/version_lan.sh [godot-binary]
set -uo pipefail
GODOT="${1:-godot}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"$GODOT" --headless --path "$ROOT" -- --host --scenario=0 --bots=0 --name=HostBot > /tmp/lc_ver_host.log 2>&1 &
HOST=$!
sleep 8
timeout 25 "$GODOT" --headless --path "$ROOT" -- --join=127.0.0.1 --name=OldBot --as-version=v0.1 > /tmp/lc_ver_old.log 2>&1
timeout 25 "$GODOT" --headless --path "$ROOT" -- --join=127.0.0.1 --name=SameBot > /tmp/lc_ver_same.log 2>&1
kill $HOST 2>/dev/null; wait $HOST 2>/dev/null
grep -h "^VERSION\|SCRIPT ERROR" -A3 /tmp/lc_ver_host.log /tmp/lc_ver_old.log /tmp/lc_ver_same.log
if grep -q "SCRIPT ERROR" /tmp/lc_ver_*.log || ! grep -q "^VERSION refused.*you have v0.1" /tmp/lc_ver_old.log || grep -q "^VERSION refused" /tmp/lc_ver_same.log || ! grep -q "^VERSION let in SameBot" /tmp/lc_ver_host.log || grep -q "^VERSION let in OldBot" /tmp/lc_ver_host.log; then echo "VERSION LAN TEST FAILED"; exit 1; fi
echo "VERSION LAN TEST PASSED"
