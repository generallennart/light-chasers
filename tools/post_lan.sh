#!/usr/bin/env bash
# LAN guard: a joined player loads a field post kit, unfolds it and adds to it
# (field_posts.gd). Host and client on this machine, headless; no other Godot
# may run (shared discovery port). Usage: tools/post_lan.sh [godot-binary]
set -uo pipefail
GODOT="${1:-godot}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"$GODOT" --headless --path "$ROOT" -- --host --galaxy --name=HostBot --post-test=host > /tmp/lc_post_host.log 2>&1 &
HOST=$!
# The host listens itself until its match runs: a friend who starts sooner cannot find it.
for _ in $(seq 120); do grep -q '"event":"join"' /tmp/lc_post_host.log && break; sleep 0.5; done; sleep 1
timeout 200 "$GODOT" --headless --path "$ROOT" -- --play --name=ClientBot --post-test=client > /tmp/lc_post_client.log 2>&1
kill $HOST 2>/dev/null; wait $HOST 2>/dev/null
grep -h "POST" /tmp/lc_post_client.log
grep -h "SCRIPT ERROR" -A2 /tmp/lc_post_host.log /tmp/lc_post_client.log | head -12
if grep -q "POST CLIENT PASS" /tmp/lc_post_client.log && ! grep -q "SCRIPT ERROR" /tmp/lc_post_host.log /tmp/lc_post_client.log; then
  echo "POST TEST PASSED"
else
  echo "POST TEST FAILED"; exit 1
fi
