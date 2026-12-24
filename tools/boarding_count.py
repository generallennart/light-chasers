#!/usr/bin/env python3
"""How many ships do bots lose to boarding? Vision's limit (24 Dec 2026): under
a third of all ships lost. Fleet fights of bots, everything rebuilt after 20 s,
boarding from the first minute. Run it when what bot teams buy
(TeamBot.war_category) or how boarders fight (BotBoard) changes.
  python3 tools/boarding_count.py [--godot=PATH] [--fights=10] [--jobs=4] [--secs=300] [--fleet=Wasp,Ranger,Lancer]
About 12 minutes on four cores.
"""
import collections, concurrent.futures as cf, json, os, subprocess, sys, tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OPT = dict(a[2:].split("=", 1) for a in sys.argv[1:] if a.startswith("--") and "=" in a)
FLEET = OPT.get("fleet", "Wasp,Ranger,Lancer")
SECS = int(OPT.get("secs", 300))
LIMIT = 1 / 3


def fight(_):
    env = dict(os.environ, XDG_DATA_HOME=tempfile.mkdtemp(prefix="board_"))
    out = subprocess.run([OPT.get("godot", "godot"), "--headless", "--fixed-fps", "30", "--quit-after", str(SECS * 30), "--path", ROOT, "--",
                          "--offline", "--spectate", "--test-mode", "--scenario=0", "--bots=1", "--start-gap=400", "--no-loading",
                          "--board-soon", f"--fleets={FLEET}/{FLEET}"], env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT).stdout.decode(errors="ignore")
    shot, taken, landed, over = 0, 0, 0, []
    for line in out.splitlines():
        if line.startswith("[fight] {"):
            ev = json.loads(line[8:])
            what = ev["event"]
            if what == "bot_boarding_over":
                over.append((ev["secs"], ev["broke"], ev["why"]))
            shot += what == "ship_destroyed"
            taken += what in ("ship_captured", "bot_broke_helm")
            landed += what == "pod_landed"
    return shot, taken, landed, over


with cf.ThreadPoolExecutor(int(OPT.get("jobs", 4))) as ex:
    rows = list(ex.map(fight, range(int(OPT.get("fights", 10)))))
shot, taken, landed = (sum(r[k] for r in rows) for k in range(3))
over = [o for r in rows for o in r[3]]
if over:
    print("Boarders: %d, aboard %.0f s on average, %d with their room broken, %s" % (
        len(over), sum(o[0] for o in over) / len(over), sum(o[1] for o in over), dict(collections.Counter(o[2] for o in over))))
lost = shot + taken
ok = landed > 0 and taken < lost * LIMIT
print("BOARDING COUNT %s: %d of %d ships lost were lost to boarding (%d %%), %d pods landed, %d fights" % (
    "PASS" if ok else "FAIL", taken, lost, round(100 * taken / max(1, lost)), landed, len(rows)))
sys.exit(0 if ok else 1)
