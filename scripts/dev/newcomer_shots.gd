extends "res://scripts/dev/race_shots.gd"
## Dev: what a newcomer sees, one still for each moment of a match, with the
## real keys. For reading the whole screen with fresh eyes, not one plate.
##   -- --offline --galaxy --economy --seed=3 --bots=3 --no-loading --my-ship=Ranger --newcomer-shots=DIR [--newcomer-ship=Wayfarer]


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--newcomer-shots="):
			_dir = a.trim_prefix("--newcomer-shots=")
	DirAccess.make_dir_recursive_absolute(_dir)
	_go.call_deferred()


func _key(k: int, down: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = k
	e.keycode = k
	e.pressed = down
	Input.parse_input_event(e)


func _tab(n: String) -> void:
	_key(KEY_TAB, true)
	await _wait(0.8)
	await _still(n)
	_key(KEY_TAB, false)
	await _wait(0.3)


func _foot(s: Node, type: String) -> void:
	var i: int = maxi(0, s.types.find(type))
	arena._put_on_foot(1, s.ship_id, ShipInterior.tile_center(ShipInterior.nearest_walkable(s, s.cells[i])))
	arena._sync_crew.rpc(arena.crew)


func _go() -> void:
	while not arena.crew.has(1) or arena.ships.is_empty():
		await _wait(0.2)
	await _wait(1.0)
	var s: Node = arena.ships[arena.crew[1].ship]
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--newcomer-ship="):   # a ship from the yard in place of the first shuttle
			var type := a.trim_prefix("--newcomer-ship=")
			s = arena.ships[arena.spawn_ship_at(int(s.team), type, DesignLib.get_design(type), s.global_position + Vector3(0, 60, 0), s.global_rotation.y, int(s.system))]
			await _wait(0.5)
			arena._put_in_seat(1, s.ship_id, "helm")
			arena._sync_crew.rpc(arena.crew)
	await _wait(2.0)
	await _still("01_start")
	s.set_meta("tutorial_safe", true)
	await _wait(9.0)
	await _still("02_start_12s")
	await _tab("03_start_tab")
	_key(KEY_M, true)
	_key(KEY_M, false)
	await _wait(1.0)
	await _still("04_map")
	_key(KEY_M, true)
	_key(KEY_M, false)
	await _wait(0.3)
	_key(KEY_M, true)
	_key(KEY_M, false)
	await _wait(1.0)
	await _still("05_map_again")
	for i in 3:
		if Clarity.map_open:
			_key(KEY_M, true)
			_key(KEY_M, false)
			await _wait(0.4)
	_key(KEY_Y, true)
	_key(KEY_Y, false)
	await _wait(1.0)
	await _still("06_yard")
	_key(KEY_ESCAPE, true)
	_key(KEY_ESCAPE, false)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	var foe_id: int = arena.spawn_design(1 - int(s.team), "Ranger", s.global_position - s.global_basis.z * 420.0, s.global_rotation.y + PI, 0, {}, int(s.system))
	await _wait(4.0)
	var foe: Node = arena.ships[foe_id]
	await _still("07_fight_opens")
	foe.set_meta("tutorial_safe", true)
	arena.lock_target(s.ship_id, foe_id)
	arena.controller._lock_on = true
	await _wait(5.0)
	await _still("08_fight_locked")
	await _tab("09_fight_tab")
	var guns: Array = Array(s.seat_of).filter(func(q): return String(q).begins_with("gun"))
	if not guns.is_empty():
		arena._put_in_seat(1, s.ship_id, guns[0])
		arena._sync_crew.rpc(arena.crew)
		await _wait(3.0)
		await _still("10_gun")
		await _wait(10.0)
		await _still("11_gun_later")
	_foot(s, "reactor")
	await _wait(3.0)
	await _still("12_foot_fight")
	var t := ShipInterior.nearest_walkable(s, s.cells[maxi(0, s.types.find("medbay"))])
	s.fires[t] = 1.0
	await _wait(3.0)
	await _still("13_foot_fire")
	await _tab("14_foot_fire_tab")
	s.fires.clear()
	var at := ShipInterior.nearest_walkable(s, s.cells[maxi(0, s.types.find("engine"))])
	arena.crew[9700] = {"team": foe.team, "ship": 0, "seat": "", "walk": s.ship_id, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
	Net.players[9700] = "Dana"
	arena.avatar_pos[9700] = [s.ship_id, ShipInterior.tile_center(at), 0.0, ""]
	arena._sync_crew.rpc(arena.crew)
	await _wait(3.0)
	await _still("15_boarded")
	arena._put_in_seat(1, s.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	await _wait(3.0)
	await _still("16_boarded_helm")
	arena.crew.erase(9700)
	arena.avatar_pos.erase(9700)
	arena._sync_crew.rpc(arena.crew)
	for i in s.max_hp.size():
		if i % 3 == 0:
			s.set_module_hp(i, 0.0)
	await _wait(3.0)
	await _still("17_badly_hurt")
	arena.crew[1].hp = 0.0
	arena.crew[1].dead = 20.0
	arena.crew[1].ship = 0
	arena.crew[1].seat = ""
	arena._sync_crew.rpc(arena.crew)
	await _wait(3.0)
	await _still("18_dead")
	print("[newcomer] done")
	get_tree().quit()
