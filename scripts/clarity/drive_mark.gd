class_name DriveMark
## An enemy jumps out: may the screen tell you to hit its jump drive? Only while a shot
## from where you are meets the drive (vision, 29 Dec: on a ship that backs off nose on
## the ring stood on a drive behind the hull). Same line and same words as COVERED and
## DEEP in the target window.

const EVERY := 0.25   # s between two looks
const HOLD := 0.5     # s another answer must last before the screen follows: gaps sweep by as ships turn

const FREE := "HIT THE JUMP DRIVE"
const COVERED := "DRIVE COVERED: move and it is free"

static var _kept := {}   # enemy ship -> [my ship, the words, other words, since, next look]


## The working jump drives of a ship. A hit on any of them stops its jump.
static func drives(t: Node) -> Array:
	return range(t.types.size()).filter(func(i): return t.hp[i] > 0.0 and not t.ghost[i] and float(Defs.MODULES.get(t.types[i], {}).get("jump", 0)) > 0.0)


## Does a shot from there meet part i first?
static func meets(t: Node, i: int, from: Vector3) -> bool:
	var at: Vector3 = t.global_transform * t.cell_pos(i)
	var d := (at - from).normalized()
	return t.raycast_module(at - d * (t.radius * 2.0 + 3.0), at + d * 0.4 * t.CELL) == i


## The farthest any whole gun of this ship shoots, m.
static func reach(s: Node) -> float:
	var out := 0.0
	for i in s.types.size():
		if s.hp[i] > 0.0 and not s.ghost[i] and Defs.MODULES[s.types[i]].has("weapon"):
			out = maxf(out, Defs.part_reach(s.types[i]))
	return out


## What is true this moment, "" = nothing to tell (no drive, or no gun reaches so far).
static func now(s: Node, t: Node) -> String:
	var on := drives(t)
	if on.is_empty() or s.global_position.distance_to(t.global_position) - t.radius > reach(s):
		return ""
	if on.any(func(i): return meets(t, i, s.global_position)):
		return FREE
	var deep := ""
	for i: int in on:
		var said := DeepWords.words(PartDepth.cover(t, i, s.global_position))
		if said == "":
			return COVERED
		deep = "DRIVE " + said if deep == "" or not said.contains("every") else deep
	return deep


## The same, steady enough to read.
static func words(s: Node, t: Node, time := Time.get_ticks_msec() / 1000.0) -> String:
	var k: Array = _kept.get(t.ship_id, [])
	if k.is_empty() or k[0] != s.ship_id or time - float(k[4]) > 1.0 or time < float(k[4]) - EVERY:
		var first := now(s, t)
		_kept[t.ship_id] = [s.ship_id, first, first, time, time + EVERY]
		return first
	if time >= float(k[4]):
		k[4] = time + EVERY
		var w := now(s, t)
		if w != k[2]:
			k[2] = w
			k[3] = time
		if k[2] != k[1] and time - float(k[3]) >= HOLD:
			k[1] = k[2]
	return k[1]


## The quiet form: a thin dashed white ring, as the dashed box round a covered part.
static func quiet(ci: CanvasItem, p: Vector2, r: float) -> void:
	for n in 8:
		ci.draw_arc(p, r, TAU * n / 8.0, TAU * (n + 0.55) / 8.0, 6, Color(0, 0, 0, 0.6), 4.0)
		ci.draw_arc(p, r, TAU * n / 8.0, TAU * (n + 0.55) / 8.0, 6, Color(1, 1, 1, 0.8), 1.5)
