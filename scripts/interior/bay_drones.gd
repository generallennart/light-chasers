class_name BayDrones
extends RefCounted
## Real drones inside the ship (specs/drones-plan.md, A and B passed by
## vision 23 Dec). A drone bay holds bodies on racks. Somebody brings a
## battery and starts one: it walks, works and can be shot. One bay, one
## drone out. A destroyed one never comes back by itself.
##   mend   fire, then breaches, then broken parts, half as fast as a person
##   watch  walks to boarders and shoots them; counts as crew to be cleared
##   guard  flies outside, round its own hull: OutDrones
##   fight  flies out to an enemy ship and shoots it: OutDrones
## On the ship, for every peer: house_drones {bay part: {kind, hp, at, yaw,
## job}} and drone_rack {bay part: bodies left} (missing = full). The host
## thinks; paths are kept in ship meta "drone_minds".

const BODIES := 3
const START := 3.0          # seconds at the bay
const BACK := 1.0
const PACE := 3.35          # m/s; a person walks 5
const MEND := 0.5           # of a person's work without levels
static var HP := {"mend": 40.0, "watch": 120.0, "guard": 40.0, "fight": 40.0, "crew": 40.0}
const THINK := 0.5
const RETHINK := 2.0        # after finding no way
const COST := {"ferrite": 40, "volatiles": 10}   # a body, at a dock
const NAMES := {"mend": "MENDING DRONE", "watch": "WATCH DRONE", "guard": "GUARD DRONE", "fight": "FIGHTING DRONE", "crew": "CREWMATE"}
## Bays that no longer start (vision 25 Dec, G: "using drones to automate stuff is
## NOT what you do"): nobody's hands are replaced by a machine that mends. A saved
## ship keeps the part, it only stands there. --all-parts and tests bring it back.
static var SHELVED := ["mend"]
const BOT_START := 9.0      # s a bot crew needs to start one, the first or the next: a person's time with a battery (vision, QA round 30)
static var AIM := 1.0       # s it takes aim before the first shot: you see it first
# The watch drone (vision 24 Dec, after QA round 35): one person who fights it
# wins and loses a third, one who runs past is caught, two beat it easily.
static var WATCH_DAMAGE := 10.0
static var WATCH_GAP := 0.5
static var HUNT := 1.3      # of a running person's pace, while somebody is aboard
const KEEP := 2.6          # m it backs off to when somebody walks into it (vision, QA round 38: it stood inside them) ...
const TOO_NEAR := 2.2      # ... from nearer than this
const ELBOW := 1.0         # m: in a room too small for KEEP it still stays this far
const FORGETS := 3.0       # s out of sight until it has to aim again
const NEAR := 8.0           # m: its turn on somebody else is heard
const POST := 4.5           # m from the bridge where it waits
static var STOP_AT := 3.0        # m: a watch drone comes no closer
const GAP := 0.9            # m between two that stand: in one spot they read as one


static func kind(s: Node, i: int) -> String:
	return str(Defs.MODULES[s.types[i]].get("bay", ""))


## This part of type t is a bay that no longer starts.
static func shelved(t: String) -> bool:
	return str(Defs.MODULES[t].get("bay", "")) in SHELVED and not DesignLib.all_parts()


static func bodies(s: Node, i: int) -> int:
	return int(s.drone_rack.get(i, BODIES))


static func running(s: Node, i: int) -> bool:
	if i < 0:
		return s.alive and s.wreck < 0.0   # a crew drone (CrewDrones) has no bay
	return s.alive and s.wreck < 0.0 and s.hp[i] > 0.0 and s.is_online(i) and s.has_power()


## Why a sound bay is off, as the weapon bar says it.
static func _off(s: Node, i: int) -> String:
	if not s.has_power():
		return "the ship has NO POWER"
	if ShipSystems.disabled(s, i) and (i >= s.online.size() or s.online[i] == 1):
		return {"HACK": "HACKED", "EMP": "hit by EMP"}.get(ShipSystems.off_cause(s, i), "hit by ION")
	var short: int = s.cp_needed() - s.cp_supply()
	return "needs %d more crew aboard (Command Points)" % maxi(1, ceili(float(short) / float(Defs.CP_PER_PLAYER)))


## Living watch drones with power: crew to be cleared before a take.
static func guards(s: Node) -> int:
	var n := 0
	for i: int in s.house_drones:
		n += 1 if s.house_drones[i].kind in ["watch", "crew"] and running(s, i) else 0
	return n


# --- At the bay ----------------------------------------------------------------

## USE at bay i, as Interior.use_action answers; "do" is empty where only a
## reason can be given.
static func use(s: Node, i: int, carry: int) -> Dictionary:
	var what: String = NAMES[kind(s, i)]
	var no := func(why: String) -> Dictionary: return {"do": "", "module": -1, "bay": i, "hold": false, "text": why}
	if s.hp[i] <= 0.0:
		return {}
	if shelved(s.types[i]):
		return no.call("%s: does not start any more, hold {fix} at what is broken" % what)
	if s.house_drones.has(i):
		if carry > 0:
			return {}
		if s.house_drones[i].get("home", false):
			return no.call("%s: on its way back" % what)
		return {"do": "drone_back", "module": i, "hold": true, "time": BACK, "text": "Hold {use}: call the %s back" % what}
	if bodies(s, i) <= 0:
		return no.call("%s: NO BODIES LEFT, refilled at a dock" % what)
	if not running(s, i):
		return no.call("%s: OFF, %s" % [what, _off(s, i)])
	if OutDrones.is_out(kind(s, i)) and OutDrones.way_out(s, i).is_empty():
		return no.call("%s: NO WAY OUT, every side of its bay is walled in" % what)
	if carry <= 0:
		return no.call("%s READY, %d LEFT: bring a battery to start one" % [what, bodies(s, i)])
	return {"do": "drone_start", "module": i, "hold": true, "time": START, "text": "Hold {use}: START the %s (1 battery)" % what}


static func start(arena: Node, s: Node, i: int) -> bool:
	if s.house_drones.has(i) or bodies(s, i) <= 0 or not running(s, i) or shelved(s.types[i]):
		return false
	var rack: Dictionary = s.drone_rack.duplicate()
	rack[i] = bodies(s, i) - 1
	s.drone_rack = rack
	var t := ShipInterior.nearest_walkable(s, s.cells[i])
	var k := kind(s, i)
	var at: Vector3 = OutDrones.gate(s, i) if OutDrones.is_out(k) else ShipInterior.open_spot(s, t, ShipInterior.tile_center(t))
	_put(s, i, {"kind": k, "hp": HP[k], "at": at, "yaw": 0.0, "job": ""})
	arena.log_event("bay_drone_start", {"ship": s.display_name(), "kind": k, "left": rack[i]})
	return true


static func call_back(s: Node, i: int) -> void:
	if s.house_drones.has(i):
		var d: Dictionary = s.house_drones[i].duplicate()
		d["home"] = true
		_put(s, i, d)
		_minds(s).erase(i)


static func new_mind() -> Dictionary:
	return {"path": [], "think": 0.0, "wait": 0.0, "shot": 0.0, "rank": 9}


static func _put(s: Node, i: int, d: Dictionary) -> void:
	var all: Dictionary = s.house_drones.duplicate()
	all[i] = d
	s.house_drones = all


static func _drop(s: Node, i: int) -> void:
	var all: Dictionary = s.house_drones.duplicate()
	all.erase(i)
	s.house_drones = all
	_minds(s).erase(i)


## Host: somebody shot it.
static func hurt(arena: Node, s: Node, i: int, damage: float, by: int) -> void:
	if not s.house_drones.has(i):
		return
	var d: Dictionary = s.house_drones[i].duplicate()
	d.hp = float(d.hp) - damage
	if d.hp > 0.0:
		_put(s, i, d)
		return
	_drop(s, i)
	if d.kind == "crew":
		CrewDrones.died(s, "", i)
	s.remove_meta("bay_want_%d" % i)
	arena.log_event("bay_drone_killed", {"ship": s.display_name(), "kind": d.kind, "by": by})
	arena.bay_drone_gone.rpc(s.ship_id, s.global_transform.affine_inverse() * OutDrones.world(s, d) if OutDrones.is_out(d.kind) else d.at, d.kind == "crew")


## A docked ship buys missing bodies (economy, like spare rounds).
static func refill(s: Node, can: Callable, pay: Callable) -> void:
	for i in s.types.size():
		if kind(s, i) == "" or s.hp[i] <= 0.0 or bodies(s, i) >= BODIES - (1 if s.house_drones.has(i) else 0) or not can.call(COST):
			continue
		pay.call(COST)
		var rack: Dictionary = s.drone_rack.duplicate()
		rack[i] = bodies(s, i) + 1
		s.drone_rack = rack


# --- Walking ---------------------------------------------------------------------

static func _minds(s: Node) -> Dictionary:
	if not s.has_meta("drone_minds"):
		s.set_meta("drone_minds", {})
	return s.get_meta("drone_minds")


static func _spot(p: Vector3) -> Vector3i:
	return FloorPlan.spot_of(p, ShipInterior.tile_of(p).y)


static func _pos(q: Vector3i) -> Vector3:
	var y: float = ShipInterior.tile_center(Vector3i(0, q.y, 0)).y
	return Vector3(q.x * FloorPlan.SPOT, y, q.z * FloorPlan.SPOT)


## Every floor spot a body fits on, once per ship and set of holes.
static func _floor(s: Node) -> Dictionary:
	var stamp: int = hash(s.ghost) ^ (hash(s.lost) * 3)
	var m = s.get_meta("drone_floor") if s.has_meta("drone_floor") else null
	if m != null and m[0] == stamp:
		return m[1]
	var out := {}
	for t: Vector3i in ShipInterior.tiles(s):
		if not ShipInterior.walkable(s, t):
			continue
		var c := FloorPlan.spot_of(ShipInterior.tile_center(t), t.y)
		for dx in [-1, 0, 1]:
			for dz in [-1, 0, 1]:
				var q := c + Vector3i(dx, 0, dz)
				if ShipInterior.can_stand(s, _pos(q)):
					out[q] = t
	s.set_meta("drone_floor", [stamp, out])
	return out


## The shortest way from `from` to the first spot `good` says yes to: a list
## of spots, [] = already there, null = no way. Locked doors are passed (they
## cost a wait), closed rooms are not entered.
static func way(s: Node, from: Vector3, good: Callable, avoid := Vector3.INF, bars := {}) -> Variant:   # bars: tiles never walked on
	var ground := _floor(s)
	var a := _spot(from)
	var lost := not ground.has(a)   # the floor under it is shot away: first back onto what is left
	if lost:
		var best := INF
		var on := ShipInterior.tile_of(from)
		var gone := not ShipInterior.walkable(s, on)
		for q: Vector3i in ground:
			if gone and (q.y != on.y or not ShipInterior.links(s).has(Doorways.key(on, ground[q]))):
				continue   # never through a wall
			var d := _pos(q).distance_to(from)
			if d < best:
				best = d
				a = q
		if best == INF:
			return null
	var back := {a: a}
	var todo: Array[Vector3i] = [a]
	var head := 0
	while head < todo.size():
		var q: Vector3i = todo[head]
		head += 1
		if good.call(_pos(q), ground[q]):
			var out: Array[Vector3i] = []
			while q != a:
				out.push_front(q)
				q = back[q]
			if lost:
				out.push_front(a)
			return out
		var t: Vector3i = ground[q]
		for d: Vector3i in ShipInterior.FLAT:
			var n := q + d
			if back.has(n) or not ground.has(n):
				continue
			if avoid != Vector3.INF and _pos(n).distance_to(avoid) < minf(1.2, _pos(q).distance_to(avoid)):
				continue   # not through them
			var u: Vector3i = ground[n]
			if bars.has(u):
				continue
			if u != t and (not ShipInterior.connected(s, t, u) or RoomSeal.stops(s, t, u)):
				continue
			back[n] = q
			todo.append(n)
		for up in [1, -1]:
			var u2 := t + Vector3i(0, up, 0)
			if not ShipInterior.has_ladder(s, t, up) or RoomSeal.stops(s, t, u2):
				continue
			var n2 := _spot(ShipInterior.climb(s, _pos(q), up))
			if n2.y == u2.y and ground.has(n2) and not back.has(n2):
				back[n2] = q
				todo.append(n2)
	return null


## Is `p` where another drone works, lies or is going to? One that only waits
## steps aside by itself, unless `idle` asks for those too.
static func _taken(s: Node, me: int, p: Vector3, idle := false) -> bool:
	for j: int in s.house_drones:
		var o: Dictionary = s.house_drones[j]
		if j == me or o.get("home", false) or OutDrones.is_out(o.kind):
			continue
		var path: Array = _minds(s).get(j, {}).get("path", []) if o.job != "off" else []
		if path.is_empty() and o.job == "" and not idle:
			continue
		if (o.at if path.is_empty() else _pos(path[-1])).distance_to(p) < GAP:
			return true
	return false


# --- Host, every tick ------------------------------------------------------------

static func step(arena: Node, s: Node, delta: float) -> void:
	if arena.team_out(s.team):
		if not s.house_drones.is_empty():
			s.house_drones = {}   # a guard standing on would block who takes the ship
			_minds(s).clear()
		return
	# Crewmates never start one: on a ship of people only a person's hand does.
	if s.alive and not CrewDrones.on(s) and arena._bots_allowed(s.team, s) and arena.crew_aboard_of(s) == 0:
		var t: float = float(s.get_meta("drone_bots", 0.0)) - delta
		s.set_meta("drone_bots", 1.0 if t <= 0.0 else t)
		if t <= 0.0:
			step_bots(arena, s)
	for i: int in s.house_drones.keys():
		var d: Dictionary = s.house_drones[i].duplicate()
		if not s.alive or i >= 0 and s.ghost[i]:
			_drop(s, i)
			continue
		if not running(s, i):
			d.job = "off"
			_put(s, i, d)
			continue
		var m: Dictionary = _minds(s).get_or_add(i, new_mind())
		m["me"] = i
		m.think -= delta
		m.wait -= delta
		m.shot -= delta
		d.job = ""
		if d.get("home", false):
			if _home(s, i, d, m, delta):
				continue
		elif d.kind == "crew":
			CrewDrones.work(arena, s, i, d, m, delta)
		elif d.kind == "mend":
			_mend(s, d, m, delta)
		elif OutDrones.is_out(d.kind):
			if d.kind == "fight":
				OutDrones.fight(arena, s, d, m, delta)
			else:
				OutDrones.guard(arena, s, i, d, m, delta)
		else:
			_watch(arena, s, d, m, delta)
		if d.job == "" and m.path.is_empty() and not d.get("home", false) and _taken(s, i, d.at, true):
			var aside = way(s, d.at, func(p, _t): return not _taken(s, i, p, true))
			m.path = aside if aside != null else []
			m.rank = 9
		_put(s, i, d)
		if d.hp <= 0.0:
			hurt(arena, s, i, 0.0, 0)   # burnt or out of air


## One tick along the path; true while under way.
static func _walk(s: Node, d: Dictionary, m: Dictionary, delta: float) -> bool:
	if m.path.is_empty():
		return false
	if m.wait > 0.0:
		return true
	var q: Vector3i = m.path[0]
	var here := ShipInterior.tile_of(d.at)
	var to := _pos(q)
	var there := ShipInterior.tile_of(to)
	if here != there:
		if ShipInterior.walkable(s, here) and (not ShipInterior.connected(s, here, there) or RoomSeal.stops(s, here, there)):
			m.path = []
			return false
		if here.y != there.y:
			d.at = to
			m.path.remove_at(0)
			return true
		var k := ShipInterior.door_key(here, there)
		if s.door_locked(k) and m.get("passed") != k:
			m["passed"] = k          # leans on it as long as crew do
			m.wait = Defs.LOCK_PASS
			return true
	else:
		m.erase("passed")
	var off := Vector3(to.x - d.at.x, 0, to.z - d.at.z)
	if off.length() > 0.02:
		d.yaw = atan2(-off.x, -off.z)
	d.at = (d.at as Vector3).move_toward(to, float(d.get("pace", PACE)) * delta)
	if (d.at as Vector3).distance_to(to) < 0.02:
		m.path.remove_at(0)
	return true


static func _home(s: Node, i: int, d: Dictionary, m: Dictionary, delta: float) -> bool:
	var out := OutDrones.is_out(d.kind)
	if not out and _walk(s, d, m, delta):
		return false
	if OutDrones.homeward(s, i, d, delta) if out else i in ShipInterior.tiles(s).get(ShipInterior.tile_of(d.at), []):
		var rack: Dictionary = s.drone_rack.duplicate()
		rack[i] = mini(BODIES, bodies(s, i) + 1)
		s.drone_rack = rack
		_drop(s, i)
		return true
	if not out and m.think <= 0.0:
		m.think = RETHINK
		var w = way(s, d.at, func(_p, t): return i in ShipInterior.tiles(s).get(t, []))
		m.path = w if w != null else []
	return false


static func _near(p: Vector3, t: Vector3i, at: Vector3i) -> bool:
	if t.y != at.y:
		return false
	var c := ShipInterior.tile_center(at)
	return Vector2(c.x - p.x, c.z - p.z).length() <= ShipInterior.REACH


## Rank 2 = broken, 3 = damaged. Parts torn off are not its job.
static func _sore(s: Node, i: int, rank: int) -> bool:
	return s.ghost[i] == 0 and (s.hp[i] <= 0.0 if rank == 2 else s.hp[i] > 0.0 and s.hp[i] < s.max_hp[i])


## Which of those parts are worked from which floor tile: {tile: [parts]}.
static func _sore_at(s: Node, rank: int) -> Dictionary:
	var out := {}
	for i in s.types.size():
		if _sore(s, i, rank):
			for c: Vector3i in s.cells_of(i):
				for d: Vector3i in [Vector3i.ZERO] + ShipInterior.FLAT:
					(out.get_or_add(c + d, []) as Array).append(i)
	return out


## Fire first, then breaches, then the nearest broken part, then dents.
static func _mend(s: Node, d: Dictionary, m: Dictionary, delta: float) -> void:
	var open: Array = s.breaches.keys().filter(func(t): return s.breaches[t] < 1.0)
	var top := 0 if not s.fires.is_empty() else (1 if not open.is_empty() else 2)   # the best rank that may be waiting
	if m.think <= 0.0 and (m.path.is_empty() or top < int(m.rank)) and top < int(m.get("doing", 9)):
		m.think = THINK
		for rank in range(top, 4):
			var sore := _sore_at(s, rank) if rank >= 2 else {}
			if rank >= 2 and sore.is_empty():
				continue
			var goal := {"sore": sore}
			var good := func(p: Vector3, t: Vector3i) -> bool:
				if _taken(s, int(m.get("me", -1)), p):
					return false
				if rank == 0:
					return s.fires.keys().any(func(f): return _near(p, t, f) and (f == t or ShipInterior.connected(s, t, f)))
				if rank == 1:
					return open.any(func(f): return _near(p, t, f) and (f == t or ShipInterior.connected(s, t, f)))
				return goal.sore.get(t, []).any(func(i): return ShipInterior.in_reach(s, p, i))
			# Two drones split the parts: one another is at counts only when
			# nothing else is left.
			var w = null
			var others: Array = _minds(s).values().filter(func(o): return not is_same(o, m)).map(func(o): return int(o.get("claim", -1)))
			if rank >= 2 and others.any(func(o): return o >= 0):
				var all := sore
				sore = {}
				for t: Vector3i in all:
					sore[t] = all[t].filter(func(i): return not i in others)
				goal.sore = sore
				w = way(s, d.at, good)
				if w == null:
					sore = all
					goal.sore = all
			if w == null:
				w = way(s, d.at, good)
			m.claim = -1
			if w != null:
				if rank >= 2:
					var end: Vector3 = d.at if w.is_empty() else _pos(w[-1])
					for i in sore.get(ShipInterior.tile_of(end), []):
						if ShipInterior.in_reach(s, end, i):
							m.claim = i
							break
				m.path = w
				m.rank = rank
				break
			m.think = RETHINK
	if _walk(s, d, m, delta):
		return
	var part: float = d.get("mend", MEND)
	var burning: bool = not s.fires.is_empty()
	if Hazards.work(s, d.at, delta * part):
		d.job = "fire" if burning else "breach"
		m.doing = 0 if burning else 1
		return
	# Parts in steps of a fifth of a second: each one is sent to everybody.
	m.tick = float(m.get("tick", 0.0)) + delta
	if m.tick < 0.2:
		d.job = "mend" if int(m.get("doing", 9)) in [2, 3] else ""
		return
	var worth: float = m.tick
	m.tick = 0.0
	m.doing = 9
	for rank in [2, 3]:
		var here: Array = _sore_at(s, rank).get(ShipInterior.tile_of(d.at), [])
		if int(m.get("claim", -1)) in here:
			here.push_front(m.claim)
		for i in here:
			if ShipInterior.in_reach(s, d.at, i):
				s.heal_module(i, Defs.REPAIR_RATE * part * worth, s.team)
				d.job = "mend"
				m.doing = rank
				return


static func _watch(arena: Node, s: Node, d: Dictionary, m: Dictionary, delta: float) -> void:
	var foes := []
	for p in arena.crew:
		var c: Dictionary = arena.crew[p]
		if c.team != s.team and int(c.get("walk", 0)) == s.ship_id and float(c.get("dead", 0.0)) <= 0.0 and arena.avatar_pos.has(p) and not c.get("covered", false):
			foes.append(p)
	if foes.is_empty():
		if m.get("hunt", false):
			m.path = []
		m["hunt"] = false
		m["foe"] = 0
		d["foe"] = 0
		d["pace"] = PACE
		if m.think <= 0.0 and m.path.is_empty():
			m.think = RETHINK
			_post(s, d, m)
		_walk(s, d, m, delta)
		return
	m["hunt"] = true
	d["pace"] = HUNT * ShipInterior.walk_speed(s, d.at)
	var sees := func(p: Vector3, far: float) -> int:
		for f in foes:
			if not arena.avatar_pos.has(f):
				continue   # its last shot killed them
			var there: Vector3 = arena.avatar_pos[f][1]
			if ShipInterior.tile_of(there).y == ShipInterior.tile_of(p).y and there.distance_to(p) <= far and ShipInterior.line_of_sight(s, p, there):
				return f
		return 0
	var f: int = sees.call(d.at, Defs.PISTOL_RANGE)
	# It aims at a door of its room that somebody breaks: they are heard for 3 s,
	# and the seat behind that door may lie one step away (new Prospector, 28 Dec).
	var at_doors: Array = [] if f != 0 else s.door_work.keys().filter(func(k): return s.door_work[k][1] and k.y == ShipInterior.tile_of(d.at).y \
		and ShipInterior.door_mid(k).distance_to(d.at) <= Defs.PISTOL_RANGE and ShipInterior.door_tiles(k).any(func(t): return ShipInterior.line_of_sight(s, d.at, ShipInterior.tile_center(t))))
	var heard: bool = not at_doors.is_empty()
	m["rung"] = maxf(0.0, float(m.get("rung", 0.0)) - delta)
	if heard and float(m.get("heard", 0.0)) <= 0.0 and m.rung <= 0.0:   # whoever stands at that door hears it turn
		m["rung"] = FORGETS
		arena.bay_drone_hears.rpc(s.ship_id, int(m.get("me", -1)), at_doors[0])
	if heard:
		m["heard"] = minf(AIM, float(m.get("heard", 0.0)) + delta)
	elif f != 0 or float(m.get("unseen", 0.0)) > FORGETS:
		m["heard"] = 0.0 if f == int(m.get("foe", 0)) or f == 0 else m.get("heard", 0.0)
	m["unseen"] = 0.0 if f != 0 else float(m.get("unseen", 0.0)) + delta
	if f != 0 and f != int(m.get("foe", 0)) or m.unseen > FORGETS:   # one it lost for a moment it need not aim at anew
		m["foe"] = f
		m.shot = maxf(m.shot, AIM - float(m.get("heard", 0.0)))
		m["fired"] = false
		d["foe"] = f
	if f != 0:
		m.shot = maxf(m.shot, m.rung - (FORGETS - AIM))   # never sooner than AIM after that sound (vision, 29 Dec)
		var at: Vector3 = arena.avatar_pos[f][1]
		d.yaw = atan2(d.at.x - at.x, d.at.z - at.z)
		d.job = "shoot" if m.get("fired", false) else "aim"
		d["aim"] = clampf(m.shot / AIM, 0.0, 1.0)   # of its aiming time left: the ring that closes on it
		if m.shot <= 0.0:
			m["fired"] = true
			d.job = "shoot"
			m.shot = WATCH_GAP
			arena.bay_drone_shoots(s, d.at, f)
		var far := at.distance_to(d.at)
		m["back"] = far < TOO_NEAR or m.get("back", false) and far < KEEP
		if m.back:
			# Never in their place: it backs off, round them only when cornered.
			if m.path.is_empty() or m.think <= 0.0 or not m.get("backs", false):
				m.think = 0.15
				# In plain sight as long as there is room: it does not dodge.
				var off := func(p: Vector3, _t: Vector3i) -> bool: return not _taken(s, int(m.get("me", -1)), p) and p.distance_to(at) >= KEEP + 0.2 and p.distance_to(at) < 7.0 and ShipInterior.line_of_sight(s, p, at)
				var w = way(s, d.at, off, at)
				if w != null and w.size() > 14:
					w = null
				if w == null and far < ELBOW:
					w = way(s, d.at, func(p, _t): return not _taken(s, int(m.get("me", -1)), p) and p.distance_to(at) >= ELBOW and p.distance_to(at) < 5.0 and ShipInterior.line_of_sight(s, p, at))
					if w == null:
						w = way(s, d.at, func(p, _t): return not _taken(s, int(m.get("me", -1)), p) and p.distance_to(at) >= ELBOW)
				m.path = w if w != null else []
				m["backs"] = true
			_walk(s, d, m, delta)
			d.yaw = atan2(d.at.x - at.x, d.at.z - at.z)
			return
		m["backs"] = false
		if far <= STOP_AT + 0.4 and not _taken(s, int(m.get("me", -1)), d.at):
			m.path = []
			return
	if m.think <= 0.0:
		m.think = THINK
		var spot := func(p: Vector3, from: float, to: float) -> bool:
			return sees.call(p, to) != 0 and not _taken(s, int(m.get("me", -1)), p) \
				and foes.all(func(q): return not arena.avatar_pos.has(q) or (arena.avatar_pos[q][1] as Vector3).distance_to(p) >= from)
		var them := Vector3.INF   # the nearest: its way never leads through them
		for q in foes:
			if arena.avatar_pos.has(q) and (them == Vector3.INF or (arena.avatar_pos[q][1] as Vector3).distance_to(d.at) < them.distance_to(d.at)):
				them = arena.avatar_pos[q][1]
		var w = way(s, d.at, func(p, _t): return spot.call(p, KEEP, STOP_AT + 0.4), them)
		if w == null and s.door_work.values().any(func(q): return q[1]):
			# They break a door: it waits where it sees that door, else the way there
			# can lead over another deck (Prospector, 29 Dec). Any boarder's door counts,
			# and it keeps off all of them.
			var here := foes.filter(func(q): return arena.avatar_pos.has(q)).map(func(q): return arena.avatar_pos[q][1])
			var at_work: Array = s.door_work.keys().filter(func(k): return s.door_work[k][1] and here.any(func(a): return ShipInterior.door_mid(k).distance_to(a) < 2.5))
			if not at_work.is_empty():
				w = way(s, d.at, func(p, t): return not _taken(s, int(m.get("me", -1)), p) and here.all(func(a): return p.distance_to(a) >= KEEP) \
					and at_work.any(func(k): return t.y == k.y and p.distance_to(ShipInterior.door_mid(k)) <= Defs.PISTOL_RANGE - 1.0 \
						and ShipInterior.door_tiles(k).any(func(q): return ShipInterior.line_of_sight(s, p, ShipInterior.tile_center(q)))), them)
			if w == null:
				w = way(s, d.at, func(p, t): return not _taken(s, int(m.get("me", -1)), p) and p.distance_to(them) >= KEEP and p.distance_to(them) <= 5.0 and t.y == ShipInterior.tile_of(them).y, them)
		elif w == null:   # in a small room: from its doorway
			w = way(s, d.at, func(p, _t): return spot.call(p, ELBOW, STOP_AT + 0.4), them)
			if w == null:
				w = way(s, d.at, func(p, _t): return spot.call(p, ELBOW, STOP_AT + 0.4))
		m.path = w if w != null else []
	_walk(s, d, m, delta)
	if f != 0 and arena.avatar_pos.has(f):   # its body stays turned to them while it walks
		var at2: Vector3 = arena.avatar_pos[f][1]
		d.yaw = atan2(d.at.x - at2.x, d.at.z - at2.z)


## The watch drones that hunt player `me` now, for every peer: from the moment
## one has seen you until it loses you (FORGETS s out of its sight) or one of
## you is down. [] = none.
static func hunts(s: Node, me: int) -> Array:
	return s.house_drones.keys().filter(func(i): return s.house_drones[i].kind == "watch" and int(s.house_drones[i].get("foe", 0)) == me and running(s, i))


## Nobody to hunt: it waits near the bridge, where everybody who comes wants to go.
static func _post(s: Node, d: Dictionary, m: Dictionary) -> void:
	var helm := ShipInterior.seat_tile(s, "helm")
	var c := ShipInterior.tile_center(helm)
	var good := func(p: Vector3, t: Vector3i) -> bool:
		return t != helm and t.y == helm.y and p.distance_to(c) <= POST and not _taken(s, int(m.get("me", -1)), p, true)
	if not good.call(d.at, ShipInterior.tile_of(d.at)):
		var w = way(s, d.at, good)
		m.path = w if w != null else []


## A ship of bots or pirates starts its own when there is a reason.
static func step_bots(arena: Node, s: Node) -> void:
	for i in s.types.size():
		var k := kind(s, i)
		if k == "" or shelved(s.types[i]) or s.house_drones.has(i) or bodies(s, i) <= 0 or not running(s, i):
			continue
		var need: bool = OutDrones.wanted(arena, s) if OutDrones.is_out(k) else arena.boarders_aboard(s) > 0 if k == "watch" \
			else (not s.fires.is_empty() or not s.breaches.is_empty() or range(s.types.size()).any(func(j): return _sore(s, j, 2)))
		var since := "bay_want_%d" % i
		if not need or OutDrones.is_out(k) and OutDrones.way_out(s, i).is_empty():
			s.remove_meta(since)
			continue
		if not s.has_meta(since):
			s.set_meta(since, arena._time)
		if arena._time - float(s.get_meta(since)) < BOT_START:
			continue
		for r in s.types.size():
			if Defs.family(s.types[r]) == "reactor" and Supply.battery_ready(s, r):
				Supply.take_battery(s, r)
				start(arena, s, i)
				return


# --- What you see (every peer with a screen) -----------------------------------------

## How loud player `me` hears a watch drone turn on somebody: in full if it is
## you, lower in its room or close by on its deck, else not at all (vision).
static func turn_db(arena: Node, s: Node, d: Dictionary, me: int) -> float:
	if int(d.get("foe", 0)) == me:
		return 0.0
	var a: Array = arena.avatar_pos.get(me, [])
	if a.is_empty() or a[0] != s.ship_id or ShipInterior.tile_of(a[1]).y != ShipInterior.tile_of(d.at).y:
		return -INF
	var far: float = (a[1] as Vector3).distance_to(d.at)
	return -8.0 if far <= NEAR or far <= Defs.PISTOL_RANGE and ShipInterior.line_of_sight(s, a[1], d.at) else -INF


## Every peer: drone `i` has heard somebody break door `k` and aims at it. It rings at
## the door, in the ship, for anybody there of either side; who breaks it reads it too.
const HEARD := "WATCH DRONE has heard you"
const DOOR_NEAR := 4.0      # m from the door: heard in full

static func hears(arena: Node, s: Node, i: int, k: Vector4i, me: int) -> void:
	var a: Array = arena.avatar_pos.get(me, [])
	var c: Dictionary = arena.crew.get(me, {})
	if a.is_empty() or a[0] != s.ship_id or int(c.get("walk", 0)) != s.ship_id or float(c.get("dead", 0.0)) > 0.0 \
			or ShipInterior.tile_of(a[1]).y != k.y or s.interior == null:
		return
	var at := ShipInterior.door_mid(k)
	var far: float = (a[1] as Vector3).distance_to(at)
	if far > NEAR:
		return
	turn_due(s, i, 0, Defs.game_time())   # it does not ring again as the door gives
	Sfx.drone_turn(s.interior.global_transform * (at + Vector3(0, 1, 0)), 0.0 if far <= DOOR_NEAR else -8.0)
	if c.team != s.team and far < 2.5 and arena.controller != null:
		arena.controller._show_notice(HEARD)


## False while the turn of drone `i` on the same person is still sounding: at a door
## frame it loses them for a blink and aims on. Kept on the ship, a body may be made anew.
static func turn_due(s: Node, i: int, foe: int, now: float) -> bool:
	var told: Dictionary = s.get_meta("drone_turns", {})
	var last: Array = told.get(i, [0, -INF])
	if last[0] in [foe, 0] and now - float(last[1]) < AIM and now >= float(last[1]):
		return false
	told[i] = [foe, now]
	s.set_meta("drone_turns", told)
	return true


## Bodies: WalkerArt. The legs follow the way really made, not a clock.
static func look(s: Node) -> void:
	if s.interior == null:
		return
	var figs: Dictionary = s.interior.get_meta("bay_figs", {})
	for i in figs.keys():
		if not is_instance_valid(figs[i]):
			figs.erase(i)
		elif not s.house_drones.has(i):
			if figs[i].get_meta("home", false) or not s.alive:
				figs[i].queue_free()
			elif figs[i].has_meta("race"):   # a person falls, a machine comes apart
				RoomArt.crew_fall(figs[i], figs[i].position.y - ShipInterior.BODY_Y)
			else:
				WalkerArt.fall_apart(figs[i])
			figs.erase(i)
	var now := Defs.game_time()
	for i: int in s.house_drones:
		var d: Dictionary = s.house_drones[i]
		if OutDrones.is_out(d.kind):
			continue
		var f: Node3D = figs.get(i)
		if f == null:
			if d.kind == "crew":
				f = RoomArt.crew_figure(s.team, "mate")
			else:
				f = WalkerArt.figure(s.team, d.kind)
				f.get_meta("now")["off"] = 1.0       # it unfolds
			f.position = d.at
			f.rotation.y = d.yaw
			s.interior.add_child(f)
			figs[i] = f
			f.set_meta("seen", now)
		var delta := clampf(now - float(f.get_meta("seen")), 0.0, 0.2)
		f.set_meta("seen", now)
		f.set_meta("home", d.get("home", false))
		var was := f.position
		f.position = f.position.lerp(d.at, 1.0 - exp(-14.0 * delta)) if f.position.distance_to(d.at) < 3.0 else d.at
		f.rotation.y = lerp_angle(f.rotation.y, float(d.yaw), 1.0 - exp(-10.0 * delta))
		var made := Vector2(f.position.x - was.x, f.position.z - was.z).length()
		f.set_meta("gone", float(f.get_meta("gone", 0.0)) + made)
		if d.kind == "crew":
			MateSound.step(s, f, d, made)
			_crewmate(f, d, made / delta if delta > 0.0 else 0.0, now)
			continue
		MateSound.rolls(s, f, d, made, delta)
		var going: bool = made > 0.25 * delta and delta > 0.0
		var state: String = d.job if not d.job in ["", "carry"] else ("walk" if going else "stand")
		if d.job == "aim" and f.get_meta("job", "") != "aim":
			var arena: Node = s.interior._arena()
			var db := turn_db(arena, s, d, s.multiplayer.get_unique_id()) if arena != null else -INF
			if db > -INF and turn_due(s, i, int(d.get("foe", 0)), now):
				Sfx.drone_turn(f.global_position, db)   # it has seen somebody: a second to act
		f.set_meta("job", d.job)
		if delta > 0.0:
			WalkerArt.pose(f, state, now, f.get_meta("gone"), delta, going)
	s.interior.set_meta("bay_figs", figs)


## A hired crewmate on foot: walks, stands, and what it carries is in its arms.
static func _crewmate(f: Node3D, d: Dictionary, speed: float, now: float) -> void:
	var spd: float = lerpf(float(f.get_meta("spd", 0.0)), speed, 0.2)
	f.set_meta("spd", spd)
	var has: String = ["", "cell", "shell"][int(d.get("has", 0))]
	if str(f.get_meta("holds", "")) != has:
		f.set_meta("holds", has)
		RoomArt.crew_hold(f, CrewProps.make_stack(has, 1) if has != "" else null, "carry")
	RoomArt.crew_pose(f, "carry" if has != "" else ("walk" if spd > 0.3 else "idle"), spd, now)


## Every peer: a hand shot left `from`; if a watch drone stands there, it was its own.
static func note_shot(s: Node, from: Vector3) -> void:
	var figs: Dictionary = s.interior.get_meta("bay_figs", {})
	for i in figs:
		if is_instance_valid(figs[i]) and s.house_drones.get(i, {}).get("kind", "") == "watch" and (figs[i] as Node3D).position.distance_to(from - Vector3(0, 0.4, 0)) < 0.8:
			WalkerArt.fired(figs[i], Defs.game_time())
			return
