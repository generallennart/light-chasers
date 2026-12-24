class_name BotFix
extends RefCounted
## Bot crew, fire and lost air (vision 23 Dec: both hurt everybody alike, seated
## or standing, so bots must know what to do). A bot whose room burns gets up
## and puts it out. One whose room loses its air leaves the station, walks to
## the hole, seals it and goes back. Where there is nothing to seal it
## goes to a room with air and comes back when its own has some. Out of a fight
## it also seals a hole near by that costs little air, and a hurt one goes to the
## medbay, one after the other. The station stands empty meanwhile. The host thinks; every peer has ship.bot_out
## {seat: {at, yaw, job}} of those who are up ("" walks, "seal" or "fire" works).

const GET_UP := 50.0      # % of air at the station: it does not wait for the danger line
const FLEE := 25.0        # nothing to seal: it stays this long
const BACK := 45.0        # ... and comes back at this
const HURT := 0.9         # share of its health below which it goes to the medbay
const PACE := 4.0         # m/s
const RETHINK := 0.5


static func step(arena: Node, s: Node, delta: float) -> void:
	if s.has_meta("bots_sit"):
		return   # a lesson about drones: its bot leaves the fire to them
	if CrewDrones.on(s) and not s.has_meta("dev_people"):
		return   # a crewmate never mends (CrewDrones); --duel-sim: bots play the people
	var seats: Array = []
	var raid: bool = s.has_meta("boarded_at") and arena.boarders_aboard(s) > 0
	if not raid and s.has_meta("boarded_at"):
		s.remove_meta("boarded_at")
	if not raid and s.bot_out.is_empty() and s.oxygen >= 99.9 and s.fires.is_empty() and s.breaches.is_empty():
		# Nothing wrong with the ship: now and then a look at the hurt.
		var look: float = s.get_meta("bot_look", 1.0) - delta
		s.set_meta("bot_look", look if look > 0.0 else 1.0)
		if look > 0.0 or not Array(s.types).any(func(t): return Defs.family(t) == "medbay"):
			return
		seats = arena.drone_seats(s)
		if not seats.any(func(q): return arena.drone_health(s, q) < Defs.DRONE_HP * HURT):
			return
	seats = arena.drone_seats(s)
	var calm: bool = not ShipSystems.in_fight(s, arena) and not s.cruise
	var out: Dictionary = s.bot_out.duplicate(true)
	var minds: Dictionary = s.get_meta("bot_fix", {})
	s.set_meta("bot_fix", minds)
	for seat in out.keys():
		if not seat in seats:   # dead, or a person took the station
			out.erase(seat)
			minds.erase(seat)
	var guard := _guard(s, seats, out, minds) if raid else ""
	for seat: String in seats:
		var home := ShipInterior.seat_tile(s, seat)
		var there := ShipInterior.tile_of(out[seat].at) if out.has(seat) else home
		var hurt: float = Hazards.crew_damage(s, ShipInterior.tile_center(there), out.get(seat, {}).get("job", "") == "fire")
		if hurt > 0.0:
			arena.hurt_drone(s, seat, hurt * Defs.DRONE_HP / Defs.CREW_HP * delta)   # the same share of its health as of yours
			if seat in s.drones_down:
				out.erase(seat)
				minds.erase(seat)
				continue
		var m: Dictionary = minds.get_or_add(seat, {"path": [], "think": 0.0, "wait": 0.0, "goal": ""})
		m.think -= delta
		m.wait -= delta
		if seat == guard:
			m.goal = "guard"
			m["to"] = s.get_meta("boarded_at")
			m.path = []
			m.think = GUARD_WAKE
			out[seat] = {"at": spot(s, seat), "yaw": 0.0, "job": ""}
		if not out.has(seat):
			if m.think <= 0.0 and (s.fires.has(home) or float(s.air.get(home, 100.0)) < GET_UP):
				m.think = RETHINK
				var d := {"at": ShipInterior.tile_center(home), "yaw": 0.0, "job": ""}
				if s.fires.has(home):
					m.goal = "work"
					m.hole = home
					out[seat] = d
				elif Hazards.breath(s, home).why != "" and _aim(s, seat, home, d.at, m, minds):
					out[seat] = d
			elif calm and m.think <= 0.0:
				m.think = RETHINK
				var d := {"at": ShipInterior.tile_center(home), "yaw": 0.0, "job": ""}
				if _to_hole(s, seat, d.at, m, minds, CALM_WAY) or arena.drone_health(s, seat) < Defs.DRONE_HP * HURT and _to_bed(s, d.at, m, minds):
					out[seat] = d
			continue
		var d: Dictionary = out[seat]
		d["pace"] = PACE
		d.job = ""
		if m.goal == "guard" and _defend(arena, s, d, m, delta, raid):
			continue
		if BayDrones._walk(s, d, m, delta):
			continue
		if m.goal == "board":
			if BotBoard.board(arena, s, seat, m):
				out.erase(seat)
				minds.erase(seat)
			continue
		var burns: bool = not s.fires.is_empty()
		if m.goal == "work" and Hazards.work(s, d.at, delta):
			d.job = "fire" if burns else "seal"
			continue
		if m.goal == "bed" and calm and arena.drone_health(s, seat) < Defs.DRONE_HP:
			var beds: float = arena._medbay_heal_at(s, d.at)
			if beds > 0.0:
				arena.heal_drone(s, seat, beds * Defs.DRONE_HP / Defs.CREW_HP * delta)
				d.job = "heal"
				continue
		if m.goal == "home" and there == home:
			out.erase(seat)
			minds.erase(seat)
			continue
		if m.think <= 0.0:
			m.think = RETHINK
			_aim(s, seat, home, d.at, m, minds)
	if out != s.bot_out:
		s.bot_out = out


const GUARD_WAKE := 1.5   # s before it is on its feet


## Boarders aboard: the gun bot nearest to the room the ALARM names goes there
## (vision 24 Dec), one at a time. "" = somebody goes already, or nobody can.
static func _guard(s: Node, seats: Array, out: Dictionary, minds: Dictionary) -> String:
	if minds.values().any(func(o): return o.goal == "guard"):
		return ""
	var to: Vector3i = s.get_meta("boarded_at")
	var best := ""
	var least := 99999
	for seat: String in seats:
		if not seat.begins_with("gun") or out.has(seat) and minds.get(seat, {}).get("goal", "") != "home":
			continue
		var way = BayDrones.way(s, spot(s, seat), func(_p, t): return t == to)
		if way != null and way.size() < least:
			least = way.size()
			best = seat
	return best


## It walks to the room of the ALARM, then to the cockpit, and stands where it
## sees one of them; the shots are the arena's (_step_drones). False = over.
static func _defend(arena: Node, s: Node, d: Dictionary, m: Dictionary, delta: float, raid: bool) -> bool:
	if not raid:
		m.goal = "home"
		m.path = []
		m.think = 0.0
		return false
	for p in arena.crew:
		var c: Dictionary = arena.crew[p]
		if c.team == s.team or int(c.get("walk", 0)) != s.ship_id or float(c.get("dead", 0.0)) > 0.0 or not arena.avatar_pos.has(p):
			continue
		var at: Vector3 = arena.avatar_pos[p][1]
		if ShipInterior.tile_of(at).y == ShipInterior.tile_of(d.at).y and at.distance_to(d.at) <= Defs.PISTOL_RANGE and ShipInterior.line_of_sight(s, d.at, at):
			d.yaw = atan2(d.at.x - at.x, d.at.z - at.z)
			d.job = "guard"
			m.path = []
			return true
	if m.path.is_empty() and m.think <= 0.0:
		m.think = RETHINK
		if ShipInterior.tile_of(d.at) == m.to:
			m.to = ShipInterior.seat_tile(s, "helm")
		var to: Vector3i = m.to
		var way = BayDrones.way(s, d.at, func(_p, t): return t == to)
		m.path = way if way != null else []
	BayDrones._walk(s, d, m, delta)
	return true


## Holes nobody walks to yet, and the way to the nearest. False = none.
static func _to_hole(s: Node, seat: String, from: Vector3, m: Dictionary, minds: Dictionary, far := 9999) -> bool:
	var claimed := _claimed(seat, minds)
	var holes: Array = s.breaches.keys().filter(func(t): return float(s.breaches[t]) < 1.0 and not t in claimed)
	if holes.is_empty():
		return false
	var way = BayDrones.way(s, from, func(p, t): return holes.any(func(h): return _at_hole(s, p, t, h)))
	if way == null or way.size() > far:
		return false
	var end: Vector3 = from if way.is_empty() else BayDrones._pos(way[-1])
	var on := ShipInterior.tile_of(end)
	# The path's end can round into the tile next door: then the nearest hole.
	var near := holes.filter(func(h): return _at_hole(s, end, on, h))
	if near.is_empty():
		near = holes.duplicate()
		near.sort_custom(func(a, b): return Vector3(a - on).length() < Vector3(b - on).length())
	m.hole = near[0]
	m.goal = "work"
	m.path = way
	return true


static func _claimed(seat: String, minds: Dictionary) -> Array:
	return minds.keys().filter(func(o): return o != seat and minds[o].goal == "work").map(func(o): return minds[o].hole)


## Out of a fight a hole this near is sealed however little air it costs (QA 23
## Dec: one in a gun room stayed open for good).
const CALM_WAY := 30   # spots of 0.67 m


## One at a time, so the ship keeps its hands.
static func _to_bed(s: Node, from: Vector3, m: Dictionary, minds: Dictionary) -> bool:
	if minds.values().any(func(o): return not is_same(o, m) and o.goal == "bed"):
		return false
	var beds := {}
	for i in s.types.size():
		if Defs.family(s.types[i]) == "medbay" and s.hp[i] > 0.0:
			for t in ShipInterior.tiles(s):
				if i in ShipInterior.tiles(s)[t]:
					beds[t] = true
	if beds.is_empty():
		return false
	var way = BayDrones.way(s, from, func(_p, t): return beds.has(t))
	if way == null:
		return false
	m.goal = "bed"
	m.path = way
	return true


## What to do next, and the way there. False = stay as you are.
static func _aim(s: Node, seat: String, home: Vector3i, from: Vector3, m: Dictionary, minds: Dictionary) -> bool:
	# One at a hole: the others keep their stations.
	var claimed := _claimed(seat, minds)
	var way = null
	var air: float = s.air.get(home, 100.0)
	var thin: bool = air < GET_UP and Hazards.breath(s, home).why != ""
	if thin and _to_hole(s, seat, from, m, minds, 9999):
		return true
	var up: bool = m.goal != ""
	if not thin or air >= BACK or not claimed.is_empty() and air >= Hazards.O2_DANGER:
		if not up:
			return false
		way = BayDrones.way(s, from, func(_p, t): return t == home)
		if way == null:
			return false
		m.goal = "home"
		m.path = way
		return true
	if air >= FLEE or not claimed.is_empty() and not up:
		return false   # somebody is at the hole already, or it is not that bad yet
	if float(s.air.get(ShipInterior.tile_of(from), 100.0)) >= BACK:
		m.goal = "air"
		return up   # wait here
	way = BayDrones.way(s, from, func(_p, t): return float(s.air.get(t, 100.0)) >= BACK + 15.0)
	if way == null:
		return false
	m.goal = "air"
	m.path = way
	return true


static func _at_hole(s: Node, p: Vector3, t: Vector3i, hole: Vector3i) -> bool:
	return BayDrones._near(p, t, hole) and (hole == t or ShipInterior.connected(s, t, hole))


## Where the bot of this station is: at it, or on its feet.
static func spot(s: Node, seat: String) -> Vector3:
	return s.bot_out[seat].at if s.bot_out.has(seat) else ShipInterior.tile_center(ShipInterior.seat_tile(s, seat))
