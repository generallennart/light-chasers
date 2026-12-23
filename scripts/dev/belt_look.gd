extends Node3D
## Stills of standing belts and rock rings without a match (art): the real
## generated belt, its boulders and its far field, a plain star in the middle.
## xvfb-run godot --rendering-driver opengl3 --path . --resolution 1280x720
##   res://scripts/dev/belt_look.tscn -- --types=rich,shattered,protoplanetary
##   --views=gate,open,outside,face,inside --out=/tmp/b --seed=3 [--shot-belt-back=M] [--bench]

const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")

class FakeGalaxy extends Node:
	var data := {}
	func system(id: int) -> Dictionary:
		for s in data.systems:
			if int(s.id) == id:
				return s
		return {}


func _opt(k: String, d: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--" + k + "="):
			return a.trim_prefix("--" + k + "=")
	return d


func _ready() -> void:
	Quality.load_settings()
	var we := WorldEnvironment.new()
	we.environment = Environment.new()
	we.environment.background_mode = Environment.BG_COLOR
	we.environment.background_color = Color(0.004, 0.005, 0.009)
	we.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	we.environment.ambient_light_color = Color(0.5, 0.55, 0.65)
	we.environment.ambient_light_energy = 0.25
	add_child(we)
	var cam := Camera3D.new()
	cam.fov = 60.0
	cam.far = 150000.0
	add_child(cam)
	cam.make_current()
	for t in _opt("types", "rich").split(","):
		await _type(t, cam)
	get_tree().quit()


func _type(t: String, cam: Camera3D) -> void:
	var fake := FakeGalaxy.new()
	add_child(fake)
	var sys: Dictionary = {}
	var belt: Dictionary = {}
	for sd in range(int(_opt("seed", "3")), int(_opt("seed", "3")) + 12):
		fake.data = Gen.generate(sd, {"teams": 2, "systems": 4, "system_types": [t, t, t, t]}, 6)
		for s in fake.data.systems:
			if s.type != t:
				continue
			for f in s.features:
				if str(f.kind) == "belt" and BeltField.is_wall(f) and belt.is_empty():
					sys = s
					belt = f
		if not belt.is_empty():
			print("[belt] %s seed %d %s: %.0f-%.0f m of %.0f, half height %.0f, arcs %s, shards %d" % [t, sd, sys.name,
				float(belt.inner), float(belt.radius), Gen.radius_of(sys), BeltField.half_h(belt), belt.get("arcs", []), belt.get("shards", []).size()])
			break
	if belt.is_empty():
		print("[belt] %s: no standing belt in 12 seeds" % t)
		return
	sys = sys.duplicate()
	sys["offset"] = Vector3.ZERO
	for i in fake.data.systems.size():
		if int(fake.data.systems[i].id) == int(sys.id):
			fake.data.systems[i] = sys
	var field := BeltField.new(fake)
	var node := PhenomenaArt.belt(belt, hash([int(sys.id), int(belt.mid)]), sys)
	node.add_child(BeltBoulders.make(field, int(sys.id)))
	add_child(node)
	var sun := OmniLight3D.new()
	sun.omni_range = 1.0e6
	sun.omni_attenuation = 0.0
	sun.light_energy = 1.6
	add_child(sun)
	var ball := MeshInstance3D.new()
	ball.mesh = SphereMesh.new()
	ball.scale = Vector3.ONE * 7000.0
	var bm := StandardMaterial3D.new()
	bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bm.albedo_color = Color(1.0, 0.86, 0.6)
	ball.material_override = bm
	add_child(ball)
	for v in _opt("views", "gate,open,outside,face,inside").split(","):
		var spot := BeltField.view_spot(sys, belt, v)
		cam.position = spot[0]
		cam.look_at(spot[1], Vector3.UP)
		for i in 5:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s_%s_%s.png" % [_opt("out", "/tmp/belt"), t, v])
		if "--bench" in OS.get_cmdline_user_args():
			var rf := node.find_child("RingField", true, false) as Node3D
			var ms := [0.0, 0.0]
			for r in 6:
				for on in 2:
					rf.set_process(on == 1)
					rf.visible = on == 1
					await get_tree().process_frame
					var t0 := Time.get_ticks_usec()
					for i in 4:
						await get_tree().process_frame
					ms[on] += (Time.get_ticks_usec() - t0) / 24000.0
			rf.set_process(true)
			print("BENCH %s %s: without the far field %.0f ms, with %.0f ms" % [t, v, ms[0], ms[1]])
	for n in [node, sun, ball, fake]:
		n.queue_free()
	await get_tree().process_frame
