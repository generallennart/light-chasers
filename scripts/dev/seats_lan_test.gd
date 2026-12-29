extends "res://scripts/dev/capture_lan_test.gd"
## LAN guard: asking a friend for their station (SeatSwap), host and client on
## one ship. tools/seats_lan.sh runs both; each prints SEATS PASS or FAIL.
##   host:   --host --scenario=0 --bots=0 --seats-lan=host
##   client: --play --seats-lan=client
## With a picture (no --headless) it checks the two arrows instead: two people on
## foot, two broken parts and an empty helm, two different jobs (JobShare).


func _ready() -> void:
	host = "--seats-lan=host" in OS.get_cmdline_user_args()
	if host:
		_host.call_deferred()
	else:
		_client.call_deferred()


func _end(why: String) -> void:
	print("SEATS %s %s" % ["HOST" if host else "CLIENT", "PASS" if why == "" else "FAIL: " + why])
	# The client goes first: once the host has left, the match and this test go
	# with it, and nobody would be there to quit.
	await _wait(6.0 if host else 0.5)
	get_tree().quit(0 if why == "" else 1)


func _host() -> void:
	if not await _until(func(): return _other() != 0 and arena.crew[1].ship != 0 and arena.crew[_other()].ship != 0, 60.0):
		await _end("nobody joined")
		return
	await _wait(3.0)
	var pal := _other()
	var s = arena.ships[arena.crew[1].ship]
	if arena.controller._crew_overlay != null:   # drawn (slow): only what needs a picture
		arena.crew[pal].team = s.team
		await _end(await _two_jobs(s, pal))
		return
	var seat: String = "gun1" if "gun1" in s.seats() else "helm"
	var t := Interior.seat_tile(s, seat)
	var at := Interior.open_spot(s, t, Interior.tile_center(t) + Vector3(0.8, 0, 0.8))
	arena.crew[pal].team = s.team
	arena._put_in_seat(pal, s.ship_id, seat)
	arena._put_on_foot(1, s.ship_id, at)
	arena._sync_crew.rpc(arena.crew)
	await _wait(1.0)
	arena.avatar_pos[1] = [s.ship_id, at, 0.0]
	arena.request_sit()
	if arena.crew[pal].get("asked", {}).get("by", 0) != 1 or arena.crew[1].seat != "":
		await _end("my question did not get out (%s)" % arena.crew[pal])
		return
	if not await _until(func(): return arena.crew[1].seat == seat and arena.crew[pal].seat == "" and arena.crew[pal].walk == s.ship_id, 8.0):
		await _end("the client did not give me the seat")
		return
	print("SEATS the client gave me its seat")
	if not await _until(func(): return arena.crew[1].has("asked"), 15.0):
		await _end("the client's question did not come")
		return
	if not await _until(func(): return not arena.crew[1].has("asked"), SeatSwap.ASK + 2.0) or arena.crew[1].seat != seat:
		await _end("an unanswered question does not end")
		return
	await _wait(1.0)
	arena.last_input[1] = arena._time - SeatSwap.AWAY
	if not await _until(func(): return arena.crew[pal].seat == seat and arena.crew[1].seat == "", 15.0):
		await _end("the client could not take the seat of somebody away")
		return
	print("SEATS the client took it while I was away")
	arena.last_input[pal] = arena._time - SeatSwap.AWAY
	if not await _until(func(): return arena.crew[pal].get("away", false), 2.0) or not await _until(func(): return not arena.crew[pal].has("away"), 15.0):
		await _end("the client never comes back from away")
		return
	await _end(await _changes(s, pal))


## Changing ships (Respawn.change): the client reads the same answers as I have,
## and what it asks for in a fight is refused here.
func _changes(s: Node, pal: int) -> String:
	for id in arena.ships:
		if arena.ships[id].team != s.team:
			arena.ships[id].global_position = Vector3(0, 60000, 0)   # nobody near: only what I say is a fight
	var id: int = arena.spawn_design(s.team, "Dart", s.global_position + Vector3(0, 30000, 0), 0.0)
	var there := func() -> bool: return int(arena.crew.get(pal, {}).get("ship", 0)) == id
	for k in 24:
		ShipSystems.mark_foe_hit(s, 1 - s.team)
		await _wait(0.25)
		if there.call():
			return "the client got out of a ship in a fight"
	s.set_meta("foe_hit_t", -100.0)
	s.set_meta("last_fire", -100.0)
	var t0: float = Defs.game_time()
	if not await _until(there, 25.0):
		return "the client never got into the other ship (%s)" % arena.crew.get(pal)
	var after: float = Defs.game_time() - t0
	print("SEATS the client changed ships %.1f s after the fight" % after)
	return "" if after > Respawn.CHANGE_COOL - 1.0 else "it changed ships %.1f s after the fight" % after


const LED := "user://seats_lan_led.txt"   # what the client's arrow stands for, for the host to read

## Both on foot, two broken parts: the two screens lead to two different ones,
## from wherever the two stand (JobShare).
func _two_jobs(s: Node, pal: int) -> String:
	var broken: Array = range(s.types.size()).filter(func(i): return Defs.family(s.types[i]) in ["thruster", "shield", "cargo", "o2"])
	broken = [broken[0], broken[-1], Interior.seat_part(s, "helm")]   # and nobody flies
	var tiles: Array = Interior.tiles(s).keys().filter(func(t): return Interior.walkable(s, t) and Interior.can_stand(s, Interior.tile_center(t)))
	var over: Control = arena.controller._crew_overlay
	for k in 5:
		for i in broken.slice(0, 2):
			s.set_module_hp.rpc(i, 0.0)
		arena._put_on_foot(1, s.ship_id, Interior.tile_center(tiles[(k * 7) % tiles.size()]))
		arena._put_on_foot(pal, s.ship_id, Interior.tile_center(tiles[(k * 11 + 4) % tiles.size()]))
		arena._sync_crew.rpc(arena.crew)
		# Drawn by software two programs are slow: wait for the pictures.
		await _wait(3.0)
		await _until(func(): return over.job_part in broken and FileAccess.get_file_as_string(LED).get_slice(" ", 0).to_int() in broken, 20.0)
		await _wait(1.0)
		var theirs := FileAccess.get_file_as_string(LED).get_slice(" ", 0).to_int()
		print("SEATS two jobs: I am led to %d, the client to %d (%d frames)" % [over.job_part, theirs, Engine.get_frames_drawn()])
		if not over.job_part in broken or not theirs in broken or over.job_part == theirs:
			return "the jobs are %s, and the two screens lead to %d and %s" % [broken, over.job_part, FileAccess.get_file_as_string(LED)]
	return ""


func _client() -> void:
	var me := multiplayer.get_unique_id()
	if DisplayServer.get_name() != "headless":
		await _until(func(): return arena.controller != null and arena.controller._crew_overlay != null, 60.0)
		var gone := Time.get_ticks_msec() + 200000
		while Time.get_ticks_msec() < gone and multiplayer.has_multiplayer_peer() and multiplayer.get_peers().has(1):
			var f := FileAccess.open(LED, FileAccess.WRITE)
			f.store_string("%d %s, %s" % [arena.controller._crew_overlay.job_part, arena.controller._crew_overlay.job_said, arena.controller._crew_overlay.jobs])
			f.close()
			await _wait(0.25)
		await _end("")
		return
	if not await _until(func(): return arena.crew.has(me) and arena.crew[me].has("asked"), 80.0):
		await _end("nobody asked me")
		return
	var seat: String = arena.crew[me].seat
	if not SeatSwap.asked_line(arena, me).contains("wants your station"):
		await _end("no words for the question")
		return
	arena.request_stand.rpc_id(1)
	if not await _until(func(): return arena.crew[1].seat == seat and arena.crew[me].seat == "", 5.0):
		await _end("giving it did not arrive here")
		return
	await _wait(1.0)
	var s = arena.ships[arena.crew[me].walk]
	var here: Vector3 = arena.avatar_pos[me][1]
	var said := SeatSwap.row(arena, me, s, here)
	if not said.begins_with("{man}: ask "):
		await _end("beside the seat I read '%s'" % said)
		return
	arena.request_sit.rpc_id(1)
	if not await _until(func(): return arena.crew[1].has("asked"), 5.0):
		await _end("my question did not arrive")
		return
	if not await _until(func(): return arena.crew[1].get("away", false), 25.0):
		await _end("I never see that the host is away")
		return
	said = SeatSwap.row(arena, me, s, here)
	if not said.begins_with("{man}: take "):
		await _end("at an away friend's seat I read '%s'" % said)
		return
	arena.request_sit.rpc_id(1)
	if not await _until(func(): return arena.crew[me].seat == seat, 5.0):
		await _end("could not take it")
		return
	if not await _until(func(): return arena.crew[me].get("away", false), 10.0):
		await _end("I never see that I am away")
		return
	await _wait(0.6)   # long enough for the host's own look at it
	arena.still_here.rpc_id(1)
	if not await _until(func(): return not arena.crew[me].has("away"), 5.0):
		await _end("my input does not bring me back")
		return
	await _end(await _change_ship(me))


func _change_ship(me: int) -> String:
	var dart := func() -> Node:
		for q in arena.ships.values():
			if q.alive and q.team == arena.crew[me].team and q.ship_id != int(arena.crew[me].ship) and q.design.name == "Dart" and q.global_position.y > 20000.0:
				return q
		return null
	var says := func(s: Node) -> String: return "" if s == null else str(Respawn.change(arena, me, s).st)
	if not await _until(func(): return says.call(dart.call()) == "you_fight", 15.0):
		return "in a fight I read '%s'" % says.call(dart.call())
	arena.request_seat.rpc_id(1, dart.call().ship_id, "helm")
	if not await _until(func(): return says.call(dart.call()) == "cool", 15.0):
		return "after the fight I read '%s'" % says.call(dart.call())
	var from: float = Respawn.change(arena, me, dart.call()).eta
	await _wait(3.0)
	var eta: float = Respawn.change(arena, me, dart.call()).eta
	if from < 8.0 or eta > from - 2.0:
		return "the seconds do not run here: %.1f, 3 s later %.1f" % [from, eta]
	if not await _until(func(): return says.call(dart.call()) == "ready", 15.0):
		return "it never reads ready"
	var was = arena.ships[arena.crew[me].ship]
	arena.request_seat.rpc_id(1, dart.call().ship_id, "helm")
	if not await _until(func(): return int(arena.crew[me].ship) != was.ship_id, 3.0):
		return "ready on my screen, refused by the host"
	return "" if says.call(was) == "cool" else "straight back I read '%s'" % says.call(was)
