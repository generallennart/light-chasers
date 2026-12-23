extends Node
## Dev: stills of the drones out of a bay, from the real rules. Two storage
## rooms of the own ship become bays (no preset has one yet).
##   -- --offline --bots=0 --scenario=1 --my-ship=Vanguard --enemy-ship=Ranger --drone-shots=DIR
## [--drone-boarder]: you, blue, aboard a red ship (--enemy-ship=Vanguard) before
## its watch drone: standing, then taking aim.
## [--drone-rack]: the bays' racks with three bodies to none, and off.
## [--drone-fix]: a bot leaves its burning, then its holed station (BotFix).
## [--drone-bodies]: only the bodies, posed round you in a lit and a dark room.

var arena: Node
var _dir := ""


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--drone-shots="):
			_dir = a.trim_prefix("--drone-shots=")
	DirAccess.make_dir_recursive_absolute(_dir)
	_go.call_deferred()


## Turns blocks of 2 x 2 storage cells into these parts, in memory only.
static func swap_bays(design: String, parts: Array) -> void:
	var d := DesignLib.get_design(design)
	var left := parts.duplicate()
	var hold := {}
	for c in d.cells:
		if c[0] == "cargo":
			hold[Vector3i(c[1], c[2], c[3])] = c
	for at: Vector3i in hold.keys():
		var four := [at, at + Vector3i(1, 0, 0), at + Vector3i(0, 0, 1), at + Vector3i(1, 0, 1)]
		if left.is_empty() or not four.all(func(p): return hold.has(p)):
			continue
		for p in four.slice(1):
			d.cells.erase(hold[p])
			hold.erase(p)
		hold[at][0] = left.pop_front()
		hold[at][4] = ""
		hold.erase(at)
	print("[drone] bays not placed: ", left)
	DesignLib._saved[design] = d


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, true).timeout


func _still(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_dir, n])
	print("[drone] " + n)


func _stand(s: Node, at: Vector3, look: Vector3) -> void:
	arena._put_on_foot(1, s.ship_id, at)
	arena._sync_crew.rpc(arena.crew)
	await _wait(0.4)
	var d := look - at
	arena.controller._walk_yaw = atan2(-d.x, -d.z)


## The spot `far` metres of way from `to`, on the way to `from`.
func _on_way(s: Node, to: Vector3, from: Vector3, far: float) -> Vector3:
	var w = BayDrones.way(s, to, func(p, _t): return p.distance_to(from) < 0.8)
	return BayDrones._pos(w[mini(w.size() - 1, int(far / FloorPlan.SPOT))]) if w != null and not w.is_empty() else from


func _go() -> void:
	while not arena.crew.has(1) or arena.ships.size() < 2:
		await _wait(0.2)
	await _wait(5.0)
	var s: Node = arena.ships[arena.crew[1].ship]
	arena.crew[9600] = {"team": s.team, "ship": s.ship_id, "seat": "helm", "walk": 0, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
	Net.players[9600] = "Anna"
	arena.crew[9602] = {"team": s.team, "ship": s.ship_id, "seat": "control", "walk": 0, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
	Net.players[9602] = "Ben"
	await _wait(1.0)
	if "--drone-rack" in OS.get_cmdline_user_args():
		for type in ["drones", "drones_watch"]:
			var i: int = s.types.find(type)
			var mid := ShipInterior.tile_center(s.cells[i]) + Vector3(1, 0, 1)
			await _stand(s, mid + Vector3(-1.0, 0, 1.0), mid + Vector3(-0.6, 0, -1.4))
			for left in [3, 2, 1, 0]:
				s.drone_rack = {i: left}
				await _wait(0.6)
				await _still("rack_%s_%d" % [type, left])
			s.drone_rack = {i: 2}
			s.interior.dev_off[i] = true
			await _wait(0.6)
			await _still("rack_%s_off" % type)
			s.interior.dev_off.erase(i)
			await _stand(s, mid + Vector3(1.25, 0, 0.5), mid)
			await _wait(0.6)
			await _still("rack_%s_side" % type)
		get_tree().quit()
		return
	if "--drone-fix" in OS.get_cmdline_user_args():
		await _fix(s)
		get_tree().quit()
		return
	if "--drone-boarder" in OS.get_cmdline_user_args():
		await _boarder(arena.ships.values().filter(func(o): return o.team != s.team)[0])
		get_tree().quit()
		return
	if "--drone-bodies" in OS.get_cmdline_user_args():
		await _bodies(s)
		get_tree().quit()
		return
	var mend: int = s.types.find("drones")
	var watch: int = s.types.find("drones_watch")
	print("[drone] bays ", mend, " ", watch, " powered ", s.is_online(mend), s.is_online(watch))
	var helm := ShipInterior.tile_center(ShipInterior.seat_tile(s, "helm"))
	var bay := ShipInterior.open_spot(s, ShipInterior.nearest_walkable(s, s.cells[mend]), ShipInterior.tile_center(s.cells[mend]))
	await _stand(s, bay, ShipInterior.tile_center(s.cells[mend]) + Vector3(0, 0, -2))
	await _wait(2.0)
	await _still("bay_empty_hands")
	arena.crew[1].carry = 1
	arena._sync_crew.rpc(arena.crew)
	await _wait(1.0)
	await _still("bay_battery")
	arena.crew[1].carry = 0
	BayDrones.start(arena, s, mend)
	helm = ShipInterior.tile_center(ShipInterior.nearest_walkable(s, s.cells[s.types.find("reactor")]))
	var fire := ShipInterior.tile_of(helm)
	s.fires = {fire: 1.0}
	arena._sync_crew.rpc(arena.crew)
	await _wait(0.6)
	await _still("bay_started")
	var pt := _on_way(s, helm, bay, 5.0)
	await _stand(s, pt, helm)
	for k in 200:
		if s.house_drones.has(mend) and s.house_drones[mend].job == "fire":
			break
		if k == 20:
			await _still("walking")
		await _wait(0.1)
	await _stand(s, _on_way(s, s.house_drones[mend].at, bay, 1.5), s.house_drones[mend].at)
	await _wait(1.0)
	await _still("fire")
	print("[drone] fire left ", s.fires)
	s.fires = {}
	# A boarder, seen by the watch drone.
	arena.crew[9601] = {"team": s.team + 1, "ship": 0, "seat": "", "walk": s.ship_id, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
	arena.avatar_pos[9601] = [s.ship_id, helm, 0.0, ""]
	BayDrones.start(arena, s, watch)
	for k in 200:
		if s.house_drones[watch].job == "shoot":
			break
		await _wait(0.1)
	var at: Vector3 = s.house_drones[watch].at
	await _stand(s, _on_way(s, at, bay, 2.0), at)
	await _wait(1.2)
	await _still("watch_ours")
	# The same drone from the boarder's side.
	arena.crew.erase(9601)
	arena.avatar_pos.erase(9601)
	var c: Dictionary = arena.crew[1]
	var team: int = c.team
	c.team = team + 1
	c.hp = 100.0
	await _stand(s, ShipInterior.tile_center(fire), s.house_drones[watch].at)
	s.house_drones[watch].hp = 40.0
	for k in 60:
		await _wait(0.1)
		c.hp = 100.0
		var d: Vector3 = s.house_drones[watch].at - arena.avatar_pos[1][1]
		arena.controller._walk_yaw = atan2(-d.x, -d.z)
	await _still("watch_theirs")
	for k in 3:
		arena._time += 5.0
		arena.shoot_bay_drone(s.ship_id, watch)
	await _wait(0.15)
	await _still("watch_shot")
	print("[drone] watch left: ", s.house_drones.has(watch))
	get_tree().quit()


func _boarder(s: Node) -> void:
	var watch: int = s.types.find("drones_watch")
	# You at the near end of the longest free floor, the drone 3 m ahead and
	# a step aside, so that you do not hide it.
	var here := Vector3.ZERO
	var there := Vector3.ZERO
	var best := -1
	for t in ShipInterior.tiles(s):
		var c := ShipInterior.tile_center(t)
		var q := c + Vector3(1.1, 0, -2.6)
		if not ShipInterior.walkable(s, t) or not ShipInterior.can_stand(s, c) or not ShipInterior.can_stand(s, q) or not ShipInterior.line_of_sight(s, c, q):
			continue
		var free := 0
		for x in range(-3, 6):
			for z in range(-6, 3):
				var o := c + Vector3(x * 0.6, 0, z * 0.6)
				if ShipInterior.can_stand(s, o) and ShipInterior.line_of_sight(s, c, o):
					free += 1
		if free > best:
			best = free
			here = c
			there = q
	for k in 3:                              # hands enough for its power
		arena.crew[9610 + k] = {"team": s.team, "ship": s.ship_id, "seat": ["helm", "control", "gun1"][k], "walk": 0, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
		Net.players[9610 + k] = ["Cleo", "Dan", "Eva"][k]
	await _stand(s, here, here + Vector3(0, 0, -3))
	print("[drone] started ", BayDrones.start(arena, s, watch), " ", BayDrones._off(s, watch))
	var d: Dictionary = s.house_drones[watch].duplicate()
	d.at = there
	d.yaw = -2.2
	d.job = ""
	arena.set_physics_process(false)         # the moment before it sees you, held
	s.house_drones = {watch: d}
	for k in 20:
		BayDrones.look(s)
		await get_tree().process_frame
	await _still("boarder_standing")
	arena.set_physics_process(true)
	await _wait(0.8)
	await _still("boarder_aim")
	print("[drone] job ", s.house_drones[watch].job, " teams you ", arena.crew[1].team, " ship ", s.team)


func _fix(s: Node) -> void:
	arena.crew.erase(9600)
	s.set_meta("lab_crew", "hostile")
	var t := ShipInterior.seat_tile(s, "helm")
	var mid := ShipInterior.tile_center(t)
	var from := ShipInterior.open_spot(s, t, mid + Vector3(2.4, 0, 1.2))
	# The far end of the same room.
	var room := [t]
	for q: Vector3i in room:
		for d: Vector3i in ShipInterior.FLAT:
			if not q + d in room and ShipInterior.walkable(s, q + d) and ShipInterior.edge_open(s, q, q + d) and Vector3(q + d - t).length() < 3.0:
				room.append(q + d)
	var hole: Vector3i = room[-1]
	print("[drone] room ", room)
	await _stand(s, from, mid)
	await _wait(1.0)
	await _still("fix_seat")
	for harm in ["fire", "hole"]:
		if harm == "fire":
			s.fires = {t: 1.0}
		else:
			s.breaches = {hole: 0.0}
			await _stand(s, ShipInterior.open_spot(s, room[2], ShipInterior.tile_center(room[2]) + Vector3(-0.6, 0, 0.5)), ShipInterior.tile_center(hole) + Vector3(0, 0, -1))
			for k in s.air:
				s.air[k] = 30.0
		for k in 4:
			await _wait(1.0)
			await _still("fix_%s_%d" % [harm, k])
			print("[drone] ", s.bot_out, " hp ", arena._drone_hp, " home ", t, " hole ", hole, " ", s.breaches, " air ", s.air.get(t), " ", Hazards.breath(s, t))
			for m in s.interior._machines:
				if m != null and m.seat == "helm" and m.get("drone") != null and (m.drone as Node3D).visible:
					print("[drone] figure at ", s.interior.global_transform.affine_inverse() * (m.drone as Node3D).global_position)
		await _wait(5.0)
	await _still("fix_back")


## Rows: ours and the enemy's; the mending drone at work, the watch drone from
## behind, taking aim and without power; then the same without light.
func _bodies(s: Node) -> void:
	var room := ShipInterior.tile_center(ShipInterior.nearest_walkable(s, s.cells[s.types.find("drones")]))
	var best := 0
	for t in ShipInterior.tiles(s):   # the spot with the most free floor ahead
		if not ShipInterior.walkable(s, t):
			continue
		var c := ShipInterior.tile_center(t)
		var free := 0
		for x in range(-3, 4):
			for z in range(-5, 2):
				var q := c + Vector3(x * 0.6, 0, z * 0.6)
				if ShipInterior.can_stand(s, q) and ShipInterior.line_of_sight(s, c, q):
					free += 1
		if free > best:
			best = free
			room = c
	await _stand(s, room, room + Vector3(0, 0, -3))
	var states := [["mend", "mend", Vector3(-1.4, 0, -0.9)], ["watch", "stand", Vector3(0.1, 0, -1.3)], ["watch", "aim", Vector3(1.4, 0, -0.7)], ["mend", "off", Vector3(-1.1, 0, 0.6)], ["watch", "off", Vector3(1.2, 0, 0.7)]]
	# --drone-dark = in the reactor room with all lights out.
	for dark in ["--drone-dark" in OS.get_cmdline_user_args()]:
		if dark:
			for i in s.types.size():
				s.interior.dev_off[i] = true
			var core: int = s.types.find("reactor")
			var spots := []
			for t in ShipInterior.tiles(s):
				if core in ShipInterior.tiles(s)[t]:
					for x in 5:
						for z in 5:
							var q := ShipInterior.tile_center(t) + Vector3((x - 2) * 0.4, 0, (z - 2) * 0.4)
							if ShipInterior.can_stand(s, q) and spots.all(func(o): return o.distance_to(q) > 1.45):
								spots.append(q)
			spots.sort_custom(func(l, r): return l.z < r.z)
			room = spots.pop_back()
			states = [["watch", "stand"], ["mend", "mend"], ["watch", "aim"], ["mend", "off"], ["watch", "off"]].slice(0, spots.size())
			for k in states.size():
				states[k].append(spots[k] - room)
			await _stand(s, room, room + Vector3(0, 0, -3))
			await _wait(1.5)
		for team in 2:
			var figs := []
			for q in states:
				var f := WalkerArt.figure(team, q[0])
				f.position = room + q[2]
				s.interior.add_child(f)
				figs.append(f)
			for k in 40:
				for j in figs.size():
					WalkerArt.pose(figs[j], states[j][1], k * 0.05, 0.0, 0.05)
				await get_tree().process_frame
			await _still("bodies_%s_%s" % ["dark" if dark else "lit", ["blue", "red"][team]])
			if not dark:
				for f in figs:
					WalkerArt.fall_apart(f)
				await _wait(0.25)
				await _still("fall_%s_1" % ["blue", "red"][team])
				await _wait(1.0)
				await _still("fall_%s_2" % ["blue", "red"][team])
				await _wait(3.0)
			for f in figs:
				if is_instance_valid(f):
					f.queue_free()
