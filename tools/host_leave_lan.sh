#!/usr/bin/env bash
# LAN guard (QA r16, vision): when the host ends the game the client's menu
# shows the notice "The host ended the game." in view; when the host vanishes
# (killed) it shows "Lost connection to the host." within 10 s. It says
# The ended client runs under xvfb at 1280x720 (the notice must be in that
# view, on Low and without the cover: a slow runner froze for more than the 30 s
# after which the host lets a friend go); the lost client runs headless for honest timing (HOST NOT RESPONDING
# within 4.5 s, back in the menu by 20 s). Usage: tools/host_leave_lan.sh [godot]
set -uo pipefail
GODOT="${1:-godot}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FAIL=0
# A log of an earlier run says "joined" before this client has: start clean.
for n in host host2 host3 host4 client client2 client3 client4; do : > "/tmp/lc_hl_$n.log"; done
"$GODOT" --headless --path "$ROOT" -- --host --name=HostBot --host-leave-test=host > /tmp/lc_hl_host.log 2>&1 &
HOST=$!
sleep 2
timeout 230 xvfb-run -a -s "-screen 0 1280x720x24" "$GODOT" --rendering-driver opengl3 --path "$ROOT" --resolution 1280x720 -- --no-loading --quality=0 --join=127.0.0.1 --name=ClientBot --host-leave-test=ended > /tmp/lc_hl_client.log 2>&1 || FAIL=1
wait $HOST
grep -h "HOSTLEAVE" /tmp/lc_hl_host.log /tmp/lc_hl_client.log
grep -q "hosts again: ok" /tmp/lc_hl_host.log || FAIL=1
# Host killed: no goodbye, the client times out.
"$GODOT" --headless --path "$ROOT" -- --host --name=HostBot > /tmp/lc_hl_host2.log 2>&1 &
HOST=$!
sleep 2
timeout 150 "$GODOT" --headless --path "$ROOT" -- --join=127.0.0.1 --name=ClientBot --host-leave-test=lost > /tmp/lc_hl_client2.log 2>&1 &
CLIENT=$!
for i in $(seq 1 300); do grep -q "HOSTLEAVE client joined" /tmp/lc_hl_client2.log 2>/dev/null && break; sleep 0.2; done
kill -9 $HOST 2>/dev/null
wait $CLIENT || FAIL=1
grep -h "HOSTLEAVE" /tmp/lc_hl_client2.log
# A friend's PC that stands still for 20 s (a slow load) stays in the match and
# still hears the goodbye: the host used to drop it after some 8 s, unseen.
"$GODOT" --headless --path "$ROOT" -- --host --name=HostBot --host-leave-test=host > /tmp/lc_hl_host3.log 2>&1 &
HOST=$!
sleep 2
"$GODOT" --headless --path "$ROOT" -- --join=127.0.0.1 --name=ClientBot --host-leave-test=ended > /tmp/lc_hl_client3.log 2>&1 &
CLIENT=$!
for i in $(seq 1 300); do grep -q "HOSTLEAVE client joined" /tmp/lc_hl_client3.log 2>/dev/null && break; sleep 0.2; done
sleep 3
kill -STOP $CLIENT; sleep 20; kill -CONT $CLIENT
wait $CLIENT || FAIL=1
wait $HOST
grep -h "HOSTLEAVE" /tmp/lc_hl_host3.log /tmp/lc_hl_client3.log
grep -q "leaving with 2 players" /tmp/lc_hl_host3.log || { echo "FAIL: the host dropped a friend whose PC stood still for 20 s"; FAIL=1; }
# One that stands still for 80 s is let go (ENet asks again at ever longer steps,
# so it can take well over FRIEND_DROP_SECS), and its menu says so: not "the host
# ended the game", which plays on (QA, 24 Dec).
"$GODOT" --headless --path "$ROOT" -- --host --name=HostBot > /tmp/lc_hl_host4.log 2>&1 &
HOST=$!
sleep 2
"$GODOT" --headless --path "$ROOT" -- --join=127.0.0.1 --name=ClientBot --host-leave-test=stood > /tmp/lc_hl_client4.log 2>&1 &
CLIENT=$!
for i in $(seq 1 300); do grep -q "HOSTLEAVE client joined" /tmp/lc_hl_client4.log 2>/dev/null && break; sleep 0.2; done
sleep 3
kill -STOP $CLIENT; sleep 80; kill -CONT $CLIENT
wait $CLIENT || FAIL=1
kill -9 $HOST 2>/dev/null
grep -h "HOSTLEAVE" /tmp/lc_hl_client4.log
if [[ $FAIL -ne 0 ]]; then echo "HOST LEAVE TEST FAILED"; exit 1; fi
echo "HOST LEAVE TEST PASSED"
