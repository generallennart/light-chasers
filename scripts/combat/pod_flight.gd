class_name PodFlight
## How a boarding pod flies: the one reckoning for the flight itself (host) and for
## what the boarder is told before and during it (vision 28 Dec, specs/pod-aim-plan.md).
## p = {pos, vel, want, team, home, sys}. A foreseen step has "ahead" too: s from now, in
## which the ships fly on as they fly now.

const LOOK := 2.0     # m ahead, so that a shield in front of the hull always meets the pod first
const STEP := 0.1     # s of a foreseen step


## Where and how it leaves `bay` of `home` along dir.
static func start(arena: Node, home: Node, bay: int, dir: Vector3) -> Dictionary:
	return {"pos": home.global_transform * home.cell_pos(bay) + dir * home.radius, "vel": dir * Defs.POD_SPEED + home.velocity,
		"want": dir, "team": home.team, "home": home.ship_id, "sys": arena.galaxy.ship_system(home) if arena.get("galaxy") else -1}


## One step. {} = it flies on, else {end: "rock" | "shield" | "hull", at, ship, part, cell}.
## seen(ship) = false leaves a ship out (a foreseen way must not give a hidden one away).
static func step(arena: Node, p: Dictionary, delta: float, seen := Callable()) -> Dictionary:
	var heading: Vector3 = p.vel / maxf(p.vel.length(), 0.01)
	var want: Vector3 = p.want
	var foes: Array = arena.ships.values().filter(func(s): return Hulk.boardable(s, p.team) and arena._shot_in(p, s) and (not seen.is_valid() or seen.call(s)))
	# Homing: the nearest enemy hull inside a cone ahead pulls the nose.
	var best := INF
	for s in foes:
		var to: Vector3 = s.global_position + drift(p, s) - p.pos
		var d := to.length()
		if d < Defs.POD_HOMING_RANGE and d < best and heading.angle_to(to) < deg_to_rad(Defs.POD_HOMING_CONE):
			best = d
			want = want.slerp(to.normalized(), Defs.POD_HOMING).normalized()
	var ang := heading.angle_to(want)
	if ang > 0.001:
		heading = heading.slerp(want, minf(1.0, deg_to_rad(Defs.POD_TURN) * delta / ang)).normalized()
	p.vel = heading * Defs.POD_SPEED
	var from: Vector3 = p.pos
	var to_pos: Vector3 = from + p.vel * delta
	p.pos = to_pos
	for rk in arena.rocks_near(from, int(p.get("sys", -1))):
		if Geometry3D.get_closest_point_to_segment(rk[0], from, to_pos).distance_to(rk[0]) <= rk[1]:
			return {"end": "rock", "at": to_pos}
	for t in foes:
		if t.ship_id == p.home:
			continue
		# Met where it stands now: the pod's step is put back by what the ship has flown since.
		var gone := drift(p, t)
		var a := from - gone
		var b := to_pos - gone
		var closest := Geometry3D.get_closest_point_to_segment(t.global_position, a, b)
		if closest.distance_to(t.global_position) > t.shield_radius():
			continue
		var psb: Array = t.shield_blocks(a, b + heading * LOOK, Defs.POD_SHIELD_PASS)
		if not psb.is_empty():
			return {"end": "shield", "at": psb[0].point, "ship": t}
		var m: int = t.raycast_module(a, b + heading * LOOK)
		if m >= 0:
			return {"end": "hull", "at": b, "ship": t, "part": m, "cell": t.last_ray_cell}
	return {}


## How far ship s has flown by the time of a foreseen step; the flight itself: nothing.
static func drift(p: Dictionary, s: Node) -> Vector3:
	return s.velocity * float(p.get("ahead", 0.0))


## Where to fly to meet ship s, which flies on: the place it will be at when the pod is.
## A ship too quick to be met: where it is.
static func meet(p: Dictionary, s: Node) -> Vector3:
	var at: Vector3 = s.global_position + drift(p, s)
	var to: Vector3 = at - p.pos
	var v: Vector3 = s.velocity
	var a := v.length_squared() - Defs.POD_SPEED * Defs.POD_SPEED
	var b := 2.0 * to.dot(v)
	var c := to.length_squared()
	if a > -1.0:
		return at
	var t := (-b - sqrt(maxf(b * b - 4.0 * a * c, 0.0))) / (2.0 * a)
	return at + v * clampf(t, 0.0, Defs.POD_FUEL_TIME)


## The whole way from p on, `left` s of fuel: the last step's answer or {end: "fuel" | "shot"},
## with way = the points on it. p stays as it is.
## `by` = [direction, s]: steered that way for so long and then at foe, instead of
## the look it has now.
static func course(arena: Node, p: Dictionary, left: float, seen := Callable(), by := [], foe: Node = null) -> Dictionary:
	var q := p.duplicate()
	q["ahead"] = 0.0
	var way := PackedVector3Array([q.pos])
	var out := {}
	var guns := _guns(arena, p, seen)
	var armour: float = p.get("hp", Defs.POD_HP)
	var gone := 0.0
	while left > 0.0 and out.is_empty():
		if not by.is_empty():
			q.want = by[0] if gone < by[1] else (meet(q, foe) - q.pos).normalized()
			gone += STEP
		out = step(arena, q, minf(STEP, left), seen)
		if out.is_empty():
			for g: Dictionary in guns:
				g.wait -= STEP
				if g.wait <= 0.0 and q.pos.distance_to(g.at + drift(q, g.ship)) < g.reach:
					g.wait = maxf(g.wait, -STEP) + g.every
					armour -= g.hurt
					if armour <= 0.0:
						out = {"end": "shot", "at": q.pos - drift(q, g.ship), "ship": g.ship}
		way.append(q.pos)
		left -= STEP
		q.ahead += STEP
	if out.is_empty():
		out = {"end": "fuel", "at": q.pos}
	if out.has("ship"):   # as seen from the ship it meets, so that it ends on its hull
		for k in way.size():
			way[k] -= out.ship.velocity * STEP * k
	out["way"] = way
	return out


## The four ways out to a side of the line to `foe`, for course(by).
static func sides(p: Dictionary, foe: Node) -> Array:
	var ahead: Vector3 = (foe.global_position - p.pos).normalized()
	var up: Vector3 = foe.global_basis.y.normalized()
	var side := ahead.cross(up if absf(ahead.dot(up)) < 0.98 else foe.global_basis.x.normalized()).normalized()
	return [side, -side, side.cross(ahead), ahead.cross(side)]


## The point defence that works on the ships you see: it shoots every pod in reach
## (combat_arena.point_defense), and a pod stands only a few of its shots.
static func _guns(arena: Node, p: Dictionary, seen: Callable) -> Array:
	var out := []
	for s in arena.ships.values():
		if s.team == p.team or not s.alive or not arena._shot_in(p, s) or Cloak.quiet(s) or (seen.is_valid() and not seen.call(s)):
			continue
		for i in s.types.size():
			var d: Dictionary = Defs.MODULES[s.types[i]]
			if d.has("point_defense") and s.hp[i] > 0.0 and s.is_online(i):
				out.append({"ship": s, "at": s.global_transform * s.cell_pos(i), "wait": 0.0, "reach": float(d.get("pd_range", Defs.PD_RANGE)),
					"every": float(d.get("pd_cooldown", Defs.PD_COOLDOWN)), "hurt": float(d.get("pd_damage", Defs.PD_DAMAGE))})
	return out
