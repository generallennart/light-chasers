class_name BotFix
extends RefCounted
## Bot crew, fire and lost air (vision 23 Dec: both hurt everybody alike, seated
## or standing, so bots must know what to do). A bot whose room burns gets up
## and puts it out. One whose room loses its air leaves the station, walks to
## the hole, seals it and goes back. Where there is nothing to seal it
## goes to a room with air and comes back when its own has some. The station
## stands empty meanwhile. The host thinks; every peer has ship.bot_out
## {seat: {at, yaw, job}} of those who are up ("" walks, "seal" or "fire" works).

const GET_UP := 50.0      # % of air at the station: it does not wait for the danger line
const FLEE := 25.0        # nothing to seal: it stays this long
const BACK := 45.0        # ... and comes back at this
const PACE := 4.0         # m/s
const RETHINK := 0.5


static func step(arena: Node, s: Node, delta: float) -> void:
	if s.bot_out.is_empty() and s.oxygen >= 99.9 and s.fires.is_empty():
		return
	var seats: Array = arena.drone_seats(s)
	var out: Dictionary = s.bot_out.duplicate(true)
	var minds: Dictionary = s.get_meta("bot_fix", {})
	s.set_meta("bot_fix", minds)
	for seat in out.keys():
		if not seat in seats:   # dead, or a person took the station
			out.erase(seat)
			minds.erase(seat)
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
			continue
		var d: Dictionary = out[seat]
		d["pace"] = PACE
		d.job = ""
		if BayDrones._walk(s, d, m, delta):
			continue
		var burns: bool = not s.fires.is_empty()
		if m.goal == "work" and Hazards.work(s, d.at, delta):
			d.job = "fire" if burns else "seal"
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


## What to do next, and the way there. False = stay as you are.
static func _aim(s: Node, seat: String, home: Vector3i, from: Vector3, m: Dictionary, minds: Dictionary) -> bool:
	# One at a hole: the others keep their stations.
	var claimed: Array = minds.keys().filter(func(o): return o != seat and minds[o].goal == "work").map(func(o): return minds[o].hole)
	var holes: Array = s.breaches.keys().filter(func(t): return float(s.breaches[t]) < 1.0 and not t in claimed)
	var way = null
	var air: float = s.air.get(home, 100.0)
	var thin: bool = air < GET_UP and Hazards.breath(s, home).why != ""
	if thin and not holes.is_empty():
		way = BayDrones.way(s, from, func(p, t): return holes.any(func(h): return _at_hole(s, p, t, h)))
	if way != null:
		var end: Vector3 = from if way.is_empty() else BayDrones._pos(way[-1])
		var on := ShipInterior.tile_of(end)
		m.hole = holes.filter(func(h): return _at_hole(s, end, on, h))[0]
		m.goal = "work"
		m.path = way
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
