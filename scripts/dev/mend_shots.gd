extends Node
## Dev: stills of mending a hull from outside (EvaMend) by the real rules.
##   -- --offline --bots=0 --scenario=1 --my-ship=Ranger --enemy-ship=Vanguard --mend-shots=DIR
## near: what the suit reads and sees; far: the figure at the hull from 150 m
## (and 60). In a star's heat, with the shield arc down and up:
##   -- --offline --galaxy --pirates=0 --bots=0 --seed=5 --my-ship=Vanguard --mend-shots=DIR --mend-part=hot

var arena: Node
var _dir := ""
var _me: Node
var _arc := -1.0        # >= 0: every shield arc is held at this


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--mend-shots="):
			_dir = a.trim_prefix("--mend-shots=")
	DirAccess.make_dir_recursive_absolute(_dir)
	_go.call_deferred()


func _physics_process(_d: float) -> void:
	if not is_instance_valid(_me):
		return
	_me.velocity = Vector3.ZERO
	if _arc >= 0.0:
		for a in _me.shield_arc_hp.size():
			_me.shield_arc_hp[a] = _arc
			if _arc > 0.0 and _me.shield_mods[a] < _me.online.size():
				_me.online[_me.shield_mods[a]] = 1   # as with someone at home


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, true).timeout


func _still(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_dir, n])
	if _arc >= 0.0:
		print("[mend] arcs ", _me.shield_arc_hp, " online ", _me.online[_me.shield_mods[0]])
	print("[mend] ", n, "  ", arena._time, "  ", arena.controller.eva_job.get("why", "-"))


func _press(action: String, down: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = Keybinds.key(action)
	ev.keycode = Keybinds.key(action)
	ev.pressed = down
	Input.parse_input_event(ev)


## A part of the wanted kind and a free spot beside it: [part, spot, outward].
func _place(s: Node, structure: bool, ways: Array) -> Array:
	for d: Vector3 in ways:
		for i in s.types.size():
			if ShipInterior.is_structure(s.types[i]) != structure or (not structure and Defs.family(s.types[i]) != "thruster"):
				continue
			var at: Vector3 = s.cell_pos(i) + d * (Vector3(s.sizes[i]).dot(d.abs()) * Unit.CELL * 0.5 + 1.6)
			if not range(s.types.size()).any(func(j): return EvaMend._off(s, j, at) < 1.1):
				return [i, at, d]
	return []


func _out(s: Node, at: Vector3, d: Vector3) -> void:
	if not arena.evas.has(1):
		arena.eva_start(1, s.global_transform * at, Vector3.ZERO, s)
	arena.evas[1].pos = s.global_transform * at
	arena.evas[1].vel = Vector3.ZERO
	arena.evas[1].erase("mend")
	arena._sync_crew.rpc(arena.crew)
	# Look at the plate, a little from the side.
	arena.controller._walk_yaw = atan2(d.x, d.z) + 0.6
	arena.controller._look_pitch = -0.2


func _go() -> void:
	var part := "near"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--mend-part="):
			part = a.trim_prefix("--mend-part=")
	await _wait(3.0)
	_me = arena.ships[arena.crew[1].ship]
	var side := [Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK]
	var p := _place(_me, true, side)
	if part == "near":
		for id in arena.ships:
			if arena.ships[id] != _me:
				arena.ships[id].global_position += Vector3(0, 0, -900)
		_me.set_module_hp(p[0], _me.max_hp[p[0]] * 0.15)
		_out(_me, p[1], p[2])
		await _wait(1.5)
		await _still("near_1_hint")
		_press("fix", true)
		await _wait(0.8)
		await _still("near_2_mending")
		_press("fix", false)
		_me.set_module_hp(p[0], _me.max_hp[p[0]])
		var m := _place(_me, false, [Vector3.BACK] + side)
		_me.set_module_hp(m[0], _me.max_hp[m[0]] * 0.4)
		_out(_me, m[1], m[2])
		await _wait(1.5)
		await _still("near_3_inside_job")
	elif part == "far":
		await _far(side)
	else:
		await _hot(p)
	get_tree().quit(0)


## Someone else mends a friend's ship; seen from our own helm.
func _far(side: Array) -> void:
	var s: Node
	for id in arena.ships:
		if arena.ships[id] != _me:
			s = arena.ships[id]
	s.team = _me.team
	arena.crew[77] = {"team": _me.team, "ship": 0, "seat": "", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "eva": true, "carry": 0, "item": {}}
	arena._sync_crew.rpc(arena.crew)
	for dist: float in [150.0, 60.0]:
		s.global_transform = Transform3D(Basis(Vector3.UP, 0.5), _me.global_transform * Vector3(16, 14, -dist))
		s.velocity = Vector3.ZERO
		# The side of it that looks at us most.
		var to_me: Vector3 = s.global_basis.inverse() * (_me.global_position - s.global_position)
		var ways := side.duplicate()
		ways.sort_custom(func(a, b): return a.dot(to_me) > b.dot(to_me))
		var p := _place(s, true, ways)
		var t := 0.0
		var shot := false
		while t < 2.5:
			await get_tree().physics_frame
			t += 1.0 / 60.0
			s.velocity = Vector3.ZERO
			s.set_module_hp(p[0], s.max_hp[p[0]] * 0.4)
			if not arena.evas.has(77):
				arena.evas[77] = {"pos": s.global_transform * (p[1] as Vector3), "vel": Vector3.ZERO, "want": Vector3.ZERO, "air": 90.0, "team": _me.team, "sys": -1, "from": 0}
			if not arena.evas[77].has("mend"):
				arena.evas[77].pos = s.global_transform * (p[1] as Vector3)
			arena.evas[77]["mend_t"] = arena._time
			if t > 2.0 and not shot:
				shot = true
				await _still("far_%d" % int(dist))
		arena.evas.erase(77)


func _hot(p: Array) -> void:
	var ph: Node = arena.galaxy.phenomena
	var sy: int = _me.system
	# A ship with shields of our own team in place of the first shuttle.
	var id: int = arena._next_ship_id
	arena._next_ship_id += 1
	arena._spawner.spawn({"id": id, "team": _me.team, "design": "Vanguard", "design_data": DesignLib.get_design("Vanguard"), "slot": 0, "pos": _me.global_position + Vector3(0, 200, 0), "yaw": 0.0})
	_me = arena.ships[id]
	arena.galaxy.place(_me, sy, _me.global_position)
	await _wait(0.5)
	_arc = _me.arc_max(0)
	for k in 4:   # friends at home: an empty ship's shield goes dark
		arena.crew[80 + k] = {"team": _me.team, "ship": id, "seat": "helm" if k == 0 else "drone", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	arena._sync_crew.rpc(arena.crew)
	await _wait(1.0)
	print("[mend] online ", _me.online[_me.shield_mods[0]], " arc ", _me.shield_arc_hp)
	# A plate where the star stands ahead of it and the bubble reaches out
	# far enough for a person.
	var n := [0, 0]
	p = []
	for d: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK, Vector3.UP]:
		for i in _me.types.size():
			var at: Vector3 = _me.cell_pos(i) + d * (Vector3(_me.sizes[i]).dot(d.abs()) * Unit.CELL * 0.5 + 1.6)
			if not ShipInterior.is_structure(_me.types[i]) or range(_me.types.size()).any(func(j): return EvaMend._off(_me, j, at) < 1.1):
				continue
			var w: Vector3 = _me.global_transform * at
			var flat: Vector3 = d if d != Vector3.UP else Vector3.FORWARD
			n[1] += 1
			if not EvaMend.burns(_me, w, [w + _me.global_basis * flat * 9000.0, true]):
				n[0] += 1
				if p.is_empty():
					p = [i, at, flat]
	print("[mend] spots with the bubble before them: %d of %d" % n)
	var st: Array = ph.stars(arena.galaxy.system(sy))[0]
	var away: Vector3 = (_me.global_position - (st[0] as Vector3)).normalized()
	_me.global_position = (st[0] as Vector3) + away * float(st[1].heat) * 0.93
	# The plate's side toward the star.
	var yaw := atan2(-away.x, -away.z) - atan2(p[2].x, p[2].z)
	_me.global_basis = Basis(Vector3.UP, yaw)
	for up in [true, false]:   # shields first: an emptied one takes its time to start again
		_arc = _me.arc_max(0) if up else 0.0
		_me.set_module_hp(p[0], _me.max_hp[p[0]] * 0.3)
		_out(_me, p[1], p[2])
		arena.controller._walk_yaw += 0.5
		await _wait(1.2)
		if up:
			_press("fix", true)
			await _wait(0.5)
		else:
			_press("fix", false)
		_me.set_module_hp(p[0], _me.max_hp[p[0]] * 0.5)
		await _wait(0.2)
		await _still("hot_1_behind_shield" if up else "hot_2_no_shield")
	_press("fix", false)
