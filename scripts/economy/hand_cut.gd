class_name HandCut
extends RefCounted
## A mining laser worked by hand (vision's yes, 29 Dec 2026,
## specs/second-person-hour-plan.md): a person at a control room cuts with the
## linked mining lasers only while they hold the fire button, and only the piece
## under their crosshair. All of them work on that one piece; the next one is
## the next they look at. The pilot's own lasers (near the cockpit) leave it alone.
## A bot at that seat runs them as before.
##
## The pilot's own lasers (specs/mining-alone-plan.md, vision's yes, 29 Dec): they
## go on by themselves as ever, and cut STRENGTH times as fast while the pilot
## holds the fire button on a bright piece. Only the faster cut needs the hand.

## Which piece a person at the control room of ship s works on: their computer
## says it in its input ("cut": [rock, piece]), the host checks it.

## Every mining laser a person aims from a seat, on every ship, cuts this many
## times as fast as one nobody aims, ore and wrecks alike (vision, 29 Dec).
const STRENGTH := 1.5


## Whether mining laser i of ship s is worked by a person's hand now. Host.
static func by_hand(s: Node, i: int, arena: Node) -> bool:
	return person(s, arena) != 0 and ControlLinks.in_link(s, i, "mining") and not ControlLinks.near_helm(s, i)


## The person at the control room (or at the helm), 0 = nobody or a bot.
static func person(s: Node, arena: Node, seat := "control") -> int:
	return GunCut._person(arena, s.ship_id, seat) if seat == "helm" or s.count_alive("control") > 0 else 0


## The lasers a person at the control room has: linked, not in the cockpit's
## reach; the pilot has the others. Every peer; working or not, broken ones left out.
static func lasers(s: Node, seat := "control") -> Array:
	return range(s.types.size()).filter(func(i): return s.types[i] == "mining" and s.hp[i] > 0.0 and not s.ghost[i] \
			and (ControlLinks.near_helm(s, i) if seat == "helm" else ControlLinks.in_link(s, i, "mining") and not ControlLinks.near_helm(s, i)))


## Whether the pilot's click may be for cutting (controls, 29 Dec): never locked, in
## a fight, cloaked, with the lasers off, or a burning array, nor with an
## enemy ship within FOE_FAR or anything else of theirs under the crosshair.
static func pilot_may(arena: Node, s: Node, from: Vector3, dir: Vector3) -> bool:
	if Clarity.fight_now or Cloak.on(s) or s.array_on or arena.economy == null or arena.economy.view == null:
		return false
	var e: Array = arena.economy.view.snap.get("ships", {}).get(s.ship_id, [])
	if e.size() > 7 and e[7]:
		return false
	for o: Node in arena.ships.values():
		if o != s and o.alive and o.team != s.team and arena.same_space(s, o) and not Cloak.hides(o, s.team) and o.global_position.distance_to(s.global_position) < FOE_FAR:
			return false
	var loose := []
	for id in arena.mines:
		if arena.mines[id].team != s.team:
			loose.append(arena.mines[id].p0 + arena.mines[id].v0 * (Defs.game_time() - float(arena.mines[id].born)))
	for p in arena._eva_view:
		if arena._eva_view[p][1] != s.team:
			loose.append(arena._eva_view[p][0])
	for p in arena._pod_nodes:
		if is_instance_valid(arena._pod_nodes[p]) and arena.crew.get(p, {}).get("team", s.team) != s.team:
			loose.append(arena._pod_nodes[p].global_position)
	return not loose.any(func(at: Vector3) -> bool: return from.distance_to(at) < FOE_FAR and dir.angle_to(at - from) < deg_to_rad(NEAR + 1.0))


## For the line under the weapon bar (HUD draws it): "" = nothing to say, "offer" =
## a piece that pays lies under the crosshair, in reach, "cuts" = the button is held
## on it. [state, rock, piece] (vision, 29 Dec: no word about bright or dark).
static func pilot_state(arena: Node, s: Node) -> Array:
	var ctl = arena.controller
	if s == null or arena.economy == null or ctl.pilot_locked() or ctl._pilot_hud._hold_full(s) or not lasers(s, "helm").any(func(i): return s.is_online(i)):
		return ["", -1, -1]
	var at: Array = ctl.click_cuts(s, "helm")
	if at.is_empty() or not at[0] is int or not bright(arena.economy, at):
		return ["", -1, -1]
	return ["cuts" if ctl._cutting else "offer", at[0], at[1]]


## Whether a click there cuts something bright: ore, or a rock in one piece still.
static func bright(econ: Node, at: Array) -> bool:
	return at.size() == 2 and (at[0] is String or econ.asteroids.model(at[0]).ore[at[1]] == 1)


## What lies under the crosshair: [rock, piece] or ["wreck", id], [] = nothing
## to cut there.
## from, dir = the eye and where it looks. The first piece in the line of sight,
## bright or grey, of a rock that has ore, within a mining laser's reach.
static func under(arena: Node, s: Node, from: Vector3, dir: Vector3, seat := "control") -> Array:
	var econ = arena.economy
	if econ == null:
		return []
	var mine := lasers(s, seat)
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
	if not seat in SEATS:
		return []
	var at := _bright_near(arena, s, from, dir, seat, under(arena, s, from, dir, seat))
	return [] if not at.is_empty() and foe(arena, s, from, dir, seat) != 0 else at


## Grey under the crosshair, ore close beside it: the click means the ore. A mouse
## need not be exact, and where no ore can be seen near by the grey is cut as before.
const SNAP := 8.0   # degrees: about a quarter of the picture's height across

static func _bright_near(arena: Node, s: Node, from: Vector3, dir: Vector3, seat: String, at: Array) -> Array:
	if at.is_empty() or bright(arena.economy, at):
		return at
	var a = arena.economy.asteroids
	var m: Dictionary = a.model(at[0])
	var near_by := []
	for j in m.pts.size():
		if m.ore[j] == 1 and m.alive[j] == 1:
			var off := dir.angle_to(a.world_of(at[0], j) - from)
			if off < deg_to_rad(SNAP):
				near_by.append([off, j])
	near_by.sort()
	var mine := lasers(s, seat)
	for side in [true, false]:   # this side of the rock has none left: one at its back, as a laser alone does
		for e: Array in near_by:
			if (faces(a, at[0], e[1], from) if side else a._exposed(m, e[1])) and reach(s, mine, a.world_of(at[0], e[1])):
				return [at[0], e[1]]
	return at


## Whether a piece of a rock is open on the side of the rock that is turned to the eye.
## (Its middle may lie behind the edge of a neighbour: a side of it is seen all the same.)
static func faces(a: Node, k: int, j: int, from: Vector3) -> bool:
	var m: Dictionary = a.model(k)
	if m.alive[j] == 0 or not a._exposed(m, j):
		return false
	var to_eye: Vector3 = (from - a.arena.rocks[k][0]).normalized()
	return m.pts[j].length() < m.c or m.pts[j].normalized().dot(to_eye) > 0.3


const SEATS := ["control", "helm"]


const SEEN := 600.0      # m: as far as the sight says TOO FAR

## Whether ore lies under the crosshair that no laser reaches: still something to
## cut, so the click fires no gun at it (vision, 29 Dec). An enemy there goes first.
static func too_far(arena: Node, s: Node, seat: String, from: Vector3, dir: Vector3) -> bool:
	var econ = arena.economy
	if not seat in SEATS or econ == null:
		return false
	var mine := lasers(s, seat)
	if mine.is_empty():
		return false
	for k in mini(econ.rock_info.size(), arena.rocks.size()):
		var c: Vector3 = arena.rocks[k][0]
		var r: float = arena.rocks[k][1]
		var off: float = s.global_position.distance_to(c) - r
		if off < SEEN and GunCut._ore(econ, s, k) and not Geometry3D.segment_intersects_sphere(from, from + dir * (SEEN + 2.0 * r), c, r).is_empty() \
				and not reach(s, mine, s.global_position.move_toward(c, maxf(0.0, off))):
			return foe(arena, s, from, dir, seat) == 0
	return false


const NEAR := 3.0        # degrees beside its hull that still count as on it
const FOE_FAR := 1500.0  # m: farther off no gun of the room is meant for it

## The ship of another team under the crosshair, 0 = none, or no gun to shoot it.
static func foe(arena: Node, s: Node, from: Vector3, dir: Vector3, seat := "control") -> int:
	var guns := ControlLinks.guns_at(s, seat).filter(func(i: int) -> bool: return s.hp[i] > 0.0)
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


## Host: the piece the person at the control room (the helm) of s cuts this tick, [] = none.
static func piece(arena: Node, s: Node, seat := "control") -> Array:
	var cut: Variant = s.inputs.get(seat, {}).get("cut", [])
	if not cut is Array or cut.size() != 2 or not cut[1] is int or person(s, arena, seat) == 0:
		return []
	var econ = arena.economy
	if cut[0] is String:
		return cut if cut[0] == "wreck" and econ.wrecks.has(cut[1]) and econ.same_sys(econ.sys_of(s), int(econ.wrecks[cut[1]].get("sys", -1))) \
			and near(s, lasers(s, seat), econ.wrecks[cut[1]].pos, econ.wrecks[cut[1]].radius) else []
	if not cut[0] is int:
		return []
	if cut[0] < 0 or cut[0] >= mini(econ.rock_info.size(), arena.rocks.size()) or not GunCut._ore(econ, s, cut[0]):
		return []
	return cut if econ.asteroids.open(cut[0], cut[1]) else []


## The nearest rock with ore a laser worked by hand reaches: [rock], [] = none.
static func rock(arena: Node, s: Node) -> Array:
	var k := GunCut.rock_near(arena, s)
	return [] if k < 0 else [k]
