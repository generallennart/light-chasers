extends Node
## Dev: what an enemy ship looks like from the pilot's seat, held still in four
## poses: can you tell what it is? (vision 24 Dec: the shape tells it, no label)
##   -- --offline --bots=0 --scenario=1 --test-mode --no-loading --all-parts
##      --my-ship=Ranger --enemy-ship=X --foe-look=DIR [--foe-far=250] [--foe-dark: no power] [--foe-empty: no rounds]
##      [--foe-shots: strange warheads, heavy rockets and antimatter warheads on their way to you, in three rows]
##      [--foe-pose=stern: only that one, with the time a frame takes]

const POSES := {"bow": Vector3(0.12, 0.45, 0), "flank": Vector3(0.12, PI * 0.5, 0), "stern": Vector3(0.12, PI + 0.45, 0), "above": Vector3(0.7, 0.8, 0)}

var arena: Node
var _dir := ""
var _far := 250.0
var _cloak := -1.0
var _only := ""
var _me: Node3D
var _foe: Node3D
var _pose := Vector3.ZERO


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--foe-look="):
			_dir = a.trim_prefix("--foe-look=")
		elif a.begins_with("--foe-cloak-rest="):   # s its cloak still rests
			_cloak = float(a.trim_prefix("--foe-cloak-rest="))
		elif a.begins_with("--foe-pose="):
			_only = a.trim_prefix("--foe-pose=")
		elif a.begins_with("--foe-far="):
			_far = float(a.trim_prefix("--foe-far="))
	DirAccess.make_dir_recursive_absolute(_dir)
	process_physics_priority = 1000
	_go.call_deferred()


func _physics_process(_delta: float) -> void:
	if _foe == null:
		return
	if _cloak >= 0.0:
		_foe.cloak = 3   # Cloak.RESTING
		_foe.cloak_t = _cloak
	_me.velocity = Vector3.ZERO
	_foe.velocity = Vector3.ZERO
	# Bow on: its nose looks back at us.
	_foe.global_basis = _me.global_basis * Basis(Vector3.RIGHT, _pose.x) * Basis(Vector3.UP, PI + _pose.y)
	_foe.global_position = _me.global_position - _me.global_basis.z * _far + _me.global_basis.y * _far * 0.06


func _go() -> void:
	while _me == null:
		await get_tree().process_frame
		_me = arena.ships.get(arena._aboard())
	for id in arena.ships:
		if arena.ships[id].team != _me.team:
			_foe = arena.ships[id]
	if "--foe-dark" in OS.get_cmdline_user_args():
		var hurt: PackedFloat32Array = _foe.hp.duplicate()
		for i in hurt.size():
			if Defs.family(_foe.types[i]) == "reactor":
				hurt[i] = 0.0
		_foe.hp = hurt
		_foe._repaint_all()
	if "--foe-empty" in OS.get_cmdline_user_args():
		_foe.store.fill(0.0)
	await get_tree().create_timer(3.0).timeout
	for p in POSES:
		if _only != "" and p != _only:
			continue
		_pose = POSES[p]
		if "--foe-shots" in OS.get_cmdline_user_args():
			_shots()
		var f0 := Engine.get_frames_drawn()
		var t0 := Time.get_ticks_usec()
		await get_tree().create_timer(1.2).timeout
		if _only != "":
			var v: SubViewport = arena.controller._split._subs[0]
			# A place on the screen and the ray the mouse sends through it must meet.
			var sv = arena.controller._split
			var worst := 0.0
			for k in 2:
				var cam: Camera3D = sv._cams[k]
				var to: Vector3 = _foe.global_position + _foe.global_basis.x * 6.0
				var at: Vector2 = (sv._project(k, to) - sv._rects[k].position) * (Vector2(sv._subs[k].size) / sv._rects[k].size)
				worst = maxf(worst, cam.project_ray_normal(at).angle_to(to - cam.project_ray_origin(at)))
			print("AIM off by %.4f degrees" % rad_to_deg(worst))
			print("SPACE VIEW %s in a window %s: %.0f ms a frame" % [v.size, get_window().size, (Time.get_ticks_usec() - t0) / 1000.0 / maxi(Engine.get_frames_drawn() - f0, 1)])
		print("FOE LOOK %s draws %d" % [p, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)])
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_dir, p])
	get_tree().quit()


func _shots() -> void:
	var b := _me.global_basis
	var row := 0
	for far: float in [110.0, 200.0, 380.0]:
		var k := 0
		for w in ["rocket_l", "strange_warhead", "antimatter_warhead"]:
			var at: Vector3 = _me.global_position - b.z * far + b.x * (k - 1) * far * 0.16 + b.y * far * (0.30 - 0.11 * row)
			arena._spawn_proj_visual(900000 + row * 10 + k, w, at, b.z * 45.0 + b.x * 12.0, 0, _foe.ship_id, _foe.team, "")
			k += 1
		row += 1
