class_name ShieldHolds
## Is a ship's fire wasted on one side's shield? Two people in a frigate shot
## at an Outpost's front for 400 s: the shield there filled up again between
## their shells and took more than any part (measured, 29 Dec), while the same
## two people between two of its shields had the vault open after 256 s. Vision's word
## SHIELD HOLDS for the target window: over the last 20 s more than half of
## your ship's damage ended on that side's shield, although you have been at it
## for longer than that. Three Rangers keep the same shield down: no word.
## Every machine hears every hit (combat_arena._impact) and counts by itself.

const SPAN := 20.0     # s looked back
const AFTER := 30.0    # s of fire before it may speak: three Rangers need 20 to break a full shield
const ON := 0.5        # of the damage on one side's shield: it holds
const OFF := 0.35      # and stops holding below this (no flicker)
const LEAST := 60.0    # damage in the span; less says nothing
const REST := 20.0     # s without a hit: a new fight, the first shells may meet a full shield


## A hit of ship `by` on ship t: on its shield at `at` (world), or on the hull.
static func hit(by: int, t: Node, at: Vector3, shield: bool, dmg: float) -> void:
	if by == 0 or dmg <= 0.0:
		return
	var all: Dictionary = t.get_meta("shield_holds", {})
	var now := Defs.game_time()
	var e: Dictionary = all.get(by, {})
	if e.is_empty() or now - e.last > REST:
		e = {"since": now, "hits": [], "side": -1}
		all[by] = e
	e.last = now
	e.hits.append([now, side_at(t, at) if shield else -1, dmg])
	_drop_old(e, now)
	t.set_meta("shield_holds", all)


## The side of t (its shield arc) that holds against ship `by`, or -1.
static func side(by: int, t: Node) -> int:
	var e: Dictionary = t.get_meta("shield_holds", {}).get(by, {})
	if e.is_empty():
		return -1
	var now := Defs.game_time()
	_drop_old(e, now)
	var sum := 0.0
	var on := {}
	for h in e.hits:
		sum += h[2]
		if h[1] >= 0:
			on[h[1]] = on.get(h[1], 0.0) + h[2]
	var was: int = e.side
	e.side = -1
	if sum >= LEAST and now - e.since >= AFTER:
		for a in on:
			if on[a] / sum > (OFF if a == was else ON):
				e.side = a
	return e.side


## Which shield arc of t covers the place `at`: the one facing it most.
static func side_at(t: Node, at: Vector3) -> int:
	var d: Vector3 = (t.global_transform.affine_inverse() * at).normalized()
	var best := -1
	var most := -2.0
	for a in mini(t.shield_mods.size(), t.shield_arc_hp.size()):
		var v: float = d.dot(t.arc_dir(a))
		if v > most:
			most = v
			best = a
	return best


## The nearest place round t, as far away as `from`, from where no shield of t
## stands before `to` (the marked part, or its middle), or Vector3.INF. A sixth
## of the way round an Outpost only led to the next shield (two flights, 29 Dec):
## the gaps between its four are 30 degrees wide, and from high above it is open.
## A shield that is down for the moment counts: it comes back.
static func free_place(t: Node, from: Vector3, to: Vector3) -> Vector3:
	var arm: Vector3 = from - t.global_position
	var out := arm.normalized()
	var side_way: Vector3 = out.cross(t.global_basis.y.normalized())
	if side_way.length() < 0.1:
		side_way = t.global_basis.x
	side_way = side_way.normalized()
	for step in range(1, 19):
		for k in 16:   # level ways first: they are the easy ones to fly
			var way := side_way.rotated(out, TAU * (k / 2) / 16.0 + (PI if k % 2 == 1 else 0.0))
			var axis := out.cross(way).normalized()
			if range(-1, 2).all(func(m): return _open(t, t.global_position + arm.rotated(axis, deg_to_rad(5.0 * step + 7.0 * m)), to)):
				return t.global_position + arm.rotated(axis, deg_to_rad(5.0 * step))
	return Vector3.INF


## No shield of t whose generator works stands between the two places (world).
static func _open(t: Node, from: Vector3, to: Vector3) -> bool:
	var inv: Transform3D = t.global_transform.affine_inverse()
	var a0 := inv * from
	var a1 := inv * to
	var dv := (a1 - a0).normalized()
	for a in t.shield_mods.size():
		if t.hp[t.shield_mods[a]] <= 0.0:
			continue
		var c: Vector3 = t.cell_pos(t.shield_mods[a])
		var oc := a0 - c
		var r: float = t.shield_reach(a)
		var b := oc.dot(dv)
		var disc := b * b - (oc.length_squared() - r * r)
		if oc.length() <= r or disc < 0.0:
			continue
		var far := -b - sqrt(disc)
		if far >= 0.0 and far <= a0.distance_to(a1) and rad_to_deg(t.arc_dir(a).angle_to((a0 + dv * far - c).normalized())) <= t.shield_half(a):
			return false
	return true


static func _drop_old(e: Dictionary, now: float) -> void:
	while not e.hits.is_empty() and now - e.hits[0][0] > SPAN:
		e.hits.pop_front()
