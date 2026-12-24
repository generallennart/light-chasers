extends Node3D
## Art check: renders every part (blue, red, wreck, interior machine) to a PNG.
## xvfb-run -a -s "-screen 0 1600x900x24" godot --rendering-driver opengl3 --path . \
##   --resolution 1600x900 res://assets/scenes/art_gallery.tscn -- --out=/tmp/gallery.png [--mode=parts|fx|world|ship]

const CombatShip := preload("res://scripts/combat/combat_ship.gd")
const TYPES := ["hull", "armor", "helm", "bridge", "command", "reactor", "thruster", "shield",
	"laser", "cannon", "rocket", "pd", "medbay", "medbay_s", "pod"]

var out := "/tmp/gallery.png"
var mode := "parts"
var frames := 0
var root3d: Node3D
var cam: Camera3D
var shot_at := 8


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
		if a.begins_with("--mode="):
			mode = a.substr(7)
		if a.begins_with("--frames="):
			shot_at = int(a.substr(9))
	root3d = Node3D.new()
	add_child(root3d)
	cam = Camera3D.new()
	root3d.add_child(cam)
	match mode:
		"parts": _parts()
		"world": _world()
		"fx": _fx()
		"ship": _ship()
		"shots": _shots()
		"crew": _crew()
		"poses": _poses()
		"station": _station()
		"fx2": _fx2()
		"tractor": _tractor()
		"room": _room()
		"cutaway": _cutaway()
		"icons": _icons()


func _env(bg := Color("0b0d14")) -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = bg
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color("39425c")
	e.ambient_light_energy = 0.6
	e.glow_enabled = true
	env.environment = e
	root3d.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	sun.light_energy = 1.3
	root3d.add_child(sun)


func _parts() -> void:
	# Every module type: blue part (left), red part, wreck (right). --only=a,b
	WorldArt.build(root3d, {"mood": "common", "seed": 7, "sun_dir": Vector3(0.5, 0.8, 0.6)})
	var types: Array = Defs.MODULES.keys()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			types = Array(a.substr(7).split(","))
	var cols := mini(4, types.size())
	var rows := int(ceil(types.size() / float(cols)))
	for i in types.size():
		var gx := (i % cols - (cols - 1) / 2.0) * 7.5
		var gz := (i / cols - (rows - 1) / 2.0) * 5.0
		var nat := Art.native(types[i])
		var w := float(maxi(nat.x, 1))
		for k in 3:
			var team := 0 if k == 0 else 1
			var p := Art.make_part(types[i], team, Art.body_material(Clarity.hull(team)), Vector3.ZERO, nat)
			var step := clampf(w + 0.3, 1.25, 3.3)
			p.root.position = Vector3(gx + (k - 1) * step * (0.75 if w > 1 else 1.0), 0, gz)
			if w > 1:
				p.root.scale = Vector3.ONE * 0.7
			if k == 2:
				Art.set_wrecked(p, true)
			if p.barrel:
				p.barrel.rotation.y = 0.6
			root3d.add_child(p.root)
		var l := Label3D.new()
		l.text = types[i]
		l.position = Vector3(gx, 0.0, gz + 1.9)
		l.rotation_degrees.x = -60
		l.pixel_size = 0.008
		root3d.add_child(l)
	cam.position = Vector3(0, 12.0 + rows * 5.0, 9.0 + rows * 3.5)
	cam.look_at(Vector3(0, 0, 0.6))
	cam.fov = 50
	cam.far = 20000


func _world() -> void:
	var mood := "common"
	var yaw := 0.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--mood="):
			mood = a.substr(7)
		if a.begins_with("--yaw="):
			yaw = float(a.substr(6))
	WorldArt.build(root3d, {"mood": mood, "seed": 7})
	var rocks := []
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for i in 40:
		rocks.append([Vector3(rng.randf_range(-150, 150), rng.randf_range(-40, 40), rng.randf_range(-260, -40)), rng.randf_range(3.0, 14.0)])
	WorldArt.populate_rocks(root3d, rocks, mood)
	for i in 5:
		var p := Art.make_part(["hull", "shield", "cannon", "thruster", "reactor"][i], i % 2, Art.body_material(Clarity.hull(i % 2)))
		p.root.position = Vector3(-4 + i * 2, 0, -14)
		root3d.add_child(p.root)
	cam.position = Vector3(0, 4, 0)
	cam.rotation.y = yaw
	cam.far = 20000


func _fx() -> void:
	# Ship deaths side by side: a small ship and a Behemoth (Lighthouse).
	# --design=NAME picks the big one. Writes out_1..out_5 over 7 seconds.
	WorldArt.build(root3d, {"mood": "common", "seed": 7})
	var design := "Lighthouse"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--design="):
			design = a.substr(9)
	var small := CombatShip.new()
	small.setup({"id": 1, "team": 0, "design": "Dart", "pos": Vector3(-70, 0, -40)})
	root3d.add_child(small)
	var big := CombatShip.new()
	big.setup({"id": 2, "team": 1, "design": design, "pos": Vector3(30, 0, -90)})
	root3d.add_child(big)
	small.set_view_team(0)
	big.set_view_team(0)
	cam.position = Vector3(-20, 45, 90)
	cam.look_at(Vector3(-10, 0, -70))
	cam.far = 20000
	await get_tree().create_timer(0.6).timeout
	_save(out.replace(".png", "_0.png"))
	ArtFx.ship_death(root3d, small)
	ArtFx.ship_death(root3d, big)
	var times := [0.4, 1.2, 2.6, 3.6, 4.6, 6.5]
	var t0 := 0.0
	for i in times.size():
		await get_tree().create_timer(times[i] - t0).timeout
		t0 = times[i]
		_save(out.replace(".png", "_%d.png" % (i + 1)))
	get_tree().quit()


func _save(path: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	print("saved ", path)


func _ship() -> void:
	# One ship close up: --design=NAME (presets or user://designs), --yaw=DEG.
	WorldArt.build(root3d, {"mood": "common", "seed": 7})
	var design := "Ranger"
	var yaw := 35.0
	var team := 0
	var dist := 0.0   # --dist=M: camera at M metres with a narrow lens (target window look)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--team="):
			team = int(a.substr(7))
		if a.begins_with("--dist="):
			dist = float(a.substr(7))
		if a.begins_with("--design="):
			design = a.substr(9)
		if a.begins_with("--yaw="):
			yaw = float(a.substr(6))
	var s := CombatShip.new()
	s.setup({"id": 1, "team": team, "design": design, "pos": Vector3.ZERO})
	root3d.add_child(s)
	s.set_view_team(0)
	if "--empty" in OS.get_cmdline_user_args():   # no rounds aboard
		s.store.fill(0.0)
	var mid := Vector3.ZERO
	for i in s.cells.size():
		mid += s.cell_pos(i) / s.cells.size()
	var r := 8.0
	for i in s.cells.size():
		r = maxf(r, (s.cell_pos(i) - mid).length() + 3.0)
	cam.position = mid + Vector3(sin(deg_to_rad(yaw)), 0.7, cos(deg_to_rad(yaw))) * r * 1.5
	cam.fov = 45
	if dist > 0.0:
		cam.position = mid + Vector3(sin(deg_to_rad(yaw)), 0.5, cos(deg_to_rad(yaw))).normalized() * dist
		cam.fov = rad_to_deg(2.0 * atan(r * 1.3 / dist))
	cam.look_at(mid)
	cam.far = 20000


func _process(_delta: float) -> void:
	frames += 1
	if mode == "icons":
		_icon_step()
		return
	if frames == shot_at and mode != "fx":
		var img := get_viewport().get_texture().get_image()
		img.save_png(out)
		print("saved ", out)
		get_tree().quit()


func _shots() -> void:
	# Every weapon's projectile in flight, side by side; --view=side|chase.
	WorldArt.build(root3d, {"mood": "common", "seed": 7})
	var view := "side"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--view="):
			view = a.substr(7)
	var names := ["laser_lite", "laser", "laser_m", "laser_l", "cannon", "cannon_l", "rocket", "rocket_l"]
	var cols := [Color("fffbe8"), Color("ff4a1c"), Color("38c0ff")]
	for i in names.size():
		for j in cols.size():
			var m := ShotLook.make(names[i], cols[j], 1.0)
			root3d.add_child(m)
			m.position = Vector3((j - 1) * 45.0, (i - 3.5) * -9.0, 0) if view == "side" else Vector3((i - 3.5) * 9.0, (j - 1) * 8.0, -60.0 - i * 20.0)
			var dir := Vector3.RIGHT if view == "side" else Vector3.FORWARD
			m.look_at(m.position + dir, Vector3.UP if view == "side" else Vector3.UP)
			m.rotate_object_local(Vector3.RIGHT, PI / 2)
			if "rocket" in names[i]:
				ArtFx.rocket_exhaust(m, 1.0)
	if view == "side":
		cam.position = Vector3(0, 0, 120)
		cam.look_at(Vector3.ZERO)
	else:
		cam.position = Vector3(0, 6, 20)
		cam.look_at(Vector3(0, 0, -100))
	cam.far = 20000


func _crew() -> void:
	# Crew avatars of all four teams, standing and mid-stride.
	WorldArt.build(root3d, {"mood": "common", "seed": 7})
	for t in 4:
		for k in 2:
			var av := Art.avatar(t)
			root3d.add_child(av.root)
			av.root.position = Vector3((t * 2 + k - 3.5) * 0.9, 0, 0)
			av.root.rotation.y = PI + (0.5 if k else -0.3)
			Art.avatar_pose(av, 1.2, float(k))
	cam.position = Vector3(0, 0.6, 5.2)
	cam.look_at(Vector3(0, 0, 0))
	cam.fov = 50


func _fx2() -> void:
	# beam-in (teleport) and shot pops, mid-effect; plus the new part models.
	WorldArt.build(root3d, {"mood": "common", "seed": 7, "sun_dir": Vector3(0.5, 0.6, 0.6)})
	var av := Art.avatar(0)
	av.root.position = Vector3(-4, 0.9, 0)
	root3d.add_child(av.root)
	ArtFx.beam_in(root3d, Vector3(-4, 0, 0), 3.0, 1.2)
	for k in 3:
		ArtFx.shot_pop(root3d, Vector3(2 + k * 3, 3, -2), 0.6 + 0.4 * k)
	var x := -10.0
	for t in ["laser_rapid", "teleporter", "teleporter_l", "dock_spike"]:
		var p := Art.make_part(t, 0, Art.body_material(Color(0.6, 0.6, 0.6)))
		p.root.scale = Vector3.ONE * 3.0
		p.root.position = Vector3(x, 1.5, 4)
		root3d.add_child(p.root)
		x += 4.0
	cam.position = Vector3(0, 6, 12)
	cam.look_at(Vector3(-1, 1.5, 0))
	cam.fov = 50


func _tractor() -> void:
	# Collector part with three tractor beams pulling ore chunks in.
	WorldArt.build(root3d, {"mood": "common", "seed": 7, "sun_dir": Vector3(0.5, 0.6, 0.6)})
	var p := Art.make_part("collector", 0, Art.body_material(Color(0.6, 0.6, 0.6)))
	p.root.scale = Vector3.ONE * 3.0
	root3d.add_child(p.root)
	for to in [Vector3(-14, 6, -20), Vector3(10, 3, -26), Vector3(2, 10, -12)]:
		var rock := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 1.2
		sm.height = 2.4
		rock.mesh = sm
		rock.position = to
		root3d.add_child(rock)
		var b := ArtFx.tractor_beam()
		root3d.add_child(b)
		ArtFx.tractor_set(b, Vector3(0, 1.2, 0), to)
	cam.position = Vector3(16, 12, 14)
	cam.look_at(Vector3(0, 3, -10))
	cam.fov = 55


func _station() -> void:
	WorldArt.build(root3d, {"mood": "common", "seed": 7, "sun_dir": Vector3(0.5, 0.6, 0.6)})
	var st := StationArt.merchant()
	root3d.add_child(st)
	var d := 150.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dist="):
			d = float(a.substr(7))
	cam.position = Vector3(0.5, 0.35, 1.0).normalized() * d
	cam.look_at(Vector3.ZERO)
	cam.fov = 50
	cam.far = 20000


func _poses() -> void:
	# Close-camera check: every work pose with its prop, plus rack and socket.
	# --view=side|back|top
	WorldArt.build(root3d, {"mood": "common", "seed": 7})
	var floor := MeshInstance3D.new()
	var fb := BoxMesh.new()
	fb.size = Vector3(14, 0.1, 6)
	floor.mesh = fb
	floor.position.y = -0.95
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.32, 0.33, 0.35)
	floor.material_override = fm
	root3d.add_child(floor)
	var rows := [["", 0.0, "", ""], ["", 1.0, "", ""], ["shoulder", 0.6, "cell", "shoulder"],
		["shoulder", 0.0, "crate", "shoulder"], ["plug", 0.7, "cell", "hand_r"],
		["repair", 0.0, "repair_tool", "hand_r"], ["extinguish", 0.0, "extinguisher", "carry"],
		["", 0.6, "pile4", "pile"]]
	for i in rows.size():
		var r: Array = rows[i]
		var av := Art.avatar(i % 3)
		root3d.add_child(av.root)
		av.root.position.x += (i - 3.5) * 1.3
		av.root.rotation.y = PI * 0.82
		Art.avatar_pose(av, 1.0, r[1], r[0])
		if r[2] == "pile4":
			# four batteries on the carry frame: 2 x 2, two layers
			for k in 4:
				var c := Art.prop("cell")
				c.position = Vector3(-0.09 + 0.18 * (k % 2), 0.17 + 0.37 * (k / 2), 0.0)
				(av.pile as Node3D).add_child(c)
			(av.frame as Node3D).visible = true
			continue
		if r[2] != "":
			var pr := Art.prop(r[2])
			if r[2] == "cell":
				Art.prop_set_charge(pr, 0.6)
			Art.avatar_hold(av, pr, r[3])
	var rack := Art.cell_rack(4)
	rack.position = Vector3(-2.0, -0.9, -2.0)
	rack.rotation.y = PI
	Art.rack_set(rack, [1.0, 0.45, -1.0, 0.1])
	root3d.add_child(rack)
	for k in 2:
		var sock := Art.cell_socket(4)
		sock.position = Vector3(-0.6 + k * 0.6, 0.2, -2.0)
		Art.socket_set(sock, 3 if k == 0 else 0, 4, k == 1)
		sock.rotation.y = PI
		root3d.add_child(sock)
	var n := 0
	for nm in ["ammo_shell", "ammo_rocket", "crate", "extinguisher", "repair_tool", "cell"]:
		var pr := Art.prop(nm)
		pr.position = Vector3(3.0 + n * 0.55, -0.6, -1.6)
		root3d.add_child(pr)
		n += 1
	var view := "side"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--view="):
			view = a.substr(7)
	match view:
		"top":
			cam.position = Vector3(0, 9, 3)
		"fixtures":
			cam.position = Vector3(-1.0, 1.3, 0.6)
			cam.look_at(Vector3(-1.2, -0.1, -2.0))
			cam.fov = 50
			for c in root3d.get_children():
				if c is Node3D and c.name.contains("Crew"):
					c.visible = false
			return
		"behind":
			# the close crew camera: behind and above the carrying crew
			cam.position = Vector3(3.6, 2.2, -2.2)
			cam.look_at(Vector3(3.9, 0.0, 0.3))
			cam.fov = 50
			return
		"close":
			cam.position = Vector3(0.6, 0.6, 2.6)
			cam.look_at(Vector3(0.0, 0.0, 0))
			cam.fov = 40
			return
		_:
			cam.position = Vector3(0, 1.4, 6.8)
	cam.look_at(Vector3(0, -0.3, -0.6))
	cam.fov = 55


func _room() -> void:
	# A burning room tile with smoke and a crew member, for the interior look.
	WorldArt.build(root3d, {"mood": "common", "seed": 7})
	var floor := MeshInstance3D.new()
	var fb := BoxMesh.new()
	fb.size = Vector3(9, 0.2, 9)
	floor.mesh = fb
	floor.position.y = -1.6
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.35, 0.35, 0.33)
	floor.material_override = fm
	root3d.add_child(floor)
	for x in [-3.0, 0.0, 3.0]:
		var f := ArtFx.room_fire(3.0, 1.0 if x != 3.0 else 0.6)
		f.position = Vector3(x, 0, -1.0)
		root3d.add_child(f)
	var sm := ArtFx.room_smoke(3.0, 0.8)
	sm.position = Vector3(0, 0, -1.0)
	root3d.add_child(sm)
	var av := Art.avatar(0)
	root3d.add_child(av.root)
	av.root.position = Vector3(1.4, -0.6, 1.0)
	av.root.rotation.y = PI * 0.8
	cam.position = Vector3(0, 1.2, 7.5)
	cam.look_at(Vector3(0, -0.2, 0))
	cam.fov = 55


func _cutaway() -> void:
	# Every part as the builder shows it with the roof off: --only=a,b
	_env()
	var types: Array = []
	for t in Defs.MODULES.keys():
		if not Defs.MODULES[t].get("hidden", false):
			types.append(t)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			types = Array(a.substr(7).split(","))
	var cols := 8
	for i in types.size():
		var sz: Vector3i = Defs.MODULES[types[i]].get("size", Vector3i.ONE)
		var n := BuilderArt.cutaway(types[i], 0, Vector3.FORWARD, sz)
		n.position = Vector3((i % cols - (cols - 1) / 2.0) * 3.4, 0, (i / cols) * 3.4)
		root3d.add_child(n)
		var lab := Label3D.new()
		lab.text = types[i]
		lab.font_size = 40
		lab.pixel_size = 0.004
		lab.rotation.x = -PI / 2.0
		lab.position = n.position + Vector3(0, -0.45, 1.15)
		root3d.add_child(lab)
	var rows := int(ceil(types.size() / float(cols)))
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = maxf(cols * 3.4 * 0.6, rows * 3.4 + 2.0)
	cam.position = Vector3(0, 30, (rows - 1) * 3.4 / 2.0 + 6.0)
	cam.look_at(Vector3(0, 0, (rows - 1) * 3.4 / 2.0))


# Top-down 128 px icon per part type (transparent) for the builder's 2D grid:
# --mode=icons --out=DIR
var _icon_types: Array = []
var _icon_i := -1
var _icon_node: Node3D


func _icons() -> void:
	_env()
	get_viewport().transparent_bg = true
	get_window().size = Vector2i(256, 256)
	for t in Defs.MODULES.keys():
		_icon_types.append(t)
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.position = Vector3(0, 20, 0.001)
	cam.look_at(Vector3.ZERO)


func _icon_step() -> void:
	if frames % 4 != 0:
		return
	if _icon_i >= 0 and _icon_node:
		var img := get_viewport().get_texture().get_image()
		img.resize(128, 128, Image.INTERPOLATE_LANCZOS)
		DirAccess.make_dir_recursive_absolute(out)
		img.save_png(out.path_join(_icon_types[_icon_i] + ".png"))
		_icon_node.queue_free()
	_icon_i += 1
	if _icon_i >= _icon_types.size():
		print("saved icons ", _icon_types.size(), " to ", out)
		get_tree().quit()
		return
	var t: String = _icon_types[_icon_i]
	var sz: Vector3i = Defs.MODULES[t].get("size", Vector3i.ONE)
	_icon_node = BuilderArt.cutaway(t, 0, Vector3.FORWARD, sz)
	root3d.add_child(_icon_node)
	cam.size = float(maxi(sz.x, sz.z)) * 1.02
