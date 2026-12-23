extends Node
## Dev: stills and clips of wrecks (Hulk) from the real rules.
##   -- --offline --bots=0 --scenario=1 --my-ship=Vanguard --enemy-ship=Ranger
##      --wreck-shots=DIR [--wreck-part=out|in|clip] [--wreck-dist=M]
## The kill, the clock from outside, going aboard, the shut down, the blast.

var arena: Node
var _dir := ""
var _me: Node
var _foe: Node
var _hold := false


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--wreck-shots="):
			_dir = a.trim_prefix("--wreck-shots=")
	DirAccess.make_dir_recursive_absolute(_dir)
	_go.call_deferred()


func _physics_process(_d: float) -> void:
	if is_instance_valid(_me) and _me.alive:   # the camera ship stays put, nobody shoots
		_me.velocity = Vector3.ZERO


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, true).timeout


func _still(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_dir, n])
	print("[wreck] %s  clock %.1f" % [n, _foe.wreck if is_instance_valid(_foe) else -9.0])


## Wait for the brightest or the dimmest moment of the swell.
func _beat(k: float) -> void:
	for i in 600:
		var g: float = _foe._hulk.glow if is_instance_valid(_foe) and _foe._hulk else k
		if (g >= k) if k > 0.7 else (g <= k):
			return
		await get_tree().process_frame


func _press(action: String, down: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = Keybinds.key(action)
	ev.keycode = Keybinds.key(action)
	ev.pressed = down
	Input.parse_input_event(ev)


func _part(fam: String) -> int:
	for i in _foe.types.size():
		if Defs.family(_foe.types[i]) == fam:
			return i
	return -1


func _kill_cockpit() -> void:
	ShipSystems.mark_foe_hit(_foe, _me.team)
	for i in _foe.types.size():
		if Defs.family(_foe.types[i]) in Defs.BRAINS:
			_foe._hurt(i, 9999.0, arena)
	_foe._check_destroyed(arena)


func _lock() -> void:
	arena.lock_target(_me.ship_id, _foe.ship_id)
	await _wait(0.3)
	for down in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_RIGHT
		ev.pressed = down
		ev.position = Vector2(640, 360)
		Input.parse_input_event(ev)
		await _wait(0.1)


func _go() -> void:
	var part := "out"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--wreck-part="):
			part = a.trim_prefix("--wreck-part=")
	await _wait(3.0)
	_me = arena.ships[arena.crew[1].ship]
	for id in arena.ships:
		if arena.ships[id].team != _me.team:
			_foe = arena.ships[id]
	# Side by side at a fighting distance, the foe's hatch side toward us.
	_me.global_transform = Transform3D(Basis.IDENTITY, Vector3(0, 300, 0))
	_foe.global_transform = Transform3D(Basis(Vector3.UP, 0.9), Vector3(0, 300, -75))
	_foe.velocity = Vector3.ZERO
	await _wait(1.0)
	if part != "in":
		_foe.global_position = Vector3(26, 322, -62)   # beside our own ship on the screen
		_foe.global_basis = Basis(Vector3.UP, 2.4)
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--wreck-dist="):
				_foe.global_position = _me.global_position + (_foe.global_position - _me.global_position).normalized() * float(a.trim_prefix("--wreck-dist="))
		await _wait(0.5)
	if part == "clip":
		_kill_cockpit()
		await _wait(1.0)
		await _lock()
		await _wait(6.0)
		_foe.wreck = 14.0   # the middle of the minute is left out
		await _wait(19.0)
		get_tree().quit(0)
		return
	_kill_cockpit()
	await _wait(1.0)
	if part == "out":
		await _still("30_the_kill")
		await _lock()
		await _wait(4.0)
		await _beat(0.97)
		await _still("31_running_hot_bright")
		await _beat(0.48)
		await _still("32_running_hot_dim")
		_foe.wreck = 0.0
		await _wait(2.5)
		await _still("33_shut_down")
		_foe.wreck = 0.6
		await _wait(1.2)
		await _still("34_blows")
		await _wait(4.0)
		await _still("35_scrap")
	else:
		await _wait(5.0)
		var hatch: Variant = null
		for k in _foe.doors:
			if ShipInterior.is_hatch(k):
				hatch = k
		arena._put_on_foot(1, _foe.ship_id, ShipInterior.tile_center(ShipInterior.nearest_walkable(_foe, Vector3i(hatch.x, hatch.y, hatch.z))))
		arena.crew[1]["suit"] = 74.0
		arena._sync_crew.rpc(arena.crew)
		await _wait(2.5)
		await _still("40_aboard_by_the_hatch")
		var r := _part("reactor")
		arena._put_on_foot(1, _foe.ship_id, ShipInterior.tile_center(ShipInterior.nearest_walkable(_foe, _foe.cells[r])))
		await _wait(2.0)
		await _still("41_at_the_reactor")
		_foe.wreck = 8.0
		await _wait(0.6)
		_press("use", true)
		await _wait(3.0)
		await _still("42_shutting_down_last_seconds")
		await _wait(3.0)
		_press("use", false)
		await _wait(0.6)
		await _still("43_safe")
	get_tree().quit(0)
