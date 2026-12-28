extends RefCounted
## What is left of your own armour, side by side, for the ARMOUR tile of the
## ship bar (specs/own-armour-plan.md). Nose on is how the big ships are
## flown, and there your own stern hides the plates that are being shot.
##
## A side is looked at straight on, as a wall of lines one cell wide. A line
## counts if armour stood on it in front of the first room; it is covered
## while one of those plates still stands. Top and belly are left out: the
## picture is flat, and nose on nobody shoots there.

const Interior := preload("res://scripts/interior/interior.gd")

const FRONT := 0
const WORDS := ["FRONT", "LEFT", "RIGHT", "STERN"]
const DIRS := [Vector3i(0, 0, -1), Vector3i(-1, 0, 0), Vector3i(1, 0, 0), Vector3i(0, 0, 1)]
const NONE := -1.0        # that side never had armour worth the name
const HAS := 0.2          # of its lines behind armour: a side that is armoured
const THIN := 0.5         # less left than that: the edge is drawn thin
const OPEN := 0.25        # fewer lines covered than that: open

static var _of := {}      # ship id -> [parts, the lines of each side]


static func _armour(t: String) -> bool:
	return Defs.family(t) == "armor"


## Per side: [the plates on each line that had armour, all lines].
static func lines(s: Node) -> Array:
	var had: Array = _of.get(s.ship_id, [])
	if not had.is_empty() and had[0] == s.types and had[1] == s.cells:
		return had[2]
	var owner := {}
	for i in s.types.size():
		if s.ghost[i] and not s.part_gone(i):
			continue   # planned, never built
		for c: Vector3i in s.cells_of(i):
			owner[c] = i
	var out := []
	for d: Vector3i in DIRS:
		var deep := {}   # line -> its cells, as [depth, part]
		for c: Vector3i in owner:
			var key := Vector2i(c.x if d.x == 0 else c.z, c.y)
			if not deep.has(key):
				deep[key] = []
			deep[key].append([c.x * d.x + c.z * d.z, owner[c]])
		var walls := []
		for key in deep:
			var row: Array = deep[key]
			row.sort_custom(func(a, b): return a[0] > b[0])
			var plates := []
			for e in row:
				if _armour(s.types[e[1]]):
					if not e[1] in plates:
						plates.append(e[1])
				elif not Interior.is_structure(s.types[e[1]]):
					break
			if not plates.is_empty():
				walls.append(plates)
		out.append([walls, deep.size()])
	_of[s.ship_id] = [s.types.duplicate(), s.cells.duplicate(), out]
	return out


## Per side: [lines still covered, hit points left], both 0..1 of what it had
## whole; NONE twice for a side without armour.
static func left(s: Node) -> Array:
	return lines(s).map(func(w):
		var walls: Array = w[0]
		if walls.size() < w[1] * HAS:
			return [NONE, NONE]
		var stand := 0
		var hp := 0.0
		var full := 0.0
		for plates in walls:
			var here := false
			for i in plates:
				full += s.max_hp[i]
				if not s.ghost[i] and s.hp[i] > 0.0:
					hp += s.hp[i]
					here = true
			stand += 1 if here else 0
		return [float(stand) / walls.size(), hp / maxf(full, 1.0)])


## Which side of the ship looks at that place (never top or belly).
static func side_to(s: Node, p: Vector3) -> int:
	var d: Vector3 = s.global_basis.inverse() * (p - s.global_position)
	if absf(d.x) > absf(d.z):
		return 2 if d.x > 0.0 else 1
	return 3 if d.z > 0.0 else FRONT


static func plates(s: Node) -> Array:
	return range(s.types.size()).filter(func(i): return _armour(s.types[i]) and (not s.ghost[i] or s.part_gone(i)))


static func has(s: Node) -> bool:
	return left(s).any(func(v): return v[0] != NONE)


# --- The tile -------------------------------------------------------------------

## Fills the bar's row: every plate for pointing at, the four sides, which of
## them the target sees, and FRONT OPEN once that one is.
static func fill(g: Dictionary, s: Node, target: Node) -> Dictionary:
	var sides := left(s)
	g.parts = plates(s)
	var hp := 0.0
	var full := 0.0
	for i in g.parts:
		hp += 0.0 if s.ghost[i] else maxf(s.hp[i], 0.0)
		full += s.max_hp[i]
	g.pips = g.parts.map(func(_i): return hp / maxf(full, 1.0))
	g["armour"] = sides
	g["seen"] = side_to(s, target.global_position) if target != null and target.alive else -1
	return g


static func word(g: Dictionary) -> String:
	if g.seen < 0 or not is_open(g.armour[g.seen]):
		return ""
	return WORDS[g.seen] + " OPEN"


static func is_open(v: Array) -> bool:
	return v[0] != NONE and v[0] < OPEN


## For the plate beside the bar when it is pointed at.
static func tip(g: Dictionary) -> Array:
	var out := []
	for k in WORDS.size():
		var v: Array = g.armour[k]
		if v[0] == NONE:
			continue
		var name: String = WORDS[k].capitalize()
		out.append("%s: open, what hits here reaches your rooms" % name if is_open(v) else "%s: %d %% of its armour left" % [name, ceili(v[1] * 100.0)])
	return out


## Your ship from above, nose up, in the row's icon place. A side is a thick
## line while it holds, a thin dashed one when it is worn, and a gap with an X
## when it is open: shape alone says it. The arrowhead outside is the target.
static func draw(ci: CanvasItem, r: Rect2, g: Dictionary) -> void:
	var c := r.get_center()
	var body := r.grow(-9.0)
	var hull := PackedVector2Array([Vector2(c.x, body.position.y - 1.0), Vector2(body.end.x, body.position.y + 4.0), body.end, Vector2(body.position.x, body.end.y), Vector2(body.position.x, body.position.y + 4.0)])
	ci.draw_colored_polygon(hull, Color(0.55, 0.6, 0.68))
	var e := r.grow(-5.0)
	var corners := [[e.position, Vector2(e.end.x, e.position.y)], [Vector2(e.position.x, e.end.y), e.position], [Vector2(e.end.x, e.position.y), e.end], [e.end, Vector2(e.position.x, e.end.y)]]
	for k in corners.size():
		var v: Array = g.armour[k]
		if v[0] == NONE:
			continue
		var a: Vector2 = corners[k][0]
		var b: Vector2 = corners[k][1]
		var along := (b - a).normalized()
		a += along * 2.0
		b -= along * 2.0
		if is_open(v):
			var m := (a + b) * 0.5
			for d in [Vector2(3, 3), Vector2(3, -3)]:
				ci.draw_line(m - d, m + d, Color.BLACK, 4.0)
			for d in [Vector2(3, 3), Vector2(3, -3)]:
				ci.draw_line(m - d, m + d, Color.WHITE, 2.0)
		elif v[1] < THIN:
			ci.draw_dashed_line(a, b, Color.WHITE, 1.5, 3.0)
		else:
			ci.draw_line(a, b, Color.WHITE, 3.5)
	if g.seen >= 0:
		var out := Vector2(DIRS[g.seen].x, DIRS[g.seen].z)
		var tip_ := c + out * (r.size.x * 0.5 - 2.5)
		var wide := Vector2(-out.y, out.x) * 3.5
		ci.draw_colored_polygon(PackedVector2Array([tip_, tip_ + out * 4.0 + wide, tip_ + out * 4.0 - wide]), Color("fffbe8"))
