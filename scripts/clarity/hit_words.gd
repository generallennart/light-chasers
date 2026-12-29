class_name HitWords
extends Control
## What an effect weapon just did to a ship ("ION · THRUSTER OFF", "FIRE"):
## short rows on a dark plate BESIDE the ship's bracket, joined to it by a
## short line. They used to float on the hull, lay on each other and hid the
## very effect they name (vision 23 Dec, the 300 m sheet).

const LIVE := 2.4      # s a row stays (game time)
const FADE := 0.5      # its last part
const ROWS := 3        # newest last; older ones give way
const FS := 14
const BAR_FREE := 70.0   # px round your weapon bar that no other ship's words enter
const GAP := 12.0      # px between bracket and plate
const MIN_R := 30.0    # px half size of a far ship's bracket

var arena: Node
var controller: Node
var drawn: Array[Rect2] = []   # guard: this frame's plates
var drawn_own: Array[bool] = []   # guard: is it about your own ship
var _rows := {}        # ship id -> [[text, colour, born], ...]
var _hits := {}        # ship id -> where it was hit, in the ship's own frame


## The ship the words are about: the nearest one to where it hit.
func add(at: Vector3, text: String, col: Color) -> void:
	var best := 0
	var far := INF
	for id in arena.ships:
		var s = arena.ships[id]
		if is_instance_valid(s) and s.alive:
			var d: float = s.global_position.distance_to(at) - s.radius
			if d < far:
				far = d
				best = id
	if best == 0:
		return
	if not OffMarks.crew_told(arena.ships[best]):
		text = "\n".join(Array(text.split("\n")).map(func(t: String) -> String: return OffMarks.STUNNED if t.ends_with(" STUNNED") else t))
	if not _rows.has(best):   # a plate that is up does not change sides
		_hits[best] = arena.ships[best].to_local(at)
	_rows[best] = put(_rows.get(best, []), text, col, Defs.game_time())
	queue_redraw()


## The rows after one more text. The same words again only live longer, so a
## burst reads as one row; a row already fading goes at once, so the new one
## does not start low and jump up.
static func put(rows: Array, text: String, col: Color, now: float) -> Array:
	var out := rows.filter(func(r: Array) -> bool: return now - float(r[2]) < LIVE - FADE and not r[0] in text.split("\n"))
	for t in text.split("\n"):
		out.append([t, col, now])
	return out.slice(maxi(0, out.size() - ROWS))


func _process(_d: float) -> void:
	if not _rows.is_empty():
		queue_redraw()


func _draw() -> void:
	drawn.clear()
	drawn_own.clear()
	var now := Defs.game_time()
	for id in _rows.keys():
		var s = arena.ships.get(id)
		var rows: Array = _rows[id].filter(func(r: Array) -> bool: return now - float(r[2]) < LIVE)
		_rows[id] = rows
		if rows.is_empty() or s == null or not is_instance_valid(s):
			_rows.erase(id)
			continue
		if Clarity.map_open or Clarity.walking or Clarity.replay_on:
			continue
		var box := _ship_box(s)
		if box.has_area():
			_draw_rows(box, rows, now, _shots_from_left(s, box), s == Clarity.me_ship)


## Shots land on the side they come from: the plate prefers the other one, so
## the next shot does not fly through it (vision 23 Dec).
func _shots_from_left(s: Node, box: Rect2) -> bool:
	var cam: Camera3D = controller._split._cams[0] if controller._split_on() else get_viewport().get_camera_3d()
	return cam.unproject_position(s.to_global(_hits.get(s.ship_id, Vector3.ZERO))).x < box.get_center().x


## The ship's bracket on the screen (the locked one as it is drawn).
func _ship_box(s: Node) -> Rect2:
	if s == Clarity.me_ship and Clarity.at_gun:
		# At a gun you do not see your ship: the words stand beside your weapon
		# bar, not at some point in space.
		return controller._volley_bar.get_global_rect() if controller._volley_bar.is_visible_in_tree() else Rect2()
	if s == Clarity.me_ship and Clarity.own_ship_rect.has_area():
		return Clarity.own_ship_rect
	var cam: Camera3D = controller._split._cams[0] if controller._split_on() else get_viewport().get_camera_3d()
	if cam == null or cam.is_position_behind(s.global_position):
		return Rect2()
	var c: Vector3 = Smooth.pos(s)
	var p := cam.unproject_position(c)
	if not Rect2(Vector2.ZERO, size).has_point(p):
		return Rect2()
	var r := maxf(p.distance_to(cam.unproject_position(c + cam.global_basis.x * s.radius)), MIN_R)
	return Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0)


func _draw_rows(box: Rect2, rows: Array, now: float, right_first: bool, own: bool) -> void:
	var f := ThemeDB.fallback_font
	var w := 0.0
	for r in rows:
		w = maxf(w, f.get_string_size(r[0], HORIZONTAL_ALIGNMENT_LEFT, -1, FS).x)
	var sz := Vector2(w + 14.0, rows.size() * (FS + 5.0) + 6.0)
	# Off panels, windows, your own ship and every ship's name plate.
	var others: Array = Clarity.card_windows + controller._split._names_placed + controller._markers._names_placed
	if controller._markers.is_visible_in_tree():
		others += controller._markers.off_drawn.map(func(d: Array) -> Rect2: return d[0])   # the off sign at the bracket
		others.append(controller._markers.part_rect.grow(3.0))
	if not own and Clarity.at_gun and controller._volley_bar.is_visible_in_tree():
		# Your own ship's words stand beside your weapon bar: another ship's
		# never come near it, or only the colour tells whose they are.
		others.append(controller._volley_bar.get_global_rect().grow(BAR_FREE))
	var at := place(box, sz, size, func(q: Rect2) -> bool: return Clarity.under_hud(q) or q.intersects(Clarity.own_ship_rect) or others.any(func(c: Rect2) -> bool: return c.intersects(q)), right_first)
	var a := clampf((LIVE - (now - float(rows[-1][2]))) / FADE, 0.0, 1.0)
	# The line to the ship, from the plate's near edge.
	var c0 := Vector2(clampf(box.get_center().x, at.position.x, at.end.x), clampf(box.get_center().y, at.position.y, at.end.y))
	var c1 := Vector2(clampf(c0.x, box.position.x, box.end.x), clampf(c0.y, box.position.y, box.end.y))
	if c0.distance_to(c1) > 3.0:
		draw_line(c0, c1, Color(0, 0, 0, 0.8 * a), 3.5)
		draw_line(c0, c1, Color(rows[-1][1], 0.9 * a), 1.5)
	draw_rect(at, Color(0.0, 0.0, 0.0, 0.78 * a))
	for i in rows.size():
		var r: Array = rows[i]
		var k := minf(a, clampf((LIVE - (now - float(r[2]))) / FADE, 0.0, 1.0))
		draw_string(f, at.position + Vector2(7.0, 3.0 + (FS + 5.0) * (i + 1) - 5.0), r[0], HORIZONTAL_ALIGNMENT_LEFT, -1, FS, Color(r[1], k))
	Clarity.add_mark(at)
	drawn.append(at)
	drawn_own.append(own)


## Beside the bracket where nothing else stands: one side, the other, above, below;
## a ship that fills the screen gets them inside its bracket's lower edge.
static func place(box: Rect2, sz: Vector2, view: Vector2, taken: Callable, right_first := true) -> Rect2:
	var c := box.get_center()
	var side: Array[Vector2] = [Vector2(box.end.x + GAP, c.y - sz.y * 0.5), Vector2(box.position.x - GAP - sz.x, c.y - sz.y * 0.5)]
	if not right_first:
		side.reverse()
	# At the ship, always: either side, a step up or down there (a sign or the
	# TARGET PART words may hold the middle), a little further out; only then
	# above or below.
	var spots: Array[Vector2] = side.duplicate()
	for out_x: float in [0.0, 50.0]:
		for dy: float in [-34.0, 34.0, -68.0, 68.0, 0.0]:
			for q in side:
				spots.append(q + Vector2(out_x if q.x > c.x else -out_x, dy))
	spots.append(Vector2(c.x - sz.x * 0.5, box.position.y - GAP - 22.0 - sz.y))
	spots.append(Vector2(c.x - sz.x * 0.5, box.end.y + GAP))
	for p in spots:
		var r := Rect2(p, sz)
		if Rect2(Vector2.ZERO, view).grow(-6.0).encloses(r) and not taken.call(r):
			return r
	return Rect2(Vector2(clampf(c.x - sz.x * 0.5, 6.0, maxf(6.0, view.x - sz.x - 6.0)), clampf(box.end.y - sz.y - 6.0, 6.0, maxf(6.0, view.y * 0.6))), sz)
