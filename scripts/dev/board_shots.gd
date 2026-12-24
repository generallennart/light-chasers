extends "res://scripts/dev/hired_shots.gd"
## Dev: stills of an enemy bot boarding you, from the defender's seat: the
## pod, the ALARM as it lands, face to face, dead.
##   -- --offline --bots=1 --scenario=1 --my-ship=Ranger --enemy-ship=Wasp --board-shots=DIR


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--board-shots="):
			_dir = a.trim_prefix("--board-shots=")
	DirAccess.make_dir_recursive_absolute(_dir)
	_go.call_deferred()


func _go() -> void:
	while not arena.crew.has(1) or arena.ships.size() < 2:
		await _wait(0.2)
	await _wait(4.0)
	var s: Node = arena.ships[arena.crew[1].ship]
	var foe: Node = null
	for id in arena.ships:
		if arena.ships[id].team != s.team:
			foe = arena.ships[id]
	for i in s.types.size():
		if Defs.family(s.types[i]) == "shield":
			s.damage_module(i, s.hp[i], 0.0, arena)
	foe.set_meta("dev_hold_lock", true)
	foe.global_position = s.global_position - s.global_basis.z * 150.0
	var id := BotBoard.make(arena, foe, "gun1")
	arena.bot_minds[id]["on"] = s.ship_id
	arena._launch(id, arena.crew[id], foe, foe.types.find("pod"), (s.global_position - foe.global_position).normalized())
	await _wait(1.0)
	await _still("1_pod")
	while arena.crew.has(id) and not arena.avatar_pos.has(id):
		await _wait(0.05)
	if not arena.crew.has(id):
		print("[board] the pod is lost")
		get_tree().quit(1)
		return
	await _wait(1.0)
	await _still("2_alarm")
	var at: Vector3 = arena.avatar_pos[id][1]
	var mine := at
	for t in ShipInterior.tiles(s):
		var q := ShipInterior.tile_center(t)
		if ShipInterior.walkable(s, t) and ShipInterior.line_of_sight(s, q, at) and q.distance_to(at) > mine.distance_to(at) and q.distance_to(at) < 6.0:
			mine = q
	_look(s, mine, at)
	await _wait(0.8)
	await _still("3_face_to_face")
	await _wait(0.9)
	await _still("4_it_shoots")
	arena.crew[id].hp = 5.0
	arena._kill(id, "shot:1")
	await _wait(0.12)
	await _still("5_down")
	get_tree().quit(0)
