class_name WarheadWarn
## The antimatter warhead that is meant for your ship: where it is and how long it
## still needs (vision 24 Dec, specs/warhead-arrow-plan.md). One source for the
## plate at NOW, the ring on it and the edge arrow. While the launcher's doors stand
## open the arrow points at the launcher, since the shield must face there; from the
## launch on only at the warhead itself. Nothing says that one was stopped.
## Its way, doors and blast are drawn by WarheadArt.

const EVERY := 0.1    # s between two looks at its way (it bows and is worked out ahead)
const COL := Color(1.0, 0.36, 0.25)   # an enemy's shot, as INCOMING

static var active := false
static var doors := false             # not away yet: point = the launcher
static var secs := INF               # s until it reaches your ship
static var point := Vector3.ZERO     # world
## Judged where it strikes, not where it is (QA, 24 Dec: it comes in a bow from above,
## past a shield that faced it all the way): does a raised shield stand there, and
## from where it comes in.
static var covered := false
static var comes := Vector3(0, 0, -100)   # world, from the ship: a place on its last way in
static var _module := -1                  # the part it flies at
static var left := INF                    # s until it strikes, the doors' time counted in
static var _said := ""               # the order on the plate; a new one must hold HOLD s
static var _new := ""
static var _new_at := 0.0
const HOLD := 0.3
## How to turn: {} = no way in time, {"key": action} = held until the shield stands
## there, {"nose": world direction} = where the nose must point.
static var plan := {}
static var _plan_at := 0.0
const PLAN_EVERY := 0.2
const SAFE := deg_to_rad(12.0)       # a shield is turned this far past its edge ...
const EDGE := deg_to_rad(4.0)        # ... and with less than this it is no promise
const REACTS := 1.0                  # s a pilot takes to begin
static var _next := 0.0
static var _gun_until := -INF        # s: a gun that waits for its battery is still a gun
static var _frame := -1
static var _found: Array = []        # [node, s left when looked, clock then]


static func clear() -> void:
	active = false
	doors = false
	secs = INF
	_found = []
	_said = ""
	plan = {}


## Once a frame, for the ship you are on: who asks first (plate or arrow) looks, so
## both say the same second.
static func update(arena: Node, ship: Node) -> void:
	if _frame == Engine.get_process_frames():
		return
	_frame = Engine.get_process_frames()
	if ship == null or not ship.alive or arena == null:
		clear()
		return
	var now := Time.get_ticks_msec() / 1000.0
	if now >= _next or not _flies(_found):
		_next = now + EVERY
		_found = _nearest(arena, ship, now)
		if not _found.is_empty():
			comes = _found[4]
			_module = int(_found[0].get_meta("module", -1))
			covered = _found[3] and _covers(ship, ship.global_basis, EDGE)
	if not _found.is_empty():
		active = true
		doors = false
		point = (_found[0] as Node3D).global_position
		secs = maxf(0.0, float(_found[1]) - (now - float(_found[2])))
		left = secs
		return
	if now < _next and doors:
		return
	_next = now + EVERY
	active = false
	secs = INF
	left = INF
	var best := INF
	var from: Node = null
	for id in arena.ships:
		var o = arena.ships[id]
		if not is_instance_valid(o) or not o.alive or o.doors_part < 0 or o.team == ship.team or o.target_id != ship.ship_id or not Clarity.in_sight(ship, o):
			continue
		var at: Vector3 = o.global_transform * o.cell_pos(o.doors_part)
		var d := at.distance_to(ship.global_position)
		if d < best:
			best = d
			active = true
			point = at
			from = o
	doors = active
	if not active:
		_said = ""
		plan = {}
		return
	_module = from.target_module
	var end := {}
	if not Warhead.held(from):
		var w: Dictionary = Defs.WEAPONS[Warhead.WEAPON]
		end = foresee(arena, ship, point, Warhead.up_of(from) * Clarity.speed(w) * float(w.launch), 0.0, from.target_module, from.doors_bow)
	comes = end.get("comes", point - ship.global_position)
	covered = end.get("covered", ship.shield_arc_for(point) >= 0) and _covers(ship, ship.global_basis, EDGE)
	left = end.get("secs", INF) + from.doors_t


## Its way to this ship, worked out as the ship sees it: the ship flies on as it does
## now, and the way ends at the first raised shield or hull it meets.
## {secs, covered, comes}
static func foresee(arena: Node, ship: Node, pos: Vector3, vel: Vector3, age: float, module: int, bow: Vector3) -> Dictionary:
	var w: Dictionary = Defs.WEAPONS[Warhead.WEAPON]
	var reach: float = ship.shield_radius() + 12.0
	var t := 0.0
	var last: Vector3 = pos - ship.global_position   # as it came near
	for k in 200:
		vel = arena.missile_step(ship, module, pos, vel, w, Warhead.STEP, age, bow)
		age += Warhead.STEP
		var to: Vector3 = pos + (vel - ship.velocity) * Warhead.STEP
		var gap := pos.distance_to(ship.global_position)
		if gap > reach + 20.0:
			last = pos - ship.global_position
		if gap < reach + 10.0:
			var hit = null
			var sb: Array = ship.shield_blocks(pos, to)
			if not sb.is_empty():
				hit = sb[0].point
			else:
				hit = ship.hull_entry(pos, to)
			if hit != null:
				return {"secs": t + Warhead.STEP * clampf(pos.distance_to(hit) / maxf(0.1, pos.distance_to(to)), 0.0, 1.0), "covered": not sb.is_empty(), "comes": last}
			if to.distance_to(ship.global_position) > gap and gap < ship.radius:
				break   # past it
		pos = to
		t += Warhead.STEP
	return {"secs": t, "covered": false, "comes": last}


static func _flies(f: Array) -> bool:
	return not f.is_empty() and is_instance_valid(f[0]) and not (f[0] as Node3D).is_queued_for_deletion() \
		and not f[0].get_meta("ended", false) and not f[0].get_meta("stopped", false)


## Of two the one that is here first.
static func _nearest(arena: Node, ship: Node, now: float) -> Array:
	var best := []
	for m: Node3D in arena._proj_nodes.values():
		if m.get_meta("weapon", "") != Warhead.WEAPON or int(m.get_meta("target", 0)) != ship.ship_id or not m.visible or not _flies([m]):
			continue
		var end := foresee(arena, ship, m.position, m.get_meta("vel"), float(m.get_meta("age", 0.0)), int(m.get_meta("module", -1)), m.get_meta("bow", Vector3.UP))
		if best.is_empty() or end.secs < best[1]:
			best = [m, end.secs, now, end.covered, end.comes]
	return best


## What this ship has against one in flight, its shield aside: "gun" = a gun that works
## and whose shots meet it (bullets and laser bolts do, missiles and beams do not),
## "pd" = only point defence, which fires by itself, "" = nothing.
static func stopper(s: Node) -> String:
	var now := Time.get_ticks_msec() / 1000.0
	var pd := false
	for i in s.types.size():
		if s.hp[i] <= 0.0 or not s.is_online(i) or not Supply.can_fire(s, i):
			continue
		if Defs.family(s.types[i]) == "pd":
			pd = true
			continue
		if _meets(s, i):
			_gun_until = now + 2.0
	if now < _gun_until:
		return "gun"
	return "pd" if pd else ""


## The one order. `pilot`: the reader flies the ship and can follow it. `mode`: "free"
## (keys and mouse turn it), "lock" (only the mouse does) or "acro".
static func order(ship: Node, pilot: bool, mode := "free") -> String:
	var now := Time.get_ticks_msec() / 1000.0
	var o := _order(ship, pilot, mode)
	if o != _new:
		_new = o
		_new_at = now
	# KEEP is a promise (vision, 24 Dec): it goes the moment it is not true.
	if _said == "" or now - _new_at >= HOLD or _said.contains("keep your"):
		_said = _new
	return _said


static func _order(ship: Node, pilot: bool, mode: String) -> String:
	var who := "" if pilot else "pilot: "
	if covered:
		plan = {}
		var bends: bool = (point - ship.global_position).angle_to(comes) > 0.6   # now it is elsewhere than where it will come in
		return who + ("keep your heading, your shield takes it" if bends else "keep your shield to it")
	_find_plan(ship, mode)
	if plan.has("key") and pilot:
		return "[HOLD %s]  turn your shield to it" % Keybinds.key_name(KEY_A if plan.key == "move_left" else KEY_D)
	if not plan.is_empty():
		return "turn your nose to the mark" if pilot else "pilot: turn a shield to it"
	var can := stopper(ship)
	if can == "gun":
		return "shoot it down once it flies" if doors else "shoot it down"
	if can == "pd":
		return "your point defence must stop it"
	var p := switch_on(ship)
	if not p.is_empty():
		if not pilot:
			return "pilot: switch the %s on" % p[0]
		return "[P]  switch your %s on" % p[0] if p[1] == 1 else "[P]  %d times: %s on" % [p[1], p[0]]
	return "brace: no shield, no gun to stop it" if _best_arc(ship) < 0 else "brace: no time to turn a shield"


## How the ship would stand with its nose there.
static func _stand(ship: Node, nose: Vector3, mode: String) -> Basis:
	if mode == "acro":
		var f: Vector3 = -ship.global_basis.z
		var axis := f.cross(nose)
		return ship.global_basis if axis.length() < 0.001 else Basis(axis.normalized(), f.angle_to(nose)) * ship.global_basis
	return ship.los_basis(Vector3.ZERO, nose, ship.global_basis.y)


## Would a raised shield take it if the ship stood like that? `spare`: how far inside
## the shield's edge.
static func _covers(ship: Node, stand: Basis, spare: float) -> bool:
	var inv := stand.inverse()
	var a0 := inv * comes
	var aim: Vector3 = ship.cell_pos(_module) if _module >= 0 and _module < ship.hp.size() else Vector3.ZERO
	var dv := (aim - a0).normalized()
	for a in ship.shield_mods.size():
		if ship.hp[ship.shield_mods[a]] <= 0.0 or ship.shield_arc_hp[a] <= 1.0:
			continue
		var c: Vector3 = ship.cell_pos(ship.shield_mods[a])
		var rad: float = ship.shield_reach(a)
		var oc := a0 - c
		var bq := oc.dot(dv)
		var disc := bq * bq - (oc.length_squared() - rad * rad)
		if disc < 0.0 or oc.length() <= rad:
			continue
		var pt := a0 + dv * (-bq - sqrt(disc))
		if ship.arc_dir(a).angle_to(pt - c) <= deg_to_rad(ship.shield_half(a)) - spare:
			return true
	return false


static func _best_arc(ship: Node) -> int:
	for a in ship.shield_arc_hp.size():
		if ship.shield_arc_hp[a] > 1.0 and ship.hp[ship.shield_mods[a]] > 0.0:
			return a
	return -1


## The least turn that brings a raised shield there in the time left. One that was
## found is kept while it holds, so the mark stands still.
static func _find_plan(ship: Node, mode: String) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if now - _plan_at < PLAN_EVERY and now >= _plan_at:
		return
	_plan_at = now
	var was := plan
	plan = {}
	if _best_arc(ship) < 0 or not ship.helm_manned or not ship.has_family("thruster") or ShipSystems.brains_working(ship) == 0:
		return
	var lim: Vector2 = ship.turn_limits(ship.turn_thrusters(), float(ship.types.size()))
	var can := (left - (0.0 if was.size() > 0 else REACTS) - lim.x / lim.y) * lim.x   # radians
	var nose: Vector3 = -ship.global_basis.z
	if was.has("nose") and nose.angle_to(was.nose) <= can and _covers(ship, _stand(ship, was.nose, mode), EDGE):
		plan = was
		return
	var yaw := atan2(-nose.x, -nose.z)
	var pitch := asin(clampf(nose.y, -1.0, 1.0))
	var by_key := INF
	if mode == "free":
		# A and D turn it level: one key held until the shield stands there.
		for k in range(1, 37):
			for way in ([1.0, -1.0] if was.get("key", "") != "move_right" else [-1.0, 1.0]):
				var turn := deg_to_rad(5.0 * k)
				if turn < by_key and turn <= can and _covers(ship, _stand(ship, _nose(yaw + way * turn, pitch), mode), EDGE + 0.05):
					by_key = turn
					plan = {"key": "move_left" if way > 0.0 else "move_right"}
	var least := by_key / 1.5 if by_key < INF else can
	for up in range(-5, 6):
		for k in range(-12, 13):
			var to := _nose(yaw + deg_to_rad(15.0 * k), deg_to_rad(15.0 * up))
			var turn := nose.angle_to(to)
			if turn < least and _covers(ship, _stand(ship, to, mode), SAFE):
				least = turn
				plan = {"nose": to}


static func _nose(yaw: float, pitch: float) -> Vector3:
	return Basis.from_euler(Vector3(pitch, yaw, 0.0)) * Vector3.FORWARD


## Nothing is up, but a point defence, shield or gun is only OFF for want of Command
## Points: what the pilot's priority key brings back in time, and after how many
## presses. [] = nothing.
static func switch_on(ship: Node) -> Array:
	if not ship.helm_manned:
		return []
	for n in range(1, Defs.CP_MODES.size()):
		var off: Dictionary = ship.control_plan((int(ship.cp_mode) + n) % Defs.CP_MODES.size())[1]
		var found := {}
		for i in ship.types.size():
			if ship.online[i] == 1 or off.has(i) or ship.hp[i] <= 0.0 or ShipSystems.mag_dead(ship, i) or (i < ship.ion_t.size() and ship.ion_t[i] > 0.0) or ShipSystems.hacked(ship, i):
				continue
			var kind: String = Defs.family(ship.types[i])
			if kind == "pd" and secs > 4.0:
				found["point defence"] = true
			elif kind == "shield" and secs > 8.0 and Supply.has_charge(ship, i):
				found["shield"] = true
			elif secs > 6.0 and _meets(ship, i) and Supply.can_fire(ship, i):
				found["guns"] = true
		for what in ["point defence", "shield", "guns"]:
			if found.has(what):
				return [what, n]
	return []


static func _meets(s: Node, i: int) -> bool:
	var gun: String = Defs.MODULES[s.types[i]].get("weapon", "")
	return gun != "" and not Defs.WEAPONS[gun].has("kind") and s.arena_node.shot_class(gun) in ["bullet", "laser"]


## "8 s", "doors open": the same words on plate, ring and arrow.
static func clock() -> String:
	return "doors open" if doors else "%d s" % maxi(1, ceili(secs))


static func plate() -> String:
	return "WARHEAD · " + clock()


static func nose_plate() -> String:
	return "NOSE HERE" if doors else "NOSE HERE · " + clock()
