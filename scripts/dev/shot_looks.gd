extends Node
## Dev aid: renders every projectile look side by side for a close look.
## godot --path . res://scripts/dev/shot_looks.tscn -- --out=/tmp/x.png
func _ready() -> void:
	var root := Node3D.new()
	add_child(root)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("0a0d14")
	env.environment.glow_enabled = true
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.8, 0.6, 0)
	root.add_child(sun)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 0, 95)
	cam.fov = 50
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dist="):
			cam.position.z = float(a.trim_prefix("--dist="))
		elif a.begins_with("--fov="):
			cam.fov = float(a.trim_prefix("--fov="))
	root.add_child(cam)
	var cols := [Color("fffbe8"), Clarity.glow(0).lightened(0.55), Clarity.glow(0), Clarity.glow(1)]
	var weapons := ["laser_lite", "laser_l", "cannon_m", "cannon_l", "rocket_m", "rocket_l"]
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--weapons="):
			weapons = Array(a.trim_prefix("--weapons=").split(","))
	var dense := "--dense" in OS.get_cmdline_user_args()   # dense shells beside the normal cannon looks
	if dense:
		weapons = ["laser_l", "rocket_m", "cannon", "cannon", "cannon_l", "cannon_l"]
	for r in cols.size():
		for c in weapons.size():
			var m := ShotLook.make(weapons[c], cols[r], 1.0, dense and c in [3, 5])
			m.position = Vector3(-80 + c * 28, 27 - r * 18, 0)
			m.rotation.z = PI / 2   # flying left -> right, nose (-Y) to the right
			if "--behind" in OS.get_cmdline_user_args():
				m.rotation = Vector3(PI / 2 - 0.12, 0, 0)   # flying away from you
			root.add_child(m)
			if "--jet" in OS.get_cmdline_user_args():   # a bomb correcting its flight
				m.set_meta("lp", m.position)
				var was := (-m.basis.y).normalized() * 60.0
				ShotLook.side_jet(m, was, was + Vector3(0, 0.2, 0), 1.0 / 60.0)
			if ArtFx.weapon_class(weapons[c])[0] == "missile":
				ArtFx.rocket_exhaust(m, 1.0)
	for k in 8:
		await get_tree().process_frame
	var out := "/tmp/looks.png"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
	get_viewport().get_texture().get_image().save_png(out)
	get_tree().quit()
