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
				var col := Color(1, 1, 1, k) if not big else Color(Color("f0e442"), k)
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
		draw_arc(mp, 7.0, 0.0, TAU, 20, Color(0, 0, 0, 0.8 * ka), 4.0)
		draw_arc(mp, 7.0, 0.0, TAU, 20, Color(1, 1, 1, 0.9 * ka), 2.0)
		var f := ThemeDB.fallback_font
		draw_string_outline(f, mp + Vector2(11, 5), "MISS", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 4, Color(0, 0, 0, 0.8 * ka))
		draw_string(f, mp + Vector2(11, 5), "MISS", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 1, 0.9 * ka))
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
			var at := c + d2 * s
			var k: float = clampf(Clarity.got_hit / 0.45, 0.0, 1.0)
			var col := Color(Color("ff9a1f"), 0.95 * k)
			var n := d2.orthogonal()
			for j in 3:
				var tip := at + d2 * (j * 9.0 - 6.0)
				var pts := PackedVector2Array([tip - d2 * 12.0 + n * 16.0, tip, tip - d2 * 12.0 - n * 16.0])
				draw_polyline(pts, Color(0, 0, 0, 0.85 * k), 7.0)
				draw_polyline(pts, Color(col, col.a * (1.0 - j * 0.25)), 4.0)
