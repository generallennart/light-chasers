extends SceneTree
## The far point of a Core adrift never twinkles, pulses or grows with the camera
## (vision, 30 Dec). Shot 30 times over 24 s at 700, 1000 and 1600 m, in a pilot's lens:
## its light may swing by a tenth, and it must shrink as anything far off does.
##   xvfb-run godot --rendering-driver opengl3 --fixed-fps 10 --path . -s res://tools/core_far_check.gd
const SWING := 0.10
const SHOTS := 30
const HALF := 24   # px round the middle that are counted


func _initialize() -> void:
	await process_frame
	var view := SubViewport.new()
	view.size = Vector2i(1920, 1080)
	view.own_world_3d = true
	view.msaa_3d = Viewport.MSAA_4X
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color.BLACK
	view.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.4, 0.8, 0)
	view.add_child(sun)
	var cam := Camera3D.new()
	cam.fov = 75.0
	cam.far = 5000.0
	view.add_child(cam)
	var core: Node3D = load("res://assets/scripts/core_art.gd").loose(1)
	view.add_child(core)
	var bad := 0
	var wide := {}
	var sums := {}
	for metres: float in [700.0, 1000.0, 1600.0]:
		cam.position = Vector3(0, 0, metres)
		for k in 4:
			await process_frame
		var low := INF
		var high := 0.0
		var sum := 0.0
		wide[metres] = 0
		for shot in SHOTS:
			for k in 8:
				await process_frame
			await RenderingServer.frame_post_draw
			var got := _light(view.get_texture().get_image())
			low = minf(low, got[0])
			high = maxf(high, got[0])
			sum += got[0]
			wide[metres] = maxi(wide[metres], got[1])
		sums[metres] = sum / SHOTS
		var swing := (high - low) / maxf(sums[metres], 0.0001)
		var ok: bool = sums[metres] > 0.0 and swing <= SWING
		print("core far %4d m: light %.2f, swings %.1f %%, %d px wide  %s" % [metres, sums[metres], swing * 100.0, wide[metres], "ok" if ok else "BAD: it twinkles"])
		bad += 0 if ok else 1
	# A thing 2.3 times as far is 5.2 times smaller; a mark of fixed size would stay.
	if sums[1600.0] > sums[700.0] * 0.35 or wide[1600.0] >= wide[700.0]:
		print("BAD: it grows with the camera")
		bad += 1
	print("CORE FAR ", "PASS" if bad == 0 else "FAIL")
	quit(1 if bad else 0)


## [the light round the middle, how many pixels wide it is]
func _light(img: Image) -> Array:
	var mid := img.get_size() / 2
	var sum := 0.0
	var left := 999
	var right := -999
	for x in range(-HALF, HALF):
		for y in range(-HALF, HALF):
			var v := img.get_pixel(mid.x + x, mid.y + y).get_luminance()
			sum += v
			if v > 0.03:
				left = mini(left, x)
				right = maxi(right, x)
	return [sum, maxi(right - left + 1, 0)]
