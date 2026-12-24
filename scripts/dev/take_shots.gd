extends "res://scripts/dev/wreck_shots.gd"
## Dev: stills of a ship being taken, seen from OUTSIDE (TakeLook, TakeWords).
##   -- --offline --bots=0 --scenario=1 --my-ship=Vanguard --enemy-ship=Ranger
##      --take-shots=DIR [--take-dist=M] [--take-cases=crew,taking,third,...] [--take-bright]
## You are the pilot who brought the boarders; "third" gives the take to a team
## that is neither yours nor the ship's, "gun" looks from a gun seat.


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--take-shots="):
			_dir = a.trim_prefix("--take-shots=")
	DirAccess.make_dir_recursive_absolute(_dir)
	_go.call_deferred()


func _guest(p: int, team: int) -> void:
	var c: Dictionary = arena.crew[1].duplicate(true)
	c.merge({"team": team, "ship": 0, "seat": "", "walk": _foe.ship_id, "hp": Defs.CREW_HP, "dead": 0.0}, true)
	c.erase("capture")
	arena.crew[p] = c


## The take of peer p stands at t seconds.
func _take_at(p: int, t: float) -> void:
	arena.crew[p]["capture"] = {"ship": _foe.ship_id, "need": Defs.CAPTURE_HOLD}
	var hud: Control = arena.controller._cap_hud
	hud._seen[p] = hud._t - t


## Free flight, the sun behind you, the other ship above your own.
func _free_view(dist: float) -> void:
	_me.global_basis = Basis(Vector3.UP, PI)
	_foe.global_position = _me.global_position + Vector3(-26, 26, 62).normalized() * dist
	_foe.global_basis = Basis(Vector3.UP, 0.7) * Basis(Vector3.RIGHT, 0.7)


## The last seconds of a take and the change of sides, as a film
## (--write-movie): 8 s, then the flip, then 3 s.
func _film(dist: float) -> void:
	_free_view(dist)
	_guest(901, _me.team)
	await _wait(1.0)
	_take_at(901, 12.0)
	await _wait(8.0)
	arena._ship_team(_foe.ship_id, _me.team)
	arena.crew[901].erase("capture")
	await _wait(3.0)


func _go() -> void:
	var dist := 75.0
	var cases := ["crew", "taking", "third", "stopped", "taken", "gun", "gunwindow"]
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--take-dist="):
			dist = float(a.trim_prefix("--take-dist="))
		elif a.begins_with("--take-cases="):
			cases = Array(a.trim_prefix("--take-cases=").split(","))
	await _wait(3.0)
	_me = arena.ships[arena.crew[1].ship]
	for id in arena.ships:
		if arena.ships[id].team != _me.team:
			_foe = arena.ships[id]
	_me.global_transform = Transform3D(Basis.IDENTITY, Vector3(0, 300, 0))
	_foe.global_transform = Transform3D(Basis(Vector3.UP, 2.4), Vector3(0, 300, 0) + Vector3(0.36, 0.3, -0.88).normalized() * dist)
	_foe.velocity = Vector3.ZERO
	if "--take-bright" in OS.get_cmdline_user_args():   # the worst ground for the words: a bright world behind
		var ball := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 1700.0
		sm.height = 3400.0
		var mt := StandardMaterial3D.new()
		mt.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mt.albedo_color = Color(0.93, 0.9, 0.8)
		sm.material = mt
		ball.mesh = sm
		arena.add_child(ball)
		ball.global_position = _me.global_position + (_foe.global_position - _me.global_position).normalized() * 2600.0
	await _wait(0.5)
	for c: String in cases:
		if c == "film":
			await _film(dist)
			continue
		if c.begins_with("gun"):
			arena._put_in_seat(1, _me.ship_id, "gun1")
			await _wait(1.0)
			_guest(901, _me.team)
			_take_at(901, 9.0)
		else:
			_guest(901, 2 if c == "third" else _me.team)
			if c != "third" and arena.ships[_me.ship_id].target_id == 0:
				await _lock()
			if c == "crew":
				_guest(902, _me.team)
			elif c != "stopped":
				_take_at(901, {"taken": 20.0}.get(c, 9.0))
			else:
				_take_at(901, 14.0)
		await _wait(1.0)
		if c == "stopped":
			arena.crew[901].erase("capture")
			await _wait(0.4)
		elif c == "taken":
			_free_view(dist)
			arena._ship_team(_foe.ship_id, _me.team)
			arena.crew[901].erase("capture")
			await _wait(0.7)
		if c == "gunwindow":
			var ev := InputEventKey.new()
			ev.keycode = KEY_Z
			ev.pressed = true
			Input.parse_input_event(ev)
			await _wait(0.8)
		await _still("%s_%03d" % [c, int(dist)])
		arena.crew.erase(901)
		arena.crew.erase(902)
		if c == "taken":
			await _wait(1.5)
			await _still("%s_%03d_after" % [c, int(dist)])
			arena._ship_team(_foe.ship_id, 1)
		await _wait(1.5)
	get_tree().quit(0)
