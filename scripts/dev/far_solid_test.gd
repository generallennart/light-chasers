extends Node3D
## Guard (vision 23 Dec): a ship seen from beyond the range where Graphics Low
## and Medium drop small trim must still be a solid body. Each ship is drawn
## on High and on Low / Medium from the same spot over a plain background; no
## background may show through the body High draws. Catches any saving that
## takes a ship's walls away (v0.14 to v0.16 showed loose tiles at 150 m).
## Run (needs a display): godot --rendering-driver opengl3 --resolution 640x480
##   res://scripts/dev/far_solid_test.tscn [-- --selftest]
## --selftest takes the stand-in walls away and must report FAIL.

const CombatShip := preload("res://scripts/combat/combat_ship.gd")
const BACK := Color(1, 0, 1)
const SHIPS := ["Mosquito", "Dart", "Ranger", "Vanguard", "Ravager", "Lighthouse"]
const ALLOWED := 0.02     # of the body, edges left out

var _cam := Camera3D.new()
var _bad := 0


func _ready() -> void:
	var we := WorldEnvironment.new()
	we.environment = Environment.new()
	we.environment.background_mode = Environment.BG_COLOR
	we.environment.background_color = BACK
	we.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	we.environment.ambient_light_color = Color.WHITE
	add_child(we)
	_cam.far = 5000.0
	add_child(_cam)
	_cam.make_current()
	get_viewport().msaa_3d = Viewport.MSAA_DISABLED
	var keep := Quality.level
	for d in SHIPS:
		for low: int in [Quality.LOW, Quality.MEDIUM]:
			Quality.level = low
			var m := Quality.detail_range() * 1.15
			var want := await _shot(d, Quality.HIGH, m)
			var got := await _shot(d, low, m)
			_judge(d, low, m, want, got)
	Quality.level = keep
	print("FAR SOLID TEST %s" % ("PASS" if _bad == 0 else "FAIL (%d)" % _bad))
	get_tree().quit(0 if _bad == 0 else 1)


func _shot(design: String, level: int, metres: float) -> Image:
	Quality.level = level
	var ship := CombatShip.new()
	ship.setup({"id": 1, "team": 0, "design": design, "pos": Vector3.ZERO})
	add_child(ship)
	ship.set_view_team(0)
	ship.set_process(false)
	ship.set_physics_process(false)
	for k in ["_shield_mesh", "_tag"]:
		if ship.get(k):
			ship.get(k).visible = false
	if "--selftest" in OS.get_cmdline_user_args() and level != Quality.HIGH:
		ship._far_hull.visible = false
	_cam.position = Vector3(0.55, 0.45, 0.7).normalized() * metres
	_cam.look_at(Vector3.ZERO, Vector3.UP)
	_cam.fov = clampf(rad_to_deg(2.4 * ship.radius / metres), 1.0, 60.0)
	for i in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	ship.queue_free()
	await get_tree().process_frame
	return img


func _is_back(c: Color) -> bool:
	return c.r > 0.9 and c.b > 0.9 and c.g < 0.1


func _judge(design: String, level: int, metres: float, want: Image, got: Image) -> void:
	var body := 0
	var holes := 0
	for y in range(2, want.get_height() - 2):
		for x in range(2, want.get_width() - 2):
			if _is_back(want.get_pixel(x, y)) or _is_back(want.get_pixel(x - 2, y)) or _is_back(want.get_pixel(x + 2, y)) \
					or _is_back(want.get_pixel(x, y - 2)) or _is_back(want.get_pixel(x, y + 2)):
				continue
			body += 1
			if _is_back(got.get_pixel(x, y)):
				holes += 1
	var part := float(holes) / maxf(body, 1.0)
	var ok := body > 2000 and part <= ALLOWED
	if not ok:
		_bad += 1
	print("far solid: %-10s %s at %.0f m: %.1f %% of the body is see-through%s" % [design, ["Low", "Medium"][level], metres, part * 100.0, "" if ok else "  <- FAIL"])
