extends "res://scripts/dev/hired_shots.gd"
## Pictures of the GETTING ACROSS sheet for the teleporter (your ship a Vanguard)
## and the docking spike (a Wasp), from the real rules. tools/guides/across_shots.sh
##   -- --offline --bots=0 --scenario=1 --my-ship=Wasp --enemy-ship=Ranger --across-shots=DIR

var _s: Node
var _foe: Node
var _at := Vector3.INF    # the foe is held here, seen from my ship
var _up := false          # its shield stands


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--across-shots="):
			_dir = a.trim_prefix("--across-shots=")
	DirAccess.make_dir_recursive_absolute(_dir)
	_go.call_deferred()


func _physics_process(_d: float) -> void:
	if _at == Vector3.INF:
		return
	_s.velocity = Vector3.ZERO
	_s.helm_empty_for = 0.0      # somebody flies it
	_s.online.fill(1)
	if arena.docks.is_empty():
		_foe.velocity = Vector3.ZERO
		_foe.global_position = _s.global_transform * _at
	for a in _foe.shield_arc_hp.size():
		_foe.shield_arc_hp[a] = _foe.arc_max(a) if _up else 0.0
	_foe.shield_hp = 400.0 if _up else 0.0


func _go() -> void:
	while not arena.crew.has(1) or arena.ships.size() < 2:
		await _wait(0.2)
	await _wait(3.0)
	_s = arena.ships[arena.crew[1].ship]
	for id in arena.ships:
		if arena.ships[id].team != _s.team:
			_foe = arena.ships[id]
	for s in [_s, _foe]:
		s.set_meta("tutorial_safe", true)
	_foe.set_meta("dev_hold_lock", true)
	_s.target_id = _foe.ship_id
	Net.players[9801] = "Anna"   # somebody flies it, as the sheet asks
	arena.crew[9801] = {"team": _s.team, "ship": 0, "seat": "", "walk": _s.ship_id, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
	arena._put_on_foot(1, _s.ship_id, ShipInterior.tile_center(ShipInterior.seat_tile(_s, "helm")))
	arena._put_in_seat(9801, _s.ship_id, "helm")
	for i in _s.types.size():
		if Boarding.is_teleporter(_s.types[i]):
			await _beam(i)
			break
		if Boarding.is_spike(_s.types[i]):
			await _spike(i)
			break
	get_tree().quit()


func _stand(i: int) -> void:
	for t: Vector3i in ShipInterior.tiles(_s):
		if i in ShipInterior.tiles(_s)[t] and ShipInterior.can_stand(_s, ShipInterior.tile_center(t)):
			_look(_s, ShipInterior.tile_center(t), ShipInterior.tile_center(t) + Vector3(0, 0, -5))


func _beam(i: int) -> void:
	_at = Vector3(0, 0, -200)
	for k in 8:   # the side its shield covers toward me
		_up = true
		await _wait(0.1)
		if not Boarding.covering_arcs(_foe, _s.global_transform * _s.cell_pos(i)).is_empty():
			break
		_foe.rotate_y(PI / 4.0)
	_stand(i)
	await _wait(1.5)
	print("[across] ", Boarding.spot_line(arena, _s, ShipInterior.tile_of(_s.cell_pos(i)), _s.team))
	await _still("beam_shield")
	_up = false
	_s.target_module = range(_foe.types.size()).filter(func(k): return Defs.family(_foe.types[k]) in Defs.BRAINS)[0]
	await _wait(0.8)
	print("[across] ", Boarding.spot_line(arena, _s, ShipInterior.tile_of(_s.cell_pos(i)), _s.team))
	await _still("beam")
	Boarding.use(arena, 1, _s, ShipInterior.tile_of(_s.cell_pos(i)))
	await _wait(0.4)
	await _still("beam_in")
	await _wait(1.5)
	await _still("beam_there")
	_up = true
	await _wait(0.2)
	Engine.time_scale = 0.2   # the light is gone in less than a second
	await _outside(_foe, Vector3.ZERO, [Vector3(24, 10, -24), Vector3(-26, 14, -30), Vector3(20, 14, -34)], "shield_out")


func _spike(i: int) -> void:
	_at = _s.cell_pos(i) + Vector3(0, 0, -30.0 - _foe.radius)
	_stand(i)
	await _wait(1.5)
	print("[across] ", Boarding.spot_line(arena, _s, ShipInterior.tile_of(_s.cell_pos(i)), _s.team))
	await _still("spike")
	Boarding.use(arena, 1, _s, ShipInterior.tile_of(_s.cell_pos(i)))
	print("[across] docked: ", arena.docks.size())
	await _wait(0.5)
	await _still("spike_open")
	Engine.time_scale = 0.01   # it holds for 3 s only
	await _outside(_s, _s.cell_pos(i) + Vector3(0, 0, -3), [Vector3(26, 12, -4), Vector3(18, 28, 4), Vector3(20, 20, -2)], "spike_out")
	Engine.time_scale = 1.0


## A ship from outside, looked at from these places round `spot`, without the display.
func _outside(of: Node3D, spot: Vector3, from: Array, what: String) -> void:
	for n in get_tree().root.find_children("*", "CanvasLayer", true, false):
		n.visible = false
	arena.controller._split.set_process(false)
	arena.controller.set_process(false)
	get_viewport().disable_3d = false
	var cam := Camera3D.new()
	cam.far = 200000.0
	arena.add_child(cam)
	cam.make_current()
	var k := 0
	for v: Vector3 in from:
		var at: Vector3 = of.global_transform * spot
		cam.look_at_from_position(at + of.global_basis * v, at, of.global_basis.y)
		if what == "shield_out":   # where the beam would meet it: the shield shows itself when it is touched
			for b in _foe.shield_blocks(_s.global_position, _foe.global_position):
				arena._impact(b.point, arena.IMPACT_SHIELD, 1, _s.team, "gun1", _foe.ship_id, -1, 60.0, true, "laser")
		for f in 3:
			await get_tree().process_frame
		await _still("%s_%d" % [what, k])
		k += 1
