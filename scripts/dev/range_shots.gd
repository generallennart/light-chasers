extends "res://scripts/dev/playtest.gd"
## Stills of a ship at a set distance through the real game's camera and HUD:
## alive, a wreck you can take, a closed wreck, and a wreck in pieces.
## Only the look is staged (the wreck rules are not in the game yet).
## Run: -- --offline --sim=999 --my-ship=Ranger --enemy-ship=Ranger --quality=0
##   --playtest=range --range-out=/tmp/x --range-dists=150,400 [--range-cases=alive,shut,open,scrap]
## Or the clone cockpit: --enemy-ship=Dart --range-cases=idle,forming,broken,unpowered

var _dist := 150.0
var _yaw := 0.7      # --range-yaw / --range-pitch turn the wreck
var _pitch := 0.35
var _me: Node
var _foe: Node
var _hp := {}
var _station := ""


func _physics_process(_d: float) -> void:
	if _me == null or _foe == null or not is_instance_valid(_foe):
		return
	var at := Vector3(0, 3000, 0)
	_me.global_transform = Transform3D(Basis.IDENTITY, at)
	_foe.global_transform = Transform3D(Basis(Vector3.UP, _yaw) * Basis(Vector3.RIGHT, _pitch), at + Vector3(0, 0, -_dist))
	for p in arena.crew:   # somebody forming in the enemy's tank
		var rs: Dictionary = arena.crew[p].get("rs", {})
		if _station == "forming":
			arena.crew[p]["rs"] = {"to": _foe.ship_id, "n": 1, "eta": Respawn.enter_time(_foe) * 0.45}
			break
		elif int(rs.get("to", 0)) == _foe.ship_id:
			arena.crew[p]["rs"] = {}
	if _station == "unpowered":
		for i in _foe.types.size():
			if _foe.types[i] in Defs.BRAINS and i < _foe.store.size():
				_foe.store[i] = 0.0
	for s in [_me, _foe]:
		s.velocity = Vector3.ZERO
		if _hp.has(s):
			for i in _hp[s].size():
				s.hp[i] = _hp[s][i]


func _arg(key: String, other: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(key + "="):
			return a.trim_prefix(key + "=")
	return other


func _frames(n: int) -> void:
	for k in n:
		await get_tree().process_frame


func _run() -> void:
	while ship() == null:
		await get_tree().process_frame
	await _frames(20)
	_me = ship()
	for id in arena.ships:
		if arena.ships[id].team != _me.team:
			_foe = arena.ships[id]
	if "--range-nofar" in OS.get_cmdline_user_args():   # as it was before FarHull
		_me._far_hull.visible = false
		_foe._far_hull.visible = false
	for s in [_me, _foe]:   # the crews keep firing; nobody may die on camera
		for i in s.hp.size():
			s.hp[i] *= 1000.0
			s.max_hp[i] *= 1000.0
	_hp[_me] = _me.hp.duplicate()
	_hp[_foe] = _foe.hp.duplicate()
	await _frames(5)
	if not "--range-nolock" in OS.get_cmdline_user_args():
		await click(MOUSE_BUTTON_RIGHT)
	await _frames(20)
	_yaw = float(_arg("--range-yaw", "0.7"))
	_pitch = float(_arg("--range-pitch", "0.35"))
	var out := _arg("--range-out", "/tmp/range")
	for what in _arg("--range-cases", "alive,shut,open,scrap").split(","):
		_dress(what)
		await get_tree().create_timer(HulkLook.SWELL + 0.3).timeout
		for m in _arg("--range-dists", "150,400").split(","):
			_dist = float(m)
			await _frames(25)
			get_viewport().get_texture().get_image().save_png("%s_%sm_%s.png" % [out, m, what])
			print("SHOT %s %s cam %.0f m" % [what, m, get_viewport().get_camera_3d().global_position.distance_to(_foe.global_position)])
	get_tree().quit()


func _dress(what: String) -> void:
	if what == "alive":
		return
	if what in ["idle", "forming", "broken", "unpowered"]:   # the clone cockpit's states (design without a medbay)
		_station = what
		for i in _foe.types.size():
			if _foe.types[i] in Defs.BRAINS:
				if what == "broken":
					_hp[_foe][i] = 0.0
				elif what == "unpowered":
					_hp[_foe][i] = _foe.max_hp[i]
				_foe.hp[i] = _hp[_foe][i]
				_foe._paint(i)
		return
	if _foe._hulk == null:
		HulkLook.wear(_foe, [])
	_foe.set_meta("wreck_state", what)   # the target window's word (clarity)
	if what == "open":
		_foe._hulk.set_ways(HulkLook.ways(_foe))
	elif what == "scrap":
		for n in _foe._meshes:
			n.visible = false
		_foe._hulk.visible = false
		if _foe._far_hull:
			_foe._far_hull.visible = false
		for g: PackedInt32Array in HulkLook.groups(_foe):
			var mid := Vector3.ZERO
			for i in g:
				mid += _foe.cell_pos(i)
			mid /= g.size()
			var piece := Node3D.new()
			_foe.add_child(piece)
			piece.position = mid + mid.normalized() * _foe.CELL * 2.0
			piece.rotation = Vector3(0.25, 0.2, -0.3) if mid.z < 0.0 else Vector3(0.3, -0.5, 0.15)
			for i in g:
				var c: Node3D = _foe._meshes[i].duplicate()
				c.visible = true
				c.position = _foe.cell_pos(i) - mid
				piece.add_child(c)
				FarHull.keep_detail(c)
			piece.add_child(FarHull.edge(_foe, g, mid))
