#!/usr/bin/env bash
# Two linked games in a stellar nursery (scripts/dev/wake_lan.gd): the host hunts, the
# friend mines, with a star awake over the ore and without. Rounds of up to 200 s.
# tools/wake_lan.sh GODOT STAR[,STAR] [SEED] [LIGHT m]   |   WAKES=1 tools/wake_lan.sh GODOT 0: the friend shoots a star awake
# SOUND=1 WAKES=1 ... 0: with pictures, so that both play sound, and checks what each hears of the star
# Several at once: each in its own network namespace, LC_TAG=name (see tools/strange_lan.sh).
set -uo pipefail
GODOT="${1:-godot}"; ROOT="$(cd "$(dirname "$0")/.." && pwd)"; T=${LC_TAG:-}
H=/tmp/lc_wake_host$T.log; C=/tmp/lc_wake_client$T.log
RUN=("$GODOT" --headless)
[ -n "${SOUND:-}" ] && RUN=(xvfb-run -a -s "-screen 0 480x270x24" "$GODOT" --rendering-driver opengl3 --resolution 480x270) && LOW="--quality=0 --no-loading"
"${RUN[@]}" --path "$ROOT" -- ${LOW:-} --host --galaxy --bots=0 --pirates=0 --no-bot-teams --name=HostBot --systems=3 --seed="${3:-1}" --system-types=common,nebula,common --wake-light="${4:-16000}" "--wake-lan=host:${2:-0}" > "$H" 2>&1 & HOST=$!
sleep $([ -n "${SOUND:-}" ] && echo 40 || echo 12)
timeout 900 "${RUN[@]}" --path "$ROOT" -- ${LOW:-} --join=127.0.0.1 --name=ClientBot --wake-light="${4:-16000}" --wake-lan=client > "$C" 2>&1 & CL=$!
for _ in $(seq 900); do kill -0 $HOST 2>/dev/null || break; grep -aqE "SCRIPT ERROR: [^C]" "$H" "$C" && break; sleep 1; done; sleep 1; kill $HOST $CL 2>/dev/null; wait 2>/dev/null
grep -ah "^WAKE LAN" "$H" "$C"; grep -ahE "SCRIPT ERROR: [^C]" -A2 "$H" "$C" | head
[ -z "${SOUND:-}" ] && exit 0
grep -ah "^WAKE EAR" "$H" "$C" | tee "$H.ear"
# The friend is beside it: hum and swell, once each. The host is 9 km off: the swell alone. Both swells within half a
# second of the game's time (two drawn games on one machine run slower than the wall's clock: the friend's count says how much).
awk '{n[$3" "$5]++; at[$3" "$5]=$9+0; left[$3" "$5]=$12+0}
 END{d=at["host sp_wake_swell"]-at["friend sp_wake_swell"]; if(d<0)d=-d
 wall=at["friend sp_wake_swell"]-at["friend sp_wake_count"]; k=wall>0?(left["friend sp_wake_count"]-left["friend sp_wake_swell"])/wall:1
 ok=n["host sp_wake_swell"]==1&&n["friend sp_wake_swell"]==1&&n["friend sp_wake_count"]==1&&!n["host sp_wake_count"]&&d*k<=0.5
 printf "WAKE SOUND LAN %s: swells %.2f s of the game apart (%.2f s by the wall, the game ran at %.2f)\n", ok?"PASS":"FAIL", d*k, d, k; exit !ok}' "$H.ear"
