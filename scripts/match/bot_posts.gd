class_name BotPosts
extends RefCounted
## Bot teams and field posts (specs/bots-and-posts-plan.md, vision passed it).
## A team knows an enemy post once its sensors held it. One frigate or three
## corvettes go for it, everybody else keeps out of its reach, and a post that
## is hit calls its team. A raid on an Outpost always comes first.

const REACH := 1200.0          # m round an enemy post where only its raiders go (its longest gun: 900)
const NEED := 3.0              # a frigate or bigger counts 3, a corvette 1, a shuttle nothing
const STILL := 1.5             # raiders on the way in go on down to this
const GATHER_WAIT := 240.0     # s the first one waits for the rest
const RAID_TIME := 480.0       # s a raid may take
const ON_WAY_TIME := 300.0     # s raiders on their way to an Outpost may spend on a post they pass
const REST := 600.0            # s before a post that held is tried again
const CALL_AGAIN := 60.0       # s without a hit before the next one is news
const HELP_TIME := 30.0        # s after the last hit that help still sets out
const FOE_NEAR := 3000.0       # m round the post that count as its attackers

var rules: Node
var arena: Node
var known := {}     # team -> {post id: {"pos", "sys"}}
var raids := {}     # team -> {"base", "since", "go", "went"}
var rest := {}      # team -> {post id: clock}
var hits := {}      # post id -> clock of the last hit
var _hit_seen := {} # post id -> number of hits counted so far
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
	if r.get("way", false):
		return {}
	if not r.get("go", false) and _sum(group) < NEED:
		return {}
	if r.is_empty():
		var id := _best(t, s)
		if id < 0:
			return {}
		r = {"base": id, "since": -1.0, "go": false, "went": 0.0}
		raids[t] = r
	var at: Dictionary = known[t][r.base]
	if r.go:
		return {"goal": "strike", "dest": at.pos, "base": r.base, "sys": at.sys}
	return {"goal": "strike_gather", "dest": rules.gather_at(t, at.pos, at.sys) + rules._beside(s), "base": r.base, "sys": at.sys}


## A frigate on its way to raid an Outpost, not gone in yet, silences a post it
## knows in the system it passes, then flies on. (Matches 24 Dec: a team with a
## frigate is always on an Outpost raid, so without this no post was ever raided.)
func on_way(s: Node) -> Dictionary:
	var t: int = s.team
	var sys: int = rules.galaxy.ship_system(s)
	if weight(s) <= 0.0:
		return {}
	var r: Dictionary = raids.get(t, {})
	if r.is_empty():
		var id := _best(t, s, sys)
		if id < 0:
			return {}
		var with: Array = arena.ships.values().filter(func(o): return o.alive and o.team == t and rules.galaxy.ship_system(o) == sys and rules.st_prev(o) in ["gather", "strike"])
		if _sum(with) < NEED:
			return {}
		r = {"base": id, "since": rules.clock, "go": true, "went": rules.clock, "way": true}
		raids[t] = r
		arena.log_event("post_raid_on_way", {"team": t, "ships": with.size()})
	if not r.get("way", false) or int(known[t][r.base].sys) != sys:
		return {}
	return {"goal": "strike", "dest": known[t][r.base].pos, "base": r.base, "sys": sys}


func _best(t: int, s: Node, only_sys := -1) -> int:
	var best := -1
	var best_far := INF
	for id in known.get(t, {}):
		if not _standing(id) or rules.clock < float(rest.get(t, {}).get(id, 0.0)):
			continue
		var p = arena.ships.get(id)
		if p != null and rules.out.has(p.team):
			continue
		var at: Dictionary = known[t][id]
		if only_sys >= 0 and int(at.sys) != only_sys:
			continue
		var far: float = rules.galaxy.route(rules.galaxy.ship_system(s), at.sys).size() * 1e7
		if far == 0.0:
			far = s.global_position.distance_to(at.pos)
		if far < best_far:
			best_far = far
			best = id
	return best


func _step_raid(t: int) -> void:
	if not raids.has(t):
		return
	var r: Dictionary = raids[t]
	if not known.get(t, {}).has(r.base) or not _standing(r.base):
		if r.go and known[t].has(r.base):
			arena.log_event("post_raid_done", {"team": t, "secs": int(rules.clock - r.went)})
		raids.erase(t)
		return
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
		if rules.clock - r.went > 10.0 and (_sum(on_it) < STILL or rules.clock - r.went > (ON_WAY_TIME if r.get("way", false) else RAID_TIME)):
			arena.log_event("post_raid_off", {"team": t, "secs": int(rules.clock - r.went), "left": on_it.size()})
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
	if _sum(there) >= NEED and (there.size() == on_it.size() or rules.clock - r.since > GATHER_WAIT):
		r.go = true
		r.went = rules.clock
		arena.log_event("post_raid_goes_in", {"team": t, "ships": there.size()})
	elif rules.clock - r.since > GATHER_WAIT * 2.0:
		rest.get_or_add(t, {})[r.base] = rules.clock + REST   # the rest never came
		raids.erase(t)


## Whether a bot ship may pick this post as its target by itself.
func may_shoot(s: Node, p: Node) -> bool:
	if s.team >= rules.teams or s.design.get("base", false) or arena._has_human(s.ship_id):
		return true
	return int(rules.bot_goal_of(s).get("base", 0)) == p.ship_id and rules.st_prev(s) in ["raid", "strike"]


# --- Keep out -------------------------------------------------------------------

## Known enemy posts that still shoot, in this ship's system, but not the one it raids.
func _guns_near(s: Node) -> Array:
	var out := []
	if s.team >= rules.teams:
		return out
	var sys: int = rules.galaxy.ship_system(s)
	for id in known.get(s.team, {}):
		var at: Dictionary = known[s.team][id]
		if int(at.sys) == sys and _standing(id) and not (int(rules.bot_goal_of(s).get("base", 0)) == id and rules.st_prev(s) in ["raid", "strike"]):
			out.append(at.pos)
	return out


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
	arena._warn_team(p.team, "%s UNDER ATTACK" % p.mark_name().to_upper(), "in %s, marked on the map" % rules.galaxy.system(rules.galaxy.ship_system(p)).name)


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
			if e != null and e.alive and e.team != s.team and not Outpost.is_base(e) and arena.same_system(e, p) and e.global_position.distance_to(p.global_position) < FOE_NEAR \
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
