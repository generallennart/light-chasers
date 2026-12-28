class_name RangeLine
extends RefCounted
## How far the gun in your hand (or under the cursor) shoots, on a line under
## the grid beside the guns this ship already has and the distance most fights
## happen at (vision 23 Dec: for every weapon). A grid of 2 m cells can never
## show 600 m to scale.

const H := 58.0
const SLIM := 21.0
const FULL := 1000.0                    # metres at the right end
const FIGHT := Vector2(150.0, 200.0)    # where fights belong (Defs, vision 10 Dec)
const HELD := Color("ffd9a0")
const PALE := Color(0.8, 0.86, 0.95)


## Metres a part shoots, 0 = it is no gun.
static func reach(t: String) -> float:
	var bay := str(Defs.MODULES.get(t, {}).get("bay", ""))
	if bay == "fight":
		return OutDrones.REACH
	if bay == "guard":
		return Defs.MODULES[t].pd_range
	if not DesignLib.is_weapon(t):
		return 0.0
	return float(Defs.WEAPONS.get(Defs.MODULES[t].get("weapon", ""), {}).get("range", 0.0))


## The ship's other kinds of guns, nearest first: [[name, metres], ...].
## Guns that reach equally far share one mark.
static func others(types: Array, held: String) -> Array:
	var at := {}
	for t: String in types:
		var r := reach(t)
		if t != held and r > 0.0:
			var names: Array = at.get_or_add(r, [])
			if not DesignLib._plain(t) in names:
				names.append(DesignLib._plain(t))
	var out := []
	var keys := at.keys()
	keys.sort()
	for r in keys:
		out.append([", ".join(PackedStringArray(at[r])), r])
	return out


## Draws it along the bottom of c.
static func draw(c: Control, held: String, types: Array) -> void:
	var font := ThemeDB.fallback_font
	var box := Rect2(4, c.size.y - H - 4, c.size.x - 8, H)
	c.draw_rect(box, Color(0.02, 0.03, 0.05, 0.93))
	c.draw_rect(box, Color(0.45, 0.65, 1.0, 0.35), false, 1.0)
	if held == "halberd":   # its cut has a size worth seeing: a picture beside the line
		_draw_cut(c, Rect2(box.end.x - CUT_W, box.position.y, CUT_W, H))
		box.size.x -= CUT_W
	var x0 := box.position.x + 12.0
	var k := (box.size.x - 40.0) / FULL
	var axis := box.end.y - 17.0
	c.draw_rect(Rect2(x0 + FIGHT.x * k, box.position.y + 2, (FIGHT.y - FIGHT.x) * k, axis - box.position.y - 2), Color(PALE, 0.16))
	c.draw_line(Vector2(x0, axis), Vector2(x0 + FULL * k, axis), Color(PALE, 0.7), 1.0)
	for m in [0, 250, 500, 750, 1000]:
		var s := Items.num(m) + " m"
		var w := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		c.draw_line(Vector2(x0 + m * k, axis - 3), Vector2(x0 + m * k, axis + 3), Color(PALE, 0.7), 1.0)
		c.draw_string(font, Vector2(clampf(x0 + m * k - w * 0.5, x0 - 6.0, box.end.x - w - 4.0), axis + 13), s, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(PALE, 0.8))
	# The gun in question: a thick bar with its name and number.
	var far := reach(held)
	var end := x0 + minf(far, FULL) * k
	c.draw_rect(Rect2(x0, box.position.y + 6, end - x0, 11), HELD)
	var say := _say(held)
	var sw := font.get_string_size(say, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
	if end + 6.0 + sw < box.end.x - 4.0:
		c.draw_string(font, Vector2(end + 6.0, box.position.y + 16), say, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, HELD)
	else:   # no room behind it: dark on the bar
		c.draw_string(font, Vector2(end - sw - 6.0, box.position.y + 16), say, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.05, 0.06, 0.09))
	# Marks of the other guns; neighbours whose names would touch share one.
	var y := axis - 6.0
	var free := _name(c, font, "most fights", x0 + (FIGHT.x + FIGHT.y) * 0.5 * k, y, box.position.x + 4.0, box.end.x, Color(PALE, 0.85)) + 10.0
	var marks := []
	for o in others(types, held):
		var x: float = x0 + minf(o[1], FULL) * k
		c.draw_colored_polygon(PackedVector2Array([Vector2(x, axis), Vector2(x - 4, axis - 6), Vector2(x + 4, axis - 6)]), Color.WHITE)
		marks.append([o[0], x])
	for l in place(font, marks, free, box.end.x - 4.0):
		c.draw_string(font, Vector2(l[1], y - 3.0), l[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color.WHITE)


const APART := 10.0


## Where the names of the marks go: [[words, left x, right x], ...], left to
## right, each as near to its mark as it can be and none touching the next.
## marks = [[name, x], ...] from left to right.
static func place(font: Font, marks: Array, from: float, to: float) -> Array:
	var groups := []   # [names, first x, last x]
	for m in marks:
		var w := _wide(font, m[0])
		if not groups.is_empty():
			var g: Array = groups[-1]
			if m[1] - w * 0.5 < (g[1] + g[2]) * 0.5 + _wide(font, _label(g[0])) * 0.5 + APART:
				g[0].append(m[0])
				g[2] = m[1]
				continue
		groups.append([[m[0]], m[1], m[1]])
	while true:
		var out := []
		var free := from
		for g in groups:
			var w := _wide(font, _label(g[0]))
			var at := maxf(free, (g[1] + g[2]) * 0.5 - w * 0.5)
			out.append([_label(g[0]), at, at + w])
			free = at + w + APART
		# Too far right: push back to the left as far as there is room.
		var end := to
		for i in range(out.size() - 1, -1, -1):
			var over: float = out[i][2] - end
			if over > 0.0:
				out[i][1] -= over
				out[i][2] -= over
			end = out[i][1] - APART
		if out.is_empty() or out[0][1] >= from - 0.5 or groups.size() == 1:
			return out
		var g: Array = groups.pop_back()   # no room for all: the last two share one
		groups[-1][0].append_array(g[0])
		groups[-1][2] = g[2]
	return []


static func _wide(font: Font, s: String) -> float:
	return font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x


## The words at the bar: what a drone does at its end is part of the number.
static func _say(held: String) -> String:
	return "%s  %s m%s" % [DesignLib._plain(held), Items.num(roundf(reach(held))), {"drones_fight": ", then it turns back", "drones_guard": " round it"}.get(held, "")]


const CUT_W := 176.0
const CUT_ON := "Ranger"


## How many cells one Halberd stroke crosses.
static func cut_cells() -> float:
	return Defs.HALBERD_SWEEP / DesignLib.CELL_M


## A ship of ours from the side and the stroke across it, to its scale
## (vision 24 Dec). Never on the player's own plan: that reads as your ship cut.
static func _draw_cut(c: Control, r: Rect2) -> void:
	var font := ThemeDB.fallback_font
	c.draw_line(r.position + Vector2(0, 6), Vector2(r.position.x, r.end.y - 6), Color(0.45, 0.65, 1.0, 0.35), 1.0)
	var side := {}
	var lo := Vector2i(1 << 20, 1 << 20)
	var hi := -lo
	for e in DesignLib.get_design(CUT_ON).cells:
		for q in DesignLib.covered(e):
			var at := Vector2i(q.z, -q.y)
			side[at] = true
			lo = Vector2i(mini(lo.x, at.x), mini(lo.y, at.y))
			hi = Vector2i(maxi(hi.x, at.x), maxi(hi.y, at.y))
	var n := hi - lo + Vector2i.ONE
	var px := minf(floorf((r.size.x - 24.0) / n.x), floorf(28.0 / n.y))
	var o := Vector2(r.position.x + (r.size.x - n.x * px) * 0.5, r.position.y + 6.0 + (28.0 - n.y * px) * 0.5)
	for at: Vector2i in side:
		c.draw_rect(Rect2(o + Vector2(at - lo) * px, Vector2(px - 1.0, px - 1.0)), Color(0.55, 0.6, 0.68, 0.75))
	var mid := Vector2(o.x + n.x * px * 0.5, o.y + (0.5 - lo.y) * px)   # through the crew deck
	var half := cut_cells() * px * 0.5
	for w in [[7.0, 0.35], [2.5, 1.0]]:
		c.draw_line(mid - Vector2(half, 0), mid + Vector2(half, 0), Color(HELD, w[1]), w[0])
	for s in [-1.0, 1.0]:
		c.draw_line(mid + Vector2(half * s, -7), mid + Vector2(half * s, 7), HELD, 1.5)
	var say := "cuts %d m, %d cells across" % [roundi(Defs.HALBERD_SWEEP), roundi(cut_cells())]
	var sw := font.get_string_size(say, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
	c.draw_string(font, Vector2(r.get_center().x - sw * 0.5, r.end.y - 7.0), say, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, HELD)


static func _label(names: Array) -> String:
	return ", ".join(PackedStringArray(names)) if names.size() <= 2 else "%s and %d more" % [names[0], names.size() - 1]


## The same in one row, for when the cursor's card needs the strip: bar, number,
## marks and the pale band where most fights are. Its foot is at y.
static func draw_slim(c: Control, held: String, types: Array, y: float) -> void:
	var font := ThemeDB.fallback_font
	var box := Rect2(8, y - SLIM, c.size.x - 16, SLIM)
	c.draw_rect(box, Color(0.02, 0.03, 0.05, 0.94))
	var x0 := box.position.x + 8.0
	var k := (box.size.x - 16.0) / FULL
	var end := x0 + minf(reach(held), FULL) * k
	c.draw_rect(Rect2(x0 + FIGHT.x * k, box.position.y, (FIGHT.y - FIGHT.x) * k, SLIM), Color(PALE, 0.22))
	c.draw_line(Vector2(x0, box.end.y - 5), Vector2(x0 + FULL * k, box.end.y - 5), Color(PALE, 0.6), 1.0)
	c.draw_rect(Rect2(x0, box.end.y - 9, end - x0, 4), HELD)
	for o in others(types, held):
		var x: float = x0 + minf(o[1], FULL) * k
		c.draw_colored_polygon(PackedVector2Array([Vector2(x, box.end.y - 1), Vector2(x - 3, box.end.y - 7), Vector2(x + 3, box.end.y - 7)]), Color.WHITE)
	var say := _say(held)
	_name(c, font, say, end, box.position.y + 10.0, x0 + FIGHT.y * k + 4.0, box.end.x, HELD)


## Writes s centred on x, kept between from and to. Returns where it ends.
static func _name(c: Control, font: Font, s: String, x: float, y: float, from: float, to: float, col: Color) -> float:
	var w := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
	var at := clampf(x - w * 0.5, from, to - w - 4.0)
	c.draw_string(font, Vector2(at, y), s, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, col)
	return at + w
