class_name DockCatch
extends RefCounted
## Coming home with W held (vision, 30 Dec): the dock of your own Outpost or field post
## takes the speed off a ship that is about to run into it, so that it touches softly.
## Only a person's held W, only toward the base; never with SHIFT, with an armed enemy
## near, sideways or away, and whoever flies past close by keeps their speed.

const PULL := 8.0      # m/s2 the dock slows a ship by
const TOUCH := 3.0     # m/s left when it lies against the hull
static var bench: Node = null   # systems test: this base has the dock, no match runs there


## The fastest ship s may still fly along its nose there, m/s; INF = nobody catches it.
static func limit(s: Node, move: Vector3, arena: Node) -> float:
	if move.z >= -0.05 or s.cruise or s.boosting or not s.person_aims("helm", arena):
		return INF
	var b: Node = arena.economy.docked_base(s) if arena.economy != null else bench if bench != null and bench.team == s.team else null
	if b == null or (ShipSystems.in_fight(s, arena, true) if b == bench else ShipSystems.shift_fight(s, arena)):
		return INF
	var d := way_to(s, b, s.velocity if s.velocity.length() > 1.0 else -s.global_basis.z)
	return INF if d == INF else sqrt(TOUCH * TOUCH + 2.0 * PULL * d)


## How far ship s flies along dir until its box meets the box of base b's parts, m; INF = past it.
static func way_to(s: Node, b: Node, dir: Vector3) -> float:
	var to: Transform3D = b.global_transform.affine_inverse() * s.global_transform
	var mine: AABB = to * box(s)
	var home := box(b)
	var half := mine.size * 0.5
	home = AABB(home.position - half, home.size + mine.size)
	var from := mine.get_center()
	if home.has_point(from):
		return 0.0 if (home.get_center() - from).dot(b.global_basis.inverse() * dir) > 0.0 else INF
	var hit = home.intersects_ray(from, (b.global_basis.inverse() * dir).normalized())
	return INF if hit == null else from.distance_to(hit)


static func box(s: Node) -> AABB:
	if s.has_meta("dock_box") and int(s.get_meta("dock_box")[0]) == s.cells.size():
		return s.get_meta("dock_box")[1]
	var out := AABB(s.cell_pos(0), Vector3.ZERO)
	for i in s.cells.size():
		out = out.expand(s.cell_pos(i))
	out = out.grow(s.CELL * 0.5)
	s.set_meta("dock_box", [s.cells.size(), out])
	return out


## Is it slowing ship s now? For the screen, on every peer; keys = what its pilot holds.
static func acts(s: Node, move: Vector3, arena: Node) -> bool:
	var most := limit(s, move, arena)
	return most < INF and (-s.global_basis.z).dot(s.velocity) > most - 1.5 and (-s.global_basis.z).dot(s.velocity) > TOUCH + 1.0
