class_name OutDrones
extends RefCounted
## The drones that fly OUTSIDE a ship (specs/drones-plan.md, "Weapons").
## Start, call back, bodies and power are the bay's (BayDrones); this file is
## the flight, what they shoot and how they are shot.
##   guard  rides a ring round its own hull, on the side of the nearest
##          missile, bomb, pod or enemy drone, and works as point defence from
##          there. It never shoots at ships.
##   fight  flies to the ship its pilot has locked, else to the nearest enemy
##          that has fired on its ship (vision 23 Dec), circles it and fires a
##          Laser S volley where no shield stands in the way, if it can.
## A drone's "at" is in its own ship's frame, so host and client draw it in
## the same spot of the ship. A fighting drone on its way is "free": then "at"
## and "yaw" are the world's, and "foe" is the ship it is after.

const KINDS := ["guard", "fight"]
const RING := 12.0          # m beyond the ship's own reach
const SPEED := 45.0         # m/s along the ring
const PATROL := 6.0         # m/s with nothing to do
const BODY := 2.5           # m: a shot this close to it hits (its body and half a wing)
const THINK := 0.25         # s between looks for the nearest threat
const SEES := 420.0         # m: it takes the side of a threat this far off


static func is_out(kind: String) -> bool:
	return kind in KINDS


static func ring(s: Node) -> float:
	return s.radius + RING


static func world(s: Node, d: Dictionary) -> Vector3:
	return d.at if d.get("free", false) else s.global_transform * (d.at as Vector3)


## How fast that body moves, in m/s: the host knows, a client reads it off the
## figure it draws.
static func vel(s: Node, i: int) -> Vector3:
	var d: Dictionary = s.house_drones.get(i, {})
	var fig = s.get_meta("out_figs", {}).get(i)
	if not d.get("free", false):
		return s.velocity
	var m: Dictionary = BayDrones._minds(s).get(i, {})
	if m.has("vel"):
		return m.vel
	return fig.get_meta("vel", Vector3.ZERO) if is_instance_valid(fig) else Vector3.ZERO


## How it turns, rad/s round this axis: on its circle a straight lead misses.
static func spin(s: Node, i: int) -> Vector3:
	var m: Dictionary = BayDrones._minds(s).get(i, {})
	if m.has("spin"):
		return m.spin
	var fig = s.get_meta("out_figs", {}).get(i)
	return fig.get_meta("spin", Vector3.ZERO) if is_instance_valid(fig) else Vector3.ZERO


## From one velocity to the next in `delta` s, smoothed.
static func _spin(was: Vector3, a: Vector3, b: Vector3, delta: float) -> Vector3:
	var axis := a.cross(b)
	if axis.length() < 0.0001 or delta <= 0.0:
		return was * 0.95
	return was.lerp(axis.normalized() * a.angle_to(b) / delta, 0.08)


## Where a bolt from ship s at `from` meets that drone.
static func meet(o: Node, i: int, s: Node, from: Vector3, speed: float) -> Vector3:
	var at := world(o, o.house_drones[i])
	var v := vel(o, i)
	var w := spin(o, i) if o.house_drones[i].get("free", false) else Vector3.ZERO
	var to := at
	for k in 3:
		var t := from.distance_to(to) / maxf(speed, 1.0)
		var a := minf(w.length() * t * 0.5, PI * 0.5)
		to = at + (v.rotated(w.normalized(), a) if a > 0.01 else v) * t * (sin(a) / a if a > 0.01 else 1.0) - s.velocity * t
	return to


## The enemy drone nearest to the line `from` + `dir`, within `cone` (radians)
## and `reach`: [ship, bay part, where to shoot it with a bolt this fast], or [].
static func in_sight(arena: Node, s: Node, from: Vector3, dir: Vector3, reach: float, cone: float, speed: float) -> Array:
	var out := []
	for e in foes(arena, s):
		var at := world(e[0], e[0].house_drones[e[1]])
		var far := from.distance_to(at)
		if far > reach or far < 1.0:
			continue
		var to := meet(e[0], e[1], s, from, speed)
		var off := minf(dir.angle_to(at - from), dir.angle_to(to - from))
		if off < cone:
			cone = off
			out = [e[0], e[1], to]
	return out


## The bay's open side (DroneGate, as the builder draws it), {} when every
## side is walled in. Shot-away parts are open.
static func way_out(s: Node, i: int) -> Dictionary:
	var there := {}
	for j in s.types.size():
		if s.hp[j] > 0.0:
			for q in s.cells_of(j):
				there[q] = true
	return DroneGate.of(s.cells_of(i), func(q): return there.has(q))


## A pod bay closed in on every side, roof and floor too (DesignLib.pod_way, as the
## builder checks it): its pod stays where it is. Shot-away parts are open.
static func pod_shut(s: Node, i: int) -> bool:
	var there := {}
	for j in s.types.size():
		if s.hp[j] > 0.0:
			for q in s.cells_of(j):
				there[q] = true
	return DesignLib.pod_way(s.cells_of(i), func(q): return there.has(q))[0] == "none"


## Where a body leaves the hull: out of its bay's open side.
static func gate(s: Node, i: int) -> Vector3:
	var c: Vector3 = s.cell_pos(i)
	var g := way_out(s, i)
	if not g.is_empty():
		var at := Vector3.ZERO
		for q: Vector3i in g.from:
			at += Vector3(q) * s.CELL / g.from.size()
		return at + Vector3(g.dir) * s.CELL
	var out := Vector3(c.x, 0.0, c.z)
	return c + (out.normalized() if out.length() > 0.5 else Vector3.BACK) * s.CELL


## Everything point defence may shoot, seen from ship s: [world position].
static func threats(arena: Node, s: Node) -> Array:
	var out := []
	for id in arena._projectiles:
		var p: Dictionary = arena._projectiles[id]
		if p.team != s.team and Defs.WEAPONS[p.weapon].has("hp") and p.hp > 0.0 and arena._shot_in(p, s):
			out.append(p.pos)
	for peer in arena._pods:
		var pod: Dictionary = arena._pods[peer]
		if pod.team != s.team and arena._shot_in(pod, s):
			out.append(pod.pos)
	for e in foes(arena, s):
		out.append(world(e[0], e[0].house_drones[e[1]]))
	return out


## Enemy drones flying in the same system: [[ship, bay part]].
static func foes(arena: Node, s: Node) -> Array:
	var out := []
	for id in arena.ships:
		var o = arena.ships[id]
		if o.team == s.team or o.house_drones.is_empty() or not arena.same_space(o, s):
			continue
		for i: int in o.house_drones:
			if is_out(o.house_drones[i].kind):
				out.append([o, i])
	return out


## Host, every tick, for a guard drone with power.
static func guard(arena: Node, s: Node, i: int, d: Dictionary, m: Dictionary, delta: float) -> void:
	if m.think <= 0.0:
		m.think = THINK
		var at := world(s, d)
		var best: float = SEES + s.radius
		m.erase("side")
		for t: Vector3 in threats(arena, s):
			# The one nearest the ship, not nearest the drone: that hits first.
			var far: float = t.distance_to(s.global_position)
			if far < best and t.distance_to(at) < SEES * 2.0:
				best = far
				m["side"] = s.global_transform.affine_inverse() * t
	_ride(s, d, m.get("side"), delta)
	if m.has("side"):
		d.job = "guard"
	if m.shot <= 0.0:
		m.shot = arena.point_defense(s, i, world(s, d))
		if m.shot > 0.0:
			d.job = "shoot"


## On the ring round the own hull: to the side of `side` (ship's frame), or a
## slow round when that is null.
static func _ride(s: Node, d: Dictionary, side: Variant, delta: float) -> void:
	var r := ring(s)
	var here: Vector3 = d.at
	if side != null:
		d.at = _along(here, side, r, SPEED * delta)
	else:
		var flat := Vector3(here.x, 0.0, here.z)
		if flat.length() < 1.0:
			flat = Vector3.RIGHT
		d.at = _along(here, flat.rotated(Vector3.UP, 0.5), r, (PATROL if absf(here.length() - r) < 2.0 else SPEED * 0.5) * delta)
	var step: Vector3 = d.at - here
	if step.length() > 0.001:
		d.yaw = atan2(-step.x, -step.z)


# --- The fighting drone ------------------------------------------------------------

const FIGHT_SPEED := 60.0   # m/s
const FIGHT_TURN := 70.0    # m/s of change per second: a curve, not a corner
const REACH := 600.0        # m from its own ship: farther out it turns back
const ORBIT := 60.0         # m beyond the enemy's own reach
const VOLLEY := "laser"
const VOLLEY_GAP := 15.0    # s: 9 to 11 against guns of its price (at 9 s 12:4, at 12 s 12:5, once it really circled)
const VOLLEY_WAIT := 3.0    # s longer when a shield is in the way: the open side may come
const AIM_FROM := 170.0     # m beyond the enemy's reach: closer than this it fires
const GRUDGE := 30.0        # s a ship that fired on us counts as one that did


## Host: `by` hit ship `at`. Its fighting drones may answer.
static func shot_at(arena: Node, at: int, by: int) -> void:
	var s = arena.ships.get(at)
	var o = arena.ships.get(by)
	if s != null and o != null and o.team != s.team:
		_grudges(s)[by] = arena._time


static func _grudges(s: Node) -> Dictionary:
	if not s.has_meta("fired_on_us"):
		s.set_meta("fired_on_us", {})
	return s.get_meta("fired_on_us")


## Whom a fighting drone of ship s goes for, or null. The pilot's lock comes
## first, whoever it is; without one in reach the nearest enemy that fired on s
## (vision 23 Dec: a lock too far away does not leave the drone idle).
## Traders and ships that belong to nobody only by lock.
static func prey(arena: Node, s: Node) -> Node:
	if locked(arena, s):
		return arena.ships[s.target_id]
	var best: Node = null
	var far := INF
	var old := _grudges(s)
	for id: int in old:
		var o = arena.ships.get(id)
		if o == null or arena._time - float(old[id]) > GRUDGE or o.team in [Haulers.TRADER_TEAM, Finds.TEAM] or not _in_reach(arena, s, o):
			continue
		var d: float = o.global_position.distance_to(s.global_position)
		if d < far:
			far = d
			best = o
	return best


## The pilot has a lock on an enemy that is near enough.
static func locked(arena: Node, s: Node) -> bool:
	var t = arena.ships.get(s.target_id)
	return t != null and _in_reach(arena, s, t)


static func _in_reach(arena: Node, s: Node, o: Node) -> bool:
	return o.alive and not o.stowed and o.team != s.team and arena.same_space(o, s) and not Cloak.hides(o, s.team) \
		and o.global_position.distance_to(s.global_position) - o.radius < REACH


## Host, every tick, for a fighting drone with power.
static func fight(arena: Node, s: Node, d: Dictionary, m: Dictionary, delta: float) -> void:
	if m.think <= 0.0:
		m.think = THINK
		var p := prey(arena, s)
		m["foe"] = p.ship_id if p != null else 0
	var foe = arena.ships.get(int(m.get("foe", 0)))
	if foe != null and (not foe.alive or not arena.same_space(foe, s)):
		foe = null
	d["foe"] = foe.ship_id if foe != null else 0
	if not d.get("free", false):
		if foe == null:
			_ride(s, d, null, delta)
			return
		# Round the own hull to the side of the enemy, then off.
		var side: Vector3 = s.global_transform.affine_inverse() * foe.global_position
		_ride(s, d, side, delta)
		d.job = "fly"
		if (d.at as Vector3).normalized().angle_to(side.normalized()) < 0.4 and absf((d.at as Vector3).length() - ring(s)) < 3.0:
			d.at = world(s, d)
			d["free"] = true
			m["vel"] = ((d.at as Vector3) - s.global_position).normalized() * SPEED * 0.6
			m["sys"] = int(s.system)
		return
	if foe == null:
		d.job = "fly"
		back(s, d, m, delta)
		return
	var at: Vector3 = d.at
	var off: Vector3 = at - foe.global_position
	var r: float = foe.radius + ORBIT
	# Ahead of itself on the circle: from far off that is a curve into it.
	# Always back into the plane of the circle: without that it slid to the pole
	# and stood still under the ship, where hardly a gun reaches it.
	var axis := Vector3(0.3, 1.0, 0.15).normalized()
	var flat := off - axis * off.dot(axis)
	if flat.length() < 1.0:
		flat = axis.cross(Vector3.RIGHT)
	var round_ := flat.normalized().rotated(axis, 0.6)
	_steer(arena, s, d, m, foe.global_position + round_ * r, foe.velocity, delta)
	d.yaw = atan2(off.x, off.z)
	d.job = "fly"
	_volley(arena, s, foe, d, m, delta)


## Its ship went through a throat of tangled space without it.
static func _left_behind(s: Node, at: Vector3) -> bool:
	var g = s.arena_node.get("galaxy") if s.arena_node != null else null
	return g != null and not g.same_hollow(int(s.system), at, s.global_position)


## Free, and home: to the ring, then it rides along in the ship's frame again.
## True once it does. A ship that jumped away has taken it along.
static func back(s: Node, d: Dictionary, m: Dictionary, delta: float) -> bool:
	var at: Vector3 = d.at
	var off: Vector3 = at - s.global_position
	if int(m.get("sys", s.system)) != int(s.system) or off.length() > REACH * 4.0 \
			or _left_behind(s, at):
		off = s.global_transform.basis.z * ring(s)
		d.at = s.global_position + off
	else:
		_steer(s.arena_node, s, d, m, s.global_position + off.normalized() * ring(s), s.velocity, delta, false)
		off = d.at - s.global_position
	if off.length() > ring(s) + 4.0:
		return false
	d.at = s.global_transform.affine_inverse() * (d.at as Vector3)
	d.erase("free")
	return true


static func _steer(arena: Node, s: Node, d: Dictionary, m: Dictionary, to: Vector3, ride: Vector3, delta: float, own := true) -> void:
	var at: Vector3 = d.at
	var way := to - at
	var want := ride + way.normalized() * minf(FIGHT_SPEED, way.length() * 1.5)
	var push := Vector3.ZERO
	if arena != null:
		for rk in arena.rocks_near(at, int(s.system)):
			push += _away(at, rk[0], float(rk[1]) + 6.0)
		for id in arena.ships:
			var o = arena.ships[id]
			if (o != s or own) and o.alive and not o.stowed and arena.same_space(o, s):
				push += _away(at, o.global_position, o.radius + 4.0)
	want = (want + push * FIGHT_SPEED * 2.0).limit_length(FIGHT_SPEED)
	var vel: Vector3 = (m.get("vel", Vector3.ZERO) as Vector3).move_toward(want, FIGHT_TURN * delta * (1.0 + push.length() * 3.0))
	m["spin"] = _spin(m.get("spin", Vector3.ZERO), m.get("vel", vel), vel, delta)
	m["vel"] = vel
	d.at = at + vel * delta
	if vel.length() > 1.0:
		d.yaw = atan2(-vel.x, -vel.z)


## What the ship's fighting drone is doing, in one line for its crew ("" = none
## is out). Every peer can ask.
static func line(arena: Node, s: Node) -> String:
	for i: int in s.house_drones:
		var d: Dictionary = s.house_drones[i]
		if d.kind != "fight":
			continue
		if d.job == "off":
			return "FIGHTING DRONE: OFF, its bay has no power"
		var foe = arena.ships.get(int(d.get("foe", 0)))
		if d.get("home", false) or (foe == null and d.get("free", false)):
			return "FIGHTING DRONE: comes home"
		if foe != null:
			var there: bool = d.get("free", false) and world(s, d).distance_to(foe.global_position) < foe.radius + AIM_FROM
			return "FIGHTING DRONE: %s %s%s" % ["attacks" if there else "flies to", foe.display_name(), "  ·  " + _too_far(arena, s) if foe.ship_id != s.target_id and _too_far(arena, s) != "" else ""]
		if _too_far(arena, s) != "":
			return "FIGHTING DRONE: waits, " + _too_far(arena, s)
		return "FIGHTING DRONE: waits: nobody locked, nobody has hit us"
	return ""


## Why the locked ship is not the one it goes for ("" = no lock, or in reach).
static func _too_far(arena: Node, s: Node) -> String:
	var t = arena.ships.get(s.target_id)
	if t == null or not t.alive or t.team == s.team or _in_reach(arena, s, t):
		return ""
	return "%s is over %d m away" % [t.display_name(), int(REACH)]


## Off a round thing: 1 at its edge, 0 from 30 m on.
static func _away(at: Vector3, c: Vector3, r: float) -> Vector3:
	var gap := at.distance_to(c) - r
	return (at - c).normalized() * clampf(1.0 - gap / 30.0, 0.0, 1.5) if gap < 30.0 else Vector3.ZERO


## The part it aims at: the one the crew marked, else the nearest live one.
static func aim_part(s: Node, foe: Node, from: Vector3) -> int:
	if foe.ship_id == s.target_id and s.target_module >= 0 and s.target_module < foe.hp.size() and foe.hp[s.target_module] > 0.0:
		return s.target_module
	var best := -1
	var far := INF
	for i in foe.hp.size():
		if foe.hp[i] > 0.0:
			var d: float = (foe.global_transform * foe.cell_pos(i)).distance_squared_to(from)
			if d < far:
				far = d
				best = i
	return best


static func _volley(arena: Node, s: Node, foe: Node, d: Dictionary, m: Dictionary, delta: float) -> void:
	var w: Dictionary = Defs.WEAPONS[VOLLEY]
	var at: Vector3 = d.at
	if int(m.get("left", 0)) <= 0:
		if m.shot > 0.0 or at.distance_to(foe.global_position) > foe.radius + AIM_FROM:
			return
		m["part"] = aim_part(s, foe, at)
		if m.part < 0:
			return
		var spot: Vector3 = foe.global_transform * foe.cell_pos(m.part)
		if not foe.shield_blocks(at, spot).is_empty() and m.shot > -VOLLEY_WAIT:
			return
		for id in arena.ships:
			var o = arena.ships[id]
			if o.team == s.team and o.alive and not o.stowed and arena.same_space(o, s) \
					and Geometry3D.get_closest_point_to_segment(o.global_position, at, spot).distance_to(o.global_position) < o.radius + 3.0:
				return   # a friend stands in the line
		m["left"] = int(w.burst)
		m["gap"] = 0.0
		m.shot = VOLLEY_GAP
	d.job = "shoot"
	m.gap -= delta
	if m.gap > 0.0:
		return
	m.gap = float(w.burst_gap)
	m.left -= 1
	var speed: float = Clarity.speed(w)
	var to: Vector3 = foe.global_transform * foe.cell_pos(m.part)
	to += foe.velocity * (to.distance_to(at) / speed)
	arena.fire(s, VOLLEY, at, (to - at).normalized() * speed, "drone")


## One step of `far` metres toward the ring's point in direction `to`, round
## the hull and never through it.
static func _along(from: Vector3, to: Vector3, r: float, far: float) -> Vector3:
	var a := from.normalized() if from.length() > 0.1 else Vector3.RIGHT
	var b := to.normalized() if to.length() > 0.1 else a
	var out := move_toward(from.length(), r, far)
	var ang := a.angle_to(b)
	var turn := minf(ang, far / maxf(r, 1.0))
	if ang > 0.001:
		var axis := a.cross(b)
		a = a.rotated(axis.normalized() if axis.length() > 0.001 else Vector3.UP, turn)
	return a * out


## Called back: round to its bay, then in. True once it is on the rack.
static func homeward(s: Node, i: int, d: Dictionary, delta: float) -> bool:
	if d.get("free", false):
		back(s, d, BayDrones._minds(s).get_or_add(i, BayDrones.new_mind()), delta)
		return false
	var g := gate(s, i)
	var at: Vector3 = d.at
	if at.normalized().angle_to(g.normalized()) > 0.15:
		d.at = _along(at, g, ring(s), SPEED * delta)
	else:
		d.at = at.move_toward(g, SPEED * 0.5 * delta)
	return (d.at as Vector3).distance_to(g) < 0.5


## Does this enemy shot meet a drone on its way? It hits the drone and stops.
static func shot_meets(arena: Node, p: Dictionary, from: Vector3, to: Vector3) -> bool:
	for id in arena.ships:
		var s = arena.ships[id]
		if s.house_drones.is_empty() or s.team == p.team or not arena._shot_in(p, s):
			continue
		for i: int in s.house_drones:
			var d: Dictionary = s.house_drones[i]
			if not is_out(d.kind):
				continue
			var at := world(s, d)
			if Geometry3D.get_closest_point_to_segment(at, from, to).distance_to(at) <= BODY:
				arena._impact.rpc(at, arena.IMPACT_ROCK, p.owner, p.team, p.seat, 0, -1, 0.0, false)
				BayDrones.hurt(arena, s, i, maxf(float(Defs.WEAPONS[p.weapon].damage), 10.0), 0)
				return true
	return false


## Would a guard drone have work: an enemy ship within its weapons' reach.
static func wanted(arena: Node, s: Node) -> bool:
	for id in arena.ships:
		var o = arena.ships[id]
		if o.alive and o.team != s.team and not o.stowed and arena.same_space(o, s) and o.global_position.distance_to(s.global_position) < 1000.0:
			return true
	return false


# --- What you see (every peer with a screen) ---------------------------------------

## Bodies: FlyerArt. A guard turns its eye and plates to the side it covers, a
## fighting drone points where it flies and at the ship it shoots.
static func look(s: Node) -> void:
	var figs: Dictionary = s.get_meta("out_figs", {})
	if figs.is_empty() and s.house_drones.is_empty():
		return
	for i in figs.keys():
		if not s.house_drones.has(i) or not is_instance_valid(figs[i]):
			if is_instance_valid(figs[i]):
				if figs[i].get_meta("home", false) or not s.alive:
					figs[i].queue_free()
				else:
					FlyerArt.fall_apart(figs[i], s.velocity)
			figs.erase(i)
	var now := Defs.game_time()
	for i: int in s.house_drones:
		var d: Dictionary = s.house_drones[i]
		if not is_out(d.kind):
			continue
		var f: Node3D = figs.get(i)
		if f == null:
			f = FlyerArt.figure(s.team, d.kind)
			FlyerArt.launch(f)
			f.position = d.at
			f.top_level = false
			s.add_child(f)
			figs[i] = f
			f.set_meta("seen", now)
		var delta := clampf(now - float(f.get_meta("seen")), 0.0, 0.2)
		f.set_meta("seen", now)
		f.set_meta("home", d.get("home", false))
		var free: bool = d.get("free", false)
		if f.top_level != free:   # it leaves the ship's frame, or comes back to it
			f.top_level = free
			f.position = d.at
		var was := f.position
		f.position = f.position.lerp(d.at, 1.0 - exp(-22.0 * delta)) if f.position.distance_to(d.at) < 10.0 else d.at
		if delta <= 0.0:
			continue
		var way := (f.position - was) / delta
		var before: Vector3 = f.get_meta("vel", way)
		f.set_meta("vel", (f.get_meta("vel", way) as Vector3).lerp(way, 0.2) if free else s.velocity)
		f.set_meta("spin", _spin(f.get_meta("spin", Vector3.ZERO), before, f.get_meta("vel"), delta) if free else Vector3.ZERO)
		var ahead := way
		if d.kind == "guard" and d.job in ["guard", "shoot"]:
			ahead = f.position                                  # out, to the side it covers
		elif d.kind == "fight" and free and s.arena_node != null:
			var foe = s.arena_node.ships.get(int(d.get("foe", 0)))
			if foe != null and f.position.distance_to(foe.global_position) < foe.radius + AIM_FROM:
				ahead = foe.global_position - f.position
		var into: bool = d.get("home", false) and not free and f.position.distance_to(gate(s, i)) < SPEED * 0.5 * FlyerArt.GROW
		FlyerArt.pose(f, d.job != "off", ahead, way, delta, into)
	s.set_meta("out_figs", figs)


## The drone's shot: a bright line, white inside, gone after 0.16 s. Its width
## grows with the distance to the eye, so it is there at 60 m as at 25 m.
static func streak(root: Node, a: Vector3, b: Vector3) -> void:
	if DisplayServer.get_name() == "headless" or a.distance_to(b) < 0.5:
		return
	var cam := root.get_viewport().get_camera_3d()
	if Clarity.shot_cam:
		cam = Clarity.shot_cam
	var eye: Vector3 = cam.global_position if cam else a
	var near := Geometry3D.get_closest_point_to_segment(eye, a, b).distance_to(eye)
	var wide := clampf(near * 0.006, 0.3, 1.5)
	var d := (b - a).normalized()
	for part in [[wide, Color(0.3, 1.0, 0.85, 0.45)], [wide * 0.45, Color(0.9, 1.0, 0.98, 1.0)]]:
		var line := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(part[0], part[0], a.distance_to(b))
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color = part[1]
		box.material = m
		line.mesh = box
		line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(line)
		line.look_at_from_position((a + b) / 2.0, b, Vector3.RIGHT if absf(d.y) > 0.95 else Vector3.UP)
		var t := line.create_tween()
		t.tween_interval(0.08)
		t.tween_property(m, "albedo_color:a", 0.0, 0.08)
		t.tween_callback(line.queue_free)
