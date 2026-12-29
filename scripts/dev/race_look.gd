extends Node
## Art dev still: the races side by side on a deck floor in work light.
##   godot --path . scripts/dev/race_look.tscn -- --out=/tmp/races.png
##     [--view=crew|close|front|side|wall] [--races=human,rock,...] [--team=0] [--t=0.35]
## crew = every race (columns) in every pose (rows), as big as the crew view
## shows them (about 120 px); close = one row, bigger, --pose=NAME.

const POSES := ["idle", "walk", "carry8", "sit", "repair", "reach", "seal", "spray"]


func _arg(key: String, def: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--%s=" % key):
			return a.get_slice("=", 1)
	return def


func _ready() -> void:
	var team := int(_arg("team", "0"))
	var races := _arg("races", ",".join(Skill.RACES.keys())).split(",")
	var view := _arg("view", "crew")
	var t := float(_arg("t", "0.35"))
	var poses: Array = POSES if view == "crew" else [_arg("pose", "idle")]
	if view == "crew" and _arg("pose", "") != "":
		poses = Array(_arg("pose", "").split(","))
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
	if _arg("dark", "") != "":   # a room without power
		sun.light_energy = 0.08
		e.ambient_light_energy = 0.12
	sun.shadow_enabled = true
	root.add_child(sun)
	var floor_m := StandardMaterial3D.new()
	floor_m.albedo_color = Color(0.42, 0.42, 0.41) if _arg("film", "") == "" else Color(0.16, 0.16, 0.165)
	var fl := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(60, 60)
	fl.mesh = pm
	fl.material_override = floor_m
	root.add_child(fl)
	var gap := 2.0 if view == "crew" else 1.5
	for r in poses.size():
		for k in races.size():
			if view == "wall":
				# As close as a body gets to a wall or a shut door: standing,
				# turned along it, and gliding off a metre further.
				for w in 3:
					var spot := Vector3(0, 0.9, (w - 1) * 2.2 + 2.2 * 3 * (k - (races.size() - 1) * 0.5))
					var fig := _figure(team, races[k], "walk" if w == 2 else "idle", t, spot - Vector3(0, 0, 1.0 if w == 2 else 0.0))
					fig.rotation.y = PI / 2.0 if w == 1 else 0.0
					root.add_child(fig)
					var leaf := MeshInstance3D.new()
					var lb := BoxMesh.new()
					lb.size = Vector3(1.4, 1.3, 0.07)
					leaf.mesh = lb
					leaf.position = spot + Vector3(0, -0.25, 0.35)
					root.add_child(leaf)
				continue
			var at := Vector3((k - (races.size() - 1) * 0.5) * gap, 0.9, (r - (poses.size() - 1) * 0.5) * 2.6)
			root.add_child(_figure(team, races[k], poses[r], t, at))
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.far = 100.0
	root.add_child(cam)
	var dir := {"crew": Vector3(0, 1.0, 1.0), "close": Vector3(0, 1.0, 1.0), "front": Vector3(-0.35, 0.22, -1), "side": Vector3(-1, 0.1, 0.02), "wall": Vector3(-1, 0.25, 0.0)}[view] as Vector3
	cam.size = 720.0 / 85.0 if view == "crew" else (2.6 if view == "side" else races.size() * gap * 0.62)
	if view == "crew" and poses.size() > 4:
		cam.size *= poses.size() / 4.0
	if view == "wall":
		cam.size = races.size() * 6.6 * 0.5625
	cam.look_at_from_position(Vector3(0, 0.85, 0) + dir.normalized() * 30.0, Vector3(0, 0.85, 0))
	cam.make_current()
	if _arg("film", "") != "":
		await _film(root, team)
		get_tree().quit()
		return
	for i in 8:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var out := _arg("out", "/tmp/races.png")
	get_viewport().get_texture().get_image().save_png(out)
	print("RACE LOOK ", out)
	get_tree().quit()


## --film=1 with --write-movie X.avi --fixed-fps 30 --view=crew: both drones walk
## across, do their work, lose their power and get it back, and fall apart.
func _film(root: Node3D, team: int) -> void:
	for c in root.get_children():
		if c is Node3D and not (c is Light3D or c is Camera3D or c is WorldEnvironment or c is MeshInstance3D):
			c.queue_free()
	var figs := [WalkerArt.figure(team, "mend"), WalkerArt.figure(team, "watch")]
	for k in 2:
		root.add_child(figs[k])
		figs[k].rotation.y = -PI / 2.0
	var mates := []   # a crewmate, a pirate and a player beside them; the two small ones fall
	for k in 3:
		var m := RoomArt.crew_figure([team, Sides.PIRATE, team][k], "mate" if k < 2 else "human")
		root.add_child(m)
		m.rotation.y = -PI / 2.0
		mates.append(m)
	var gone := 0.0
	for f in 330:
		var t := f / 30.0
		var state := "walk" if t < 2.4 else ("work" if t < 5.0 else ("off" if t < 7.0 else ("stand" if t < 8.0 else "gone")))
		if state == "walk":
			gone += BayDrones.PACE / 30.0
		for k in 2:
			if f == 240:
				WalkerArt.fall_apart(figs[k])
			elif state != "gone":
				figs[k].position = Vector3(gone - 5.5, 0.9, -1.7 + 3.4 * k)
				WalkerArt.pose(figs[k], ["mend", "aim"][k] if state == "work" else state, t, gone, 1.0 / 30.0)
				if k == 1 and f in [110, 140]:
					WalkerArt.fired(figs[k], t)
		for k in 3:
			if f == 240 and k < 2:
				RoomArt.crew_fall(mates[k], 0.0)
			elif f < 240 or k == 2:
				mates[k].position = Vector3(gone - 5.5, 0.9, [-3.4, 0.0, 3.4][k])
				var idle := state in ["off", "stand", "gone"]
				RoomArt.crew_pose(mates[k], "idle" if idle else state, BayDrones.PACE if state == "walk" else 0.0, t)
		await get_tree().process_frame


## "mend" and "watch" among the races = the drones; their work is "repair".
func _drone(team: int, kind: String, pose: String, t: float, at: Vector3) -> Node3D:
	var fig := WalkerArt.figure(team, kind)
	fig.position = at
	var state: String = {"idle": "stand", "repair": "mend" if kind == "mend" else "aim"}.get(pose, pose)
	for k in 60:
		WalkerArt.pose(fig, state, t + k * 0.03, t, 0.03)
	return fig


func _figure(team: int, race: String, pose: String, t: float, at: Vector3) -> Node3D:
	if race in ["mend", "watch"]:
		return _drone(team, race, pose, t, at)
	var fig := RoomArt.crew_figure(team, race)
	fig.position = at
	match pose:
		"core0", "core1", "core2", "core3":   # wearing that team's Core
			load("res://scripts/combat/combat_arena.gd")._wear_core(fig, int(pose.right(1)))
			RoomArt.crew_pose(fig, "walk", 4.0, t)
		"carry8", "carry12":
			RoomArt.crew_hold(fig, CrewProps.make_stack("cell", int(pose.trim_prefix("carry"))), "pile")
			RoomArt.crew_pose(fig, "walk", 4.0, t)
		"walk":
			RoomArt.crew_pose(fig, "walk", 4.0, t)
		"sit", "sit_work":
			var chair := MeshInstance3D.new()
			var b := BoxMesh.new()
			b.size = Vector3(0.6, 0.45, 0.6)
			chair.mesh = b
			chair.position = Vector3(0, -0.58 - 0.225, 0.05)
			var m := StandardMaterial3D.new()
			m.albedo_color = Color(0.25, 0.26, 0.28)
			chair.material_override = m
			fig.add_child(chair)
			fig.position.y = 0.45 + 0.58
			RoomArt.crew_pose(fig, pose, 0.0, t)
		"repair", "reach", "seal":
			RoomArt.crew_hold(fig, CrewProps.make_stack("repair_tool", 1), "hand_r")
			RoomArt.crew_pose(fig, "work" if pose == "repair" else pose, 0.0, t)
		"spray":
			RoomArt.crew_hold(fig, CrewProps.make_stack("extinguisher", 1), "carry")
			RoomArt.crew_pose(fig, "spray", 0.0, t)
		_:
			RoomArt.crew_pose(fig, "idle", 0.0, 0.0)
	return fig
