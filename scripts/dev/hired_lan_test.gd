extends "res://scripts/dev/capture_lan_test.gd"
## LAN guard: the second player buys a crew drone at the base and sees it take
## a gun, shoot for them and make room (CrewDrones). tools/hired_lan.sh:
##   host:   --host --galaxy --bots=0 --crew-mode=bought --hired-lan=host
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
	arena.economy.set_materials(b, {"ferrite": 1000, "volatiles": 500})
	var s = arena.ships[arena.spawn_design(team, "Vanguard", b.global_position + Vector3(0, b.radius + 60.0, 0), 0.0, 0, {}, arena.economy.sys_of(b))]
	arena._put_in_seat(pal, s.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	if not await _until(func(): return s.crew_drones == 1, 20.0) or not await _until(func(): return s.hand_seats.size() == 1, 10.0):
		await _end("a ship nobody paid for has %d crew drones, %s manned, the client sits at %s" % [s.crew_drones, s.hand_seats, arena.crew.get(pal)])
		return
	if not await _until(func(): return s.crew_drones == 2 and s.hand_seats.size() == 2, 40.0):
		await _end("the client's purchase: %d drones, at %s" % [s.crew_drones, s.hand_seats])
		return
	print("HIRED the client bought one")
	var gun: String = s.hand_seats[0]
	if not await _until(func(): return arena.crew[pal].seat == gun, 30.0):
		await _end("the client did not get the seat of a crew drone")
		return
	if not await _until(func(): return not gun in s.hand_seats, 3.0) or s.crew_drones != 2:
		await _end("the crew drone does not make room (%s)" % s.hand_seats)
		return
	await _end("")


func _client() -> void:
	var me := multiplayer.get_unique_id()
	var mine := func():
		return arena.ships.get(arena.crew.get(me, {}).get("ship", 0))
	if not await _until(func(): return mine.call() != null and mine.call().design.name == "Vanguard" and mine.call().hand_seats.size() == 1, 90.0):
		await _end("I never see the crew drone at its gun")
		return
	var s = mine.call()
	var empty: Array = CrewDrones.guns(s).filter(func(q): return not q in s.hand_seats)
	if empty.is_empty() or arena.bot_at(s, empty[0]) or arena.bot_at(s, "helm") or not arena.bot_at(s, s.hand_seats[0]):
		await _end("I see somebody at %s" % [empty])
		return
	var said := CrewDrones.empty_line(s, empty[0])
	if not said.contains("crew drone can man it"):
		await _end("the empty gun says '%s'" % said)
		return
	arena.economy.request_crew_drone.rpc_id(1)
	if not await _until(func(): return s.crew_drones == 2 and s.hand_seats.size() == 2 and arena.bot_at(s, empty[0]), 10.0):
		await _end("I bought one and see %d, at %s" % [s.crew_drones, s.hand_seats])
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
