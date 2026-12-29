class_name Skill
extends RefCounted
## Crew experience (specs/crew-xp-races-plan.md, frame passed by vision 23
## Dec). G: you get better at what you do, up to 4 bumps, each +25 % of the
## HUMAN baseline; death takes the points between levels, never a level.
##   how fast = today's number x (race factor + 0.25 x level)
## Kept in the crew record: crew[peer].skill = {what: [level, points]}. A
## record without it (stand-ins, tests) counts as level 0. Host earns.
## STATION: what you man runs 15 % longer on a load per level: a gun's shots,
## the helm's boost. Never faster fire or more damage: a ship's firepower stays
## what was built.

const WHAT := ["fix", "fight", "carry", "station"]
const TOP := 4
const BUMP := 0.25
const NEED := [100.0, 200.0, 300.0, 400.0]   # points for level 1, 2, 3, 4 (knobs)
## STATION is learned in fights only, and those are few (QA soak, 24 Dec: nobody
## reached a level in an hour). Vision's pace: level 1 after about 20 min of an
## ordinary match, 2 after 60, the last not inside 80.
const NEED_STATION := [50.0, 100.0, 200.0, 800.0]
const PER_SEC := 1.0         # points for a second of work that did something
const PER_HIT := 2.0         # a hand shot that hit
const PER_LOAD := 6.0        # a load that arrived where it was needed
const PER_SHOT := 10.0       # a hit on an enemy ship from your gun, at most one every SHOT_GAP
## One fight teaches so much and no more (QA round 57: a single long one gave
## two or three levels in a minute). It is over after FIGHT_QUIET s without a
## point; what goes on past FIGHT_LONG s counts as the next.
const PER_FIGHT := 25.0
const FIGHT_QUIET := 60.0
const FIGHT_LONG := 300.0
const SHOT_GAP := 1.0
## A second of cutting ore at a gunner's laser (GunCut): somebody who mines the
## first 20 min, a third of it at the rock, comes to about level 1 (vision).
const PER_CUT := 0.12
const PER_FLIGHT := 0.75      # a second at the helm of a moving ship that hit an enemy or was hit
const FLIGHT_MEMORY := 5.0   # ... within this time: circling a harmless one teaches nothing
const LONGER := 0.15         # STATION, a level
const RACE_SECS := 0.25
const SYNC_SECS := 2.0       # the bar between levels is told this often
## G's eight races (project memory races.md; readings and our own numbers in
## specs/crew-xp-races-plan.md). Left out = as today's crew.
##   start, learn: level at the start, points earned
##   fix, fight, loads: race factor of the skill   hp, pace: health, walking
##   loaded / free: walking with / without batteries in the arms
const RACES := {
	"human": {"start": 1, "learn": 1.5},
	"engi": {"fix": 2.0, "fight": 0.5, "loaded": 1.25},
	# "heals half as fast": read as repairs, like FTL's. ASKED OF G.
	"mantis": {"fight": 2.0, "fix": 0.5, "free": 1.25},
	# "carries 2 cells": read as twice as many. ASKED OF G.
	"zoltan": {"hp": 0.5, "loads": 2.0, "thrift": 0.5, "blast": 40.0},
	"slug": {"steady": true, "sense": true},
	"lanius": {"airless": true},
	"rock": {"hp": 1.75, "pace": 0.67, "fireproof": true},
	"crystal": {"hp": 1.5, "pace": 0.67, "seal": true},
}
const LANIUS_DRAIN := 25.0   # % of the room's air a second (a breach: 18)
const BLAST_REACH := 3.0     # m around a dying Zoltan, enemies only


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
	return 1.0 if l >= TOP else float(c.get("skill", {}).get(what, [0, 0.0])[1]) / need(what, l)


## Points from level l to the next.
static func need(what: String, l: int) -> float:
	return NEED_STATION[l] if what == "station" else NEED[l]


## How many times today's speed (or damage) this person works at.
static func rate(c: Dictionary, what: String) -> float:
	return float(race(c).get(what, 1.0)) + BUMP * level(c, what)


## Loads in the arms at once, the same at every level: a fifth one was worth
## nothing in a fight (measured 25 Dec, specs/crew-xp-races-2.md).
static func arms(c: Dictionary) -> int:
	return roundi(Defs.CARRY_LOADS * float(race(c).get("loads", 1.0)))


static func top_hp(c: Dictionary) -> float:
	if c.has("bot"):
		return BotBoard.HP
	return Defs.CREW_HP * float(race(c).get("hp", 1.0))


## Walking speed, times today's.
static func pace(c: Dictionary) -> float:
	var r := race(c)
	return float(r.get("pace", 1.0)) * float(r.get("loaded" if int(c.get("carry", 0)) > 0 else "free", 1.0))


## The ship and tile somebody is at: [ship id, tile], or [].
static func at(arena: Node, peer: int) -> Array:
	var c: Dictionary = arena.crew[peer]
	if float(c.get("dead", 0.0)) > 0.0:
		return []
	if int(c.get("walk", 0)) != 0 and arena.avatar_pos.has(peer):
		return [int(c.walk), ShipInterior.tile_of(arena.avatar_pos[peer][1])]
	var s = arena.ships.get(int(c.get("ship", 0)))
	if s != null and str(c.get("seat", "")) != "":
		return [s.ship_id, ShipInterior.seat_tile(s, c.seat)]
	return []


## STATION: how many times longer a load lasts at that seat (1 = as today). Any
## peer.
static func lasts(s: Node, seat: String) -> float:
	if s.has_meta("dev_station"):   # --duel-station: bots have no levels
		return 1.0 + LONGER * int(s.get_meta("dev_station"))
	var arena = s.get("arena_node")
	if arena == null or seat == "" or not "crew" in arena:
		return 1.0
	for p in arena.crew:
		var c: Dictionary = arena.crew[p]
		if int(c.get("ship", 0)) == s.ship_id and str(c.get("seat", "")) == seat:
			return 1.0 + LONGER * level(c, "station")
	return 1.0


## Host: a shot of that seat's hit an enemy ship.
static func hit(arena: Node, ship_id: int, seat: String) -> void:
	if arena.ships.has(ship_id):
		arena.ships[ship_id].set_meta("did_hit_t", Defs.game_time())
	for p in arena.crew:
		var c: Dictionary = arena.crew[p]
		if int(c.get("ship", 0)) == ship_id and str(c.get("seat", "")) == seat and c.has("skill"):
			var now := Defs.game_time()
			if now - float(arena.shot_paid.get(p, -9.0)) >= SHOT_GAP:
				arena.shot_paid[p] = now
				_in_fight(arena, p, PER_SHOT)
			return


## Host: STATION points for work in a fight, up to PER_FIGHT for this one.
static func _in_fight(arena: Node, peer: int, points: float) -> void:
	var now := Defs.game_time()
	var f: Array = arena.fight_paid.get(peer, [])   # [began, last point, points so far]
	if f.is_empty() or now - float(f[1]) > FIGHT_QUIET or now - float(f[0]) > FIGHT_LONG or now < float(f[1]):
		f = [now, now, 0.0]
		arena.fight_paid[peer] = f
	f[1] = now
	var some := minf(points, PER_FIGHT - float(f[2]))
	f[2] += some
	earn(arena, peer, "station", some)


const STEADY_LINE := "STUN: no effect on a SLUG"

## Does somebody sit there whom no stun reaches (Slug)?
static func steady(s: Node, seat: String) -> bool:
	if s.arena_node == null:
		return false
	var crew: Dictionary = s.arena_node.crew
	for p in crew:
		if int(crew[p].get("ship", 0)) == s.ship_id and str(crew[p].get("seat", "")) == seat:
			return race(crew[p]).has("steady")
	return false


## Host, a few times a second: what the people aboard do to their ships.
## Two of a kind in one room count once.
static func step_races(arena: Node) -> void:
	var thrift := {}
	var drain := {}
	for peer in arena.crew:
		var r := race(arena.crew[peer])
		var flies = arena.ships.get(int(arena.crew[peer].get("ship", 0)))
		if flies != null and str(arena.crew[peer].get("seat", "")) == "helm" and flies.alive and flies.velocity.length() > 5.0 \
				and not flies.cruise and maxf(float(flies.get_meta("foe_hit_t", -99.0)), float(flies.get_meta("did_hit_t", -99.0))) > Defs.game_time() - FLIGHT_MEMORY:
			_in_fight(arena, peer, PER_FLIGHT * RACE_SECS)
		if not (r.has("thrift") or r.has("airless")):
			continue
		var w := at(arena, peer)
		if w.is_empty() or not arena.ships.has(w[0]):
			continue
		var s: Node = arena.ships[w[0]]
		if r.has("thrift") and s.team == int(arena.crew[peer].team):
			for i in ShipInterior.tiles(s).get(w[1], []):
				thrift.get_or_add(w[0], {})[i] = r.thrift
		if r.has("airless"):
			var bed := false   # the medbay's bed keeps its own air
			for i in ShipInterior.tiles(s).get(w[1], []):
				bed = bed or Defs.family(s.types[i]) == "medbay"
			if not bed:
				# From every tile of the room: from the one underfoot alone a big
				# room hardly noticed, its other tiles were refilled meanwhile.
				for t in ShipInterior.tiles(s):
					if Hazards.same_room(s, w[1], t):
						drain.get_or_add(w[0], {})[t] = LANIUS_DRAIN
	for id in arena.ships:
		arena.ships[id].thrift = thrift.get(id, {})
		arena.ships[id].air_eaters = drain.get(id, {})


const SENSE_SECS := 2.0


## The Slug's sight, for whoever is aboard the same ship as one: {ship id:
## {part: people}}, the ROOM each enemy is in, never the spot or the name.
## Every peer works it out from what it already has; fog is the drawer's job.
static func sensed(arena: Node, peer: int) -> Dictionary:
	var out := {}
	var me = arena.crew.get(peer)
	if me == null:
		return out
	var here := _aboard(me)
	var slug := false
	for p in arena.crew:
		var c: Dictionary = arena.crew[p]
		slug = slug or (here != 0 and c.team == me.team and race(c).has("sense") and _aboard(c) == here and float(c.get("dead", 0.0)) <= 0.0)
	if not slug:
		return out
	for p in arena.crew:
		if arena.crew[p].team == me.team:
			continue
		var w := at(arena, p)
		if w.is_empty() or not arena.ships.has(w[0]):
			continue
		var parts: Array = ShipInterior.tiles(arena.ships[w[0]]).get(w[1], [])
		if not parts.is_empty():
			var on: Dictionary = out.get_or_add(w[0], {})
			on[parts[0]] = int(on.get(parts[0], 0)) + 1
	# Bot crews and hired crewmates the same way: G wrote "enemies", not people
	# (vision, 25 Dec), and the mark never tells which of the two it is.
	for id in arena.ships:
		var s: Node = arena.ships[id]
		if s.team == me.team:
			continue
		for seat: String in arena.drone_seats(s):
			var parts: Array = ShipInterior.tiles(s).get(ShipInterior.tile_of(BotFix.spot(s, seat)), [])
			if not parts.is_empty():
				var on: Dictionary = out.get_or_add(id, {})
				on[parts[0]] = int(on.get(parts[0], 0)) + 1
	return out


static func _aboard(c: Dictionary) -> int:
	return int(c.walk) if int(c.get("walk", 0)) != 0 else int(c.get("ship", 0))


## Rooms of ship s that a Lanius of `team` keeps without air: {part: name}.
## Every peer; shown to its own side before they walk in. Not the medbay
## (its bed keeps air) and no corridor, which has no door to mark.
static func breathless(arena: Node, s: Node, team: int) -> Dictionary:
	var out := {}
	for p in arena.crew:
		if arena.crew[p].team != team or not race(arena.crew[p]).has("airless"):
			continue
		var w := at(arena, p)
		if w.is_empty() or w[0] != s.ship_id:
			continue
		var part := RoomSeal.room_at(s, w[1])
		if part >= 0 and Defs.family(s.types[part]) != "medbay":
			out[part] = str(Net.players.get(p, "CREW"))
	return out


## A Zoltan dies: whoever of the others stands close is hurt, the ship and
## friends are not. Called before the dead one's place is forgotten.
static func burst(arena: Node, peer: int) -> void:
	var hurt := float(race(arena.crew[peer]).get("blast", 0.0))
	var w := at(arena, peer)
	if hurt <= 0.0 or w.is_empty() or not arena.avatar_pos.has(peer):
		return
	var here: Vector3 = arena.avatar_pos[peer][1]
	arena.log_event("race_burst", {"peer": peer})
	arena._race_burst.rpc(w[0], here, int(arena.crew[peer].team))
	for p in arena.crew.keys():
		var c: Dictionary = arena.crew[p]
		if p == peer or c.team == arena.crew[peer].team or int(c.get("walk", 0)) != w[0] or not arena.avatar_pos.has(p) or c.get("covered", false):
			continue
		var there: Vector3 = arena.avatar_pos[p][1]
		if there.distance_to(here) > BLAST_REACH or not ShipInterior.line_of_sight(arena.ships[w[0]], here, there):
			continue
		c.hp = float(c.hp) - hurt
		if c.hp <= 0.0:
			arena._kill(p, "shot:%d" % peer)


## Why this player may not change race now, "" = they may: only at your own
## base, or on a ship docked there (vision's yes to call 5).
static func change_block(arena: Node, peer: int) -> String:
	const WHERE := "only at your own base"
	var c: Dictionary = arena.crew.get(peer, {})
	if arena.tutorial:
		return "not in a lesson"
	if arena.economy == null:
		return WHERE + ", or in the main menu"
	if c.is_empty() or float(c.get("dead", 0.0)) > 0.0:
		return WHERE
	var s = arena.ships.get(_aboard(c))
	if s == null or s.team != c.team or not (s.design.get("base", false) or arena.economy.docked_base(s) != null):
		return WHERE
	return "not during a fight" if Respawn.fighting(arena, s) else ""


## Host: a player's race. Levels start again (vision's yes to call 5).
static func become(arena: Node, peer: int, r: String) -> void:
	var c = arena.crew.get(peer)
	if c == null or not RACES.has(r) or str(c.get("race", "human")) == r:
		return
	c["race"] = r
	c["skill"] = fresh(c)
	c.erase("skill_named")
	arena.skills_of.erase(str(Net.players.get(peer, "")))
	Net.races[peer] = r
	c.hp = top_hp(c)
	arena._sync_crew.rpc(arena.crew)


## Points for mending: a second at full speed is one point, a trickle its
## share. What the system itself does to a hull that just sits in it (heat,
## burning gas, crush, radiation) pays nothing (vision, 23 Dec: no parking
## in a star's heat to train). `full` = what this tick could have mended.
static func earn_mend(arena: Node, peer: int, s: Node, i: int, had: float, full: float, delta: float) -> void:
	var got: float = s.hp[i] - had
	if got <= 0.0 or full <= 0.0:
		return
	var idle: float = minf(got, float(s.worn.get(i, 0.0)))
	if idle > 0.0:
		s.worn[i] = float(s.worn[i]) - idle
	if s.hp[i] >= s.max_hp[i]:
		s.worn.erase(i)
	earn(arena, peer, "fix", delta * PER_SEC * minf(1.0, (got - idle) / full))


static func words(c: Dictionary, what: String) -> String:
	var l := level(c, what)
	var more := roundi((rate(c, what) - 1.0) * 100.0)
	match what:
		"fix":
			return "FIX %d: you mend %d %% faster" % [l, more]
		"fight":
			return "FIGHT %d: you hit %d %% harder" % [l, more]
		"station":
			return "STATION %d: your station runs %d %% longer on a load" % [l, roundi(LONGER * l * 100.0)]
	return "CARRY %d: you load %s" % [l, "twice as fast" if more == 100 else "%d %% faster" % more]


## Host: `peer` did something that counts.
static func earn(arena: Node, peer: int, what: String, points: float) -> void:
	match what:   # told on the last page, also by who can learn no more
		"fix":
			Deeds.add(arena, peer, "fix", points / PER_SEC)
		"carry":
			Deeds.add(arena, peer, "loads", points / PER_LOAD)
		"fight":
			if points == PER_HIT:
				Deeds.add(arena, peer, "hand", 1.0)
	var c = arena.crew.get(peer)
	if c == null or not c.has("skill") or points <= 0.0:
		return
	var s: Array = c.skill.get_or_add(what, [0, 0.0])
	if s[0] >= TOP:
		return
	s[1] += points * float(race(c).get("learn", 1.0))
	arena.skills_dirty = true
	if s[1] < need(what, s[0]):
		return
	s[1] -= need(what, s[0])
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
	arena.races_clock += delta
	if arena.races_clock >= RACE_SECS:
		arena.races_clock = 0.0
		step_races(arena)
		Deeds.fly(arena, RACE_SECS)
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
		# A joining player's crew record is older than their name and the race
		# they picked, both come with Net._register.
		var pick := str(Net.races.get(peer, "human"))
		if old.is_empty() and pick != str(c.get("race", "human")):
			c["race"] = pick
			c["skill"] = fresh(c)
			c.hp = top_hp(c)
			arena.skills_dirty = true
		if not old.is_empty() and not arena.crew.has(old.peer):
			if old.race != str(c.get("race", "human")):
				c["race"] = old.race
				c.hp = minf(float(c.hp), top_hp(c))
			c.skill = old.skill
			arena.skills_dirty = true
		if old.is_empty() or not arena.crew.has(old.peer):
			arena.skills_of[who] = {"peer": peer, "skill": c.skill, "race": str(c.get("race", "human"))}
	if arena.skills_dirty:
		arena.skills_dirty = false
		arena._sync_crew.rpc(arena.crew)
