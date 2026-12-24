extends "res://scripts/dev/race_shots.gd"
## Dev: stills of crew drones you buy (bar, gun line, one carrying) and of
## what R lights up before the hold (door, fire, hole, charge).
##   -- --offline --bots=0 --scenario=1 --my-ship=Vanguard --enemy-ship=Ranger --hired-shots=DIR


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--hired-shots="):
			_dir = a.trim_prefix("--hired-shots=")
	DirAccess.make_dir_recursive_absolute(_dir)
	_go.call_deferred()


func _look(s: Node, at: Vector3, to: Vector3) -> void:
	arena._put_on_foot(1, s.ship_id, at)
	arena._sync_crew.rpc(arena.crew)
	arena.controller._walk_yaw = atan2(-(to - at).x, -(to - at).z)
	arena.controller._face_yaw = arena.controller._walk_yaw


func _go() -> void:
	while not arena.crew.has(1) or arena.ships.size() < 2:
		await _wait(0.2)
	await _wait(5.0)
	var s: Node = arena.ships[arena.crew[1].ship]
	var foe: Node = null
	for id in arena.ships:
		if arena.ships[id].team != s.team:
			foe = arena.ships[id]
	s.set_meta("crew_rule", true)
	s.set_meta("crew_start", 1)
	await _wait(1.0)
	await _still("1_bar_one_of_%d" % CrewDrones.room(s))
	foe.global_position = s.global_position - s.global_basis.z * 260.0
	s.target_id = foe.ship_id
	await _wait(1.0)
	print("[race] ", CrewDrones.line(arena, s))
	await _still("2_shoots_at")
	# At my gun, the drone gets up; the other guns are empty.
	var gun: String = s.hand_seats[0]
	var t := ShipInterior.seat_tile(s, gun)
	_look(s, ShipInterior.open_spot(s, t, ShipInterior.tile_center(t) + Vector3(0.9, 0, 0.9)), ShipInterior.tile_center(t))
	await _wait(1.5)
	await _still("3_at_its_gun")
	arena._put_in_seat(1, s.ship_id, gun)
	for q in CrewDrones.guns(s):
		if q != gun:
			Net.players[9801] = "Cleo"
			arena.crew[9801 + CrewDrones.guns(s).find(q)] = {"team": s.team, "ship": 0, "seat": "", "walk": s.ship_id, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
			arena._put_in_seat(9801 + CrewDrones.guns(s).find(q), s.ship_id, q)
	arena._sync_crew.rpc(arena.crew)
	for i in s.types.size():
		if Supply.kind(s.types[i]) == "energy":
			s.store[i] = 0.0
	await _wait(1.0)
	for k in 60:
		await _wait(0.25)
		var w := CrewDrones._walkers(s)
		if not w.is_empty() and s.house_drones[w[0]].job == "carry" and k > 6:
			break
	var w := CrewDrones._walkers(s)
	if not w.is_empty():
		var at: Vector3 = s.house_drones[w[0]].at
		_look(s, ShipInterior.open_spot(s, ShipInterior.tile_of(at), at + Vector3(0.9, 0, 0.9)), at)
		await _wait(0.6)
	print("[race] ", s.house_drones)
	await _still("4_carries")
	# What R works on, before the hold: two shut doors in reach of an enemy
	# ship, each looked at in turn; then a hole and a fire at home.
	foe.drones_down = PackedStringArray(foe.seats())
	arena._update_bots_gone(foe)
	for k: Vector4i in ShipInterior.door_edges(foe):
		var near: Array = ShipInterior.door_edges(foe).filter(func(o): return o != k and o.y == k.y and not ShipInterior.is_hatch(o) and ShipInterior.door_mid(o).distance_to(ShipInterior.door_mid(k)) < 2.4)
		if near.is_empty() or ShipInterior.is_hatch(k):
			continue
		var a := ShipInterior.door_mid(k)
		var b := ShipInterior.door_mid(near[0])
		var at := ShipInterior.tile_center(ShipInterior.tile_of(a.lerp(b, 0.5)))
		if at.distance_to(a) > 1.9 or at.distance_to(b) > 1.9:
			continue
		_look(foe, at, a)
		await _wait(1.2)
		print("[race] door ", arena.controller.fix_now)
		await _still("5_door_a")
		_look(foe, at, b)
		await _wait(1.2)
		print("[race] door ", arena.controller.fix_now)
		await _still("6_door_b")
		break
	var ft := ShipInterior.seat_tile(s, "helm")
	for q in ShipInterior.tiles(s):
		if ShipInterior.walkable(s, q) and ShipInterior.walkable(s, q + Vector3i(1, 0, 0)) and ShipInterior.line_of_sight(s, ShipInterior.tile_center(q), ShipInterior.tile_center(q + Vector3i(1, 0, 0))):
			ft = q
			break
	s.breaches = {ft + Vector3i(1, 0, 0): 0.2}
	_look(s, ShipInterior.tile_center(ft) + Vector3(0.5, 0, 0), ShipInterior.tile_center(ft + Vector3i(1, 0, 0)))
	await _wait(1.0)
	print("[race] hole ", arena.controller.fix_now)
	await _still("7_hole")
	s.breaches = {}
	s.fires = {ft + Vector3i(1, 0, 0): 1.0}
	await _wait(1.0)
	await _still("8_fire")
	get_tree().quit()
