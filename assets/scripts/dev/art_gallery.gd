extends Node3D
## Art check: renders every part (blue, red, wreck, interior machine) to a PNG.
## xvfb-run -a -s "-screen 0 1600x900x24" godot --rendering-driver opengl3 --path . \
##   --resolution 1600x900 res://assets/scenes/art_gallery.tscn -- --out=/tmp/gallery.png [--mode=parts|fx|world|ship]

const TYPES := ["hull", "armor", "helm", "bridge", "command", "reactor", "thruster", "shield",
	"laser", "cannon", "rocket", "pd", "clone", "medbay", "pod"]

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
	_env()
	# 5 x 3 grid; per type: blue part, red part, wreck, interior machine.
	for i in TYPES.size():
		var gx := (i % 5 - 2) * 5.0
		var gz := (i / 5 - 1) * 2.6
		for k in 4:
			var team := 0 if k == 0 else 1
			var p: Dictionary
			if k == 3:
				p = Art.machine(TYPES[i], 0)
				var floor_box := MeshInstance3D.new()
				var bm := BoxMesh.new()
				bm.size = Vector3(1, 0.02, 1)
				floor_box.mesh = bm
				floor_box.position = Vector3(gx + k * 1.15 - 1.7, -0.51, gz)
				root3d.add_child(floor_box)
			else:
				p = Art.make_part(TYPES[i], team, Art.body_material(Clarity.hull(team)))
			p.root.position += Vector3(gx + k * 1.15 - 1.7, 0, gz)
			if k == 2:
				Art.set_wrecked(p, true)
			if p.barrel:
				p.barrel.rotation.y = 0.6
			root3d.add_child(p.root)
		var l := Label3D.new()
		l.text = TYPES[i]
		l.position = Vector3(gx, 0.2, gz + 0.95)
		l.rotation_degrees.x = -60
		l.pixel_size = 0.005
		root3d.add_child(l)
	cam.position = Vector3(0, 12.5, 8.5)
	cam.look_at(Vector3(0, 0, 0.3))
	cam.fov = 50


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
	_env(Color("05060a"))
	shot_at = 40


func _ship() -> void:
	_env()


func _process(_delta: float) -> void:
	frames += 1
	if mode == "fx" and frames == 2:
		ArtFx.explosion(root3d, Vector3(-12, 0, -30), 3.0)
		ArtFx.explosion(root3d, Vector3(10, 0, -30), 9.0)
		cam.position = Vector3(0, 4, 10)
		cam.look_at(Vector3(0, 0, -30))
	if frames == shot_at:
		var img := get_viewport().get_texture().get_image()
		img.save_png(out)
		print("saved ", out)
		get_tree().quit()
