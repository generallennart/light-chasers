extends Control
## F1 help, visual (G 2026-12-08 18:24): "work more with images and visuals,
## not just text in the middle of the screen. Put it toward the edges, more
## clear, all about what you're currently manning."
## Draws over the game: key caps with small pictograms in two edge columns,
## only for your current job (pilot free / pilot locked / gunner / walking /
## boarding), plus callouts pointing at the screen parts that matter.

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


func _role() -> String:
	var me: Dictionary = controller.my()
	if me.get("walk", 0) != 0:
		var s = arena.ships.get(me.walk)
		return "board" if s and s.team != me.get("team", -1) else "walk"
	var seat: String = me.get("seat", "")
	if seat == "":
		return "none"
	if seat == "helm":
		return "pilot_lock" if controller.pilot_locked() else "pilot"
	return "gunner"


## [keys, label, pictogram] per job. Left column = moving, right = doing.
func _entries(role: String) -> Array:
	var cols := _entries_base(role)
	# Matches with a shipyard: its key, found again any time (cold run 4).
	if arena and arena.get("economy") != null and role in ["pilot", "walk"] and cols[1] is Array:
		cols[1].append(["Y", "SHIPYARD: print your saved ships, join a ship", "pod"])
	return cols


func _entries_base(role: String) -> Array:
	var sx: String = controller._strafe_keys()
	match role:
		"pilot":
			return [[
				["MOUSE", "steer: the ship turns where you point", "mouse"],
				["W S", "faster / slower", "updown"],
				["A D", "turn left / right", "turn"],
				["Q E", "climb / dive", "climb"],
				[sx, "slide sideways (FREE ROLL: roll)", "slide"],
				["U", "FREE ROLL: loops and rolls, no auto-level", "roll"],
			], [
				["RMB", "LOCK ON the enemy you point at", "lock"],
				["T", "next enemy", "next"],
				["LMB", "fire the pilot's guns (VOLLEY READY)", "fire"],
				["hold LMB", "keep firing: each volley as soon as it is ready", "fire"],
				["P", "choose what stays on", "cp"],
				[Keybinds.label("man"), "stand up and walk inside", "walk"],
			]]
		"pilot_lock":
			return [[
				["A D", "circle it by hand", "orbit"],
				["Q E", "go over / under it", "climb"],
				["W S", "closer / farther", "range"],
				["MOUSE", "turn your ship freely", "mouse"],
				[sx, "roll", "roll"],
			], [
				["H", "which SIDE faces it (nose, sides, top, belly)", "side"],
				["R", "nose back at it", "side"],
				["LMB", "fire the pilot's guns", "fire"],
				["RMB", "let go of the lock", "lock"],
			]]
		"gunner":
			return [[
				["MOUSE", "point at a PART in the target window", "mouse"],
				["WHEEL", "zoom the target window", "zoom"],
				["MMB", "drag: look around the enemy", "turnview"],
				["T", "next enemy", "next"],
			], [
				["LMB", "fire a VOLLEY at that part", "fire"],
				["RMB", "mark that part for the whole crew", "lock"],
				["hold LMB", "keep firing: each volley as soon as it is ready", "fire"],
				[Keybinds.label("man"), "stand up: walk to another station, repair, carry power", "walk"],
			]]
		"walk":
			return [[
				["W A S D", "walk", "walk"],
				["MOUSE", "look around", "mouse"],
				[Keybinds.label("man"), "MAN the station you stand at", "seat"],
				[Keybinds.fmt("{ladder_up} / {ladder_down}"), "ladder up / hatch down", "walk"],
			], [
				[Keybinds.label("use"), "USE: take / plug in a battery, take an extinguisher", "pod"],
				["HOLD " + Keybinds.label("fix").to_upper(), "FIX: fire, then breach, then broken part", "repair"],
				[Keybinds.label("use"), "at a door: open / close it", "door"],
				[Keybinds.label("use"), "in the pod room: fire the boarding pod where you look", "pod"],
				["LMB", "pistol", "fire"],
			]]
		"board":
			return [[
				["W A S D", "walk", "walk"],
				["MOUSE", "look around", "mouse"],
			], [
				["HOLD " + Keybinds.label("fix").to_upper(), "break the part or the door", "repair"],
				[Keybinds.label("use"), "take their Core out of the vault", "pod"],
				["LMB", "shoot their crew", "fire"],
			]]
	return [[], []]


const TITLES := {"pilot": "YOU FLY THE SHIP", "pilot_lock": "YOU FLY THE SHIP  -  LOCKED ON",
	"gunner": "YOU RUN THE GUNS", "walk": "YOU ARE INSIDE YOUR SHIP", "board": "YOU ARE BOARDING", "none": "HELP"}


const COL_W := 380.0
const ROW_H := 54.0
const HEAD_H := 48.0
const FOOT := 28.0        # the options strip along the bottom
const CALL_W := 300.0     # a callout's words wrap at this width
const CALL_FS := 15

## What the last frame drew: name -> rect (guards and stills).
var laid := {}
var _calls_for := ""      # the layout the callouts were placed for


func _draw() -> void:
	var vs := get_viewport_rect().size
	var role := _role()
	var cols := _entries(role)
	var spots := _spots(role)
	var show := {}
	for k: String in spots:
		show[k] = spots[k][0]
	if role in ["walk", "board"] and controller.walk_hud:
		show["title"] = controller.walk_hud.title_plate
	_dim(vs, show.values())
	# The picture sheet for this job (vision 19 Dec: sheets open from F1).
	var gc := GlanceSheet.course_by_id(GlanceSheet.id_for(controller))
	var line := "" if gc.is_empty() else "ENTER   %s AT A GLANCE: pictures of all of it" % str(gc.get("title", ""))
	var plate := Vector2.ZERO if line == "" else Vector2(_font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x + 28.0, 34.0)
	var calls := {}
	for k: String in spots:
		calls[k] = [spots[k][1], _call_size(spots[k][2])]
	var key := str([vs, cols[0].size(), cols[1].size(), show, plate, calls])
	if key != _calls_for:
		_calls_for = key
		laid = layout(vs, cols[0].size(), cols[1].size(), show, plate, calls)
	_column(cols[0], laid.left, false, TITLES.get(role, "HELP"))
	_column(cols[1], laid.right, true, "F1 or Esc closes this help")
	for k: String in spots:
		if laid.has("call " + k):
			_callout(laid["call " + k], spots[k][1], spots[k][2])
	if line != "":
		var r: Rect2 = laid.plate
		draw_rect(r, PANEL)
		draw_rect(r, Color(ACCENT, 0.6), false, 1.5)
		_text(Vector2(r.get_center().x, r.position.y + 23.0), line, 16, ACCENT, true)
	# Options strip at the very bottom.
	var opt := "F2 view: %s    F3 damage fx    F4 trails    F5 incoming    F6 panel size    F8 globe    F9 globe north-up" % \
		Clarity.VIEW_NAMES[Clarity.view].get_slice(":", 0)
	_text(Vector2(vs.x / 2.0, vs.y - 8), opt, 13, Color(1, 1, 1, 0.65), true)


## The parts of the screen the help talks about: name -> [its rect, the point
## the line goes to, the words].
func _spots(role: String) -> Dictionary:
	var out := {}
	var sv = controller._split
	if role in ["pilot", "pilot_lock", "gunner"] and sv and sv.visible and sv._holders.size() > 1 and sv._holders[1].visible:
		var r: Rect2 = sv._rects[1]
		out["window"] = [r, Vector2(r.position.x + 14.0, r.get_center().y), "YOUR TARGET up close. Click its title to make it the crew's target." if role != "gunner" else
			"YOUR TARGET up close: point at a part, click to fire at it."]
	var bar: Control = controller.get("ship_bar")
	if bar and bar.visible:
		var r := Rect2(bar.position, bar.size)
		out["bar"] = [r, Vector2(r.end.x - 4.0, r.position.y + 14.0), "YOUR SHIP: who is aboard and every system. Trouble gets a bright frame. Hold TAB and point at one for details."]
	var g: Control = controller._globe
	if g and g.visible:
		var r := Rect2(g.position, g.size)
		out["globe"] = [r, Vector2(r.end.x - 10.0, r.get_center().y), "SENSOR GLOBE: you in the middle, everyone around you. F8 size."]
	return out


## Where everything of the help stands (QA of the yellow sheet, 23 Dec: at
## 1280x720 its boxes lay on each other and on what they explain). The two
## columns stand along the bottom, the left one beside the ship bar; what is
## shown stays free; every callout takes the free place nearest to its point,
## or none.
static func layout(vs: Vector2, n_left: int, n_right: int, show: Dictionary, plate: Vector2, calls: Dictionary) -> Dictionary:
	var out := {}
	var foot := vs.y - FOOT
	var x0 := 24.0
	if show.has("bar"):
		x0 = (show.bar as Rect2).end.x + 12.0
	var w := minf(COL_W, (vs.x - 24.0 - x0 - 12.0) / 2.0)
	for side in [["left", n_left], ["right", n_right]]:
		var h: float = side[1] * ROW_H + HEAD_H
		var r := Rect2(x0 if side[0] == "left" else vs.x - 24.0 - w, foot - h, w, h)
		# Lower rows rather than a cut window: down to 40 px a row.
		for b: Rect2 in show.values():
			if b.intersects(r) and b.end.y < foot:
				r.position.y = maxf(r.position.y, minf(b.end.y + 8.0, foot - (side[1] * 40.0 + HEAD_H)))
				r.size.y = foot - r.position.y
		out[side[0]] = r
	var taken: Array[Rect2] = [out.left, out.right]
	for b: Rect2 in show.values():
		taken.append(b)
	if plate.x > 0.0:
		var lo := 8.0
		var hi := vs.x - 8.0
		for b: Rect2 in show.values():
			if b.position.y < 60.0 and b.get_center().x < vs.x / 2.0:
				lo = maxf(lo, b.end.x + 8.0)
			elif b.position.y < 60.0:
				hi = minf(hi, b.position.x - 8.0)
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


func _column(items: Array, box: Rect2, right: bool, title: String) -> void:
	draw_rect(box, PANEL)
	draw_rect(box, Color(1, 1, 1, 0.12), false, 1.0)
	draw_string(_font, box.position + Vector2(14.0, 26.0), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 18 if not right else 13,
		ACCENT if not right else Color(1, 1, 1, 0.6))
	var row_h := (box.size.y - HEAD_H) / maxf(items.size(), 1.0)
	for k in items.size():
		var it: Array = items[k]
		var at := box.position + Vector2(0.0, 44.0 + k * row_h + (row_h - ROW_H) / 2.0)
		_pictogram(it[2], at + Vector2(30.0, ROW_H / 2.0 - 2.0))
		var kw := _keycap(at + Vector2(58.0, 12.0), it[0])
		_wrap(at + Vector2(58.0 + kw + 10.0, 26.0), it[1], box.size.x - (58.0 + kw + 22.0), 15)


func _keycap(at: Vector2, k: String) -> float:
	var fs := 14
	var tw := _font.get_string_size(k, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var r := Rect2(at, Vector2(maxf(30.0, tw + 16.0), 28.0))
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
func _wrap(at: Vector2, s: String, w: float, fs: int) -> void:
	var ls := _lines(s, w, fs)
	for k in ls.size():
		draw_string(_font, at + Vector2(0.0, 6.0 + (k - (ls.size() - 1) / 2.0) * 17.0), ls[k], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, 0.92))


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
	draw_rect(box, Color(PANEL, 0.95))
	draw_rect(box, Color(ACCENT, 0.7), false, 1.5)
	var ls := _lines(words, CALL_W, CALL_FS)
	for k in ls.size():
		draw_string(_font, box.position + Vector2(8.0, 19.0 + k * 17.0), ls[k], HORIZONTAL_ALIGNMENT_LEFT, -1, CALL_FS, Color(1, 1, 1, 0.92))


func _text(pos: Vector2, s: String, size: int, col: Color, center: bool) -> void:
	var w := _font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var at := pos - Vector2(w / 2.0 if center else 0.0, 0)
	draw_string_outline(_font, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 6, Color(0, 0, 0, 0.85))
	draw_string(_font, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)
