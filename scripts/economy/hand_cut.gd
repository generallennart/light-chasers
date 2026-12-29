class_name HandCut
extends RefCounted
## A mining laser worked by hand (vision's yes, 29 Dec 2026,
## specs/second-person-hour-plan.md): a person at a control room cuts with the
## linked mining lasers only while they hold the fire button, and only the piece
## under their crosshair. All of them work on that one piece; the next one is
## the next they look at. The pilot's own lasers (near the cockpit) leave it alone.
## A bot at that seat runs them as before.

## Which piece a person at the control room of ship s works on: their computer
## says it in its input ("cut": [rock, piece]), the host checks it.

## Every mining laser a person aims from a seat, on every ship, cuts this many
## times as fast as one nobody aims, ore and wrecks alike (vision, 29 Dec).
const STRENGTH := 1.5


## Whether mining laser i of ship s is worked by a person's hand now. Host.
static func by_hand(s: Node, i: int, arena: Node) -> bool:
	return person(s, arena) != 0 and ControlLinks.in_link(s, i, "mining") and not ControlLinks.near_helm(s, i)


## The person at the control room, 0 = nobody or a bot.
static func person(s: Node, arena: Node) -> int:
	return GunCut._person(arena, s.ship_id, "control") if s.count_alive("control") > 0 else 0


## The lasers a person at the control room has: linked, not in the cockpit's
## reach. Every peer; working or not, broken ones left out.
static func lasers(s: Node) -> Array:
	return range(s.types.size()).filter(func(i): return s.types[i] == "mining" and s.hp[i] > 0.0 and not s.ghost[i] \
			and ControlLinks.in_link(s, i, "mining") and not ControlLinks.near_helm(s, i))


## What lies under the crosshair: [rock, piece] or ["wreck", id], [] = nothing
## to cut there.
## from, dir = the eye and where it looks. The first piece in the line of sight,
## bright or grey, of a rock that has ore, within a mining laser's reach.
static func under(arena: Node, s: Node, from: Vector3, dir: Vector3) -> Array:
	var econ = arena.economy
	if econ == null:
		return []
	var mine := lasers(s)
	if mine.is_empty():
		return []
	var out := []
	var least := INF
	for w in _wrecks(econ, s):   # a wreck has no pieces: any of it will do
		var met := Geometry3D.segment_intersects_sphere(from, from + dir * (EconDefs.MINING_RANGE + s.radius + 4.0 * float(w[2]) + 60.0), w[1], w[2])
		if not met.is_empty() and from.distance_to(met[0]) < least and near(s, mine, w[1], w[2]):
			least = from.distance_to(met[0])
			out = ["wreck", w[0]]
	for k in mini(econ.rock_info.size(), arena.rocks.size()):
		var c: Vector3 = arena.rocks[k][0]
		var r: float = arena.rocks[k][1]
		if s.global_position.distance_to(c) - r > EconDefs.MINING_RANGE + s.radius or not GunCut._ore(econ, s, k):
			continue
		var met := Geometry3D.segment_intersects_sphere(from, from + dir * (EconDefs.MINING_RANGE + s.radius + 4.0 * r + 60.0), c, r * 1.3)
		if met.is_empty() or from.distance_to(met[0]) >= least:
			continue
		var j: int = econ.asteroids.struck(k, met[0], dir, true)
		if j >= 0 and econ.asteroids.first_cut(k, met[0]) >= 0:
			j = econ.asteroids.first_cut(k, met[0])
		if j >= 0 and reach(s, mine, econ.asteroids.world_of(k, j)):
			least = from.distance_to(met[0])
			out = [k, j]
	return out


## The one switch of the button at a control room that has a gun as well (vision,
## 29 Dec): what a click there cuts, as under(); [] = the click fires the guns.
## An enemy under the crosshair, or where a shot at it has to go, always counts
## as an enemy, also with a rock behind it; one the rock hides does not.
static func click(arena: Node, s: Node, seat: String, from: Vector3, dir: Vector3) -> Array:
	if seat != "control":
		return []
	var at := under(arena, s, from, dir)
	return [] if not at.is_empty() and foe(arena, s, from, dir) != 0 else at


const SEEN := 600.0      # m: as far as the sight says TOO FAR

## Whether ore lies under the crosshair that no laser reaches: still something to
## cut, so the click fires no gun at it (vision, 29 Dec). An enemy there goes first.
static func too_far(arena: Node, s: Node, seat: String, from: Vector3, dir: Vector3) -> bool:
	var econ = arena.economy
	if seat != "control" or econ == null:
		return false
	var mine := lasers(s)
	if mine.is_empty():
		return false
	for k in mini(econ.rock_info.size(), arena.rocks.size()):
		var c: Vector3 = arena.rocks[k][0]
		var r: float = arena.rocks[k][1]
		var off: float = s.global_position.distance_to(c) - r
		if off < SEEN and GunCut._ore(econ, s, k) and not Geometry3D.segment_intersects_sphere(from, from + dir * (SEEN + 2.0 * r), c, r).is_empty() \
				and not reach(s, mine, s.global_position.move_toward(c, maxf(0.0, off))):
			return foe(arena, s, from, dir) == 0
	return false


const NEAR := 3.0        # degrees beside its hull that still count as on it
const FOE_FAR := 1500.0  # m: farther off no gun of the room is meant for it

## The ship of another team under the crosshair, 0 = none, or no gun to shoot it.
static func foe(arena: Node, s: Node, from: Vector3, dir: Vector3) -> int:
	var guns := ControlLinks.guns_at(s, "control").filter(func(i: int) -> bool: return s.hp[i] > 0.0)
	if guns.is_empty():
		return 0
	var speed := maxf(1.0, Clarity.speed(Defs.WEAPONS[Defs.MODULES[s.types[guns[0]]].weapon]))
	for id: int in arena.ships:
		var o: Node = arena.ships[id]
		var d := from.distance_to(o.global_position)
		if o == s or not o.alive or o.team == s.team or d > FOE_FAR or not arena.same_space(s, o) or Cloak.hides(o, s.team):
			continue
		var wide := deg_to_rad(NEAR) + asin(clampf(o.radius / maxf(d, 0.1), 0.0, 1.0))
		for lead: float in [0.0, 0.5, 1.0]:
			if dir.angle_to(o.global_position + (o.velocity - s.velocity) * d / speed * lead - from) < wide and not _behind(arena, from, o.global_position):
				return id
	return 0


static func _behind(arena: Node, from: Vector3, at: Vector3) -> bool:
	return arena.rocks.any(func(r: Array) -> bool: return not Geometry3D.segment_intersects_sphere(from, at, r[0], float(r[1]) * 0.8).is_empty())


## [id, place, radius] of the wrecks in this ship's system. The host has them in
## its books, a joined computer only as what stands in the world.
static func _wrecks(econ: Node, s: Node) -> Array:
	if econ.multiplayer.is_server():
		return econ.wrecks.keys().filter(func(id): return econ.same_sys(econ.sys_of(s), int(econ.wrecks[id].get("sys", -1))) and EconDefs.value_of(econ.wrecks[id].pool) > 0.5) \
			.map(func(id): return [id, econ.wrecks[id].pos, econ.wrecks[id].radius])
	var nodes: Dictionary = econ.view._wreck_nodes
	return nodes.keys().filter(func(id): return is_instance_valid(nodes[id])).map(func(id): return [id, nodes[id].global_position, float(nodes[id].get_meta("radius", 0.0))])


static func near(s: Node, mine: Array, at: Vector3, r: float) -> bool:
	return mine.any(func(i): return (s.global_transform * s.cell_pos(i)).distance_to(at) - r < EconDefs.MINING_RANGE)


static func reach(s: Node, mine: Array, at: Vector3) -> bool:
	return mine.any(func(i): return (s.global_transform * s.cell_pos(i)).distance_to(at) <= EconDefs.MINING_RANGE)


## Host: the piece the person at the control room of s cuts this tick, [] = none.
static func piece(arena: Node, s: Node) -> Array:
	var cut: Variant = s.inputs.get("control", {}).get("cut", [])
	if not cut is Array or cut.size() != 2 or not cut[1] is int or person(s, arena) == 0:
		return []
	var econ = arena.economy
	if cut[0] is String:
		return cut if cut[0] == "wreck" and econ.wrecks.has(cut[1]) and econ.same_sys(econ.sys_of(s), int(econ.wrecks[cut[1]].get("sys", -1))) \
			and near(s, lasers(s), econ.wrecks[cut[1]].pos, econ.wrecks[cut[1]].radius) else []
	if not cut[0] is int:
		return []
	if cut[0] < 0 or cut[0] >= mini(econ.rock_info.size(), arena.rocks.size()) or not GunCut._ore(econ, s, cut[0]):
		return []
	return cut if econ.asteroids.open(cut[0], cut[1]) else []


## The nearest rock with ore a laser worked by hand reaches: [rock], [] = none.
static func rock(arena: Node, s: Node) -> Array:
	var k := GunCut.rock_near(arena, s)
	return [] if k < 0 else [k]
