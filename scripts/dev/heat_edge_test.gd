extends Node3D
## Dev still for HeatEdge: godot --path . scripts/dev/heat_edge_test.tscn -- --out=/tmp/h --in=1.0

func _ready() -> void:
	var out := "/tmp/heat"
	var amt := 1.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="): out = a.trim_prefix("--out=")
		elif a.begins_with("--in="): amt = float(a.trim_prefix("--in="))
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.02, 0.02, 0.035)
	add_child(env)
	var cam := Camera3D.new()
	add_child(cam)
	cam.current = true
	var s := MeshInstance3D.new()
	s.mesh = SphereMesh.new()
	s.position = Vector3(0, 0, -6)
	add_child(s)
	Clarity.prominence_in = amt
	HeatEdge.tick(self)
	var shots := [60, 90, 150]   # frames (at --fixed-fps 60 or a movie's rate)
	var f0 := Engine.get_process_frames()
	for i in shots.size():
		while Engine.get_process_frames() - f0 < shots[i]:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png("%s_%d.png" % [out, i])
	get_tree().quit()
