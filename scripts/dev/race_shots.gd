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
	foe.global_position = s.global_position + Vector3(150, 40, -160)
	Skill.become(arena, 1, "slug")
	var n := 0
	for i in foe.types.size():
		if foe.types[i] in ["reactor", "medbay", "bridge"]:
			var t := ShipInterior.nearest_walkable(foe, foe.cells[i])
			arena.crew[9500 + n] = {"team": foe.team, "ship": 0, "seat": "", "walk": foe.ship_id, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
			arena.avatar_pos[9500 + n] = [foe.ship_id, ShipInterior.tile_center(t), 0.0, ""]
			n += 1
	await _wait(3.0)
	await _still("sense")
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
	get_tree().quit()
