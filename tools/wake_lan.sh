#!/usr/bin/env bash
# Two linked games in a stellar nursery (scripts/dev/wake_lan.gd): the host hunts, the
# friend mines, with a star awake over the ore and without. Rounds of up to 200 s.
# tools/wake_lan.sh GODOT STAR[,STAR] [SEED] [LIGHT m]   |   WAKES=1 tools/wake_lan.sh GODOT 0: the friend shoots a star awake
# Several at once: each in its own network namespace, LC_TAG=name (see tools/strange_lan.sh).
set -uo pipefail
GODOT="${1:-godot}"; ROOT="$(cd "$(dirname "$0")/.." && pwd)"; T=${LC_TAG:-}
H=/tmp/lc_wake_host$T.log; C=/tmp/lc_wake_client$T.log
"$GODOT" --headless --path "$ROOT" -- --host --galaxy --bots=0 --pirates=0 --no-bot-teams --name=HostBot --systems=3 --seed="${3:-1}" --system-types=common,nebula,common --wake-light="${4:-16000}" "--wake-lan=host:${2:-0}" > "$H" 2>&1 & HOST=$!
sleep 12
timeout 900 "$GODOT" --headless --path "$ROOT" -- --join=127.0.0.1 --name=ClientBot --wake-light="${4:-16000}" --wake-lan=client > "$C" 2>&1 & CL=$!
for _ in $(seq 900); do kill -0 $HOST 2>/dev/null || break; grep -aqE "SCRIPT ERROR: [^C]" "$H" "$C" && break; sleep 1; done; sleep 1; kill $HOST $CL 2>/dev/null; wait 2>/dev/null
grep -ah "^WAKE LAN" "$H" "$C"; grep -ahE "SCRIPT ERROR: [^C]" -A2 "$H" "$C" | head
