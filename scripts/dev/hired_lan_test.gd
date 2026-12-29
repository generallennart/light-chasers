extends "res://scripts/dev/capture_lan_test.gd"
## LAN guard: the second player's ship has nobody but them. They buy a CREWMATE
## at the base, give it a gun, take that gun themselves (CrewDrones); then they
## leave the helm, and what their screen says goes off does (Autopilot).
## tools/hired_lan.sh:
##   host:   --host --galaxy --bots=0 --hired-lan=host
##   client: --play --hired-lan=client


func _ready() -> void:
	host = "--hired-lan=host" in OS.get_cmdline_user_args()
	if host:
		_host.call_deferred()
	else:
		_client.call_deferred()


func _end(why: String) -> void:
	print("HIRED %s %s" % ["HOST" if host else "CLIENT", "PASS" if why == "" else "FAIL: " + why])
	await _wait(8.0 if host else 0.5)   # the client leaves first: a host that ends the game takes this script with it
	get_tree().quit(0 if why == "" else 1)


func _host() -> void:
	if not await _until(func(): return _other() != 0, 80.0):
		await _end("nobody joined")
		return
	await _wait(3.0)
	var pal := _other()
	var team: int = arena.crew[pal].team
	var b: Node = arena.economy.team_bases(team)[0]
	arena.economy.bank_owed.erase(team)   # else what the full base still owes us comes in now
	arena.economy.set_materials(b, {"ferrite": 400, "volatiles": 200})   # one crewmate, not two
	var s = arena.ships[arena.spawn_design(team, "Vanguard", b.global_position + Vector3(0, b.radius + 60.0, 0), 0.0, 0, {}, arena.economy.sys_of(b))]
	arena._put_in_seat(pal, s.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	if not await _until(func(): return s.crew_drones == 0, 20.0) or not arena.drone_seats(s).is_empty():
		await _end("a ship nobody paid for has %d crewmates, %s manned, the client sits at %s" % [s.crew_drones, arena.drone_seats(s), arena.crew.get(pal)])
		return
	if not await _until(func(): return s.crew_drones == 1 and Array(s.crew_jobs) == ["carry"], 40.0):
		await _end("the client's purchase: %d crewmates, told %s" % [s.crew_drones, s.crew_jobs])
		return
	var left := EconDefs.value_of(arena.economy.team_refined(team))
	if left > 800.0 - 600.0 + 150.0:   # the base earns a little by itself meanwhile
		await _end("the crewmate cost too little: %d of 800 left" % roundi(left))
		return
	print("HIRED the client bought one")
	if not await _until(func(): return s.hand_seats.size() == 1, 60.0):
		await _end("told %s it is at %s" % [s.crew_jobs, s.hand_seats])
		return
	var gun: String = s.hand_seats[0]
	if not await _until(func(): return arena.crew[pal].seat == gun, 30.0):
		await _end("the client did not get the seat of a crewmate")
		return
	if not await _until(func(): return not gun in s.hand_seats and Array(s.crew_jobs) == ["carry"], 3.0):
		await _end("the crewmate does not make room (%s, told %s)" % [s.hand_seats, s.crew_jobs])
		return
	# A load stands ready beside that gun, and it is empty: the client puts it in.
	var g: int = s.seat_of.find(gun)
	s.store[g] = s.store_max[g]
	if ReadyLoads.put(s, g, 99) < 1:
		await _end("no load can stand beside %s" % s.types[g])
		return
	var asked := func() -> bool:
		if ReadyLoads.loading(s, g):
			return true
		s.store[g] = 0.0   # whatever its crewmate brings meanwhile
		return false
	if not await _until(asked, 10.0) or not await _until(func(): return ReadyLoads.held(s, g) == 0, ReadyLoads.time + 3.0) or s.store[g] < s.store_max[g] - 0.5:
		await _end("the client's load: %s beside, %.1f of %.1f in" % [s.ready_loads, s.store[g], s.store_max[g]])
		return
	await _until(func(): return s.helm_empty_for >= Defs.CP_HOLD_SECONDS or multiplayer.get_peers().is_empty(), 40.0)   # the client watches its helm for so long
	await _end("")


func _client() -> void:
	var me := multiplayer.get_unique_id()
	var mine := func():
		return arena.ships.get(arena.crew.get(me, {}).get("ship", 0))
	if not await _until(func(): return mine.call() != null and mine.call().design.name == "Vanguard" and mine.call().crew_drones == 0, 90.0):
		await _end("I never sit in my Vanguard")
		return
	var s = mine.call()
	var guns: Array = CrewDrones.guns(s)
	if guns.is_empty() or s.seats().any(func(q): return arena.bot_at(s, q)):
		await _end("I see somebody at %s" % [guns])
		return
	var said := CrewDrones.empty_line(s, guns[0])
	if not said.contains("crewmate can man it"):
		await _end("the empty gun says '%s'" % said)
		return
	arena.economy.request_crew_drone.rpc_id(1)
	if not await _until(func(): return s.crew_drones == 1 and Array(s.crew_jobs) == ["carry"] and s.house_drones.has(-1) and CrewDrones.health(s, 0) == 1.0, 10.0):
		await _end("I bought one and see %d, told %s, %s" % [s.crew_drones, s.crew_jobs, s.house_drones])
		return
	arena.economy.request_crew_drone.rpc_id(1)   # no money for a second
	await _wait(1.5)
	if s.crew_drones != 1:
		await _end("a second one came without money")
		return
	arena.crewmate_job(s, 0, guns[0])
	if not await _until(func(): return arena.bot_at(s, guns[0]) and CrewDrones.health(s, 0) == 1.0, 40.0):
		await _end("I told it %s and see it at %s, told %s" % [guns[0], s.hand_seats, s.crew_jobs])
		return
	await _wait(1.5)   # so that a slow host has seen it there, too
	arena.request_seat.rpc_id(1, s.ship_id, guns[0])
	if not await _until(func(): return arena.crew[me].seat == guns[0] and s.hand_seats.is_empty(), 10.0):
		await _end("I ask for %s and sit at '%s' (%s)" % [guns[0], arena.crew[me].seat, s.hand_seats])
		return
	# A load stands ready beside my empty gun: I see it, put it in, and it is gone.
	if not await _until(func(): return not ReadyLoads.waiting(s, guns[0]).is_empty(), 10.0):
		await _end("I see no load beside my empty gun: %s, on %s" % [s.ready_loads, ReadyLoads.on()])
		return
	arena.load_ready.rpc_id(1, s.ship_id)
	if not await _until(func(): return s.ready_loads.values().any(func(v: Array) -> bool: return v[1]), 2.0) or not await _until(func(): return s.ready_loads.is_empty() and Supply.can_fire(s, s.seat_of.find(guns[0])), ReadyLoads.time + 3.0):
		await _end("I put the load in and see %s" % s.ready_loads)
		return
	print("HIRED I put the load in")
	# Nobody at the helm: what my screen says goes off, goes off then.
	if not await _until(func(): return Autopilot.state(s) != "" and Autopilot.off_in(s) < 10.0, 5.0):
		await _end("nobody at the helm, and I read '%s', %.1f s" % [Autopilot.state(s), Autopilot.off_in(s)])
		return
	var off: Array = Autopilot.off_next(s)
	if off.is_empty() or off.any(func(i): return not s.is_online(i)):
		await _end("these go off in %.1f s: %s" % [Autopilot.off_in(s), off])
		return
	await _until(func(): return Autopilot.off_in(s) <= 0.0, 40.0)
	await _wait(0.5)
	var went := range(s.types.size()).filter(func(i): return s.hp[i] > 0.0 and not s.is_online(i) and CrewDrones.worked(s, i))
	if went != off:
		await _end("I was told %s (%s), off went %s; %.1f s, helm %s, %d points, seats %s" % [off, off.map(func(i): return s.types[i]), went, s.helm_empty_for, s.helm_manned, s.cp_supply(), s.manned_seats])
		return
	# The host tells me what my ship is doing (CrewLine).
	if not await _until(func(): return CrewLine.words(arena, s)[0] != "", 3.0):
		await _end("no line tells me what my ship is doing (%s)" % [arena.crew_line])
		return
	print("HIRED my line: ", CrewLine.words(arena, s)[0])
	await _end("")
