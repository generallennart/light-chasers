extends "res://scripts/dev/race_shots.gd"
## Dev: stills of asking for a friend's station, the Core on its carrier's
## back, and a take paused by a stun.
##   -- --offline --bots=0 --scenario=1 --my-ship=Vanguard --enemy-ship=Ranger --seat-shots=DIR


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seat-shots="):
			_dir = a.trim_prefix("--seat-shots=")
	DirAccess.make_dir_recursive_absolute(_dir)
	_go.call_deferred()


func _pal(peer: int, name: String, s: Node) -> void:
	Net.players[peer] = name
	arena.crew[peer] = {"team": arena.crew[1].team, "ship": 0, "seat": "", "walk": s.ship_id, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}


func _go() -> void:
	while not arena.crew.has(1) or arena.ships.size() < 2:
		await _wait(0.2)
	await _wait(5.0)
	var s: Node = arena.ships[arena.crew[1].ship]
	var foe: Node = null
	for id in arena.ships:
		if arena.ships[id].team != s.team:
			foe = arena.ships[id]
	var t := ShipInterior.seat_tile(s, "gun1")
	var mid := ShipInterior.tile_center(t)
	var at := ShipInterior.open_spot(s, t, mid + Vector3(0.9, 0, 0.9))
	_pal(9801, "Cleo", s)
	arena._put_in_seat(9801, s.ship_id, "gun1")
	arena._put_on_foot(1, s.ship_id, at)
	arena._sync_crew.rpc(arena.crew)
	var d := mid - at
	arena.controller._walk_yaw = atan2(-d.x, -d.z)
	await _wait(1.5)
	await _still("1_ask")
	arena.request_sit()
	await _wait(0.8)
	await _still("2_asked")
	arena.crew[9801].erase("asked")
	arena.last_input[9801] = arena._time - SeatSwap.AWAY
	await _wait(0.8)
	await _still("3_away")
	arena.last_input[9801] = arena._time
	arena.stun_person(9801, 5.0)
	await _wait(0.8)
	await _still("3_stunned")
	arena.crew[9801].erase("stun")
	# I sit, Dan asks me.
	arena.last_input[9801] = arena._time
	arena._put_on_foot(9801, s.ship_id, at)
	arena._put_in_seat(1, s.ship_id, "gun1")
	arena.crew[1]["asked"] = {"by": 9801, "seat": "gun1"}
	arena.seat_asks[[9801, 1]] = arena._time
	await _wait(1.5)
	print("[race] ", SeatSwap.asked_line(arena, 1), arena.crew[1])
	await _still("4_i_am_asked")
	# The Core: two carriers and me.
	var free := []
	for q in ShipInterior.tiles(s):
		if ShipInterior.walkable(s, q) and ShipInterior.line_of_sight(s, ShipInterior.tile_center(q), ShipInterior.tile_center(q) + Vector3(0, 0, -2.6)):
			free.append(ShipInterior.tile_center(q))
	var mine: Vector3 = free[free.size() / 2]
	arena._put_on_foot(1, s.ship_id, mine)
	arena.crew[1]["dev_core"] = 1
	arena.crew[9801]["dev_core"] = 0
	arena.avatar_pos[9801] = [s.ship_id, mine + Vector3(0.9, 0, -1.6), 0.6, ""]
	arena.controller._walk_yaw = 0.0
	await _wait(1.5)
	await _still("5_core")
	# A take of the other ship, stunned in the middle.
	arena.crew[1].erase("dev_core")
	foe.drones_down = PackedStringArray(foe.seats())
	arena._put_on_foot(1, foe.ship_id, ShipInterior.open_spot(foe, ShipInterior.seat_tile(foe, "helm"), ShipInterior.tile_center(ShipInterior.seat_tile(foe, "helm")) + Vector3(0.6, 0, 0.6)))
	arena._update_bots_gone(foe)
	await _wait(1.0)
	arena.request_sit()
	await _wait(5.0)
	arena.stun_person(1, 4.0)
	await _wait(2.0)
	print("[race] take ", arena._captures)
	await _still("6_take_stunned")
	get_tree().quit()
