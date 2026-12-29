extends Node
## LAN guard: a ship taken by boarders changes hands on host and client alike.
##   host:   --host --scenario=0 --bots=0 --capture-lan=host
##   client: --play --capture-lan=client      (tools/capture_lan.sh runs both)
## The client's player takes the host's ship: first a waking owner stops the
## take, then it runs through. Both sides print CAPTURE PASS or FAIL.

const Interior := preload("res://scripts/interior/interior.gd")

var arena: Node
var host := false


func _ready() -> void:
	host = "--capture-lan=host" in OS.get_cmdline_user_args()
	if host:
		_host.call_deferred()
	else:
		_client.call_deferred()


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


func _until(what: Callable, secs: float) -> bool:
	var t := 0.0
	while not what.call():
		if t > secs:
			return false
		await _wait(0.1)
		t += 0.1
	return true


func _end(why: String) -> void:
	print("CAPTURE %s %s" % ["HOST" if host else "CLIENT", "PASS" if why == "" else "FAIL: " + why])
	await _wait(14.0 if host else 3.0)   # the other side reads the last state first; the client quits while there is a match
	get_tree().quit(0 if why == "" else 1)


func _other() -> int:
	for p in arena.crew:
		if p != 1:
			return p
	return 0


func _host() -> void:
	if not await _until(func(): return _other() != 0 and arena.crew[1].ship != 0 and arena.crew[_other()].ship != 0, 60.0):
		await _end("nobody joined")
		return
	await _wait(3.0)
	var foe := _other()
	var s = arena.ships[arena.crew[1].ship]
	var id: int = s.ship_id
	if arena.crew[foe].team == s.team:
		await _end("the client is on the host's team")
		return
	if arena.economy:
		arena.economy.spawn_find({"kind": "derelict", "tier": 2, "seed": 7, "sys": -1, "pos": Vector3(0, 3000, 0)})
	# Only the take is tested: the host's own player is dead and waits.
	arena._kill(1, "shot:%d" % foe)
	arena._sync_crew.rpc(arena.crew)
	arena._put_on_foot(foe, id, Interior.tile_center(Interior.seat_tile(s, "helm")))
	arena._sync_crew.rpc(arena.crew)
	if not await _until(func(): return arena._captures.has(foe), 15.0):
		await _end("the client's take did not start")
		return
	await _wait(4.0)
	Respawn.wake(arena, 1, s)
	if not await _until(func(): return not arena._captures.has(foe), 2.0):
		await _end("a waking owner did not stop the take")
		return
	await _wait(1.0)
	arena._kill(1, "shot:%d" % foe)
	arena._sync_crew.rpc(arena.crew)
	if not await _until(func(): return s.team == arena.crew[foe].team, Defs.CAPTURE_HOLD + 12.0):
		await _end("the ship did not change hands")
		return
	await _wait(1.0)
	if arena.crew[1].get("rs", {}).get("to", 0) == id:
		await _end("the old crew still waits for the taken ship")
		return
	# The same ship as a wreck (Hulk): the client shuts its reactor down.
	await _wait(2.0)
	for i in s.types.size():
		if Defs.family(s.types[i]) in Defs.BRAINS:
			s._hurt(i, 99999.0, arena)
	s._check_destroyed(arena)
	if s.alive or s.wreck <= 0.0:
		await _end("a cockpit kill left no hot wreck")
		return
	await _wait(3.0)
	arena.crew[foe].dead = 0.0
	arena._put_on_foot(foe, id, Interior.tile_center(Interior.nearest_walkable(s, s.cells[_reactor(s)])))
	arena._sync_crew.rpc(arena.crew)
	if not await _until(func(): return s.wreck == 0.0, 30.0):
		await _end("the client did not shut the reactor down (clock %.1f)" % s.wreck)
		return
	if arena.economy:
		# Someone paid one lost part, the other is unpaid: the client's label
		# must know the difference (economy's paid list, hulk-pay).
		var lost := _thrusters(s)
		for i in lost:
			s._hurt(i, 99999.0, arena)
			s.ghost[i] = 1
		arena.economy._rebuild_paid[Vector2i(id, lost[0])] = true
		await _wait(4.0)
	# Step 2: only the cockpit is missing now; the client mends it and takes it.
	s.last_hit = -100.0   # the calm after a fight has its own guard
	for i in s.types.size():
		if not Defs.family(s.types[i]) in Defs.BRAINS:
			s.set_module_hp.rpc(i, s.max_hp[i])
	arena.crew[1].dead = 5.0
	arena._put_on_foot(foe, id, _doorway(s, _brain(s)))   # the room itself has no floor now
	arena._sync_crew.rpc(arena.crew)
	var theirs: int = arena.crew[foe].team
	if s.team == theirs:   # it was theirs when it died: its first team took it back
		s.set_meta("built_by", 1 - theirs)
	if arena.economy:
		await _wait(6.0)
		arena.economy.store().store(id).clear()   # a room keeps one kind: whatever lies there already may take both rooms
		for m in ["ferrite", "volatiles"]:
			print("CAPTURE host puts %d %s into the wreck's hold" % [arena.economy.store().put(s, m, 90.0), m])
	if not await _until(func(): return Hulk.needs(s).is_empty(), 60.0):
		await _end("the client did not mend the cockpit (%s)" % Hulk.take_line(s, theirs))
		return
	arena._put_on_foot(foe, id, Interior.tile_center(Interior.seat_tile(s, "helm")))
	arena._sync_crew.rpc(arena.crew)
	if not await _until(func(): return is_instance_valid(s) and s.alive and s.wreck < 0.0, Defs.CAPTURE_HOLD + 40.0):
		await _end("the client did not mend and take the wreck (%s)" % Hulk.take_line(s, theirs))
		return
	await _wait(2.0)
	if not s.alive or s.team != theirs or arena.crew[foe].ship != id:
		await _end("the taken wreck did not stay theirs")
		return
	# A LOCKED door: the client locks it, the host breaks it from the other side.
	var d := _locked_door(s)
	arena.crew[1].dead = 0.0
	arena._put_on_foot(1, id, d[1])
	arena._put_on_foot(foe, id, d[2])
	arena._sync_crew.rpc(arena.crew)
	if not await _until(func(): return s.door_locked(d[0]), 15.0):
		await _end("the client did not lock the door")
		return
	# The client walks through it: a second late, and only once let through.
	var side := Interior.tile_of(d[2])
	if not await _until(func(): return Interior.tile_of(arena.avatar_pos[foe][1]) != side, 12.0):
		await _end("the client did not get through its own locked door")
		return
	if not s.door_locked(d[0]):
		await _end("the lock did not hold behind it")
		return
	await _wait(1.0)   # let the client see that it is through
	arena._put_on_foot(foe, id, d[2])
	arena._sync_crew.rpc(arena.crew)
	await _wait(1.0)
	var t0 := Time.get_ticks_msec()
	var last := [t0]
	if not await _until(func():
		var now := Time.get_ticks_msec()
		arena.work(id, -1, (now - last[0]) / 1000.0)
		last[0] = now
		return s.doors[d[0]] == Interior.DOOR_BROKEN, 20.0):
		await _end("the locked door did not break (%s)" % [s.door_work])
		return
	print("CAPTURE locked door broken in %.1f s" % ((Time.get_ticks_msec() - t0) / 1000.0))
	await _wait(3.0)
	# Outside: the client hangs on the hull and mends a plate (EvaMend).
	var o := _outside(s)
	s.set_module_hp.rpc(o[0], 1.0)
	arena.crew[foe].skill.fix = [1, 199.0]   # one second of work short of a level
	arena.eva_start(foe, s.global_transform * (o[1] as Vector3), s.velocity, s)
	if not await _until(func(): return arena.evas.get(foe, {}).has("mend"), 10.0):
		await _end("the client does not mend from outside")
		return
	if not await _until(func(): return s.hp[o[0]] >= s.max_hp[o[0]], 12.0):
		await _end("the plate is not whole after mending from outside (%d of %d)" % [s.hp[o[0]], s.max_hp[o[0]]])
		return
	await _wait(1.0)
	arena.evas.erase(foe)
	arena.crew[foe].erase("eva")
	arena._put_on_foot(foe, id, d[2])
	arena._sync_crew.rpc(arena.crew)
	if arena.crew[foe].get("race", "") != "slug":
		await _end("the race the client picked in its menu did not arrive (%s)" % arena.crew[foe].get("race", ""))
		return
	arena._seal_room.rpc(id, s.types.find("medbay") if "medbay" in s.types else 0, foe)
	await _wait(1.0)
	# Step 3: without its reactor it falls into two pieces, the same for both.
	s.global_position += Vector3(0, 900, 0)   # its blast took the ship next to it too
	s.velocity = Vector3(6, 0, 3)
	await _wait(0.5)
	s._hurt(_reactor(s), 99999.0, arena)
	s._check_destroyed(arena)
	await _wait(9.0)
	await _end("" if arena.scraps.size() == 2 else "no reactor left, but %d pieces" % arena.scraps.size())


## [a plate on the rim, a free spot outside of it] (ship space).
func _outside(s: Node) -> Array:
	for i in s.types.size():
		for d: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK]:
			var at: Vector3 = s.cell_pos(i) + d * (Vector3(s.sizes[i]).dot(d.abs()) * Unit.CELL * 0.5 + 1.5)
			if Interior.is_structure(s.types[i]) and not range(s.types.size()).any(func(j): return EvaMend._off(s, j, at) < 1.0):
				return [i, at]
	return []


## [door, a spot this side, a spot that side] for a door both can work.
func _locked_door(s: Node) -> Array:
	for k: Vector4i in Interior.door_edges(s):
		if Interior.is_hatch(k) or s.doors[k] == Interior.DOOR_BROKEN:
			continue
		var ts: Array = Interior.door_tiles(k)
		var a: Vector3 = Interior.tile_center(ts[0])
		var b: Vector3 = Interior.tile_center(ts[1])
		var mid := Interior.door_mid(k)
		mid.y = a.y
		var one := mid + (a - b).normalized() * 0.6
		var two := mid + (b - a).normalized() * 0.6
		if Interior.can_stand(s, one) and Interior.can_stand(s, two) and Interior.nearest_door(s, one, 1.6) == [k] and Interior.nearest_door(s, two, 1.6) == [k]:
			return [k, one, two]
	return []


func _thrusters(s: Node) -> Array:
	return range(s.types.size()).filter(func(i): return Defs.family(s.types[i]) == "thruster")


func _brain(s: Node) -> int:
	return range(s.types.size()).filter(func(i): return Defs.family(s.types[i]) in Defs.BRAINS)[0]


## Where a body can stand and work part i.
func _doorway(s: Node, i: int) -> Vector3:
	for t in Interior.tiles(s):
		for d in Interior.FLAT:
			var p: Vector3 = Interior.tile_center(t) + Vector3(d) * 0.6
			if Interior.can_stand(s, p) and Interior.in_reach(s, p, i):
				return p
	return Interior.tile_center(Interior.seat_tile(s, "helm"))


func _reactor(s: Node) -> int:
	for i in s.types.size():
		if Defs.family(s.types[i]) == "reactor":
			return i
	return 0


func _client() -> void:
	var me := multiplayer.get_unique_id()
	if not await _until(func(): return arena.crew.has(me) and arena.crew[me].get("walk", 0) != 0 and arena.ships.has(arena.crew[me].walk) and arena.ships[arena.crew[me].walk].team != arena.crew[me].team, 80.0):
		await _end("never came aboard the host's ship")
		return
	var id: int = arena.crew[me].walk
	var mine: int = arena.crew[me].team
	var stopped := [0]
	var was := [false]
	var pressed := [-1000]
	var since := [0]
	var pale := [0]   # most parts seen without colours while the take ran
	# Press F whenever no take runs, as a player would.
	var ok: bool = await _until(func():
		var on: bool = arena.crew[me].has("capture")
		if was[0] and not on:
			stopped[0] += 1
		was[0] = on
		if not on:
			since[0] = Time.get_ticks_msec()
		elif arena.ships.has(id) and arena.ships[id].team != mine:
			# No HUD without a screen: drive the look as capture_hud does.
			TakeLook.hold(arena.ships[id], (Time.get_ticks_msec() - since[0]) / 1000.0 / float(arena.crew[me].capture.need))
			pale[0] = maxi(pale[0], Array(arena.ships[id]._worn).count(Art.BARE))
		if arena.ships[id].team != mine and not on and Time.get_ticks_msec() - pressed[0] > 500:
			pressed[0] = Time.get_ticks_msec()
			arena.request_sit.rpc_id(1)
		return arena.ships[id].team == mine, 70.0)
	if not ok:
		await _end("the ship is not mine here")
		return
	await _wait(1.0)
	if pale[0] < arena.ships[id]._worn.size() * 0.8:
		await _end("the ship did not lose its colours while it was taken (%d of %d parts)" % [pale[0], arena.ships[id]._worn.size()])
		return
	if not await _until(func(): return Array(arena.ships[id]._worn).count(mine) == arena.ships[id]._worn.size(), TakeLook.RUN + 2.0):
		await _end("the taken ship does not wear my colours")
		return
	if arena.crew[me].ship != id or arena.crew[me].seat != "helm":
		await _end("I am not in its cockpit")
		return
	if stopped[0] < 1:
		await _end("never saw the take stop when the owner woke")
		return
	var w = arena.ships[id]
	if not await _until(func(): return is_instance_valid(w) and w.wreck > 0.0, 20.0):
		await _end("the wreck is not here")
		return
	Hulk.look(w, 0.0)   # the arena skips looks without a screen
	if w._hulk == null or Clarity.target_word(w) != "WRECK":
		await _end("it does not look or read like a wreck here")
		return
	var from: float = w.wreck
	await _wait(1.5)
	if not is_instance_valid(w) or w.wreck <= 0.0 or w.wreck > from - 1.0:
		await _end("its clock does not run here")
		return
	if not await _until(func(): return arena.crew[me].get("walk", 0) == id and Hulk.reactor_here(w, arena.avatar_pos.get(me, [0, Vector3.ZERO])[1]) >= 0, 20.0):
		await _end("not at its reactor")
		return
	var first := [true]
	if not await _until(func():
		arena.use_item.rpc_id(1, id, 0.1, first[0])
		first[0] = false
		return w.wreck == 0.0, 15.0):
		await _end("holding use did not make it safe here (clock %.1f)" % w.wreck)
		return
	if arena.economy:
		var t := _thrusters(w)
		if not await _until(func(): return arena.economy.can_rebuild(w, t[0], mine), 5.0):
			await _end("a part someone paid for reads as not payable here")
			return
		var hold: float = arena.economy.store().count(w, "ferrite")
		if hold <= 0.0 and arena.economy.can_rebuild(w, t[1], mine):
			await _end("an unpaid part reads as payable with nothing in range")
			return
		print("CAPTURE paid list seen by the client (wreck's hold: %d Ferrite)" % hold)
	# Mend its cockpit (hold R), then F, as a player would.
	var brain := _brain(w)
	var here := func() -> Vector3: return arena.avatar_pos.get(me, [0, Vector3.ZERO])[1]
	if not await _until(func(): return w.hp[brain] <= 0.0 and w.rest_fraction() > 0.5 and arena.crew[me].walk == id and Interior.in_reach(w, here.call(), brain), 25.0):
		await _end("not at its broken cockpit")
		return
	if arena.economy:   # first it says what it costs, the host then fills the hold
		var bill := Hulk.take_line(w, mine)
		if not "needs" in bill or not "Ferrite" in bill:
			await _end("nothing to pay with, and the line reads '%s'" % bill)
			return
		print("CAPTURE line without material: %s" % bill)
		await _until(func(): return not "needs" in Hulk.take_line(w, mine), 20.0)
	var said := Hulk.take_line(w, mine)
	if not said.begins_with("TO TAKE IT: rebuild the"):
		await _end("the line at a broken cockpit reads '%s'" % said)
		return
	var t0 := Time.get_ticks_msec()
	if not await _until(func():
		arena.work.rpc_id(1, id, brain, 0.1)
		return Hulk.take_line(w, mine).begins_with("READY"), 40.0):
		await _end("mending the cockpit did not make it ready (%s, %d of %d)" % [Hulk.take_line(w, mine), w.hp[brain], w.max_hp[brain]])
		return
	print("CAPTURE cockpit mended in %.1f s" % ((Time.get_ticks_msec() - t0) / 1000.0))
	if not await _until(func(): return arena.nearest_free_seat(w, here.call()) == "helm", 5.0):
		await _end("no seat in the mended cockpit")
		return
	# Pressed again if nothing comes: the host may see the last bit of the mend later.
	pressed[0] = -1000
	if not await _until(func():
		if not arena.crew[me].has("capture") and Time.get_ticks_msec() - pressed[0] > 500:
			pressed[0] = Time.get_ticks_msec()
			arena.request_sit.rpc_id(1)
		return arena.crew[me].has("capture"), 5.0):
		await _end("the take of the wreck did not start")
		return
	if not await _until(func(): return w.alive and w.wreck < 0.0 and w._hulk == null and arena.crew[me].seat == "helm", Defs.CAPTURE_HOLD + 8.0):
		await _end("the mended wreck is not a ship here (alive %s, clock %.1f, seat '%s')" % [w.alive, w.wreck, arena.crew[me].seat])
		return
	var d := _locked_door(w)
	if not await _until(func(): return arena.crew[me].get("walk", 0) == id and Interior.nearest_door(w, here.call(), 1.6) == [d[0]], 20.0):
		await _end("not at the door to lock")
		return
	arena.lock_door.rpc_id(1, id, d[0], true)
	if not await _until(func(): return w.door_locked(d[0]), 3.0):
		await _end("the door I locked is not locked here")
		return
	# Cheat first: straight across without the wait. The host puts me back.
	var c = arena.controller
	var side := Interior.tile_of(d[2])
	c._walk_pos = d[1]
	arena.avatar_state.rpc_id(1, id, d[1], 0.0, "")
	if not await _until(func(): return Interior.tile_of(c._walk_pos) == side, 3.0):
		await _end("walked through a locked door without the wait")
		return
	await _wait(0.5)
	var way: Vector3 = d[1] - d[2]
	c._walk_yaw = 0.0
	c.bot_move = Vector2(way.x, way.z).normalized()
	c.bot_drive = true
	var p0 := Time.get_ticks_msec()
	var through: bool = await _until(func(): return Interior.tile_of(c._walk_pos) != side, 6.0)
	c.bot_drive = false
	c.bot_move = Vector2.ZERO
	var took := (Time.get_ticks_msec() - p0) / 1000.0
	if not through or took < Defs.LOCK_PASS or took > Defs.LOCK_PASS + 1.0:
		await _end("own locked door: through %s after %.1f s" % [through, took])
		return
	print("CAPTURE own locked door passed in %.1f s" % took)
	if not await _until(func(): return w.door_work.get(d[0], [0, false])[1] and w.door_work[d[0]][0] >= 20, 12.0):
		await _end("I do not see it being broken (%s)" % [w.door_work])
		return
	arena.lock_door.rpc_id(1, id, d[0], true)   # refused while he is at it
	if not await _until(func(): return w.doors[d[0]] == Interior.DOOR_BROKEN, 14.0) or w.door_locked(d[0]) or w.door_work.has(d[0]):
		await _end("the broken door reads %s, work %s" % [w.doors[d[0]], w.door_work])
		return
	var o: int = _outside(w)[0]
	if not await _until(func(): return arena._eva_view.has(me) and w.hp[o] < w.max_hp[o] * 0.5, 15.0):
		await _end("not outside at a hurt plate")
		return
	var low: float = w.hp[o]
	var m0 := Time.get_ticks_msec()
	var worked := [false]
	if not await _until(func():
		arena.eva_mend.rpc_id(1)
		worked[0] = worked[0] or arena._eva_view.get(me, []).size() > 5
		return w.hp[o] >= w.max_hp[o], 10.0) or not worked[0]:
		await _end("mending from outside: %d of %d here, seen at work %s" % [w.hp[o], w.max_hp[o], worked[0]])
		return
	if not await _until(func(): return Skill.level(arena.crew[me], "fix") == 2, 3.0):
		await _end("the level I earned is not here (%s)" % [arena.crew[me].get("skill")])
		return
	print("CAPTURE plate mended from outside, %d to %d in %.1f s" % [low, w.hp[o], (Time.get_ticks_msec() - m0) / 1000.0])
	if arena.crew[me].get("race", "") != "slug":
		await _end("my race here is %s" % arena.crew[me].get("race", ""))
		return
	if not await _until(func(): return not w.sealed.is_empty(), 5.0) or arena.seal_wait <= 0.0:
		await _end("the crystal wall is not here")
		return
	print("CAPTURE my race and the crystal wall are here")
	if not await _until(func(): return arena.scraps.size() == 2 and arena.scraps[0].t > 1.5, 20.0):
		await _end("its two pieces are not here (%d)" % arena.scraps.size())
		return
	var off := await _off_least()
	# As somebody who joins now: nothing known, the ship long gone; ask.
	for p in arena.scraps.duplicate():
		Scrap.drop(arena, p)
	await _wait(1.0)
	arena.ask_scraps.rpc_id(1)
	if not await _until(func(): return arena.scraps.size() == 2, 3.0):
		await _end("a late joiner is not told of the pieces")
		return
	var late := await _off_least()
	if arena.economy:   # a broken ship among the finds is solid, so whoever joins late must have it
		if not await _until(func(): return arena.find_bodies.size() == 2, 3.0):
			await _end("the broken ship the host laid out is not here (%d halves)" % arena.find_bodies.size())
			return
		var wid: int = arena.find_bodies[0].wid
		var there: Vector3 = arena.find_bodies[0].world[0][0]
		arena.economy.view.wreck_removed(wid)
		await _wait(0.5)
		arena.ask_scraps.rpc_id(1)
		if not await _until(func(): return arena.find_bodies.size() == 2, 3.0) or (arena.find_bodies[0].world[0][0] as Vector3).distance_to(there) > 0.1:
			await _end("a late joiner is not told of the broken ship")
			return
		print("CAPTURE a late joiner is told of the broken ship")
	print("CAPTURE pieces: %.2f m from where the host has them, told late %.2f m" % [off, late])
	if off > 1.0 or late > 1.0:
		await _end("the pieces are elsewhere than on the host")
		return
	await _end("")


## Metres between a piece here and where the host has it (its wreck list).
## The host's list is up to a second old when it is read here and the pieces
## drift: the least of three seconds is the real difference, on a slow machine too.
func _off_least() -> float:
	var least := INF
	for i in 30:
		least = minf(least, _off_host())
		if least < 0.5:
			break
		await _wait(0.1)
	return least


func _off_host() -> float:
	var worst := 0.0
	for p in arena.scraps:
		var row = arena.economy.view.snap.get("wrecks", {}).get(p.wid) if arena.economy else null
		if arena.economy and row == null:
			return 999.0
		if row:
			worst = maxf(worst, p.at.distance_to(row[0]))
	return worst
