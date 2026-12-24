extends Node
## Dev: stills and clips of wrecks (Hulk) from the real rules.
##   -- --offline --bots=0 --scenario=1 --my-ship=Vanguard --enemy-ship=Ranger
##      --wreck-shots=DIR [--wreck-part=out|in|clip|take|takeclip|perf] [--wreck-dist=M]
## The kill, the clock from outside, going aboard, the shut down, the blast.

var arena: Node
var _dir := ""
var _me: Node
var _foe: Node
var _hold := false


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--wreck-shots="):
			_dir = a.trim_prefix("--wreck-shots=")
	DirAccess.make_dir_recursive_absolute(_dir)
	_go.call_deferred()


func _physics_process(_d: float) -> void:
	if is_instance_valid(_me) and _me.alive:   # the camera ship stays put, nobody shoots
		_me.velocity = Vector3.ZERO


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, true).timeout


func _still(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_dir, n])
	print("[wreck] %s  clock %.1f" % [n, _foe.wreck if is_instance_valid(_foe) else -9.0])


## Wait for the brightest or the dimmest moment of the swell.
func _beat(k: float) -> void:
	for i in 600:
		var g: float = _foe._hulk.glow if is_instance_valid(_foe) and _foe._hulk else k
		if (g >= k) if k > 0.7 else (g <= k):
			return
		await get_tree().process_frame


func _press(action: String, down: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = Keybinds.key(action)
	ev.keycode = Keybinds.key(action)
	ev.pressed = down
	Input.parse_input_event(ev)


func _part(fam: String) -> int:
	for i in _foe.types.size():
		if Defs.family(_foe.types[i]) == fam:
			return i
	return -1


func _kill_cockpit() -> void:
	ShipSystems.mark_foe_hit(_foe, _me.team)
	for i in _foe.types.size():
		if Defs.family(_foe.types[i]) in Defs.BRAINS:
			_foe._hurt(i, 9999.0, arena)
	_foe._check_destroyed(arena)


func _lock() -> void:
	arena.lock_target(_me.ship_id, _foe.ship_id)
	await _wait(0.3)
	for down in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_RIGHT
		ev.pressed = down
		ev.position = Vector2(640, 360)
		Input.parse_input_event(ev)
		await _wait(0.1)


func _go() -> void:
	var part := "out"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--wreck-part="):
			part = a.trim_prefix("--wreck-part=")
	await _wait(3.0)
	_me = arena.ships[arena.crew[1].ship]
	for id in arena.ships:
		if arena.ships[id].team != _me.team:
			_foe = arena.ships[id]
	# Side by side at a fighting distance, the foe's hatch side toward us.
	_me.global_transform = Transform3D(Basis.IDENTITY, Vector3(0, 300, 0))
	_foe.global_transform = Transform3D(Basis(Vector3.UP, 0.9), Vector3(0, 300, -75))
	_foe.velocity = Vector3.ZERO
	await _wait(1.0)
	if part != "in":
		_foe.global_position = Vector3(26, 322, -62)   # beside our own ship on the screen
		_foe.global_basis = Basis(Vector3.UP, 2.4)
		if part == "scrap":
			_foe.global_position = Vector3(10, 320, -64)
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--wreck-dist="):
				_foe.global_position = _me.global_position + (_foe.global_position - _me.global_position).normalized() * float(a.trim_prefix("--wreck-dist="))
		await _wait(0.5)
	if part == "perf":
		await _perf()
		get_tree().quit(0)
		return
	if part == "reach":
		_reach()
		get_tree().quit(0)
		return
	if part == "scrap":
		await _scrap()
		get_tree().quit(0)
		return
	if part == "hum":   # the hot reactor's sound: outside at three moments, then aboard, shut down
		var mark := func(what: String) -> void:
			print("BOARDCLIP frame %d %s" % [Engine.get_frames_drawn(), what])
		_kill_cockpit()
		await _wait(6.0)   # the kill dies away
		for left in [54.0, 30.0, 9.0]:
			_foe.wreck = left
			mark.call("outside, %d s left" % left)
			await _wait(5.0)
		var brain := 0
		for i in _foe.types.size():
			if Defs.family(_foe.types[i]) in Defs.BRAINS:
				brain = i
		arena._put_on_foot(1, _foe.ship_id, _doorway(brain))
		arena._sync_crew.rpc(arena.crew)
		for left in [54.0, 30.0, 9.0]:
			_foe.wreck = left
			mark.call("aboard, %d s left" % left)
			await _wait(5.0)
		mark.call("aboard, shut down")
		Hulk.shut_down(arena, _foe, 1)
		await _wait(4.0)
		get_tree().quit(0)
		return
	if part == "hum-beside":   # outside, a few metres over the hot reactor, until it blows
		_kill_cockpit()
		await _wait(4.0)
		var core: Vector3 = _foe.global_transform * (_foe.cell_pos(_foe.types.find("reactor")) + Vector3(0, 9.0, 0))
		arena.eva_start(1, core, _foe.velocity, _foe)
		arena._sync_crew.rpc(arena.crew)
		_foe.wreck = 30.0
		await _wait(8.0)
		_foe.wreck = 12.0
		await _wait(21.0)
		get_tree().quit(0)
		return
	if part == "clip":
		_kill_cockpit()
		await _wait(1.0)
		await _lock()
		await _wait(6.0)
		_foe.wreck = 14.0   # the middle of the minute is left out
		await _wait(19.0)
		get_tree().quit(0)
		return
	_kill_cockpit()
	await _wait(1.0)
	if part.begins_with("take"):
		await _take(part == "take")
		get_tree().quit(0)
		return
	if part == "out":
		await _still("30_the_kill")
		await _lock()
		await _wait(4.0)
		await _beat(0.97)
		await _still("31_running_hot_bright")
		await _beat(0.48)
		await _still("32_running_hot_dim")
		_foe.wreck = 0.0
		await _wait(2.5)
		await _still("33_shut_down")
		_foe.wreck = 0.6
		await _wait(1.2)
		await _still("34_blows")
		await _wait(4.0)
		await _still("35_scrap")
	else:
		await _wait(5.0)
		var hatch: Variant = null
		for k in _foe.doors:
			if ShipInterior.is_hatch(k):
				hatch = k
		arena._put_on_foot(1, _foe.ship_id, ShipInterior.tile_center(ShipInterior.nearest_walkable(_foe, Vector3i(hatch.x, hatch.y, hatch.z))))
		arena.crew[1]["suit"] = 74.0
		arena._sync_crew.rpc(arena.crew)
		await _wait(2.5)
		await _still("40_aboard_by_the_hatch")
		var r := _part("reactor")
		arena._put_on_foot(1, _foe.ship_id, ShipInterior.tile_center(ShipInterior.nearest_walkable(_foe, _foe.cells[r])))
		await _wait(2.0)
		await _still("41_at_the_reactor")
		_foe.wreck = 8.0
		await _wait(0.6)
		_press("use", true)
		await _wait(3.0)
		await _still("42_shutting_down_last_seconds")
		await _wait(3.0)
		_press("use", false)
		await _wait(0.6)
		await _still("43_safe")
	get_tree().quit(0)


## Mend it and take it: the line at each stage, the plate, the colours coming
## back. The film leaves out the middle of the long holds.
func _take(stills: bool) -> void:
	var still := func(n: String) -> void:
		if stills:
			await _still(n)
	_foe.wreck = 0.0
	_foe.last_hit = -100.0
	var brain := -1
	var thr := []
	for i in _foe.types.size():
		if Defs.family(_foe.types[i]) in Defs.BRAINS:
			brain = i
		elif Defs.family(_foe.types[i]) == "thruster":
			thr.append(i)
	if stills:   # from the far end and from the other deck: line and arrow lead you
		var far := Vector3.ZERO
		for deck_off in [0, 1]:
			var best_d := 0.0
			for t in ShipInterior.tiles(_foe):
				var c: Vector3 = ShipInterior.tile_center(t)
				var there: bool = t.y == _foe.cells[brain].y
				if there == (deck_off == 0) and ShipInterior.can_stand(_foe, c) and c.distance_to(ShipInterior.tile_center(_foe.cells[brain])) > best_d:
					best_d = c.distance_to(ShipInterior.tile_center(_foe.cells[brain]))
					far = c
			arena._put_on_foot(1, _foe.ship_id, far)
			arena._sync_crew.rpc(arena.crew)
			await _wait(7.0)
			await _still("58_far_end" if deck_off == 0 else "59_other_deck")
	arena._put_on_foot(1, _foe.ship_id, _doorway(brain))
	arena._sync_crew.rpc(arena.crew)
	await _wait(7.0 if stills else 3.0)   # the kill's news is gone
	await still.call("60_cockpit_gone")
	_press("fix", true)
	await _wait(2.5)
	await still.call("61_mending_the_cockpit")
	_foe.set_module_hp.rpc(brain, _foe.max_hp[brain] * 0.42)
	await _wait(3.0)
	_press("fix", false)
	if stills:
		_foe.set_module_hp.rpc(brain, _foe.max_hp[brain] * 0.55)
	else:
		await _wait(0.6)   # no blow while the figure straightens up
	var kept := {}
	for i in thr:
		kept[i] = _foe.hp[i]
		_foe.set_module_hp.rpc(i, 0.0)
		if not stills:
			await _wait(0.15)
	await _wait(1.5)
	await still.call("62_a_thruster_missing")
	for i in thr:
		_foe.set_module_hp.rpc(i, kept[i])
	for i in _foe.types.size():
		if i != brain and not i in thr and Defs.family(_foe.types[i]) != "reactor":
			kept[i] = _foe.hp[i]
			_foe.set_module_hp.rpc(i, 0.0)
			if not stills:
				await _wait(0.15)   # one after the other: no jump in the film
	await _wait(1.5)
	await still.call("63_the_hull_missing")
	for i in kept:
		_foe.set_module_hp.rpc(i, kept[i])
		if not stills:
			await _wait(0.15)
	# Walk in from the doorway, slowly for the film.
	var to: Vector3 = ShipInterior.tile_center(ShipInterior.seat_tile(_foe, "helm"))
	while arena.controller._walk_pos.distance_to(to) > 0.1:
		arena.controller._walk_pos = arena.controller._walk_pos.move_toward(to, (3.0 if stills else 0.5) * get_physics_process_delta_time())
		await get_tree().physics_frame
	await _wait(1.5)
	await still.call("64_ready")
	arena.request_sit()
	await _wait(4.0)
	await still.call("65_taking_it")
	if arena._captures.has(1):
		arena._captures[1].t = Defs.CAPTURE_HOLD - 2.0
	for i in 200:
		if _foe.alive:
			break
		await _wait(0.05)
	await _wait(0.6)
	await still.call("66_colours_running_out")
	await _wait(3.0)
	await still.call("67_yours")
	_press("up", true)
	await _wait(5.0)


## Where a body can stand and work part i.
func _doorway(i: int) -> Vector3:
	for t in ShipInterior.tiles(_foe):
		for d in ShipInterior.FLAT:
			var p: Vector3 = ShipInterior.tile_center(t) + Vector3(d) * 0.6
			if ShipInterior.can_stand(_foe, p) and ShipInterior.in_reach(_foe, p, i) and i in ShipInterior.tiles(_foe).get(t + d, []) and ShipInterior.links(_foe).has(Doorways.key(t, t + d)):
				return p
	return ShipInterior.tile_center(ShipInterior.seat_tile(_foe, "helm"))


## Cost of six wrecks in view: the same six ships as wrecks, alive, and gone.
func _perf() -> void:
	_foe.global_position = Vector3(0, 300, 4000)
	await _wait(1.0)
	await _cost("nothing")
	var six := []
	for k in 6:
		var id: int = arena._next_ship_id
		arena._next_ship_id += 1
		arena._spawner.spawn({"id": id, "team": 1, "design": "Vanguard", "design_data": DesignLib.get_design("Vanguard"), "slot": 0,
			"pos": Vector3((k % 3 - 1) * 70.0, 330.0 + 50.0 * (k / 3), -160.0), "yaw": 0.6 * k})
		six.append(arena.ships[id])
	await _wait(1.0)
	await _cost("six ships")
	for s in six:
		_foe = s
		_kill_cockpit()
	await _wait(4.0)
	print("[wreck] wrecks standing %d" % six.filter(func(s): return is_instance_valid(s) and s.wreck > 0.0).size())
	await _cost("six wrecks")
	var parts := {
		"look": func(): for s in six: Hulk.look(s, 0.0),
		"rules": func(): for s in six: Hulk.step(arena, s, 1.0 / 60.0),
		"rooms (air, fire)": func(): for s in six: Hazards.step(s, 1.0 / 60.0, arena),
		"packing": func(): for s in six: s.pack_interior(),
		"bumping": func(): ShipSystems.collide_ships(arena),
	}
	for k in parts:
		var t0 := Time.get_ticks_usec()
		for i in 20:
			parts[k].call()
		print("[wreck] six wrecks, %s: %.2f ms per tick" % [k, (Time.get_ticks_usec() - t0) / 20000.0])
	await _still("50_six_wrecks")
	for s in six:
		for i in s.types.size():
			if Defs.family(s.types[i]) == "reactor":
				s._hurt(i, 9999.0, arena)
	arena._rebuild_queue.clear()   # their replacements are not what is measured
	await _wait(16.0)
	print("[wreck] pieces adrift %d" % arena.scraps.size())
	await _cost("six pairs of pieces")
	var t1 := Time.get_ticks_usec()
	for i in 20:
		Scrap.step(arena, 0.0)
	print("[wreck] six pairs, moving: %.2f ms per tick" % ((Time.get_ticks_usec() - t1) / 20000.0))
	t1 = Time.get_ticks_usec()
	for i in 200:
		arena.rocks_near(_me.global_position)
	print("[wreck] six pairs, one look for bodies near: %.3f ms" % ((Time.get_ticks_usec() - t1) / 200000.0))
	await _still("51_six_pairs")


func _cost(what: String) -> void:
	var n := 12
	var sums := {"draw calls": 0.0, "objects": 0.0, "host tick ms": 0.0}
	for i in n:
		await get_tree().process_frame
		sums["draw calls"] += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		sums["objects"] += Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)
		var t0 := Time.get_ticks_usec()   # the engine's own timers keep a second's worst
		arena._physics_process(1.0 / 60.0)
		sums["host tick ms"] += (Time.get_ticks_usec() - t0) / 1000.0
	var line := "[wreck] cost with %s:" % what
	for k in sums:
		line += "  %s %.1f" % [k, sums[k] / n]
	print(line)


## The reactor shot out: the blast, then two dark pieces drifting apart.
func _scrap() -> void:
	ShipSystems.mark_foe_hit(_foe, _me.team)
	for i in _foe.types.size():
		if Defs.family(_foe.types[i]) == "reactor":
			_foe._hurt(i, 9999.0, arena)
	_foe._check_destroyed(arena)
	var still := "--wreck-stills" in OS.get_cmdline_user_args()
	arena._rebuild_queue.clear()
	for secs in ([2.0, 15.0] if still else [2.0, 7.0, 15.0]):
		while arena.scraps[0].t < secs:
			await get_tree().process_frame
		if still:
			await RenderingServer.frame_post_draw
			var t: float = arena.scraps[0].t if not arena.scraps.is_empty() else -9.0
			get_viewport().get_texture().get_image().save_png("%s/scrap_%04.1f.png" % [_dir, maxf(t, 0.0)])
			print("[wreck] scrap t %.1f pieces %d" % [t, arena.scraps.size()])
	if still:
		await _between()


## A small ship flies through the gap by the real rules: nothing stops it.
func _between() -> void:
	await _wait(8.0)
	var a: Dictionary = arena.scraps[0]
	var b: Dictionary = arena.scraps[1]
	# The middle of the gap, as a pilot would aim: where they come closest.
	var mid := Vector3.ZERO
	var gap := INF
	for x in a.world:
		for y in b.world:
			var d: float = x[0].distance_to(y[0]) - x[1] - y[1]
			if d < gap:
				gap = d
				mid = x[0] + (y[0] - x[0]).normalized() * (x[1] + d * 0.5)
	var view := get_viewport().get_camera_3d().global_position
	var way: Vector3 = (b.at - a.at).normalized().cross((view - mid).normalized()).normalized()
	var id: int = arena._next_ship_id
	arena._next_ship_id += 1
	arena._spawner.spawn({"id": id, "team": _me.team, "design": "Dart", "design_data": DesignLib.get_design("Dart"), "slot": 1, "pos": mid - way * 40.0, "yaw": 0.0})
	var s: Node = arena.ships[id]
	s.global_basis = Basis.looking_at(way, (view - mid).normalized())
	print("[wreck] free gap %.0f m at its narrowest, the ship is %.0f m wide" % [gap, s.radius * 1.4])
	var hit := false
	for k in 48:
		s.velocity = way * 20.0
		await get_tree().physics_frame
		hit = hit or s.has_meta("last_harm")
		if (s.global_position - mid).dot(way) >= 0.0:
			break
	for k in 300:
		s.velocity = way * 20.0
		await get_tree().physics_frame
		if (s.global_position - mid).dot(way) >= 0.0:
			break
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/scrap_between.png" % _dir)
	print("[wreck] in the gap: off the line %.1f m, hit something %s" % [((s.global_position - mid) - way * (s.global_position - mid).dot(way)).length(), hit or s.has_meta("last_harm")])


const DOOR_SECS := 1.0     # to see a door and open it
const THINK_SECS := 4.0    # to read the line, choose and stand up


## Seconds on foot from one tile to another (doors opened on the way), INF = no way.
func _walk(s: Node, from: Vector3i, to: Array) -> float:
	var cost := {from: 0.0}
	var todo := [from]
	while not todo.is_empty():
		todo.sort_custom(func(a, b): return cost[a] > cost[b])
		var t: Vector3i = todo.pop_back()
		if t in to:
			return cost[t]
		for d: Vector3i in ShipInterior.NEIGHBOURS:
			var n: Vector3i = t + d
			if not ShipInterior.walkable(s, n) or not ShipInterior.connected(s, t, n):
				continue
			var c: float = cost[t] + 2.0 / Defs.WALK_SPEED
			if d.y == 0 and s.doors.has(ShipInterior.door_key(t, n)):
				c += DOOR_SECS
			if not cost.has(n) or c < cost[n]:
				cost[n] = c
				if not n in todo:
					todo.append(n)
	return INF


## Can one person be at the reactor of a fresh wreck before it blows? The way
## through both ships by their real rooms, the flight by the real rules.
func _reach() -> void:
	for id in arena.ships:
		arena.ships[id].set_physics_process(false)
	for foe_name in ["Ranger", "Vanguard"]:
		for my_name in ["Ranger", "Vanguard", "Needle"]:
			var pair := []
			for d in [my_name, foe_name]:
				var id: int = arena._next_ship_id
				arena._next_ship_id += 1
				arena._spawner.spawn({"id": id, "team": 0 if pair.is_empty() else 1, "design": d, "design_data": DesignLib.get_design(d), "slot": 0, "pos": Vector3(0, 5000 + id * 2000, 0), "yaw": 0.0})
				pair.append(arena.ships[id])
			var me: Node = pair[0]
			_foe = pair[1]
			_kill_cockpit()
			var heart: Vector3i = _foe.cells[_part("reactor")]
			var by := [heart]
			for d in ShipInterior.NEIGHBOURS:
				by.append(heart + d)
			var helm := ShipInterior.seat_tile(me, "helm")
			var line := "[reach] %s takes %s:" % [my_name, foe_name]
			for gap in [150.0, 300.0, 600.0]:
				_foe.global_position = me.global_position + Vector3(0, 0, -(gap + me.radius + _foe.radius))
				_foe.global_basis = Basis(Vector3.UP, 0.8)
				var walk := INF
				for k in me.doors:
					if ShipInterior.is_hatch(k):
						for j in _foe.doors:
							if ShipInterior.is_hatch(j):
								var out := _walk(me, helm, [Vector3i(k.x, k.y, k.z)])
								var way := _walk(_foe, Vector3i(j.x, j.y, j.z), by)
								if out + way < INF:
									walk = minf(walk, out + _suit(me, k, j) + way)
				var pod := INF
				var bay: int = me.types.find("pod")
				if bay >= 0 and gap / Defs.POD_SPEED < Defs.POD_FUEL_TIME:
					var near: Vector3i = heart
					var best := INF
					for t in ShipInterior.tiles(_foe):
						if ShipInterior.walkable(_foe, t):
							var far: float = (_foe.global_transform * (Vector3(t) * _foe.CELL)).distance_to(me.global_position)
							if far < best:
								best = far
								near = t
					var spots: Array = me.cells_of(bay)
					for t in me.cells_of(bay):
						for d in ShipInterior.NEIGHBOURS:
							spots.append(t + d)
					pod = _walk(me, helm, spots) + 2.0 + best / Defs.POD_SPEED + _walk(_foe, near, by)
				line += "  %d m: suit %.0f s, pod %.0f s;" % [gap, THINK_SECS + walk + Hulk.SHUT, THINK_SECS + pod + Hulk.SHUT]
			print(line)
	print("[reach] a teleporter: 350 m, straight into the room the pilot picked")


## Seconds outside from my hatch k to their hatch j, thrusting straight at it
## and round the hull, by Eva.step.
func _suit(me: Node, k: Vector4i, j: Vector4i) -> float:
	var goal := Eva.hatch_outside(_foe, j)
	arena.crew[77] = {"team": me.team, "ship": 0, "seat": "", "walk": 0, "hp": 1.0, "dead": 0.0, "eva": true, "covered": true}
	arena.evas[77] = {"pos": Eva.hatch_outside(me, k), "vel": Vector3.ZERO, "want": Vector3.ZERO, "air": 999.0, "team": me.team, "sys": -1, "from": 0}
	var t := 0.0
	var round := 0.0
	while t < 200.0 and arena.evas.has(77):
		var e: Dictionary = arena.evas[77]
		var to: Vector3 = goal - e.pos
		if to.length() < Eva.ENTER_DIST:
			break
		if (e.vel as Vector3).length() < 0.3 and t > 1.0:
			round = 1.5   # against a hull: slide up and over it
		round -= 0.1
		e.want = (to.normalized() + (Vector3.UP * 3.0 if round > 0.0 else Vector3.ZERO)).normalized()
		Eva.step(arena, 0.1)
		t += 0.1
	arena.evas.erase(77)
	arena.crew.erase(77)
	return t
