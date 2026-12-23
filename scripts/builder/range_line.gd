class_name RangeLine
extends RefCounted
## How far the gun in your hand (or under the cursor) shoots, on a line under
## the grid beside the guns this ship already has and the distance most fights
## happen at (vision 23 Dec: for every weapon). A grid of 2 m cells can never
## show 600 m to scale.

const H := 58.0
const SLIM := 21.0
const LEAST := 1000.0                   # metres at the right end, more when a gun reaches further
const FIGHT := Vector2(150.0, 200.0)    # where fights belong (Defs, vision 10 Dec)
const HELD := Color("ffd9a0")
const PALE := Color(0.8, 0.86, 0.95)

static var shown := ""       # what the last frame drew: "full" or "slim" (the builder test reads it)
static var bar := Rect2()    # and where its bar stood


## Metres a part shoots, 0 = it is no gun.
static func reach(t: String) -> float:
	if not DesignLib.is_weapon(t):
		return 0.0
	return float(Defs.WEAPONS.get(Defs.MODULES[t].get("weapon", ""), {}).get("range", 0.0))


## Metres at the right end of the line: 1,000, or the next 250 past the longest reach.
static func full(held: String, types: Array) -> float:
	var far := reach(held)
	for t: String in types:
		far = maxf(far, reach(t))
	return right_end(far)


static func right_end(far: float) -> float:
	return maxf(LEAST, ceilf(far / 250.0) * 250.0)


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
	var x0 := box.position.x + 12.0
	var end_m := full(held, types)
	var k := (box.size.x - 40.0) / end_m
	var axis := box.end.y - 17.0
	c.draw_rect(Rect2(x0 + FIGHT.x * k, box.position.y + 2, (FIGHT.y - FIGHT.x) * k, axis - box.position.y - 2), Color(PALE, 0.16))
	c.draw_line(Vector2(x0, axis), Vector2(x0 + end_m * k, axis), Color(PALE, 0.7), 1.0)
	for m in range(0, int(end_m) + 1, 250 if end_m <= 1500.0 else 500):
		var s: String = "%d m" % m
		var w := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		c.draw_line(Vector2(x0 + m * k, axis - 3), Vector2(x0 + m * k, axis + 3), Color(PALE, 0.7), 1.0)
		c.draw_string(font, Vector2(clampf(x0 + m * k - w * 0.5, x0 - 6.0, box.end.x - w - 4.0), axis + 13), s, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(PALE, 0.8))
	# The gun in question: a thick bar with its name and number.
	var far := reach(held)
	var end := x0 + far * k
	shown = "full"
	bar = Rect2(x0, box.position.y + 6, end - x0, 11)
	c.draw_rect(bar, HELD)
	var say := "%s  %d m" % [DesignLib._plain(held), roundi(far)]
	var sw := font.get_string_size(say, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
	if end + 6.0 + sw < box.end.x - 4.0:
		c.draw_string(font, Vector2(end + 6.0, box.position.y + 16), say, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, HELD)
	else:   # no room behind it: dark on the bar
		c.draw_string(font, Vector2(end - sw - 6.0, box.position.y + 16), say, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.05, 0.06, 0.09))
	# Marks of the other guns; neighbours whose names would touch share one.
	var y := axis - 6.0
	var free := _name(c, font, "most fights", x0 + (FIGHT.x + FIGHT.y) * 0.5 * k, y, box.position.x + 4.0, box.end.x, Color(PALE, 0.85)) + 10.0
	var last := []   # [names, first x, last x]
	var groups := []
	for o in others(types, held):
		var x: float = x0 + float(o[1]) * k
		c.draw_colored_polygon(PackedVector2Array([Vector2(x, axis), Vector2(x - 4, axis - 6), Vector2(x + 4, axis - 6)]), Color.WHITE)
		var w := font.get_string_size(o[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		if not last.is_empty() and x - w * 0.5 < (last[1] + last[2]) * 0.5 + font.get_string_size(_label(last[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x * 0.5 + 8.0:
			last[0].append(o[0])
			last[2] = x
		else:
			last = [[o[0]], x, x]
			groups.append(last)
	for g in groups:
		_name(c, font, _label(g[0]), (g[1] + g[2]) * 0.5, y - 3.0, free, box.end.x, Color.WHITE)


static func _label(names: Array) -> String:
	return ", ".join(PackedStringArray(names)) if names.size() <= 2 else "%s and %d more" % [names[0], names.size() - 1]


## The same in one row, for when the cursor's card needs the strip: bar, number,
## marks and the pale band where most fights are. Its foot is at y.
static func draw_slim(c: Control, held: String, types: Array, y: float) -> void:
	var font := ThemeDB.fallback_font
	var box := Rect2(8, y - SLIM, c.size.x - 16, SLIM)
	c.draw_rect(box, Color(0.02, 0.03, 0.05, 0.94))
	var x0 := box.position.x + 8.0
	var end_m := full(held, types)
	var k := (box.size.x - 16.0) / end_m
	var end := x0 + reach(held) * k
	c.draw_rect(Rect2(x0 + FIGHT.x * k, box.position.y, (FIGHT.y - FIGHT.x) * k, SLIM), Color(PALE, 0.22))
	c.draw_line(Vector2(x0, box.end.y - 5), Vector2(x0 + end_m * k, box.end.y - 5), Color(PALE, 0.6), 1.0)
	shown = "slim"
	bar = Rect2(x0, box.end.y - 9, end - x0, 4)
	c.draw_rect(bar, HELD)
	for o in others(types, held):
		var x: float = x0 + float(o[1]) * k
		c.draw_colored_polygon(PackedVector2Array([Vector2(x, box.end.y - 1), Vector2(x - 3, box.end.y - 7), Vector2(x + 3, box.end.y - 7)]), Color.WHITE)
	var say := "%s  %d m" % [DesignLib._plain(held), roundi(reach(held))]
	_name(c, font, say, end, box.position.y + 10.0, x0 + FIGHT.y * k + 4.0, box.end.x, HELD)


## Writes s centred on x, kept between from and to. Returns where it ends.
static func _name(c: Control, font: Font, s: String, x: float, y: float, from: float, to: float, col: Color) -> float:
	var w := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
	var at := clampf(x - w * 0.5, from, to - w - 4.0)
	c.draw_string(font, Vector2(at, y), s, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, col)
	return at + w
