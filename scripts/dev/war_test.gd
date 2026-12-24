extends Node
## LAN guard for the antimatter warhead's sale (warhead_dock.gd): a player who
## joined buys one at the dock, sees price, time and the loaded launcher, and
## switches to it.
##   host:   --host --galaxy --fabricator --warhead --war-test=host
##   client: --play --war-test=client      (needs no switch of its own)
## tools/war_lan.sh runs both; the client prints "WAR CLIENT PASS" or "... FAIL".

var arena: Node


func _ready() -> void:
	if "--war-test=client" in OS.get_cmdline_user_args():
		_client.call_deferred()
	else:
		_host.call_deferred()


## Waits until check() holds, at most `secs`.
func _until(check: Callable, secs: float) -> bool:
	var t := 0.0
	while t < secs:
		if check.call():
			return true
		await get_tree().create_timer(0.25, true, false, true).timeout
		t += 0.25
	return false


func _host() -> void:
	var guest := func() -> int:
		for peer in arena.crew:
			if peer != 1 and arena.crew[peer].get("seat", "") == "helm":
				return peer
		return 0
	if not await _until(func(): return arena.economy != null and guest.call() != 0, 120.0):
		return
	var peer: int = guest.call()
	var econ: Node = arena.economy
	var home: Node = econ.yard_of(arena.crew[peer].team)
	econ.set_materials(home, {"ferrite": 900.0, "volatiles": 300.0})
	var at: Vector3 = home.global_position + home.global_basis.x * (home.radius + 60.0)
	var s: Node = arena.ships[arena.spawn_design(home.team, "Watchtower", at, 0.0, 0, {}, econ.sys_of(home))]
	arena._put_in_seat(peer, s.ship_id, s.seat_of[s.types.find(Warhead.LAUNCHER)])
	arena._sync_crew.rpc(arena.crew)
	if await _until(func(): return econ.war.orders.has(s.team), 60.0):
		await get_tree().create_timer(3.0).timeout
		econ.war.orders[s.team].left = 1.0   # nobody waits a minute here


func _done(ok: bool, what: String) -> void:
	print("WAR CLIENT %s: %s" % ["PASS" if ok else "FAIL", what])
	get_tree().quit(0 if ok else 1)


func _client() -> void:
	var me := multiplayer.get_unique_id()
	var gun := func() -> Array:
		var c: Dictionary = arena.crew.get(me, {})
		var s = arena.ships.get(c.get("ship", 0))
		var i: int = s.types.find(Warhead.LAUNCHER) if s != null else -1
		return [s, i] if i >= 0 and str(c.get("seat", "")) == s.seat_of[i] else []
	var said := func() -> String:
		var g: Array = gun.call()
		if g.is_empty():
			return ""
		var all: Array = WarheadDock.lines(g[0], g[0].seat_of[g[1]], arena.economy.view.snap.get("war", {}), arena.economy.team_refined(g[0].team))
		return "" if all.is_empty() else str(all[0][0])
	if not await _until(func(): return not gun.call().is_empty() and arena.economy != null, 120.0):
		return _done(false, "never sat at a large launcher")
	if not await _until(func(): return said.call() == Keybinds.fmt("[{shells}] buy ANTIMATTER WARHEAD"), 20.0):
		return _done(false, "docked with 1,500 in the store, and the gunner reads '%s'" % said.call())
	arena.switch_shells.rpc_id(1)
	if not await _until(func(): return "stay docked" in said.call(), 10.0):
		return _done(false, "bought, and the gunner reads '%s'" % said.call())
	print("WAR client: ", said.call())
	var g: Array = gun.call()
	if not await _until(func(): return Warhead.loaded(g[0], g[1]), 20.0):
		return _done(false, "a minute docked and nothing in the launcher")
	var calm: bool = not Warhead.armed(g[0], g[1])
	arena.switch_shells.rpc_id(1)
	var on: bool = await _until(func(): return Warhead.armed(g[0], g[1]), 10.0)
	_done(calm and on and said.call() == "", "bought, loaded, %s; tile %s" % ["switched to by hand" if on else "never switched", Warhead.tile_word(g[0], g[1])])
