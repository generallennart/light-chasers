extends "res://scripts/dev/capture_lan_test.gd"
## LAN guard: additions to the Outpost (specs/outpost-additions-plan.md). The
## second player sees an empty roof, buys the Repair dock from their own machine,
## sees it grow and stand, cannot buy it twice or from far away, and sees it gone
## when it is shot off. tools/roof_lan.sh:
##   host:   --host --galaxy --seed=3 --bots=0 --roof-lan=host
##   client: --play --roof-lan=client   (told nothing about the switch)

const BURNS := 70   # places


func _ready() -> void:
	host = "--roof-lan=host" in OS.get_cmdline_user_args()
	if host:
		_host.call_deferred()
	else:
		_client.call_deferred()


func _end(why: String) -> void:
	print("ROOF %s %s" % ["HOST" if host else "CLIENT", "PASS" if why == "" else "FAIL: " + why])
	await _wait(6.0 if host else 0.5)   # the client leaves first
	get_tree().quit(0 if why == "" else 1)


func _base() -> Node:
	var c: Dictionary = arena.crew.get(multiplayer.get_unique_id() if not host else _other(), {})
	for s in arena.ships.values():
		if s.alive and Roof.has(s) and s.team == c.get("team", -1):
			return s
	return null


func _stands(b: Node) -> bool:
	return b.count_alive("lookout") > 0


func _host() -> void:
	if not await _until(func(): return _other() != 0 and _base() != null, 80.0):
		await _end("nobody joined, or there is no roof")
		return
	var pal := _other()
	var b := _base()
	var econ: Node = arena.economy
	econ.set_materials(b, {"ferrite": 600.0, "volatiles": 300.0})
	# First far away, then docked.
	var s = arena.ships[arena.spawn_design(b.team, "Dart", b.global_position + Vector3(0, 3000, 0), 0.0, 0, {}, arena.galaxy.ship_system(b))]
	arena._put_in_seat(pal, s.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	await _wait(12.0)   # a slow machine is still loading: it must see the ship out here
	if not econ.roof.own(b).is_empty():
		await _end("bought from 3 km away")
		return
	s.velocity = Vector3.ZERO
	s.global_position = b.global_position + b.global_basis.x * (b.radius + s.radius + 20.0)
	var had := EconDefs.value_of(econ.team_refined(b.team))
	if not await _until(func(): return _stands(b), 45.0):
		await _end("never built: %s" % [b.get_meta("roof", {})])
		return
	# (The dock also loads the Dart jump fuel, 8 worth.)
	var paid := had - EconDefs.value_of(econ.team_refined(b.team))
	await _wait(5.0)
	if econ.roof.own(b) != ["lookout"] or paid > 365.0:
		await _end("own %s, paid %d" % [econ.roof.own(b), paid])
		return
	b.damage_module(Roof.parts_of(b, "lookout")[0], 1.0e5, 0.0, arena)
	await _wait(6.0)
	if "lookout" in econ.roof.own(b):
		await _end("shot off and still owned")
		return
	# The whole base burns: its state must still fit into what is sent (Net.fit_room).
	var t := 0.0
	while t < 9.0:
		for k in mini(BURNS, b.cells.size()):
			b.fires[b.cells[k * b.cells.size() / BURNS]] = 1.0
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
	print("ROOF %d fires on the host, room for %d bytes" % [b.fires.size(), (multiplayer as SceneMultiplayer).max_sync_packet_size])
	await _end("")


func _client() -> void:
	if not await _until(func(): return _base() != null and arena.economy != null and arena.economy.view != null, 90.0):
		await _end("no roof on my Outpost")
		return
	var b := _base()
	var i: int = Roof.parts_of(b, "lookout")[0]
	var ask := func(): arena.economy.add_to_base.rpc_id(1, b.ship_id, "lookout")
	if not b._hides(i):
		await _end("I see a Lookout nobody bought")
		return
	# The shuttle one starts with may be a Dart too: the test's own stands 3 km off.
	var mine := func() -> Node: return arena.ships.get(arena.crew.get(multiplayer.get_unique_id(), {}).get("ship", 0), b)
	print("ROOF I start in ship %d, a %s" % [mine.call().ship_id, mine.call().design.get("name", "")])
	if not await _until(func(): return mine.call().design.get("name", "") == "Dart" and mine.call().global_position.distance_to(b.global_position) > 2500.0, 30.0):
		await _end("never got my ship")
		return
	await _wait(1.0)
	ask.call()   # from far away
	var s: Node = mine.call()
	if not await _until(func(): return s.global_position.distance_to(b.global_position) < b.radius + s.radius + 60.0, 30.0):
		await _end("never at my Outpost: %d m away, base %s %d m, ship %s %d m, seat %s" % [s.global_position.distance_to(b.global_position), b.global_position, b.radius, s.global_position, s.radius, arena.crew.get(multiplayer.get_unique_id(), {})])
		return
	if b.get_meta("roof_own", []) != []:
		await _end("bought from far away")
		return
	await _wait(2.0)
	ask.call()
	ask.call()
	if not await _until(func(): return b.get_meta("roof_own", []) == ["lookout"] and not b._hides(i), 6.0):
		await _end("bought, and I see no frame of it")
		return
	if not await _until(func(): return _stands(b), 45.0):
		await _end("it never stood")
		return
	print("ROOF I see it stand")
	if not await _until(func(): return not _stands(b), 20.0):
		await _end("shot off, and I still see it")
		return
	if not await _until(func(): return b.fires.size() >= BURNS * 0.9, 14.0):
		await _end("my Outpost burns in %d places, and I see %d" % [BURNS, b.fires.size()])
		return
	await _end("")
