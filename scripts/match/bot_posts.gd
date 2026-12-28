class_name BotPosts
extends RefCounted
## Bot teams and field posts (specs/bots-and-posts-plan.md, vision passed it).
## A team knows an enemy post once its sensors held it. One frigate or three
## corvettes go for it, everybody else keeps out of its reach, and a post that
## is hit calls its team. A team that sets out for an Outpost takes a post it
## knows on the way first, if it has the ships for it.

const REACH := 1200.0          # m round an enemy post where only its raiders go (its longest gun: 900)
const NEED := 3.0              # a frigate or bigger counts 3, a corvette 1, a shuttle nothing
const STILL := 1.5             # raiders on the way in go on down to this
const GATHER_WAIT := 240.0     # s the first one waits for the rest
const RAID_TIME := 480.0       # s a raid may take
const FIRST_WAIT := 120.0      # the same two for a post before an Outpost raid: short,
const FIRST_TIME := 300.0      # the raid waits for it
const ON_WAY := 480.0          # s it waits for ships that are enough and still coming
const BUSY := 60.0             # s the raiders may turn to something else (a hunter on their neck)
const REST := 600.0            # s before a post that held is tried again
const CALL_AGAIN := 60.0       # s without a hit before the next one is news
const HELP_TIME := 30.0        # s after the last hit that help still sets out
const FOE_NEAR := 3000.0       # m round the post that count as its attackers

var rules: Node
var arena: Node
var known := {}     # team -> {post id: {"pos", "sys"}}
var raids := {}     # team -> {"base", "since", "go", "went", "first"}
var rest := {}      # team -> {post id: clock}
var hits := {}      # post id -> clock of the last hit
var _hit_seen := {} # post id -> number of hits counted so far
var _nests := {}    # system -> places of the pirate nests that stand
var _next := 0.0


func _init(the_rules: Node) -> void:
	rules = the_rules
	arena = rules.arena


## The one of this match, or null (posts off, test fights).
static func of(the_arena: Node) -> BotPosts:
	var r = the_arena.get("match_rules")
	return r.bot_posts if r != null and is_instance_valid(r) else null


func step() -> void:
	if rules.clock < _next:
		return
	_next = rules.clock + 1.0
	# Pirate nests: a bot team would only lose ships to three heavy guns (vision,
	# 28 Dec). Every home's scouts tell where they are, so all teams know.
	_nests.clear()
	for id in arena.ships:
		var n = arena.ships[id]
		if n.alive and is_nest(n):
			_nests.get_or_add(rules.galaxy.ship_system(n), []).append(n.global_position)
	for t in rules.teams:
		_learn(t)
		_step_raid(t)
	for id in arena.ships:
		var p = arena.ships[id]
		if p.alive and FieldPost.is_post(p):
			_step_call(p)


func _learn(t: int) -> void:
	var mine: Dictionary = known.get_or_add(t, {})
	for id in rules.galaxy.contacts.get(t, []):
		var p = arena.ships.get(id)
		if p != null and p.alive and p.team != t and FieldPost.is_post(p):
			if not mine.has(id):
				arena.log_event("post_seen", {"team": t, "of": p.team})
			mine[id] = {"pos": p.global_position, "sys": rules.galaxy.ship_system(p)}
	for id in mine.keys():
		var p = arena.ships.get(id)
		if p != null and (p.alive or Hulk.is_wreck(p)):
			if p.team == t:
				mine.erase(id)
			continue
		# It is gone, but the team only knows once somebody looks at the place.
		for o in arena.ships.values():
			if o.alive and o.team == t and rules.galaxy.ship_system(o) == int(mine[id].sys) and o.global_position.distance_to(mine[id].pos) < FOE_NEAR:
				mine.erase(id)
				break


# --- Attack ---------------------------------------------------------------------

static func weight(s: Node) -> float:
	match DesignLib.class_of(s.design.cells):
		"Shuttle", DesignLib.CLASS_BELOW:
			return 0.0
		"Corvette":
			return 1.0
	return 3.0


## The armed ships that may leave home, one in three stays (as on patrol).
func free_ships(t: int) -> Array:
	var fleet: Array = rules.bot_fleet(t)
	return fleet.slice(rules.home_guard(fleet.size())).map(func(id): return arena.ships[id])


static func _sum(ships: Array) -> float:
	return ships.reduce(func(v, s): return v + weight(s), 0.0)


## Whether this post stands and shoots (a silent one is left alone, but one
## that its owner brings back to life counts again).
func _standing(id: int) -> bool:
	var p = arena.ships.get(id)
	return p == null or p.alive   # one that is gone: they find out when they get there


## What a free armed ship does about posts, or {}.
func goal(s: Node) -> Dictionary:
	var t: int = s.team
	var group := free_ships(t)
	if not s in group:
		return {}
	var help := _help(s)
	if not help.is_empty():
		return help
	if rules.clock < float(Net.settings.get("bot_patrol_minute", rules.PATROL_MINUTE)) * 60.0 or weight(s) <= 0.0:
		return {}
	var r: Dictionary = raids.get(t, {})
	if not r.get("go", false) and _sum(group) < NEED:
		return {}
	return _join(t, s, false, [])


## The post a ship on its way to that Outpost takes first, or {}. Called only
## while the Outpost raid still gathers; who weighs nothing goes on gathering.
func first(s: Node, outpost: Node) -> Dictionary:
	var t: int = s.team
	if weight(s) <= 0.0 or MatchRules._adrift(s) or ShipSystems.can_jump_size(s) != "":
		return {}
	if not raids.get(t, {}).get("go", false):
		var able: Array = rules.bot_fleet(t).map(func(id): return arena.ships[id]).filter(func(o): return not MatchRules._adrift(o) and ShipSystems.can_jump_size(o) == "")
		if _sum(able) < NEED:
			return {}
	var here: int = rules.galaxy.ship_system(s)
	return _join(t, s, true, [here] + rules.galaxy.route(here, rules.galaxy.ship_system(outpost)))


## Its part in the team's raid on a post; starts one if there is a post to
## take, in one of these systems (none given: anywhere).
func _join(t: int, s: Node, before: bool, systems: Array) -> Dictionary:
	var r: Dictionary = raids.get(t, {})
	var stands = arena.ships.get(int(r.get("base", 0)))
	if stands != null and arena.team_out(stands.team):
		raids.erase(t)
		r = {}
	if r.is_empty():
		var id := _best(t, s, systems)
		if id < 0:
			return {}
		r = {"base": id, "since": -1.0, "go": false, "went": 0.0, "first": before}
		raids[t] = r
	r.first = before
	var at: Dictionary = known[t][r.base]
	if r.go:
		return {"goal": "strike", "dest": at.pos, "base": r.base, "sys": at.sys}
	return {"goal": "strike_gather", "dest": rules.gather_at(t, at.pos, at.sys) + rules._beside(s), "base": r.base, "sys": at.sys}


func _best(t: int, s: Node, systems := []) -> int:
	var best := -1
	var best_far := INF
	for id in known.get(t, {}):
		if not _standing(id) or rules.clock < float(rest.get(t, {}).get(id, 0.0)):
			continue
		var p = arena.ships.get(id)
		if p != null and rules.out.has(p.team):
			continue
		var at: Dictionary = known[t][id]
		if not systems.is_empty() and not int(at.sys) in systems:
			continue
		var far: float = rules.galaxy.route(rules.galaxy.ship_system(s), at.sys).size() * 1e7
		if far == 0.0:
			far = s.global_position.distance_to(at.pos)
		if far < best_far:
			best_far = far
			best = id
	return best


## How many of the ships that went in are dead now.
func _dead(r: Dictionary) -> int:
	return r.get("in", []).filter(func(id): return not arena.ships.has(id) or not arena.ships[id].alive).size()


func _step_raid(t: int) -> void:
	if not raids.has(t):
		return
	var r: Dictionary = raids[t]
	if not known.get(t, {}).has(r.base) or not _standing(r.base):
		if r.go and known[t].has(r.base):
			arena.log_event("post_raid_done", {"team": t, "secs": int(rules.clock - r.went), "ships": r["in"].size(), "dead": _dead(r)})
		raids.erase(t)
		return
	var wait: float = FIRST_WAIT if r.get("first", false) else GATHER_WAIT
	var time: float = FIRST_TIME if r.get("first", false) else RAID_TIME
	var at: Dictionary = known[t][r.base]
	var on_it := []
	var there := []
	var place: Vector3 = rules.gather_at(t, at.pos, at.sys)
	for id in arena.ships:
		var s = arena.ships[id]
		if s.alive and s.team == t and int(rules.bot_goal_of(s).get("base", 0)) == r.base and rules.st_prev(s) in ["strike", "strike_gather"]:
			on_it.append(s)
			if rules.galaxy.ship_system(s) == at.sys and s.global_position.distance_to(place) < rules.GATHER_NEAR:
				there.append(s)
	if r.go:
		if _sum(on_it) >= STILL:
			r["busy"] = rules.clock
		if rules.clock - float(r.get("busy", r.went)) > BUSY or _sum(r["in"].map(func(id): return arena.ships.get(id)).filter(func(o): return o != null and o.alive)) < STILL or rules.clock - r.went > time:
			arena.log_event("post_raid_off", {"team": t, "secs": int(rules.clock - r.went), "left": on_it.size(), "ships": r["in"].size(), "dead": _dead(r)})
			rest.get_or_add(t, {})[r.base] = rules.clock + REST
			raids.erase(t)
		return
	if on_it.is_empty():
		if rules.clock - float(r.get("made", rules.clock)) > 10.0:
			raids.erase(t)   # an Outpost raid or a call took them all
		r["made"] = r.get("made", rules.clock)
		return
	r["made"] = rules.clock
	if there.is_empty():
		r.since = -1.0
		return
	if r.since < 0.0:
		r.since = rules.clock
	if _sum(there) >= NEED and (there.size() == on_it.size() or rules.clock - r.since > wait):
		r.go = true
		r.went = rules.clock
		r["in"] = there.map(func(o): return o.ship_id)
		arena.log_event("post_raid_goes_in", {"team": t, "ships": there.size(), "weight": _sum(there), "first": r.get("first", false)})
	elif rules.clock - r.since > (wait * 2.0 if _sum(on_it) < NEED else maxf(wait * 2.0, ON_WAY)):   # a frigate flies 5 minutes from home
		rest.get_or_add(t, {})[r.base] = rules.clock + REST   # the rest never came
		raids.erase(t)


## Whether a bot ship may pick this post or pirate nest as its target by itself.
func may_shoot(s: Node, p: Node) -> bool:
	if s.team >= rules.teams or s.design.get("base", false) or arena._has_human(s.ship_id):
		return true
	return int(rules.bot_goal_of(s).get("base", 0)) == p.ship_id and rules.st_prev(s) in ["raid", "strike"]


# --- Keep out -------------------------------------------------------------------

## Known enemy posts that still shoot, and pirate nests, in this ship's system, but not the one it raids.
func _guns_near(s: Node) -> Array:
	var out := []
	if s.team >= rules.teams:
		return out
	var sys: int = rules.galaxy.ship_system(s)
	for id in known.get(s.team, {}):
		var at: Dictionary = known[s.team][id]
		if int(at.sys) == sys and _standing(id) and not (int(rules.bot_goal_of(s).get("base", 0)) == id and rules.st_prev(s) in ["raid", "strike"]):
			out.append(at.pos)
	out.append_array(_nests.get(sys, []))
	return out


static func is_nest(s: Node) -> bool:
	return s.team == MatchRules.PIRATE_TEAM and s.design.get("base", false)


func covered(s: Node, at: Vector3) -> bool:
	return _guns_near(s).any(func(p): return p.distance_to(at) < REACH)


## Where to fly to reach `dest` without coming under a post's guns.
func way(s: Node, dest: Vector3) -> Vector3:
	for p in _guns_near(s):
		var off: Vector3 = dest - p
		if off.length() < REACH:   # what it wants lies under the guns: wait outside
			var side: Vector3 = off if off.length() > 1.0 else s.global_position - p
			dest = p + side.normalized() * (REACH + 100.0)
		var from: Vector3 = s.global_position
		if from.distance_to(p) < REACH:
			continue   # inside already: straight on, out of it
		var line: Vector3 = dest - from
		var k: float = (p - from).dot(line) / maxf(line.length_squared(), 1.0)
		if k <= 0.0 or k >= 1.0:
			continue
		var near: Vector3 = from + line * k
		if near.distance_to(p) < REACH:
			var out: Vector3 = near - p
			if out.length() < 1.0:
				out = line.cross(Vector3.UP)
			return p + out.normalized() * (REACH * 1.3)
	return dest


# --- Defence --------------------------------------------------------------------

func _step_call(p: Node) -> void:
	var n := int(p.get_meta("foe_hit_n", 0))
	if n == int(_hit_seen.get(p.ship_id, 0)):
		return
	_hit_seen[p.ship_id] = n
	var last: float = hits.get(p.ship_id, -INF)
	hits[p.ship_id] = rules.clock
	if rules.clock - last < CALL_AGAIN:
		return
	arena.log_event("post_called", {"team": p.team, "by": int(p.get_meta("foe_hit_team", -1))})
	arena._warn_team(p.team, "YOUR %s UNDER ATTACK" % p.mark_name().to_upper(), "in %s, marked on the map" % rules.galaxy.system(rules.galaxy.ship_system(p)).name)
	arena.news_to(p.team, "post_blow")


func attacked(id: int) -> bool:
	return rules.clock - float(hits.get(id, -INF)) < HELP_TIME


func _help(s: Node) -> Dictionary:
	for id in hits:
		var p = arena.ships.get(id)
		if p == null or not p.alive or p.team != s.team or not attacked(id) or not arena.same_system(p, s):
			continue
		var foe = null
		for e_id in rules.galaxy.contacts.get(s.team, []):
			var e = arena.ships.get(e_id)
			if e != null and e.alive and e.team != s.team and not arena.team_out(e.team) and not Outpost.is_base(e) and arena.same_system(e, p) and e.global_position.distance_to(p.global_position) < FOE_NEAR \
					and (foe == null or e.global_position.distance_to(p.global_position) < foe.global_position.distance_to(p.global_position)):
				foe = e
		if foe != null and not rules._outmatched(s, foe):
			return {"goal": "help", "dest": foe.global_position, "base": id, "sys": rules.galaxy.ship_system(p)}
	return {}


## A post of the team worth a look on patrol, or null.
func own_post(t: int) -> Node:
	for p in arena.ships.values():
		if p.alive and p.team == t and FieldPost.is_post(p):
			return p
	return null
