class_name WayRound
## A room shot off from the ship has one way back: out by a hole or hatch of its
## own and in again by another (vision, 29 Dec, specs/shot-off-plan.md). The way is
## measured over the empty cells along the hull, never guessed.
const Interior := preload("res://scripts/interior/interior.gd")
const MOST := 25.0   # m: a longer way counts as none

static var _kept := {}   # [ship id, from] -> [game time, answer]


## {metres, out (tile, outside cell), in (tile, outside cell), cells} from tile `from`
## to rooms from which `goal` can be walked to; {} = none within MOST.
static func find(s: Node, from: Vector3i, goal: Vector3i, most := MOST) -> Dictionary:
	var key := [s.ship_id, from, goal]
	var had: Array = _kept.get(key, [])
	if not had.is_empty() and absf(Defs.game_time() - had[0]) < 0.5:
		return had[1]
	if _kept.size() > 40:
		_kept.clear()
	var e := _find(s, from, goal, most)
	_kept[key] = [Defs.game_time(), e]
	return e


static func _find(s: Node, from: Vector3i, goal: Vector3i, most: float) -> Dictionary:
	var here: Dictionary = Interior.reachable(s, from)
	if here.has(goal):
		return {"inside": true}
	var there: Dictionary = Interior.reachable(s, goal)
	return between(s, _mouths(s, here, true), _mouths(s, there), 0.0, most)


## Along the hull from one of `outs` to the nearest of `ins` at least `least` m away.
static func between(s: Node, outs: Dictionary, ins: Dictionary, least := 0.0, most := MOST) -> Dictionary:
	if outs.is_empty() or ins.is_empty():
		return {}
	var dist := {}
	var prev := {}
	var open := []
	for c: Vector3i in outs:
		dist[c] = 0.0
		open.append(c)
	while not open.is_empty():
		var best := 0
		for k in open.size():
			if dist[open[k]] < dist[open[best]]:
				best = k
		var c: Vector3i = open.pop_at(best)
		if ins.has(c) and dist[c] >= least:
			var cells := [c]
			while prev.has(cells[0]):
				cells.push_front(prev[cells[0]])
			# From the room to its mouth and from the last mouth into the room: a cell each.
			return {"metres": dist[c] + 2.0 * Interior.TILE, "out": [outs[cells[0]], cells[0]], "in": [ins[c], c], "cells": cells}
		for x in [-1, 0, 1]:
			for y in [-1, 0, 1]:
				for z in [-1, 0, 1]:
					var d := Vector3i(x, y, z)
					var n := c + d
					if d == Vector3i.ZERO or not _free(s, n) or not _by_hull(s, n):
						continue
					# Not through the corner of a part.
					if (x != 0 and not _free(s, c + Vector3i(x, 0, 0))) or (y != 0 and not _free(s, c + Vector3i(0, y, 0))) or (z != 0 and not _free(s, c + Vector3i(0, 0, z))):
						continue
					var far: float = dist[c] + Vector3(d).length() * Interior.TILE
					if far + 2.0 * Interior.TILE > most or far >= float(dist.get(n, INF)):
						continue
					if not dist.has(n):
						open.append(n)
					dist[n] = far
					prev[n] = c
	return {}


## The ways between these rooms and space: {outside cell: the tile inside}. `out`: only
## those you can climb out by now; a hole that is sealed is a wall (Hazards.space_ways).
static func _mouths(s: Node, rooms: Dictionary, out_by := false) -> Dictionary:
	var out := {}
	for k: Vector4i in s.doors:
		if Interior.is_hatch(k) and rooms.has(Vector3i(k.x, k.y, k.z)):
			var c := Vector3i(k.x, k.y, k.z) + Interior.hatch_dir(k)
			if _free(s, c):
				out[c] = Vector3i(k.x, k.y, k.z)
	for h: Vector3i in Interior.severed_tiles(s):
		for d: Vector3i in Interior.FLAT:
			if out_by and rooms.has(h + d) and not (Interior.links(s).has(Doorways.key(h, h + d)) and (Interior.door_blocks(s, h, h + d) or s.breaches.has(h + d))):
				continue
			if not out.has(h) and rooms.has(h + d) and Interior.walkable(s, h + d):
				out[h] = h + d
	return out


static func _free(s: Node, c: Vector3i) -> bool:
	var i: int = s.cell_owner.get(c, -1)
	return i < 0 or Interior.part_severed(s, i)


static func _by_hull(s: Node, c: Vector3i) -> bool:
	for x in [-1, 0, 1]:
		for y in [-1, 0, 1]:
			for z in [-1, 0, 1]:
				if not _free(s, c + Vector3i(x, y, z)):
					return true
	return false


const PRICE := " · a shot near you kills"   # it never stands without it in a fight (vision, 29 Dec)
const STAY := "CUT OFF: stay here until the fight is over"

## Is this tile shot off from every living reactor, and is there a way round outside?
## {} = not cut off; else {"way": find()'s answer, {} = none}.
static func cut(s: Node, from: Vector3i) -> Dictionary:
	if s == null or s.interior == null or not Interior.walkable(s, from) or Interior.severed_tiles(s).is_empty():
		return {}
	var goal = _main(s)
	if goal == null:
		return {}
	var e := find(s, from, goal)
	return {} if e.has("inside") else {"way": e}


## Where the ship is: the rooms at its reactor.
static func _main(s: Node) -> Variant:
	for i in s.types.size():
		if s.hp[i] > 0.0 and not s.ghost[i] and Defs.MODULES.get(s.types[i], {}).has("power_out"):
			for c: Vector3i in s.cells_of(i):
				if Interior.walkable(s, c):
					return c
				for d: Vector3i in Interior.FLAT:
					if Interior.walkable(s, c + d) and Interior.in_reach(s, Interior.tile_center(c + d), i):
						return c + d
	return null


## Does this way in lead to the ship, or back into the room that is cut off?
static func leads_home(s: Node, tile: Vector3i) -> bool:
	return Interior.severed_tiles(s).is_empty() or cut(s, tile).is_empty()


static func metres(way: Dictionary) -> String:
	return Clarity.metres(ceilf(way.metres))


## The line of a seat with nothing left to fire, "" = not cut off or no fight and no way.
static func line(s: Node, seat: String, fight: bool, order := true) -> String:
	var e := cut(s, Interior.seat_tile(s, seat))
	if e.is_empty() or not order:
		return "" if e.is_empty() else "CUT OFF"
	if e.way.is_empty():
		return STAY if fight else ""
	return Keybinds.fmt("CUT OFF: [{man}] stand up, %s round outside" % metres(e.way)) + (PRICE if fight else "")


## Has this room a gun that still fires? Then staying is worth it.
static func gun_left(s: Node, rooms: Dictionary) -> bool:
	for i in s.types.size():
		if s.hp[i] > 0.0 and not s.ghost[i] and Defs.MODULES.get(s.types[i], {}).has("weapon") and str(s.seat_of[i]).begins_with("gun") \
				and rooms.has(Interior.seat_tile(s, s.seat_of[i])) and (i >= s.store_max.size() or s.store_max[i] <= 0.0 or s.store[i] >= 1.0):
			return true
	return false
