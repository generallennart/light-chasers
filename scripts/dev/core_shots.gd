extends "res://scripts/dev/race_shots.gd"
## Dev: stills of the match Core on a carrier's back.
##   -- --offline --bots=0 --scenario=1 --my-ship=Vanguard --enemy-ship=Ranger --core-shots=DIR


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--core-shots="):
			_dir = a.trim_prefix("--core-shots=")
	DirAccess.make_dir_recursive_absolute(_dir)
	_go.call_deferred()


func _put(peer: int, name: String, race: String, s: Node, at: Vector3, yaw: float, extra: Dictionary) -> void:
	Net.players[peer] = name
	arena.crew[peer] = {"team": s.team, "ship": 0, "seat": "", "walk": s.ship_id, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}, "race": race}
	arena.crew[peer].merge(extra, true)
	arena.avatar_pos[peer] = [s.ship_id, at, yaw, ""]


## The walkable place with the most open floor around it (three cells wide).
func _open_floor(s: Node) -> Vector3:
	var best := Vector3.ZERO
	var most := -1
	for t: Vector3i in ShipInterior.tiles(s):
		if not ShipInterior.walkable(s, t):
			continue
		var c := ShipInterior.tile_center(t)
		var n := 0
		for d in [Vector3(-2.6, 0, 0), Vector3(2.6, 0, 0), Vector3(0, 0, 2.6), Vector3(0, 0, 4.5), Vector3(0, 0, -2.6)]:
			if ShipInterior.line_of_sight(s, c, c + d):
				n += 2 if d.z > 0.0 else 1
		if n > most:
			most = n
			best = c
	return best


func _go() -> void:
	while not arena.crew.has(1) or arena.ships.size() < 2:
		await _wait(0.2)
	await _wait(5.0)
	var s: Node = arena.ships[arena.crew[1].ship]
	var mid := _open_floor(s)
	arena._put_on_foot(1, s.ship_id, mid)
	arena._sync_crew.rpc(arena.crew)
	arena.controller._walk_yaw = 0.0
	arena.crew[1]["dev_core"] = 1
	await _wait(2.0)
	await _still("mine")
	# A friend with four batteries beside you, another carrier side on ahead.
	arena.crew[1].erase("dev_core")
	_put(9801, "Cleo", "human", s, mid + Vector3(-1.7, 0, 0.9), 0.0, {"carry": 4})
	_put(9802, "Dan", "engi", s, mid + Vector3(1.6, 0, 0.9), 0.0, {"dev_core": 0})
	await _wait(1.5)
	await _still("beside_batteries")
	arena.avatar_pos[9802][2] = PI * 0.5
	arena.crew[9801].carry = 0
	arena.crew[9801]["dev_core"] = 2
	arena.avatar_pos[9801][2] = PI
	await _wait(1.5)
	await _still("side_and_front")
	# In the enemy's hull, for a pilot with good scanners.
	var foe: Node = null
	for id in arena.ships:
		if arena.ships[id].team != s.team:
			foe = arena.ships[id]
	arena.crew.erase(9801)
	arena.crew.erase(9802)
	var top := -99
	for t: Vector3i in ShipInterior.tiles(foe):
		if ShipInterior.walkable(foe, t):
			top = maxi(top, t.y)
	var spots: Array = ShipInterior.tiles(foe).keys().filter(func(t): return ShipInterior.walkable(foe, t) and t.y == top)
	for k in 2:
		_put(9801 + k, "", "human", foe, ShipInterior.tile_center(spots[k * (spots.size() - 1)]), 0.0, {"dev_core": k} if k == 0 else {"carry": 4})
	arena._put_in_seat(1, s.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	s.target_id = foe.ship_id
	var ear: int = s.types.find("medbay")   # this room is a deep scanner for the still
	s.types[ear] = "deep_scanner"
	for m in [40, 90]:
		for k in 30:
			foe.global_position = s.global_position + Vector3(0.3, -0.35, -0.85).normalized() * float(m)
			s.online[ear] = 1
			await _wait(0.1)
		await _still("scanned_%d" % m)
	get_tree().quit()
