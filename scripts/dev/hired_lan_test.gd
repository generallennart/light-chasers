extends "res://scripts/dev/capture_lan_test.gd"
## LAN guard: the second player hires a crewmate at the base, gives it a
## gun, sees it sit there and make room (CrewDrones), and has no money for two. tools/hired_lan.sh:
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
	arena.economy.set_materials(b, {"ferrite": 400, "volatiles": 200})   # one crewmate, not two
	var s = arena.ships[arena.spawn_design(team, "Vanguard", b.global_position + Vector3(0, b.radius + 60.0, 0), 0.0, 0, {}, arena.economy.sys_of(b))]
	arena._put_in_seat(pal, s.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	if not await _until(func(): return s.crew_drones == 0, 20.0):
		await _end("a ship nobody paid for has %d crewmates, the client sits at %s" % [s.crew_drones, arena.crew.get(pal)])
		return
	if not await _until(func(): return s.crew_drones == 1 and s.hand_seats.size() == 1, 90.0):
		await _end("the client's crewmate: %d aboard, at %s, told %s" % [s.crew_drones, s.hand_seats, s.crew_jobs])
		return
	var left := EconDefs.value_of(arena.economy.team_refined(team))
	if left > 800.0 - 600.0 + 150.0:   # the base earns a little by itself meanwhile
		await _end("the crewmate cost too little: %d of 800 left" % roundi(left))
		return
	print("HIRED the client hired one and gave it a gun")
	var gun: String = s.hand_seats[0]
	if not await _until(func(): return arena.crew[pal].seat == gun, 30.0):
		await _end("the client did not get the seat of a crewmate")
		return
	if not await _until(func(): return not gun in s.hand_seats, 3.0) or s.crew_drones != 1:
		await _end("the crewmate does not make room (%s)" % s.hand_seats)
		return
	await _end("")


func _client() -> void:
	var me := multiplayer.get_unique_id()
	var mine := func():
		return arena.ships.get(arena.crew.get(me, {}).get("ship", 0))
	if not await _until(func(): return mine.call() != null and mine.call().design.name == "Vanguard" and mine.call().crew_drones == 0, 90.0):
		await _end("I never sit in my Vanguard without crew")
		return
	var s = mine.call()
	var guns: Array = CrewDrones.guns(s)
	if guns.is_empty() or guns.any(func(q): return arena.bot_at(s, q)) or arena.bot_at(s, "helm"):
		await _end("I see somebody at %s" % [guns])
		return
	var said := CrewDrones.empty_line(s, guns[0])
	if not said.contains("crewmate can man it"):
		await _end("the empty gun says '%s'" % said)
		return
	if not await _until(func(): return arena.economy.docked_base(s) != null, 20.0):
		await _end("I am not docked")
		return
	arena.economy.request_crew_drone.rpc_id(1)
	if not await _until(func(): return s.crew_drones == 1 and Array(s.crew_jobs) == ["carry"], 10.0):
		await _end("I hired one and see %d, told %s" % [s.crew_drones, s.crew_jobs])
		return
	arena.economy.request_crew_drone.rpc_id(1)   # no money for a second
	await _wait(1.5)
	if s.crew_drones != 1:
		await _end("a second one came without money")
		return
	arena.crewmate_job(s, 0, guns[0])
	if not await _until(func(): return Array(s.hand_seats) == [guns[0]] and arena.bot_at(s, guns[0]), 45.0):
		await _end("I gave it %s and it is at %s, told %s" % [guns[0], s.hand_seats, s.crew_jobs])
		return
	await _wait(1.0)
	var gun: String = s.hand_seats[0]
	arena.request_seat.rpc_id(1, s.ship_id, gun)
	if not await _until(func(): return arena.crew[me].seat == gun and not gun in s.hand_seats, 10.0):
		await _end("I ask for %s and sit at '%s' (%s)" % [gun, arena.crew[me].seat, s.hand_seats])
		return
	# The host tells me what my ship is doing (CrewLine).
	if not await _until(func(): return CrewLine.words(arena, s)[0] != "", 3.0):
		await _end("no line tells me what my ship is doing (%s)" % [arena.crew_line])
		return
	print("HIRED my line: ", CrewLine.words(arena, s)[0])
	await _end("")
