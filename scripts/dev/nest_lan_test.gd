extends "res://scripts/dev/capture_lan_test.gd"
## LAN guard: a pirate nest's hold (specs/nest-worth-plan.md). The second player
## reads on their own machine what a nest holds and how many guards stand, sees
## the line change with a guard, the nest gone from the list when it dies, its
## goods adrift, and loads some of them into their ship. tools/nest_lan.sh:
##   host:   --host --galaxy --seed=3 --bots=0 --nest-lan=host
##   client: --play --nest-lan=client

const Pir := preload("res://scripts/match/pirates.gd")


func _ready() -> void:
	host = "--nest-lan=host" in OS.get_cmdline_user_args()
	if host:
		_host.call_deferred()
	else:
		_client.call_deferred()


func _end(why: String) -> void:
	print("NEST %s %s" % ["HOST" if host else "CLIENT", "PASS" if why == "" else "FAIL: " + why])
	await _wait(8.0 if host else 0.5)   # the client leaves first
	get_tree().quit(0 if why == "" else 1)


func _host() -> void:
	if not await _until(func(): return _other() != 0 and not arena.get_node("Pirates").nests().is_empty(), 80.0):
		await _end("nobody joined, or the map has no nest")
		return
	await _wait(3.0)
	var pir: Node = arena.get_node("Pirates")
	var row: Array = pir.nests()[0]
	var nest: Node = null
	var guards := []
	for id in pir._info:
		if pir._info[id].home == row[1] and arena.ships.has(id):
			if pir._info[id].mode == "nest":
				nest = arena.ships[id]
			elif pir._info[id].mode == "guard":
				guards.append(arena.ships[id])
	print("NEST ", Pir.nest_words(row))
	# A ship of the client's team looks at the nest's system and is gone; then
	# somebody digs there. Their map must tell what that ship saw.
	var scout: Node = arena.ships[arena.spawn_design(arena.crew[_other()].team, "Dart", row[1] + Vector3(0, 40000, 0), 0.0, 0, {}, row[0])]
	await _wait(3.5)   # known, and the finds come out
	scout.alive = false
	await _wait(0.5)
	for r in arena.rock_info:
		if r.system == row[0] and r.kind == "rock":
			r.amount = r.max_amount * 0.5
	# The same in a system with a find, and one with a merchant (specs/map-notes-plan.md):
	# their ship goes, then somebody empties the find and does a contract.
	var team: int = arena.crew[_other()].team
	var econ = arena.economy
	var to: Array = _places(row[0])
	for sys: int in to:
		if sys == row[0]:   # the scout saw it
			continue
		var eye: Node = arena.ships[arena.spawn_design(team, "Dart", arena.galaxy.to_world(sys, Vector3(0, 40000, 0)), 0.0, 0, {}, sys)]
		await _wait(2.5)   # known, and the finds come out
		if sys == to[0] and econ.finds.placed.filter(func(p): return int(p.sys) == sys).is_empty():
			await _end("no find came out in system %d" % sys)
			return
		eye.alive = false
		await _wait(0.5)
	econ.finds.placed = econ.finds.placed.filter(func(p): return int(p.sys) != to[0])
	for st: Dictionary in econ.merchants.stations:
		if int(st.sys) == to[1]:
			st.quests = st.quests.slice(1) if not st.quests.is_empty() else [{"id": 9001, "kind": "deliver", "item": "ferrite", "n": 1.0, "reward": 1.0, "until": 1.0e9, "text": "x"}]
	await _wait(6.0)   # the client reads it
	for g in guards:
		_wreck(g)
		await _wait(3.0)
	var others: Array = arena.economy.drift.items.keys()   # the map's own caches
	_wreck(nest)
	var out := {}
	var pieces: Array = arena.economy.drift.items.keys().filter(func(d): return not d in others)
	for d in pieces:
		var it: Dictionary = arena.economy.drift.items[d]
		out[it.kind] = out.get(it.kind, 0.0) + it.n
	if out != row[2]:
		await _end("it held %s and %s drift out" % [row[2], out])
		return
	await _wait(3.0)   # nobody of the client's team is there yet: their map still shows the nest
	var pal := _other()
	var s = arena.ships[arena.spawn_design(arena.crew[pal].team, "Wayfarer", row[1] + Vector3(0, 400, 0), 0.0, 0, {}, row[0])]
	arena._put_in_seat(pal, s.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	await _wait(3.0)
	# Its hull touches one piece after the other: scooped, or pulled in.
	for d in pieces:
		if not arena.economy.drift.items.has(d) or arena.economy.drift.items[d].kind == "volatiles" and arena.economy.store().count(s, "volatiles") > 0.0:
			continue
		s.velocity = Vector3.ZERO
		s.global_position = arena.economy.drift.items[d].pos
		await _wait(0.4)
	print("NEST loaded ", arena.economy.store().store(s.ship_id))
	await _wait(6.0)
	await _end("" if arena.economy.store().store(s.ship_id).size() >= 2 else "the ship loaded %s" % arena.economy.store().store(s.ship_id))


## [system with a find, system with a merchant], nobody's home; the nest's own only
## if it must be (a ship sent there later would see what was dug); the same on both machines.
func _places(not_here: int) -> Array:
	var g = arena.galaxy
	var find := -1
	var shop := -1
	for here: bool in [true, false]:   # the nest's own only when no other has one
		for k in g.system_count():
			var s: Dictionary = g.system(k)
			if (k == not_here) != here:
				continue
			if s.homes.is_empty() and not s.get("finds", []).is_empty():
				find = k
			if s.homes.is_empty() and s.get("merchant", false) and s.has("station"):
				shop = k
	return [find, shop]


## Shot to pieces, part by part: the storage rooms go on the way, too.
func _wreck(s: Node) -> void:
	for i in s.types.size():
		if s.alive:
			s.damage_module(i, 1.0e5, 0.0, arena)


func _client() -> void:
	var me := multiplayer.get_unique_id()
	var nests := func() -> Array:
		return arena.economy.view.snap.get("nests", []) if arena.economy != null and arena.economy.view != null else []
	# (the nests can be told before the crew list is here)
	if not await _until(func(): return not nests.call().is_empty() and arena.crew.has(me), 90.0):
		await _end("no nest in what I am told")
		return
	var row: Array = nests.call()[0]
	var said := Pir.nest_words(row)
	if not said.begins_with("Holds 160 Volatiles, ") or not said.ends_with("Two guards."):
		await _end("it says '%s'" % said)
		return
	var g = arena.galaxy
	var team: int = arena.crew[me].team
	var share := func(ore: Dictionary) -> float:
		return ore.values().reduce(func(a, e): return a + e[0], 0.0) / maxf(1.0, ore.values().reduce(func(a, e): return a + e[1], 0.0))
	if not await _until(func(): return share.call(g.ore_now(row[0])) < 0.6 and g.last_seen.get(team, {}).has(row[0]), 20.0):
		await _end("no word of the ore a ship of ours saw: %s" % [g.last_seen.get(team, {}).keys()])
		return
	if share.call(g.ore_known(team, row[0])) < 0.95:
		await _end("the map tells of ore dug after our ship was gone: %.2f" % share.call(g.ore_known(team, row[0])))
		return
	var to: Array = _places(row[0])
	if -1 in to:
		await _end("this galaxy has no find or no merchant: %s" % [to])
		return
	if not await _until(func(): return g.last_seen.get(team, {}).has(to[0]) and g.last_seen.get(team, {}).has(to[1]) and g.finds_now(to[0]).is_empty() and g.shop_now(to[1]) != g.shop_known(team, to[1]), 25.0):
		await _end("no word of the find and the contract that went: finds now %s, known %s, shop now %s, known %s" % [g.finds_now(to[0]), g.finds_known(team, to[0]), g.shop_now(to[1]), g.shop_known(team, to[1])])
		return
	if g.finds_known(team, to[0]).is_empty() or g.shop_known(team, to[1]).size() != 4:
		await _end("the map tells of a find emptied after our ship was gone (%s, shop %s)" % [g.finds_known(team, to[0]), g.shop_known(team, to[1])])
		return
	print("NEST my map still has ", g.finds_known(team, to[0]), " ", g.shop_known(team, to[1]))
	var mine := func():   # this nest's row, [] = gone
		var hit: Array = nests.call().filter(func(n): return n[1] == row[1] and n[0] == row[0])
		return hit[0] if not hit.is_empty() else []
	if not await _until(func(): return not mine.call().is_empty() and Pir.nest_words(mine.call()).ends_with("One guard."), 40.0):
		await _end("a guard died and it says '%s'" % [mine.call()])
		return
	var told := func() -> String:   # the map: as the ship of ours last saw it, whoever raids it since
		var hit: Array = g.nests_known(team, row[0]).filter(func(n): return n[1] == row[1])
		return "gone" if hit.is_empty() else Pir.nest_words(hit[0])
	if told.call() != said:
		await _end("a guard died far away, and my map says '%s'" % told.call())
		return
	if not await _until(func(): return mine.call().is_empty(), 30.0):
		await _end("the nest is dead and it says '%s'" % Pir.nest_words(mine.call()))
		return
	if told.call() != said:
		await _end("the nest died far away, and my map says '%s'" % told.call())
		return
	if not await _until(func(): return arena.economy.drift.items.size() >= 6, 5.0):
		await _end("only %d pieces adrift" % arena.economy.drift.items.size())
		return
	var hold := func() -> Dictionary:
		var s = arena.ships.get(arena.crew.get(me, {}).get("ship", 0))
		return arena.economy.store().store(s.ship_id) if s != null and s.design.name == "Wayfarer" else {}
	if not await _until(func(): return hold.call().size() >= 2, 30.0):
		await _end("I loaded %s" % [hold.call()])
		return
	print("NEST I loaded ", hold.call())
	if told.call() != "gone":   # my ship is there now
		await _end("I am where the nest was, and my map says '%s'" % told.call())
		return
	await _end("")
