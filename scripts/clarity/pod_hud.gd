extends Control
## Boarding pod view (G 2026-12-09: aimed shot, slight steering, miss = death).
## While you ride a pod it shows, FTL-clear:
##  - the predicted course as a dotted line (same turn + homing rules the host
##    uses), bending toward where you look,
##  - where it ends: LANDS IN <room> (gold square on the hull), SHIELD (you
##    bounce and die) or MISS (fuel runs out),
##  - a fuel bar with the seconds left.

var arena: Node
var controller: Node

const STEP := 0.1
const SAFE := Color("8ccbff")
const WARN := Color("f0e442")
const BAD := Color("d55e00")

var _seen_at := -1.0
var _last_pos := Vector3.ZERO
var _vel := Vector3.ZERO


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(_delta: float) -> void:
	queue_redraw()


func _pod() -> Node3D:
	if arena == null or controller == null:
		return null
	if not controller.my().has("pod"):
		return null
	return arena.pod_node(multiplayer.get_unique_id())


func _draw() -> void:
	var pod := _pod()
	var now := Time.get_ticks_msec() / 1000.0
	if pod == null:
		_seen_at = -1.0
		return
	if _seen_at < 0.0:
		_seen_at = now
		_last_pos = pod.global_position
		_vel = Vector3.ZERO
	var dt := get_process_delta_time()
	if dt > 0.0 and pod.global_position.distance_to(_last_pos) > 0.01:
		var v := (pod.global_position - _last_pos) / dt
		_vel = v if _vel == Vector3.ZERO else _vel.lerp(v, 0.3)
	_last_pos = pod.global_position
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var font := ThemeDB.fallback_font
	var left: float = maxf(0.0, Defs.POD_FUEL_TIME - (now - _seen_at))
	var my_team: int = controller.my().get("team", -1)
	# Predict the course: turn toward where you look, homing on hulls ahead.
	var want := -cam.global_basis.z
	var heading := _vel.normalized() if _vel.length() > 1.0 else want
	var pos := pod.global_position
	var pts := PackedVector2Array()
	var outcome := "MISS"
	var detail := "fuel runs out: you die"
	var col := BAD
	var hit_pos := Vector3.ZERO
	var t := 0.0
	while t < left:
		var w := want
		var best := INF
		for id in arena.ships:
			var s = arena.ships[id]
			if not Clarity.here(s):
				continue
			if s.team == my_team or not s.alive:
				continue
			var to: Vector3 = s.global_position - pos
			var d := to.length()
			if d < Defs.POD_HOMING_RANGE and d < best and heading.angle_to(to) < deg_to_rad(Defs.POD_HOMING_CONE):
				best = d
				w = w.slerp(to.normalized(), Defs.POD_HOMING).normalized()
		var ang := heading.angle_to(w)
		if ang > 0.001:
			heading = heading.slerp(w, minf(1.0, deg_to_rad(Defs.POD_TURN) * STEP / ang)).normalized()
		var nxt := pos + heading * Defs.POD_SPEED * STEP
		var ended := false
		for id in arena.ships:
			var s = arena.ships[id]
			if not Clarity.here(s):
				continue
			if s.team == my_team or not s.alive:
				continue
			var cl := Geometry3D.get_closest_point_to_segment(s.global_position, pos, nxt)
			if cl.distance_to(s.global_position) > s.shield_radius():
				continue
			if not s.shield_blocks(pos, nxt, Defs.POD_SHIELD_PASS).is_empty():
				outcome = "SHIELD"
				detail = "%s's shield faces you. Steer for another side" % s.display_name()
				hit_pos = cl
				ended = true
				break
			var m: int = s.raycast_module(pos, nxt + heading * 2.0)
			if m >= 0:
				outcome = "LANDS IN"
				detail = "%s  on %s" % [Clarity.part_name(s.types[m]).to_upper(), s.display_name()]
				col = SAFE
				hit_pos = s.global_transform * s.cell_pos(m)
				ended = true
				break
		if not ended:
			for rk in arena.rocks_near(pos, arena.galaxy.view_system if arena.galaxy else -1):
				if Geometry3D.get_closest_point_to_segment(rk[0], pos, nxt).distance_to(rk[0]) <= rk[1]:
					outcome = "ROCK"
					detail = "you hit an asteroid"
					hit_pos = nxt
					ended = true
					break
		if not cam.is_position_behind(nxt):
			pts.append(cam.unproject_position(nxt))
		pos = nxt
		t += STEP
		if ended:
			break
	# Dotted course.
	for i in range(0, pts.size(), 2):
		draw_circle(pts[i], 2.5, Color(col, 0.85))
	# End marker.
	if hit_pos != Vector3.ZERO and not cam.is_position_behind(hit_pos):
		var p := cam.unproject_position(hit_pos)
		if outcome == "LANDS IN":
			var r := 11.0 + 3.0 * sin(now * 6.0)
			draw_rect(Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0), Color.BLACK, false, 5.0)
			draw_rect(Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0), WARN, false, 2.5)
		else:
			for k in [-1.0, 1.0]:
				draw_line(p + Vector2(-12, -12 * k), p + Vector2(12, 12 * k), Color.BLACK, 6.0)
				draw_line(p + Vector2(-12, -12 * k), p + Vector2(12, 12 * k), BAD, 3.0)
	# Where you look (the pod turns that way).
	var c := size / 2.0
	draw_arc(c, 16.0, 0, TAU, 32, Color(1, 1, 1, 0.7), 2.0)
	draw_circle(c, 2.0, Color.WHITE)
	# Outcome banner, centre top.
	var title := "%s  %s" % [outcome, detail] if outcome == "LANDS IN" else "%s:  %s" % [outcome, detail]
	var fs := 22
	var w := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var bp := Vector2(c.x - w / 2.0, 92.0)
	draw_rect(Rect2(bp - Vector2(14, 28), Vector2(w + 28, 40)), Color(0, 0, 0, 0.6))
	draw_rect(Rect2(bp - Vector2(14, 28), Vector2(w + 28, 40)), col, false, 2.0)
	draw_string(font, bp, title, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
	# Fuel bar, bottom centre, one block per second.
	var n := int(Defs.POD_FUEL_TIME)
	var bw := 34.0
	var x0 := c.x - n * (bw + 4.0) / 2.0
	var y0 := size.y - 70.0
	var fc := SAFE if left > 3.0 else (WARN if left > 1.5 else BAD)
	draw_string(font, Vector2(x0, y0 - 8.0), "POD FUEL  %.1f s" % left, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, fc)
	for i in n:
		var r := Rect2(x0 + i * (bw + 4.0), y0, bw, 14)
		draw_rect(r, Color(0, 0, 0, 0.6))
		var f := clampf(left - i, 0.0, 1.0)
		if f > 0.0:
			draw_rect(Rect2(r.position, Vector2(bw * f, 14)), fc)
		draw_rect(r, Color(1, 1, 1, 0.5), false, 1.0)
	var hint := "MOUSE  steer (slowly)      Strike a hull to land in that room"
	var hw := font.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
	draw_string(font, Vector2(c.x - hw / 2.0, size.y - 22.0), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1, 1, 1, 0.85))
