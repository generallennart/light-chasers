extends Node3D
## Dev still for SkyBeacons: godot --path . scripts/dev/beacon_test.tscn -- --out=/tmp/b.png

func _ready() -> void:
	var root3 := self
	var cam := Camera3D.new()
	cam.far = 40000.0
	cam.fov = 70.0
	root3.add_child(cam)
	cam.current = true
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.01, 0.012, 0.02)
	root3.add_child(env)
	var b := SkyBeacons.for_scene(root3)
	b.set_beacons([
		{"sys": 1, "name": "Kessel Drift", "dir": Vector3(-0.5, 0.1, -1), "brightness": 1.0},
		{"sys": 2, "name": "Varn", "dir": Vector3(0.3, -0.15, -1), "brightness": 0.5},
		{"sys": 3, "name": "Old Ember", "dir": Vector3(0.7, 0.25, -1), "brightness": 0.1},
		{"sys": 4, "name": "Behind", "dir": Vector3(0, 0, 1), "brightness": 1.0},
	])
	for i in 8:
		await get_tree().process_frame
	var out := "/tmp/beacons.png"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
	get_viewport().get_texture().get_image().save_png(out)
	get_tree().quit()
