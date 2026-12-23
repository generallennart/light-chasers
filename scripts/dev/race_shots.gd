extends Node
## Dev: stills of what a race does that can be seen, from the real rules.
##   -- --offline --bots=0 --scenario=1 --my-ship=Ranger --enemy-ship=Vanguard --race-shots=DIR
## seal: the Crystal's closed medbay from the corridor; sense: the Slug's sight.

var arena: Node
var _dir := ""


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--race-shots="):
			_dir = a.trim_prefix("--race-shots=")
	DirAccess.make_dir_recursive_absolute(_dir)
	_go.call_deferred()


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, true).timeout


func _still(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_dir, n])
	print("[race] " + n)


func _go() -> void:
	while not arena.crew.has(1) or arena.ships.size() < 2:
		await _wait(0.2)
	await _wait(6.0)
	var s: Node = arena.ships[arena.crew[1].ship]
	var foe: Node = null
	for id in arena.ships:
		if arena.ships[id].team != s.team:
			foe = arena.ships[id]
	Skill.become(arena, 1, "slug")
	var n := 0
	for i in foe.types.size():
		if foe.types[i] in ["reactor", "medbay", "bridge"]:
			var t := ShipInterior.nearest_walkable(foe, foe.cells[i])
			arena.crew[9500 + n] = {"team": foe.team, "ship": 0, "seat": "", "walk": foe.ship_id, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
			arena.avatar_pos[9500 + n] = [foe.ship_id, ShipInterior.tile_center(t), 0.0, ""]
			n += 1
	s.target_id = foe.ship_id
	for m in [70, 300]:
		for k in 30:
			foe.global_position = s.global_position + Vector3(0.62, 0.3, -0.72).normalized() * float(m)
			await _wait(0.1)
		await _still("sense_%d" % m)
	for k in n:
		arena.crew.erase(9500 + k)
		arena.avatar_pos.erase(9500 + k)
	Skill.become(arena, 1, "crystal")
	var bed: int = s.types.find("medbay")
	arena._put_on_foot(1, s.ship_id, ShipInterior.tile_center(ShipInterior.nearest_walkable(s, s.cells[maxi(bed, 0)])))
	arena._sync_crew.rpc(arena.crew)
	await _wait(3.0)
	await _still("seal_ready")
	arena.close_room()
	await _wait(1.0)
	await _still("seal_inside")
	var part: int = s.seal_left.keys()[0]
	var way: Array = RoomSeal.ways(s, part)[0]
	arena._put_on_foot(1, s.ship_id, ShipInterior.tile_center(way[1]))
	arena._sync_crew.rpc(arena.crew)
	await _wait(3.0)
	await _still("seal_outside")
	# A Lanius in that room (the wall is down by then), from the corridor.
	s.sealed = {}
	RoomSeal.step(s, 99.0)
	var gun := -1
	var room_way := []
	for i in s.types.size():
		if Defs.family(s.types[i]) in ["reactor", "shield"]:
			var ws := RoomSeal.ways(s, i)
			if not ws.is_empty():
				gun = i
				room_way = ws[0]
	arena.crew[9600] = {"team": s.team, "ship": 0, "seat": "", "walk": s.ship_id, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}, "race": "lanius"}
	Net.players[9600] = "Anna"
	arena.avatar_pos[9600] = [s.ship_id, ShipInterior.tile_center(room_way[0]), 0.0, ""]
	arena._put_on_foot(1, s.ship_id, ShipInterior.tile_center(room_way[1]))
	arena._sync_crew.rpc(arena.crew)
	await _wait(4.0)
	await _still("no_air")
	# The same deck seen from another one.
	var up: Vector3i = way[1]
	for t in ShipInterior.tiles(s):
		if absi(t.y - way[1].y) == 1 and ShipInterior.walkable(s, t):
			up = t
	RoomSeal.start(s, part)
	arena._put_on_foot(1, s.ship_id, ShipInterior.tile_center(up))
	arena._sync_crew.rpc(arena.crew)
	await _wait(1.5)
	arena.controller._dev_peek = "down" if up.y > way[1].y else "up"
	await _wait(1.0)
	await _still("seal_peek")
	# The same plan with a boarder in the reactor: unseen, then by cameras.
	Net.players.erase(9600)
	arena.crew.erase(9600)
	arena.avatar_pos.erase(9600)
	arena.crew[9601] = {"team": foe.team, "ship": 0, "seat": "", "walk": s.ship_id, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
	arena.avatar_pos[9601] = [s.ship_id, ShipInterior.tile_center(ShipInterior.nearest_walkable(s, s.cells[s.types.find("reactor")])), 0.0, ""]
	await _wait(1.0)
	await _still("plan_unseen")
	arena.crew[9602] = {"team": s.team, "ship": s.ship_id, "seat": "control", "walk": 0, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
	await _wait(1.0)
	await _still("plan_cameras")
	arena.crew.erase(9602)
	Skill.become(arena, 1, "slug")
	await _wait(3.0)
	await _still("plan_slug")
	arena.crew.erase(9601)
	arena.avatar_pos.erase(9601)
	arena.controller._dev_peek = ""
	for c in arena.get_children():
		if c is GameMenu:
			c.open()
			await _wait(0.5)
			await _still("esc")
			c.open_races()
			await _wait(0.5)
			await _still("race_match")
	get_tree().quit()
