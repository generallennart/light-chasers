class_name ArrayView
extends RefCounted
## The beam array on the builder's grid, drawn as ONE thing (vision 23 Dec):
## light runs from every emitter to the muzzle, a plate says what it does, the
## cursor card says what the next click changes. All numbers and the question
## "which pieces belong together" come from BeamArray, like in the match.

const HUE := {"emitter": Color("ffd98a"), "prism": Color("bfe6f7"), "aperture": Color("ff8fa3")}
const LIGHT := Color("fff4c8")
const SAY := Color("ffe9a8")
const TAB := "Beam array"
const KIT := "array_kit"   # the fourth tile: five normal parts in one click
const KIT_PARTS := [["aperture", Vector3i(0, 0, 0)], ["prism", Vector3i(0, 0, 1)], ["prism", Vector3i(0, 0, 2)],
	["emitter", Vector3i(-1, 0, 2)], ["emitter", Vector3i(1, 0, 2)]]

var b: Node                # the ship builder
var kit := false           # the ready-made array is in the hand
var _plates: Array = []    # [Rect2, line 1, line 2] of this frame


func _init(builder: Node) -> void:
	b = builder


# --- The words --------------------------------------------------------------

static func damage(v: float) -> String:
	return "%d damage/s" % roundi(v)


static func hot(e: int, p: int) -> String:
	return "overheats after %d s" % roundi(BeamArray.secs(e, p))


## Every built piece as an entry for BeamArray.read.
func _list(gone := {}) -> Array:
	var out := []
	for a: Vector3i in b.cells:
		var e: Array = b.cells[a]
		if e[0] in BeamArray.PIECES and not e[4] and not gone.has(a):
			out.append([e[0], a.x, a.y, a.z, e[1], e[2], e[3], false])
	return out


static func _cell(c: Array) -> Vector3i:
	return Vector3i(c[1], c[2], c[3])


## What the held piece would change, as rows for the cursor card
## [text, colour, size, mark]. spots = where the click puts it (with mirror).
func change(tool: String, spots: Array) -> Array:
	var gone := {}
	for s in spots:
		gone[s[0]] = true
	var before_l := _list()
	var after_l := _list(gone)
	var held := after_l.size()
	for s in spots:
		after_l.append([tool, s[0].x, s[0].y, s[0].z, b.seat, s[1], 0, false])
	var before := BeamArray.read(before_l)
	var after := BeamArray.read(after_l)
	for ar in after.arrays:
		if not held in ar.chain:
			continue
		if ar.e == 0:
			return [["Can't fire yet: put an emitter beside it.", b.WARN, 13, ""]]
		var was := {}
		for br in before.arrays:
			if _cell(before_l[br.muzzle]) == _cell(after_l[ar.muzzle]):
				was = br
		if tool == "prism" and held in ar.idle or not was.is_empty() and was.e == ar.e and was.p == ar.p and tool == "prism":
			return [["This prism adds nothing: no more prisms than emitters.", b.WARN, 13, ""]]
		if was.is_empty() or was.e == 0:
			return [["Beam array: " + damage(BeamArray.dps(ar.e, ar.p)), SAY, 15, ""], [hot(ar.e, ar.p)[0].to_upper() + hot(ar.e, ar.p).substr(1), Color(1, 1, 1, 0.92), 13, ""]]
		if was.e == ar.e and was.p == ar.p:
			return []   # a swap that changes nothing
		return [["%d → %s" % [roundi(BeamArray.dps(was.e, was.p)), damage(BeamArray.dps(ar.e, ar.p))], SAY, 15, ""],
			["Overheats after %d → %d s" % [roundi(BeamArray.secs(was.e, was.p)), roundi(BeamArray.secs(ar.e, ar.p))], Color(1, 1, 1, 0.92), 13, ""]]
	if after.arrays.is_empty():
		return [["It needs a Beam muzzle to fire.", b.WARN, 13, ""]]
	return [["Not joined: put it beside another piece of the array.", b.WARN, 13, ""]]


## What the piece under the cursor belongs to.
func about(a: Vector3i) -> Array:
	var l := _list()
	var r := BeamArray.read(l)
	for i in l.size():
		if _cell(l[i]) != a:
			continue
		for ar in r.arrays:
			if i in ar.chain:
				if ar.e == 0:
					return []   # the check's own line says it
				return [["Beam array: " + damage(BeamArray.dps(ar.e, ar.p)), SAY, 15, ""], [hot(ar.e, ar.p)[0].to_upper() + hot(ar.e, ar.p).substr(1), Color(1, 1, 1, 0.92), 13, ""]]
	return []


# --- The grid ----------------------------------------------------------------

func _hover_piece() -> bool:
	return b._hover_ok and b._owner.has(b._hover) and b.cells[b._owner[b._hover]][0] in BeamArray.PIECES


func _holding() -> bool:
	return not b.door_mode and not b._hand_empty and (kit or b.tool in BeamArray.PIECES)


## Light and plates only while you work on an array; else the grid stays calm.
func on() -> bool:
	return b.view_axis == 0 and not b.door_mode and (_holding() or _hover_piece() or b._categories()[b._cat][0] == TAB)


## The pieces on this deck. Drawn in the calm view too: their symbols are how
## you find them.
func draw() -> void:
	_plates.clear()
	var list := _list()
	if list.is_empty():
		return
	var ed: Control = b._ed
	var cs: float = b._ed_cs
	var bright := on()
	var held := list.size()
	if bright and _holding() and not kit and b._hover_ok and b._on_badge < 0 and b._held_why(b._hover) == "":
		# The light of the array as it would be after the click.
		var gone := {}
		var spots: Array = b._sym(b._hover, Vector3i.ONE, b.facing if b._faces(b.tool) else "")
		for s in spots:
			gone[s[0]] = true
		list = _list(gone)
		held = list.size()
		for s in spots:
			list.append([b.tool, s[0].x, s[0].y, s[0].z, b.seat, s[1], 0, false])
	var r := BeamArray.read(list)
	var dead := {}
	for i in r.loose:
		dead[i] = true
	for ar in r.arrays:
		for i in ar.idle:
			dead[i] = true
		if ar.e == 0:
			for i in ar.chain:
				dead[i] = true
	if bright:
		for i in list.size():
			if i >= held or list[i][2] != b.layer:
				continue
			var q: Rect2 = b._cell_rect(_cell(list[i])).grow(-1.5)
			var hue: Color = HUE[list[i][0]]
			ed.draw_rect(q, Color(0.03, 0.045, 0.08, 0.92))
			ed.draw_rect(q, Color(hue, 0.08 if dead.has(i) else 0.24))
			if dead.has(i):
				b._dashed_rect(q, Color(hue, 0.6))
			else:
				ed.draw_rect(q, hue, false, 2.0)
		for ar in r.arrays:
			_light(list, ar)
	for i in list.size():
		if i >= held or list[i][2] != b.layer:
			continue
		var c: Array = list[i]
		var q: Rect2 = b._cell_rect(_cell(c))
		var d3: Vector3 = DesignLib.gun_dir_of(c) if c[0] == "aperture" else Vector3.FORWARD
		# The muzzle makes room for the chip that says who fires it.
		symbol(ed, q.get_center() + (Vector2(3, 3) if c[0] == "aperture" else Vector2.ZERO), cs * (0.28 if bright else 0.26), c[0], Color(Color.WHITE if bright and c[0] == "aperture" else HUE[c[0]], 0.55 if bright and dead.has(i) else 1.0), Vector2(d3.x, d3.z), bright)
		if c[0] == "aperture":
			_seat_chip(q, c[4])
	if not bright:
		return
	for ar in r.arrays:
		if ar.e == 0 or list[ar.muzzle][2] != b.layer:
			continue
		var say := []
		for i in range(held, list.size()):   # with a piece in the hand: what the click changes
			if i in ar.chain:
				say = change(b.tool, [[_cell(list[i]), ""]] if list.size() == held + 1 else b._sym(b._hover, Vector3i.ONE, "")).map(func(row): return row[0])
				break
		if say.size() != 2:
			say = [damage(BeamArray.dps(ar.e, ar.p)), hot(ar.e, ar.p)[0].to_upper() + hot(ar.e, ar.p).substr(1)]
		_lay_plate(list, ar, str(say[0]).trim_prefix("Beam array: "), say[1])


## The numbers already stand at the array: the card need not repeat them.
func told() -> bool:
	return not _plates.is_empty()


func _seat_chip(q: Rect2, seat: String) -> void:
	var ed: Control = b._ed
	var sc: Color = b.SEAT_COLORS.get(seat, Color.WHITE)
	var at := q.position + Vector2(9, 9)
	ed.draw_circle(at, 8.0, Color(0.02, 0.03, 0.05, 0.95))
	ed.draw_arc(at, 8.0, 0, TAU, 16, sc, 1.5)
	ed.draw_string(ThemeDB.fallback_font, at + Vector2(-3.5, 4.5), b.SEAT_DIGIT.get(seat, "?"), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, sc)


## From every source to the muzzle, each stretch once. A stretch to another
## deck ends in a ring.
func _light(list: Array, ar: Dictionary) -> void:
	var ed: Control = b._ed
	var cs: float = b._ed_cs
	if ar.e == 0:
		return
	var done := {}
	var lines := []
	for i in ar.chain:
		if list[i][0] == "aperture" or i in ar.idle:
			continue
		var k: int = i
		while k >= 0 and ar.back[k] >= 0 and not done.has(k):
			done[k] = true
			var p := _cell(list[k])
			var q := _cell(list[ar.back[k]])
			if p.y == b.layer and q.y == b.layer:
				lines.append([b._cell_rect(p).get_center(), b._cell_rect(q).get_center()])
			elif p.y == b.layer or q.y == b.layer:
				ed.draw_arc(b._cell_rect(p).get_center(), cs * 0.42, 0, TAU, 24, LIGHT, 2.0)
			k = ar.back[k]
	for w in [[cs * 0.34, 0.28], [maxf(3.0, cs * 0.13), 1.0]]:
		for l in lines:
			ed.draw_line(l[0], l[1], Color(LIGHT, w[1]), w[0])


## Sun = source, open triangle = prism, arrow = muzzle, turned the way it
## fires. Dark behind, so a line of light under it never blurs the shape.
static func symbol(ci: CanvasItem, c: Vector2, r: float, kind: String, col: Color, dir := Vector2.UP, backed := false) -> void:
	var w := maxf(1.5, r * 0.2)
	var dark := Color(0.03, 0.045, 0.08, 0.95 * col.a)
	match kind:
		"emitter":
			if backed:
				ci.draw_circle(c, r * 0.62, dark)
			ci.draw_circle(c, r * 0.42, col)
			for k in 8:
				var v := Vector2.from_angle(k * PI / 4.0)
				ci.draw_line(c + v * r * 0.62, c + v * r, col, w)
		"prism":
			var t := PackedVector2Array([c + Vector2(0, -0.92) * r, c + Vector2(1.0, 0.8) * r, c + Vector2(-1.0, 0.8) * r])
			if backed:
				ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -0.92) * r, c + Vector2(1.0, 0.8) * r, c + Vector2(-1.0, 0.8) * r]), dark)
			t.append(t[0])
			t.append(t[1])
			ci.draw_polyline(t, col, w * 1.2)
		"aperture":
			if dir.length() < 0.1:   # straight up or down: a ring
				ci.draw_arc(c, r * 0.6, 0, TAU, 24, col, w)
				ci.draw_circle(c, r * 0.2, col)
				return
			var f := dir.normalized()
			var s := Vector2(-f.y, f.x)
			for k in [-0.72, 0.72]:
				ci.draw_line(c + s * r * k - f * r * 0.95, c + s * r * k + f * r * 0.1, Color(HUE.aperture, col.a), w)
			ci.draw_line(c - f * r * 0.85, c + f * r * 0.5, col, w)
			ci.draw_colored_polygon(PackedVector2Array([c + f * r, c + f * r * 0.3 + s * r * 0.5, c + f * r * 0.3 - s * r * 0.5]), col)


## Beside the array on free grid; no free spot: no plate (the card says it).
func _lay_plate(list: Array, ar: Dictionary, one: String, two: String) -> void:
	var font := ThemeDB.fallback_font
	var size := Vector2(maxf(font.get_string_size(one, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x, font.get_string_size(two, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x) + 16.0, 58.0)
	var box := Rect2()
	for i in ar.chain:
		if list[i][2] == b.layer:
			var q: Rect2 = b._cell_rect(_cell(list[i]))
			box = q if box.size == Vector2.ZERO else box.merge(q)
	var solid: Array[Rect2] = [b._front_rect().grow(4.0), Rect2(0, b._ed.size.y - 66.0, b._ed.size.x, 66.0), Rect2(0, 0, b._ed.size.x, b._hover_y() + 2.0),
		Rect2(b._ed.size.x - 76.0, 6, 70, 28)]
	for p in _plates:
		solid.append(p[0].grow(4.0))
	if b._hover_ok and not b._hand_empty and not b.door_mode:   # never under what you hold
		if kit:
			solid.append(kit_rect(b._hover))
		else:
			var sz := DesignLib.footprint(b.tool, b.rot)
			for k in b._sym(b._hover, sz, ""):
				solid.append(b._cell_rect(k[0], sz))
	for q: Vector3i in b._owner:
		if q.y == b.layer:
			solid.append(b._cell_rect(q))
	# Beside it; else under or over it; across the ship only when nothing else is free.
	for across in [false, true]:
		for dx in [14.0, 50.0, 90.0]:
			for at: Vector2 in [Vector2(box.position.x - dx - size.x, box.position.y), Vector2(box.end.x + dx, box.position.y),
					Vector2(box.position.x - dx - size.x, box.end.y - size.y), Vector2(box.end.x + dx, box.end.y - size.y),
					Vector2(box.get_center().x - size.x * 0.5, box.end.y + dx), Vector2(box.get_center().x - size.x * 0.5, box.position.y - dx - size.y)]:
				var r := Rect2(at, size)
				if at.x < 4.0 or r.end.x > b._ed.size.x - 4.0 or at.y < 4.0 or solid.any(func(o): return o.intersects(r)):
					continue
				var ends := _lead(r, box)
				var way := Rect2(ends[0], Vector2.ZERO).expand(ends[1]).grow(1.0)
				var over: int = b._owner.keys().filter(func(q): return q.y == b.layer and b._cell_rect(q).grow(-2.0).intersects(way)).size()
				if over > (1 if not across else 1 << 20):   # one row of grey skin is fine
					continue
				_plates.append([r, one, two, ends])
				return


## The line from a plate to its array.
static func _lead(r: Rect2, box: Rect2) -> Array:
	if r.end.x < box.position.x or r.position.x > box.end.x:
		var left := r.end.x < box.position.x
		var y := clampf(r.get_center().y, box.position.y + 6.0, box.end.y - 6.0)
		return [Vector2(r.end.x if left else r.position.x, y), Vector2(box.position.x if left else box.end.x, y)]
	var under := r.position.y > box.end.y
	var x := clampf(r.get_center().x, box.position.x + 6.0, box.end.x - 6.0)
	return [Vector2(x, r.position.y if under else r.end.y), Vector2(x, box.end.y if under else box.position.y)]


## Room the plates take, for the marks and tags drawn after them.
func plate_rects() -> Array[Rect2]:
	var out: Array[Rect2] = []
	for p in _plates:
		out.append(p[0])
	return out


func draw_plates() -> void:
	var ed: Control = b._ed
	var font := ThemeDB.fallback_font
	for p in _plates:
		var r: Rect2 = p[0]
		ed.draw_line(p[3][0], p[3][1], Color(SAY, 0.7), 1.5)
		ed.draw_rect(r, Color(0.02, 0.03, 0.05, 0.94))
		ed.draw_rect(r, SAY, false, 1.5)
		ed.draw_string(font, r.position + Vector2(8, 15), "BEAM ARRAY", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.75, 0.82, 0.92))
		ed.draw_string(font, r.position + Vector2(8, 33), p[1], HORIZONTAL_ALIGNMENT_LEFT, -1, 16, SAY)
		ed.draw_string(font, r.position + Vector2(8, 50), p[2], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1, 1, 1, 0.92))


# --- The ready-made array ------------------------------------------------------

## Why it can't go here ("" when it can). It replaces nothing but grey skin.
func kit_why(p: Vector3i) -> String:
	for k in KIT_PARTS:
		var at: Vector3i = p + k[1]
		if not b._in_bounds(at):
			return "X  off the building area"
		if b._owner.has(at) and not b._auto.has(b._owner[at]):
			return "X  %s is in the way: it needs 5 free cells" % b._pname(b.cells[b._owner[at]][0])
	return ""


func kit_rect(p: Vector3i) -> Rect2:
	return b._cell_rect(p + Vector3i(-1, 0, 0), Vector3i(3, 1, 3))


func kit_touches(p: Vector3i) -> bool:
	return KIT_PARTS.any(func(k): return b._touches_ship(p + k[1], Vector3i.ONE))


static func kit_value() -> int:
	var n := 0
	for k in KIT_PARTS:
		n += DesignLib.part_value(k[0])
	return n


func kit_card() -> String:
	var cp := 0
	for k in KIT_PARTS:
		cp += int(Defs.MODULES[k[0]].get("cp", 0))
	return "[b]Ready-made array[/b]\n[color=#9aa6b8]5 cells   value %d   %d CP[/color]\n[color=#f0e442]%s, %s.[/color]\nA muzzle, 2 prisms and 2 emitters, put down in one click. They stay five normal parts." % [
		kit_value(), cp, damage(BeamArray.dps(2, 2)), hot(2, 2)]


func kit_draw(p: Vector3i) -> void:
	var ed: Control = b._ed
	var why := kit_why(p)
	var hc: Color = b.BAD_COLOR if why != "" else (b.OK_COLOR if kit_touches(p) else b.WARN)
	for k in KIT_PARTS:
		var r: Rect2 = b._cell_rect(p + k[1])
		ed.draw_rect(r, Color(0.03, 0.045, 0.08, 0.7))
		ed.draw_rect(r, Color(hc, 0.22))
		ed.draw_rect(r, hc, false, 2.0)
		symbol(ed, r.get_center(), b._ed_cs * 0.32, k[0], HUE[k[0]])


## One array is enough, so mirror never copies it.
func kit_place(p: Vector3i) -> void:
	var why := kit_why(p)
	if why != "":
		b._refused = p
		var w := why.trim_prefix("X  ")
		b._say(w[0].to_upper() + w.substr(1) + ".")
		b._sfx("build_invalid")
		return
	b._sfx("build_place")
	for k in KIT_PARTS:
		var gun: bool = k[0] == "aperture"
		b._put(p + k[1], [k[0], b.seat if gun else "", "front" if gun else "", 0, b.ghost_brush])
	b._reskin()
	b._card_hold = true
	b._card_hold_at = b._ed.get_local_mouse_position() if b._ed else Vector2.ZERO
	b._say("Placed a beam array: a muzzle, 2 prisms and 2 emitters. Change it piece by piece as you like.")


# --- The recipe above the tiles -------------------------------------------------

class Recipe extends Control:
	## A picture was clicked: that piece goes into the hand.
	signal picked(piece: String)
	const KINDS := ["emitter", "prism", "aperture"]
	var _over := -1

	func _init() -> void:
		custom_minimum_size = Vector2(310, 76)
		mouse_exited.connect(func(): _point(-1))

	static func spot(i: int) -> Rect2:
		return Rect2(34 + i * 66 - 25, 0, 50, 68)

	func _point(i: int) -> void:
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if i >= 0 else Control.CURSOR_ARROW
		if i != _over:
			_over = i
			queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if not event is InputEventMouse:
			return
		var at := -1
		for i in 3:
			if spot(i).has_point(event.position):
				at = i
		_point(at)
		if at >= 0 and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			picked.emit(KINDS[at])
			accept_event()

	func _draw() -> void:
		var font := ThemeDB.fallback_font
		var kinds := [["emitter", "SOURCE"], ["prism", "PRISM"], ["aperture", "MUZZLE"]]
		var cy := 24.0
		for w in [[12.0, 0.22], [4.0, 0.95]]:
			draw_line(Vector2(34, cy), Vector2(34 + 2 * 66, cy), Color(ArrayView.LIGHT, w[1]), w[0])
		for i in 3:
			var c := Vector2(34 + i * 66, cy)
			var hue: Color = ArrayView.HUE[kinds[i][0]]
			var r := Rect2(c - Vector2(21, 21), Vector2(42, 42))
			draw_rect(r, Color(0.03, 0.045, 0.08))
			draw_rect(r, Color(hue, 0.45 if i == _over else 0.24))
			draw_rect(r, hue, false, 2.0)
			ArrayView.symbol(self, c, 13.0, kinds[i][0], Color.WHITE if i == 2 else hue, Vector2.RIGHT)
			var tw := font.get_string_size(kinds[i][1], HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
			draw_string(font, Vector2(c.x - tw * 0.5, 62), kinds[i][1], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, hue)
		draw_multiline_string(font, Vector2(202, 20), "Side by side,\nwith one muzzle.", HORIZONTAL_ALIGNMENT_LEFT, 112, 13, -1, Color(0.92, 0.94, 0.98))
