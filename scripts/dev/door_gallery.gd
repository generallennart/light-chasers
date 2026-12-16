extends Node3D
## Dev picture of the door states (DoorArt) in a wall between two floors,
## seen from the crew camera's height:  -- --out=/tmp/doors.png [--old]
## --old draws today's doors (InteriorSkin frame + leaf) for before/after.
## --four: closed / open / broken / locked at walking distance; --pale floors.
const T := 2.0
var out := "/tmp/doors.png"

func _ready() -> void:
	var old := "--old" in OS.get_cmdline_user_args()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="): out = a.substr(6)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.03, 0.035, 0.05)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.35, 0.38, 0.45)
	env.environment = e
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-1.1, 0.5, 0)
	sun.light_energy = 0.6
	add_child(sun)
	var fm := StandardMaterial3D.new()
	fm.vertex_color_use_as_albedo = true
	fm.albedo_color = Color(0.78, 0.76, 0.72) if "--pale" in OS.get_cmdline_user_args() else Color(0.5, 0.5, 0.52)
	var wm := StandardMaterial3D.new()
	wm.vertex_color_use_as_albedo = true
	wm.albedo_color = Color(0.32, 0.33, 0.36)
	var states := [[DoorArt.OPEN, false, "open"], [DoorArt.CLOSED, false, "closed"], [DoorArt.CLOSED, false, "LOCKED", true], [DoorArt.BROKEN, false, "broken"], [DoorArt.CLOSED, true, "hatch"], [DoorArt.CLOSED, true, "hatch LOCKED", true], [DoorArt.OPEN, true, "hatch open"]]
	if "--four" in OS.get_cmdline_user_args():
		# The four inner-door looks side by side at walking distance.
		states = [[DoorArt.CLOSED, false, "closed"], [DoorArt.OPEN, false, "open"], [DoorArt.BROKEN, false, "broken"], [DoorArt.CLOSED, false, "LOCKED (lockdown)", true]]
	var opening := 1.3
	for i in states.size():
		var x := (i - (states.size() - 1) / 2.0) * T * 1.0
		for z in [-T / 2.0, T / 2.0]:
			var f := MeshInstance3D.new()
			f.mesh = InteriorSkin.floor_plates(T)
			f.material_override = fm
			f.position = Vector3(x, 0, z)
			add_child(f)
		var stub := (T - opening) / 2.0
		for s in [-1, 1]:
			var w := MeshInstance3D.new()
			w.mesh = InteriorSkin.wall(stub, 1.5)
			w.material_override = wm
			w.position = Vector3(x + s * (opening / 2.0 + stub / 2.0), 0, 0)
			add_child(w)
		var st: Array = states[i]
		if old:
			var fr := MeshInstance3D.new()
			fr.mesh = InteriorSkin.door_frame(opening, 1.5)
			fr.material_override = wm
			fr.position = Vector3(x, 0, 0)
			add_child(fr)
			if st[0] != DoorArt.OPEN:
				var lf := MeshInstance3D.new()
				lf.mesh = InteriorSkin.door_leaf(opening, 1.3)
				var lm := StandardMaterial3D.new()
				lm.vertex_color_use_as_albedo = true
				lm.albedo_color = Color(0.62, 0.6, 0.55) if st[0] == DoorArt.CLOSED else Color(0.2, 0.16, 0.14)
				lm.emission_enabled = true
				lm.emission = Color("e69f00")
				lm.emission_energy_multiplier = 0.12
				lf.material_override = lm
				var hh := 1.3 if st[0] == DoorArt.CLOSED else 0.35
				lf.scale.y = hh / 1.3
				lf.position = Vector3(x, hh * 0.5, 0)
				add_child(lf)
		else:
			var d := DoorArt.make(opening, 1.5, st[1])
			d.position = Vector3(x, 0, 0)
			add_child(d)
			DoorArt.set_state(d, st[0], 1.0, st.size() > 3 and st[3])
		var l := Label3D.new()
		l.text = st[2]
		l.pixel_size = 0.006
		l.rotation.x = -PI / 2.0
		l.position = Vector3(x, 0.05, T * 0.85)
		add_child(l)
	var cam := Camera3D.new()
	cam.fov = 50.0
	add_child(cam)
	cam.position = Vector3(0, 9.0, 3.0) if "--top" in OS.get_cmdline_user_args() else Vector3(0, 7.0, 6.2)
	if "--four" in OS.get_cmdline_user_args():
		cam.position = Vector3(0, 4.6, 5.4)   # about the crew camera's height and reach
	cam.look_at(Vector3(0, 0, 0.3))
	cam.make_current()
	for k in 6:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out)
	get_tree().quit()
