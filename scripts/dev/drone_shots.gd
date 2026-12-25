extends Node
## Dev: stills of the drones out of a bay, from the real rules. Two storage
## rooms of the own ship become bays (no preset has one yet).
## --drone-out instead shows the guard drone outside: 25, 60 and 150 m, with
## missiles from ahead and from behind.
## --drone-fight shows whom the fighting drone goes for, each time as the pilot
## sees it and from above: nobody hit us, the nearer one did, the pilot locks
## the farther one, that one is too far.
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
	BayDrones.SHELVED = []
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
	if "--drone-size" in OS.get_cmdline_user_args():
		await _size()
		return
	if "--drone-mark" in OS.get_cmdline_user_args():
		await _mark()
		return
	if "--drone-fight" in OS.get_cmdline_user_args():
		await _fight()
		return
	if "--drone-out" in OS.get_cmdline_user_args() and not "--drone-rack" in OS.get_cmdline_user_args():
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
	if "--drone-rack" in OS.get_cmdline_user_args():
		for type in ["drones", "drones_watch", "drones_guard", "drones_fight"]:
			var i: int = s.types.find(type)
			if i < 0:
				continue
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
	await _wait(0.45)
	await _still("boarder_aim")
	await _wait(0.9)
	await _still("boarder_shot")
	# A free bot at its gun, as the boarder reads it.
	BayDrones._drop(s, watch)
	for g in arena.drone_seats(s):
		var gun := ShipInterior.tile_center(ShipInterior.seat_tile(s, g))
		var spot := gun + Vector3(0, 0, 3)
		for off in [Vector3(0, 0, 3), Vector3(3, 0, 0), Vector3(-3, 0, 0), Vector3(0, 0, -3)]:
			if ShipInterior.can_stand(s, gun + off) and ShipInterior.line_of_sight(s, gun + off, gun):
				spot = gun + off
				arena.crew[1].erase("drone_told")
				arena.crew[1].hp = 100.0
				await _stand(s, spot, gun)
				await _wait(1.0)
				await _still("boarder_bot")
				get_tree().quit()
				return
	print("[drone] no bot to look at: ", arena.drone_seats(s))
	get_tree().quit()
	return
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


## The two that fly outside, both teams, beside a heavy missile in flight, at 20,
## 60 and 150 m, seen from behind above and from the side; then off and in pieces.
func _size() -> void:
	while get_tree().paused or LoadingScreen.active != null:
		await get_tree().process_frame
	await _wait(1.0)
	arena.controller.set_process(false)
	arena.controller.set_physics_process(false)
	for n in get_tree().root.find_children("*", "CanvasLayer", true, false):
		n.visible = false
	arena.controller._split.set_process(false)
	var s: Node = arena.ships[arena.crew[1].ship]
	var cam := Camera3D.new()
	cam.far = 20000.0
	cam.fov = 60.0
	arena.add_child(cam)
	get_viewport().disable_3d = false
	var row := [["fight", 0], ["guard", 0], ["", 0], ["fight", 1], ["guard", 1]]
	var figs := []
	for q in row:
		if q[0] != "":
			var f := FlyerArt.figure(q[1], q[0])
			arena.add_child(f)
			figs.append(f)
	for step: Array in [[20.0, "behind"], [20.0, "front"], [60.0, "behind"], [60.0, "side"], [150.0, "behind"], [150.0, "side"], [20.0, "off"], [20.0, "pieces"]]:
		for id in arena._projectiles.keys():
			arena._projectiles[id].pos += Vector3(0, 5000, 0)
		var from: Vector3 = s.global_position + Vector3(0, 400, 0)
		var before: Array = arena._projectiles.keys()
		arena.fire(s, "rocket_l", from, Vector3(0, 0, -80), "gun1")
		var way: Vector3 = {"side": Vector3(1.0, 0.3, 0.25), "front": Vector3(-0.35, 0.45, -1.0)}.get(step[1], Vector3(0.25, 0.75, 1.0))
		var wide: float = maxf(7.0, step[0] * 0.09)
		var id := 0
		var t := 0.0
		while t < 1.6:
			await get_tree().process_frame
			t += get_process_delta_time()
			for q in arena._projectiles:
				if not q in before:
					id = q
			if not arena._projectiles.has(id):
				continue
			var at: Vector3 = arena._projectiles[id].pos
			var n := 0
			for k in row.size():
				if row[k][0] == "":
					continue
				var f: Node3D = figs[n]
				n += 1
				if not is_instance_valid(f):
					continue
				var across := Vector3(0, 0, 1) if step[1] == "side" else Vector3(1, 0, 0)
				if t < 1.2 or step[1] != "pieces":
					f.global_position = at + across * (k - 2) * wide
				FlyerArt.pose(f, step[1] != "off", Vector3(0, 0, -100), Vector3(0, 0, -60), get_process_delta_time())
				if step[1] == "pieces" and t >= 1.1:
					FlyerArt.fall_apart(f, arena._projectiles[id].vel)
					figs[n - 1] = null
			cam.make_current()
			cam.global_position = at + way.normalized() * step[0] * (1.0 if step[1] == "side" or step[0] > 20.0 else 1.15)
			cam.look_at(at)
		await _still("size_%d_%s" % [int(step[0]), step[1]])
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
	if "--drone-launch" in OS.get_cmdline_user_args():
		BayDrones.call_back(s, bay)
		await _wait(8.0)
		await _launch(s, bay, cam)
		return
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


## A guard drone leaves the hull and comes back, seen from 30 m.
func _launch(s: Node, bay: int, cam: Camera3D) -> void:
	print("[drone] home: ", not s.house_drones.has(bay), ", bodies ", BayDrones.bodies(s, bay))
	var g := OutDrones.gate(s, bay)
	BayDrones.start(arena, s, bay)
	var t := 0.0
	var n := 0
	while t < 14.0 and (t < 4.0 or s.house_drones.has(bay)):
		cam.make_current()
		cam.global_position = s.global_transform * (g + Vector3(g.x, 0, g.z).normalized() * 18.0 + Vector3(0, 16, 0) + Vector3(g.z, 0, -g.x).normalized() * 32.0)
		cam.look_at(s.global_transform * (g + Vector3(g.x, 0, g.z).normalized() * 6.0))
		await get_tree().process_frame
		if n < 5 and t > [0.1, 0.5, 0.9, 1.4, 2.4][n]:
			await _still("launch_%d" % (n + 1))
			n += 1
		if n == 5 and t > 5.0:
			BayDrones.call_back(s, bay)
			n = 6
		t += get_process_delta_time()
	get_tree().quit()


## Your gun seat, an enemy drone at
## your ship: its mark, whole and half shot, at the sight and beside it.
func _mark() -> void:
	while get_tree().paused or LoadingScreen.active != null or not arena.crew.has(1):
		await get_tree().process_frame
	await _wait(1.0)
	var s: Node = arena.ships[arena.crew[1].ship]
	var foe: Node = arena.ships.values().filter(func(o): return o.team != s.team)[0]
	foe.global_position = s.global_position + Vector3(-120, 0, -380)
	var bay: int = maxi(foe.types.find("cargo"), foe.types.find("medbay_s"))
	foe.types[bay] = "drones_fight"   # no preset has one yet
	arena.request_seat(s.ship_id, "gun1")
	foe.target_id = s.ship_id
	BayDrones.start(arena, foe, bay)
	var ctl: Node = arena.controller
	var sight: Node = ctl.find_children("*", "Control", true, false).filter(func(n): return "drone_said" in n)[0]
	var got := 0
	var t := 0.0
	while t < 60.0 and got < 3 and foe.house_drones.has(bay):
		await get_tree().process_frame
		t += get_process_delta_time()
		var at := OutDrones.world(foe, foe.house_drones[bay])
		var from: Vector3 = ctl._turret_pos(s, "gun1")
		if not foe.house_drones[bay].get("free", false) or at.distance_to(from) > 160.0:
			continue
		var to: Vector3 = (s.global_basis.inverse() * (at - from)).normalized()
		ctl._aim_yaw = atan2(-to.x, -to.z) + [0.0, 0.05, 0.0][got]
		ctl._aim_pitch = asin(to.y)
		foe.house_drones[bay].hp = [40.0, 24.0, 10.0][got]
		if sight.drone_said != "":
			for k in 3:
				await get_tree().process_frame
			await _still("mark_%d" % got)
			print("[drone] mark: ", sight.drone_said)
			got += 1
	print("[drone] marks: ", got)
	get_tree().quit(0 if got == 3 else 1)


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
		var foe: Node = {"2": near, "3": far}.get(step[0].left(1))
		for k in 12 if foe != null else 0:       # beside it, the ship it shoots behind
			var at := OutDrones.world(s, s.house_drones[bay])
			var to: Vector3 = (foe.global_position - at).normalized()
			cam.global_position = at - to * 24.0 + to.cross(Vector3.UP) * 14.0 + Vector3(0, 12, 0)
			cam.look_at(at + to * 25.0)
			await get_tree().process_frame
			if k == 11:
				await _still(step[0] + "_close")
		get_viewport().disable_3d = true
		for n in layers:
			n.visible = true
		arena.controller._split.set_process(true)
		arena.controller.set_process(true)
	get_tree().quit(0)
