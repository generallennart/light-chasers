extends Node
## A bot team buys an antimatter warhead (vision 24 Dec): not before minute 20,
## only from a nearly full store; the ship goes to its dock, waits there until it
## is loaded, and fires only at a ship that can stop it and is not the last one its
## team flies. In a galaxy match between bots:
##   godot --headless --fixed-fps 20 --path . -- --offline --galaxy --spectate --bots=1 --pirates=0 --seed=3 --bots-warhead-test

var arena: Node
var bad := []


func _ready() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print("bots warhead: ", "ok   " if ok else "FAIL ", what)
	if not ok:
		bad.append(what)


func _until(check: Callable, secs: float) -> bool:
	var t0: float = arena._time
	while arena._time - t0 < secs:
		if check.call():
			return true
		await get_tree().physics_frame
	return false


func _run() -> void:
	await get_tree().create_timer(2.0).timeout
	var econ: Node = arena.economy
	var rules: Node = arena.match_rules
	Net.settings["bot_raid_value"] = 10000.0   # its one frigate is nearly a raid, and then a corvette comes before a warhead
	econ.team_bots_on = false
	econ.prints.clear()
	for id in arena.ships.keys():
		var o = arena.ships[id]
		if not econ.is_base(o):
			arena.ships.erase(id)
			o.queue_free()
	var home: Node = rules.home_base(0)
	var sys: int = arena.galaxy.ship_system(home)
	var put := func(team: int, design: String, at: Vector3) -> Node:
		return arena.ships[arena.spawn_ship_at(team, design, DesignLib.get_design(design), at, 0.0, sys)]
	var fill := func(share: float) -> void:
		var room: int = econ.store().squares_total(home)
		econ.store().store(home.ship_id).clear()
		econ.set_materials(home, {"ferrite": room * share * 0.6 * Items.per_square("ferrite"), "volatiles": room * share * 0.4 * Items.per_square("volatiles")})
	var s: Node = put.call(0, "Watchtower", home.global_position + Vector3(0, 0, home.radius + 500.0))
	var gun: int = s.types.find(Warhead.LAUNCHER)
	var tried := func() -> bool:
		econ.prints.clear()
		TeamBot._think_warhead(econ, 0)
		return TeamBot.loads_warhead(econ, s)
	fill.call(0.95)
	print("bots warhead: store %d %% full, %s" % [roundi(TeamBot.store_share(econ, 0) * 100.0), econ.team_refined(0)])
	econ.time = 19.0 * 60.0
	_check(not tried.call(), "none before minute 20")
	econ.time = 21.0 * 60.0
	fill.call(0.6)
	_check(not tried.call(), "none from a store that is 60 % full")
	fill.call(0.95)
	_check(tried.call() and econ.war.orders.is_empty(), "minute 21, a full store: the ship is told to dock, nothing is paid yet")
	# A store of Ferrite alone is full and pays for none: it trades for the rest.
	econ.get_meta("bot_war").clear()
	var room: int = econ.store().squares_total(home)
	econ.store().store(home.ship_id).clear()
	econ.set_materials(home, {"ferrite": room * 0.95 * Items.per_square("ferrite"), "volatiles": 0.0})
	econ.get_meta("team_bot_trade", {}).clear()
	var had_v: float = econ.team_refined(0).get("volatiles", 0.0)
	_check(tried.call() and econ.team_refined(0).get("volatiles", 0.0) > had_v, "a store full of Ferrite: it trades for the Volatiles it lacks (%s)" % [econ.team_refined(0)])
	fill.call(0.95)
	rules._bot_state.erase(s.ship_id)
	_check(rules._bot_decide(s).goal == "load", "it goes to its dock (%s)" % rules._bot_decide(s).goal)
	var buy := func() -> bool:   # the whole thinking: the money must last until it is there
		if Engine.get_physics_frames() % 100 == 0:
			TeamBot._think(econ, 0)
		return econ.war.orders.has(0)
	var paid: bool = await _until(buy, 200.0)
	print("bots warhead: %d m from home, goal %s, docked %s" % [int(s.global_position.distance_to(home.global_position)), rules._bot_decide(s).get("goal", "?"), econ.docked_base(s) != null])
	_check(paid and econ.docked_base(s) != null, "it docks and buys")
	var got: bool = await _until(func(): return Warhead.loaded(s, gun), 90.0)
	_check(got and econ.war.sold.has(0), "it waits until the warhead is in the launcher")
	# Whom it fires at.
	var there: Vector3 = home.global_position + Vector3(0, 9000, 0)
	var foe: Node = put.call(1, "Vanguard", there)
	s.global_position = there + Vector3(0, 0, 450)
	await get_tree().physics_frame
	_check(not Warhead.bot_wants(s, foe, arena), "not at the only ship its team flies")
	var mate: Node = put.call(1, "Dart", there + Vector3(0, 30000, 0))
	_check(Warhead.bot_wants(s, foe, arena), "at a frigate with a shield and a mate")
	var were: Array = Array(foe.hp)
	for i in foe.types.size():
		if Defs.family(foe.types[i]) in ["shield", "pd"]:
			foe.hp[i] = 0.0
	var had: float = foe.shield_hp
	foe.shield_hp = 0.0
	_check(not Warhead.bot_wants(s, foe, arena), "not at a ship without a shield and without point defence")
	for i in were.size():
		foe.hp[i] = were[i]
	foe.shield_hp = had
	# The fight against one without a tractor: a Vanguard's pulls the launcher in
	# under the least distance, a fair answer to it.
	arena.ships.erase(foe.ship_id)
	foe.queue_free()
	foe = put.call(1, "Redoubt", s.global_position - Vector3(0, 0, 500))
	if "--bots-warhead-talk" in OS.get_cmdline_user_args():
		var talk := func() -> void:
			while is_instance_valid(s) and s.alive and foe.alive:
				print("bots warhead:    %d m, foe shield %d, wants %s, armed %s, doors %s, cool %.1f, seat %s, on %s" % [int(s.global_position.distance_to(foe.global_position)), int(foe.shield_hp), Warhead.bot_wants(s, foe, arena), Warhead.armed(s, gun), s.doors_part, s.cooldown[gun], s.seat_of[gun], s.is_online(gun)])
				await get_tree().create_timer(2.0).timeout
		talk.call()
	var away: bool = await _until(func(): return s.has_meta("war_away"), 60.0)
	_check(away and mate.alive, "it fires in the fight that follows")
	print("BOTS WARHEAD TEST ", "PASSED" if bad.is_empty() else "FAILED: %s" % [bad])
	get_tree().quit(0 if bad.is_empty() else 1)
