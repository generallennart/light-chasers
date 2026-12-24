class_name Haulers
extends RefCounted
## NPC haulers (G 2026-12-09, Q33: merchant stations "send many many NPCs out
## to take and bring the resources"; Q38: a dynamic world where NPCs do
## things). Each Exchange keeps a few unarmed haulers on the move: to another
## Exchange through the jump lanes, or out to a rock field and back. A hauler
## that arrives makes the goods it carries a little cheaper where it lands
## (and the station it left a little dearer), so the market drifts on its own.
##
## Haulers are team TRADER_TEAM. Pirates chase them like anyone else; team
## bots leave them alone; players may attack them (a wreck with cargo to
## salvage). Host only. Knob: lobby "haulers" (0 off, default 1 normal).

const TRADER_TEAM := 9
const DESIGN := "Gleaner"            # unarmed cargo hull (stand-in until art/builder make a freighter)
const PER_STATION := 2               # haulers alive per Exchange
const SPAWN_GAP := 90.0              # seconds between launches at one station
const ARRIVE := 260.0                # metres: docked at the destination
const JUMP_REACH := 150.0            # metres from a jump point to hop
const FIELD_WAIT := 40.0             # seconds "loading" at a rock field
const MARKET_SHIFT := 0.06           # demand moved per delivery

var econ: Node
var merchants: Merchants
## ship_id -> {"from": station, "to": station or -1, "sys": target system,
##             "dest": Vector3, "kind": material carried, "wait": t, "back": bool}
var trips: Dictionary = {}
var _next_launch: Dictionary = {}    # station index -> time


func _init(the_econ: Node, the_merchants: Merchants) -> void:
	econ = the_econ
	merchants = the_merchants


func on() -> bool:
	return int(Net.settings.get("haulers", 1)) > 0 and not merchants.stations.is_empty()


func step(_delta: float, now: float) -> void:
	if not on():
		return
	var arena: Node = econ.arena
	# None while a lesson runs: one cruised into a learner at 250 m/s and broke
	# its saw. They start once you fly free.
	if arena.tutorial and not arena.tutorial.free_play:
		return
	for id in trips.keys():
		var s = arena.ships.get(id)
		# Shot down (or already removed): its station launches a new one
		# later. A ship that is still spawning gets a few seconds' grace.
		if (s != null and not s.alive) or (s == null and now - float(trips[id].get("born", now)) > 5.0):
			trips.erase(id)
	for k in merchants.stations.size():
		var alive := 0
		for id in trips:
			if trips[id].from == k:
				alive += 1
		if alive >= PER_STATION or now < float(_next_launch.get(k, 0.0)):
			continue
		_next_launch[k] = now + SPAWN_GAP * randf_range(0.7, 1.4)
		_launch(k)


func _launch(k: int) -> void:
	var st: Dictionary = merchants.stations[k]
	var pos: Vector3 = st.pos + Vector3(randf_range(-1, 1), 0.0, randf_range(-1, 1)).normalized() * 140.0
	var id: int = econ.arena.spawn_ship_at(TRADER_TEAM, DESIGN, {}, pos, randf() * TAU, int(st.sys))
	trips[id] = _plan(k)
	trips[id]["born"] = econ.time


## A new trip from station k: to another Exchange (carrying k's cheap
## material), or out to a rock field and back.
func _plan(k: int) -> Dictionary:
	var g = econ.arena.galaxy
	var st: Dictionary = merchants.stations[k]
	var trip := {"from": k, "to": -1, "back": false, "wait": 0.0, "kind": str(st.cheap)}
	var others := []
	for j in merchants.stations.size():
		if j != k:
			others.append(j)
	if not others.is_empty() and randf() < 0.6:
		var j: int = others[randi() % others.size()]
		trip.to = j
		trip.sys = int(merchants.stations[j].sys)
		trip.dest = merchants.stations[j].pos
	else:
		var sys: int = int(st.sys)
		var links: Array = g.system(sys).links
		if not links.is_empty() and randf() < 0.5:
			sys = links[randi() % links.size()]
		trip.sys = sys
		# Open space between the star's orbit and the system's edge (big systems).
		var sy: Dictionary = g.system(sys)
		var r0: float = maxf(1200.0, GalaxyGen.inner_orbit(sy) * 1.1)
		trip.dest = g.inside(sys, g.to_world(sys, GalaxyGen._disc_point(_rng(), r0, maxf(r0 + 1000.0, minf(r0 + 3300.0, GalaxyGen.radius_of(sy) * 0.9)))))
	return trip


func _rng() -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.randomize()
	return r


## Called for hauler ships before flight (instead of the fighting bot).
func navigate(s: Node) -> void:
	var t: Dictionary = trips.get(s.ship_id, {})
	for seat in s.seats():
		s.inputs[seat] = {}
	if t.is_empty():
		return
	var arena: Node = econ.arena
	var g = arena.galaxy
	var here: int = g.ship_system(s)
	var dest: Vector3 = t.dest
	var there: int = int(t.get("sys", -1))
	if there < 0:
		there = g.system_of(dest)   # stage-A fallback for trips without sys
	if here != there:
		var path: Array = g.route(here, there, s)
		if path.is_empty():
			return
		var jp: Vector3 = g.jump_point(here, path[0])
		if s.global_position.distance_to(jp) < JUMP_REACH:
			# Slow, line up out through the lane, then hop (G: no odd turns).
			var dep: Array = g.depart_helm(s, path[0])
			if dep[1]:
				g.on_jump(s, path[0])
			else:
				s.inputs["helm"] = dep[0]
			return
		dest = jp
	elif s.global_position.distance_to(dest) < ARRIVE:
		_arrive(s, t)
		return
	s.inputs["helm"] = FarmBot.steer(s, arena, dest, 20.0)


func _arrive(s: Node, t: Dictionary) -> void:
	if t.to >= 0 or t.back:
		# Delivered: the goods get cheaper here, dearer where they came from.
		var at: int = t.to if t.to >= 0 else t.from
		var kind: String = t.kind
		if kind != "" and at != t.from:
			_shift(at, kind, +MARKET_SHIFT)
			_shift(t.from, kind, -MARKET_SHIFT * 0.5)
		econ.arena.log_event("hauler_arrived", {"station": merchants.stations[at].name, "kind": kind})
		# Unload and set out again from here (haulers never vanish; they
		# keep the lanes busy until someone shoots them).
		trips[s.ship_id] = _plan(at)
		trips[s.ship_id]["born"] = econ.time
		return
	# At a rock field: load for a while, then head home.
	t.wait += 1.0 / float(Engine.physics_ticks_per_second)
	if t.wait >= FIELD_WAIT:
		t.back = true
		var home: Dictionary = merchants.stations[t.from]
		t.sys = int(home.sys)
		t.dest = home.pos


## demand > 1 makes a station pay more and charge less for a kind; a delivery
## of plenty lowers what it pays (more supply), so shift demand down.
func _shift(k: int, kind: String, amount: float) -> void:
	var d: Dictionary = merchants.stations[k].demand
	d[kind] = clampf(float(d.get(kind, 1.0)) - amount, 0.4, 1.6)


func snapshot() -> Array:
	return trips.keys()
