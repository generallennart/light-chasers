#!/usr/bin/env bash
# LAN guard: who joins while a strange warhead's zone is there sees it, with
# the seconds that are really left, and the clock of an armed strange seed. Host and client on this machine, headless,
# in a galaxy match. Usage: tools/strange_lan.sh [godot-binary]
set -uo pipefail
GODOT="${1:-godot}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
H=/tmp/lc_strange_host.log; C=/tmp/lc_strange_client.log
"$GODOT" --headless --path "$ROOT" -- --host --galaxy --name=HostBot --strange-lan=host > $H 2>&1 &
HOST=$!
for _ in $(seq 60); do grep -q "^STRANGE host sys" $H && break; sleep 1; done
timeout 60 "$GODOT" --headless --path "$ROOT" -- --play --name=ClientBot --strange-lan=client > $C 2>&1
for _ in $(seq 10); do kill -0 $HOST 2>/dev/null || break; sleep 1; done; kill $HOST 2>/dev/null; wait $HOST 2>/dev/null
tail -qn 1 <(grep "^STRANGE host" $H) <(grep "^STRANGE client" $C)
grep -h "SCRIPT ERROR" -A2 $H $C | head -12
A=$(sed -n 's/^STRANGE host \(sys.*\) born .*/\1/p' $H | tail -1); B=$(sed -n 's/^STRANGE client \(sys.*\) born .*/\1/p' $C)
BA=$(sed -n 's/^STRANGE host sys.* born \([0-9]*\) .*/\1/p' $H | tail -1); BB=$(sed -n 's/^STRANGE client sys.* born \([0-9]*\) speaks true/\1/p' $C)
if [[ -z "$A" || "$A" != "$B" || -z "$BB" ]] || (( BA - BB > 8 || BB - BA > 8 )) || grep -q "^STRANGE.*FAIL" $H $C; then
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
