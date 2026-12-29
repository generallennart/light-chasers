class_name FindBody
extends RefCounted
## The finds that look solid are solid (vision, 29 Dec): the two halves of a
## broken ship, and the rack goods hang round. Shots, bots and people in suits
## meet them in arena.rocks_near, as they meet Scrap; ships part by part, and
## what a blow costs goes by the rule for hulls (speed and weight), not rocks.
## They stay where they are: a derelict has lain there for ages.
## The host tells everyone the seed (EconView.wreck_added); each builds the same.

const RACK_WEIGHT := 2     # parts: beams and slats, next to nothing
const WORDS := {"wreck": "a broken ship", "rack": "a cargo rack"}


## Every peer: the halves of a derelict that has come to be.
static func add(arena: Node, wid: int, at: Transform3D, hull: String, sys: int) -> void:
	drop(arena, wid)
	for half: Dictionary in BrokenHull.halves(BrokenHull.layout(hull, wid)):
		var b := {"wid": wid, "sys": sys, "at": at * (half.at as Transform3D).origin, "weight": half.parts, "r": 0.0, "world": []}
		for ball: Array in half.balls:
			var w := [at * ((half.at as Transform3D) * (ball[0] as Vector3)), ball[1]]
			b.world.append(w)
			b.r = maxf(b.r, b.at.distance_to(w[0]) + w[1])
		arena.find_bodies.append(b)


static func drop(arena: Node, wid: int) -> void:
	arena.find_bodies = arena.find_bodies.filter(func(b: Dictionary) -> bool: return b.wid != wid)


## As arena.rocks_near lists rocks: [centre, radius].
static func near(arena: Node, pos: Vector3, sys: int, reach := 1000.0) -> Array:
	var out := []
	for b: Dictionary in arena.find_bodies:
		if (sys < 0 or b.sys < 0 or b.sys == sys) and pos.distance_to(b.at) < reach + b.r:
			out.append_array(b.world)
	return out


## {kind, weight, turn: how a rack hangs} of an entry of rocks_near, empty for anything else.
static func of(arena: Node, rock: Array) -> Dictionary:
	for b: Dictionary in arena.find_bodies:
		for w: Array in b.world:
			if is_same(w, rock):
				return {"kind": "wreck", "weight": b.weight}
	if rock.size() == 2 and is_equal_approx(rock[1], CacheRack.R):
		for i: int in arena.rock_info.size():
			if arena.rock_info[i].get("rock_kind", "") == "rack" and is_same(arena.rocks[i], rock):
				var info: Dictionary = arena.rock_info[i]
				var sy: Dictionary = arena.galaxy.system(int(info.system))
				return {"kind": "rack", "weight": RACK_WEIGHT, "turn": Basis.from_euler(CacheRack.turn(sy.offset + sy.rocks[info.gen_index][0]))}
	return {}


## What a cruise says it steers round.
static func word(arena: Node, rock: Array) -> String:
	var f := of(arena, rock)
	return "an asteroid" if f.is_empty() else WORDS[f.kind]


## Half a rack's frame, beams and all.
const FRAME := Vector3(CacheRack.HALF + CacheRack.BEAM, CacheRack.TALL + CacheRack.BEAM, CacheRack.HALF + CacheRack.BEAM)


## Host: ship s against one ball of a broken ship, or against a rack, which ships
## meet as the box it is. True = they touched.
static func meet(arena: Node, s: Node, ball: Array, f: Dictionary) -> bool:
	var box: bool = f.has("turn")
	var skin: float = 0.0 if box else ball[1]
	if s.global_position.distance_to(ball[0]) > (FRAME.length() if box else skin) + s.radius + s.CELL:
		return false
	var part := -1
	var least := INF
	var from: Vector3 = ball[0]   # where the thing is nearest to that part
	for i: int in s.cells.size():
		if s.hp[i] <= 0.0:
			continue
		var at_part: Vector3 = s.to_global(s.cell_pos(i))
		var near_it: Vector3 = ball[0]
		if box:
			var q: Vector3 = (at_part - ball[0]) * (f.turn as Basis)
			near_it = ball[0] + (f.turn as Basis) * q.clamp(-FRAME, FRAME)
		var d := at_part.distance_squared_to(near_it)
		if d < least:
			least = d
			part = i
			from = near_it
	var gap: float = sqrt(least) - skin - s.CELL * 0.5
	if part < 0 or gap >= 0.0:
		return false
	var n: Vector3 = s.to_global(s.cell_pos(part)) - from
	if n.length() < 0.01:
		n = s.global_position - ball[0]   # right inside it
	n = n.normalized() if n.length() > 0.01 else Vector3.UP
	s.global_position -= n * gap
	var into: float = -s.velocity.dot(n)
	if into <= 0.0:
		return true
	s.velocity += n * into * 1.3   # a little bounce, as between ships
	if into < Defs.RAM_MIN_SPEED:
		return true
	var at := from + n * skin
	var hurt := harm(into, s.types.size(), f.weight)
	s.set_meta("last_harm", "hit %s at %d m/s" % [WORDS[f.kind], roundi(into)])
	s.damage_module(part, hurt, 1.5, arena)
	arena.sys_fx.rpc(ShipSystems.Fx.BLAST, [at, s.CELL * (0.6 + into * 0.02)])
	arena.ships_crashed.rpc(at, s.ship_id, 0, into)
	arena.log_event("find_hit", {"ship": s.display_name(), "team": s.team, "what": f.kind, "speed": snappedf(into, 0.1), "harm": snappedf(hurt, 0.1)})
	return true


## ShipSystems._collide_pair's rule: the heavier one hits harder.
static func harm(speed: float, mine: int, other: int) -> float:
	return maxf(0.0, speed - Defs.RAM_MIN_SPEED) * Defs.RAM_DAMAGE_PER_SPEED * 2.0 * other / float(mine + other)
