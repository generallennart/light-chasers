extends Control
## Boarding pod view (G 2026-12-09: aimed shot, slight steering, miss = death).
## While you ride a pod it shows, FTL-clear:
##  - the way it will take as a dotted line, by the host's own reckoning (PodFlight),
##  - what comes of it in one line, with the order that mends it (PodSight),
##  - a fuel bar with the seconds left.

var arena: Node
var controller: Node

const SAFE := PodSight.GOOD
const WARN := Clarity.ACT
const BAD := PodSight.BAD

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
	# Its own reckoning, the same the host flies by, toward where you look.
	var home: Node = arena.ships.get(int(controller.my().get("pod", 0)))
	var look := -cam.global_basis.z
	PodSight.in_flight(arena, home, {"pos": pod.global_position, "vel": (_vel if _vel.length() > 1.0 else look * Defs.POD_SPEED), "want": look,
		"team": controller.my().get("team", -1), "home": int(controller.my().get("pod", 0)), "sys": arena.galaxy.view_system if arena.get("galaxy") else -1}, left)
	PodSight.draw(self, cam, size)
	# Where you look (the pod turns that way).
	var c := size / 2.0
	draw_arc(c, 16.0, 0, TAU, 32, Color(1, 1, 1, 0.7), 2.0)
	draw_circle(c, 2.0, Color.WHITE)
	Clarity.add_mark(Rect2(c - Vector2(18, 18), Vector2(36, 36)))
	Clarity.add_block(PodSight.plate(self, c.x, 64.0, 20))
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
	var hint := "steer: it turns slowly toward where you look"
	var kw := font.get_string_size("MOUSE", HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x + 14.0
	var hw := font.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
	var hx := c.x - (kw + 8.0 + hw) * 0.5
	var cap := Rect2(hx, size.y - 40.0, kw, 24.0)
	draw_rect(cap.grow_individual(6.0, 3.0, hw + 16.0, 3.0), Color(0.02, 0.03, 0.06, 0.7))
	draw_rect(cap, Color(0.05, 0.07, 0.12))
	draw_rect(cap, Color.WHITE, false, 1.5)
	draw_string(font, cap.position + Vector2(7, 17), "MOUSE", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color.WHITE)
	draw_string(font, Vector2(cap.end.x + 8.0, cap.position.y + 17.0), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1, 1, 1, 0.9))
