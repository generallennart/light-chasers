class_name BotBoard
extends RefCounted
## Bots that board (vision 24 Dec, specs/bot-boarding-plan.md). A boarder is
## one of its ship's own gun bots: its station stays empty until it is back.
## Aboard the enemy it is a crew record like a person's, marked "bot":
## [ship, station], so doors, locks, fire, air, the watch drone, pistols, the
## ALARM and the taking of a ship treat it as a person. It has no levels and
## never wakes at a station: dead means its seat waits for the medbay.
## It knows the ship's layout, never where people are. The host thinks.
## All numbers are knobs; G: bots "should be leagues worse than a player".

const FIRST_ID := 700000        # crew ids of boarders: no player ever has one
static var HP := 60.0
static var DAMAGE := 10.0
static var HITS := 0.85         # share of its shots that land
static var GAP := 1.0           # s between shots
static var AIM := 0.7           # s before the first one at somebody new
static var PACE := 0.8          # of a person's walk
static var BREAKS := 0.5        # of a person's sabotage
const STANDS := 0.58             # m its body floats over the floor, as at a seat
const REMEMBERS := 3.0          # s it goes for where it last saw somebody
const RETHINK := 0.5
const PATIENCE := 90.0          # s aboard with nothing begun
const WEAK := 20.0              # health it leaves at, with nobody in sight
const HOME_REACH := 250.0       # m to its own ship, or it stays and fights


static func is_bot(arena: Node, peer: int) -> bool:
	return arena.crew.get(peer, {}).has("bot")


## People in a list of crew: boarders of a bot ship are none.
static func person(c: Dictionary) -> bool:
	return not c.has("bot")


## Is the bot of this station away boarding? Every peer.
static func away(arena: Node, s: Node, seat: String) -> bool:
	for p in arena.crew:
		var b = arena.crew[p].get("bot")
		if b != null and b[0] == s.ship_id and b[1] == seat and float(arena.crew[p].get("dead", 0.0)) <= 0.0:
			return true
	return false


## Host: the bot of `seat` on `home` becomes a boarder (nowhere yet).
static func make(arena: Node, home: Node, seat: String) -> int:
	var id := FIRST_ID
	while arena.crew.has(id):
		id += 1
	arena.crew[id] = {"team": home.team, "ship": 0, "seat": "", "walk": 0, "hp": HP * arena.drone_health(home, seat) / Defs.DRONE_HP,
		"dead": 0.0, "carry": 0, "item": {}, "race": "human", "bot": [home.ship_id, seat]}
	arena.bot_minds[id] = mind()
	return id


static func mind() -> Dictionary:
	return {"path": [], "wait": 0.0, "think": 0.0, "see": 0.0, "shot": 0.0, "foe": null, "aboard": 0.0, "begun": false, "leave": "", "last": null}


## Host: it died (arena._kill). The record goes at the next step: whoever
## killed it may be walking through the crew list now.
static func died(arena: Node, peer: int) -> void:
	var c: Dictionary = arena.crew[peer]
	if arena.avatar_pos.has(peer):
		arena.bay_drone_gone.rpc(arena.avatar_pos[peer][0], arena.avatar_pos[peer][1])
	c.dead = 1.0
	c.hp = 0.0
	c.ship = 0
	c.seat = ""
	c.walk = 0
	for k in ["pod", "eva", "stun", "capture", "drone_told"]:
		c.erase(k)
	arena.evas.erase(peer)
	arena.avatar_pos.erase(peer)
	arena._captures.erase(peer)
	var home = arena.ships.get(c.bot[0])
	if home != null and home.alive:
		arena.drone_down(home, c.bot[1])


static func _forget(arena: Node, peer: int) -> void:
	arena.bot_minds.erase(peer)
	arena._pistol_cd.erase(peer)
	arena.crew.erase(peer)
	arena._crew_dirty = true


static func step(arena: Node, delta: float) -> void:
	for id: int in arena.bot_minds.keys():
		var c = arena.crew.get(id)
		if c == null or float(c.dead) > 0.0:
			_forget(arena, id)
			continue
		if arena._pods.has(id):
			_steer(arena, id, arena.bot_minds[id])
			continue
		if c.get("eva", false):
			_fly(arena, id, c, arena.bot_minds[id], delta)
			continue
		var s = arena.ships.get(c.walk)
		if s != null and s.ship_id == c.bot[0] and s.team == c.team and arena.avatar_pos.has(id):
			_back(arena, id, c, s)
			continue
		if s != null and arena.avatar_pos.has(id) and arena.person_stun(id) <= 0.0:
			_aboard(arena, id, c, s, arena.bot_minds[id], delta)


## The ship is its team's now: the boarder is the pilot, as a bot of that ship.
static func took(arena: Node, peer: int, s: Node) -> void:
	var c: Dictionary = arena.crew[peer]
	var home = arena.ships.get(c.bot[0])
	if home != null and home.alive:
		arena.drone_down(home, c.bot[1])   # its old station gets a new one
	var down: PackedStringArray = s.drones_down.duplicate()
	if down.has("helm"):
		down.remove_at(down.find("helm"))
	s.drones_down = down
	c.dead = 1.0
	c.walk = 0
	arena.avatar_pos.erase(peer)


static func _aboard(arena: Node, id: int, c: Dictionary, s: Node, m: Dictionary, delta: float) -> void:
	var a: Array = arena.avatar_pos[id]
	var d := {"at": a[1], "yaw": a[2], "pace": ShipInterior.walk_speed(s, a[1]) * PACE, "job": ""}
	m.aboard += delta
	m.think -= delta
	m.wait -= delta
	m.shot -= delta
	if not _fight(arena, id, c, s, d, m, delta):
		_go(arena, id, c, s, d, m, delta)
	if arena.avatar_pos.has(id):
		arena.avatar_pos[id] = [s.ship_id, d.at, d.yaw, d.job]


## Everybody it can see from `at`: [key, place], nearest first. Never read for
## anything else, so it knows of nobody behind a wall or a closed door.
static func seen(arena: Node, c: Dictionary, s: Node, at: Vector3) -> Array:
	var out := []
	var look := func(key: Array, there: Vector3) -> void:
		if ShipInterior.tile_of(there).y == ShipInterior.tile_of(at).y and there.distance_to(at) <= Defs.PISTOL_RANGE and ShipInterior.line_of_sight(s, at, there):
			out.append([key, there])
	for p in arena.crew:
		var o: Dictionary = arena.crew[p]
		if o.team == c.team or float(o.get("dead", 0.0)) > 0.0 or o.get("covered", false):
			continue
		if int(o.get("walk", 0)) == s.ship_id and arena.avatar_pos.has(p):
			look.call(["person", p], arena.avatar_pos[p][1])
		elif int(o.get("ship", 0)) == s.ship_id and str(o.get("seat", "")) != "":
			look.call(["person", p], ShipInterior.tile_center(ShipInterior.seat_tile(s, o.seat)))
	if s.team != c.team:
		for seat: String in arena.drone_seats(s):
			look.call(["bot", seat], BotFix.spot(s, seat))
		for i in s.house_drones:
			if not OutDrones.is_out(s.house_drones[i].kind):
				look.call(["drone", i], s.house_drones[i].at)
	out.sort_custom(func(x, y): return (x[1] as Vector3).distance_to(at) < (y[1] as Vector3).distance_to(at))
	return out


## An enemy in sight comes before everything else: it stands and shoots.
static func _fight(arena: Node, id: int, c: Dictionary, s: Node, d: Dictionary, m: Dictionary, delta: float) -> bool:
	var foes := seen(arena, c, s, d.at)
	if foes.is_empty():
		m.see = 0.0
		m.foe = null
		return false
	var foe: Array = foes[0]
	for f in foes:
		if f[0] == m.foe:
			foe = f   # stays on the one it aims at
	if foe[0] != m.foe:
		m.foe = foe[0]
		m.see = 0.0
	m.see += delta
	m.last = [foe[1], m.aboard + REMEMBERS]
	m.path = []
	d.yaw = atan2(d.at.x - foe[1].x, d.at.z - foe[1].z)
	if m.see >= AIM and m.shot <= 0.0:
		m.shot = GAP
		arena.boarder_shoots(id, s, foe)
	return true


static func _go(arena: Node, id: int, c: Dictionary, s: Node, d: Dictionary, m: Dictionary, delta: float) -> void:
	if m.last != null and m.aboard < float(m.last[1]):
		if (d.at as Vector3).distance_to(m.last[0]) > 1.0:
			if m.path.is_empty() and m.think <= 0.0:
				m.think = RETHINK
				var there := ShipInterior.tile_of(m.last[0])
				_way(s, d, m, func(_p, t): return t == there)
			if _walk(arena, c, s, d, m, delta):
				return
		m.last = null
	elif m.last != null:
		m.last = null
		m.path = []
	if m.leave == "":
		m.leave = _enough(arena, id, c, s, m)
		if m.leave != "":
			m.path = []
			arena._stop_capture(id, "", "the enemy left your %s. It is still yours")
			arena.log_event("bot_boarder_leaves", {"ship": s.display_name(), "why": m.leave})
	var goal := ShipInterior.seat_tile(s, "helm")
	var at_goal: bool = ShipInterior.tile_of(d.at) == goal
	if m.leave != "":
		if _out(arena, id, c, s, d, m, delta):
			return
	elif at_goal and m.path.is_empty():
		_at_helm(arena, id, c, s, d, m, delta)
		return
	if m.path.is_empty() and m.think <= 0.0:
		m.think = RETHINK
		_way(s, d, m, func(_p, t): return t == goal)
	if not _walk(arena, c, s, d, m, delta) and m.path.is_empty():
		_sabotage(arena, s, d, m, delta)   # no way on: what stands beside it


static func _way(s: Node, d: Dictionary, m: Dictionary, good: Callable) -> bool:
	var w = BayDrones.way(s, d.at, good)
	m.path = w if w != null else []
	return w != null


## One step along its path; a closed door is broken like a person breaks it.
static func _walk(arena: Node, c: Dictionary, s: Node, d: Dictionary, m: Dictionary, delta: float) -> bool:
	if m.path.is_empty():
		return false
	var here := ShipInterior.tile_of(d.at)
	var next := ShipInterior.tile_of(BayDrones._pos(m.path[0]))
	if not Hulk.ours(s, c.team) and ShipInterior.door_blocks(s, here, next):
		var k := ShipInterior.door_key(here, next)
		var mid := ShipInterior.door_mid(k)
		d.yaw = atan2(d.at.x - mid.x, d.at.z - mid.z)
		arena._work_door(c, s, k, d.at, delta)
		d.job = "sabotage|BREAKING A DOOR|%.2f" % float(arena._door_hurt.get([s.ship_id, k], 1.0))
		return true
	return BayDrones._walk(s, d, m, delta)


## In the cockpit or bridge: nobody living aboard, then it takes the ship;
## else it breaks the place (vision's call 1: at half a person's speed).
static func _at_helm(arena: Node, id: int, c: Dictionary, s: Node, d: Dictionary, m: Dictionary, delta: float) -> void:
	if s.team == c.team:
		return
	if arena._captures.has(id):
		m.begun = true
		return
	if arena.capture_block(s, c.team) == "":
		arena._start_capture(id, s)
		m.begun = arena._captures.has(id)
		return
	if arena.crew_aboard_of(s) == 0 and arena.drone_seats(s).is_empty() and BayDrones.guards(s) == 0:
		return   # its bots leave this very moment
	m.begun = true
	var i := Hulk.brain(s)
	if i >= 0 and s.hp[i] > 0.0:
		_break(arena, s, d, i, delta)
		if s.hp[i] <= 0.0:
			arena.log_event("bot_broke_helm", {"ship": s.display_name(), "team": s.team, "after": snappedf(m.aboard, 0.1)})


static func _sabotage(arena: Node, s: Node, d: Dictionary, _m: Dictionary, delta: float) -> void:
	for i in s.types.size():
		if s.hp[i] > 0.0 and (Defs.family(s.types[i]) in ["reactor", "shield"] or Defs.MODULES[s.types[i]].has("weapon")) and ShipInterior.in_reach(s, d.at, i):
			_break(arena, s, d, i, delta)
			return


static func _break(arena: Node, s: Node, d: Dictionary, i: int, delta: float) -> void:
	s.damage_module(i, Defs.SABOTAGE_RATE * BREAKS * delta, 0.0, arena)
	d.job = "sabotage|BREAKING THE %s|%.2f" % [ShipInterior.part_name(s.types[i]), clampf(1.0 - s.hp[i] / maxf(s.max_hp[i], 1.0), 0.0, 1.0)]


## Why it goes home now, "" = it stays. Without its own ship near there is
## nothing to go back to: it fights on.
static func _enough(arena: Node, id: int, c: Dictionary, s: Node, m: Dictionary) -> String:
	var home = arena.ships.get(c.bot[0])
	if m.has("shut_in") or home == null or not home.alive or home.team != c.team or not arena.same_system(home, s) or home.global_position.distance_to(s.global_position) > HOME_REACH:
		return ""
	if c.hp < WEAK and not arena._captures.has(id):
		return "hurt"
	if m.aboard > PATIENCE and not m.begun:
		return "too long"
	if arena.galaxy and arena.galaxy.jumping.has(s.ship_id):
		return "the ship jumps"
	return ""


## To the nearest hatch and out. False = there is no way out.
static func _out(arena: Node, id: int, c: Dictionary, s: Node, d: Dictionary, m: Dictionary, delta: float) -> bool:
	var k = Eva.hatch_here(s, d.at)
	if k != null and m.path.is_empty():
		c["hatch_at"] = [s.ship_id, k, arena._time]
		arena.board_heard.rpc("eva_out", s.ship_id, d.at, id, 0.0)
		arena.eva_start(id, Eva.hatch_outside(s, k), s.velocity, s)
		return true
	if m.path.is_empty() and m.think <= 0.0:
		m.think = RETHINK
		if not _way(s, d, m, func(p, _t): return Eva.hatch_here(s, p) != null):
			m.leave = ""
			m["shut_in"] = true   # it goes on with what it came for
			return false
	_walk(arena, c, s, d, m, delta)
	return true


# --- Off to board (step 2): when, the walk to the pod, the flight ---------------------

static var FIRST := 300.0       # s of a match without any (vision 24 Dec)
static var FOUGHT := 20.0       # s against this enemy: never the opening
const CLEAR := 3.0              # s without a working shield in the pod's way
const NEAR := 200.0             # m
const SLOWED := 0.4             # working share of its thrust
const HULL := 0.5               # of its own ship, or everybody is needed
const LOOK := 0.5               # s between two looks
const LOAD_AFTER := 8.0         # s of a fight before they carry a battery to the pod
const SHIPS := ["Wasp", "Siege Barge", "Vanguard"]   # Citadel later: a base breaker, it has other work
static var ANY := false         # tests: no wait, and a whole target will do


## Host, per ship: does its crew send somebody across?
static func plan(arena: Node, s: Node, delta: float) -> void:
	var t: float = float(s.get_meta("board_look", 0.0)) - delta
	if t > 0.0:
		s.set_meta("board_look", t)
		return
	s.set_meta("board_look", LOOK)
	if not s.alive or not s.types.has("pod") or s.design.get("base", false) or FieldPost.is_post(s) or CrewDrones.on(s) or s.has_meta("bots_sit") \
			or arena.tutorial != null or arena._team_has_humans(s.team):
		return
	var on = arena.ships.get(s.target_id)
	var fight: Array = s.get_meta("board_fight", [0, 0.0, 0.0])   # whom, how long, how long without a shield in the way
	if on == null or not _target(arena, s, on):
		if fight[0] != 0:
			s.set_meta("board_fight", [0, 0.0, 0.0])
		return
	if fight[0] != on.ship_id:
		fight = [on.ship_id, 0.0, 0.0]
	var bay := _bay(s)
	var from: Vector3 = s.global_transform * s.cell_pos(bay) if bay >= 0 else s.global_position
	var bare: bool = on.shield_blocks(from, on.global_position, Defs.POD_SHIELD_PASS).is_empty()
	fight = [fight[0], fight[1] + LOOK, fight[2] + LOOK if bare else 0.0]
	s.set_meta("board_fight", fight)
	if bay < 0 or not s.bot_out.is_empty() or not ready(arena, s, on, fight):
		return
	var seat := _who(arena, s)
	if seat == "":
		return
	var m := {"path": [], "think": 0.0, "wait": 0.0, "goal": "board", "bay": bay, "on": on.ship_id, "until": arena._time + 15.0}
	var way = BayDrones.way(s, BotFix.spot(s, seat), func(_p, q): return bay in ShipInterior.tiles(s).get(q, []))
	if way == null:
		return
	m.path = way
	var minds: Dictionary = s.get_meta("bot_fix", {})
	minds[seat] = m
	s.set_meta("bot_fix", minds)
	var out: Dictionary = s.bot_out.duplicate(true)
	out[seat] = {"at": BotFix.spot(s, seat), "yaw": 0.0, "job": ""}
	s.bot_out = out
	arena.log_event("bot_board_go", {"ship": s.display_name(), "on": on.display_name(), "seat": seat, "why": open_to(arena, on)})


static func _target(arena: Node, s: Node, on: Node) -> bool:
	return on.alive and on.team != s.team and not on.design.get("base", false) and not FieldPost.is_post(on) and arena.same_system(s, on) \
		and not Cloak.hides(on, s.team) and on.global_position.distance_to(s.global_position) < Defs.FIGHT_RANGE and not on.cruise


## The first pod bay that works and has its Command Points, -1 = none.
static func _bay(s: Node) -> int:
	for i in s.types.size():
		if s.types[i] == "pod" and s.hp[i] > 0.0 and s.is_online(i):
			return i
	return -1


## Slowed, held, or a shield it had is gone: "" = none of it, no boarding.
static func open_to(arena: Node, on: Node) -> String:
	var had := 0
	var works := 0
	for i in on.types.size():
		if Defs.family(on.types[i]) == "thruster":
			had += 1
			works += int(on.hp[i] > 0.0)
	if had > 0 and works < had * SLOWED:
		return "slowed"
	if ShipSystems.held_by(on, arena) != "":
		return "held"
	for a in on.shield_mods.size():
		if on.hp[on.shield_mods[a]] <= 0.0 or on.shield_arc_hp[a] <= 1.0:
			return "no shield"
	return "tests" if ANY else ""


static func ready(arena: Node, s: Node, on: Node, fight: Array) -> bool:
	var clock: float = arena.match_rules.clock if arena.match_rules else arena._time
	if not ANY and (clock < FIRST or fight[1] < FOUGHT or not s.design_name in SHIPS):
		return false
	if fight[2] < CLEAR or not s.pod_loaded or arena._time < float(s.get_meta("pod_ready_at", 0.0)):
		return false
	if s.rest_fraction() < HULL or s.get_meta("bot_flee", false) or s.jump_charge > 0.0 or open_to(arena, on) == "":
		return false
	if _shot_down(on) or _boarded(arena, s, on):
		return false
	if s.global_position.distance_to(on.global_position) > NEAR or not _way_free(arena, s, on):
		return false
	# One at a time; a ship with more pods sends a second once the first is in.
	var there := 0
	for p in arena.crew:
		var c: Dictionary = arena.crew[p]
		if c.team != s.team or float(c.get("dead", 0.0)) > 0.0:
			continue
		if c.has("pod") or c.get("capture", {}).get("ship", 0) == on.ship_id or c.has("bot") and c.get("eva", false):
			return false
		if int(c.get("walk", 0)) == on.ship_id:
			there += 1
	return there < (2 if Array(s.types).count("pod") > 2 else 1)


## Somebody is aboard s or on the way: its gunner stays and defends (two Wasps
## sent theirs at each other in the same second and swapped ships).
static func _boarded(arena: Node, s: Node, on: Node) -> bool:
	for p in arena.crew:
		var c: Dictionary = arena.crew[p]
		if c.team != s.team and float(c.get("dead", 0.0)) <= 0.0 \
				and (int(c.get("walk", 0)) == s.ship_id or int(arena.bot_minds.get(p, {}).get("on", 0)) == s.ship_id):
			return true
	return on.get_meta("bot_fix", {}).values().any(func(m): return m.get("goal", "") == "board" and int(m.get("on", 0)) == s.ship_id)


## Its point defence still works: a pod never gets through that.
static func _shot_down(on: Node) -> bool:
	for i in on.types.size():
		if Defs.family(on.types[i]) == "pd" and on.hp[i] > 0.0 and on.is_online(i):
			return true
	return false


## No rock and no other ship between them.
static func _way_free(arena: Node, s: Node, on: Node) -> bool:
	var a: Vector3 = s.global_position
	var b: Vector3 = on.global_position
	for rk in arena.rocks_near(a, int(s.system)):
		if Geometry3D.get_closest_point_to_segment(rk[0], a, b).distance_to(rk[0]) < rk[1] + 6.0:
			return false
	for o in arena.ships.values():
		if o != s and o != on and o.alive and arena.same_system(o, s) and Geometry3D.get_closest_point_to_segment(o.global_position, a, b).distance_to(o.global_position) < o.radius + 6.0:
			return false
	return true


## Who goes: a healthy gun bot at its station, never the pilot.
static func _who(arena: Node, s: Node) -> String:
	var best := ""
	var most := Defs.DRONE_HP * 0.7
	for seat: String in arena.drone_seats(s):
		if seat.begins_with("gun") and not s.bot_out.has(seat) and arena.drone_health(s, seat) > most:
			most = arena.drone_health(s, seat)
			best = seat
	return best


## BotFix: the bot of `seat` stands in the pod bay. True = it is gone.
static func board(arena: Node, s: Node, seat: String, m: Dictionary) -> bool:
	var on = arena.ships.get(m.on)
	var bay: int = m.bay
	if arena._time > m.until or on == null or not _target(arena, s, on) or not s.pod_loaded or s.hp[bay] <= 0.0 or s.get_meta("bot_flee", false):
		m.goal = "home"   # the moment has passed
		return false
	var from: Vector3 = s.global_transform * s.cell_pos(bay)
	var there := _lead(from, on, s.velocity)
	if not on.shield_blocks(from, on.global_position, Defs.POD_SHIELD_PASS).is_empty() or from.distance_to(there) > NEAR * 1.2 or not _way_free(arena, s, on):
		return false   # it waits in the pod
	var id := make(arena, s, seat)
	arena.bot_minds[id]["on"] = on.ship_id
	Cloak.end(s, arena, "a boarding pod")
	arena._launch(id, arena.crew[id], s, bay, (there - from).normalized())
	return true


## Where the enemy will be when the pod gets there.
static func _lead(from: Vector3, on: Node, _own: Vector3) -> Vector3:
	var at: Vector3 = on.global_position
	for k in 3:
		at = on.global_position + on.velocity * (from.distance_to(at) / Defs.POD_SPEED)
	return at


static func _steer(arena: Node, id: int, m: Dictionary) -> void:
	var on = arena.ships.get(int(m.get("on", 0)))
	if on != null and on.alive:
		var p: Dictionary = arena._pods[id]
		p.want = (_lead(p.pos, on, Vector3.ZERO) - (p.pos as Vector3)).normalized()


## Bots carry a battery to the pod once a fight lasts (Supply).
static func wants_load(s: Node) -> bool:
	return not s.pod_loaded and float(s.get_meta("board_fight", [0, 0.0, 0.0])[1]) >= LOAD_AFTER and _bay(s) >= 0


## Outside in a suit, on its way to its own ship: round every hull, then in by
## the nearest hatch. Its own ship too far or gone: it drifts, like anybody.
static func _fly(arena: Node, id: int, c: Dictionary, m: Dictionary, _delta: float) -> void:
	var e = arena.evas.get(id)
	var home = arena.ships.get(c.bot[0])
	if e == null or home == null or not home.alive or home.team != c.team:
		return
	var goal := Vector3.INF
	var ways: Array = Eva.entries(arena, c.team, e.pos, 2000.0, int(e.get("sys", -1))).filter(func(w): return w.ship == home)
	if ways.is_empty():
		return
	goal = ways[0].pos
	if goal.distance_to(e.pos) <= Eva.ENTER_DIST * 0.9:
		arena.eva_enter_as(id)
		return
	var want: Vector3 = (goal - e.pos).normalized()
	for o in arena.ships.values():
		if not (o.alive or Hulk.is_wreck(o)) or not Eva._in_sys(arena, o, int(e.get("sys", -1))):
			continue
		var away: Vector3 = e.pos - o.global_position
		if away.length() > o.radius + 12.0 or o.raycast_module(e.pos, goal) < 0:
			continue
		# A hull lies between: out from it and round.
		var out := away.normalized()
		var round := want - out * want.dot(out)
		want = (round.normalized() if round.length() > 0.05 else out.cross(Vector3.UP).normalized()) + out * (0.9 if away.length() < o.radius + 3.0 else 0.0)
	e.want = want.normalized()


## Back aboard its own ship: a bot on its feet, on the way to its station.
static func _back(arena: Node, id: int, c: Dictionary, s: Node) -> void:
	var seat: String = c.bot[1]
	arena._drone_hp[[s.ship_id, seat]] = Defs.DRONE_HP * clampf(c.hp / HP, 0.0, 1.0)
	var out: Dictionary = s.bot_out.duplicate(true)
	out[seat] = {"at": arena.avatar_pos[id][1], "yaw": 0.0, "job": ""}
	s.bot_out = out
	var minds: Dictionary = s.get_meta("bot_fix", {})
	minds[seat] = {"path": [], "think": 0.0, "wait": 0.0, "goal": "home"}
	s.set_meta("bot_fix", minds)
	arena.log_event("bot_boarder_back", {"ship": s.display_name(), "seat": seat})
	arena.avatar_pos.erase(id)
	_forget(arena, id)
