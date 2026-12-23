extends Node
## Dev: stills of what a race does that can be seen, from the real rules.
##   -- --offline --bots=0 --scenario=1 --my-ship=Ranger --enemy-ship=Vanguard --race-shots=DIR
## [--race-figures=rock,mantis,...]: only those races standing about in your ship.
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
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--race-figures="):
			await _figures(s, a.get_slice("=", 1).split(","))
			get_tree().quit()
			return
		if a.begins_with("--race-wall") or a == "--race-burst":
			await _wall_or_burst(s, a == "--race-burst")
			get_tree().quit()
			return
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
	for m in [35, 70, 300]:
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
	var by := RoomSeal.ways(s, part) + RoomSeal.ladders(s, part)
	var way: Array = by[0]
	arena._put_on_foot(1, s.ship_id, ShipInterior.tile_center(way[1]))
	arena._sync_crew.rpc(arena.crew)
	await _wait(3.0)
	await _still("seal_outside")
	# A room somebody else closed, from the far end of its ladder.
	s.sealed = {}
	RoomSeal.step(s, 99.0)
	for i in s.types.size():
		var over := RoomSeal.ladders(s, i)
		if not over.is_empty() and ShipInterior.walkable(s, over[0][1]) and Defs.family(s.types[i]) != "corridor":
			RoomSeal.start(s, i)
			arena._put_on_foot(1, s.ship_id, ShipInterior.tile_center(over[0][1]))
			arena._sync_crew.rpc(arena.crew)
			await _wait(3.0)
			await _still("seal_ladder")
			break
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


## --race-wall[=out0|out1|in0|in1][--race-wall-end: only its last seconds]: the Crystal's wall grows, somebody leaves, it crumbles.
## --race-burst: a Zoltan dies in the room and one beside a wall. Film either
## with --write-movie X.avi --fixed-fps 30.
func _wall_or_burst(s: Node, burst: bool) -> void:
	var foe_team := 1 - int(s.team)
	var bed: int = maxi(s.types.find("medbay"), 0)
	if burst:
		var here := ShipInterior.tile_center(ShipInterior.nearest_walkable(s, s.cells[bed]))
		arena._put_on_foot(1, s.ship_id, here)
		var free := Vector3.RIGHT
		for d in 16:   # the widest free way in this room
			var way := Vector3(cos(d * TAU / 16), 0, sin(d * TAU / 16))
			if ShipInterior.line_of_sight(s, here, here + way * 2.9) and way.z > -0.3:
				free = way
		for k in 3:
			arena.crew[9700] = {"team": [s.team, foe_team, foe_team][k], "ship": 0, "seat": "", "walk": s.ship_id, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}, "race": "zoltan"}
			arena.avatar_pos[9700] = [s.ship_id, here + free * [1.4, 1.4, 2.3][k], 0.4, ""]
			arena._sync_crew.rpc(arena.crew)
			await _wait(2.0)
			await _still("burst_%d_before" % k)
			Skill.burst(arena, 9700)
			arena.crew.erase(9700)
			arena.avatar_pos.erase(9700)
			for f in 13:
				await get_tree().process_frame
				await _still("burst_%d_%02d" % [k, f])
			await _wait(1.0)
		return
	var way := []
	for i in s.types.size():
		for w in RoomSeal.ways(s, i):
			if (way.is_empty() or i == bed) and w[0].y == w[1].y and s.door_set.has(ShipInterior.door_key(w[0], w[1])):
				way = w
	var part := RoomSeal.room_at(s, way[0])
	var a: Vector3 = ShipInterior.tile_center(way[0])
	var b: Vector3 = ShipInterior.tile_center(way[1])
	var out := (b - a).normalized()
	var mid := (a + b) * 0.5
	arena.crew[9700] = {"team": s.team, "ship": 0, "seat": "", "walk": s.ship_id, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}, "race": "crystal"}
	for side in 2:   # you stand outside, then inside
		for team in [s.team, foe_team]:
			var only := ""
			for x in OS.get_cmdline_user_args():
				if x.begins_with("--race-wall="):
					only = x.get_slice("=", 1)
			if only != "" and only != "%s%d" % [["out", "in"][side], team]:
				continue
			arena._put_on_foot(1, s.ship_id, mid + out * (1.6 if side == 0 else -1.6))
			arena.avatar_pos[9700] = [s.ship_id, mid - out * 1.7 + out.cross(Vector3.UP) * 0.7, atan2(-out.x, -out.z), ""]
			arena._sync_crew.rpc(arena.crew)
			await _wait(1.5)
			var n := "wall_%s_%d" % [["out", "in"][side], team]
			RoomSeal.start(s, part, team)
			for f in 3:
				await _wait(0.1)
				await _still("%s_grow%d" % [n, f])
			await _wait(1.2)
			await _still(n + "_shut")
			if "--race-wall-end" in OS.get_cmdline_user_args():
				s.seal_left[part] = 2.6
				await _wait(4.0)
				return
			if side == 0:
				for f in 14:
					arena.avatar_pos[9700][1] = mid + out * (-1.2 + 0.2 * f)
					await _wait(0.06)
					if f in [4, 6, 9, 13]:
						await _still("%s_leave%d" % [n, f])
			for left in [1.3, 0.6, 0.15]:
				while float(s.seal_left.get(part, 0.0)) > left:
					await get_tree().process_frame
				await _still("%s_left_%.1f" % [n, left])
			await _wait(1.5)
			await _still(n + "_gone")


## You are each race once, in the room with a medbay; the others stand round.
func _figures(s: Node, races: PackedStringArray) -> void:
	var bed: int = maxi(s.types.find("medbay"), 0)
	var at: Vector3 = ShipInterior.tile_center(ShipInterior.nearest_walkable(s, s.cells[bed]))
	arena._put_on_foot(1, s.ship_id, at)
	for k in races.size():
		Skill.become(arena, 1, races[k])
		for j in races.size() - 1:
			var id := 9500 + j
			arena.crew[id] = {"team": s.team, "ship": s.ship_id, "seat": "", "walk": s.ship_id, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}, "race": races[(k + j + 1) % races.size()]}
			arena.avatar_pos[id] = [s.ship_id, at + Vector3(-1.3 + 1.3 * j, 0, -1.5 - 0.3 * (j % 2)), [0.0, 2.6, -1.2][j % 3], ""]
		arena._sync_crew.rpc(arena.crew)
		await _wait(2.5)
		await _still("figures_" + races[k])
	# As close as a body gets: back to a shut door, back to a wall, turning.
	var way := []
	for i in s.types.size():
		for w in RoomSeal.ways(s, i):
			if way.is_empty() and w[0].y == w[1].y:
				way = w
	var a: Vector3 = ShipInterior.tile_center(way[0])
	var b: Vector3 = ShipInterior.tile_center(way[1])
	var out := (b - a).normalized()
	for j in races.size() - 1:
		arena.avatar_pos[9500 + j] = [s.ship_id, a + Vector3(0, -50, 0), 0.0, ""]
	for r in ["slug", "crystal", "rock"]:
		if not r in races:
			continue
		Skill.become(arena, 1, r)
		s.doors[Doorways.key(way[0], way[1])] = ShipInterior.DOOR_CLOSED
		for k in 3:
			var at_door := (a + b) * 0.5 + out * (ShipInterior.BODY_R if k == 0 else 1.0)
			if k > 0:   # turning on the spot beside the corridor's wall
				at_door = (a + b) * 0.5 + out * ShipInterior.BODY_R + out.cross(Vector3.UP) * 0.8
			arena._put_on_foot(1, s.ship_id, at_door)
			arena.controller._walk_yaw = atan2(-out.x, -out.z) + [0.0, 0.0, 0.8][k]
			arena.controller._face_yaw = arena.controller._walk_yaw
			await _wait(1.5)
			await _still("close_%s_%s" % [r, ["door", "wall", "wall_turned"][k]])
	for j in races.size() - 1:
		arena.crew.erase(9500 + j)
		arena.avatar_pos.erase(9500 + j)
