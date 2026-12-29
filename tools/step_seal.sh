#!/bin/bash
# tools/step_seal.sh SRC DST_seal: a throwaway copy of the game (after --import) whose
# clock is the step counter and whose dice are seeded, so the same build replays the
# same match bit for bit. Proof that a change left fights alone: seal the old and the
# new build, run both with --step-bench=16 --step-trace (scripts/dev/step_bench.gd):
# every [trace] line must be equal. STEP_DBG=1 prints each ship, to find the first
# one that differs. DST must end in _seal; it is deleted first.
set -euo pipefail
case "$2" in *_seal) ;; *) echo "DST must end in _seal"; exit 1;; esac
rm -rf "$2"; mkdir "$2"
tar -C "$1" --exclude=./.git --exclude=./review -cf - . | tar -C "$2" -xf -
cd "$2"
grep -rlE 'Time\.get_ticks_(msec|usec)\(\)' scripts assets --include=*.gd | grep -v step_bench | xargs sed -i -E 's/Time\.get_ticks_msec\(\)/int(Engine.get_physics_frames() * 1000.0 \/ 60.0)/g; s/Time\.get_ticks_usec\(\)/int(Engine.get_physics_frames() * 1000000.0 \/ 60.0)/g'
printf 'extends RefCounted\nstatic var n := 0\nstatic func make() -> RandomNumberGenerator:\n\tvar r := RandomNumberGenerator.new()\n\tn += 1\n\tr.seed = 1000 + n\n\treturn r\n' > scripts/srng.gd
grep -rl 'RandomNumberGenerator\.new()' scripts assets --include=*.gd | grep -v srng.gd | xargs sed -i 's/RandomNumberGenerator\.new()/(load("res:\/\/scripts\/srng.gd").make() as RandomNumberGenerator)/g'
# The loops of a star seed their own dice: they must not count, or a build that works
# them out less often hands every later die another seed.
sed -i '/^static func prominences(/,/^static func /s/(load("res:\/\/scripts\/srng.gd").make() as RandomNumberGenerator)/RandomNumberGenerator.new()/' scripts/galaxy/phenomena.gd
sed -i -E 's/^(\t+)r\.randomize\(\)/\1pass/' scripts/match/pirates.gd scripts/economy/haulers.gd
python3 -I - <<'P'
import re
p='scripts/net/net.gd';s=open(p).read()
s,n=re.subn(r'(\nfunc _ready\(\)[^\n]*:\n)',r'\1\tseed(7)\n',s,count=1);assert n;open(p,'w').write(s)
P
