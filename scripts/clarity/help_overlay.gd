extends Control
## F1 help, visual (G 2026-12-08 18:24): "work more with images and visuals,
## not just text in the middle of the screen. Put it toward the edges, more
## clear, all about what you're currently manning."
## Draws over the game: key caps with small pictograms in two edge columns,
## only for your current job (pilot free / pilot locked / gunner / walking /
## boarding, outside, dead ...), plus callouts pointing at the screen parts that matter.

var controller: Node
var arena: Node
var _font: Font

const KEY_COL := Color("dfe8f5")
const ACCENT := Clarity.ACT
const PANEL := Color(0.02, 0.04, 0.08, 0.94)


func _ready() -> void:
	_font = ThemeDB.fallback_font
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func _process(_delta: float) -> void:
	visible = controller._show_help
	if visible:
		queue_redraw()
	else:
		_low_for = ""


const COL_NARROW := 380.0   # beside the gunner's big window, or where a wide column would lie on what it explains
static var _wide := true
const COL_W := 456.0       # wide rows are low rows: the goal and the callouts need the room above them
const ROW_H := 54.0
const HEAD_H := 48.0
const HEAD_R := 30.0      # the right column has only one small line on top
const ROW_MIN := 35.0
const LINE_H := 17.0
const ASIDE := 14.0       # air beside the weapon bar
const TOP_ROOM := 212.0   # the plate and the callouts stand above the columns
const FOOT := 12.0
const CALL_W := 268.0     # a callout's words wrap at this width
const CALL_FS := 15
const WARN_W := 480.0

## What the last frame drew: name -> rect (guards and stills).
var laid := {}
var rows := {}            # "left" / "right" -> the rect of each row's words, from top to bottom
var _calls_for := ""      # the layout the callouts were placed for
var _low := Rect2()       # the weapon bar and the key rows under it, at their largest since the help opened
var _lows: Array[Rect2] = []   # its pieces
var _low_for := ""


func _draw() -> void:
	var vs := get_viewport_rect().size
	var role := KeyWords.role(controller)
	var cols := KeyWords.lines(role, controller)
	if _low_for != role + str(vs):   # it only grows while one reads: nothing hops about
		_low_for = role + str(vs)
		_low = Rect2()
		_lows.clear()
	var spots := _spots(role)
	var show := {}
	for k: String in spots:
		show[k] = spots[k][0]
	if role in ["walk", "board"] and controller.walk_hud:
		show["title"] = controller.walk_hud.title_plate
	var lit := show.duplicate()
	lit.erase("low")
	_dim(vs, lit.values() + _lows)
	# The picture sheet for this job (vision 19 Dec: sheets open from F1).
	var gc := GlanceSheet.course_by_id(GlanceSheet.id_for(controller))
	var plate := Vector2(WARN_W, 34.0)   # what is about to hurt you takes this place (PageWarn)
	var least := 0.0
	# In a galaxy match how it is won is read first, over everything (vision, 29 Dec).
	var goal: Array = []
	var me: Dictionary = controller.my()
	if arena_rules() != null and Objectives.told(arena_rules(), int(me.get("team", -1))):
		var room := top_room(vs, show)
		goal = _lines(Objectives.WIN, minf(room.y - room.x, 1000.0) - 28.0, GOAL_FS)
		var wide := 0.0
		for l: String in goal:
			wide = maxf(wide, _font.get_string_size(l, HORIZONTAL_ALIGNMENT_LEFT, -1, GOAL_FS).x)
		plate = Vector2(maxf(plate.x, wide + 28.0), goal.size() * 23.0 + 12.0)
		least = wide + 28.0
	said_goal = "\n".join(goal)
	var calls := {}
	for k: String in spots:
		if spots[k][2] != "":
			calls[k] = [spots[k][1], _call_size(spots[k][2])]
	var w := col_w(vs, show)
	var needs := [_needs(cols[0], w), _needs(cols[1], w - ASIDE)]
	var key := str([_lows, vs, needs, show, plate, least, calls])
	if key != _calls_for:
		_calls_for = key
		for wide: bool in [true, false]:
			_wide = wide
			w = col_w(vs, show)
			needs = [_needs(cols[0], w), _needs(cols[1], w - ASIDE)]
			laid = layout(vs, cols[0].size(), cols[1].size(), show, plate, calls, _lows, least, needs.map(_sum))
			if not show.values().any(func(b: Rect2) -> bool: return b.intersects(laid.left) or b.intersects(laid.right)):
				break
		_calls_for = str([_lows, vs, needs, show, plate, least, calls])
	_column(cols[0], laid.left, false, KeyWords.ROLES[role], not gc.is_empty())
	_column(cols[1], laid.right, true, "F1 or Esc closes this help")
	for k: String in spots:
		if calls.has(k) and laid.has("call " + k):
			_callout(laid["call " + k], spots[k][1], spots[k][2])
	PageWarn.page(Rect2(Vector2.ZERO, vs), PageWarn.top(vs))
	if not goal.is_empty() and not PageWarn.on():
		var g := Rect2(laid.plate.position, Vector2(laid.plate.size.x, goal.size() * 23.0 + 12.0))
		MenuLook.ground(self, g, 0.94)
		for k in goal.size():
			_text(Vector2(g.get_center().x, g.position.y + 24.0 + k * 23.0), goal[k], GOAL_FS, Color.WHITE, true)


const GOAL_FS := 18
var said_goal := ""       # guard: how a match is won, as the page says it now


func arena_rules() -> Node:
	return controller.arena.get("match_rules")


## [left, right] free at the top between what stands there (the globe, the target window).
static func top_room(vs: Vector2, show: Dictionary) -> Vector2:
	var out := Vector2(8.0, vs.x - 8.0)
	for b: Rect2 in show.values():
		if b.position.y < 60.0 and b.get_center().x < vs.x / 2.0:
			out.x = maxf(out.x, b.end.x + 8.0)
		elif b.position.y < 60.0:
			out.y = minf(out.y, b.position.x - 8.0)
	return out


func arena_ship() -> Node:
	return controller.arena.ships.get(controller.my().get("ship", 0))


## The parts of the screen the help talks about: name -> [its rect, the point
## the line goes to, the words].
func _spots(role: String) -> Dictionary:
	var out := {}
	var sv = controller._split
	if role in ["pilot", "pilot_lock", "gunner", "window"] and sv and sv.visible and sv._holders.size() > 1 and sv._holders[1].visible:
		var r: Rect2 = sv._rects[1]
		r.size.y = minf(r.size.y, get_viewport_rect().size.y * 0.63)   # the gunner's goes down to the edge: the help stands under the ship in it
		out["window"] = [r, Vector2(r.position.x + 14.0, r.get_center().y), "YOUR TARGET up close. Click its title to make it the crew's target." if role != "window" else
			"YOUR TARGET up close: RIGHT CLICK marks a part, your shots go to it."]
	var bar: Control = controller.get("ship_bar")
	if bar and bar.visible:
		var r := Rect2(bar.position, bar.size)
		out["bar"] = [r, Vector2(r.end.x - 4.0, r.position.y + 14.0), ("YOUR SHIP" if role != "command" else "YOUR BASE" if FieldPost.is_post(arena_ship()) else "YOUR OUTPOST") + ": who is aboard and every system. Trouble gets a bright frame. Hold TAB and point at one for details."]
	var g: Control = controller._globe
	if g and g.visible:
		var r := Rect2(g.position, g.size)
		out["globe"] = [r, Vector2(r.end.x - 10.0, r.get_center().y), "SENSOR GLOBE: you in the middle, everyone around you."]
	_grow_low(out.bar[0].end.x if out.has("bar") else 0.0)
	if _low.has_area():
		out["low"] = [_low, Vector2(_low.get_center().x, _low.position.y), ""]   # it says itself what it is
	return out


## What the match writes low in the middle: the weapon bar, the key rows, the
## respawn plate. The help leaves it in the light and stands above it.
func _grow_low(from_x: float) -> void:
	var vs := get_viewport_rect().size
	var blocks: Array[Rect2] = Clarity.extra_blocks().duplicate()
	var guns: Control = controller.get("_volley_bar")
	if guns != null and guns.visible and guns.shows and not Clarity.walking:
		blocks.append(Rect2(guns.global_position + Vector2(-6.0, -20.0), Vector2(guns.size.x + 12.0, 24.0 + guns.under_tiles())))
	if role_dead() and controller.respawn_picker.open:
		blocks.append(controller.respawn_picker.pick_rect(vs, controller.respawn_picker.rows.size()))
	for b: Rect2 in blocks:
		var mid := b.get_center()
		if b.position.y > vs.y * 0.7 and b.position.x >= from_x and b.size.x < vs.x * 0.75 and absf(mid.x - vs.x / 2.0) < vs.x * 0.2 and b.end.y <= vs.y + 2.0:
			_low = b if not _low.has_area() else _low.merge(b)
			var same := range(_lows.size()).filter(func(i: int) -> bool: return absf(_lows[i].get_center().y - mid.y) < 14.0)
			if same.is_empty():
				_lows.append(b)
			else:
				_lows[same[0]] = _lows[same[0]].merge(b)


func role_dead() -> bool:
	return _low_for.begins_with("dead") and controller.respawn_picker != null


## How wide one column is.
static func col_w(vs: Vector2, show: Dictionary) -> float:
	var x0 := (show.bar as Rect2).end.x + 12.0 if show.has("bar") else 24.0
	return minf(COL_W if _wide else COL_NARROW, (vs.x - 24.0 - x0 - 12.0) / 2.0)


static func _sum(a: Array) -> float:
	return a.reduce(func(t: float, v: float) -> float: return t + v, 0.0)


## The least height of every row: a sentence of three lines needs more than a
## word (29 Dec: the rows were all alike, how to leave a fight lay on its neighbours).
func _needs(items: Array, w: float) -> Array:
	return items.map(func(it: Array) -> float: return maxf(ROW_MIN, _lines(it[1], _words_w(it, w), 15).size() * LINE_H + 6.0))


## The room a row's words have beside its key cap.
func _words_w(it: Array, w: float) -> float:
	return w - (58.0 + (_cap_w(it[0]) if it[0] != "" else -10.0) + 22.0)


func _cap_w(k: String) -> float:
	return maxf(30.0, _font.get_string_size(k, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x + 16.0)


## Where everything of the help stands (QA of the yellow sheet, 23 Dec: at
## 1280x720 its boxes lay on each other and on what they explain). The two
## columns stand along the bottom, the left one beside the ship bar, above what
## the match writes low in the middle; what is
## shown stays free; every callout takes the free place nearest to its point,
## or none.
static func layout(vs: Vector2, n_left: int, n_right: int, show: Dictionary, plate: Vector2, calls: Dictionary, lows: Array[Rect2] = [], least_plate := 0.0, needs := []) -> Dictionary:
	var out := {}
	var foot := vs.y - FOOT
	var x0 := 24.0
	if show.has("bar"):
		x0 = (show.bar as Rect2).end.x + 12.0
	var w := col_w(vs, show)
	for side in [["left", n_left], ["right", n_right]]:
		var head: float = HEAD_H if side[0] == "left" else HEAD_R
		var x: float = x0 if side[0] == "left" else vs.x - 24.0 - w
		# Both columns end level above what stands low in the middle; beside the
		# gunner's big window, or without room for that, only above what is under them.
		var feet := [foot, foot]
		if show.has("low") and (show.low as Rect2).position.x < x + w and (show.low as Rect2).end.x > x - 120.0:
			feet[0] = minf(foot, (show.low as Rect2).position.y - 10.0)
		for b: Rect2 in lows:
			if b.position.x < x + w + 8.0 and b.end.x > x + ASIDE - 6.0:
				feet[1] = minf(feet[1], b.position.y - 10.0)
		var r := Rect2()
		for foot_here: float in feet if not lows.is_empty() else [feet[0]]:
			# Lower rows rather than no room for the words above it, or a cut window.
			var least: float = (side[1] * ROW_MIN if needs.is_empty() else needs[0 if side[0] == "left" else 1]) + head
			var h: float = clampf(foot_here - TOP_ROOM, least, maxf(least, side[1] * ROW_H + head))
			var aside := ASIDE if side[0] == "right" and foot_here > feet[0] else 0.0
			r = Rect2(x + aside, foot_here - h, w - aside, h)
			for b: Rect2 in show.values():
				if b.intersects(r) and b.end.y < foot_here:
					r.position.y = maxf(r.position.y, minf(b.end.y + 8.0, foot_here - least))
					r.size.y = foot_here - r.position.y
			if not show.values().any(func(b: Rect2) -> bool: return b.intersects(r)):
				break
		out[side[0]] = r
	var taken: Array[Rect2] = [out.left, out.right]
	for b: Rect2 in show.values():
		taken.append(b)
	if plate.x > 0.0:
		var room := top_room(vs, show)
		var lo := room.x
		var hi := room.y
		if least_plate > 0.0:
			plate.x = clampf(hi - lo, minf(least_plate, plate.x), plate.x)
		var px := clampf(vs.x / 2.0 - plate.x / 2.0, lo, maxf(lo, hi - plate.x))
		var py := 14.0
		if lo + plate.x > hi:   # no room beside a long title: under it
			px = clampf(vs.x / 2.0 - plate.x / 2.0, 8.0, maxf(8.0, vs.x - 8.0 - plate.x))
			for b: Rect2 in show.values():
				if b.position.y < 60.0 and b.intersects(Rect2(px, 0, plate.x, py + plate.y)):
					py = maxf(py, b.end.y + 8.0)
		out["plate"] = Rect2(Vector2(px, py), plate)
		taken.append(out.plate)
	for k: String in calls:
		var at: Vector2 = calls[k][0]
		var sz: Vector2 = calls[k][1]
		var best := INF
		var pick := Rect2()
		for ix in int((vs.x - sz.x) / 12.0):
			for iy in int((foot - sz.y) / 12.0):
				var r := Rect2(Vector2(6.0 + ix * 12.0, 6.0 + iy * 12.0), sz)
				var d := at.distance_to(at.clamp(r.position, r.end))
				if d < 22.0 or d >= best or taken.any(func(o: Rect2) -> bool: return o.grow(5.0).intersects(r)):
					continue
				best = d
				pick = r
		if best < 260.0:
			out["call " + k] = pick
			taken.append(pick)
	return out


## The game goes dark behind the help, except for the parts it points at.
func _dim(vs: Vector2, holes: Array) -> void:
	var xs := [0.0, vs.x]
	var ys := [0.0, vs.y]
	for h: Rect2 in holes:
		xs.append_array([clampf(h.position.x, 0.0, vs.x), clampf(h.end.x, 0.0, vs.x)])
		ys.append_array([clampf(h.position.y, 0.0, vs.y), clampf(h.end.y, 0.0, vs.y)])
	xs.sort()
	ys.sort()
	for i in xs.size() - 1:
		for j in ys.size() - 1:
			var r := Rect2(xs[i], ys[j], xs[i + 1] - xs[i], ys[j + 1] - ys[j])
			if r.has_area() and not holes.any(func(h: Rect2) -> bool: return h.has_point(r.get_center())):
				draw_rect(r, Color(0, 0, 0, 0.72))


func _column(items: Array, box: Rect2, right: bool, title: String, sheet := false) -> void:
	MenuLook.ground(self, box, 0.94)
	# The picture sheet of this job stands beside its name: ENTER opens it.
	var tfs := 18
	if sheet:
		var words := _font.get_string_size("in pictures", HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
		var x := box.end.x - 14.0 - words - 8.0 - _cap_w("ENTER")
		_keycap(Vector2(x, box.position.y + 7.0), "ENTER")
		draw_string(_font, Vector2(box.end.x - 14.0 - words, box.position.y + 26.0), "in pictures", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1, 1, 1, 0.92))
		while tfs > 12 and box.position.x + 14.0 + MenuLook.face(700).get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, tfs).x > x - 12.0:
			tfs -= 1
	draw_string(_font if right else MenuLook.face(700), box.position + Vector2(14.0, 20.0 if right else 26.0), title, HORIZONTAL_ALIGNMENT_LEFT, -1, tfs if not right else 13,
		ACCENT if not right else Color(1, 1, 1, 0.6))
	var head := HEAD_R if right else HEAD_H
	var needs := _needs(items, box.size.x)
	var spare := (box.size.y - head - _sum(needs)) / maxf(items.size(), 1.0)
	var y := head - 4.0
	var said: Array[Rect2] = []
	for k in items.size():
		var it: Array = items[k]
		var row_h: float = needs[k] + spare
		var at := box.position + Vector2(0.0, y + (row_h - ROW_H) / 2.0)
		y += row_h
		_pictogram(it[2], at + Vector2(30.0, ROW_H / 2.0 - 2.0))
		var kw := _keycap(at + Vector2(58.0, 12.0), it[0]) if it[0] != "" else -10.0
		said.append(_wrap(at + Vector2(58.0 + kw + 10.0, 26.0), it[1], _words_w(it, box.size.x), 15))
	rows["right" if right else "left"] = said


func _keycap(at: Vector2, k: String) -> float:
	var fs := 14
	var tw := _font.get_string_size(k, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var r := Rect2(at, Vector2(_cap_w(k), 28.0))
	draw_rect(r, Color(0.1, 0.13, 0.2))
	draw_rect(r, KEY_COL, false, 1.5)
	draw_line(r.position + Vector2(2, r.size.y + 1.5), r.end + Vector2(-2, 1.5), Color(KEY_COL, 0.5), 2.5)
	Clarity.key_string(self, _font, at + Vector2((r.size.x - tw) / 2.0, 19), k, fs, KEY_COL)
	return r.size.x


func _lines(s: String, w: float, fs: int) -> PackedStringArray:
	var out := PackedStringArray([""])
	for wd in s.split(" "):
		var tryl := (out[-1] + " " + wd).strip_edges()
		if out[-1] != "" and _font.get_string_size(tryl, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > w:
			out.append(wd)
		else:
			out[-1] = tryl
	return out


## Words beside a key cap: one line level with it, two or three around it.
## Gives back where they stand.
func _wrap(at: Vector2, s: String, w: float, fs: int) -> Rect2:
	var ls := _lines(s, w, fs)
	for k in ls.size():
		draw_string(_font, at + Vector2(0.0, 6.0 + (k - (ls.size() - 1) / 2.0) * LINE_H), ls[k], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, 0.92))
	return Rect2(at.x, at.y - ls.size() * LINE_H / 2.0, w, ls.size() * LINE_H)


## Little drawings, about 36 px, so a glance says what the key does.
func _pictogram(kind: String, c: Vector2) -> void:
	var col := Color(0.6, 0.82, 1.0)
	match kind:
		"mouse":
			draw_rect(Rect2(c + Vector2(-8, -12), Vector2(16, 24)), col, false, 2.0)
			draw_line(c + Vector2(0, -12), c + Vector2(0, -3), col, 2.0)
			draw_line(c + Vector2(-8, -3), c + Vector2(8, -3), col, 2.0)
		"updown":
			_arrow(c + Vector2(0, 2), Vector2(0, -1), col)
			_arrow(c + Vector2(0, 6), Vector2(0, 1), col)
		"climb":
			_ship(c, col)
			_arrow(c + Vector2(10, -4), Vector2(0, -1), ACCENT)
			_arrow(c + Vector2(10, 4), Vector2(0, 1), ACCENT)
		"turn":
			draw_arc(c, 11, PI * 1.1, PI * 1.9, 12, col, 2.0)
			_arrow(c + Vector2(10, -6), Vector2(0.6, 0.8), col)
		"slide":
			_ship(c, col)
			_arrow(c + Vector2(-13, 0), Vector2(-1, 0), ACCENT)
			_arrow(c + Vector2(13, 0), Vector2(1, 0), ACCENT)
		"roll":
			_ship(c, col)
			draw_arc(c, 14, -PI * 0.8, -PI * 0.2, 12, ACCENT, 2.0)
		"orbit":
			draw_circle(c, 3.5, Color("ff4a1c"))
			draw_arc(c, 13, 0, TAU * 0.8, 24, col, 2.0)
			_arrow(c + Vector2(13, -2), Vector2(0, -1), col)
		"range":
			draw_circle(c + Vector2(12, 0), 3.5, Color("ff4a1c"))
			_arrow(c + Vector2(-2, 0), Vector2(1, 0), col)
			_arrow(c + Vector2(-8, 0), Vector2(-1, 0), col)
		"lock", "next":
			var r := 11.0
			for sx in [-1, 1]:
				for sy in [-1, 1]:
					var p := c + Vector2(sx * r, sy * r)
					draw_line(p, p - Vector2(sx * 5, 0), ACCENT, 2.0)
					draw_line(p, p - Vector2(0, sy * 5), ACCENT, 2.0)
			draw_circle(c, 3.0, Color("ff4a1c"))
			if kind == "next":
				_arrow(c + Vector2(14, 10), Vector2(1, 0), col)
		"fire":
			for k in 8:
				var a := TAU * k / 8.0
				draw_line(c + Vector2(cos(a), sin(a)) * 4.0, c + Vector2(cos(a), sin(a)) * 12.0, Color("fffbe8"), 2.0)
		"boost":
			_ship(c + Vector2(0, -3), col)
			for k in 3:
				draw_line(c + Vector2(-6 + k * 6, 7), c + Vector2(-6 + k * 6, 13), ACCENT, 2.0)
		"jump":
			draw_arc(c, 11, 0, TAU, 24, col, 2.0)
			_arrow(c + Vector2(-1, 0), Vector2(1, 0), ACCENT)
		"place":   # a pin on a map
			draw_colored_polygon(PackedVector2Array([c + Vector2(-7, 0), c + Vector2(7, 0), c + Vector2(0, 13)]), col)
			draw_circle(c + Vector2(0, -4), 8.0, col)
			draw_circle(c + Vector2(0, -4), 3.0, Color(PANEL, 1.0))
		"map":
			var at := [Vector2(-10, 6), Vector2(-2, -8), Vector2(9, 2)]
			for k in 2:
				draw_line(c + at[k], c + at[k + 1], col, 1.5)
			for p: Vector2 in at:
				draw_circle(c + p, 4.0, col)
		"air":
			draw_rect(Rect2(c + Vector2(-6, -8), Vector2(12, 20)), col, false, 2.0)
			draw_rect(Rect2(c + Vector2(-3, 3), Vector2(6, 6)), ACCENT)
			draw_line(c + Vector2(0, -8), c + Vector2(0, -13), col, 2.0)
		"cp":
			for k in 3:
				var cr := Rect2(c + Vector2(-12 + k * 9, -6), Vector2(7, 12))
				if k < 2:
					draw_rect(cr, col, false, 1.5)
				else:
					draw_rect(cr, Color(0.4, 0.42, 0.48))
		"walk", "seat":
			draw_circle(c + Vector2(0, -8), 4.0, col)
			draw_line(c + Vector2(0, -4), c + Vector2(0, 6), col, 2.0)
			draw_line(c + Vector2(0, 6), c + Vector2(-5, 13), col, 2.0)
			draw_line(c + Vector2(0, 6), c + Vector2(5, 13), col, 2.0)
			if kind == "seat":
				draw_rect(Rect2(c + Vector2(4, 2), Vector2(9, 4)), ACCENT)
		"repair":
			draw_line(c + Vector2(-9, 9), c + Vector2(6, -6), col, 3.0)
			draw_arc(c + Vector2(8, -8), 5.0, 0, TAU * 0.75, 10, col, 2.0)
		"battery":
			draw_rect(Rect2(c + Vector2(-7, -9), Vector2(14, 20)), col, false, 2.0)
			draw_rect(Rect2(c + Vector2(-3, -13), Vector2(6, 4)), col)
			draw_rect(Rect2(c + Vector2(-4, 1), Vector2(8, 7)), ACCENT)
		"door":
			draw_rect(Rect2(c + Vector2(-12, -12), Vector2(9, 24)), col)
			draw_rect(Rect2(c + Vector2(3, -12), Vector2(9, 24)), col)
		"pod":
			draw_colored_polygon(PackedVector2Array([c + Vector2(14, 0), c + Vector2(-8, -7), c + Vector2(-8, 7)]), col)
		"side":
			_ship(c, col)
			draw_line(c + Vector2(-12, -6), c + Vector2(-12, 6), ACCENT, 3.0)
		"zoom":
			draw_arc(c + Vector2(-3, -3), 8, 0, TAU, 16, col, 2.0)
			draw_line(c + Vector2(3, 3), c + Vector2(11, 11), col, 3.0)
		"turnview":
			draw_arc(c, 11, 0, PI * 1.5, 16, col, 2.0)
			_arrow(c + Vector2(0, -11), Vector2(1, 0), col)


func _ship(c: Vector2, col: Color) -> void:
	draw_colored_polygon(PackedVector2Array([c + Vector2(0, -10), c + Vector2(7, 8), c + Vector2(-7, 8)]), col)


func _arrow(at: Vector2, dir: Vector2, col: Color) -> void:
	var o := dir.orthogonal()
	draw_line(at - dir * 6.0, at + dir * 4.0, col, 2.0)
	draw_colored_polygon(PackedVector2Array([at + dir * 8.0, at + dir * 2.0 + o * 4.0, at + dir * 2.0 - o * 4.0]), col)


func _call_size(words: String) -> Vector2:
	var one := _font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, CALL_FS).x
	return Vector2(minf(one, CALL_W) + 16.0, _lines(words, CALL_W, CALL_FS).size() * 17.0 + 14.0)


## A line from the box to the part it explains, and the words in the box.
func _callout(box: Rect2, point: Vector2, words: String) -> void:
	draw_line(point.clamp(box.position, box.end), point, Color(0, 0, 0, 0.8), 5.0)
	draw_line(point.clamp(box.position, box.end), point, ACCENT, 2.0)
	draw_circle(point, 5.5, Color(0, 0, 0, 0.8))
	draw_circle(point, 4.0, ACCENT)
	MenuLook.ground(self, box, 0.96)
	var ls := _lines(words, CALL_W, CALL_FS)
	for k in ls.size():
		draw_string(_font, box.position + Vector2(8.0, 19.0 + k * 17.0), ls[k], HORIZONTAL_ALIGNMENT_LEFT, -1, CALL_FS, Color(1, 1, 1, 0.92))


func _text(pos: Vector2, s: String, size: int, col: Color, center: bool) -> void:
	var w := _font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var at := pos - Vector2(w / 2.0 if center else 0.0, 0)
	draw_string_outline(_font, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 6, Color(0, 0, 0, 0.85))
	draw_string(_font, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)
