extends Node
## Art dev still: a spacer seated, a working drone and a broken husk side by
## side at consoles, from a walking-distance view (crew capture-b ask).
##   godot --path . scripts/dev/drone_look.tscn -- --out=/tmp/drone.png [--team=1]

func _ready() -> void:
	var out := "/tmp/drone.png"
	var team := 1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		elif a.begins_with("--team="):
			team = int(a.trim_prefix("--team="))
	var root := Node3D.new()
	add_child(root)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.08, 0.09, 0.1)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.55, 0.57, 0.62)
	e.ambient_light_energy = 0.7
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-1.0, 0.5, 0)
	sun.light_energy = 1.1
	root.add_child(sun)
	var floor_m := StandardMaterial3D.new()
	floor_m.albedo_color = Color(0.62, 0.62, 0.6)
	var fl := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(12, 6)
	fl.mesh = pm
	fl.material_override = floor_m
	root.add_child(fl)
	var con_m := StandardMaterial3D.new()
	con_m.albedo_color = Color(0.35, 0.37, 0.4)
	var chair_m := StandardMaterial3D.new()
	chair_m.albedo_color = Color(0.25, 0.26, 0.28)
	for k in 3:
		var x := -2.6 + k * 2.6
		var con := MeshInstance3D.new()
		var cb := BoxMesh.new()
		cb.size = Vector3(1.2, 0.9, 0.5)
		con.mesh = cb
		con.material_override = con_m
		con.position = Vector3(x, 0.45, -1.0)
		root.add_child(con)
		var ch := MeshInstance3D.new()
		var chb := BoxMesh.new()
		chb.size = Vector3(0.6, 0.45, 0.6)
		ch.mesh = chb
		ch.material_override = chair_m
		ch.position = Vector3(x, 0.225, 0.0)
		root.add_child(ch)
		var fig: Node3D
		if k == 0:
			fig = RoomArt.crew_figure(team)
			fig.position = Vector3(x, 0.45 + 0.58, 0.0)
			root.add_child(fig)
			RoomArt.crew_pose(fig, "sit", 0.0, 0.0)
		else:
			fig = RoomArt.drone_figure(team)
			fig.position = Vector3(x, 0.45 + 0.58, 0.0)
			root.add_child(fig)
			RoomArt.drone_pose(fig, "work" if k == 1 else "broken", 0.6)
	var cam := Camera3D.new()
	cam.fov = 50.0
	root.add_child(cam)
	var front := "--front" in OS.get_cmdline_user_args()
	if front:
		cam.look_at_from_position(Vector3(1.2, 3.4, -5.8), Vector3(0, 0.8, 0), Vector3.UP)
	else:
		cam.look_at_from_position(Vector3(1.5, 5.5, 6.5), Vector3(0, 0.6, -0.3), Vector3.UP)
	cam.make_current()
	for i in 8:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out)
	print("DRONE LOOK ", out)
	get_tree().quit()
