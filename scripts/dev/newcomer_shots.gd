extends "res://scripts/dev/race_shots.gd"
## Dev: what a newcomer sees, one still for each moment of a match, with the
## real keys. For reading the whole screen with fresh eyes, not one plate.
##   -- --offline --galaxy --economy --seed=3 --bots=3 --no-loading --my-ship=Ranger --newcomer-shots=DIR [--newcomer-ship=Wayfarer]
## --newcomer-crew: the second person aboard, who does not fly: at a gun, in the
## control room, on foot. Dana has the helm.
## --newcomer-trip: the money and the Core instead: mine, unload, trade, jump, steal, deliver.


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
	if "--newcomer-trip" in OS.get_cmdline_user_args():
		await _trip(s)
		print("[newcomer] done")
		get_tree().quit()
		return
	if "--newcomer-crew" in OS.get_cmdline_user_args():
		await _crew(s)
		print("[newcomer] done")
		get_tree().quit()
		return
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


func _sit(s: Node, seat: String) -> void:
	arena._put_in_seat(1, s.ship_id, seat)
	arena._sync_crew.rpc(arena.crew)
	await _wait(2.5)


func _crew(s: Node) -> void:
	s.set_meta("tutorial_safe", true)
	arena.crew[9700] = {"team": int(s.team), "ship": s.ship_id, "seat": "", "walk": 0, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
	Net.players[9700] = "Dana"
	await _sit(s, "gun1")
	arena._put_in_seat(9700, s.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	await _wait(1.0)
	await _still("40_gunner_start")
	await _wait(8.0)
	await _still("41_gunner_calm")
	await _tab("42_gunner_calm_tab")
	var foe_id: int = arena.spawn_design(1 - int(s.team), "Ranger", s.global_position - s.global_basis.z * 420.0, s.global_rotation.y + PI, 0, {}, int(s.system))
	await _wait(1.0)
	var foe: Node = arena.ships[foe_id]
	foe.set_meta("tutorial_safe", true)
	await _still("43_gunner_foe_no_lock")
	arena.lock_target(s.ship_id, foe_id)
	await _wait(4.0)
	await _still("44_gunner_lock")
	await _tab("45_gunner_lock_tab")
	foe.global_position = s.global_position + s.global_basis.z * 300.0 - Vector3(0, 250.0, 0)
	await _wait(3.0)
	await _still("46_gunner_foe_below_behind")
	foe.global_position = s.global_position - s.global_basis.z * 420.0
	await _sit(s, "gun2" if "gun2" in s.seats() else "gun1")
	await _still("47_gun2")
	for i in s.types.size():
		if s.seat_of[i] == arena.crew[1].seat:
			s.set_module_hp(i, 0.0)
	await _wait(3.0)
	await _still("48_my_gun_broken")
	if "control" in s.seats():
		await _sit(s, "control")
		await _wait(4.0)
		await _still("49_control")
		await _tab("49b_control_tab")
	arena.crew[9700].seat = ""
	arena.crew[9700].dead = 20.0
	arena.crew[9700].hp = 0.0
	arena.crew[9700].ship = 0
	arena._sync_crew.rpc(arena.crew)
	await _sit(s, "gun1")
	await _still("50_pilot_dead")
	_foot(s, "corridor")
	await _wait(3.0)
	await _still("51_foot_pilot_dead")
	arena.crew.erase(foe_id)
	foe.global_position += Vector3(0, 40000.0, 0)
	arena.lock_target(s.ship_id, 0)
	arena.crew[9700].merge({"seat": "helm", "dead": 0.0, "hp": 100.0, "ship": s.ship_id}, true)
	arena._sync_crew.rpc(arena.crew)
	await _wait(12.0)
	await _still("52_foot_calm")
	await _tab("53_foot_calm_tab")
	_foot(s, "reactor")
	await _wait(2.0)
	await _still("54_at_reactor")
	await _tap(KEY_E)
	await _wait(2.5)
	await _still("55_with_battery")
	_foot(s, "engine")
	await _wait(2.0)
	await _still("56_battery_at_engine")


func _tap(k: int) -> void:
	_key(k, true)
	await _wait(0.1)
	_key(k, false)


func _helm(s: Node) -> void:
	arena._put_in_seat(1, s.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)


## Beside a place, nose to it.
func _by(s: Node, sys: int, at: Vector3, far: float) -> void:
	arena.galaxy.place(s, sys, at + Vector3(0, 20, far))
	s.velocity = Vector3.ZERO
	s.ang_velocity = Vector3.ZERO
	s.global_basis = Basis.IDENTITY   # the nose is -z


func _trip(s: Node) -> void:
	var g: Node = arena.galaxy
	var rules: Node = arena.match_rules
	var team := int(s.team)
	var home: int = g.home_system(team)
	s.set_meta("tutorial_safe", true)
	var base: Node = rules.home_base(team)
	if "--newcomer-from=end" in OS.get_cmdline_user_args():   # the last minute alone
		var whose: int = team if "--newcomer-lose" in OS.get_cmdline_user_args() else 1 - team
		rules.cores[whose].merge({"state": "captured", "base": rules.home_base(1 - whose).ship_id, "carrier": 0, "holder": 1 - whose, "countdown": 70.0}, true)
		rules._sync_all()
		_by(s, home, base.global_position, base.radius + 400.0)
		await _last_minute(s, rules, whose)
		return
	if not "--newcomer-from=core" in OS.get_cmdline_user_args():   # the second half alone
		await _trade(s, home, base)
	# 5 Their Outpost, their vault, their Core.
	var foe: Node = rules.home_base(1 - team)
	var there: int = g.home_system(1 - team)
	_by(s, there, foe.global_position, foe.radius + 900.0)
	await _wait(8.0)
	await _still("34_their_outpost")
	await _tab("35_their_outpost_tab")
	_by(s, there, foe.global_position, foe.radius + 60.0)
	_foot(foe, "vault")
	await _wait(3.0)
	await _still("36_their_vault")
	_key(KEY_E, true)
	await _wait(3.0)
	await _still("37_taking")
	await _wait(6.0)
	_key(KEY_E, false)
	await _wait(1.0)
	await _still("38_core_on_foot")
	print("[newcomer] core ", rules.cores[1 - team])
	_by(s, there, foe.global_position, foe.radius + s.radius + 400.0)
	await _wait(1.5)
	await _still("38b_ship_too_far")
	s.jump_charge = 0.0
	var c: Dictionary = rules.cores[1 - team]
	c.state = "carried"
	c.carrier = s.ship_id
	c.base = 0
	_helm(s)
	_by(s, there, foe.global_position, foe.radius + 500.0)
	rules._sync_all()
	await _wait(4.0)
	await _still("39_core_aboard")
	_by(s, home, base.global_position, base.radius + 900.0)
	await _wait(6.0)
	await _still("40_core_nearly_home")
	_by(s, home, base.global_position, base.radius + 40.0)
	await _wait(3.0)
	await _still("41_core_delivered")
	await _wait(9.0)
	await _still("42_core_held")
	await _tab("43_core_held_tab")
	if "--newcomer-win" in OS.get_cmdline_user_args():
		await _last_minute(s, rules, 1 - team)
		return
	# 6 The other way round: they fly off with yours.
	var thief: Node = arena.ships[arena.spawn_design(1 - team, "Ranger", base.global_position + Vector3(900, 0, -900), 0.0, 0, {}, home)]
	thief.set_meta("tutorial_safe", true)
	var mine: Dictionary = rules.cores[team]
	mine.state = "carried"
	mine.carrier = thief.ship_id
	mine.base = 0
	mine.holder = 1 - team
	mine.countdown = 296.0
	rules._announce_all("CORE STOLEN", "The %s CORE left %s aboard %s" % [Clarity.TEAM_NAMES[team], base.display_name(), thief.display_name()])
	rules._sync_all()
	await _wait(3.0)
	await _still("44_ours_stolen")
	await _wait(8.0)
	await _still("45_ours_stolen_later")
	await _tab("46_ours_stolen_tab")
	if "--newcomer-lose" in OS.get_cmdline_user_args():
		_by(thief, rules.galaxy.home_system(1 - team), foe.global_position, foe.radius + 40.0)
		await _last_minute(s, rules, team)


## 7 The last minute of a Core, from the helm, a gun and on foot, and the page after it.
func _last_minute(s: Node, rules: Node, whose: int) -> void:
	var core: Dictionary = rules.cores[whose]
	await _wait(3.0)
	core.countdown = 66.0
	await _wait(9.0)
	await _still("50_minute_left")
	core.countdown = 32.0
	await _wait(4.0)
	await _still("51_half_minute")
	var guns: Array = Array(s.seat_of).filter(func(q): return String(q).begins_with("gun"))
	if not guns.is_empty():
		arena._put_in_seat(1, s.ship_id, guns[0])
		arena._sync_crew.rpc(arena.crew)
		await _wait(3.0)
		await _still("52_from_a_gun")
	_foot(s, "reactor")
	await _wait(3.0)
	await _still("53_on_foot")
	_helm(s)
	core.countdown = minf(core.countdown, 8.0)
	await _wait(2.0)
	await _still("54_last_seconds")
	await _wait(9.0)
	await _still("55_after")
	await _wait(6.0)
	await _still("56_page")


## Ore, home with it, the merchant, a gate.
func _trade(s: Node, home: int, base: Node) -> void:
	var g: Node = arena.galaxy
	var econ: Node = arena.economy
	var team := int(s.team)
	# 1 Ore: the nearest rock worth it.
	var rock := -1
	for k in econ.rock_info.size():
		if econ.rock_sys(k) == home and econ.rock_info[k].amount > 50.0 and (rock < 0 or arena.rocks[k][0].distance_to(g.outpost_pos(team)) < arena.rocks[rock][0].distance_to(g.outpost_pos(team))):
			rock = k
	_by(s, home, arena.rocks[rock][0], arena.rocks[rock][1] + 400.0)
	await _wait(3.0)
	await _still("21_rock_ahead")
	_by(s, home, arena.rocks[rock][0], arena.rocks[rock][1] + 90.0)
	await _wait(10.0)
	await _still("22_mining")
	await _tab("23_mining_tab")
	econ.store().put(s, "ferrite_ore", 1e6)
	s.set_meta("hold_full", true)
	await _wait(1.5)
	await _still("24_hold_full")
	await _wait(6.0)
	await _still("25_hold_full_later")
	# 2 Home with it.
	_by(s, home, base.global_position, base.radius + 700.0)
	await _wait(3.0)
	await _still("26_home_ahead")
	_by(s, home, base.global_position, base.radius + 60.0)
	await _wait(3.0)
	await _still("27_docked")
	await _tab("28_docked_tab")
	# 3 The merchant.
	var st: Dictionary = econ.merchants.stations[0]
	econ.store().put(s, "ferrite_ore", 200.0)
	_by(s, int(st.sys), st.pos, 900.0)
	await _wait(8.0)
	await _still("29_merchant_ahead")
	_by(s, int(st.sys), st.pos, 150.0)
	await _wait(3.0)
	await _still("30_merchant")
	await _tap(KEY_Y)
	await _wait(1.2)
	await _still("31_exchange")
	await _tap(KEY_ESCAPE)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	# 4 A gate.
	var next: int = g.system(home).links[0]
	_by(s, home, g.jump_point(home, next), 260.0)
	await _wait(3.0)
	await _still("32_gate")
	await _tap(KEY_SPACE)
	await _wait(3.0)
	await _still("33_gate_jump")
	s.jump_charge = 0.0   # (that jump is over)
