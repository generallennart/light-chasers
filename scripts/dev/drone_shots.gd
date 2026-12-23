extends Node
## Dev: stills of the drones out of a bay, from the real rules. Two storage
## rooms of the own ship become bays (no preset has one yet).
## --drone-out instead shows the guard drone outside: 25, 60 and 150 m, with
## missiles from ahead and from behind.
## --drone-fight shows whom the fighting drone goes for, each time as the pilot
## sees it and from above: nobody hit us, the nearer one did, the pilot locks
## the farther one, that one is too far.
##   -- --offline --bots=0 --scenario=1 --my-ship=Vanguard --enemy-ship=Ranger --drone-shots=DIR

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
	if "--drone-fight" in OS.get_cmdline_user_args():
		await _fight()
		return
	if "--drone-out" in OS.get_cmdline_user_args():
		await _out()
		return
	while not arena.crew.has(1) or arena.ships.size() < 2:
		await _wait(0.2)
	await _wait(5.0)
	var s: Node = arena.ships[arena.crew[1].ship]
	arena.crew[9600] = {"team": s.team, "ship": s.ship_id, "seat": "helm", "walk": 0, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
	Net.players[9600] = "Anna"
	arena.crew[9602] = {"team": s.team, "ship": s.ship_id, "seat": "control", "walk": 0, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
	Net.players[9602] = "Ben"
	await _wait(1.0)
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


## The guard drone at work, from a camera beside the ship.
func _out() -> void:
	while get_tree().paused or LoadingScreen.active != null:
		await get_tree().process_frame
	await _wait(1.0)
	var s: Node = arena.ships[arena.crew[1].ship]
	var foe: Node = null
	for id in arena.ships:
		if arena.ships[id].team != s.team:
			foe = arena.ships[id]
	var bay: int = s.types.find("drones_guard")
	for i in s.types.size():   # the bay needs its Command Points: nobody else is aboard here
		if Defs.MODULES[s.types[i]].has("weapon"):
			s.hp[i] = 0.0
	await _wait(0.5)
	print("[drone] started: ", BayDrones.start(arena, s, bay))
	arena.controller.set_process(false)
	arena.controller.set_physics_process(false)
	# The game draws the world in windows of its own; here the main picture does it.
	for n in get_tree().root.find_children("*", "CanvasLayer", true, false):
		n.visible = false
	arena.controller._split.set_process(false)
	for i in foe.types.size():   # it only stands there
		if Defs.MODULES[foe.types[i]].has("weapon"):
			foe.hp[i] = 0.0
	var cam := Camera3D.new()
	cam.far = 20000.0
	arena.add_child(cam)
	get_viewport().disable_3d = false
	for far: float in [25.0, 60.0, 150.0]:
		for side: float in [-1.0, 1.0]:
			var from: Vector3 = s.global_position + Vector3(20, 0, 260.0 * side)
			for k in 3:
				arena.fire(foe, "rocket", from + Vector3(k * 6.0, 0, 0), (s.global_position - from).normalized() * 70.0, "gun1")
			var t := 0.0
			var left := 0.0
			while t < 6.0:
				cam.make_current()
				cam.global_position = s.global_position + Vector3(0.8, 0.45, 0.35 * side).normalized() * (s.radius + far)
				cam.look_at(s.global_position)
				await get_tree().process_frame
				t += get_process_delta_time()
				var now := 0.0
				for id in arena._projectiles:
					now += float(arena._projectiles[id].hp) if arena._projectiles[id].weapon == "rocket" else 0.0
				if now < left:   # it has just hit one: the shot is in the picture
					break
				left = now
			await _still("guard_%d_%s" % [int(far), "ahead" if side < 0.0 else "behind"])
	print("[drone] guard left: ", s.house_drones.has(bay))
	get_tree().quit(0)


func _fight() -> void:
	while get_tree().paused or LoadingScreen.active != null:
		await get_tree().process_frame
	await _wait(1.0)
	var s: Node = arena.ships[arena.crew[1].ship]
	var foes := []
	for id in arena.ships:
		if arena.ships[id].team != s.team:
			foes.append(arena.ships[id])
	foes.append(arena.ships[arena.spawn_design(foes[0].team, "Lancer", s.global_position + Vector3(230, 0, -330), 0.0)])
	var near: Node = foes[0]
	var far: Node = foes[1]
	near.global_position = s.global_position + Vector3(-190, 0, -240)
	for f in foes:   # they stand there: this is about the drone
		for i in f.types.size():
			if Defs.MODULES[f.types[i]].has("weapon") or Defs.family(f.types[i]) in ["thruster", "shield"]:
				f.hp[i] = 0.0
	for i in s.types.size():
		if Defs.MODULES[s.types[i]].has("weapon"):
			s.hp[i] = 0.0
	var bay: int = s.types.find("drones_fight")
	await _wait(0.5)
	s.target_id = 0
	print("[drone] started: ", BayDrones.start(arena, s, bay))
	var cam := Camera3D.new()
	cam.far = 20000.0
	cam.fov = 60.0
	arena.add_child(cam)
	var layers := get_tree().root.find_children("*", "CanvasLayer", true, false).filter(func(n): return n.visible)
	for step: Array in [["1_nobody", 0, false], ["2_hit_by_near", 0, true], ["3_lock_far", far.ship_id, true], ["4_too_far", far.ship_id, true]]:
		if step[2]:
			OutDrones.shot_at(arena, s.ship_id, near.ship_id)
		s.target_id = step[1]
		if step[0].begins_with("4"):
			far.global_position = s.global_position + Vector3(230, 0, -800)
		var t := 0.0
		var secs := 16.0 if step[2] else 5.0
		RenderingServer.render_loop_enabled = false   # nobody looks while it flies
		while t < secs + 10.0:
			await get_tree().process_frame
			t += get_process_delta_time()
			s.target_id = step[1]
			if t > secs and (s.house_drones[bay].job == "shoot" or int(s.house_drones[bay].get("foe", 0)) == 0):
				break
		RenderingServer.render_loop_enabled = true
		await _wait(0.1)
		print("[drone] %s: %s" % [step[0], OutDrones.line(arena, s)])
		await _still(step[0] + "_pilot")
		for n in layers:
			n.visible = false
		arena.controller._split.set_process(false)
		arena.controller.set_process(false)
		get_viewport().disable_3d = false
		cam.make_current()
		cam.global_position = s.global_position + Vector3(20, 520, 60)
		cam.look_at(s.global_position + Vector3(20, 0, -170))
		await _wait(0.1)
		await _still(step[0] + "_above")
		get_viewport().disable_3d = true
		for n in layers:
			n.visible = true
		arena.controller._split.set_process(true)
		arena.controller.set_process(true)
	get_tree().quit(0)
