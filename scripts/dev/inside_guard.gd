extends "res://scripts/dev/hired_shots.gd"
## A hidden inside stays behind when its ship moves (ShipInterior._leave). Both ships
## fly and turn here while you sit down, stand up, board the other one, stand by a
## fire and a breach, leave them burning, and see the other ship break up. Before
## every single frame is drawn each inside that shows must stand exactly in its ship,
## each part of a hull that shows on its ship (CombatShip._stay_or_ride; --hull-rides is the old way),
## and place_of() must know where things on a hidden deck would be. Also stills, to
## lay beside those of --inside-rides (the old way): in a sealed copy
## (tools/step_seal.sh) both must be the same pictures.
##   -- --offline --bots=0 --scenario=1 --my-ship=Vanguard --enemy-ship=Ranger --inside-guard=DIR

var _frames := 0
var _shown := 0
var _hidden := 0
var _opened := 0
var _hull := 0
var _unseen := 0
var _was := {}
var _bad: Array = []
var _ahead := false
var _gap := 90.0
var _burn := false
var _own: Node
var _foe: Node


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--inside-guard="):
			_dir = a.trim_prefix("--inside-guard=")
	DirAccess.make_dir_recursive_absolute(_dir)
	RenderingServer.frame_pre_draw.connect(_check)
	_go.call_deferred()


func _check() -> void:
	_frames += 1
	for id in arena.ships:
		var s = arena.ships[id]
		if not is_instance_valid(s) or not s.is_inside_tree() or s.interior == null or not s.interior.is_inside_tree():
			continue
		if s.is_visible_in_tree():   # the hull too: every part on its ship
			_hull += 1
			for i in s._meshes.size():
				var n: Node3D = s._meshes[i]
				if not n.global_transform.is_equal_approx(s.global_transform * n.transform):
					_wrong("frame %d: part %d of %s is %.2f m off its ship" % [_frames, i, s.design.name, n.global_position.distance_to(s.global_transform * n.position)])
		else:
			_unseen += 1
		var inside: Node3D = s.interior
		var shows: bool = inside.is_visible_in_tree()
		if shows and not _was.get(id, false):
			_opened += 1
		_was[id] = shows
		for d in inside._decks:
			var deck: Node3D = inside._decks[d]
			var due: Transform3D = inside.global_transform * deck.transform
			if shows:
				_shown += 1
				if not deck.global_transform.is_equal_approx(due):
					_wrong("frame %d: deck %d of %s is %.2f m off" % [_frames, d, s.design.name, deck.global_position.distance_to(due.origin)])
			elif deck.get_child_count() > 0:
				_hidden += 1
				var thing: Node3D = deck.get_child(0)
				if ShipInterior.place_of(thing).distance_to(due * thing.position) > 0.01:
					_wrong("frame %d: place_of() is wrong on %s" % [_frames, s.design.name])
				for p: Node3D in deck.find_children("*", "AudioStreamPlayer3D", true, false):
					if deck.top_level:
						_wrong("frame %d: a sound stayed behind on %s" % [_frames, s.design.name])


func _wrong(what: String) -> void:
	if _bad.size() < 12:
		print("[inside] ", what)
	_bad.append(what)


## The very next frame that is drawn, not one later.
func _at_once(what: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_dir, what])


func _process(_d: float) -> void:
	for s in [_own, _foe]:   # both fly and turn, all the time
		if s != null and is_instance_valid(s) and s.alive:
			s.velocity = Vector3(30, 4, -20)
			s.ang_velocity = Vector3(0.1, 0.35, 0.05)
	if _burn:
		_own.boosting = true
	if _ahead and is_instance_valid(_foe):   # in the picture while it breaks up
		_foe.global_position = _own.global_transform * Vector3(0, 12, -_gap)


func _go() -> void:
	while not arena.crew.has(1) or arena.ships.size() < 2:
		await _wait(0.2)
	await _wait(4.0)
	_own = arena.ships[arena.crew[1].ship]
	for id in arena.ships:
		if arena.ships[id].team != _own.team:
			_foe = arena.ships[id]
	_foe.global_position = _own.global_position + Vector3(0, 0, -160)
	await _wait(1.5)
	await _at_once("01_outside")
	await _looks()
	var spots: Array = ShipInterior.tiles(_own).keys().filter(func(t): return ShipInterior.walkable(_own, t) and ShipInterior.walkable(_own, t + Vector3i(1, 0, 0)))
	var t: Vector3i = spots[0]
	_look(_own, ShipInterior.tile_center(t), ShipInterior.tile_center(t + Vector3i(1, 0, 0)))
	for k in 4:
		await _at_once("02_stand_up_%d" % k)
	await _wait(1.0)
	await _at_once("03_aboard")
	_own.fires = {t + Vector3i(1, 0, 0): 1.0}
	await _wait(1.0)
	await _at_once("04_fire")
	_own.breaches = {t + Vector3i(1, 0, 0): 0.2}
	await _wait(1.0)
	await _at_once("05_breach")
	arena._put_in_seat(1, _own.ship_id, "helm")   # it burns on while nobody looks
	arena._sync_crew.rpc(arena.crew)
	await _wait(1.5)
	await _at_once("06_outside_again")
	_ahead = true
	await _wait(0.5)
	await _at_once("06b_the_other_ship")
	var plates: Array = range(_foe.types.size()).filter(func(q): return _foe.types[q] in ["hull", "armor", "cargo"])
	for k in 3:   # out of sight, it loses a part there, and back
		_foe.stowed = true
		await _wait(0.4)
		var i: int = plates[k * 3]
		_foe.damage_module(i, _foe.hp[i] * [0.5, 1.0, 0.9][k], 0.0, arena)
		await _wait(0.3)
		await _at_once("06c_gone_%d" % k)
		_foe.stowed = false
		await _at_once("06d_back_at_once_%d" % k)
		await _at_once("06e_back_%d" % k)
	await _wait(1.0)
	await _at_once("06f_back_later")
	_ahead = false
	var ft: Array = ShipInterior.tiles(_foe).keys().filter(func(q): return ShipInterior.walkable(_foe, q) and ShipInterior.walkable(_foe, q + Vector3i(0, 0, 1)))
	for k in 5:   # in and out, at once
		_look(_foe, ShipInterior.tile_center(ft[0]), ShipInterior.tile_center(ft[0] + Vector3i(0, 0, 1)))
		await _wait(0.12)
		_look(_own, ShipInterior.tile_center(t), ShipInterior.tile_center(t + Vector3i(1, 0, 0)))
		await _wait(0.12)
	_look(_foe, ShipInterior.tile_center(ft[0]), ShipInterior.tile_center(ft[0] + Vector3i(0, 0, 1)))
	for k in 3:
		await _at_once("07_boarded_%d" % k)
	await _wait(1.0)
	await _at_once("08_aboard_the_foe")
	for i in range(_foe.types.size() - 1, _foe.types.size() / 2, -1):   # half of it is shot away round you
		_foe.damage_module(i, _foe.hp[i], 0.0, arena)
	await _wait(0.3)
	await _at_once("09_shot_up")
	await _wait(1.0)
	await _at_once("10_shot_up_later")
	_look(_own, ShipInterior.tile_center(t), ShipInterior.tile_center(t + Vector3i(1, 0, 0)))
	await _at_once("11_home_at_once")
	arena._put_in_seat(1, _own.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	_ahead = true
	await _wait(1.0)
	await _at_once("12_before")
	for i in _foe.types.size():
		if is_instance_valid(_foe) and _foe.hp[i] > 0.0:
			_foe.damage_module(i, _foe.hp[i], 0.0, arena)
	for k in 4:
		await _wait(0.7)
		await _at_once("13_break_up_%d" % k)
	print("[inside] %d frames, a deck shown %d times and hidden %d times, %d times somebody looked in" % [_frames, _shown, _hidden, _opened])
	print("[inside] a hull in sight %d times, out of sight %d times" % [_hull, _unseen])
	if _opened < 12 or _shown < 100 or _unseen < 30 or _hidden < 100:
		_wrong("too little was seen")
	print("INSIDE GUARD PASS" if _bad.is_empty() else "INSIDE GUARD FAIL: %d faults" % _bad.size())
	get_tree().quit(0 if _bad.is_empty() else 1)


## Every look a part can have, from outside: cracked, mended, switched off, its
## engines at full boost, and the other ship near and so far that FarHull stands in.
func _looks() -> void:
	_ahead = true
	for g: float in [45.0, 90.0, 400.0]:
		_gap = g
		await _wait(0.4)
		await _at_once("01a_foe_at_%d" % g)
	_gap = 45.0
	for s in [_own, _foe]:
		for i in s.types.size():
			if i % 3 == 0:
				s.set_module_hp(i, s.max_hp[i] * [0.6, 0.25, 0.0][i / 3 % 3] if not s.types[i] in Defs.BRAINS + ["reactor"] else s.max_hp[i] * 0.3)
	await _wait(0.8)
	await _at_once("01b_cracked")
	for s in [_own, _foe]:
		for i in s.types.size():
			s.set_module_hp(i, s.max_hp[i])
	await _wait(0.8)
	await _at_once("01c_mended")
	for s in [_own, _foe]:
		for i in s.types.size():
			if i % 2 == 0:
				s.ion_t[i] = 1.5
		ShipSystems.pack_ion(s)
	await _wait(0.5)
	await _at_once("01d_switched_off")
	await _wait(2.0)
	await _at_once("01e_on_again")
	_own.set_team(1 - _own.team)   # a ship that changed hands
	await _wait(0.5)
	await _at_once("01f_taken")
	_own.set_team(1 - _own.team)
	_burn = true
	await _wait(1.0)
	await _at_once("01g_boost")
	_burn = false
	_gap = 90.0
	_ahead = false
	_foe.global_position = _own.global_position + Vector3(0, 0, -160)
	await _wait(1.5)
