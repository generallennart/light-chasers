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
## One order until it is done or plainly wrong (vision, 24 Dec; QA round 55 read up to 11
## in 16 s): a new one of the same weight waits this long.
const STANDS := 3.0
const FAR_OUT := 8.0                 # s
const SWAP_S := 6.0                  # s: nearer than this no other shield is worth a turn
static var _said_at := 0.0
const LOST := 1.0                    # s: no way to turn is found; for a moment that is only the count jumping
static var _turned := ""
static var _turned_at := -INF        # a turn was last ordered
static var keeps := false            # KEEP is on: deep enough, not only past the edge
static var face := ""                # the side whose shield takes it
## How to turn: {} = no way in time, {"key": action} = held until the shield stands
## there, {"nose": world direction} = where the nose must point.
static var plan := {}
static var _plan_at := 0.0
const PLAN_EVERY := 0.2
const DEEP := deg_to_rad(24.0)       # a shield is turned this far past its edge ...
const SAFE := deg_to_rad(12.0)       # ... in a hurry only this far ...
const EDGE := deg_to_rad(4.0)        # ... and with less than this it is no promise
const HANDS := 0.7                   # s a pilot takes to let go
const CLEARLY := deg_to_rad(60.0)    # so much less to turn makes the other way the right one
const SIDES := {"front": "front", "back": "stern", "left": "left side", "right": "right side", "up": "top", "down": "belly"}
const LATE := 2.0                    # s: nobody aims and hits any more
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
	keeps = false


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
	var look := now >= _next   # or it is gone: else what stands is new enough
	if look or not _flies(_found):
		_next = now + EVERY
		_found = _nearest(arena, ship, now)
		if not _found.is_empty():
			comes = _found[4]
			_module = int(_found[0].get_meta("module", -1))
			covered = _found[3] and _covers(ship, ship.global_basis, EDGE)
			_judge(ship)
	if not _found.is_empty():
		active = true
		doors = false
		point = (_found[0] as Node3D).global_position
		secs = maxf(0.0, float(_found[1]) - (now - float(_found[2])))
		left = secs
		return
	if not look and doors:
		return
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
		keeps = false
		return
	_module = from.target_module
	var end := {}
	if not Warhead.held(from):
		var w: Dictionary = Defs.WEAPONS[Warhead.WEAPON]
		end = foresee(arena, ship, point, Warhead.up_of(from) * Clarity.speed(w) * float(w.launch), 0.0, from.target_module, from.doors_bow)
	comes = end.get("comes", point - ship.global_position)
	covered = end.get("covered", ship.shield_arc_for(point) >= 0) and _covers(ship, ship.global_basis, EDGE)
	left = end.get("secs", INF) + from.doors_t
	_judge(ship)


## KEEP comes on once the shield stands deep, or will when the pilot has let go and the
## ship has turned out; it goes when the strike comes near the shield's edge.
static func _judge(ship: Node) -> void:
	if not keeps and _comes_right(ship):
		keeps = true
		_covers(ship, _stops(ship), 0.0)   # names the side
		face = _face
		return
	if not covered:   # far out a little past the edge is no reason for a new order
		keeps = keeps and _covers(ship, ship.global_basis, -SAFE) and (left > FAR_OUT or _covers(ship, _stops(ship), SAFE * 0.5))
		return
	face = _face
	if keeps or _covers(ship, ship.global_basis, DEEP):
		keeps = true
		return
	if ship.ang_velocity.length() < 0.05:
		keeps = plan.is_empty() and _covers(ship, ship.global_basis, SAFE)   # nobody is turning it: good enough


## Where the ship stands once the pilot has let go and it has turned out.
static func _stops(ship: Node) -> Basis:
	var spin: Vector3 = ship.ang_velocity
	var w := spin.length()
	if w < 0.05:
		return ship.global_basis
	var lim: Vector2 = ship.turn_limits(ship.turn_thrusters(), float(ship.types.size()))
	return Basis(spin / w, w * HANDS + w * w / (2.0 * maxf(lim.y, 0.1))) * ship.global_basis


## Is it time to let go? Then it stops deep in the shield, or, where the shield covers
## less than that (a big ship's, away from its middle), as deep as this turn gets it.
## Told too late, the ship turns through and is called back (GitHub, 28 Dec).
static func _comes_right(ship: Node) -> bool:
	var spin: Vector3 = ship.ang_velocity
	if spin.length() < 0.05 or not _covers(ship, ship.global_basis, -SAFE):
		return false
	var there := _stops(ship)
	if _covers(ship, there, DEEP):
		return true
	if not _covers(ship, there, SAFE * 0.5):
		return false
	var past := _depth(ship, Basis(spin.normalized(), deg_to_rad(3.0)) * there)
	return past <= _depth(ship, there)


## How far inside a raised shield's edge it would strike, radians.
static func _depth(ship: Node, stand: Basis) -> float:
	var deep := -PI
	for k in range(0, 46, 2):
		if not _covers(ship, stand, deg_to_rad(k)):
			break
		deep = deg_to_rad(k)
	return deep


## Warhead.arrival as {secs, covered, comes}. It answers {} when nothing arrives (so
## near that it only circles): then by the straight line.
static func foresee(arena: Node, ship: Node, pos: Vector3, vel: Vector3, age: float, module: int, bow: Vector3) -> Dictionary:
	var end := Warhead.arrival(arena, pos, vel, age, ship, module, bow)
	if end.is_empty():
		return {"secs": pos.distance_to(ship.global_position) / Clarity.speed(Defs.WEAPONS[Warhead.WEAPON]), "covered": ship.shield_arc_for(pos) >= 0, "comes": pos - ship.global_position}
	return {"secs": end.secs, "covered": int(end.arc) >= 0, "comes": (end.at as Vector3) - ship.global_position + (end.from as Vector3) * 120.0}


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
	var now := Defs.game_time()
	var o := _order(ship, pilot, mode)
	if o == _said:
		_new = o
		return _said
	if o != _new:
		_new = o
		_new_at = now
	# KEEP is a promise (vision, 24 Dec): it goes the moment it is not true, but far
	# out it still stands its 3 s: it names the side, and there is time to mend it. A turn
	# that is done, or cannot be done any more, goes; another way to turn waits.
	var turns := func(t: String) -> bool: return t.contains("turn your") or t.contains("turn the")
	var kept := _said.contains("keep your")
	if turns.call(_said):
		_turned_at = now
		_turned = _said
	var wait := HOLD
	if turns.call(_new):
		if kept and left > FAR_OUT or now - _turned_at < STANDS and _new != _turned:   # the same one again is no change
			wait = STANDS
	elif turns.call(_said) and not _new.contains("keep your") and left > 5.0:
		wait = LOST
	if wait == LOST:
		if now - _new_at >= LOST:
			_said = _new
			_said_at = now
		return _said
	if _said == "" or kept and wait == HOLD or now - _new_at >= HOLD and now - _said_at >= wait:
		_said = _new
		_said_at = now
	return _said


static func _order(ship: Node, pilot: bool, mode: String) -> String:
	var who := "" if pilot else "pilot: "
	if keeps:
		# The side, or the mark that was followed, stays: something to hold on to.
		if plan.has("nose") and nose_seen and _covers(ship, _stand(ship, plan.nose, mode), EDGE):
			return "keep your nose on the mark" if pilot else "pilot: keep the %s to it" % face
		plan = {}
		return "keep your %s to it" % face if pilot else "pilot: keep the %s to it" % face
	_find_plan(ship, mode)
	if plan.has("key") and pilot:
		return "[HOLD %s]  turn your %s to it" % [Keybinds.key_name(KEY_A if plan.key == "move_left" else KEY_D), plan.side]
	if not plan.is_empty():
		return "[MOUSE]  turn your nose to the mark" if pilot else "pilot: turn the %s to it" % plan.side
	var can := stopper(ship)
	if can == "gun":
		if not doors and left < LATE:
			return "brace: too late to shoot it down"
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
## Is the place where the nose must point in the picture? Locked on you look at the
## enemy, and with your flank to it your nose is not (QA round 59): then KEEP names the
## side. Said by who draws it (BodyWarn).
static var nose_seen := true


static var _face := ""
static func _covers(ship: Node, stand: Basis, spare: float) -> bool:
	var inv := stand.inverse()
	var a0 := inv * comes
	var aim: Vector3 = ship.cell_pos(_module) if _module >= 0 and _module < ship.hp.size() else Vector3.ZERO
	var dv := (aim - a0).normalized()
	for a in ship.shield_mods.size():
		if not _up(ship, a):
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
			_face = SIDES[_axis(ship.arc_dir(a))]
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
	if was.has("nose") and nose.angle_to(was.nose) <= can * 1.1 and _covers(ship, _stand(ship, was.nose, mode), SAFE * 0.7):
		plan = was
		return
	var yaw := atan2(-nose.x, -nose.z)
	var pitch := asin(clampf(nose.y, -1.0, 1.0))
	# It comes in at the deck's own level (weapons), so one key held does it, the
	# shorter way. Locked on, A and D fly round the target: then the mouse, to a mark.
	var near := _near(ship, comes.normalized())
	if near.is_empty():
		return
	var side: String = SIDES[_axis(ship.arc_dir(near[0]))]
	if mode != "lock":
		var a: int = near[0]
		var by: float = near[1]
		var go := absf(by)
		var right := by > 0.0
		if was.has("key") and _up(ship, was.arc):   # the way that was begun, unless another is clearly shorter
			var old := _yaw_to(ship, was.arc, comes)
			var old_go := fposmod(old if was.key == "move_right" else -old, TAU)
			if old_go > TAU - CLEARLY:
				old_go = 0.0   # just past it
			if old_go < go + CLEARLY:
				a = was.arc
				go = old_go
				right = was.key == "move_right"
				by = old
				side = was.side
		var turn := maxf(0.0, go - deg_to_rad(ship.shield_half(a)) + SAFE)
		var there: Basis = ship.global_basis * Basis(Vector3.UP, -by)
		if turn <= can * (1.1 if was.has("key") else 1.0) and _covers(ship, there, EDGE):
			plan = {"key": "move_right" if right else "move_left", "side": side, "arc": a}
			return
	for spare: float in [DEEP, SAFE]:
		var least := can
		for up in range(-5, 6):
			for k in range(-12, 13):
				var to := _nose(yaw + deg_to_rad(15.0 * k), deg_to_rad(15.0 * up))
				var turn := nose.angle_to(to)
				if turn < least and _covers(ship, _stand(ship, to, mode), spare):
					least = turn
					plan = {"nose": to, "side": _face}
		if not plan.is_empty():
			return


## Is shield a one to count on? The side turned to a warhead also takes the guns of the
## ship that sent it, and fell with 1 s left (QA round 55): while there is time, a nearly
## empty one gives way to a strong one.
static func _up(ship: Node, a: int) -> bool:
	if a >= ship.shield_arc_hp.size() or ship.shield_arc_hp[a] <= 1.0 or ship.hp[ship.shield_mods[a]] <= 0.0:
		return false
	if left < SWAP_S or ship.shield_arc_hp[a] >= 0.3 * ship.arc_max(a):
		return true
	return not range(ship.shield_arc_hp.size()).any(func(b): return ship.shield_arc_hp[b] >= 0.6 * ship.arc_max(b) and ship.hp[ship.shield_mods[b]] > 0.0)


## Warhead.shield_near among those: [shield, radians to turn], [] = none.
static func _near(ship: Node, dir: Vector3) -> Array:
	var best := []
	for a in ship.shield_mods.size():
		if _up(ship, a):
			var by := _yaw_to(ship, a, dir)
			if best.is_empty() or absf(by) < absf(best[1]):
				best = [a, by]
	return best


## How far the ship must turn (radians, + = right) for shield a to stand towards dir.
static func _yaw_to(ship: Node, a: int, dir: Vector3) -> float:
	var on: Vector3 = ship.global_basis.inverse() * dir
	var faces: Vector3 = ship.arc_dir(a)
	return angle_difference(atan2(faces.x, -faces.z), atan2(on.x, -on.z))


static func _axis(v: Vector3) -> String:
	var best := "front"
	for k: String in DesignLib.FACING_DIRS:
		if v.dot(DesignLib.FACING_DIRS[k]) > v.dot(DesignLib.FACING_DIRS[best]) + 0.001:
			best = k
	return best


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
