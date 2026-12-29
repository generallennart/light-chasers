#!/usr/bin/env bash
# LAN guard: who joins while a strange warhead's zone is there sees it, with
# the seconds that are really left, and the clock of an armed strange seed. Host and client on this machine, headless,
# in a galaxy match. Usage: tools/strange_lan.sh [godot-binary]
set -uo pipefail
LC_TAG=${LC_TAG:-}   # several at once: LC_TAG=n unshare -rn bash -c "lo up; tools/strange_lan.sh ..."
GODOT="${1:-godot}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
if [[ "${2:-}" == fly ]]; then   # the friend rides through the wind
  H=/tmp/lc_fly_host.log; C=/tmp/lc_fly_client.log
  "$GODOT" --headless --path "$ROOT" -- --host --galaxy --bots=0 --name=HostBot --strange-lan=flyhost > $H 2>&1 &
  HOST=$!
  for _ in $(seq 60); do grep -aq "Godot" $H && break; sleep 1; done; sleep 8
  timeout 150 "$GODOT" --headless --path "$ROOT" -- --join=127.0.0.1 --name=ClientBot --strange-lan=flyclient > $C 2>&1
  sleep 1; kill $HOST 2>/dev/null; wait $HOST 2>/dev/null
  grep -ah "^FLY" $H $C; grep -ah "SCRIPT ERROR" -A2 $H $C | head -12
  for w in "your shield holds it off" "SHIELD LOW IN THE WIND" "raise shields or leave" "YOUR SHIP IS BEING EATEN"; do
    grep -aq "^FLY client.*$w" $C || { echo "STRANGE LAN TEST FAILED: the friend never read '$w'"; exit 1; }
  done
  grep -q "^FLY.*FAIL" $H && { echo "STRANGE LAN TEST FAILED"; exit 1; }
  echo "STRANGE LAN TEST PASSED (fly)"; exit 0
fi
if [[ "${2:-}" == field ]]; then   # one ore field turns with the star; who joins later sees the same
  H=/tmp/lc_field_host.log; C=/tmp/lc_field_client.log
  "$GODOT" --headless --path "$ROOT" -- --host --galaxy --bots=0 --name=HostBot --strange-lan=fieldhost > $H 2>&1 &
  HOST=$!; sleep 14
  timeout 60 "$GODOT" --headless --path "$ROOT" -- --join=127.0.0.1 --name=ClientBot --strange-lan=fieldclient > $C 2>&1
  for _ in $(seq 20); do kill -0 $HOST 2>/dev/null || break; sleep 1; done; kill $HOST 2>/dev/null; wait $HOST 2>/dev/null
  grep -ah "^FIELD" $H $C; grep -ah "SCRIPT ERROR" -A2 $H $C | head -12
  A=$(sed -n 's/^FIELD host sys/sys/p' $H | tail -1); B=$(sed -n 's/^FIELD client sys/sys/p' $C)
  [[ -n "$A" && "$A" == "$B" ]] && { echo "STRANGE LAN TEST PASSED (field)"; exit 0; }
  echo "STRANGE LAN TEST FAILED (field)"; exit 1
fi
if [[ "${2:-}" == fight ]]; then   # two people of two teams over the field that turned
  H=/tmp/lc_fight_host$LC_TAG.log; C=/tmp/lc_fight_client$LC_TAG.log
  "$GODOT" --headless --path "$ROOT" -- --host --galaxy --bots=0 --pirates=0 --name=HostBot "--strange-lan=fighthost:${3:-Reclaimer}:${4:-Vanguard}" > $H 2>&1 &
  HOST=$!; sleep 12
  timeout 330 "$GODOT" --headless --path "$ROOT" -- --join=127.0.0.1 --name=ClientBot --strange-lan=fightclient > $C 2>&1 & CL=$!
  for _ in $(seq 340); do kill -0 $HOST 2>/dev/null || break; grep -aqE "SCRIPT ERROR: [^C]" $H $C && break; sleep 1; done; sleep 1; kill $HOST $CL 2>/dev/null; wait 2>/dev/null
  grep -ah "^FIGHT" $H; echo "-- the friend's game"; grep -ah "^FIGHT" $C; grep -ah "SCRIPT ERROR" -A2 $H $C | head -12
  grep -q "^FIGHT END" $H && { echo "STRANGE LAN TEST PASSED (fight)"; exit 0; }
  echo "STRANGE LAN TEST FAILED (fight)"; exit 1
fi
if [[ "${2:-}" == carry ]]; then   # one flies, one carries batteries for three minutes in the wind
  H=/tmp/lc_carry_host$LC_TAG.log; C=/tmp/lc_carry_client$LC_TAG.log
  "$GODOT" --headless --path "$ROOT" -- --host --galaxy --bots=0 --name=HostBot "--strange-lan=carryhost:${3:-Vanguard}:${4:-}:${5:-}" > $H 2>&1 &
  HOST=$!; sleep 12
  timeout 250 "$GODOT" --headless --path "$ROOT" -- --join=127.0.0.1 --name=ClientBot --strange-lan=carryclient > $C 2>&1
  for _ in $(seq 8); do kill -0 $HOST 2>/dev/null || break; sleep 1; done; kill $HOST 2>/dev/null; wait $HOST 2>/dev/null
  grep -ah "^CARRY" $H $C; grep -ah "SCRIPT ERROR" -A2 $H $C | head -12
  grep -q "^CARRY friend: 1[89][0-9] s in the wind, whole;" $C && { echo "STRANGE LAN TEST PASSED (carry)"; exit 0; }
  echo "STRANGE LAN TEST FAILED (carry)"; exit 1
fi
H=/tmp/lc_strange_host.log; C=/tmp/lc_strange_client.log
"$GODOT" --headless --path "$ROOT" -- --host --galaxy --name=HostBot --strange-lan=host > $H 2>&1 &
HOST=$!
for _ in $(seq 60); do grep -q "^STRANGE host sys" $H && break; sleep 1; done
timeout 60 "$GODOT" --headless --path "$ROOT" -- --join=127.0.0.1 --name=ClientBot --strange-lan=client > $C 2>&1
for _ in $(seq 10); do kill -0 $HOST 2>/dev/null || break; sleep 1; done; kill $HOST 2>/dev/null; wait $HOST 2>/dev/null
tail -qn 1 <(grep "^STRANGE host" $H) <(grep "^STRANGE client" $C)
grep -ah "SCRIPT ERROR" -A2 $H $C | head -12
A=$(sed -n 's/^STRANGE host \(sys.*\) born .*/\1/p' $H | tail -1); B=$(sed -n 's/^STRANGE client \(sys.*\) born .*/\1/p' $C)
BA=$(sed -n 's/^STRANGE host sys.* born \([0-9]*\) .*/\1/p' $H | tail -1); BB=$(sed -n 's/^STRANGE client sys.* born \([0-9]*\) speaks true/\1/p' $C)
if [[ -z "$A" || "$A" != "$B" || -z "$BB" ]] || (( BA - BB > 15 || BB - BA > 15 )) || grep -q "^STRANGE.*FAIL" $H $C; then
  echo "STRANGE LAN TEST FAILED"; exit 1
fi
# The armed seed: same ship, same part, same end (within 3 s).
grep -h "^SEED client" $C
SA=$(sed -n 's/^SEED host \(ship.*\) goes .*/\1/p' $H | tail -1); SB=$(sed -n 's/^SEED client \(ship.*\) goes .*/\1/p' $C)
GA=$(sed -n 's/^SEED host ship.* goes //p' $H | tail -1); GB=$(sed -n 's/^SEED client ship.* goes //p' $C)
if [[ -z "$SA" || "$SA" != "$SB" || -z "$GB" ]] || (( GA - GB > 3 || GB - GA > 3 )); then
  echo "STRANGE LAN TEST FAILED: the armed seed"; exit 1
fi
# The seed that went off before they joined: same system, same end (within 3 s).
grep -h "^WIND client" $C
WA=$(sed -n 's/^WIND host \(sys [0-9]*\) .*/\1/p' $H | tail -1); WB=$(sed -n 's/^WIND client \(sys [0-9]*\) .*/\1/p' $C)
TA=$(sed -n 's/^WIND host sys.* at //p' $H | tail -1); TB=$(sed -n 's/^WIND client sys.* at //p' $C)
if [[ -z "$WA" || "$WA" != "$WB" || -z "$TB" ]] || (( TA - TB > 3 || TB - TA > 3 )); then
  echo "STRANGE LAN TEST FAILED: the system that turns"; exit 1
fi
echo "STRANGE LAN TEST PASSED"
