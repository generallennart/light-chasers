extends Node
## --survey-test: guard for the deep survey (deep_survey.gd, specs/deep-survey.md).
## Unlock rules A/B/C and that the clock alone never opens it, notice at once,
## result after the charge in game time, staged areas, rising price, cooldown,
## expiry, a Core on a sun-hugger left alone, bot teams buying and hunting.

var rules: Node
var arena: Node
var galaxy: Node
var sv: DeepSurvey
var _failed := false


func _fail(why: String) -> void:
	if not _failed:
		print("SURVEY TEST FAILED: ", why)
		get_tree().quit(1)
	_failed = true


## Waits in game time.
func _wait(secs: float) -> void:
	var until := Defs.game_time() + secs
	while Defs.game_time() < until:
		await get_tree().physics_frame


func _kill(s: Node) -> void:
	s.alive = false
	s.destroyed.emit(s)


func _ships(t: int) -> Array:
	return arena.ships.values().filter(func(s): return s.alive and s.team == t and not MatchRules.is_base(s) and not s.stowed)


func _spawn(t: int, design: String, sys: int, local: Vector3) -> Node:
	return arena.ships[arena.spawn_ship_at(t, design, DesignLib.get_design(design), galaxy.to_world(sys, local), 0.0, sys)]


## Buys and follows one survey of team 1 by team 0 to its result.
func _survey(st: int, price: float) -> Dictionary:
	var name := "stage %d" % st
	sv.spent[0] = int(galaxy.survey_data[0])   # no Survey Data: the whole price in Scrip
	var merch = arena.economy.merchants
	merch.scrip[0] = 10000.0
	var why := sv.buy(0, 1)
	if why != "":
		_fail("%s: refused: %s" % [name, why])
		return {}
	if absf(10000.0 - merch.team_scrip(0) - price) > 0.5:
		_fail("%s cost %.0f Scrip, not %.0f" % [name, 10000.0 - merch.team_scrip(0), price])
		return {}
	var warned: Array = sv.lines_for(1)
	if warned.is_empty() or not str(warned[0][0]).contains("IS SEARCHING FOR YOU"):
		_fail("%s: the target is not told at once" % name)
		return {}
	if sv.buy(0, 1) == "":
		_fail("%s: a second survey went out during the first" % name)
		return {}
	var t0: float = rules.clock
	while sv.results.is_empty():
		if rules.clock - t0 > DeepSurvey.CHARGE + 2.0:
			_fail("%s: no result %.1f s after the buy" % [name, rules.clock - t0])
			return {}
		await get_tree().physics_frame
	var took: float = rules.clock - t0
	if took < DeepSurvey.CHARGE - 0.1:
		_fail("%s: the result came after %.1f s, before the charge ended" % [name, took])
		return {}
	var res: Dictionary = sv.results[0]
	for s in _ships(1):
		var found := false
		for a in res.areas:
			var d: float = galaxy.local_of(s.global_position).distance_to(a.c)
			if int(a.n) == 0 or int(a.sys) != galaxy.ship_system(s):
				continue
			if st == 3:
				found = found or s.ship_id in res.ids
			else:
				var R: float = GalaxyGen.radius_of(galaxy.system(int(a.sys)))
				if absf(float(a.r) - R * DeepSurvey.AREA[st - 1]) > 1.0:
					_fail("%s: area radius %.0f m in a system of %.0f m" % [name, a.r, R])
					return {}
				if d <= float(a.r) and d < float(a.r) * 0.1:
					_fail("%s: %s sits at the middle of its area" % [name, s.display_name()])
					return {}
				found = found or d <= float(a.r)
		if not found:
			_fail("%s: %s is in no area" % [name, s.display_name()])
			return {}
	if sv.seen_by(0).is_empty() or sv.seen_by(1).is_empty():
		_fail("%s: both teams must see the areas" % name)
		return {}
	await _wait(1.5)
	var exact: Dictionary = sv.exact_for(0)
	if (st == 3) != (not exact.is_empty()) or not sv.exact_for(1).is_empty():
		_fail("%s: exact markers for the buyer: %d" % [name, exact.size()])
		return {}
	print("survey: %s ok: %.0f Scrip, told at once, result after %.1f s, %d areas" % [name, price, took, res.areas.size()])
	return res


## The result's end and the cooldown, brought forward so the test stays short:
## the set times are checked, then the last seconds are waited out.
func _cooled(st: int) -> bool:
	var show: float = DeepSurvey.SHOW_EXACT if st == 3 else DeepSurvey.SHOW
	var left: float = float(sv.results[0].until) - rules.clock
	if absf(left + 1.5 - show) > 1.5:
		_fail("stage %d: the result is up for %.0f s, not %.0f" % [st, left + 1.5, show])
		return false
	sv.results[0].until = rules.clock + 2.0
	await _wait(3.0)
	if not sv.results.is_empty():
		_fail("stage %d: the result did not expire" % st)
		return false
	if sv.buy(0, 1) == "":
		_fail("stage %d: no cooldown" % st)
		return false
	var wait: float = float(sv.ready_at[0]) - rules.clock + DeepSurvey.CHARGE + 4.5
	if absf(wait - DeepSurvey.COOLDOWN) > 3.0:
		_fail("stage %d: cooldown %.0f s" % [st, wait])
		return false
	sv.ready_at[0] = rules.clock + 1.0
	await _wait(2.0)
	return true


func _data_checks() -> String:
	var keep := [sv.uses.duplicate(), sv.spent.duplicate(), sv.ready_at.duplicate(), int(galaxy.survey_data[0]), sv.charges.duplicate(), sv.bought.duplicate()]
	var merch = arena.economy.merchants
	var out := ""
	galaxy.survey_data[0] = 440
	sv.spent[0] = 0
	sv.uses[DeepSurvey.key(0, 1)] = 0
	# found 440: 200 of 400, then the 240 left of 600, then nothing of 1,000
	for want in [[200, 200.0, "400 · 200 from Survey Data, 200 Scrip"], [240, 360.0, "600 · 240 from Survey Data, 360 Scrip"], [0, 1000.0, "%s Scrip" % Items.num(1000.0)]]:
		sv.ready_at.erase(0)
		sv.charges.clear()
		merch.scrip[0] = want[1] - 1.0
		if sv.shut_why(0, 1) != "scrip" or not sv.shut_word(0, 1).contains("%d SCRIP" % int(want[1])):
			out = "1 Scrip short, but the button says '%s'" % sv.shut_word(0, 1)
		merch.scrip[0] = want[1]
		var words: String = sv.price_words(0, 1)
		if words != want[2]:
			out = "the price reads '%s', not '%s'" % [words, want[2]]
		var had: int = sv.data_left(0)
		var no := sv.buy(0, 1)
		if no != "" or had - sv.data_left(0) != want[0] or absf(merch.team_scrip(0)) > 0.5:
			out = "a survey for %s took %d Survey Data, %d Scrip left: %s" % [want[2], had - sv.data_left(0), int(merch.team_scrip(0)), no]
		if out != "":
			break
	if out == "" and int(galaxy.survey_data[0]) != 440:
		out = "paying took Survey Data off the end table: %d" % galaxy.survey_data[0]
	# A friend's PC gets its own team's number, and no other's.
	var there := DeepSurvey.new()
	there.galaxy = galaxy
	there.apply(sv.snapshot(0))
	if out == "" and there.data_left(0) != 0:
		out = "a friend's PC shows %d Survey Data left, not 0" % there.data_left(0)
	if out == "" and sv.snapshot(1).spent.has(0):
		out = "the enemy is told what Survey Data paid"
	there.free()
	sv.uses = keep[0]
	sv.spent = keep[1]
	sv.ready_at = keep[2]
	galaxy.survey_data[0] = keep[3]
	sv.charges = keep[4]
	sv.bought = keep[5]
	return out


func run(r: Node) -> void:
	rules = r
	arena = r.arena
	galaxy = r.galaxy
	sv = r.survey
	var set: Dictionary = Net.settings
	set.galaxy_bots = false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--survey-shots="):
			await _shots(a.trim_prefix("--survey-shots="))
			return
	await _wait(3.0)
	if arena.economy == null or arena.economy.merchants == null:
		return _fail("no economy in this match")
	arena.economy.merchants.scrip[0] = 10000.0
	if sv.rule(0, 1) != "" or sv.buy(0, 1) == "" or arena.economy.merchants.team_scrip(0) != 10000.0:
		return _fail("open at the start of the match")
	if not sv.card_line(0, 1).begins_with("Ready once"):
		return _fail("the shut card does not say when it opens")

	# --- C: late AND no fight AND no contact; never the clock alone ---
	var far := -1
	for sy in galaxy.data.systems:
		if sy.homes.is_empty() and not galaxy.no_entry(sy.id) and not sy.has("tangle"):
			far = sy.id
	if far < 0:
		return _fail("no neutral system in this galaxy")
	var spot := Vector3(GalaxyGen.inner_orbit(galaxy.system(far)) * 1.6, 0, 0)
	var them := _spawn(1, "Dart", far, spot)
	set.survey_hide_after = 0.0
	set.survey_hide_minutes = 0.1
	for k in 10:
		ShipSystems.mark_foe_hit(them, 0)
		await _wait(1.0)
	if sv.rule(0, 1) != "":
		return _fail("rule %s opened while the teams fight" % sv.rule(0, 1))
	var us := _spawn(0, "Dart", far, spot + Vector3(400, 0, 0))
	await _wait(9.0)
	if not them.ship_id in galaxy.contacts.get(0, []):
		return _fail("setup: the two Darts do not sense each other")
	if sv.rule(0, 1) != "":
		return _fail("rule %s opened with the target in sensor contact" % sv.rule(0, 1))
	_kill(us)
	await _wait(9.0)
	if sv.rule(0, 1) != "C":
		return _fail("gone to ground, but the rule is '%s'" % sv.rule(0, 1))
	set.survey_hide_after = 40.0
	if sv.rule(0, 1) != "":
		return _fail("rule C before minute 40")
	set.erase("survey_hide_after")
	set.erase("survey_hide_minutes")
	print("survey: C ok: shut in a fight, shut in contact, shut before minute 40, open when gone to ground")

	# --- B: down to the last ships ---
	var big := [_spawn(1, "Vanguard", far, spot + Vector3(0, 0, 3000)), _spawn(1, "Vanguard", far, spot + Vector3(0, 0, -3000))]
	await _wait(1.5)
	if sv.rule(0, 1) != "":
		return _fail("open against a full fleet")
	for s in big:
		_kill(s)
	for s in _ships(1):
		if s != them:
			_kill(s)
	await _wait(1.5)
	if sv.rule(0, 1) != "B":
		return _fail("one Dart left of a fleet, but the rule is '%s' (%d ships)" % [sv.rule(0, 1), _ships(1).size()])
	print("survey: B ok: shut against a fleet, open on its last ship")

	# --- the three stages ---
	for st in [1, 2, 3]:
		var res := await _survey(st, DeepSurvey.PRICES[st - 1])
		if _failed:
			return
		if not res.areas.any(func(a): return a.core and int(a.sys) == galaxy.ship_system(rules.home_base(1))):
			return _fail("stage %d: the vaulted Core has no area" % st)
		if not await _cooled(st):
			return
	print("survey: stages, expiry and cooldown ok")
	# Exact again: half the last price each time, down to the first one's.
	var had: int = sv.uses[DeepSurvey.key(0, 1)]
	var prices := []
	for n in range(2, 7):
		sv.uses[DeepSurvey.key(0, 1)] = n
		prices.append(sv.price(0, 1))
	sv.uses[DeepSurvey.key(0, 1)] = had
	if prices != [1000.0, 500.0, 400.0, 400.0, 400.0]:
		return _fail("the exact surveys cost %s" % str(prices))

	# --- Survey Data pays first, never more than half, and stays on the end table ---
	var why_data := _data_checks()
	if why_data != "":
		return _fail(why_data)
	print("survey: Survey Data pays its part, both parts said, the end table unchanged")

	# --- a Core on a sun-hugger is pointed at, never moved ---
	var plain := -1
	for sy in galaxy.data.systems:
		var ls: Array = galaxy.phenomena.stars(sy)
		if ls.size() == 1 and ls[0][1].kind == "star" and SystemTypes.T[sy.type].effects.is_empty():
			plain = sy.id
	if plain >= 0:
		var hug := {"done": false, "res": []}
		var go := func():
			hug.res = await rules._core_hug(1, plain, 40.0, 1)
			hug.done = true
		go.call()
		await _wait(5.0)
		sv.ready_at.erase(0)
		if rules.cores[1].state != "carried":
			return _fail("setup: the hugger does not carry the Core (%s)" % rules.cores[1].state)
		if rules._core_leak(0, 1) != "":
			return _fail("before the survey the hidden Core leaks: %s" % rules._core_leak(0, 1))
		var hr := await _survey(3, sv.price(0, 1))
		if _failed:
			return
		if not hr.areas.any(func(a): return a.core and int(a.sys) == plain):
			return _fail("the survey misses a Core hidden on a sun-hugger")
		if rules.cores_for(0)[1].state != "carried" or rules._state(0).cores[1].state != "carried":
			return _fail("a third survey does not show the hidden Core")
		if rules._state(1).survey.results[0].has("exact"):
			return _fail("the found team is sent the buyer's exact list")
		sv.results.clear()
		if rules._core_leak(0, 1) != "":
			return _fail("after the survey the Core stays visible: %s" % rules._core_leak(0, 1))
		var limit := Defs.game_time() + 60.0
		while not hug.done and Defs.game_time() < limit:
			await get_tree().physics_frame
		if not hug.done or str(hug.res[0]) != "":
			return _fail("the hugger's Core was disturbed: %s" % str(hug.res))
		print("survey: sun-hugger ok: Core pointed at, not moved")
	else:
		print("survey: (no plain star here, hugger skipped)")

	# --- A: no Outpost left ---
	for s in _ships(1):
		if s != them:
			_kill(s)
	_kill(rules.home_base(1))
	rules.cores[1].state = "broken"   # no loose Core for the bots to fetch below
	await _wait(1.5)
	if sv.rule(0, 1) != "A":
		return _fail("no Outpost, but the rule is '%s'" % sv.rule(0, 1))
	print("survey: A ok")

	# --- bot teams ---
	sv.uses.clear()
	sv.ready_at.clear()
	sv.results.clear()
	# Too little Scrip and nothing to sell: no survey.
	var econ = arena.economy
	var base0: Node = rules.home_base(0)
	econ.prints.clear()
	econ.set_materials(base0, {})
	econ.merchants.scrip[0] = DeepSurvey.PRICES[0] - 100.0
	galaxy.survey_data[0] = 0
	var hunter := _spawn(0, "Vanguard", far, spot + Vector3(0, 0, -9000))
	them.global_position = galaxy.to_world(far, spot + Vector3(0, 0, 9000))
	set.galaxy_bots = true
	await _wait(3.0)
	if not sv.bought.is_empty() and float(sv.bought[-1][0]) * 60.0 > rules.clock - 3.0:
		return _fail("a bot team bought with too little Scrip")
	# Cargo in the store: the team sells it and pays the survey itself (a team
	# with 840 in store never bought one in 25 minutes, soak 23 Dec).
	_spawn(0, "Needle", galaxy.ship_system(base0), galaxy.local_of(base0.global_position) + Vector3(0, 0, 500))
	econ.prints.clear()
	econ.set_materials(base0, {"ferrite": 900.0})
	var t0: float = rules.clock
	while sv.charges.is_empty() and rules.clock - t0 < 100.0:   # with the Exchange some jumps away one sale is not enough, the next comes 30 s later
		await _wait(0.5)
		econ.prints = econ.prints.filter(func(j): return j.team != 0)
	if sv.charges.is_empty():
		return _fail("a bot team with 900 Ferrite pays for no survey: %s, %d Scrip, it says '%s'" % [sv.card_line(0, 1), int(econ.merchants.team_scrip(0)), econ.get_meta("team_bot_note", {}).get(0, "")])
	print("survey: a bot team sold cargo and bought after %.0f s" % (rules.clock - t0))
	arena.economy.merchants.scrip[0] = 0.0
	await _wait(DeepSurvey.CHARGE + 4.0)
	var hg: Dictionary = sv.bot_goal(hunter)
	if hg.get("goal", "") != "survey_hunt":
		return _fail("the bot hunter has no hunt goal (%s)" % str(hg))
	if not sv.evade.has(them.ship_id):
		return _fail("the found bot with no Core and no base stays put")
	var area: Dictionary = sv.results[0].areas[0]
	if galaxy.local_of(sv.evade[them.ship_id].dest).distance_to(area.c) <= float(area.r):
		return _fail("the found bot moves to a place inside the area")
	var goal := str(rules._bot_state.get(hunter.ship_id, {}).get("goal", ""))
	if not goal in ["survey_hunt", "hunt"]:
		return _fail("the hunter flies '%s'" % goal)
	for sight in [300.0, 450.0, 600.0, 3000.0]:
		if DeepSurvey.reach_for(sight) > sight * 0.6:
			return _fail("a hunter ticks a place off from %.0f m where it sees %.0f m" % [DeepSurvey.reach_for(sight), sight])
	# A team in hiding ran at the warning, with everything it has.
	if not bool(sv.evade[them.ship_id].get("core", false)):
		return _fail("the team in hiding waited for the result before it ran")
	# The hunters wait near, spread out, also while the paid survey charges.
	sv.leads.clear()
	econ.merchants.scrip[0] = 0.0
	sv.charges.append({"by": 0, "on": 1, "ends": rules.clock + 99.0, "stage": 3})
	var w: Dictionary = sv.bot_goal(hunter)
	if w.get("goal", "") != "survey_wait" or int(w.sys) != int(sv.near[0].sys):
		return _fail("the hunter leaves while the exact survey charges (%s)" % str(w))
	sv.charges.clear()
	# Third use: a landed exact fix starts no new run.
	sv.evade.clear()
	sv.results.clear()
	sv._land({"by": 0, "on": 1, "ends": 0.0, "stage": 3})
	if not sv.evade.is_empty():
		return _fail("bots run from an exact fix")
	print("survey: bots ok: sell cargo for it, hunt the area, found stragglers move out, hunters stay while it charges")
	print("SURVEY TEST PASSED")
	get_tree().quit(0)


# --- --survey-shots=PREFIX: stills for review (xvfb, a player in team 0) -----------

func _shot(path: String) -> void:
	await get_tree().create_timer(0.8).timeout
	get_viewport().get_texture().get_image().save_png(path + ".png")
	print("survey shot: ", path)


func _shots(prefix: String) -> void:
	await get_tree().create_timer(8.0).timeout
	var hud = rules._hud
	var yard: Control = _find_yard(get_tree().root)
	if yard == null:
		return _fail("no yard panel")
	var home: Node = rules.home_base(1)
	var sys: int = galaxy.ship_system(home)
	var me = arena.ships.get(arena.crew[1].ship) if arena.crew.has(1) else null
	if "--survey-found" in OS.get_cmdline_user_args():
		await _shots_found(prefix, hud, me)
		return
	yard.open()
	yard.category = yard.SURVEY
	arena.economy.merchants.scrip[0] = 150.0
	await _shot(prefix + "_yard_shut")
	for s in _ships(1).slice(1):
		_kill(s)
	sv.peak[1] = 1.0e6
	await _wait(1.5)
	await _shot(prefix + "_yard_short")
	arena.economy.merchants.scrip[0] = 9000.0
	sv.uses[DeepSurvey.key(0, 1)] = 1
	galaxy.survey_data[0] = 240
	await _wait(1.0)
	await _shot(prefix + "_yard_open")
	sv.uses.clear()
	for st in [1, 2, 3]:
		sv.ready_at.clear()
		sv.results.clear()
		await _wait(1.0)
		var why := sv.buy(0, 1)
		if why != "":
			return _fail("shots: %s" % why)
		if st > 1:
			sv.charges[0].ends = rules.clock + 1.0
		else:
			await _shot(prefix + "_yard_charging")
			yard.visible = false
			await _shot(prefix + "_charging")
			yard.visible = true
		while not sv.charges.is_empty():
			await _wait(0.5)
		await _wait(1.5)
		if st == 1:
			await _shot(prefix + "_yard_cooldown")
		yard.visible = false
		hud.shot_sys = sys
		hud.map_mode = 1
		await _shot("%s_buyer%d_system" % [prefix, st])
		hud.map_mode = 2
		await _shot("%s_buyer%d_galaxy" % [prefix, st])
		hud.map_mode = 0
		await _shot("%s_buyer%d_view" % [prefix, st])
		sv.results.clear()
	get_tree().quit(0)


## The found team's side: team 1 surveys the player's team.
func _shots_found(prefix: String, hud, me) -> void:
	hud.shot_sys = galaxy.ship_system(me) if me else 0
	for st in [1, 2, 3]:
		sv.charges.append({"by": 1, "on": 0, "ends": rules.clock + 20.0, "stage": st})
		if st == 1:
			sv._tell_team(0, "RED IS SEARCHING FOR YOU", "in 20 s they see wide areas you are in")
			await _shot(prefix + "_found_warned")
		sv.charges[0].ends = rules.clock
		await _wait(1.5)
		await _shot("%s_found%d_view" % [prefix, st])
		if st == 1:
			await _wait(5.0)
			await _shot(prefix + "_found1_later")
		hud.map_mode = 1
		await _shot("%s_found%d_system" % [prefix, st])
		hud.map_mode = 2
		await _shot("%s_found%d_galaxy" % [prefix, st])
		hud.map_mode = 0
		sv.results.clear()
	get_tree().quit(0)


func _find_yard(n: Node) -> Control:
	if n.get_script() == load("res://scripts/economy/shipyard_panel.gd"):
		return n
	for c in n.get_children():
		var f := _find_yard(c)
		if f:
			return f
	return null
