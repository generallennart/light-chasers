class_name ReadyLoads
extends RefCounted
## A load set ready beside a gun by hand (vision's yes as a trial, 29 Dec 2026,
## specs/ready-loads-plan.md). On the way to a fight a person sets one whole load
## down beside a full gun, on foot; when that gun is empty, whoever sits at it
## puts it in with one key. Nobody else does either: no dock, no reactor, no hired
## crewmate, no bot. It is a thing in the room: it goes with the gun, and a
## boarder can throw it out. Off unless the host starts with --ready-loads.

static var time := 4.0  # s from the key to the load being in: the knob (--vault-ready=S tries another; at 1.5 three people had the vault a sixth sooner)
const SPOIL := 1.0      # s a boarder needs to throw it out
const KEY := KEY_R      # at a gun seat


static func on() -> bool:
	return bool(Net.settings.get("ready_loads", false))   # the host's word, for everybody


## How much more of its ammunition can be set down beside gun i, 0 = none: a gun
## with a seat, whole, full, and never more than one load. For every peer.
static func room(s: Node, i: int) -> int:
	if not on() or s.hp[i] <= 0.0 or s.ghost[i] or s.seat_of[i] in ["", "helm"] or not Defs.MODULES[s.types[i]].has("weapon") \
			or Defs.family(s.types[i]) == "pd" or Supply.is_warhead(s.types[i]) or loading(s, i):
		return 0
	match Supply.kind(s.types[i]):
		"energy":
			return 0 if s.store_max[i] <= 0.0 or Supply.wants_battery(s, i) else 1 - held(s, i)
		"ammo":
			return 0 if Supply.ammo_room(s, i) > 0 else maxi(0, int(Supply.capacity(s.types[i])) - held(s, i))
	return 0


## What stands ready beside gun i: 1 battery, or so many rounds.
static func held(s: Node, i: int) -> int:
	return int(s.ready_loads.get(i, [0, false])[0])


static func loading(s: Node, i: int) -> bool:
	return bool(s.ready_loads.get(i, [0, false])[1])


## The guns whose hands at `seat` can put a load in now: empty, one beside them.
static func waiting(s: Node, seat: String) -> Array:
	return s.ready_loads.keys().filter(func(i: int) -> bool: return not loading(s, i) and s.hp[i] > 0.0 and not Supply.can_fire(s, i) \
			and ControlLinks.gun_seat(s, i, s.control_guns) == seat)


## Host: one battery, or up to n rounds, are set down beside gun i. How many it took.
static func put(s: Node, i: int, n: int) -> int:
	var got := mini(n, room(s, i))
	if got > 0:
		_now(s, i, [held(s, i) + got, false])
	return got


## Host: somebody at `seat` puts the loads in. False = none stands there.
static func load_in(s: Node, seat: String) -> bool:
	var now := waiting(s, seat)
	for i: int in now:
		_now(s, i, [held(s, i), true])
		s.ready_t[i] = 0.0
	return not now.is_empty()


## Host, each tick of a ship that has any.
static func step(s: Node, delta: float) -> void:
	for i: int in s.ready_loads.keys():
		if s.hp[i] <= 0.0:
			_now(s, i, [])   # it goes with its gun
		elif loading(s, i):
			var seat: String = ControlLinks.gun_seat(s, i, s.control_guns)
			if not seat in s.manned_seats and not seat in s.get_meta("dev_people", []):
				_now(s, i, [held(s, i), false])   # who stands up leaves it standing there
				continue
			s.ready_t[i] = float(s.ready_t.get(i, 0.0)) + delta
			if s.ready_t[i] >= time:
				if Supply.kind(s.types[i]) == "energy":
					s.store[i] = s.store_max[i]
				else:
					Supply.load_ammo(s, i, held(s, i))
				_now(s, i, [])


static func _now(s: Node, i: int, v: Array) -> void:
	var all: Dictionary = s.ready_loads.duplicate()   # a new one: only a change is sent
	if v.is_empty():
		all.erase(i)
	else:
		all[i] = v
	s.ready_loads = all


## A boarder beside a gun with a load: what USE does there, {} = nothing.
static func spoil(s: Node, local: Vector3) -> Dictionary:
	for i: int in s.ready_loads:
		if ShipInterior.in_reach(s, local, i):
			return {"do": "spoil_ready", "module": i, "hold": true, "time": SPOIL, "text": "Hold {use}: throw out the load beside this gun"}
	return {}


static func throw_out(s: Node, i: int) -> void:
	_now(s, i, [])


## What it is, in the words of the thing carried.
static func word(s: Node, i: int) -> String:
	return "battery" if Supply.kind(s.types[i]) == "energy" else {"shell": "shells", "rocket": "missiles"}.get(Supply.ammo_kind(s.types[i]), "load")


## Every peer: the things themselves, on the floor beside their guns.
static func draw(inside: Node3D, s: Node, props: Dictionary) -> void:
	for i: int in props.keys():
		if not s.ready_loads.has(i):
			props[i].queue_free()
			props.erase(i)
	for i: int in s.ready_loads:
		if props.has(i):
			continue
		var p := CrewProps.make("cell" if Supply.kind(s.types[i]) == "energy" else Supply.ammo_kind(s.types[i]))
		p.name = "ReadyLoad%d" % i
		var t: Vector3i = ShipInterior.nearest_walkable(s, s.cells[i])
		inside._deck(t.y).add_child(p)
		p.position = _spot(inside, s, i, t) + Vector3.UP * (0.4 - ShipInterior.BODY_Y)
		p.scale *= 1.6   # to be seen from above
		props[i] = p


## Free floor at the gun's foot, clear of the ladders, on the side the camera sees.
static func _spot(inside: Node3D, s: Node, i: int, t: Vector3i) -> Vector3:
	var mid := ShipInterior.tile_center(t)
	var gun = inside._machines[i] if i < inside._machines.size() else null
	if gun == null:
		return mid
	var at: Vector3 = gun.node.position   # the machine itself, not its room's middle
	if (gun.machine as Dictionary).has("hero_pos"):
		at = gun.node.transform * (gun.machine.hero_pos as Vector3)
	elif gun.icon.has("mark2") and is_instance_valid(gun.icon.mark2):
		at = gun.icon.mark2.position
	var best := mid
	var most := -INF
	for far: float in [1.2, 1.5, 1.8]:
		for k in 16:
			var p := Vector3(at.x, mid.y, at.z) + Vector3(far, 0, 0).rotated(Vector3.UP, TAU * k / 16.0)
			var c := ShipInterior.tile_of(p)
			if not ShipInterior.can_stand(s, p) or not ShipInterior.in_reach(s, p, i):
				continue
			var good := -absf(p.z - at.z - 0.4) - far * 0.5   # beside it: lower down stand the key rows
			for lower: Vector3i in [c, c + Vector3i(0, -1, 0)]:
				if ShipInterior.has_ladder(s, lower, 1):
					var l: Vector3 = ShipInterior.tile_center(lower) + ShipInterior.ladder_spot_of(s, lower)[0]
					if Vector2(l.x - p.x, l.z - p.z).length() < 1.1:
						good -= 10.0
			if good > most:
				most = good
				best = p
	return best
