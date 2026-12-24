#!/usr/bin/env python3
"""No ship we show may lose to one equal or cheaper ship in under a minute
with most of its hull standing (vision, 24 Dec 2026). From corvette size up:
a shuttle dies fast, and its description says so.

Plays bot duels headless: every armed ship players can pick against the
nearest ships that cost the same or less, and against its own twin.
  python3 tools/fair_fights.py [--ships=Redoubt,Ranger] [--foes=2] [--gaps=250,400] [--jobs=4] [--secs=240] [--all-parts]
Prints one line per ship; FAIL = at least half of its fights ended that way.
"""
import concurrent.futures as cf, json, os, re, subprocess, sys, tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OPT = dict(a[2:].split("=", 1) for a in sys.argv[1:] if a.startswith("--") and "=" in a)
FOES = int(OPT.get("foes", 2))
GAPS = [int(g) for g in OPT.get("gaps", "250,400").split(",")]
SECS = int(OPT.get("secs", 240))
# Ships whose parts are still kept back fight too.
ALL = ["--all-parts"] if "--all-parts" in sys.argv else []
SOON, STANDING = 60.0, 0.6
# No gun to fight with, or not a ship: nobody expects them to win a duel.
UNARMED = ("Gleaner", "Prospector", "Outpost")


def godot(args, limit):
    env = dict(os.environ, XDG_DATA_HOME=tempfile.mkdtemp(prefix="fair_"))
    try:
        r = subprocess.run(["godot", "--headless", "--path", ROOT] + args, env=env, timeout=limit,
                           stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        return r.stdout.decode(errors="ignore")
    except subprocess.TimeoutExpired as e:
        return (e.stdout or b"").decode(errors="ignore")


def ships():
    """{name: value} of the ships in the list, without the group Test."""
    out = {}
    for line in godot(["--", "--builder", "--preset-audit"] + ALL, 60).split("\n"):
        f = line.split("|")
        v = re.search(r"value (\d+)", line)
        if f[0] == "AUDIT" and v and (f[3] != "Shuttle" or f[1] in OPT.get("ships", "").split(",")) and f[2] not in ("Test", "Base") and f[1] not in UNARMED:
            out[f[1]] = int(v.group(1))
    return out


def duel(me, foe, gap):
    """[(seconds, hull left, cockpit alive)] of every time `me` died."""
    log = godot(["--fixed-fps", "30", "--quit-after", str(SECS * 30), "--", "--offline", "--spectate", "--my-ship=" + me,
                 "--enemy-ship=" + foe, "--bots=1", "--start-gap=%d" % gap, "--test-mode", "--no-loading"], 300)
    lost, won = [], 0
    for m in re.finditer(r'\[fight\] (\{.*"event":"time_to_kill".*\})', log):
        e = json.loads(m.group(1))
        if e["team"] == 0 or me == foe:
            lost.append((e["seconds"], e["hull"], e["cockpit"]))
        else:
            won += 1
    return lost, won


def main():
    value = ships()
    todo = []
    for me in OPT["ships"].split(",") if "ships" in OPT else value:
        near = sorted((n for n in value if n != me and value[n] <= value[me]), key=lambda n: -value[n])[:FOES]
        todo += [(me, foe, g) for foe in [me] + near for g in GAPS]
    seen = {}
    with cf.ThreadPoolExecutor(int(OPT.get("jobs", 4))) as pool:
        for job, res in zip(todo, pool.map(lambda j: duel(*j), todo)):
            s = seen.setdefault(job[0], {"foes": [], "lost": [], "won": 0})
            s["lost"] += res[0]
            s["won"] += res[1]
            if job[1] not in s["foes"]:
                s["foes"].append(job[1])
    bad = 0
    for me, s in seen.items():
        fast = [q for q in s["lost"] if q[0] < SOON and q[1] >= STANDING]
        fights = len(s["lost"]) + s["won"]
        fail = fights > 0 and len(fast) * 2 >= fights
        bad += fail
        print("%s %-12s value %5d, %2d fights: won %2d, lost %2d, of those %2d in under a minute with the hull standing (cockpit gone %d), against %s" % (
            "FAIL" if fail else "ok  ", me, value[me], fights, s["won"], len(s["lost"]), len(fast), sum(not q[2] for q in fast), ", ".join(s["foes"])), flush=True)
    print("FAIR FIGHTS", "FAIL %d of %d ships" % (bad, len(seen)) if bad else "PASS, %d ships" % len(seen))


if __name__ == "__main__":
    main()
