extends Control
## Screen cues that go with RangeFx: a hit confirm on your target when your
## ship's shots land (FTL/Cosmoteer give a clear "it hit" beat), and an edge
## cue on the side your own ship was hit from. Shapes carry the meaning, so
## they read for deutan/protan viewers too (ticks = you hit, chevrons = you
## were hit); colour only adds to it.

var arena: Node
var controller: Node


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(_delta: float) -> void:
	queue_redraw()


func _screen(world: Vector3) -> Variant:
	if controller._split_on() and controller._split:
		return controller._split._project(0, world)
	var cam := get_viewport().get_camera_3d()
	if cam == null or cam.is_position_behind(world):
		return null
	return cam.unproject_position(world)


func _draw() -> void:
	if arena == null or controller == null or not Clarity.knob_range_fx:
		return
	var mine = arena.ships.get(controller.my().get("ship", 0))
	if mine == null:
		# Watching (dead, spectating): the tug of war still shows.
		_draw_hooks(null)
		return
	# --- You hit it: four ticks spring out round the target ---------------------
	if Clarity.hit_confirm > 0.0:
		var t = arena.ships.get(mine.target_id)
		if t and t.alive:
			var p = _screen(t.global_position)
			if p != null:
				var k: float = Clarity.hit_confirm / 0.32
				var big := Clarity.hit_confirm_broke
				var r: float = (20.0 if not big else 26.0) + (1.0 - k) * 14.0
				var ln: float = 9.0 if not big else 13.0
				var col := Color(1, 1, 1, k) if not big else Color(Clarity.ACT, k)
				for a in [PI * 0.25, PI * 0.75, PI * 1.25, PI * 1.75]:
					var d := Vector2.from_angle(a)
					draw_line(p + d * r, p + d * (r + ln), Color(0, 0, 0, 0.8 * k), 5.0 if big else 4.0)
					draw_line(p + d * r, p + d * (r + ln), col, 3.0 if big else 2.0)
	# --- You missed: an open ring where the shot passed, "MISS" beside it ------
	for ms in Clarity.misses:
		var ts = arena.ships.get(ms[0])
		if ts == null or not ts.alive:
			continue
		var mp = _screen(ts.global_transform * (ms[1] as Vector3))
		if mp == null:
			continue
		var ka: float = clampf(float(ms[2]) / 0.5, 0.0, 1.0)
		var theirs: bool = ms.size() > 3 and int(ms[3]) == 1
		# Ours: an open ring + MISS. Theirs (passed us): a dashed ring +
		# MISSED US, so the two never read the same (shape and word).
		var mc := Color(1, 1, 1, 0.9 * ka) if not theirs else Color(Color("8ccbff"), 0.9 * ka)
		var word := "MISS" if not theirs else "MISSED US"
		if theirs:
			for k in 8:
				var a0 := TAU * k / 8.0
				draw_arc(mp, 8.0, a0, a0 + TAU / 16.0, 4, Color(0, 0, 0, 0.8 * ka), 4.0)
				draw_arc(mp, 8.0, a0, a0 + TAU / 16.0, 4, mc, 2.0)
		else:
			draw_arc(mp, 7.0, 0.0, TAU, 20, Color(0, 0, 0, 0.8 * ka), 4.0)
			draw_arc(mp, 7.0, 0.0, TAU, 20, mc, 2.0)
		var f := ThemeDB.fallback_font
		draw_string_outline(f, mp + Vector2(11, 5), word, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 4, Color(0, 0, 0, 0.8 * ka))
		draw_string(f, mp + Vector2(11, 5), word, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, mc)
	# --- You were hit: chevrons on the screen edge facing the hit ----------------
	if Clarity.got_hit > 0.0:
		var cam: Camera3D = controller._range.main_cam() if controller._range else null
		if cam:
			var dv: Vector3 = cam.global_basis.inverse() * Clarity.got_hit_dir
			var d2 := Vector2(dv.x, -dv.y)
			if d2.length() < 0.15:
				d2 = Vector2(0, 1) if dv.z < 0.0 else Vector2(0, -1)   # straight ahead/behind: top / bottom
			d2 = d2.normalized()
			var area := Rect2(Vector2.ZERO, size)
			if controller._split_on() and controller._split:
				area = controller._split._rects[0]
			var c := area.get_center()
			var half := area.size * 0.5 - Vector2(34, 34)
			var s := minf(half.x / maxf(absf(d2.x), 0.001), half.y / maxf(absf(d2.y), 0.001))
			var at := hit_spot(c, d2, s, area)
			hit_at = Rect2(at, Vector2.ZERO).grow(HIT_R)
			hit_frame = Engine.get_process_frames()
			var k: float = clampf(Clarity.got_hit / 0.45, 0.0, 1.0)
			var col := Color(Color("ff9a1f"), 0.95 * k)
			var n := d2.orthogonal()
			for j in 3:
				var tip := at + d2 * (j * 9.0 - 6.0)
				var pts := PackedVector2Array([tip - d2 * 12.0 + n * 16.0, tip, tip - d2 * 12.0 - n * 16.0])
				draw_polyline(pts, Color(0, 0, 0, 0.85 * k), 7.0)
				draw_polyline(pts, Color(col, col.a * (1.0 - j * 0.25)), 4.0)
	_draw_jumps(mine)
	_draw_hooks(mine)


const HIT_R := 28.0          # the three chevrons with their edge
var hit_at := Rect2()        # guard: where they stand
var hit_frame := -10

## The chevrons' place, the one rule for it: out towards the hit as far as the edge,
## or as far as something to read lets them (vision, 29 Dec: they lay across the
## target's name and across "farther"); no room on that way, so round the edge to the
## free place nearest to its side. Never on your own ship. They point the true way everywhere.
func hit_spot(c: Vector2, way: Vector2, edge: float, area: Rect2) -> Vector2:
	var out := edge
	while out > 90.0:
		if not _taken(c + way * out):
			return c + way * out
		out -= 6.0
	var half := area.size * 0.5 - Vector2(34, 34)
	for step in range(1, 45):
		for turn: float in [step * 0.05, step * -0.05]:   # rad: the free place nearest to its side
			var w := way.rotated(turn)
			var p := c + w * minf(half.x / maxf(absf(w.x), 0.001), half.y / maxf(absf(w.y), 0.001))
			if not _taken(p):
				return p
	return c + way * edge


func _taken(p: Vector2) -> bool:
	var r := Rect2(p, Vector2.ZERO).grow(HIT_R)
	var rows: Array = Clarity.card_windows + Clarity.all_blocks()
	rows.append_array([Clarity.own_ship_now(), Clarity.incoming_now, Clarity.top_plate])
	var vb: Control = controller._volley_bar
	if vb != null and vb.is_visible_in_tree() and vb.shows:
		rows.append(vb.get_global_rect())
	var ph: Control = controller._pilot_hud
	if ph != null and ph.is_visible_in_tree():
		rows.append_array(ph.small_rows)
		if Engine.get_process_frames() - ph.way_out_frame <= 2:
			rows.append(ph.way_out_rect)
	if Clarity.travel_row_on():
		rows.append(Clarity.travel_row_rect)
	return Clarity.under_hud(r) or rows.any(func(b: Rect2) -> bool: return b.has_area() and b.intersects(r))


## Jump charge cue (G 21:37: FTL-style disengage that is "easily stopped").
## The ship itself shows the spin-up (art); this only supports it: a ring
## filling round each jump drive part, and one line under the ship saying
## what happens and the one thing to do about it. A hit on the drive loses
## the jump, so for enemies the line says so. Seconds left come from how
## fast the synced 0..1 charge moves, so clients need no extra data.
var _jump_seen := {}   # ship id -> [charge, time] of the last sample
var _jump_rate := {}   # ship id -> charge per second


func _draw_jumps(mine: Node) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	var f := ThemeDB.fallback_font
	for id in arena.ships:
		var s = arena.ships[id]
		if not Clarity.here(s):
			continue
		var c: float = float(s.get("jump_charge")) if s.get("jump_charge") != null else 0.0
		if not s.alive or c <= 0.0 or not s.visible:
			_jump_seen.erase(id)
			_jump_rate.erase(id)
			continue
		if mine and s != mine and not Clarity.fog_sees(mine.global_position, s):
			continue
		var last = _jump_seen.get(id)
		if last == null or c < float(last[0]):
			_jump_seen[id] = [c, now]
		elif now - float(last[1]) > 0.5:
			_jump_rate[id] = (c - float(last[0])) / (now - float(last[1]))
			_jump_seen[id] = [c, now]
		var enemy: bool = mine != null and s.team != mine.team
		var col := Clarity.ACT if enemy else Clarity.glow(s.team)
		# Rings round the drive parts: the part to shoot.
		for i in s.types.size():
			if s.ghost[i] or s.hp[i] <= 0.0 or float(Defs.MODULES.get(s.types[i], {}).get("jump", 0)) <= 0.0:
				continue
			var p = _screen(s.global_transform * s.cell_pos(i))
			if p == null:
				continue
			var r := 13.0 + 2.0 * sin(now * 6.0)
			draw_arc(p, r, 0.0, TAU, 32, Color(0, 0, 0, 0.7), 5.0)
			draw_arc(p, r, 0.0, TAU, 32, Color(col, 0.3), 2.0)
			draw_arc(p, r, -PI / 2.0, -PI / 2.0 + TAU * c, 32, col, 2.5)
		if s == mine:
			continue   # your own crew gets the team warning and the HUD line
		var sp = _screen(s.global_position)
		if sp == null:
			continue
		var rate: float = _jump_rate.get(id, 0.0)
		var left := "" if rate <= 0.001 else "  %d s" % ceili((1.0 - c) / rate)
		var out: bool = str(s.get("jump_note")).begins_with("EMERGENCY")
		var text := ("JUMPING OUT" if out else "JUMPING") + left
		if enemy:
			text += "   HIT THE JUMP DRIVE"
		var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
		var cam: Camera3D = controller._range.main_cam() if controller._range else null
		var dist: float = cam.global_position.distance_to(s.global_position) if cam else 300.0
		var at: Vector2 = sp + Vector2(-w / 2.0, 30.0 + clampf(900.0 * s.radius / maxf(dist, 1.0), 10.0, 200.0))
		var box := Rect2(at + Vector2(-6, -15), Vector2(w + 12, 21))
		if Clarity.under_hud(box):
			continue
		Clarity.add_mark(box)
		draw_rect(box, Color(0, 0, 0, 0.6))
		draw_string(f, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Clarity.ink(col))


## Hook bites (weapons, branch hooks): the tile the harpoon holds is the one
## that frees the held ship when it breaks, so it gets a barbed mark on every
## screen that sees it (shape: a square with four inward barbs, black edge).
func _draw_hooks(mine: Node) -> void:
	var f := ThemeDB.fallback_font
	for id in arena.ships:
		var s = arena.ships[id]
		if not Clarity.here(s):
			continue
		var hk := str(s.get("hook_on"))
		if not s.alive or not hk.begins_with("ship:"):
			continue
		var o = arena.ships.get(int(hk.get_slice(":", 1)))
		var k := int(hk.get_slice(":", 2))
		if o == null or not o.alive or k < 0 or k >= o.cells.size() or not o.visible:
			continue
		# Where the line meets the hull (weapons' hook_ends), so mark and line meet.
		var ends: Array = ShipSystems.hook_ends(s, arena)
		var p = _screen(ends[1] if ends.size() > 1 else o.global_transform * o.cell_pos(k))
		if p == null:
			continue
		var ours: bool = mine != null and o == mine
		var helm: bool = ours and str(controller.my().get("seat", "")) == "helm"
		var col := Clarity.ACT if ours or (mine and o.team != mine.team) else Clarity.glow(o.team)
		var r := 9.0
		for w in [[Color(0, 0, 0, 0.8), 5.0], [col, 2.5]]:
			draw_rect(Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0), w[0], false, w[1])
			for d in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
				draw_line(p + d * (r + 6.0), p + d * (r - 2.0), w[0], w[1])
		# Strain (the holder's hook_strain, 0..1): an arc round the bite that
		# fills toward tearing, seen by both crews (vision: tug of war).
		var strain: float = clampf(float(s.get("hook_strain") if s.get("hook_strain") != null else 0.0), 0.0, 1.0)
		if strain > 0.02:
			var ar := r + 13.0
			var sc := Color.WHITE.lerp(Color("d55e00"), clampf((strain - 0.4) / 0.5, 0.0, 1.0))
			if strain > 0.75:
				sc.a = 0.6 + 0.4 * sin(Time.get_ticks_msec() / 1000.0 * 12.0)
			draw_arc(p, ar, 0, TAU, 40, Color(0, 0, 0, 0.55), 6.0)
			draw_arc(p, ar, -PI / 2.0, -PI / 2.0 + TAU * strain, 40, Color(0, 0, 0, 0.9), 7.0)
			draw_arc(p, ar, -PI / 2.0, -PI / 2.0 + TAU * strain, 40, sc, 4.0)
		var text := ("HOOKED BY %s" % str(s.design.name).to_upper() + (": pull away" if helm else "")) if ours else "HOOKED"
		if strain > 0.75:
			if ours:
				text = "HOOK TEARING: keep pulling" if helm else "HOOK TEARING"
			elif mine != null and s == mine:
				text = "OUR HOOK IS TEARING"
			else:
				text = "HOOK TEARING"
		var at: Vector2 = p + Vector2(r + 22.0, 5.0)
		var box := Rect2(at + Vector2(-4, -14), Vector2(f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 8, 19))
		if ours:
			_held_words(f, text, p, r, box.size, col)
			continue
		if Clarity.under_hud(box) or Clarity.under_marks(box):
			continue
		Clarity.add_mark(box)
		draw_rect(box, Color(0, 0, 0, 0.55))
		draw_string(f, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Clarity.ink(col))


var held_at := Rect2()       # guard: where the words stand, no area = the chip says it
var held_said := ""
var _held_off := Vector2.INF   # their place beside your ship, kept while it is free
var _held_frame := -10

## Who holds your ship, beside the hull and always whole on the screen, with a
## line to the bite (vision, 25 Dec). No free place: the chip says it (walk_hud).
func _held_words(f: Font, text: String, p: Vector2, r: float, sz: Vector2, col: Color) -> void:
	var now := Engine.get_process_frames()
	var hull := Clarity.own_ship_now()
	if not hull.has_area():
		hull = Rect2(p, Vector2.ZERO).grow(r)
	hull = hull.expand(p).grow(8.0)
	var was := held_at if now - _held_frame <= 2 else Rect2()
	if not was.has_area():
		_held_off = Vector2.INF
	held_at = Rect2()
	held_said = text
	_held_frame = now
	var screen := get_viewport_rect().grow(-6.0)
	if not get_viewport_rect().has_point(p):
		return
	var mid := clampf(p.x - sz.x / 2.0, screen.position.x, screen.end.x - sz.x)
	var places: Array = [Vector2(mid, hull.position.y - sz.y), Vector2(mid, hull.end.y),
		Vector2(hull.end.x, p.y - sz.y / 2.0), Vector2(hull.position.x - sz.x, p.y - sz.y / 2.0),
		Vector2(mid, hull.position.y - sz.y * 2.5), Vector2(mid, hull.end.y + sz.y * 1.5)]
	if _held_off != Vector2.INF:
		places.push_front((hull.get_center() + _held_off).round())
	for at: Vector2 in places:
		var box := Rect2(at, sz)
		if not screen.encloses(box) or Clarity.under_hud(box) or Clarity.under_marks(box, was) or Clarity.target_bracket.intersects(box):
			continue
		_held_off = at - hull.get_center()
		held_at = box
		Clarity.hook_said = now
		Clarity.add_mark(box)
		var end := p.clamp(box.position, box.end)
		var from := p + (end - p).normalized() * r
		draw_line(from, end, Color(0, 0, 0, 0.8), 4.0)
		draw_line(from, end, col, 1.5)
		draw_rect(box, Color(0, 0, 0, 0.75))
		draw_rect(box, col, false, 1.5)
		draw_string(f, at + Vector2(4, 14), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Clarity.ink(col))
		return
	_held_off = Vector2.INF
