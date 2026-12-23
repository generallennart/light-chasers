class_name Skill
extends RefCounted
## Crew experience (specs/crew-xp-races-plan.md, frame passed by vision 23
## Dec). G: you get better at what you do, up to 4 bumps, each +25 % of the
## HUMAN baseline; death takes the points between levels, never a level.
##   how fast = today's number x (race factor + 0.25 x level)
## Kept in the crew record: crew[peer].skill = {what: [level, points]}. A
## record without it (stand-ins, tests) counts as level 0. Host earns.
## STATION is left open: its effect waits for G's word.

const WHAT := ["fix", "fight", "carry"]
const TOP := 4
const BUMP := 0.25
const NEED := [100.0, 200.0, 300.0, 400.0]   # points for level 1, 2, 3, 4 (knobs)
const PER_SEC := 1.0         # points for a second of work that did something
const PER_HIT := 2.0         # a hand shot that hit
const PER_LOAD := 6.0        # a load that arrived where it was needed
const SYNC_SECS := 2.0       # the bar between levels is told this often
## Race numbers come with step 2; every one is a Human until then.
const RACES := {"human": {"start": 1, "learn": 1.5}}


static func race(c: Dictionary) -> Dictionary:
	return RACES.get(str(c.get("race", "human")), RACES.human)


static func fresh(c: Dictionary) -> Dictionary:
	var out := {}
	for w in WHAT:
		out[w] = [int(race(c).get("start", 0)), 0.0]
	return out


static func level(c: Dictionary, what: String) -> int:
	return int(c.get("skill", {}).get(what, [0, 0.0])[0])


## 0..1 of the way to the next level (1 at the top).
static func way(c: Dictionary, what: String) -> float:
	var l := level(c, what)
	return 1.0 if l >= TOP else float(c.get("skill", {}).get(what, [0, 0.0])[1]) / NEED[l]


## How many times today's speed (or damage) this person works at.
static func rate(c: Dictionary, what: String) -> float:
	return float(race(c).get(what, 1.0)) + BUMP * level(c, what)


## Loads in the arms at once: one more per level.
static func arms(c: Dictionary) -> int:
	return roundi(Defs.CARRY_LOADS * rate(c, "carry"))


static func words(c: Dictionary, what: String) -> String:
	var l := level(c, what)
	var more := roundi((rate(c, what) - 1.0) * 100.0)
	match what:
		"fix":
			return "FIX %d: you mend %d%% faster" % [l, more]
		"fight":
			return "FIGHT %d: you hit %d%% harder" % [l, more]
	return "CARRY %d: you carry %d at once" % [l, arms(c)]


## Host: `peer` did something that counts.
static func earn(arena: Node, peer: int, what: String, points: float) -> void:
	var c = arena.crew.get(peer)
	if c == null or not c.has("skill") or points <= 0.0:
		return
	var s: Array = c.skill[what]
	if s[0] >= TOP:
		return
	s[1] += points * float(race(c).get("learn", 1.0))
	arena.skills_dirty = true
	if s[1] < NEED[s[0]]:
		return
	s[1] -= NEED[s[0]]
	s[0] += 1
	if s[0] >= TOP:
		s[1] = 0.0
	arena.log_event("skill_up", {"peer": peer, "what": what, "level": s[0]})
	arena._sync_crew.rpc(arena.crew)
	# The one who got better reads it over their own head (SkillSigns).


## Death: the bars, never the levels.
static func died(c: Dictionary) -> void:
	for w in c.get("skill", {}):
		c.skill[w][1] = 0.0


## Host, every tick: the bars go out now and then; whoever drops out of the
## game and comes back under the same name goes on where they were.
static func step(arena: Node, delta: float) -> void:
	arena.skills_clock += delta
	if arena.skills_clock < SYNC_SECS:
		return
	arena.skills_clock = 0.0
	for peer in arena.crew:
		var c: Dictionary = arena.crew[peer]
		var who := str(Net.players.get(peer, ""))
		if who == "" or not c.has("skill") or c.has("skill_named"):
			continue
		c["skill_named"] = true
		var old: Dictionary = arena.skills_of.get(who, {})
		if not old.is_empty() and not arena.crew.has(old.peer):
			c.skill = old.skill
			arena.skills_dirty = true
		if old.is_empty() or not arena.crew.has(old.peer):
			arena.skills_of[who] = {"peer": peer, "skill": c.skill}
	if arena.skills_dirty:
		arena.skills_dirty = false
		arena._sync_crew.rpc(arena.crew)
