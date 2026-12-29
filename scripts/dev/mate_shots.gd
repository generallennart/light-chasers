extends "res://scripts/dev/hired_shots.gd"
## Dev: people without a player in the game: a crewmate at the gun, one who
## carries, one shot at the gun and one on foot, a bot team's gunner, a boarder.
##   -- --offline --bots=1 --scenario=1 --my-ship=Vanguard --enemy-ship=Ranger --mate-shots=DIR [--mate-foe]   (only the enemy's)


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--mate-shots="):
			_dir = a.trim_prefix("--mate-shots=")
	DirAccess.make_dir_recursive_absolute(_dir)
	_go.call_deferred()


func _falling(n: String) -> void:
	for k in 4:
		await _wait([0.15, 0.25, 0.5, 1.0][k])
		await _still("%s_%d" % [n, k])
	await _wait(3.5)
	await _still(n + "_gone")


func _by(s: Node, at: Vector3) -> void:
	_look(s, ShipInterior.open_spot(s, ShipInterior.tile_of(at), at + Vector3(1.0, 0, 0.9)), at)
	await _wait(1.2)


func _go() -> void:
	while not arena.crew.has(1) or arena.ships.size() < 2:
		await _wait(0.2)
	await _wait(5.0)
	var s: Node = arena.ships[arena.crew[1].ship]
	var foe: Node = arena.ships.values().filter(func(o): return o.team != s.team)[0]
	s.set_meta("crew_rule", true)
	s.crew_drones = 2
	await _wait(1.5)
	if not "--mate-foe" in OS.get_cmdline_user_args():
		await _ours(s)
	await _theirs(s, foe)
	get_tree().quit()


func _ours(s: Node) -> void:
	var gun: String = CrewDrones.guns(s)[0]
	print("[race] ", CrewDrones.give(arena, s, 0, gun), s.crew_jobs, s.crew_drones)
	for k in 80:
		await _wait(0.25)
		if gun in s.hand_seats:
			break
	await _by(s, ShipInterior.tile_center(ShipInterior.seat_tile(s, gun)))
	await _still("1_at_the_gun")
	for i in s.types.size():
		if Supply.kind(s.types[i]) == "energy":
			s.store[i] = 0.0
	CrewDrones.give(arena, s, 1, "carry")
	for k in 60:
		await _wait(0.25)
		var up := CrewDrones._walkers(s)
		if not up.is_empty() and int(s.house_drones[up[0]].get("has", 0)) == 1:
			break
	var w := CrewDrones._walkers(s)
	print("[race] on foot ", s.house_drones)
	if not w.is_empty():
		await _by(s, s.house_drones[w[0]].at)
		await _still("2_carries")
		await _by(s, s.house_drones[w[0]].at)
		w = CrewDrones._walkers(s)
		BayDrones.hurt(arena, s, w[0], 999.0, 0)
		await _falling("3_falls_on_foot")
	if not s.hand_seats.is_empty():
		gun = s.hand_seats[0]
		await _by(s, ShipInterior.tile_center(ShipInterior.seat_tile(s, gun)))
		arena.hurt_drone(s, gun, 999.0)
		await _falling("4_falls_at_the_gun")


func _theirs(s: Node, foe: Node) -> void:
	var gun: String = CrewDrones.guns(s)[0]
	await _by(foe, ShipInterior.tile_center(ShipInterior.seat_tile(foe, arena.drone_seats(foe)[-1])))
	await _still("5_bot_team")
	arena.hurt_drone(foe, arena.drone_seats(foe)[-1], 999.0)
	await _falling("6_bot_team_falls")
	var id := BotBoard.make(arena, foe, "helm")
	var at: Vector3 = arena.avatar_pos[1][1]
	await _by(s, ShipInterior.tile_center(ShipInterior.seat_tile(s, gun)))
	at = arena.avatar_pos[1][1]
	arena._put_on_foot(id, s.ship_id, ShipInterior.open_spot(s, ShipInterior.tile_of(at), at + Vector3(-1.0, 0, 0.8)))
	arena._sync_crew.rpc(arena.crew)
	await _wait(0.6)
	await _still("7_boarder")
	arena._kill(id, "test")
	await _falling("8_boarder_falls")
