extends Node
## LAN guard for the crates at the dock (CrateRun, Economy._crates_run): a friend who
## joined sees the load of ANOTHER ship go ashore, sees it end, and sees none when the
## store is full.
##   host: --host --galaxy --crates-test=host     client: --play --crates-test=client
## tools/crates_lan.sh runs both; the client prints "CRATES CLIENT PASS" or "... FAIL".

var arena: Node
var role := ""
var landed := 0


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--crates-test="):
			role = a.trim_prefix("--crates-test=")
	(_client if role == "client" else _host).call_deferred()


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


func _until(check: Callable, secs: float) -> bool:
	var t := 0.0
	while t < secs:
		if check.call():
			return true
		await _wait(0.1)
		t += 0.1
	return false


func _host() -> void:
	var guest := func() -> Node:
		for peer in arena.crew:
			if peer != 1 and arena.crew[peer].get("seat", "") == "helm":
				return arena.ships.get(arena.crew[peer].ship)
		return null
	if not await _until(func(): return arena.economy != null and guest.call() != null, 120.0):
		return
	var econ: Node = arena.economy
	var team: int = guest.call().team
	var home: Node = econ.yard_of(team)
	var miner: Node = null
	for s in arena.ships.values():
		if s.team == team and s.design.name == EconDefs.START_MINER:
			miner = s
	if miner == null:
		print("CRATES host: no free miner at the dock")
		return
	var there: Vector3 = miner.global_position
	econ.clear_materials(home)
	await _wait(15.0)
	econ.set_materials(miner, {})
	print("CRATES host: load ", econ.store().put(miner, Items.ore("ferrite"), 120.0))
	await _until(func(): return miner.get_meta("dock_brought", {}).is_empty() and miner.has_meta("dock_crates"), 40.0)
	await _wait(12.0)
	print("CRATES host: away at %.1f" % econ.time)
	miner.global_position = there + Vector3(0, 3000, 0)
	await _wait(2.0)
	for k in 20:   # no room for anything
		econ.store().put(home, Items.ore("ferrite"), 1e6)
		econ.store().put(home, "ferrite", 1e6)
	econ.store().put(miner, Items.ore("ferrite"), 120.0)
	miner.global_position = there
	print("CRATES host: the store is full")
	await _wait(60.0)


func _done(ok: bool, what: String) -> void:
	print("CRATES CLIENT %s: %s" % ["PASS" if ok else "FAIL", what])
	get_tree().quit(0 if ok else 1)


func _client() -> void:
	var me := multiplayer.get_unique_id()
	if not await _until(func(): return arena.economy != null and arena.crew.has(me) and not arena.economy.view.snap.is_empty(), 90.0):
		_done(false, "never got into the match")
		return
	var view: Node = arena.economy.view
	if not await _until(func(): return not view.crates.is_empty(), 60.0):
		_done(false, "a friend's ship unloads and no crates run")
		return
	var id: int = view.crates.keys()[0]
	var run = view.crates[id]
	var mine: int = int(arena.crew[me].ship)
	var v: Dictionary = PhenomenaArt.main_view(run) if run != null else {}
	print("CRATES eye ", v.get("cam").global_position.distance_to(run.base.global_position) if v.get("cam") else -1.0, " my ship ", arena.ships[int(arena.crew[me].ship)].global_position.distance_to(run.base.global_position) if arena.ships.has(int(arena.crew[me].ship)) else -1.0, " seat ", arena.crew[me].seat, " under way ", run._under_way.size())
	if run != null:
		run.landed.connect(func(_at: Vector3) -> void: landed += 1)
	if id == mine:
		_done(false, "it is my own ship")
		return
	if not await _until(func(): return view.crates.is_empty(), 40.0):
		_done(false, "the hold is empty and the crates go on")
		return
	if run != null and not await _until(func(): return landed > 0, 30.0):
		_done(false, "crates run and none lands")
		return
	var n: int = view.crates_seen
	await _wait(18.0)
	_done(view.crates_seen == n and n == 1, "%d run of a friend's ship, %d crates landed, runs with a full store: %d" % [n, landed, view.crates_seen - n])
