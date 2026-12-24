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
static var GAP := 1.0           # s between shots
static var AIM := 0.7           # s before the first one at somebody new
static var PACE := 0.8          # of a person's walk
static var BREAKS := 0.5        # of a person's sabotage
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
		var s = arena.ships.get(c.walk)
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


static func _sabotage(arena: Node, s: Node, d: Dictionary, _m: Dictionary, delta: float) -> void:
	for i in s.types.size():
		if s.hp[i] > 0.0 and (Defs.family(s.types[i]) in ["reactor", "shield"] or Defs.MODULES[s.types[i]].has("weapon")) and ShipInterior.in_reach(s, d.at, i):
			_break(arena, s, d, i, delta)
			return


static func _break(arena: Node, s: Node, d: Dictionary, i: int, delta: float) -> void:
	s.damage_module(i, Defs.SABOTAGE_RATE * BREAKS * delta, 0.0, arena)
	d.job = "sabotage|SABOTAGE|%.2f" % clampf(1.0 - s.hp[i] / maxf(s.max_hp[i], 1.0), 0.0, 1.0)


## Why it goes home now, "" = it stays. Without its own ship near there is
## nothing to go back to: it fights on.
static func _enough(arena: Node, _id: int, c: Dictionary, s: Node, m: Dictionary) -> String:
	var home = arena.ships.get(c.bot[0])
	if home == null or not home.alive or home.team != c.team or not arena.same_system(home, s) or home.global_position.distance_to(s.global_position) > HOME_REACH:
		return ""
	if c.hp < WEAK:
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
			m.begun = true   # shut in: it goes on with what it came for
			return false
	_walk(arena, c, s, d, m, delta)
	return true
