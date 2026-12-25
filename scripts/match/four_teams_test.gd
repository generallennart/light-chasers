extends Node
## --four-teams-test --teams=4: what one team can do, teams 3 and 4 can do too.
## Every match of ours was played by two teams until 25 Dec 2026, and the ships
## teams 3 and 4 printed never came out. One look at each thing: ships at the
## start, printing, docking, mending, selling, waking up, the own Core brought
## home, and an enemy Core carried into the vault until it breaks.

var rules: Node
var arena: Node
var econ: Node
var bad: Array = []


func run(the_rules: Node) -> void:
	rules = the_rules
	arena = rules.arena
	Engine.physics_ticks_per_second = 20
	Engine.max_physics_steps_per_frame = 1
	Net.settings["galaxy_bots"] = false
	await _wait(6.0)
	econ = arena.economy
	if rules.teams != 4 or econ == null:
		_check(false, 0, "a match of four teams with economy (%d)" % rules.teams)
		return _end()
	for t in 4:
		if rules.home_base(t) == null:
			_check(false, t, "an Outpost")
			continue
		await _team(t)
	# The four Outposts are in four places, each with its own Core.
	for t in 4:
		for o in t:
			var a: Node = rules.home_base(t)
			var b: Node = rules.home_base(o)
			_check(not arena.same_system(a, b) or a.global_position.distance_to(b.global_position) > 3000.0, t, "an Outpost of its own, not beside team %d's" % (o + 1))
	# Team 3 steals from team 4, then team 4 takes its Core back; then team 1's
	# Core breaks in the vault of team 4.
	await _steal(2, 3)
	await _back_home(3)
	await _steal(3, 0)
	rules.cores[0].countdown = 0.2
	await _wait(1.0)
	_check(rules.out.has(0) and rules.winner == -2, 3, "breaks the Core in its vault, three teams play on (out %s, winner %d)" % [rules.out, rules.winner])
	_end()


func _team(t: int) -> void:
	var b: Node = rules.home_base(t)
	var sys: int = rules.galaxy.ship_system(b)
	_check(arena.ships.values().any(func(s): return s.team == t and not rules.is_base(s) and s.alive), t, "a ship at the start")
	_check(rules.cores[t].state == "home" and int(rules.cores[t].base) == b.ship_id, t, "its Core in its vault")
	# Print.
	econ.set_materials(b, {"ferrite": 900.0, "volatiles": 300.0, "lumen": 100.0, "biomass": 100.0})
	var had: Array = arena.ships.keys()
	_check(econ.order_print(t, "Dart"), t, "orders a Dart")
	for j in econ.prints:
		if j.team == t:
			j.left = minf(j.left, 1.0)
	var new = null
	for _i in 120:
		await _wait(1.0)
		for id in arena.ships:
			if not id in had and arena.ships[id].team == t and not rules.is_base(arena.ships[id]):
				new = arena.ships[id]
		if new != null:
			break
	_check(new != null and arena.same_system(new, b), t, "its printed ship comes out at its Outpost")
	# Dock: cargo out, a hurt part mended.
	var s: Node = _put(t, "Prospector", b.global_position - b.global_basis.z * (b.radius + 60.0), sys)
	econ.set_materials(s, {}, {"ferrite": 40.0})
	var part := -1
	for i in s.types.size():
		if Defs.family(s.types[i]) == "hull" or part < 0:
			part = i
	s.hp[part] = s.max_hp[part] * 0.5
	var scrap: float = econ.store().count(s, "ferrite_ore")
	await _wait(25.0)
	_check(scrap > 0.0 and econ.store().count(s, "ferrite_ore") < scrap * 0.5, t, "unloads at its dock (%.0f of %.0f left)" % [econ.store().count(s, "ferrite_ore"), scrap])
	_check(s.hp[part] > s.max_hp[part] * 0.6, t, "is mended at its dock (%.0f %%)" % (100.0 * s.hp[part] / s.max_hp[part]))
	# Sell at an Exchange.
	if econ.merchants.stations.is_empty():
		print("[four] this map has no Exchange: selling not looked at (try another --seed)")
	else:
		var st: Dictionary = econ.merchants.stations[0]
		var trader: Node = _put(t, "Prospector", st.pos + Vector3(60, 0, 0), int(st.sys))
		econ.set_materials(trader, {"ferrite": 20.0})
		var purse: float = econ.merchants.team_scrip(t)
		_check(econ.merchants.sell(trader, "ferrite", 20.0) > 0.0 and econ.merchants.team_scrip(t) > purse, t, "sells at the Exchange")
		_gone(trader)
	# Wake up at home.
	var peer := 770 + t
	arena.crew[peer] = {"team": t, "ship": 0, "seat": "", "walk": 0, "hp": 0.0, "dead": 0.3, "carry": 0, "item": {}}
	var woke := false
	for _i in 40:
		await _wait(1.0)
		var on = arena.ships.get(maxi(int(arena.crew[peer].get("walk", 0)), int(arena.crew[peer].get("ship", 0))))
		if on != null and on.team == t and float(arena.crew[peer].get("dead", 0.0)) <= 0.0:
			woke = true
			break
	_check(woke, t, "its dead wake up again: %s" % arena.crew[peer])
	arena.crew.erase(peer)
	_gone(s)
	print("[four] team %d looked at" % (t + 1))


## A ship of `by` carries the Core of `of` into its vault.
func _steal(by: int, of: int) -> void:
	var b: Node = rules.home_base(by)
	var s: Node = _put(by, "Dart", b.global_position + b.global_basis.z * (b.radius + 900.0), rules.galaxy.ship_system(b))
	_loose(of, s)
	await _wait(1.0)
	_check(rules.cores[of].state == "carried" and int(rules.cores[of].carrier) == s.ship_id, by, "picks up the Core of team %d (%s)" % [of + 1, rules.cores[of].state])
	arena.ships[s.ship_id].global_position = b.global_position + b.global_basis.z * (b.radius + 20.0)
	await _wait(1.0)
	_check(rules.cores[of].state == "captured" and int(rules.cores[of].holder) == by, by, "sets the Core of team %d into its vault (%s)" % [of + 1, rules.cores[of].state])
	_gone(s)


func _back_home(t: int) -> void:
	var b: Node = rules.home_base(t)
	var s: Node = _put(t, "Dart", b.global_position + b.global_basis.z * (b.radius + 900.0), rules.galaxy.ship_system(b))
	_loose(t, s)
	await _wait(1.0)
	s.global_position = b.global_position + b.global_basis.z * (b.radius + 20.0)
	await _wait(1.0)
	_check(rules.cores[t].state == "home" and int(rules.cores[t].base) == b.ship_id and int(rules.cores[t].holder) == -1, t, "brings its Core home (%s)" % rules.cores[t].state)
	_gone(s)


func _loose(t: int, at: Node) -> void:
	rules.cores[t].merge({"state": "dropped", "pos": at.global_position, "sys": rules.galaxy.ship_system(at), "carrier": 0, "base": 0}, true)


func _put(t: int, design: String, at: Vector3, sys: int) -> Node:
	return arena.ships[arena.spawn_ship_at(t, design, DesignLib.get_design(design), at, 0.0, sys)]


func _gone(s: Node) -> void:
	if is_instance_valid(s):
		arena.ships.erase(s.ship_id)
		s.queue_free()


func _wait(secs: float) -> void:
	var t0: float = rules.clock
	while rules.clock - t0 < secs and rules.winner == -2:
		await get_tree().physics_frame


func _check(ok: bool, t: int, what: String) -> void:
	if not ok:
		bad.append("team %d: %s" % [t + 1, what])
		print("[four] NOT team %d: %s" % [t + 1, what])


func _end() -> void:
	print("FOUR TEAMS TEST %s" % ("PASSED" if bad.is_empty() else "FAILED: " + "; ".join(bad)))
	get_tree().quit(0 if bad.is_empty() else 1)
