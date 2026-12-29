#!/usr/bin/env bash
# LAN guard: a joined player whose team is out watches the teams still in, and
# its machine never gets more than the watched team knows (watch_guard.gd). Host
# headless, client with a display (xvfb); no other Godot may run (shared
# discovery port). Usage: tools/watch_lan.sh [godot-binary]
set -uo pipefail
GODOT="${1:-godot}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"$GODOT" --headless --path "$ROOT" -- --host --galaxy --teams=3 --seed=5 --pirates=0 --no-bot-teams --name=HostBot --watch-guard --watch-guard-lan > /tmp/lc_watch_host.log 2>&1 &
HOST=$!
sleep ${LAN_WAIT:-3}   # the host is up (a busy machine needs more)
timeout 170 xvfb-run -a -s "-screen 0 1280x720x24" "$GODOT" --rendering-driver opengl3 --path "$ROOT" --resolution 1280x720 -- --play --name=ClientBot --no-loading --quality=0 "--watch-guard${WATCH_DIR:+=$WATCH_DIR}" --watch-guard-lan > /tmp/lc_watch_client.log 2>&1
kill $HOST 2>/dev/null; wait $HOST 2>/dev/null
grep -a "watch lan\|SCRIPT ERROR" /tmp/lc_watch_host.log /tmp/lc_watch_client.log
grep -a "WATCH LAN" /tmp/lc_watch_client.log || { echo "WATCH LAN FAIL: no verdict"; exit 1; }
grep -aq "WATCH LAN PASS" /tmp/lc_watch_client.log
