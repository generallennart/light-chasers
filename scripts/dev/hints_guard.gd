extends "res://scripts/dev/lock_shots.gd"
## Four lines that must say what is true (QA round 44, vision 24 Dec):
##   a cruise a rock holds reads ROCK AHEAD, not CRUISING;
##   a right click with your last target cloaked names it, wherever you point;
##   whoever is sawn on reads the one way out that leads away from the disc;
##   the hook of a ship with a grinder says that it takes people too.
## And the calm fight (specs/clutter-plan.md, 13-18): what is off and which hold
## stand whole for a moment only, one F, an empty seat says NO ONE, a boarder's
## chip is filled.
## Needs a display (xvfb):
##   --offline --galaxy --seed=5 --pirates=0 --no-bot-teams --no-loading --hints-guard[=DIR]

var _view: Node = preload("res://scripts/dev/guard_view.gd").new()
var _me: Node
var _ctl: Node
var _hold: Callable


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--hints-guard="):
			_dir = a.trim_prefix("--hints-guard=")
	process_physics_priority = 1000
	process_priority = 1000
	add_child(_view)
	_run.call_deferred()


func _physics_process(_delta: float) -> void:
	if _hold.is_valid():
		_hold.call()
	for p in arena.last_input if arena != null else {}:   # few keys here: after a minute all would count as away
		arena.last_input[p] = arena._time


## Fog where there is none: after body_warn, which writes it five times a second.
var _fog := 0.0

var _stands_at := -1.0   # >= 0: the match clock stands here, so what turns on a map does
func _process(_delta: float) -> void:
	if _stands_at >= 0.0:
		arena.match_rules.clock = _stands_at
	if _fog > 0.0:
		Clarity.fog_limit = _fog
	if _you_line != "":
		_ctl._body_warn._whole_line = _you_line


var _you_line := ""   # a line of the YOU plate where there is none


func _snap(what: String, grey := false) -> void:
	await _view.still("" if _dir == "" else "%s/%s.png" % [_dir, what])
	if grey and FileAccess.file_exists("%s/%s.png" % [_dir, what]):   # as G sees it, without colour
		var img := Image.load_from_file("%s/%s.png" % [_dir, what])
		img.convert(Image.FORMAT_L8)
		img.save_png("%s/%s_grey.png" % [_dir, what])


func _shift(down: bool) -> void:
	var e := InputEventKey.new()
	e.keycode = Keybinds.key("cruise")
	e.physical_keycode = Keybinds.key("cruise")
	e.pressed = down
	Input.parse_input_event(e)


func _right_click() -> void:
	for down: bool in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_RIGHT
		e.position = get_viewport().get_visible_rect().size * 0.5
		e.pressed = down
		Input.parse_input_event(e)
		await get_tree().process_frame
	await _wait(0.2)


func _run() -> void:
	await _wait(4.0)
	_ctl = arena.controller
	var c: Dictionary = arena.crew[1]
	var dart: Node = arena.ships.get(c.ship)
	var id: int = arena.spawn_ship_at(c.team, "Sawfish", DesignLib.get_design("Sawfish"), dart.global_position + Vector3(0, 400, 0), 0.0, int(dart.system))
	await _wait(0.5)
	arena._put_in_seat(1, id, "helm")
	arena._sync_crew.rpc(arena.crew)
	await _wait(1.0)
	_me = arena.ships.get(id)
	var bad := "" if _me != null and arena.crew[1].seat == "helm" else "not at the helm"
	var only := ""   # --hints-only=_dies,_plates: those parts alone
	var leave: PackedStringArray = []
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--hints-only="):
			only = a.trim_prefix("--hints-only=")
		if a.begins_with("--hints-not="):   # all but those
			leave = a.trim_prefix("--hints-not=").split(",")
	for part: Callable in [_goal, _first_ore, _hand_line, _comes_home, _sits_still, _tips_wait, _news_soft, _drive_ring, _goal_fight, _by_myself, _sky, _alone, _own_place, _at_post, _docked, _foot_tab, _shift_alone, _boards, _help_esc, _core_quiet, _calm_dock, _at_gate, _outpost, _base_sees, _dead_base, _no_command, _roof_small, _alarms, _store, _core_words, _region, _pilot_ore, _one_fight, _hurt_word, _rock, _hook_words, _held, _cloaked, _nobody, _side_on, _ring, _ring_free, _one_word, _calm_seat, _cut_words, _long_ship, _short_ship, _long_slow, _long_hit, _bright_key, _note_gap, _one_order, _room_gone, _bar_still, _too_far, _hook_tile, _ram_view, _guns_off, _key_row, _foe_in_sight, _near_far, _second, _loose, _rock_word, _ore_names, _ship_ready, _change_page, _no_cockpit, _seat_pays, _every_page, _hit_marks, _blocked, _line_gap, _tractor_jump, _even_duel, _empty_seats, _news_bright, _gate_named, _names_wait, _fog_lifts, _gun_window, _deep, _shield_holds, _marked, _one_page, _gun_tab, _news_names, _lone, _lone_own, _empty_helm, _crewmate, _nest, _marks, _far, _bare_ship, _sawn, _reeled, _disc_clear, _saw_seats, _saw_pilot, _saw_keys, _calm, _calm_tile, _heading, _sits_quiet, _warhead, _titles, _grinds, _plates, _seeds, _star_line, _dry, _calm_base, _lone_raid, _closes, _suit_out, _loss_told, _end_orders, _deep_scan, _seat_gone, _dead_waits, _shot_off, _fires_at_us, _fires_at_helm, _who_holds, _gas_flash, _unheard, _star_wakes, _let_go, _deck_falls, _yard_lifts, _shell_back, _not_yours, _core_and_seat, _door_drone, _one_gate, _signs_at_gun, _way_ahead, _room_view, _arrives, _jumped, _dock_words, _mast, _own_marks, _friend_before, _mate_lost, _called_away, _told_grey, _arc_words, _news_still, _dense_tile, _deck_names, _deck_way, _finds, _vault_shuts, _greets, _jump_words, _dies, _one_thud, _near_voice, _count_room, _long_rock, _dock_reward]:
		if bad == "" and (only == "" or String(part.get_method()) in only.split(",")) and not String(part.get_method()) in leave:
			bad = await part.call()
	print("HINTS GUARD %s" % ("PASS" if bad == "" else "FAIL: " + bad))
	get_tree().quit(0 if bad == "" else 1)


## How a match is won: said at its start until it has been read, never into a
## fight, and on Tab above the Cores for as long as the match runs.
## No tip of the first match over a question, a page, the builder or a ship in the
## yard (vision, 29 Dec): it goes at once, is not said there, and the goal comes back.
func _tips_wait() -> String:
	_hold = Callable()
	var told := func(tip: String) -> bool: return _ctl._notice.modulate.a > 0.1 and _ctl._notice.text == tip or str(_ctl.plates.now.get("text", "")) == tip
	var said := []
	var hear := func(t: String) -> void: said.append(t)
	_ctl.said.connect(hear)
	var out := ""
	for what: String in ["question", "builder", "yard"]:
		_ctl.plates.waiting.clear()
		_ctl.plates.now = {}
		_ctl._notice.text = ""
		_ctl.goal_read = 0.0
		var t := 0.0
		while not told.call(Objectives.WIN) and t < 15.0:
			await _wait(0.2)
			t += 0.2
		if not told.call(Objectives.WIN):
			out = "before the %s nobody said how to win" % what
			break
		match what:
			"question": _hold = func() -> void: Clarity.dialog_up()
			"builder": _ctl.designing = true
			"yard": _hold = func() -> void:
				var jobs: Array = Economy.current.view.snap.get_or_add("jobs", [])
				if not jobs.any(func(j): return j.size() > 13 and j[13] == [_me.ship_id, ""]):
					jobs.append([int(_me.team), "Vanguard", 1, false, 100.0, 145.0, true, 0, 0, 0, "", 0, {}, [_me.ship_id, ""]])
		await _wait(0.5)
		said.clear()
		_ctl._show_notice(TopPlates.YARD_TIP)
		await _wait(0.5)
		await _snap("tips_" + what)
		var over: bool = told.call(Objectives.WIN) or told.call(TopPlates.YARD_TIP) or said.any(func(w): return TopPlates.is_tip(w))
		await _wait(3.0)
		over = over or told.call(Objectives.WIN) or told.call(TopPlates.YARD_TIP)
		_hold = Callable()
		_ctl.designing = false
		if Economy.current != null and Economy.current.view != null:
			Economy.current.view.snap["jobs"] = Economy.current.view.snap.get("jobs", []).filter(func(j): return j.size() <= 13 or j[13] != [_me.ship_id, ""])
		said.clear()
		t = 0.0
		while (not Objectives.WIN in said or what == "question" and not TopPlates.YARD_TIP in said) and t < 25.0:
			await _wait(0.2)
			t += 0.2
		print("[hints] tips and a %s: over it %s, after it %s" % [what, over, said])
		if over or not Objectives.WIN in said or (TopPlates.YARD_TIP in said) != (what == "question"):
			out = "a first-match tip and a %s: stands over it %s, after it comes %s" % [what, over, said]
			break
	_ctl.said.disconnect(hear)
	_ctl.plates.drop(TopPlates.YARD_TIP)
	return out


## The one quiet line of the first ten minutes (vision, 29 Dec; specs/next-line-plan.md):
## every row of the plan with a ship that stands in it, and everything it is silent for.
func _first_ore() -> String:
	var line: FirstOre = _ctl.first_ore
	FirstOre.FILE = "user://seen_guard.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(FirstOre.FILE))
	line.done = false
	line.schooled = false
	line.map_seen = false
	line.has = {}
	line._hold = []
	line._fleet = {}
	line._told = ""
	_ctl.goal_read = 99.0
	var bank := [{}]
	line.teller = func(_team: int) -> Dictionary: return bank[0]
	var fails: Array[String] = []
	var was: int = await _board("Gleaner")
	var gleaner: Node = _me
	var econ: Node = arena.economy
	var base: Node = arena.match_rules.home_base(int(_me.team))
	var home: Vector3 = base.global_position + Vector3(0, base.radius + 60.0, 0)
	var wild := home + Vector3(0, 9000.0, 0)
	var place := [home, Vector3.ZERO, false]   # where, how fast, on SHIFT
	var park := [[], Vector3.ZERO]             # the miners nobody flies, and where they stand
	var fake := [{}]                           # what the host says instead
	_hold = func() -> void:
		_me.velocity = place[1]
		_me.ang_velocity = Vector3.ZERO
		_me.boosting = place[2]
		_me.global_transform = Transform3D(Basis.IDENTITY, place[0])
		for k in park[0].size():
			if is_instance_valid(park[0][k]):
				park[0][k].velocity = Vector3.ZERO
				park[0][k].global_position = park[1] + Vector3(90.0 * k, 0, 0)
		for k: String in fake[0]:
			econ.view.snap[k] = fake[0][k]
	var says := func(want: String) -> String:   # waits for it; what stands instead
		for k in 60:
			if line.said == want and (want == "" or line._a >= 1.0):
				break
			await _wait(0.2)
		return line.said
	var row := func(what: String, want: String, still := "") -> void:
		var got: String = await says.call(want)
		if want == "":   # and it stays away
			for k in 10:
				await _wait(0.2)
				if line.said != "":
					got = line.said
		if still != "":
			await _snap("quiet_" + still)
		if got != want:
			fails.append("%s: '%s' instead of '%s'" % [what, got, want])
		elif want != "" and (line.rect.size.x <= 0.0 or Clarity.hud_blocks.any(func(b: Rect2) -> bool: return b.intersects(line.rect))):
			fails.append("%s: it stands at %s, over something else" % [what, line.rect])
	var pays := "Your team's store pays for a Ranger: [Y] is the yard."
	var yard := "First: ore. [Y] prints a miner."
	var free := "First: ore. [Y] take the miner at this dock."
	var map := "First: ore. [M] the map shows where."
	var closer := "Fly up to the rock: your laser reaches 150 m."
	# Row 3, in a miner at the dock; the yard opens on that ship.
	bank[0] = {"ship": "Ranger", "pays": true, "loads": 0, "short": ""}
	await row.call("docked in a miner, the store pays", pays, "3_store_pays")
	var page: Control = econ.view.hud._yard
	page._user_picked = false
	page.open()
	await _wait(0.4)
	if page.selected != "Ranger":
		fails.append("it names the Ranger, and the yard opens on %s" % page.selected)
	if line.said != "":
		fails.append("it stands over the open yard")
	page.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	# Row 4, and the news, TAB and the map go first.
	place[0] = wild
	await row.call("in a miner, no rock near", map, "4_map")
	_ctl._show_notice("CONTRACT DONE: 40 Ferrite")
	await _wait(0.3)
	if line.said != "" or str(_ctl.plates.now.get("text", "")) != "CONTRACT DONE: 40 Ferrite":
		fails.append("with news it reads '%s', the news '%s'" % [line.said, _ctl.plates.now.get("text", "")])
	await row.call("after the news", map)
	econ.view.notice("HOME: you earn 25 Scrip a minute for your team")
	await _wait(0.5)
	if line.said != "" or Clarity.side_notices.is_empty():
		fails.append("with the base's news it reads '%s'" % line.said)
	await row.call("after the base's news", map)
	_tab(true)
	await _wait(0.4)
	if line.said != "":
		fails.append("it stands with Tab held")
	_tab(false)
	# The same sentence rests after 40 s, until another one is true.
	await row.call("after Tab", map)
	line._stood = FirstOre.STAYS - 0.5
	await row.call("after 40 s", "")
	line._stood = 0.0
	await row.call("before the map", map)
	var gh: Control = arena.match_rules._hud
	gh.map_mode = 1
	await _wait(1.2)
	if line.said != "" or not gh.note_marks.any(func(m: Array) -> bool: return str(m[1]).ends_with(" FIELD")):
		fails.append("the line names the map: over it stands '%s', and it marks %s" % [line.said, gh.note_marks.map(func(m: Array) -> String: return str(m[1]))])
	gh.map_mode = 0
	await row.call("the map was open once", "")
	# Rows 5 to 7, at a rock with ore.
	var pick := -1
	for k in econ.rock_info.size():
		if econ.asteroids.minable(k) and float(econ.rock_info[k].amount) > 1.0 and int(econ.rock_info[k].get("system", -1)) == int(_me.system) and not _gritty(arena.rocks[k][0]) and (pick < 0 or arena.rocks[k][1] > arena.rocks[pick][1]):
			pick = k
	var face: Vector3 = arena.rocks[pick][0] + Vector3(0, arena.rocks[pick][1], 0)
	var from := func(d: float) -> void:
		var k := 0
		place[0] = face + Vector3(0, d, 0)
		while k < 40:   # by the ship's own measure, to the rock next to it
			await _wait(0.1)
			var near: float = line._next_rock(_me)[0]
			if absf(near - d) < 5.0:
				return
			place[0] += Vector3(0, d - near, 0)
			k += 1
	await from.call(400.0)
	await row.call("400 m from a rock", closer, "5_fly_closer")
	place[1] = Vector3(0, -30, 0)
	place[2] = true
	await row.call("on SHIFT towards it", "")
	place[1] = Vector3.ZERO
	place[2] = false
	econ.mining_off[_me.ship_id] = true
	await from.call(110.0)
	await row.call("at the rock, its laser off", "[N] switch mining on.", "6_mining_on")
	econ.mining_off.erase(_me.ship_id)
	await _wait(0.5)
	await row.call("it cuts", "")
	fake[0] = {"beams": []}   # nothing under its laser
	line._idle = 0.0
	await _wait(1.5)
	if line.said != "":
		fails.append("not even 3 s idle, and it says '%s'" % line.said)
	await row.call("at the rock, nothing is cut", "Nose on the rock: your laser cuts by itself.", "7_nose_on")
	place[1] = Vector3(0, 0, 12)
	await row.call("flying past", "")
	place[1] = Vector3.ZERO
	line.schooled = true
	await row.call("who learned mining in the school", "")
	line.schooled = false
	var full: Dictionary = econ.view.snap.ships.duplicate(true)
	full[_me.ship_id][14] = true
	fake[0] = {"beams": [], "ships": full}
	await row.call("a full hold has its own words", "")
	fake[0] = {}
	arena._put_in_seat(1, was, "helm")
	# Rows 1 and 2, in a ship without a mining laser.
	place[0] = wild
	bank[0] = {}
	await _board("Vanguard")
	await row.call("no miner and no dock", "")
	park[0] = arena.ships.values().filter(func(o: Node) -> bool: return o != _me and o.team == _me.team and FirstOre._mines(o))
	park[1] = base.global_position + Vector3(base.radius + 60.0, 0, 0)
	place[0] = home
	await row.call("a miner stands free at the dock", free, "1_free_miner")
	var guns: Array = _me.seats().filter(func(x: String) -> bool: return x != "helm")
	arena._put_in_seat(1, _me.ship_id, guns[0])
	arena._sync_crew.rpc(arena.crew)
	await row.call("the same from the seat %s" % guns[0], free)
	place[0] = wild
	await row.call("from that seat away from the dock", "")
	place[0] = home
	arena._put_in_seat(1, _me.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	arena.crew[900] = {"team": _me.team, "ship": park[0][0].ship_id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	await row.call("a friend flies a miner", "")
	arena.crew.erase(900)
	park[1] = wild
	await row.call("no miner at the dock", yard, "2_print_a_miner")
	# While it stands the yard opens on a miner, and not once it is gone.
	for asks: bool in [true, false]:
		page._user_picked = true
		page.category = "Offensive"
		page.selected = "Ranger"
		if not asks:
			line.row = ""
		page.open()
		var mines: bool = page.category == "Farming" and DesignLib.get_design(page.selected).cells.any(func(c): return c[0] == "mining")
		page.visible = false
		page._user_picked = false
		if mines != asks:
			fails.append("the line stands %s, and the yard opens on %s, %s" % [asks, page.category, page.selected])
		await _wait(0.5)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	var job := [int(_me.team), "Ranger", 1, false, 9.0, 20.0, true, 5, false, false, "", 0.0, "", []]
	fake[0] = {"jobs": [job]}
	await row.call("a ship is printing", "")
	fake[0] = {"jobs": []}   # called off: nothing came out
	await _wait(0.6)
	if line.has.has(FirstOre.PRINT):
		fails.append("a print called off counts as printed")
	fake[0] = {}
	# A load comes home: rows 11 and 10.
	arena._put_in_seat(1, gleaner.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	_me = gleaner
	park[0] = []
	if line.has.has(FirstOre.LOAD):
		fails.append("no load came home, and it is remembered")
	econ.set_materials(_me, {}, {"ferrite": 20.0})
	for k in 60:
		await _wait(0.2)
		if line.has.has(FirstOre.LOAD):
			break
	if FirstOre.known(FirstOre.LOAD) != 1:
		fails.append("a load came home, and it is not remembered (raw left %s)" % econ.view.snap.ships.get(_me.ship_id, []))
	bank[0] = {"ship": "Ranger", "pays": false, "loads": 2, "short": "Ferrite"}
	await row.call("the store is two loads short", "Your store is about 2 loads short of a Ranger.", "11_loads_short")
	bank[0] = {"ship": "Ranger", "pays": false, "loads": 1, "short": "Ferrite"}
	await row.call("one load short", "Your store is about 1 load short of a Ranger.")
	bank[0] = {"ship": "Ranger", "pays": false, "loads": 0, "short": "Volatiles"}
	await row.call("far too short", "Your store is short of Volatiles for a Ranger.")
	bank[0] = {}
	await row.call("a friend spent it", "")
	bank[0] = {"ship": "Ranger", "pays": true, "loads": 0, "short": ""}
	await row.call("the store pays now", pays)
	# After ten minutes it is over for this match, and the match is counted.
	fake[0] = {"t": FirstOre.UNTIL + 1.0}
	await row.call("after ten minutes", "")
	if FirstOre.known(FirstOre.PLAYED) != 1:
		fails.append("a match of ten minutes, counted %d times" % FirstOre.known(FirstOre.PLAYED))
	fake[0] = {}
	await row.call("the clock again", pays)
	# The team's first ship: then never again, also when the game starts anew.
	fake[0] = {"jobs": [job]}
	await _wait(1.0)
	arena.spawn_ship_at(int(_me.team), "Ranger", DesignLib.get_design("Ranger"), wild + Vector3(600, 0, 0), 0.0, int(_me.system))
	fake[0] = {"jobs": []}
	await _wait(1.0)
	fake[0] = {}
	if not line.done:
		fails.append("a load came home and a ship was printed, and it goes on: %s" % [line.has])
	await row.call("both happened", "")
	for played: bool in [false, true]:   # and who never brought a load: over after three matches
		if played:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(FirstOre.FILE))
			FirstOre.remember(FirstOre.PLAYED, FirstOre.MATCHES)
		var anew := FirstOre.new()
		anew.controller = _ctl
		anew.arena = arena
		add_child(anew)
		if not anew.done:
			fails.append("the game starts anew (%s), and the line begins again" % ("three matches" if played else "both happened"))
		anew.queue_free()
	line.teller = Callable()
	place[0] = wild
	await _leave(was)
	return "; ".join(fails)


## The pilot's hand at the mining laser (vision, 29 Dec): under the weapon bar, only with
## a piece that pays under the crosshair and in reach, in a miner without guns as in one with.
func _hand_line() -> String:
	var econ: Node = arena.economy
	var out := ""
	for name: String in ["Gleaner", "Reclaimer"]:
		var was: int = await _board(name)
		var pick := -1
		for k in econ.rock_info.size():
			if econ.asteroids.minable(k) and not econ.asteroids.models.has(k) and float(econ.rock_info[k].amount) > 1.0 and int(econ.rock_info[k].get("system", -1)) == int(_me.system) and not _gritty(arena.rocks[k][0]) and (pick < 0 or arena.rocks[k][1] > arena.rocks[pick][1]):
				pick = k
		if pick < 0 or HandCut.lasers(_me, "helm").is_empty():
			print("[hints] %s: no rock, or no laser of the pilot's" % name)
			await _leave(was)
			continue
		var c: Vector3 = arena.rocks[pick][0]
		var off := [90.0, Basis.IDENTITY, Vector3.ZERO, Vector3.BACK]
		_hold = func() -> void:
			_me.velocity = Vector3.ZERO
			_me.ang_velocity = Vector3.ZERO
			_me.global_transform = Transform3D(off[1], c + off[2] + off[3] * (arena.rocks[pick][1] + _me.radius + off[0]))
		arena.galaxy.place(_me, int(_me.system), c + Vector3(0, 0, arena.rocks[pick][1] + _me.radius + 90.0))
		_ctl._set_heading_from(_me)
		await _wait(2.0)
		var bar: Control = _ctl._volley_bar
		# The laser has opened it by itself: fly in front of a piece that pays.
		var m: Dictionary = econ.asteroids.model(pick)
		for j in m.pts.size():
			if HandCut.pilot_state(arena, _me)[0] == "offer":
				break
			var way: Vector3 = econ.asteroids.world_of(pick, j) - c
			if m.ore[j] != 1 or m.alive[j] == 0 or way.length() < arena.rocks[pick][1] * 0.7:
				continue
			off[3] = way.normalized()
			off[1] = Basis.looking_at(-off[3], Vector3.UP if absf(off[3].y) < 0.9 else Vector3.RIGHT)
			for up: float in [0.0, 6.0, 12.0]:   # the eye sits above the ship
				off[2] = -(off[1] as Basis).y * up
				await _wait(0.4)
				if HandCut.pilot_state(arena, _me)[0] == "offer":
					break
		var steps := [["ahead of me", bar.HAND_OFFER, false], ["held", bar.BY_HAND, true], ["let go", bar.HAND_OFFER, false], ["too far", "", false], ["nose away", "", false]]
		for step: Array in steps:
			if step[0] == "too far":
				off[0] = 420.0
			elif step[0] == "nose away":
				off[0] = 90.0
				off[1] = (off[1] as Basis).rotated(Vector3.UP, PI * 0.5)
			if step[2] or step[0] == "let go":
				var e := InputEventMouseButton.new()
				e.button_index = MOUSE_BUTTON_LEFT
				e.position = get_viewport().get_visible_rect().size * 0.5
				e.pressed = step[2]
				Input.parse_input_event(e)
			await _wait(1.0)
			if step[0] == "let go" and HandCut.pilot_state(arena, _me)[0] == "":
				step[1] = ""   # that piece is off, and the next one does not pay
			var said: String = bar.note_now
			await _snap("hand_%s_%s" % [name.to_lower(), str(step[0]).replace(" ", "_")])
			print("[hints] %s, %s: '%s', title '%s'" % [name, step[0], said, bar.head_now])
			if out == "" and step[1] != "" and said != step[1] or out == "" and step[1] == "" and said in [bar.HAND_OFFER, bar.BY_HAND]:
				out = "%s, a piece %s: '%s' (state %s)" % [name, step[0], said, HandCut.pilot_state(arena, _me)]
			if out == "" and step[1] != "":
				var r := Rect2(bar.global_position + bar.note_rect.position, bar.note_rect.size)
				if r.intersects(Clarity.travel_row_rect) or bar.head_now.contains("CLICK"):
					out = "%s: the line at %s, the key row at %s, the title '%s'" % [name, r, Clarity.travel_row_rect, bar.head_now]
		await _leave(was)
	return out


## Coming home (vision, 29 Dec; controls decides where, PlayerController.homing): the
## pilot's row says it in the place of "cruise", and it stands nowhere else then.
func _comes_home() -> String:
	var was: int = await _board("Gleaner")
	var base: Node = arena.match_rules.home_base(int(_me.team))
	var at := [600.0, true, 0.0]   # m from its middle, nose on it, speed
	var side: Vector3 = Vector3(0, 0, 1)
	_ctl._show_notice("")
	_hold = func() -> void:
		_me.ang_velocity = Vector3.ZERO
		var b := Basis.looking_at(-side if at[1] else side, Vector3.UP)
		_me.velocity = -b.z * at[2]
		_me.global_transform = Transform3D(b, base.global_position + side * at[0])
	var ph: Control = _ctl._pilot_hud
	var dock := roundi(EconDefs.DOCK_RANGE + base.radius)
	var out := ""
	for step: Array in [["far", 600.0, true, 0.0, "cruise (fast travel)"], ["near", 281.0, true, 0.0, "YOUR OUTPOST 281 m · docks at %d m" % dock],
			["docked", dock - 15.0, true, 0.0, "DOCKED, shipyard"], ["nose off", dock - 15.0, false, 0.0, "cruise (fast travel)"], ["back", dock - 15.0, true, 0.0, "DOCKED, shipyard"]]:
		at[0] = step[1]
		at[1] = step[2]
		at[2] = step[3]
		_ctl._set_heading_from(_me)
		await _wait(2.5)
		var bar: String = _ctl.crew_line().text
		var store: Array = arena.economy.view.hud.calm_said
		var named: String = arena.match_rules._hud.home_said
		await _snap("home_" + str(step[0]).replace(" ", "_"))
		print("[hints] home, %s: row '%s', bar '%s', store %s, name '%s', state %s" % [step[0], ph.row_words, bar, store, named, _ctl.homing(_me)])
		if out != "":
			continue
		if not ph.row_words.begins_with(step[4]):
			out = "%s: the row says '%s', not '%s'" % [step[0], ph.row_words, step[4]]
		elif step[4].begins_with("DOCKED") and (bar.begins_with("DOCKED") or store.has("[Y] shipyard")):
			out = "%s: said twice, in the ship bar '%s', at the store %s" % [step[0], bar, store]
		elif step[0] == "nose off" and not bar.begins_with("DOCKED"):
			out = "leaving, the ship bar says '%s'" % bar
		elif step[0] == "near" and named != "":
			out = "near: the name on it says '%s' as well" % named
	# Flown in with the key for ahead held: the dock slows her, and the row says so.
	# Before it does, on the last metres, she is docked already, never "cruise".
	Input.action_press("move_forward")
	at[2] = 6.0
	await _wait(1.0)
	if out == "" and not ph.row_words.begins_with("DOCKED"):
		out = "the last metres flown in the row says '%s'" % ph.row_words
	at[2] = DockCatch.limit(_me, Vector3(0, 0, -1), arena)
	await _wait(1.0)
	await _snap("home_catch")
	print("[hints] home, caught: row '%s', state %s" % [ph.row_words, _ctl.homing(_me)])
	if out == "" and not ph.row_words.begins_with("the dock is catching you"):
		out = "flown in with the key held the row says '%s'" % ph.row_words
	Input.action_release("move_forward")
	at[2] = 0.0
	await _wait(1.0)
	# Hurt: the dock mends, and the row says how far it is.
	for i in _me.types.size():
		_me.hp[i] = _me.max_hp[i] * 0.4
	await _wait(1.5)
	await _snap("home_repairing")
	print("[hints] home, hurt: row '%s'" % ph.row_words)
	if out == "" and not RegEx.create_from_string("^DOCKED, shipyard, repairing \\d+ %").search(ph.row_words):
		out = "hurt at the dock the row says '%s'" % ph.row_words
	await _leave(was)
	return out


func _goal() -> String:
	_hold = Callable()
	var told := func() -> bool: return _ctl._notice.modulate.a > 0.5 and str(_ctl.plates.now.get("text", "")) == Objectives.WIN
	var t := 0.0
	while not told.call() and t < 20.0:   # the line who you are may cut in; the goal comes again after it
		await _wait(0.2)
		t += 0.2
	if not told.call():
		return "the match began and nobody said how to win it"
	await _snap("goal_start")
	_ctl._shot_incoming = true   # a danger plate comes: the goal gives way, and comes again after it
	await _wait(0.5)
	var over: bool = told.call()
	_ctl._shot_incoming = false
	t = 0.0
	while not told.call() and t < 6.0:
		await _wait(0.2)
		t += 0.2
	if over or not told.call():
		return "a danger comes while the goal is said: it stands beside it %s, comes again %s" % [over, told.call()]
	_tab(true)
	await _wait(0.4)
	var twice: bool = not Objectives.WIN in arena.match_rules._hud.goal_drawn or not _ctl.notice_idle()
	_tab(false)
	await _wait(0.2)
	if twice:
		return "with Tab the goal stands twice, or not in the list"
	# A danger goes, and news that waited comes a frame later: the goal does not flash before it.
	_ctl._shot_incoming = true
	await _wait(1.0)
	_ctl.plates.now = {}
	_ctl._notice.text = ""
	_ctl.goal_read = 0.0
	_ctl._shot_incoming = false
	var flash := false
	for k in 6:
		await get_tree().process_frame
		flash = flash or str(_ctl.plates.now.get("text", "")) == Objectives.WIN
	if flash:
		return "a danger went, and the goal stood there in the very next frames, before the news"
	t = 0.0
	while not told.call() and t < 6.0:
		await _wait(0.2)
		t += 0.2
	_ctl._show_notice("CONTRACT DONE: 40 Ferrite")   # cut off: it comes again
	await _wait(0.5)
	var cut: bool = told.call()
	t = 0.0
	while _ctl.goal_read < _ctl.GOAL_STAY - 1.0 and t < 25.0:
		await _wait(0.2)
		t += 0.2
	if cut or _ctl.goal_read < _ctl.GOAL_STAY - 1.0:
		return "cut off after a moment, the goal was not said again (read %.1f s, over the news %s)" % [_ctl.goal_read, cut]
	await _wait(3.0)
	if told.call():
		return "the goal was read and still stands"
	_ctl.goal_read = 0.0
	_ctl.plates.hush = true
	_ctl._step_goal()
	if told.call():
		return "the goal is said over a danger"
	_ctl.plates.hush = false
	# An alarm aboard, however quiet its plate: it waits, steps back, and comes when the ship is calm.
	var seat: Vector3i = ShipInterior.seat_tile(_me, "helm")
	for what: String in ["fire", "hole", "boarder"]:
		_ctl.goal_read = 0.0
		t = 0.0
		while not told.call() and t < 12.0:
			await _wait(0.2)
			t += 0.2
		var calm_says: bool = told.call()
		_hold = func() -> void:
			if what == "fire":
				_me.fires[seat] = 1.0
			elif what == "hole":
				_me.breaches[seat] = 0.0
		if what == "boarder":
			arena.crew[961] = {"team": 1 - int(_me.team), "ship": 0, "seat": "", "walk": _me.ship_id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
			arena.avatar_pos[961] = [_me.ship_id, ShipInterior.tile_center(seat) + Vector3(0, 0, 9.0), 0.0]
		await _wait(1.0)
		var stands := false
		for _k in 20:
			await _wait(0.2)
			stands = stands or told.call()
		await _snap("goal_%s" % what)
		_hold = Callable()
		_me.fires.clear()
		_me.breaches.clear()
		_me.air.clear()
		arena.crew.erase(961)
		arena.avatar_pos.erase(961)
		t = 0.0
		while not told.call() and t < 12.0:
			await _wait(0.2)
			t += 0.2
		print("[hints] the goal: said %s, with a %s aboard %s, after it %s (%.1f s)" % [calm_says, what, stands, told.call(), t])
		if not calm_says or stands or not told.call():
			return "with a %s aboard the goal: said before %s, over the alarm %s, after it %s" % [what, calm_says, stands, told.call()]
	_ctl.goal_read = _ctl.GOAL_STAY
	var gh: Control = arena.match_rules._hud
	var rules: Node = arena.match_rules
	if not gh.goal_drawn.is_empty():
		return "without Tab the screen says %s" % [gh.goal_drawn]
	var foe: int = 1 - int(_me.team)
	var name: String = Clarity.TEAM_NAMES[foe]
	var core: Dictionary = rules.cores[foe]
	var was := core.duplicate(true)
	_tab(true)
	await _wait(0.6)
	var calm: Array = gh.goal_drawn.duplicate()
	await _snap("goal_tab")
	# A volley comes in beside it: the whole line stands or none of it.
	var whole: bool = Objectives.WIN in " ".join(gh.chips_now)
	_ctl._shot_incoming = true
	await _wait(0.5)
	await _snap("goal_incoming")
	var left: Array = gh.chips_now.filter(func(l: String) -> bool: return l in Objectives.WIN)
	print("[hints] the goal beside INCOMING: %s" % [left])
	_ctl._shot_incoming = false
	await _wait(0.3)
	core.merge({"state": "carried", "carrier": _me.ship_id, "holder": -1}, true)
	await _wait(0.3)
	var stolen: Array = gh.goal_drawn.duplicate()
	rules.cores[foe] = was
	_tab(false)
	await _wait(0.4)
	if calm.is_empty() or calm[0] != Objectives.WIN or not ("%s CORE: not found yet" % name) in calm:
		return "Tab does not say how the match is won: %s" % [calm]
	for room: float in [120.0, 300.0, 520.0]:   # beside a target window it stands on two lines or more, every word of it
		var rows: Array = gh._chip_lines(Objectives.WIN, room, 20.0, 14)
		if rows.size() < 2 or " ".join(rows) != Objectives.WIN or rows.any(func(l: String) -> bool: return gh._font.get_string_size(l, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x > room):
			return "in %d px the goal breaks into %s" % [int(room), rows]
	if not whole or not (left.is_empty() or " ".join(left) == Objectives.WIN):
		return "the goal is whole %s, and beside INCOMING there stands %s" % [whole, left]
	if stolen.any(func(l): return "not found" in l) or not stolen.any(func(l): return l.begins_with("%s CORE aboard your ship" % name)):
		return "their Core is with us, and Tab says %s" % [stolen]
	return await _clear_of_marks()


## Alone in a ship made for more: told once, with the very seats whose rows say
## NO ONE; in a ship one person runs, nothing.
func _by_myself() -> String:
	_hold = Callable()
	_ctl.goal_read = _ctl.GOAL_STAY
	var bar: Control = _ctl.ship_bar
	var out := ""
	for want: Array in [["Sawfish", ""], ["Ranger", "GUN 1 needs a second person"], ["Vanguard", "GUNS 1 TO 3 need more people"]]:
		var was := await _board(want[0])
		await _wait(1.0)
		var line: String = _ctl.alone_words(_me)
		var rows: Array = bar._sys.filter(func(g): return str(g.key).begins_with("gun") and bar._row_tag(g) == "NO ONE")
		await _snap("alone_" + str(want[0]).to_lower())
		if line != ("" if want[1] == "" else "ALONE ABOARD: you fly, shoot and carry. " + want[1]) or rows.map(func(g): return g.name) != bar.empty_guns:
			out = "alone in a %s I read '%s', the rows %s" % [want[0], line, rows.map(func(g): return g.name)]
		if out == "" and want[0] == "Vanguard":
			out = await _alone_told()
		await _leave(was)
		if out != "":
			return out
	return ""


func _alone_told() -> String:
	_ctl.alone_said.clear()
	var t := 0.0
	while t < 20.0 and not (_ctl.alone_said.has(_me.ship_id) and _ctl._notice.modulate.a > 0.5):
		await _wait(0.2)
		t += 0.2
	await _wait(0.4)
	await _snap("alone_aboard")
	if t >= 20.0:
		return "alone aboard and never told"
	# Somebody comes aboard while it stands: it goes.
	arena.crew[950] = {"team": _me.team, "ship": _me.ship_id, "seat": "gun1", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	await _wait(0.5)
	var stale: bool = _ctl._notice.modulate.a > 0.1 and _ctl._notice.text.begins_with("ALONE")
	arena.crew.erase(950)
	_ctl.alone_said[_me.ship_id] = true
	return "" if not stale else "a second person is aboard and ALONE ABOARD still stands"


## The nose far up: the ring where your guns fire comes near the top edge, and neither
## the news nor the YOU plate is ever written over it, calm and in a fight (vision, 28 Dec).
func _ring_free() -> String:
	var up := [0.0]
	var fight := [false]
	var at: Vector3 = _me.global_position
	var bad := []
	var seen := 0
	_hold = func() -> void:
		_me.global_position = at
		_me.velocity = Vector3.ZERO
		_me.ang_velocity = Vector3.ZERO
		_me.global_basis = Basis.from_euler(Vector3(deg_to_rad(up[0]), 0.0, 0.0))
		_ctl._head_pitch = deg_to_rad(up[0])
		_ctl._head_yaw = 0.0
		if fight[0]:
			_me.set_meta("foe_hit_t", Defs.game_time())
	for f: bool in [false, true]:
		fight[0] = f
		for words: String in ["CONTRACT DONE: 40 Ferrite", "Bring an enemy Core to your Outpost and hold it there until it breaks. That team is then out."]:
			for deg: float in [30.0, 40.0, 48.0, 54.0, 60.0, 66.0, 72.0]:
				up[0] = deg
				_ctl.plates.now = {}
				_ctl.plates.waiting.clear()
				_ctl._show_notice(words)
				await _wait(0.5)
				_ctl._body_warn._region = "ion_storm"   # a line for the YOU plate
				await _wait(0.1)
				var ring := Clarity.nose_now()
				if not ring.has_area():
					continue
				var shown: Rect2 = Clarity.notice_rect if Engine.get_process_frames() - Clarity.notice_frame <= 2 else Rect2()
				var you: Rect2 = _ctl._body_warn._fog_last if Engine.get_process_frames() - _ctl._body_warn.fog_frame <= 2 else Rect2()
				seen += int(shown.has_area() or you.has_area())   # since 28 Dec the view turns with the nose: the ring itself stays low
				print("[hints] nose %d up%s: ring %s, news %s, YOU %s" % [deg, ", in a fight" if f else "", ring, shown, you])
				if shown.grow(-4.0).intersects(ring) or you.intersects(ring):
					bad.append("nose %d up%s: over the aim ring %s stands the news %s or the YOU plate %s" % [deg, ", in a fight" if f else "", ring, shown, you])
					await _snap("ring_free_bad_%d" % deg)
				elif deg in [54.0, 60.0]:
					await _snap("ring_free_%d%s_%d" % [deg, "_fight" if f else "", words.length()])
	_hold = Callable()
	_me.set_meta("foe_hit_t", -100.0)
	_me.global_basis = Basis.IDENTITY
	_ctl._set_heading_from(_me)
	await _wait(1.0)
	if not bad.is_empty():
		return bad[0] + " (%d in all)" % bad.size()
	return "" if seen >= 3 else "news and YOU plate hardly ever stood while I looked"


## News never lies on the aim or on a Core's mark: beside it, or it waits and
## then stands its whole time.
func _clear_of_marks() -> String:
	const NEWS := "SCOUTING: Survey of Cornimor complete (+40 Survey Data)"
	var w := get_viewport().get_visible_rect().size.x
	var mark := [Rect2(w * 0.5 - 70.0, 40.0, 140.0, 130.0)]
	_hold = func() -> void: Clarity.add_sight(mark[0])
	await _wait(0.3)
	_ctl.plates.now = {}   # what is yours stands before small news
	_ctl.plates.waiting.clear()
	_ctl._show_notice(NEWS)
	await _wait(0.5)
	var beside: bool = _ctl.plates.now.get("text", "") == NEWS and _ctl.notice_now() != "" and not Clarity.notice_rect.intersects(mark[0])
	await _snap("news_beside_mark")
	mark[0] = Rect2(0.0, 0.0, w, 500.0)
	await _wait(6.0)
	var hidden: bool = _ctl.notice_now() == ""
	mark[0] = Rect2(0.0, 600.0, 10.0, 10.0)
	await _wait(0.5)
	var back: bool = _ctl.notice_now() != ""   # other news may have come meanwhile
	_hold = Callable()
	await _wait(5.0)
	if not beside or not hidden or not back:
		return "news at a mark: beside it %s, waits %s, comes after %s (%s)" % [beside, hidden, back, [_ctl.plates.now, _ctl.plates.waiting, _ctl._notice.text, _ctl._notice.visible, _ctl.plates.hush, Clarity.fight_now]]
	return ""


## Far stars carry their names only while Tab is held; the yard opens on a ship
## that fights, leaves the system and comes back.
func _sky() -> String:
	var spot: Vector3 = _me.global_position
	_ctl.goal_read = _ctl.GOAL_STAY
	var seen := {}
	for b: Dictionary in SkyBeacons.for_scene(arena)._items:
		_hold = func() -> void:
			_me.velocity = Vector3.ZERO
			_me.ang_velocity = Vector3.ZERO
			_me.global_position = spot
			_me.look_at(spot + (b.dir as Vector3).rotated(Vector3.UP, 0.35))   # beside the crosshair
		await _wait(0.2)
		_ctl._set_heading_from(_me)
		await _wait(0.8)
		for tab: bool in [false, true, false]:
			_tab(tab)
			await _wait(0.4)
			for w: String in arena.galaxy._flat_labels.map(func(it): return str(it[0])):
				if w == str(arena.galaxy.system(String(b.node.name).to_int()).name).to_upper():
					if not tab:
						return "without Tab a far star is called %s" % w
					seen[w] = true
			if tab:
				await _snap("sky_%s" % b.node.name)
	_hold = Callable()
	if seen.is_empty():
		return "with Tab no far star has its name"
	var yard: Control = arena.economy.view.hud._yard
	yard._default_pick()
	var d := DesignLib.get_design(yard.selected)
	if yard.category in ["Boarding", "Farming"] or not yard.has_guns(d) or yard.jump_note(d, true) != "":
		return "the yard opens on %s (%s)" % [yard.selected, yard.category]
	print("the yard opens on %s (%s); stars named with Tab: %s" % [yard.selected, yard.category, ", ".join(seen.keys())])
	return ""


## Boarders, and the pilot alone aboard: the plate says what to do and what the
## empty seat costs. With somebody else who can fight it only says where they are.
func _alone() -> String:
	var I := preload("res://scripts/interior/interior.gd")
	var at: Vector3 = I.tile_center(I.nearest_walkable(_me, _me.cells_of(_me.types.find("medbay"))[0]))
	var spot: Vector3 = _me.global_position
	arena.crew[963] = {"team": 1 - int(_me.team), "ship": 0, "seat": "", "walk": _me.ship_id, "hp": 100.0, "dead": 0.0, "carry": 0, "name": "Raider", "own": 0, "item": {}}
	arena.avatar_pos[963] = [_me.ship_id, at, 0.0]
	_hold = func() -> void:
		_me.velocity = Vector3.ZERO
		_me.global_position = spot
		arena.avatar_pos[963] = [_me.ship_id, at, 0.0]
		arena.crew[963].hp = 100.0
	var order := "stand up and fight"
	var read := {}
	for who: String in ["nobody", "mate", "gone"]:
		_me.set_meta("bots_gone", true)
		if who == "mate":
			arena.crew[964] = {"team": int(_me.team), "ship": _me.ship_id, "seat": "", "walk": _me.ship_id, "hp": 100.0, "dead": 0.0, "carry": 0, "name": "Mate", "own": 0, "item": {}}
			arena.avatar_pos[964] = [_me.ship_id, at + Vector3(0.4, 0, 0), 0.0]
		else:
			arena.crew.erase(964)
			arena.avatar_pos.erase(964)
		if who != "gone":
			_ctl._board_rooms.clear()
			_ctl.plates.now = {}
		await _wait(1.2)
		read[who] = _ctl._notice.text if _ctl._notice.modulate.a > 0.5 else ""
		await _snap("alone_" + who)
	arena.crew.erase(963)
	arena.avatar_pos.erase(963)
	_me.remove_meta("bots_gone")
	_hold = Callable()
	await _wait(1.5)
	if not read.nobody.begins_with("BOARDERS IN THE") or not (order + ": " + _ctl._flies_on(_me)) in read.nobody:
		return "boarders, the pilot alone aboard, and the plate says '%s'" % read.nobody
	var gun: String = I.alarm_room(_me, _me.cells_of(_me.types.find("hook"))[0])
	if not gun.ends_with(" ROOM") or I.alarm_room(_me, I.seat_tile(_me, "helm")) != "COCKPIT":
		return "the rooms are called %s and %s" % [gun, I.alarm_room(_me, I.seat_tile(_me, "helm"))]
	if not read.mate.begins_with("BOARDERS IN THE") or order in read.mate:
		return "boarders, a mate stands beside them, and the pilot reads '%s'" % read.mate
	if not order in read.gone:
		return "the mate is gone, and the pilot still reads '%s'" % read.gone
	return ""


## At your own dock no word of the emergency jump, until its key is pressed;
## in calm flight its seconds, in a fight also that it can be stopped.
func _docked() -> String:
	_hold = Callable()
	var ph: Control = _ctl._pilot_hud
	var spot: Vector3 = _me.global_position
	var base: Node = arena.match_rules.home_base(int(_me.team))
	var place := [base.global_position + Vector3(0, base.radius + 60.0, 0)]
	_hold = func() -> void:
		_me.velocity = Vector3.ZERO
		_me.global_position = place[0]
	await _wait(1.0)
	var calm := 0
	for k in 80:   # the part before this one ends in a staged fight
		calm = 0 if Clarity.fight_now or _me.shift_boost or ShipSystems.in_fight(_me, arena, true) else calm + 1
		if calm > 6:
			break
		await _wait(0.5)
	var out := ""
	if arena.economy.docked_base(_me) == null:
		out = "the ship is not docked at its own base"
	elif "emergency" in ph.space_words:
		out = "docked in peace, and the row says '%s'" % ph.space_words
	ph._force_space = true
	await _wait(0.3)
	ph._force_space = false
	if out == "" and not "emergency" in ph.space_words:
		out = "docked, the jump key pressed, and nothing answers"
	place[0] = spot
	await _wait(1.0)
	# Out in space it stays off the plate in calm flight, and is there with TAB, with
	# its key, in a danger and in a fight (vision, 25 Dec).
	await _wait(4.0)
	if out == "" and "emergency" in ph.space_words:
		out = "in calm flight the row says '%s'" % ph.space_words
	_tab(true)
	await _wait(0.5)
	if out == "" and (not ph.space_words.begins_with("emergency jump to ") or "can be stopped" in ph.space_words):
		out = "in calm flight with TAB the row says '%s'" % ph.space_words
	# Without jump fuel it takes longer, and the row says why (vision, 29 Dec).
	var tank: int = arena.economy.jumps_left.get(_me.ship_id, 0)
	for free: int in [2, 0]:
		arena.economy.jumps_left[_me.ship_id] = free
		await _wait(0.4)
		var want := "(25 s)" if free > 0 else "(60 s: jump tank empty)"
		print("[hints] %d free jumps: '%s'" % [free, ph.space_words])
		await _snap("jump_fuel_%d" % free)
		if out == "" and arena.economy.refined(_me.ship_id, "volatiles") < 1.0 and not ph.space_words.ends_with(want):
			out = "%d free jumps in the tanks, and the row says '%s'" % [free, ph.space_words]
	arena.economy.jumps_left[_me.ship_id] = tank
	_tab(false)
	await _wait(0.5)
	var warn: Control = _ctl._body_warn
	var told := false
	for k in 20:
		warn._in_heat = true   # (as in a star's heat; it looks for itself five times a second)
		await get_tree().process_frame
		told = told or "emergency" in ph.space_words
	if out == "" and not told:
		out = "in a star's heat no word of the way out: '%s'" % ph.space_words
	await _wait(0.6)
	if out == "" and "emergency" in ph.space_words:
		out = "calm again, and the row says '%s'" % ph.space_words
	ShipSystems.mark_foe_hit(_me, 1 - int(_me.team))
	await _wait(0.3)
	if out == "" and not ph.space_words.ends_with("can be stopped)"):
		out = "in a fight the row says '%s'" % ph.space_words
	_me.set_meta("foe_hit_t", -100.0)
	_hold = Callable()
	return out


## While a Core is out no survey, find or contract stands at the top; home again
## they are told. At the dock with nothing wrong no line is amber (vision, 28 Dec).
func _core_quiet() -> String:
	var spot: Vector3 = _me.global_position
	var base: Node = arena.match_rules.home_base(int(_me.team))
	var place := [base.global_position + Vector3(0, base.radius + 60.0, 0)]
	_hold = func() -> void:
		_me.velocity = Vector3.ZERO
		_me.global_position = place[0]
	await _wait(6.0)
	var eh: Control = arena.economy.view.hud
	var out := ""
	if arena.economy.docked_base(_me) == null or Clarity.fight_now:
		out = "not docked in peace, nothing tested"
	elif eh.inks_now.values().any(func(on): return on):
		out = "docked, nothing wrong, and a line is amber: %s" % [eh.inks_now]
	await _snap("calm_dock")
	var rules: Node = arena.match_rules
	var foe: int = 1 - int(_me.team)
	var was: Dictionary = rules.cores[foe].duplicate(true)
	rules.cores[foe].merge({"state": "carried", "carrier": _me.ship_id, "holder": -1}, true)
	await _wait(0.5)
	var small := ["SCOUTING: Survey of Kaniqu complete (+40 Survey Data)", "CONTRACT DONE: 40 Ferrite"]
	_ctl._show_notice(small[0])
	eh.notice(small[1])
	for k in 8:
		await _wait(0.5)
		if out == "" and (_ctl.notice_now() in small or not Clarity.side_notices.is_empty()):
			out = "their Core is with us, and the screen says '%s' and %s beside it" % [_ctl.notice_now(), Clarity.side_notices]
	await _snap("core_quiet")
	_ctl._show_notice("GUN 1 BROKEN")
	await _wait(0.4)
	if out == "" and _ctl.notice_now() != "GUN 1 BROKEN":
		out = "a Core is out, and your own ship's news does not stand: '%s'" % _ctl.notice_now()
	rules.cores[foe] = was
	var told := false
	for k in 30:
		await _wait(0.4)
		told = told or _ctl.notice_now() in small
	if out == "" and not told:
		out = "the Core is home again, and what waited is never told: %s" % [_ctl.plates.waiting]
	place[0] = spot
	await _wait(1.0)
	_hold = Callable()
	return out


## The first minute at the dock (vision, 29 Dec): two lines in the store plate, no
## name of a danger, no GUNS READY; what matters comes beside them and nothing else
## moves for it, nor does any name move for a line of news.
func _calm_dock() -> String:
	var spot: Vector3 = _me.global_position
	var was: Basis = _me.global_basis
	var base: Node = arena.match_rules.home_base(int(_me.team))
	var place := [base.global_position + Vector3(0, base.radius + 60.0, 0)]
	_hold = func() -> void:
		_me.velocity = Vector3.ZERO
		_me.ang_velocity = Vector3.ZERO
		_me.global_transform = Transform3D(was, place[0])
	await _wait(7.0)
	_ctl.plates.now = {}
	_ctl.plates.waiting.clear()
	var g: Node = arena.galaxy
	var eh: Control = arena.economy.view.hud
	var free: int = arena.economy.jumps_left.get(_me.ship_id, 0)
	arena.economy.jumps_left[_me.ship_id] = 2
	# The dock fills the tank from the store: without Volatiles the used jump stays used.
	arena.economy.bank_owed.erase(int(_me.team))   # start money that waits would fill it again
	var dry := func() -> void:
		for b: Node in arena.economy.team_bases(_me.team):
			arena.economy.store().take(b, "volatiles", arena.economy.store().count(b, "volatiles"))
	var stay := _hold
	_hold = func() -> void:   # all the while: a team mate may unload some
		stay.call()
		dry.call()
	await _wait(1.0)
	var out := ""
	var danger := func() -> Array: return g._flat_labels.map(func(it: Array) -> String: return str(it[0])).filter(func(t: String) -> bool: return " · " in t)
	var plate: Rect2 = Clarity.store_plate
	var globe: Vector2 = _ctl._globe.position
	await _snap("calm_dock_two")
	if not Clarity.docked_now:
		out = "not docked in peace, nothing tested"
	elif not eh.calm_dock or plate.size.y > 50.0:
		out = "in peace at the dock the store plate is %s, with %s" % [plate, eh.calm_said]
	elif eh.calm_said != PackedStringArray(["[Y] shipyard"]) and eh.calm_said != PackedStringArray(["[Y] shipyard", "CARGO"]):
		out = "nothing is wrong, and the plate adds %s" % [eh.calm_said]
	elif not danger.call().is_empty():
		out = "docked, and these stand in space: %s" % [danger.call()]
	elif _ctl._volley_bar.head_now != "":
		out = "docked in peace the weapon bar says '%s'" % _ctl._volley_bar.head_now
	arena.economy.jumps_left[_me.ship_id] = 1
	await _wait(1.0)
	await _snap("calm_dock_fuel")
	if out == "" and not Array(eh.calm_said).any(func(t: String) -> bool: return t.begins_with("JUMP FUEL: ")):
		out = "one of two jumps is used, and the plate says %s" % [eh.calm_said]
	if out == "" and (Clarity.store_plate != plate or _ctl._globe.position != globe):
		out = "the fuel line moved the plate %s to %s, the globe %s to %s" % [plate, Clarity.store_plate, globe, _ctl._globe.position]
	_tab(true)
	await _wait(1.0)
	await _snap("calm_dock_tab")
	if out == "" and (Clarity.store_plate.size.y < 80.0 or danger.call().is_empty()):
		out = "with TAB the store plate is %s and the dangers are %s" % [Clarity.store_plate, danger.call()]
	_tab(false)
	arena.economy.jumps_left[_me.ship_id] = free
	# Aboard on foot: the store waits for TAB, and no gun is OFF for want of a pilot.
	arena._put_on_foot(1, _me.ship_id, ShipInterior.tile_center(ShipInterior.seat_tile(_me, "helm")))
	arena._sync_crew.rpc(arena.crew)
	await _wait(15.0)
	await _snap("calm_dock_foot")
	var said: Array = _ctl.ship_bar._sys.map(func(r: Dictionary) -> String: return str(r.word))
	if out == "" and (Engine.get_process_frames() - Clarity.store_frame < 6 or not Clarity.docked_now or said.any(func(w: String) -> bool: return "NO PILOT" in w or "OFF" in w)):
		out = "on foot aboard at the dock (docked %s): store plate %d frames ago, the rows say %s" % [Clarity.docked_now, Engine.get_process_frames() - Clarity.store_frame, said]
	arena._put_in_seat(1, _me.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	await _wait(1.0)
	# Away from the dock: a line of news comes, and no name moves for it.
	place[0] = spot + Vector3(0, 700, 0)
	await _wait(8.0)
	_ctl.plates.now = {}
	_ctl.plates.waiting.clear()
	_ctl._notice.text = ""
	await _wait(1.0)
	var spots := func() -> Dictionary:
		var d := {}
		for it: Array in g._flat_labels:
			d[str(it[0]).get_slice("  (", 0)] = it[1]
		return d
	var before: Dictionary = spots.call()
	_ctl._show_notice("SCOUTING: Survey of Kaniqu complete (+40 Survey Data)")
	await _wait(1.5)
	await _snap("calm_dock_news")
	var after: Dictionary = spots.call()
	var home := Clarity.news_now()
	print("[hints] news at %s, its home %s, names before %s, after %s" % [Clarity.notice_now(), home, before, after])
	if out == "" and (_ctl.notice_now() == "" or before.is_empty()):
		out = "no news stood ('%s') or no name was there: %s" % [_ctl.notice_now(), before]
	if out == "" and not home.grow(3.0).encloses(Clarity.notice_now()):
		out = "the news stands at %s, the place kept free for it is %s" % [Clarity.notice_now(), home]
	for n: String in before:
		if out == "" and (not after.has(n) or (after[n] as Vector2).distance_to(before[n]) > 6.0):
			out = "news came, and %s went from %s to %s" % [n, before[n], after.get(n)]
	place[0] = spot
	await _wait(1.0)
	_hold = Callable()
	return out


## Gates lie off the plane: at one no word of the plane's limit; the same height
## far from every gate has it.
func _at_gate() -> String:
	var spot: Vector3 = _me.global_position
	var g: Node = arena.galaxy
	var sys: int = g.ship_system(_me)
	var gate: Vector3 = g.jump_point(sys, g.system(sys).links[0])
	var warn: Control = _ctl._body_warn
	var lim: float = warn.plane_limit(g, sys)
	var off: float = gate.y - g.to_world(sys, Vector3.ZERO).y
	var place := [gate + Vector3(300, 0, 0)]
	_hold = func() -> void:
		_me.velocity = Vector3.ZERO
		_me.global_position = place[0]
	await _wait(1.5)
	await _snap("at_gate")
	var at: String = warn._plane_near
	var out := ""
	if absf(off) < lim * 0.76:
		place[0] = gate + Vector3(300, clampf(signf(off) * lim * 0.8 - off, -warn.GATE_NEAR * 0.9, warn.GATE_NEAR * 0.9), 0)   # still at the gate
		await _wait(1.0)
		at += warn._plane_near
	if at != "":
		out = "at a gate, %d m off the plane of %d, the screen warns: '%s'" % [off, lim, at]
	var mid: Vector3 = g.to_world(sys, Vector3.ZERO)
	place[0] = mid + (gate - mid) * Vector3(0.6, 0, 0.6) + Vector3(0, lim * 0.85, 0)
	await _wait(1.5)
	if out == "" and warn._plane_near == "":
		out = "near the plane's limit, no gate about, and nothing says so"
	place[0] = spot
	await _wait(1.0)
	_hold = Callable()
	return out


## On foot at your own dock with TAB the store bar is seven rows high: the ship's
## card stands under the title and the two bars, not in them (28 Dec).
func _foot_tab() -> String:
	var spot: Vector3 = _me.global_position
	var base: Node = arena.match_rules.home_base(int(_me.team))
	var place := [base.global_position + Vector3(0, base.radius + 60.0, 0)]
	_hold = func() -> void:
		_me.velocity = Vector3.ZERO
		_me.global_position = place[0]
	arena._put_on_foot(1, _me.ship_id, ShipInterior.tile_center(ShipInterior.nearest_walkable(_me, ShipInterior.seat_tile(_me, "helm"))))
	arena._sync_crew.rpc(arena.crew)
	await _wait(1.5)
	_tab(true)
	await _wait(1.5)
	await _snap("foot_tab")
	var card: Rect2 = _ctl.own_panel.get_global_rect()
	var title: Rect2 = Clarity.top_plate
	var out := ""
	if not _ctl.own_panel.is_visible_in_tree() or not title.has_area():
		out = "on foot with TAB no ship's card (%s) or no title (%s)" % [card, title]
	elif card.intersects(title):
		out = "on foot with TAB the ship's card %s lies in the title and its bars %s" % [card, title]
	_tab(false)
	place[0] = spot
	arena._put_in_seat(1, _me.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	await _wait(1.5)
	_hold = Callable()
	return out


## The heading said with TAB is where the picture looks.
func _heading() -> String:
	var at: Vector3 = _me.global_position
	var yaw := [0.0]
	_hold = func() -> void:
		_me.velocity = Vector3.ZERO
		_me.ang_velocity = Vector3.ZERO
		_me.global_transform = Transform3D(Basis(Vector3.UP, -deg_to_rad(yaw[0])), at)
	var out := ""
	for d: float in [130.0, 250.0]:
		yaw[0] = d
		await _wait(2.5)
		_tab(true)
		await _wait(0.6)
		var says: float = arena.match_rules._hud.heading_now
		await _snap("heading_%d" % int(d))
		_tab(false)
		print("[hints] flying %d degrees, the heading reads %.0f" % [int(d), fposmod(says, 360.0)])
		if absf(wrapf(says - d, -180.0, 180.0)) > 8.0:
			out = "flying %d degrees, the heading reads %.0f" % [int(d), fposmod(says, 360.0)]
	_hold = Callable()
	return out


## Aboard an enemy the long title and the compass stand beside each other in
## every room (crew, 28 Dec: the letter E lay on SMALL THRUSTER ROOM).
func _boards() -> String:
	var foe: Node = await _foe("Mosquito", _me.global_position + Vector3(0, 0, -200))
	foe.set_meta("tutorial_safe", true)
	var out := ""
	var seen := {}
	var widest := 0.0
	for t: Vector3i in ShipInterior.tiles(foe):
		var here := ShipInterior.tile_center(t)
		var room: String = ShipInterior.room_here(foe, here)
		if out != "" or seen.has(room) or not ShipInterior.walkable(foe, t) or not ShipInterior.can_stand(foe, here):
			continue
		seen[room] = true
		arena._put_on_foot(1, foe.ship_id, here)
		arena._sync_crew.rpc(arena.crew)
		await _wait(0.8)
		var title: Rect2 = Clarity.top_plate
		var strip: Rect2 = arena.match_rules._hud.compass_box
		if title.end.x > widest:
			widest = title.end.x
			await _snap("boards")
		print("[hints] %s: title %s, compass %s" % [room, title, strip])
		if title.intersects(strip) or not strip.has_area():
			out = "aboard the enemy in the %s the title %s and the compass %s" % [room, title, strip]
	if out == "" and widest < 490.0:
		out = "no room's title reached the compass (%d px): nothing was tested" % int(widest)
	arena._put_in_seat(1, _me.ship_id, "helm")
	arena.crew.erase(900 + foe.ship_id)
	arena._sync_crew.rpc(arena.crew)
	foe.queue_free()
	arena.ships.erase(foe.ship_id)
	await _wait(1.0)
	return out


## Esc closes the F1 help first, and only the next one opens the menu.
func _help_esc() -> String:
	var menu := arena.get_node("GameMenu") as GameMenu
	var tap := func(code: Key) -> void:
		for down: bool in [true, false]:
			var e := InputEventKey.new()
			e.keycode = code
			e.physical_keycode = code
			e.pressed = down
			Input.parse_input_event(e)
		await _wait(0.4)
	var seen := []
	await tap.call(KEY_F1)
	await _snap("help")
	for k in 4:
		seen.append([_ctl._show_help, menu.is_open()])
		await tap.call(KEY_ESCAPE)
	if menu.is_open():
		menu.close()
	return "" if seen == [[true, false], [false, false], [false, true], [false, false]] else "F1, then Esc three times: [help, menu] = %s" % [seen]


## A raid at home: the Outpost is named while the plate says it is hit and while
## your ship needs the dock, without a promise (vision, 28 Dec).
func _home_in_fight(gh: Control, base: Node, to: Array) -> String:
	var said := func() -> Array:
		ShipSystems.mark_foe_hit(_me, 1 - int(_me.team))
		await _wait(0.5)
		return [gh.home_said, gh.home_rect.has_area()]
	arena._warn_base(base, "YOUR OUTPOST UNDER ATTACK", "here")
	var got: Array = await said.call()
	await _snap("home_under_attack")
	if got != ["YOUR OUTPOST", true]:
		return "the plate says it is under attack, its name is %s" % [got]
	_ctl.plates.now = {}
	_ctl.plates.waiting = []
	_ctl._notice.visible = false
	got = await said.call()
	if got[0] != "":
		return "the plate is gone, and its name still reads %s" % [got]
	var brain: int = Hulk.brain(_me)
	var was: float = _me.hp[brain]
	_me.hp[brain] = _me.max_hp[brain] * 0.3
	got = await said.call()
	await _snap("home_hurt")
	# From near and far, the base left, right, above and below the nose: its name
	# never on my own ship, nor on the base where that is small enough to be read.
	var stood: Array = to.duplicate()
	var named := 0
	for away: float in [160.0, 330.0, 700.0]:
		for aside: Vector2 in [Vector2(0, 0), Vector2(0.3, 0), Vector2(-0.3, 0.1), Vector2(0.15, -0.2), Vector2(0, 0.25), Vector2(0, -0.3)]:
			to[0] = base.global_position + Vector3(0, 0, base.radius + away)
			to[1] = base.global_position + Vector3(aside.x, aside.y, 0) * (base.radius + away) - Vector3(0, 60, 0)
			await _wait(0.1)
			_ctl._set_heading_from(_me)
			var seen: Array = await said.call()
			var own: Rect2 = Clarity.own_ship_now()
			if seen[1]:
				named += 1
				print("[home] %d m, aside %s: name %s, my ship %s" % [away, aside, gh.home_rect, own])
				if not own.has_area() or own.intersects(gh.home_rect):
					return "%d m from my Outpost, aside %s: its name %s lies on my own ship %s" % [away, aside, gh.home_rect, own]
				await _snap("home_%d_%d" % [away, named])
	to[0] = stood[0]
	to[1] = stood[1]
	await _wait(0.3)
	_ctl._set_heading_from(_me)
	await _wait(1.0)
	if named < 9:
		return "my Outpost was named in %d of 18 views only" % named
	_me.hp[brain] = was
	_ctl.plates.now = {}
	_ctl.plates.waiting = []
	_ctl._notice.visible = false
	var whole: Array = await said.call()
	if got != ["YOUR OUTPOST", true] or whole[0] != "":
		return "cockpit at 30 %%: %s, whole again %s" % [got, whole]
	return ""


## Your own Outpost carries its name while it is in the picture, no arrow leads
## there without Tab, and none of it in a fight (vision and G's rule, 24 Dec);
## the Exchange keeps its name beside it and says the key; a full hold is told.
func _own_place() -> String:
	var gh: Control = arena.match_rules._hud
	var ph: Control = _ctl._pilot_hud
	var base: Node = arena.match_rules.home_base(int(_me.team))
	var spot: Vector3 = _me.global_position
	var full := [false, 0.0]
	var to := [base.global_position + Vector3(0, 0, base.radius + 700.0), base.global_position]
	_hold = func() -> void:
		_me.velocity = Vector3.ZERO
		_me.ang_velocity = Vector3.ZERO
		_me.global_position = to[0]
		if to[1] != to[0]:
			_me.look_at(to[1] + Vector3(0, 60, 0))
		var e: Array = arena.economy.view.snap.get("ships", {}).get(_me.ship_id, [])
		if e.size() > 14:
			e[14] = full[0]
	await _wait(0.3)
	_ctl._set_heading_from(_me)
	await _wait(1.5)
	if gh.home_said != "YOUR OUTPOST" or gh.home_rect.size.x <= 0.0 or gh.home_big:
		return "my Outpost stands 700 m ahead, and its name is '%s' at %s (large %s)" % [gh.home_said, gh.home_rect, gh.home_big]
	await _snap("home_ahead")
	full[0] = true
	await _wait(0.6)
	ph._full_at = Time.get_ticks_msec() / 1000.0   # (the still takes its time)
	await _wait(0.2)
	if not gh.home_big or ph.full_centre.size.x <= 0.0:
		return "the hold is full: name large %s, centre %s" % [gh.home_big, ph.full_centre]
	await _snap("home_full")
	# Behind me too, without Tab, as Tab shows it; and with room again only in the picture.
	var fore: Vector3 = to[1]
	to[1] = to[0] * 2.0 - fore
	await _wait(0.6)
	_ctl._set_heading_from(_me)
	await _wait(1.5)
	await _snap("home_full_behind")
	var behind: Rect2 = gh.home_rect
	full[0] = false
	await _wait(0.6)
	var gone: Rect2 = gh.home_rect
	full[0] = true
	to[1] = fore
	await _wait(0.6)
	_ctl._set_heading_from(_me)
	await _wait(1.5)
	if not behind.has_area() or gone.has_area():
		return "my Outpost is behind me: with a full hold its mark is %s, with room again %s" % [behind, gone]
	ShipSystems.mark_foe_hit(_me, 1 - int(_me.team))
	await _wait(0.4)
	await _snap("home_full_fight")
	if gh.home_said != "" or ph.full_centre.size.x > 0.0:
		return "in a fight it says '%s', and the hold stands large at %s" % [gh.home_said, ph.full_centre]
	# In a fight its name comes back for two reasons, and goes with them.
	var bad_home: String = await _home_in_fight(gh, base, to)
	if bad_home != "":
		return bad_home
	_me.set_meta("foe_hit_t", -100.0)
	to[1] = base.global_position + Vector3(0, 0, 9000.0)   # behind me
	full[0] = false   # room again: only a full hold keeps its mark
	await _wait(0.3)
	_ctl._set_heading_from(_me)
	await _wait(1.5)
	if gh.home_rect.size.x > 0.0:
		return "my Outpost lies behind me, and without Tab it is named at %s" % gh.home_rect
	_tab(true)
	await _wait(0.6)
	var arrow: Rect2 = gh.home_rect
	await _snap("home_behind_tab")
	_tab(false)
	await _wait(0.4)
	if arrow.size.x <= 0.0:
		return "my Outpost lies behind me, and Tab shows no way to it"
	var out := await _exchange(to)
	to[0] = spot
	await _wait(0.5)
	_hold = Callable()
	return out


## DOCKED is a promise: what holds you mends you. True at a field post too,
## finished or not, and gone once you leave it (vision, 29 Dec).
func _at_post() -> String:
	var spot: Vector3 = _me.global_position
	var was: Basis = _me.global_basis
	var econ: Node = arena.economy
	var post: Node = econ.posts.raise(int(_me.team), spot + Vector3(0, 0, -9000), 0.0, int(_me.system))
	post.set_meta("bots_gone", true)
	var reach: float = EconDefs.DOCK_RANGE + post.radius
	var off := [reach + 500.0]   # metres from it, along its side
	_hold = func() -> void:
		_me.velocity = Vector3.ZERO
		_me.ang_velocity = Vector3.ZERO
		_me.global_transform = Transform3D(was, post.global_position + Vector3(0, 0, off[0]))
	var out := ""
	for built: bool in [false, true]:
		var stage := "finished" if built else "fresh"
		if built:
			econ.posts.finish(post)
			econ.set_materials(post, {"ferrite": 200.0, "volatiles": 100.0})
		off[0] = reach + 500.0
		await _wait(2.5)
		if str(_ctl.crew_line().text).begins_with("DOCKED"):
			out = "500 m out of a %s post's reach the ship bar says '%s'" % [stage, _ctl.crew_line().text]
			break
		var i: int = _me.types.find("cockpit")
		_me.hp[i] = _me.max_hp[i] * 0.5
		var hurt: float = _me.hp[i]
		while off[0] > post.radius + 60.0:   # flies in
			off[0] -= 12.0
			await _wait(0.05)
		var said := {}
		var t := 0.0
		while t < 12.0 and not (_me.hp[i] >= _me.max_hp[i] * 0.99 and str(_ctl.crew_line().text) in ["DOCKED", "DOCKED · ready"]):
			said[str(_ctl.crew_line().text)] = true
			await _wait(0.25)
			t += 0.25
		said[str(_ctl.crew_line().text)] = true
		await _snap("at_post_" + stage)
		print("HINTS at a %s post: cockpit %.0f to %.0f of %.0f after %.1f s, the bar said %s, the plate %s" % [stage, hurt, _me.hp[i], _me.max_hp[i], t, said.keys(), econ.view.hud.calm_said])
		if not said.keys().any(func(w: String) -> bool: return w.begins_with("DOCKED")):
			out = "at a %s post the ship bar says %s" % [stage, said.keys()]
		elif _me.hp[i] <= hurt:
			out = "a %s post says %s and mends nothing" % [stage, said.keys()]
		if out != "":
			break
	if out == "":
		off[0] = reach + 500.0
		await _wait(2.5)
		if str(_ctl.crew_line().text).begins_with("DOCKED"):
			out = "left the post, and the ship bar still says '%s'" % _ctl.crew_line().text
	arena.ships.erase(post.ship_id)
	post.queue_free()
	_hold = Callable()
	_me.global_transform = Transform3D(was, spot)
	await _wait(1.0)
	return out


## At an Exchange: its name beside it, and in the ship bar with the key to trade.
func _exchange(to: Array) -> String:
	var list: Array = arena.economy.merchants.stations
	if list.is_empty():
		return "this galaxy has no Exchange to look at" if "--economy" in OS.get_cmdline_user_args() else ""   # (looked at by the run with goods)
	var st: Dictionary = list[0]
	var sys := int(_me.system)
	_me.system = int(st.sys)
	to[0] = st.pos + Vector3(0, 0, Merchants.DOCK_RANGE * 0.8)
	to[1] = st.pos
	await _wait(0.5)
	_ctl._set_heading_from(_me)
	await _wait(2.5)
	await _snap("exchange")
	var name: String = "%s EXCHANGE" % arena.galaxy.system(int(st.sys)).name.to_upper()
	var seen: Array = arena.galaxy._flat_labels.map(func(it): return str(it[0]))
	var out := ""
	if arena.economy.merchants.docked(_me) != 0:
		out = "the ship is not at the Exchange"
	elif "EXCHANGE" in seen:
		out = "the board's own letters hang in the air as a second name"
	elif not name in seen:
		out = "at the Exchange its name is gone: %s" % [seen]
	elif arena.economy.view.hud.shop_shown or "[Y] trade" in arena.economy.view.hud.calm_said:
		out = "the key to trade stands in the ship bar and in the store plate"
	elif "emergency" in _ctl._pilot_hud.space_words:
		out = "docked at the Exchange in peace, and the row says '%s'" % _ctl._pilot_hud.space_words
	elif str(_ctl.crew_line().text) != "AT " + name + " · [Y] trade" or _ctl.ship_bar.line_caps != ["Y"] or _ctl.ship_bar.line_drawn[1] > _ctl.ship_bar.line_drawn[2]:
		out = "beside the Exchange the ship bar says '%s', caps %s, drawn %s" % [_ctl.crew_line().text, _ctl.ship_bar.line_caps, _ctl.ship_bar.line_drawn]
	elif arena.match_rules.home_base(int(_me.team)).display_name() != "Outpost":
		out = "an Outpost is called '%s'" % arena.match_rules.home_base(int(_me.team)).display_name()
	if out == "":
		out = await _exchange_named(st)
	if out == "":
		out = await _exchange_page(int(st.sys))
	_me.system = sys
	return out


## The longest name the generator makes stays whole; one given by hand (24 letters)
## gives way to the key, which stands nowhere else (lessons, 29 Dec).
func _exchange_named(st: Dictionary) -> String:
	var was: String = st.name
	var bar: Control = _ctl.ship_bar
	for n: Array in [["Mormormor Exchange", "AT MORMORMOR EXCHANGE"], ["Wwwwwwwwwwwwwwwwwwwwwwww Exchange", "AT THE EXCHANGE"]]:
		st.name = n[0]
		await _wait(1.2)
		if bar.line_drawn.is_empty() or bar.line_drawn[0] != n[1] + CrewLine.TRADE or bar.line_caps != ["Y"] or bar.line_drawn[1] > bar.line_drawn[2]:
			st.name = was
			return "at '%s' the ship bar draws %s with caps %s" % [n[0], bar.line_drawn, bar.line_caps]
	st.name = was
	return ""


## Its page: a frame only round what works now, and no window half under it.
func _exchange_page(sys: int) -> String:
	var hud: Control = arena.economy.view.hud
	var other: Node = arena.ships[arena.spawn_design(1 - int(_me.team), "Dart", _me.global_position + Vector3(150, 0, -500), 0.0, 0, {}, sys)]
	_me.target_id = other.ship_id
	await _wait(2.0)
	var split: Control = _ctl._split
	var before: bool = split._holders[1].visible
	Storage.current.store(_me.ship_id).clear()
	Storage.current.put(_me, "ferrite_ore", 5.0)
	hud._panel.visible = true
	hud._refresh_panel()
	await _wait(0.8)
	await _snap("exchange_page")
	var page: Rect2 = hud._panel.get_global_rect()
	var out := ""
	var sells: Array = hud._list.find_children("*", "Button", true, false).filter(func(b): return b.text.begins_with("Sell ") and not b.is_queued_for_deletion())
	var words: Array = hud._list.find_children("*", "Label", true, false).map(func(l): return l.text)
	if hud._list.find_children("*", "Button", true, false).any(func(b): return b.disabled):
		out = "the Exchange draws a button that does nothing now"
	elif sells.size() != 1 or not "none aboard" in words:
		out = "one kind aboard, and %d can be sold (%s)" % [sells.size(), words]
	elif not before:
		out = "a ship stands 520 m off, and there is no target window to look at"
	elif split._holders[1].visible and page.intersects(split._holders[1].get_global_rect()):
		out = "the Exchange's page lies on the target window"
	hud._panel.visible = false
	await _wait(0.8)
	if out == "" and not split._holders[1].visible:
		out = "the Exchange's page is shut, and the target window stays away"
	Storage.current.store(_me.ship_id).clear()
	_me.target_id = 0
	other.alive = false
	arena.ships.erase(other.ship_id)
	other.queue_free()
	return out


## The Core from their vault to ours, each step in the reader's words, one
## clock, and the way out with it never through a fire (vision, 24 Dec).
func _core_words() -> String:
	_hold = Callable()
	var rules: Node = arena.match_rules
	var gh: Control = rules._hud
	var ov: Control = _ctl._crew_overlay
	var team := int(_me.team)
	var foe: Node = rules.home_base(1 - team)
	var name: String = Clarity.TEAM_NAMES[1 - team]
	var was: Dictionary = rules.cores[1 - team].duplicate(true)
	var spot: Vector3 = _me.global_position
	var sys := int(_me.system)
	_me.set_meta("tutorial_safe", true)
	var far := [600.0]
	_hold = func() -> void:
		_me.velocity = Vector3.ZERO
		_me.system = foe.system
		_me.global_position = foe.global_position + Vector3(0, 0, foe.radius + _me.radius + far[0])
		arena.crew[1].hp = Defs.CREW_HP
	var vault: int = foe.types.find("vault")
	arena._put_on_foot(1, foe.ship_id, ShipInterior.tile_center(ShipInterior.nearest_walkable(foe, foe.cells[vault])))
	arena._sync_crew.rpc(arena.crew)
	await _wait(1.0)
	_press("use", true)
	await _wait(2.0)
	var row: String = _ctl._prompt_text() if _ctl.has_method("_prompt_text") else ""
	var note: String = str(_ctl.plates.now.get("text", ""))
	await _snap("core_taking")
	var t := 0.0
	while rules.core_on(1) < 0 and t < 15.0:
		await _wait(0.2)
		t += 0.2
	_press("use", false)
	var out := ""
	if "Taking" in note:
		out = "taking the Core is told a second time: '%s'" % note
	elif rules.core_on(1) < 0:
		out = "the Core never came loose (row '%s')" % row
	await _wait(1.0)
	var line: String = "\n".join(gh.core_drawn)
	if out == "" and not ("YOU CARRY THE %s CORE: out through an outer room" % name in line and "is too far: 600 m, must be within 150 m" in line):
		out = "with the Core in my arms and the ship 600 m off I read '%s'" % line
	await _snap("core_carried")
	far[0] = 60.0
	await _wait(0.8)
	line = "\n".join(gh.core_drawn)
	if out == "" and not "your ship is close enough" in line:
		out = "the ship is 60 m off, and I read '%s'" % line
	if out == "" and not ov.job_said.begins_with("OUT"):
		out = "the way out is '%s'" % ov.job_said
	if out == "":
		out = _way_past_fire(foe, ov)
	# Aboard, in the vault, and stolen from us: whose it is and one clock.
	arena._put_in_seat(1, _me.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	far[0] = 3000.0
	for step: Array in [["carried", _me.ship_id, team, "%s CORE aboard your ship" % name], ["captured", 0, team, "%s CORE held by your team" % name]]:
		rules.cores[1 - team].merge({"state": step[0], "carrier": step[1], "base": 0 if step[1] != 0 else rules.home_base(team).ship_id, "holder": step[2], "countdown": 296.0}, true)
		rules._sync_all()
		await _wait(0.6)
		line = "\n".join(gh.core_drawn)
		if out == "" and not (line.begins_with(step[3]) and line.count("breaks in") == 1 and not "Core was taken" in gh.next_drawn):
			out = "%s: I read '%s' and NEXT '%s'" % [step[0], line, gh.next_drawn]
	# Held in our vault: its mark stands from afar, never on our own ship at that dock.
	var ours: Node = rules.home_base(team)
	rules.cores[1 - team].pos = ours.global_position
	rules._sync_all()
	for step: Array in [[2500.0, "%s CORE" % name], [20.0, ""]]:
		_hold = func() -> void:
			_me.velocity = Vector3.ZERO
			_me.system = ours.system
			_me.global_position = ours.global_position + Vector3(0, 0, ours.radius + _me.radius + step[0])
		await _wait(1.5)
		await _snap("core_vault_%d" % step[0])
		if out == "" and (gh.way_said != step[1] or (arena.economy.docked_base(_me) != null) != (step[1] == "")):
			out = "%d m from the vault with their Core its mark says '%s', not '%s'" % [step[0], gh.way_said, step[1]]
	if out == "" and MatchRules.in_minutes(300.0) + MatchRules.in_minutes(260.0) != "5 min4:20 min":
		out = "a time reads %s" % MatchRules.in_minutes(260.0)
	rules.cores[1 - team] = was
	rules._sync_all()
	_hold = Callable()
	_me.system = sys
	_me.global_position = spot
	await _wait(1.0)
	return out


## In a fight a cloud's name stands only where your ship could be in it within
## 10 s; in calm flight as before (vision, 25 Dec).
func _region() -> String:
	var g = arena.galaxy
	var s: Dictionary = g.system(int(_me.system))
	var f: Dictionary = {}
	for q: Dictionary in s.features:
		if CloudShape.is_cloud(q) and GalaxyGen.static_cloud(q) and PhenomenaArt.REGION_NAME.has(str(q.kind)) and (f.is_empty() or q.radius > f.radius):
			f = q
	if f.is_empty():
		return "no cloud in this system to look at"
	var word: String = PhenomenaArt.REGION_NAME[str(f.kind)]
	var others: Array = s.features.filter(func(q): return str(q.kind) == str(f.kind))
	var clear := func(rel: Vector3, reach: float) -> bool:   # none of that kind within reach
		return others.all(func(q): return not Galaxy.region_within(q, f.pos + rel - GalaxyGen.feature_pos(q, 0.0), Vector3.ZERO, reach))
	var spot: Vector3 = _me.global_position
	var reach: float = _me.boost_speed() * Galaxy.STAR_SOON
	# Two places outside it: beyond those 10 s, and well within them.
	var far := Vector3.INF
	var near := Vector3.INF
	for k in 24:
		var way := Vector3(cos(TAU * k / 24.0), 0.0, sin(TAU * k / 24.0))
		for d in range(int(float(f.radius) * 2.5), 0, -100):
			if CloudShape.inside(f, way * d):
				break
			if far == Vector3.INF and clear.call(way * d, reach * 1.5) and not clear.call(way * d, reach * 4.0):
				far = way * d
			if near == Vector3.INF and clear.call(way * d, reach * 0.3) and not clear.call(way * d, reach * 0.6):
				near = way * d
	if far == Vector3.INF or near == Vector3.INF:
		return "no place to look at the %s from (far %s, near %s)" % [word, far, near]
	_me.set_meta("tutorial_safe", true)
	var out := ""
	for step: Array in [[far, false, true], [far, true, false], [near, true, true]]:   # [place, in a fight, its name stands]
		var at: Vector3 = g.to_world(int(_me.system), f.pos + step[0])
		_hold = func() -> void:
			_me.velocity = Vector3.ZERO
			_me.ang_velocity = Vector3.ZERO
			_me.global_position = at
			_me.look_at_from_position(at, g.to_world(int(_me.system), f.pos), Vector3.UP)
			_me.set_meta("foe_hit_t", -100.0)
			if step[1]:
				ShipSystems.mark_foe_hit(_me, 1 - int(_me.team))
		await _wait(0.5)
		_ctl._set_heading_from(_me)
		await _wait(3.0)
		await _snap("region_%s_%s" % ["far" if step[0] == far else "near", "fight" if step[1] else "calm"])
		var stands: bool = g.label_texts().any(func(w): return w.begins_with(word))
		if out == "" and stands != step[2]:
			out = "%s, %s: the name %s is %s (%s)" % ["far off" if step[0] == far else "near it", "in a fight" if step[1] else "in calm flight", word, "there" if stands else "missing", g.label_texts()]
	_hold = Callable()
	_me.set_meta("foe_hit_t", -100.0)
	_me.global_position = spot
	await _wait(1.0)
	return out


## The outer room the arrow leads to is another one, or none, once that one burns.
func _way_past_fire(s: Node, ov: Control) -> String:
	var from: Vector3i = ShipInterior.tile_of(_ctl._walk_pos)
	var old: Dictionary = s.fires.duplicate()
	var out := ""
	for k in 6:   # one after the other
		var to = ov._outer_way(s, from)[0]
		if to == null or Hazards.same_room(s, from, to):
			break
		if Hazards.room_burns(s, to):
			out = "the way out leads into a fire"
			break
		s.fires[to] = 1.0
	s.fires = old
	return out


func _tab(down: bool) -> void:
	var e := InputEventKey.new()
	e.keycode = KEY_TAB
	e.physical_keycode = KEY_TAB
	e.pressed = down
	Input.parse_input_event(e)


## Right after a jump nothing far away "rushes at" you: "71.0 km   TURN AWAY".
func _jumped() -> String:
	_hold = Callable()
	var g = arena.galaxy
	var home: int = _me.system
	var out := ""
	_me.set_meta("tutorial_safe", true)   # some systems have a star that near
	for sys: int in range(g.system_count()).filter(func(k): return k != home).slice(0, 3) + [home]:
		if sys == home:
			g.place(_me, home, g.outpost_pos(_me.team) + Vector3(0, 500, 0))
		else:
			g.place(_me, sys, g.to_world(sys, Vector3(0, 9000, 0)))
		var t := 0.0
		while t < 1.5:
			await get_tree().process_frame
			t += get_process_delta_time()
			for i in _me.types.size():
				if _me.hp[i] < _me.max_hp[i]:
					_me.set_module_hp(i, _me.max_hp[i])
			var w: Dictionary = _ctl._body_warn._w
			if int(w.get("level", 0)) == 2 and float(w.d) > 3000.0:
				out = "%.1f s after a jump it says TURN AWAY from something %d m away" % [t, int(w.d)]
	await _wait(0.5)
	_me.remove_meta("tutorial_safe")
	for i in _me.types.size():   # what the star burned away the next parts need
		_me.set_module_hp(i, _me.max_hp[i])
	return out


## An armed strange seed: what it is, its seconds and one order that can be met,
## in its own room only; its crew elsewhere read the same seconds.
func _seeds() -> String:
	_hold = Callable()
	var I := preload("res://scripts/interior/interior.gd")
	var shots := preload("res://scripts/dev/fab_shots.gd")
	var d: Dictionary = shots.design()
	d.cells = d.cells.duplicate(true) + [["strange_seeder", 5, 0, 0, "", "", 0, false]]
	var was: Array = [_me.ship_id, arena.crew[1].duplicate(true)]
	var hud: Control = _ctl.walk_hud
	var out := ""
	for own in [true, false]:
		var team: int = _me.team if own else 1 - int(_me.team)
		var s: Node = arena.ships[arena.spawn_design(team, "Seeder", _me.global_position + Vector3(0, 900 if own else 1500, 0), 0.0, 0, d)]
		var i: int = s.types.find("strange_seeder")
		var at: Vector3 = I.tile_center(I.nearest_walkable(s, s.cells_of(i)[0]))
		var far: Vector3 = I.tile_center(I.nearest_walkable(s, I.seat_tile(s, "helm")))
		arena._put_on_foot(1, s.ship_id, at)
		arena._sync_crew.rpc(arena.crew)
		await _wait(1.5)
		var side := "own" if own else "boarder"
		var told := {}
		for step: Array in [["door", 16.4, at], ["at", 16.4, at], ["late", 0.0 if own else 5.0, at], ["fire", 16.4, at], ["far", 16.4, far]]:
			if step[1] <= 0.0:
				continue
			s.fires.clear()
			if step[0] == "door" and own:
				continue
			arena._put_on_foot(1, s.ship_id, step[2])
			var to: Vector3 = s.cell_pos(i) - at
			_ctl._walk_yaw = PI / 2.0 if step[0] == "door" else atan2(-to.x, -to.z)
			arena._sync_crew.rpc(arena.crew)
			s.seed_part = i
			s.seed_t = 1000.0
			if step[0] == "door" or step[0] == "fire":   # called off, armed again: the old news goes
				_ctl._show_notice("STRANGE SEED: called off")
			await _wait(0.6)
			if step[0] == "far" and own:
				arena._warn_team(team, "STRANGE SEED ARMED", Boarding.SEED_LINE % 20)
			if step[0] == "fire":
				s.fires[I.tile_of(at)] = 0.6
			s.seed_t = step[1]
			await _wait(0.15)
			await _snap("seed_%s_%s" % [side, step[0]])
			told[step[0]] = [hud.seed_drawn.duplicate(true), hud.run_said.duplicate(), hud.run_drawn.has_area(), hud.seed_row.has_area(),
				hud.rows_drawn.map(func(r): return r[0]) + ([hud.air_drawn[1][0]] if step[0] == "fire" and not hud.air_drawn.is_empty() else []) + ([_ctl._crew_overlay.job_said] if step[0] == "fire" and hud.leaving else []), _ctl._notice.text if _ctl._notice.modulate.a > 0.5 else "", ceili(s.seed_t)]
			if step[0] == "at":   # the key does what the plate says
				var key := "use" if own else "fix"
				var whole: float = s.hp[i]
				_press(key, true)
				await _wait(0.4)
				_press(key, false)
				await _wait(0.1)
				if s.seed_part == i if own else s.hp[i] >= whole:
					out = "%s at the seed: the key on the plate does nothing" % side
			print("  a seed, %s %s: %s" % [side, step[0], told[step[0]]])
		s.seed_part = -1
		await _wait(0.3)
		var want: Array = [Keybinds.label("use"), "call it off"] if own else ["HOLD " + Keybinds.label("fix"), "break it"]
		if out != "":
			pass
		elif not own and told.door[1] != ["", "turn to it to break it"]:
			out = "a boarder at the seed who faces a door is told %s" % [told.door[1]]
		elif told.values().any(func(q): return "called off" in q[5]):
			out = "'called off' stands beside an armed seed: %s" % [told]
		elif told.at[1] != want or not told.at[0][0].begins_with("STRANGE SEED ARMED   1") or not told.at[2] or told.at[3]:
			out = "an armed seed's room tells %s %s" % [side, told.at]
		elif told.at[4].any(func(l): return "strange seed" in l or "the SEEDER" in l):
			out = "the key of the plate stands below a second time: %s" % [told.at[4]]
		elif not own and (told.late[1] != ["", "too late: leave this system"]):
			out = "with 5 s left a boarder is told %s" % [told.late[1]]
		elif told.fire[2] or not told.fire[3]:
			out = "with a fire in the room the seed's small row is gone (%s): %s" % [side, told.fire]
		elif not own and not str(told.fire[4][-1]).begins_with("AIR"):
			out = "a boarder in a fire is not led out of the room, R puts nothing out on an enemy ship: %s" % [told.fire[4]]
		elif not told.far[0].is_empty():
			out = "%s far from the seed reads the plate of its room" % side
		elif own and told.far[5] != "STRANGE SEED ARMED: " + Boarding.SEED_LINE % told.far[6] and told.far[5] != "STRANGE SEED ARMED: " + Boarding.SEED_LINE % (told.far[6] + 1):
			out = "its crew elsewhere read '%s' at %d s" % [told.far[5], told.far[6]]
		elif own and _ctl._notice.modulate.a > 0.5 and "ARMED" in _ctl._notice.text and str(_ctl.plates.now.get("text", "")) != "":
			out = "the line about the seed stays after it was called off"
		elif hud.seed_drawn.size() > 0:
			out = "the plate stays after the seed was called off"
		if out != "":
			break
	arena.crew[1].merge(was[1], true)
	arena._sync_crew.rpc(arena.crew)
	await _wait(0.5)
	return out


## Your system turns to strange matter (vision, 29 Dec): everybody in it reads the
## count, large, then small on the YOU plate, the card the same; whoever comes in
## later too; the last minute once more only without a shield; then that it has turned.
func _star_line() -> String:
	var ph: Node = arena.galaxy.phenomena
	var g = arena.galaxy
	var sys := int(_me.system)
	var team := int(_me.team)
	var plate := func() -> String: return str(_ctl.plates.now.get("text", "")) if _ctl._notice.modulate.a > 0.5 and _ctl._notice.visible else ""
	var read := []
	var watch := func(secs: float) -> void:
		var till: float = arena._time + secs
		while arena._time < till:
			var now: String = plate.call()
			if ("STRANGE MATTER" in now or "to strange" in now or "into strange" in now) and (read.is_empty() or read[-1] != now):
				read.append(now)
			await _wait(0.1)
	var card := func() -> String:
		for l: Array in arena.match_rules._hud.card_lines(sys, team):
			if "STRANGE MATTER" in str(l[0]):
				return str(l[0])
		return ""
	var small := func() -> String: return _ctl._body_warn._seed_line
	var large := func() -> bool: return str(plate.call()).begins_with(StrangeWarn.NAME)
	var out := ""
	_calm_own()
	ph.seed_system(sys, -1)
	await watch.call(2.0)
	await _snap("strange_begins", true)
	if read.size() != 1 or not read[0].begins_with("STRANGE MATTER IN 6 min · leave this system\n" + StrangeWarn.SAFE) or not StrangeWarn.HOME in read[0]:
		out = "a seed goes off at home: %s" % [read]
	await watch.call(4.0)
	if out == "" and not large.call():
		out = "after 6 s '%s' stands in its place" % plate.call()
	await watch.call(5.0)
	await _snap("strange_runs", true)
	if out == "" and (read.size() != 1 or large.call() or not "STRANGE MATTER IN 6 min" in Clarity.plate_names or small.call() != "STRANGE MATTER IN 6 min" + StrangeWarn.HELD or card.call() != "STRANGE MATTER IN 6 min"):
		out = "8 s later: large %s, you '%s' %s, card '%s'" % [read, small.call(), Clarity.plate_names, card.call()]
	var other: int = g.system(sys).links[0]
	if out == "" and (not ph.away_from(1, other) or ph.away_from(1, sys) or StrangeWarn.you(ph, other, _me) != ""):
		out = "who is not there counts as there, or the other way round"
	# Off to the next system and back at 40 %: read again on arrival.
	var home: Vector3 = _me.global_position
	g.place(_me, other, g.to_world(other, Vector3(0, 600, 0) + g.system(other).get("finds", [{"pos": Vector3(9000, 0, 0)}])[0].pos))
	read.clear()
	await watch.call(3.0)
	if out == "" and (not read.is_empty() or small.call() != ""):
		out = "outside the system the count is read: %s '%s'" % [read, small.call()]
	ph.seeds[sys].at = ph.clock() - float(ph.seeds[sys].dur) * 0.4
	g.place(_me, sys, home)
	await watch.call(4.0)
	if out == "" and (read.size() != 1 or not read[0].begins_with("STRANGE MATTER IN 2 min")):
		out = "whoever comes in at 40 %% reads %s" % [read]
	await watch.call(8.0)
	# The last minute, with a shield: nothing large. Without: once more.
	read.clear()
	ph.seeds[sys].at = ph.clock() - float(ph.seeds[sys].dur) * 0.6 + 58.0
	await watch.call(2.0)
	if out == "" and (not read.is_empty() or not small.call().begins_with("STRANGE MATTER IN 5")):
		out = "behind a shield the last minute says %s, you '%s'" % [read, small.call()]
	var bare := func() -> void:
		for i in _me.shield_arc_hp.size():
			_me.shield_arc_hp[i] = 0.0
			_me._arc_delay[i] = 8.0   # shot down, not only empty: its battery would hold it up
	_hold = bare
	await watch.call(2.0)
	await _snap("strange_last", true)
	if out == "" and (read.is_empty() or not read[0].begins_with("STRANGE MATTER IN 5") or not " s · leave this system" in read[0]):
		out = "without a shield the last minute says %s" % [read]
	await watch.call(8.0)
	for _i in 20:   # its 8 s run by the screen's time, a slow machine's are longer
		if large.call():
			await _wait(0.25)
	if out == "" and (large.call() or not small.call().ends_with(StrangeWarn.ORDER)):
		out = "the last plate stays '%s', you '%s'" % [plate.call(), small.call()]
	_hold = func() -> void:   # else its wind eats the ship the next parts fly
		for i in _me.shield_arc_hp.size():
			_me.shield_arc_hp[i] = _me.arc_max(i)
	# It turns: who has read all that is told too, once.
	read.clear()
	ph.seeds[sys].at = ph.clock() - float(ph.seeds[sys].dur) * 0.6 + 1.0
	await watch.call(16.0)
	if out == "" and (read.filter(func(l): return "has turned" in l).size() != 1 or small.call() != ""):
		out = "its star turns: %s, you '%s'" % [read, small.call()]
	if out == "":
		out = await _strange_bite(sys)
	if out == "":
		out = await _strange_yard()
	if out == "":
		out = await _strange_note(sys)
	ph.seeds.erase(sys)
	ph._star_told.erase(sys)
	_hold = Callable()
	return out


## The wind before the first bite and after it: one true order each time.
func _strange_bite(sys: int) -> String:
	var ph: Node = arena.galaxy.phenomena
	var you := func() -> String: return _ctl._body_warn._burn_line
	var top := func() -> String: return str(_ctl.plates.now.get("text", "")) if _ctl._notice.visible and _ctl._notice.modulate.a > 0.5 else ""
	var keep := _hold
	ph.bench_no_wind = true   # no bite but mine
	_hold = func() -> void:
		for i in _me.shield_arc_hp.size():
			_me.shield_arc_hp[i] = 0.0
			_me._arc_delay[i] = 8.0   # shot down, not only empty: its battery would hold it up
	await _wait(1.0)
	await _snap("strange_wind", true)
	if you.call() != "STRANGELET WIND · raise shields or leave":
		return "in the wind without a shield up: '%s'" % you.call()
	var full := func(part: float, seg: float) -> void:
		for i in _me.shield_arc_hp.size():
			_me.shield_arc_hp[i] = _me.arc_max(i) * part
			_me.store[_me.shield_mods[i]] = seg
	_hold = full.bind(1.0, 4.0)
	await _wait(0.7)
	# Who flies in while a burst runs is told by the same line.
	ph._alerts[sys] = {"kind": "sburst", "until": Defs.game_time() + 15.0}
	await _wait(0.7)
	await _snap("strange_burst", true)
	var burst: String = you.call()
	ph._alerts.erase(sys)
	if not burst.begins_with("STRANGELET BURST in 1") or not burst.ends_with("out of the wind or behind a planet"):
		return "a burst runs, behind a shield: '%s'" % burst
	await _wait(0.6)
	var held: String = you.call()
	_hold = full.bind(1.0, 0.0)
	await _wait(0.6)
	await _snap("strange_low", true)
	var dry: String = you.call()
	_hold = full.bind(0.2, 4.0)
	await _wait(0.6)
	var shot: String = you.call()
	_hold = func() -> void:
		for i in _me.shield_arc_hp.size():
			_me.shield_arc_hp[i] = 0.0
			_me._arc_delay[i] = 8.0   # shot down, not only empty: its battery would hold it up
	if not held.begins_with(PhenomenaArt.STRANGE_WIND_NAME + StrangeWarn.HELD) or held.contains(StrangeWarn.ONE) != StrangeWarn.one_shield(_me.design) or dry != StrangeWarn.LOW or shot != StrangeWarn.LOW:
		return "in the wind behind a shield '%s', its battery empty '%s', shot low '%s'" % [held, dry, shot]
	if arena.economy != null:   # a dry tank takes 60 s: no order then
		arena.economy.jumps_left[_me.ship_id] = 2
	# The wind's clock: it counts for all aboard, and a shield that comes up ends it.
	ph.bench_no_wind = false
	for _i in 16:
		await _wait(0.5)
		if top.call().begins_with(StrangeWarn.NAKED):
			break
	await _snap("strange_clock", true)
	var clock: String = top.call()
	_hold = full.bind(1.0, 4.0)
	await _wait(1.0)
	var back: String = top.call()
	ph.bench_no_wind = true
	# Strange matter aboard and no shield: its own count, out of the wind too.
	_hold = full.bind(0.0, 0.0)
	Storage.current.store(_me.ship_id)["strange_matter"] = 2.0
	for _i in 12:
		await _wait(0.5)
		if top.call().begins_with(StrangeWarn.UNHELD):
			break
	var unheld: String = top.call()
	await _snap("strange_unheld", true)
	Storage.current.store(_me.ship_id).erase("strange_matter")
	await _wait(1.0)
	if not unheld.begins_with(StrangeWarn.UNHELD) or top.call().begins_with(StrangeWarn.UNHELD) or ph.eaten.has(_me.ship_id):
		return "strange matter in the hold and no shield '%s', the hold empty again '%s', eaten %s" % [unheld, top.call(), ph.eaten.has(_me.ship_id)]
	print("  a clock '%s'" % clock)
	if not clock.begins_with(StrangeWarn.NAKED) or clock.contains("jump out") != (ShipSystems.can_jump_size(_me) == "") or back.begins_with(StrangeWarn.NAKED):
		return "the wind's clock without a shield '%s', with one up again '%s'" % [clock, back]
	_hold = func() -> void:
		for i in _me.shield_arc_hp.size():
			_me.shield_arc_hp[i] = 0.0
			_me._arc_delay[i] = 8.0   # shot down, not only empty: its battery would hold it up
	ph.eaten[_me.ship_id] = true
	for _i in 60:   # what stood has its time: a friend's wreck goes before it
		await _wait(0.25)
		if top.call().begins_with(StrangeWarn.BITTEN):
			break
	await _snap("strange_bitten", true)
	var bit: String = top.call()
	var near: Vector3 = _me.global_position
	arena.galaxy.place(_me, sys, near + Vector3(0, 9000, 0))   # nobody near
	await _wait(1.0)
	await _snap("strange_alone", true)
	var alone: String = top.call()
	var c: Dictionary = arena.match_rules.cores[int(_me.team)]
	var was := c.duplicate()
	c.merge({"state": "carried", "carrier": _me.ship_id}, true)
	await _wait(1.0)
	await _snap("strange_core", true)
	var core: String = top.call()
	c.clear()
	c.merge(was)
	arena.galaxy.place(_me, sys, near)
	ph.eaten.erase(_me.ship_id)
	_hold = keep
	await _wait(1.0)
	var over: String = top.call()
	if over.contains(TopPlates.WRECK):
		over = ""
	ph.bench_no_wind = false
	if bit != StrangeWarn.BITTEN + StrangeWarn.OFF + "\n" + StrangeWarn.CREEPS or alone != StrangeWarn.BITTEN + StrangeWarn.NO_WAY or not StrangeWarn.CORE_STAYS in core or StrangeWarn.BITTEN in over:
		return "being eaten: near a friend '%s', alone '%s', with the Core '%s', whole again '%s'" % [bit, alone, core, over]
	return ""


## What an earlier part broke or shot at would speak meanwhile.
func _calm_own() -> void:
	_hold = Callable()
	_me.set_meta("foe_hit_t", -100.0)
	_me.set_meta("last_fire", -100.0)
	for i in _me.types.size():
		_me.set_module_hp(i, _me.max_hp[i])
	for i in _me.shield_arc_hp.size():
		_me.shield_arc_hp[i] = _me.arc_max(i)


## The field that turned says on the map what it asks of a crew, before anybody flies in.
func _strange_note(sys: int) -> String:
	var ph: Node = arena.galaxy.phenomena
	var f: Dictionary = StrangeField.pick(ph, sys)
	if f.is_empty():
		return "no field to turn"
	StrangeField.turn(ph, f)
	ph.strange_field = f
	var gh: Control = arena.match_rules._hud
	gh.map_mode = 1
	_tab(true)
	await _wait(0.6)
	for m: Array in gh.note_marks:
		if m[1] == "STRANGE MATTER FIELD":
			get_viewport().warp_mouse(m[0])
	await _wait(0.5)
	await _snap("strange_note", true)
	var said: String = gh.note_said
	var named: bool = gh._ml_log.any(func(l): return l[0] == StrangeField.NAME)
	_tab(false)
	gh.map_mode = 0
	ph.strange_field = {}
	if not named:
		return "the field that turned has no name on the map"
	return "" if said.ends_with(StrangeField.CREW) else "the field that turned says '%s'" % said


## The yard of a home that has turned asks once more before a ship without a shield;
## a bot never prints one.
func _strange_yard() -> String:
	var econ: Node = arena.economy
	if econ == null:
		return ""
	var team := int(_me.team)
	var page: Control = econ.view.hud._yard
	econ.prints.clear()
	econ.set_materials(econ.yard_of(team), {"ferrite": 5000.0, "volatiles": 2000.0})
	page.open()
	page.selected = "Dart"
	page._press_print("Dart")
	await _wait(0.5)
	await _snap("strange_yard", true)
	var asked: bool = econ.prints.is_empty() and page._sure == ["Dart", "NO SHIELD"]
	page._press_print("Dart")
	await _wait(0.3)
	var done: bool = econ.prints.size() == 1
	econ.prints.clear()
	page.selected = "Shell"
	page._press_print("Shell")
	await _wait(0.3)
	await _snap("strange_yard_one", true)
	# A dear one short of money: the warnings and "you earn the rest in" share the room.
	var purse: float = econ.arena.match_rules.team_scrip(team) if econ.arena.match_rules.has_method("team_scrip") else -1.0
	econ.set_materials(econ.yard_of(team), {"ferrite": 100.0, "volatiles": 20.0})
	page.selected = "Vanguard"
	await _wait(0.5)
	await _snap("strange_yard_dear", true)
	print("  the yard short of money: purse %.0f" % purse)
	econ.set_materials(econ.yard_of(team), {"ferrite": 5000.0, "volatiles": 2000.0})
	page.selected = "Shell"
	var shielded: bool = econ.prints.size() == 1
	econ.prints.clear()
	print("  a bot's Shell: ", TeamBot._lives(econ, team, "Shell"), " ", TeamBot.stopped("Shell"), " ", econ.quote(team, "Shell"))
	var bot: Array = [TeamBot._try(econ, team, "Dart", false), TeamBot._try(econ, team, "Shell", false), TeamBot._living(econ, team, Designs.CATEGORIES.Farming)]
	econ.prints.clear()
	page.visible = false
	if not asked or not done or not shielded or bot != [false, true, ["Reclaimer"]]:
		return "the yard of a turned home: asks %s, prints then %s, one with a shield at once %s, a bot [Dart, Shell, farmers] %s" % [asked, done, shielded, bot]
	return ""


## A new system says one line about itself, then one line for all finds; a known
## one its name and type; in a fight only the name, small, the rest after it
## (vision, 24 Dec; specs/arrival-plan.md).
func _arrives() -> String:
	_hold = Callable()
	var quiet := 0
	while quiet < 30:   # the part before this one may still be speaking
		quiet = quiet + 1 if _ctl._notice.modulate.a <= 0.05 and str(_ctl.plates.now.get("text", "")) == "" else 0
		await get_tree().process_frame
	var g = arena.galaxy
	var team: int = _me.team
	var home: int = _me.system
	var there := -1
	for k in g.system_count():
		if k != home and not g.system(k).get("finds", []).is_empty():
			there = k
	if there < 0:
		return "no other system with a find in this galaxy"
	g.known[team][there] = 0   # a part before this one may have been there
	arena.economy.finds._opened.erase(there)   # and its finds were told then
	var more: Dictionary = g.system(there).finds[0].duplicate()   # always two at least
	more.pos += Vector3(200, 0, 0)
	g.system(there).finds.append(more)
	var name: String = str(g.system(there).name).to_upper()
	var said: Array = []   # [what, from, until]
	var watch := func(secs: float, shot: String) -> void:
		var t := 0.0
		var taken := false
		while t < secs:
			await get_tree().process_frame
			t += get_process_delta_time()
			var now: String = _ctl._notice.text if _ctl._notice.modulate.a > 0.5 else ""
			if not Clarity.side_notices.is_empty():
				now += " + %d small ones" % Clarity.side_notices.size()
			var w: Dictionary = _ctl._body_warn._w
			if t < 3.0 and int(w.get("level", 0)) == 2 and float(w.d) > 3000.0:
				now += " + TURN AWAY at %d m" % int(w.d)
			if said.is_empty() or said[-1][0] != now:
				said.append([now, t, t])
			said[-1][2] = t
			var names: Array = g.label_texts().filter(func(l: String) -> bool: return " · " in l)
			if t > 0.2 and t < 4.5 and names.size() > 2:
				now += " + the names %s" % [names]
				said.append([now, t, t])
			if not taken and now != "":
				taken = true
				await _snap(shot)
			elif " FINDS" in now and shot != "":
				shot = ""
				await _snap("arrives_finds")
	var spot: Vector3 = g.to_world(there, more.pos) + Vector3(0, 250, 0)   # clear of every gate (one says what SPACE does) and star
	_me.set_meta("foe_hit_t", -100.0)   # the last part's fight is over: into one it only whispers
	_me.set_meta("last_fire", -100.0)
	for i in _me.types.size():   # nor what the last part broke: NO AIR holds the line back
		_me.set_module_hp(i, _me.max_hp[i])
	for q in _me.air:
		_me.air[q] = 100.0
	g.place(_me, there, spot)
	await watch.call(14.0, "arrives_new")
	print("  names once settled: ", g.label_texts())
	print("  a new system: ", said)
	# A survey bought before may pay out meanwhile: news of its own.
	var lines := said.filter(func(l): return l[0] != "" and not l[0].begins_with("SCOUTING: Survey of ") and not " IS A WRECK" in l[0])
	# A ship an earlier part shot up may end just now: its line cuts in, ours comes back.
	if lines.size() > 1 and lines[0][0] == lines[1][0]:
		lines[1][1] = lines[0][1]
		lines.remove_at(0)
	if lines.size() != 2 or not lines[0][0].begins_with(name + " · ") or not " FINDS" in lines[1][0] or not "map" in lines[1][0]:
		return "a new system says %s (in a fight %s, danger up %s, own last act %.0f s ago)" % [lines, Clarity.fight_now, [_ctl._body_warn.now_words(), _ctl.walk_hud.air_drawn, _ctl.walk_hud.run_drawn, _me.display_name(), _me.breaches], Defs.game_time() - ShipSystems.last_action(_me)]
	if lines[0][2] - lines[0][1] < 4.0:
		return "the line about a new system goes after %.1f s" % (lines[0][2] - lines[0][1])
	said.clear()
	g.place(_me, home, g.outpost_pos(team) + Vector3(0, 500, 0))
	await watch.call(8.0, "arrives_known")
	lines = said.filter(func(l): return l[0] != "" and not l[0].begins_with("SCOUTING: Survey of "))
	if lines.size() != 1 or not lines[0][0].begins_with(str(g.system(home).name).to_upper() + " · ") or lines[0][2] - lines[0][1] > 4.5:
		return "a known system says %s" % [lines]
	# Into a fight: only the name, small; the line itself once it is over.
	said.clear()
	_hold = func() -> void: _me.set_meta("foe_hit_t", Defs.game_time())
	_hold.call()
	g.place(_me, there, spot)
	await _wait(1.0)
	await _snap("arrives_fight")
	if _ctl.plates.aside.get("text", "") != name or _ctl._notice.modulate.a > 0.5 and _ctl._notice.text.begins_with(name):   # (a survey's reward may stand there)
		return "arriving into a fight says '%s', small '%s'" % [_ctl._notice.text, _ctl.plates.aside.get("text", "")]
	_hold = Callable()
	return ""


## Whether dust lies within 3 km ahead of or behind a place: there SHIFT's row speaks of the dust.
func _gritty(at: Vector3) -> bool:
	var sys: Dictionary = arena.galaxy.system(int(_me.system))
	for k in range(-15, 16):
		if Phenomena.grit_at(sys, at + Vector3(0, 0, k * 200.0) - sys.get("offset", Vector3.ZERO), arena.galaxy.phenomena.clock()):
			return true
	return false


## Held before a real rock for four seconds: the line stands the whole time.
func _rock() -> String:
	var at := Vector3.INF
	var r := 0.0
	for i in arena.rocks.size():
		if i < arena.rock_info.size() and int(arena.rock_info[i].get("system", -1)) == int(_me.system) and arena.rocks[i][1] > maxf(r, 25.0) and not _gritty(arena.rocks[i][0]):
			at = arena.rocks[i][0]
			r = arena.rocks[i][1]
	if at == Vector3.INF:
		return "no rock clear of dust in this system"
	var spot := at + Vector3(0, 0, r + _me.radius + 8.0)
	var place := [spot]
	arena.galaxy.place(_me, int(_me.system), spot)
	_hold = func() -> void:
		_me.global_position = place[0]
		_me.global_basis = Basis.IDENTITY
		_me.ang_velocity = Vector3.ZERO
	_me.velocity = Vector3.ZERO
	_ctl._set_heading_from(_me)
	_shift(true)
	for i in 240:
		await get_tree().process_frame
		if _me.cruise:
			break
	await _wait(1.0)
	var said := {}
	for i in 60:
		await _wait(0.05)
		said[_ctl._pilot_hud.shift_words] = true
	await _snap("rock_ahead")
	var row: Rect2 = Clarity.travel_row_rect
	if row.position.y < _ctl._volley_bar.global_position.y:
		return "the saw ship's key row %s stands over the weapon bar" % row
	if said.keys() != [ShipSystems.ROCK_NOTE]:
		return "held by a rock at %.0f m/s (cruise %s) the row reads %s" % [_me.velocity.length(), _me.cruise_state, said.keys()]
	place[0] = at + Vector3(0, 6000.0, 0)   # the rock is behind: it cruises again
	arena.galaxy.place(_me, int(_me.system), place[0])
	await _wait(1.5)
	var after: String = _ctl._pilot_hud.shift_words
	await _snap("rock_gone")
	# With a Core aboard: the reason, for as long as it holds the cruise back.
	var mr: Node = arena.match_rules
	var mine: Dictionary = mr.cores.get(int(_me.team), {}).duplicate()
	Net.settings.carrier_cruise = 0.5
	mr.cores[int(_me.team)] = mine.merged({"state": "carried", "carrier": _me.ship_id}, true)
	await _wait(0.4)
	var slow: String = _ctl._pilot_hud.shift_words
	await _snap("core_aboard")
	Net.settings.carrier_cruise = 0.42
	await _wait(0.3)
	var odd: String = _ctl._pilot_hud.shift_words
	mr.cores[int(_me.team)] = mine
	Net.settings.carrier_cruise = 0.0
	if slow != "CORE ABOARD: half cruise" or odd != "CORE ABOARD: slower cruise":
		_shift(false)
		return "a cruise with a Core aboard reads '%s', at 42 %% '%s'" % [slow, odd]
	_shift(false)
	_hold = Callable()
	await _wait(3.0)
	_me.velocity = Vector3.ZERO
	return "" if after == "CRUISING" else "no rock ahead any more, and the row reads '%s'" % after


func _hook_words() -> String:
	var plain := "[CLICK] fire the hook, 260 m"
	var k: int = _me.types.find("hook")
	if k < 0:
		return "the Sawfish has no hook"
	_me.online.fill(1)
	await _wait(0.5)
	if _ctl.tool_line(_me, "helm") != plain:
		return "without a grinder the hook reads '%s'" % _ctl.tool_line(_me, "helm")
	var h: int = range(_me.types.size()).filter(func(i): return _me.types[i] in ["hull", "armor"]).front()
	var was: String = _me.types[h]
	_me.types[h] = "grinder"
	_hold = func() -> void: _me.online.fill(1)
	await _wait(0.5)
	var bar: Control = _ctl._volley_bar
	var line: String = bar.tool_now
	var note := Rect2(bar.global_position + bar.note_rect.position, bar.note_rect.size)
	await _snap("hook_grinder")
	var row: Rect2 = Clarity.travel_row_rect
	_me.hook_on = "man:77"
	var man: String = _ctl.tool_line(_me, "helm")
	_me.hook_on = ""
	_me.types[h] = was
	_hold = Callable()
	if line != plain + ": bites the tile it hits, or takes hold of a person":
		return "with a grinder the hook reads '%s'" % line
	if note.intersects(row) or note.intersects(Clarity.own_ship_rect) or note.position.x < 4.0 or note.end.x > get_viewport().get_visible_rect().size.x - 4.0:
		return "the hook's words %s lie on the key row %s or the ship %s" % [note, row, Clarity.own_ship_rect]
	if not man.begins_with("HOOK HOLDS SOMEBODY") or "[E]" in man:
		return "with somebody on the hook it reads '%s'" % man
	return ""


func _foe(design: String, at: Vector3, plan := DesignLib.get_design(design)) -> Node:
	var id: int = arena.spawn_ship_at(1 - int(_me.team), design, plan, at, 0.0, int(_me.system))
	# A stand-in at its helm: without one its systems switch off.
	arena.crew[900 + id] = {"team": 1 - int(_me.team), "ship": id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0}
	await _wait(0.5)
	return arena.ships.get(id)


## A fight at your own base, and with Tab anywhere: what stands at the top never
## lies under the team store's plate (24 Dec: BOARDERS IN THE ... was half hidden).
func _store() -> String:
	var base: Node = arena.economy.team_bases(int(_me.team))[0]
	var at: Vector3 = base.global_position - Vector3(0, 0, base.radius + _me.radius + 20.0)   # docked, nose away from it
	var foe: Node = await _foe("Ranger", at + Vector3(0, 0, -420))
	foe.set_meta("tutorial_safe", true)
	_me.set_meta("tutorial_safe", true)
	var drives: Array = range(_me.types.size()).filter(func(i: int) -> bool: return Defs.MODULES[_me.types[i]].has("jump"))
	var dead := [false]
	_hold = func() -> void:
		for i: int in (drives if dead[0] else []):   # (the dock mends it at once)
			_me.hp[i] = 0.0
		_me.velocity = Vector3.ZERO
		_me.ang_velocity = Vector3.ZERO
		_me.global_position = at
		_me.global_basis = Basis.IDENTITY
		_me.target_id = foe.ship_id
		ShipSystems.mark_foe_hit(_me, 1 - int(_me.team))
		foe.velocity = Vector3.ZERO
		foe.inputs = {}
		foe.global_position = at + Vector3(0, 0, -420)
	await _wait(2.0)
	for tab: bool in [false, true]:
		var e := InputEventKey.new()
		e.keycode = KEY_TAB
		e.physical_keycode = KEY_TAB
		e.pressed = tab
		Input.parse_input_event(e)
		await _wait(0.6)
		for text: String in ["BOARDERS IN THE CHEAP CANNON", "JUMP DRIVE BROKEN: you cannot jump, go there and hold R"]:
			var drive: bool = text.begins_with("JUMP")   # really broken: the row under the plate must know it (vision, 28 Dec)
			dead[0] = drive
			await _wait(1.0 if drive else 0.0)
			_ctl.plates.now = {}
			_ctl._show_notice(text)
			_ctl._shot_incoming = true
			await _wait(0.5)
			var row: String = _ctl._pilot_hud.space_words
			if drive and row != "no jump: drive broken" or not drive and not row.begins_with("emergency jump"):
				return "'%s' stands, and SPACE says '%s'" % [text, row]
			await _snap("store_%s%s" % ["tab_" if tab else "", text.get_slice(" ", 0).to_lower()])
			var where := "at the base%s" % (", with Tab" if tab else "")
			if Engine.get_process_frames() - Clarity.store_frame > 6 or not Clarity.fight_now:
				return "%s: no fight or no store plate, nothing tested" % where
			var n := Clarity.notice_now()
			if not n.has_area():
				return "%s '%s' does not stand" % [where, text]
			for r: Rect2 in [Clarity.store_plate, Clarity.incoming_now, Clarity.tab_info_rect if tab else Rect2(), Clarity.core_line_rect if tab else Rect2()] + Clarity.card_windows:
				if r.intersects(n):
					return "%s '%s' %s lies on %s" % [where, text, n, r]
			if arena.economy.view.hud.brief == tab or not tab and Clarity.store_plate.size.y > 50.0:
				return "%s: the store plate is %s, cut down: %s" % [where, Clarity.store_plate, arena.economy.view.hud.brief]
			if Clarity.incoming_now.intersects(Clarity.store_plate):
				return "%s INCOMING %s lies on the store %s" % [where, Clarity.incoming_now, Clarity.store_plate]
			if drive:
				dead[0] = false
				for i: int in drives:
					_me.hp[i] = _me.max_hp[i]
			_ctl.plates.now = {}
			await _wait(0.2)
	# Whole but switched off: no hand is sent to mend it.
	var held: Callable = _hold
	_hold = func() -> void:
		held.call()
		for i: int in drives:
			_me.ion_t[i] = 6.0
			_me.ion_emp[i] = 1
	await _wait(1.2)
	await _snap("store_drive_off")
	var off_row: String = _ctl._pilot_hud.space_words
	_hold = held
	for i: int in drives:
		_me.ion_t[i] = 0.0
		_me.ion_emp[i] = 0
	if not off_row.begins_with("no jump: drive off by "):
		return "the drive is switched off, and SPACE says '%s'" % off_row
	var up := InputEventKey.new()
	up.keycode = KEY_TAB
	up.physical_keycode = KEY_TAB
	Input.parse_input_event(up)
	_ctl._shot_incoming = false
	# "Y or Esc closes": Esc shuts the panel and opens no menu over it.
	var eh: Control = arena.economy.view.hud
	var menu: Node = arena.get_children().filter(func(c): return c is GameMenu).front()
	for panel: Control in [eh._yard, eh._panel]:
		panel.visible = true
		await _wait(0.2)
		for down: bool in [true, false]:
			var esc := InputEventKey.new()
			esc.keycode = KEY_ESCAPE
			esc.physical_keycode = KEY_ESCAPE
			esc.pressed = down
			Input.parse_input_event(esc)
		await _wait(0.3)
		if panel.visible or menu.is_open():
			return "Esc at an open panel: panel open %s, menu open %s" % [panel.visible, menu.is_open()]
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_hold = Callable()
	arena.crew.erase(900 + foe.ship_id)
	foe.global_position += Vector3(0, 0, -20000)
	await _wait(4.5)
	return ""


## The answer hangs on the last target alone, never on where the nose points.
## An empty supply says what it takes from the pilot, and that is true: a dry
## cockpit stops the guns, not the ship; only dry thrusters all round do.
func _dry() -> String:
	var full: PackedFloat32Array = _me.store_max.duplicate()
	var drives: Array = range(_me.types.size()).filter(func(i): return Defs.family(_me.types[i]) == "thruster")
	var brain: Array = range(_me.types.size()).filter(func(i): return _me.types[i] in Defs.BRAINS)
	_hold = Callable()   # what an earlier part left empty is no part of this one, nor is its warning
	_me.store = full.duplicate()
	await _wait(1.0)
	_ctl.plates.waiting.clear()
	_ctl.plates.now = {}
	_ctl._notice.text = ""
	for c: Array in [[drives.slice(0, 1), "1 of %d THRUSTERS EMPTY: the ship is slower" % drives.size(), true],
			[drives, "THRUSTERS EMPTY: the ship hardly moves", false], [drives + brain, "THRUSTERS EMPTY: the ship hardly moves", false]]:
		_ctl.supply_bars._crit_told = ""
		_hold = func() -> void:
			var s := full.duplicate()
			for i: int in c[0]:
				s[i] = 0.0
			_me.store = s
		var said := ""
		for i in 24:   # other news may come first
			await _wait(0.25)
			said = _ctl._notice.text
			if said.begins_with(c[1]):
				break
		_me.simulate(0.016, arena)
		var push: float = _me.fwd_accel
		var flies: bool = push > Defs.DRIFT_ACCEL * 2.0
		_hold = Callable()
		_me.store = full.duplicate()
		await _wait(0.5)
		_ctl._notice.text = ""
		if not said.begins_with(c[1]):
			return "dry %s: the notice reads '%s'" % [c[1], said]
		if flies != c[2]:
			return "'%s', and its push forward is %.1f" % [c[1], push]
	# The pilot holds SHIFT and the ship crawls: the row says why and what to do
	# (QA, 25 Dec: CRUISING at 2 m/s for minutes), and is itself again with a battery.
	_ctl.goal_read = 99.0   # how to win has been read: it would follow this line at the top
	_ctl.plates.waiting.clear()
	_ctl.plates.now = {}   # who I am, at a match's start: cut off by the warning it would come back over it
	_ctl.plates.drop(Objectives.WIN)
	var ph: Control = _ctl._pilot_hud
	for c: Array in [[4.0, "stand up, bring a battery (4 ready)"], [0.0, "a battery is being made"], [-1.0, ""]]:
		_hold = func() -> void:
			_me.store = full.duplicate()
			if c[0] >= 0.0:
				for i: int in drives:
					_me.store[i] = 0.0
				_me.reactor_store = c[0]
		if c[0] == 4.0:
			_ctl.supply_bars._crit_told = ""
			_ctl.supply_bars._crit_was = ""
		_shift(true)
		for i in 5:   # a picture taken holds the clock: a wait alone may pass in one frame
			await get_tree().process_frame
		await _wait(0.6)
		if c[0] >= 0.0 and not _ctl.plates.now.is_empty():
			_ctl.plates.now.until += 4.0   # the pictures take its time
		var top: String = _ctl._notice.text if _ctl._notice.modulate.a > 0.1 else ""
		await _snap("dry_row_%d" % int(c[0]))
		var row: String = ph.shift_words + " | " + ph.row_words
		# The line at the top tells the same, also when it began with other counts.
		var says: String = {4.0: "(4\u00a0ready)", 0.0: "No battery ready yet"}.get(c[0], "")
		# In a fight (an earlier part can leave one) SHIFT boosts, and the top says why not.
		var boost_says: bool = _me.shift_boost and top.begins_with("BOOST: no thruster")
		if c[0] < 0.0 and "THRUSTERS" in top or says != "" and not boost_says and not (top.begins_with("THRUSTERS EMPTY") and says in top):
			_hold = Callable()
			return "dry_row_%d: the row says '%s' and the top '%s'" % [int(c[0]), row, top]
		_shift(false)
		await _wait(0.4)
		if ("THRUSTERS EMPTY" in ph.shift_words) != (c[0] >= 0.0) or c[1] != "" and not c[1] in row or c[0] >= 0.0 and "CRUISING" in row:
			_hold = Callable()
			return "SHIFT held, thrusters dry %s, %d ready: the row says '%s'" % [c[0] >= 0.0, int(c[0]), row]
	# With an enemy near a third key joins them: still under the guns (29 Dec: over your
	# ship, its left end on the ship bar).
	var foe: Node = await _foe("Bomber", _me.global_position - _me.global_basis.z * 300.0)
	_hold = func() -> void:
		_me.store = full.duplicate()
		for i: int in drives:
			_me.store[i] = 0.0
		_me.reactor_store = 4.0
	await _wait(1.5)
	await _snap("dry_row_foe")
	var three := "%s | %s at %s" % [ph.shift_words, ph.row_words, ph._row_back]
	var off: bool = not "emergency jump" in ph.row_words or not "bring a battery" in ph.row_words
	var lies: bool = ph._row_back.position.x < _ctl.ship_bar.position.x + _ctl.ship_bar.size.x or ph._row_back.intersects(Clarity.own_ship_now()) or ph._row_back.position.y < _ctl._volley_bar.global_position.y
	print("[hints] thrusters dry, an enemy near: ", three)
	foe.alive = false
	arena.ships.erase(foe.ship_id)
	foe.queue_free()
	_hold = Callable()
	_me.store = full.duplicate()
	if off or lies:
		return "thrusters dry with an enemy near, the row %s: %s" % ["misses a key" if off else "is off its place", three]
	await _wait(0.5)
	var bad := await _no_battery(full, brain[0])
	return bad if bad != "" else await _nearly_dry(full, brain[0])


## The pilot's guns without a battery: one order, over the guns, whole on the
## screen, its key in it; each tile shows the sign, nothing else says it.
func _no_battery(full: PackedFloat32Array, cockpit: int) -> String:
	var bar: Control = _ctl._volley_bar
	var out := ""
	for ready: float in [4.0, 0.0]:
		_hold = func() -> void:
			_me.store = full.duplicate()
			_me.store[cockpit] = 0.0
			_me.reactor_store = ready
		var told := 0.0
		for i in 12:
			await _wait(0.25)
			if "battery" in _ctl._notice.text and not "THRUSTERS" in _ctl._notice.text and _ctl._notice.modulate.a > 0.1:   # the last case's plate may still go
				told += 0.25
		await _snap("no_battery_%d" % int(ready))
		var src: String = _ctl.supply_bars.source_name(_me)
		var want := "NO BATTERY: [F] stand up, fetch one at the %s (4 ready)" % src if ready > 0.0 else "NO BATTERY: the %s is making one" % src
		if bar.head_now != want:
			out = "without a battery, %d ready, the guns' title reads '%s'" % [int(ready), bar.head_now]
		elif bar.signs_now == 0 or bar.tiles_now.values().any(func(w: String) -> bool: return "NO BATTERY" in w):
			out = "without a battery the tiles read %s, %d with the sign" % [bar.tiles_now.values(), bar.signs_now]
		elif told > 0.0 or "attery" in _ctl.ship_bar._foot:
			out = "the battery is told again: at the top %.1f s, under the ship bar '%s'" % [told, _ctl.ship_bar._foot]
		if out != "":
			break
	if out == "":
		out = await _friend_brings(full, cockpit)
	_hold = Callable()
	_me.store = full.duplicate()
	return out


## A friend with a battery, or on the way to one, is named, and the chip says
## the same; sat down, struck down, or led to another dry machine with it, the
## old order is back at once.
func _friend_brings(full: PackedFloat32Array, cockpit: int) -> String:
	var bar: Control = _ctl._volley_bar
	var a: Node = _ctl.arena
	var over: Control = _ctl._crew_overlay
	var order := "NO BATTERY: [F] stand up, fetch one at the %s (4 ready)" % _ctl.supply_bars.source_name(_me)
	var brings := "NO BATTERY: Ben brings one"
	var goes := "NO BATTERY: Ben goes for one · [F] go yourself"
	var gun: String = (_me.seats().filter(func(q): return q != "helm") + ["gun1"])[0]
	var cab: Vector3 = ShipInterior.tile_center(ShipInterior.nearest_walkable(_me, _me.cells[cockpit]))
	# The machine farthest from the cockpit that is in use and eats batteries.
	var fed: Array = range(_me.types.size()).filter(func(i): return i != cockpit and _me.store_max[i] > 0.0 and Supply.kind(_me.types[i]) == "energy" and over._used(_me, i))
	fed.sort_custom(func(i, k): return ShipInterior.tile_center(_me.cells[i]).distance_to(cab) > ShipInterior.tile_center(_me.cells[k]).distance_to(cab))
	var other: int = fed[0]
	var aft: Vector3 = ShipInterior.tile_center(ShipInterior.nearest_walkable(_me, _me.cells[other]))
	var left := [1.0]   # what is left in the other machine
	Net.players[89] = "Ben"
	_hold = func() -> void:
		_me.store = full.duplicate()
		_me.store[cockpit] = 0.0
		_me.store[other] = full[other] * left[0]
		_me.reactor_store = 4.0
	var out := ""
	# what, batteries, sits, dead, where, the other machine's share, the line, the chip
	for c: Array in [["carries", 1, false, 0.0, cab, 1.0, brings, "HAS A BATTERY"], ["free", 0, false, 0.0, cab, 1.0, goes, "on foot"],
			["beside a machine half full", 1, false, 0.0, aft, 0.5, brings, "HAS A BATTERY"], ["beside a dry machine", 1, false, 0.0, aft, 0.0, order, "HAS A BATTERY"],
			["dead", 1, false, 5.0, cab, 1.0, order, ""], ["free again", 0, false, 0.0, cab, 1.0, goes, "on foot"], ["sits", 0, true, 0.0, cab, 1.0, order, "GUN"]]:
		left[0] = c[5]
		a.crew[89] = {"team": _me.team, "ship": _me.ship_id if c[2] else 0, "seat": gun if c[2] else "", "walk": 0 if c[2] else _me.ship_id, "hp": Defs.CREW_HP, "dead": c[3], "carry": c[1], "item": {}}
		a.avatar_pos[89] = [_me.ship_id, c[4], 0.0]
		await _wait(0.6)
		if c[0] in ["carries", "free"]:
			await _snap("friend_" + c[0])
		var chip: String = _ctl.ship_bar.chip_low.get(89, "")
		print("[hints] a friend %s: '%s', the chip '%s'" % [c[0], bar.head_now, chip])
		if bar.head_now != c[6] or c[7] != "" and not c[7] in chip or c[2] and "on foot" in chip:
			out = "a friend %s: the guns' title reads '%s' and the chip '%s'" % [c[0], bar.head_now, chip]
			break
	a.crew.erase(89)
	a.avatar_pos.erase(89)
	Net.players.erase(89)
	return out


## A hook in your hull: who holds you, beside the bite and whole on the screen,
## or on the chip, never on both.
func _held() -> String:
	var foe: Node = await _foe("Wasp", _me.global_position + _me.global_basis * Vector3(60, 0, -120))
	var k: int = range(_me.types.size()).filter(func(i): return _me.types[i] in ["hull", "armor"]).front()
	var said := "ship:%d:%d" % [_me.ship_id, k]
	var rh: Control = _ctl.get_tree().root.find_children("*", "Control", true, false).filter(func(c): return "held_at" in c).front()
	var out := ""
	var thrower: int = range(foe.types.size()).filter(func(i): return Defs.MODULES[foe.types[i]].get("weapon", "") == "hook" or "hook" in foe.types[i]).front()
	_ctl._show_notice("THEIR HOOK IS OFF: the line snapped")   # and the next one bites
	for aside: float in [60.0, -200.0]:
		_hold = func() -> void:
			foe.hook_on = said
			foe.hook_mod = thrower   # (without a thrower and a long line the game lets go each step, and says so)
			foe.hook_len = 300.0
			foe.global_position = _me.global_position + _me.global_basis * Vector3(aside, 0, -120)
		await _wait(1.5)
		await _snap("held_%d" % int(absf(aside)))
		var chip: bool = _ctl.walk_hud.chips_drawn.any(func(c): return str(c).begins_with("HOOKED BY"))
		var at: Rect2 = rh.held_at
		var frame := get_viewport().get_visible_rect()
		if at.has_area() == chip:
			out = "held by a hook: the words at the bite %s, the chip %s" % [at, chip]
		elif at.has_area() and (not frame.encloses(at) or at.intersects(Clarity.own_ship_rect) or not rh.held_said.begins_with("HOOK")):
			out = "'%s' at %s, the ship at %s" % [rh.held_said, at, Clarity.own_ship_rect]
		elif ([_ctl.plates.now] + _ctl.plates.waiting).any(func(e): return str(e.get("text", "")).begins_with("THEIR HOOK IS OFF")):
			out = "a hook holds us and the plate still says '%s'" % _ctl.notice_now()
		if out != "":
			break
	_hold = Callable()
	foe.hook_on = ""
	arena.crew.erase(900 + foe.ship_id)
	foe.global_position += Vector3(0, 0, -20000)
	await _wait(1.0)
	return out


## Two shots left: the pilot's guns ask for more; at three and at none they do not.
func _nearly_dry(full: PackedFloat32Array, cockpit: int) -> String:
	var bar: Control = _ctl._volley_bar
	var out := ""
	for c: Array in [[3.0, ""], [2.0, "2"], [1.0, "1"], [0.0, ""]]:
		_hold = func() -> void:
			_me.store = full.duplicate()
			_me.store[cockpit] = c[0]
		await _wait(1.0)
		var said: Array = bar.lows.values()
		await _snap("shots_left_%d" % int(c[0]))
		if (c[1] == "") != said.is_empty() or said.any(func(w: String) -> bool: return not w.begins_with(c[1])):
			out = "with %d shots left the guns say %s" % [int(c[0]), said]
			break
	_hold = Callable()
	_me.store = full.duplicate()
	return out


func _cloaked() -> String:
	var at: Vector3 = _me.global_position + Vector3(0, 6000, 0)   # out of the Outpost's guns: a hit ends a cloak
	var foe: Node = await _foe("Ranger", at + Vector3(0, 0, -500))
	foe.types[foe.types.find("control")] = "cloak"
	var way := [Basis.IDENTITY]
	var gap := [420.0]   # closer than FIGHT_RANGE, farther than a cloak is seen
	_hold = func() -> void:
		_me.velocity = Vector3.ZERO
		_me.ang_velocity = Vector3.ZERO
		_me.global_position = at
		_me.global_basis = way[0]
		foe.velocity = Vector3.ZERO
		foe.inputs = {}
		foe.online.fill(1)
		foe.global_position = at + Vector3(0, 0, -gap[0])
	_ctl._set_heading_from(_me)
	await _wait(1.0)
	_me.remove_meta("foe_hit_t")
	var open := ShipSystems.shift_fight(_me, arena)
	# Cloaked, but never locked by us: no word of it.
	Cloak.start(foe, arena)
	await _wait(Cloak.FADE + 0.6)
	if not Cloak.hides(foe, _me.team):
		return "the Ranger did not cloak (%s)" % Cloak.why_not(arena, foe)
	# Nor does Shift give it away: no fight for the key, the lights or a respawn.
	await _wait(ShipSystems.FIGHT_LINGER)
	if not open or ShipSystems.shift_fight(_me, arena) or Clarity.fight_now or Respawn.fighting(arena, _me):
		return "cloaked at 420 m: a fight before %s, after %s (%s), on screen %s" % [open, ShipSystems.shift_fight(_me, arena), ShipSystems._fight_why(_me, arena), Clarity.fight_now]
	gap[0] = 500.0
	await _wait(0.2)
	await _right_click()
	if _ctl._notice.text != "No enemy in sight to lock on to":
		return "a ship never locked is given away: '%s'" % _ctl._notice.text
	Cloak.end(foe, arena, "still")
	foe.cloak = Cloak.OFF
	await _wait(1.0)
	await _right_click()
	if _me.target_id != foe.ship_id or not _ctl.pilot_locked():
		return "the Ranger in the open is not locked on (%d)" % _me.target_id
	Cloak.start(foe, arena)
	await _wait(Cloak.FADE + 0.6)
	for turn: float in [0.0, PI]:
		way[0] = Basis(Vector3.UP, turn)
		_ctl._set_heading_from(_me)
		await _wait(0.5)
		_ctl._notice.text = ""
		await _right_click()
		if _ctl._notice.text != "%s is CLOAKED: nothing to lock on to" % Sides.opens(foe):
			return "turned by %d degrees a right click reads '%s' (cloak %d, %.0f s left, lost lock %d, locked %s)" % [roundi(rad_to_deg(turn)), _ctl._notice.text, foe.cloak, foe.cloak_t, _me.cloak_lock, _ctl.pilot_locked()]
		if turn == 0.0:
			await _snap("cloaked_right_click")
			var over: Array = arena.galaxy.name_faults()
			if not over.is_empty():
				return over[0]
			# The same click while a star is about to kill you: the answer comes at
			# once, at the key row, never over the danger plate (vision, 24 Dec).
			var warn: Control = _ctl._body_warn
			warn._scan = 60.0
			warn._w = {"kind": "STAR", "name": "Kera", "line": "corona", "d": 212.0, "secs": 5.0, "level": 2, "pos": Vector3.ZERO, "deadly": true, "land": false}
			_ctl._notice.modulate.a = 0.0
			await _wait(0.2)
			await _right_click()
			await _snap("cloaked_danger")
			if _ctl.notice_now() != "" or not _ctl.answer_rect.has_area() or not str(_ctl.plates.aside.get("text", "")).contains("CLOAKED"):
				return "the CLOAKED answer under a danger plate: top '%s', key row %s %s" % [_ctl.notice_now(), _ctl.plates.aside, _ctl.answer_rect]
			warn._scan = 0.0
			_ctl.plates.aside = {}
			await _wait(0.5)
	_hold = Callable()
	arena.crew.erase(900 + foe.ship_id)
	foe.queue_free()
	arena.ships.erase(foe.ship_id)
	await _wait(0.5)
	return ""


## Nobody in sight, then somebody is while the line still stands: it goes, and
## the next click locks, also on one behind you.
func _nobody() -> String:
	var at: Vector3 = _me.global_position
	var way := [Vector3(0, 0, -Clarity.SIGHT_RADIUS - 300.0)]
	var foe: Node = await _foe("Ranger", at + way[0])
	_hold = func() -> void:
		_me.velocity = Vector3.ZERO
		_me.ang_velocity = Vector3.ZERO
		_me.global_position = at
		_me.global_basis = Basis.IDENTITY
		foe.velocity = Vector3.ZERO
		foe.inputs = {}
		foe.global_position = at + way[0]
	for spot: Vector3 in [Vector3(-135, 0, 0), Vector3(0, 0, 135)]:
		way[0] = Vector3(0, 0, -Clarity.SIGHT_RADIUS - 300.0)
		if _ctl.pilot_locked():
			await _right_click()
		_me.target_id = 0
		_ctl._set_heading_from(_me)
		await _wait(1.0)
		await _right_click()
		if not _ctl.notice_now().begins_with("No enemy in sight to lock on to") or _ctl.pilot_locked():
			return "nobody in sight, a right click reads '%s'" % _ctl.notice_now()
		await _snap("nobody_in_sight")
		way[0] = spot
		await _wait(0.8)
		if not foe.visible:
			return "a Ranger at 135 m is not in sight"
		await _snap("somebody_in_sight")
		if _ctl.notice_now().begins_with("No enemy in sight"):   # other news may take its place
			return "a Ranger at 135 m and the line still reads '%s'" % _ctl.notice_now()
		await _right_click()
		if not _ctl.pilot_locked() or _me.target_id != foe.ship_id:
			return "a Ranger 135 m off at %s is not locked on" % spot
	# The longest form, in fog, right after a ship slipped out of sight: on the
	# screen, on one line. Its window goes with it; should one stand at the right
	# all the same, there is room for the whole line beside it.
	_fog = 600.0
	if _ctl.pilot_locked():
		await _right_click()
	way[0] = Vector3(-135, 0, 0)
	await _wait(1.5)
	var cards := Clarity.card_windows.duplicate()
	if cards.is_empty():
		return "a Ranger at 135 m has no window"
	_me.target_id = 0
	way[0] = Vector3(0, 0, -900)
	await _wait(0.15)
	await _right_click()
	await _snap("nobody_in_fog")
	if _ctl.notice_now() != "No enemy in sight to lock on to · you see only 600 m here":
		return "in fog a right click reads '%s'" % _ctl.notice_now()
	var plate: Rect2 = _ctl._notice.get_global_rect()
	var vs := get_viewport().get_visible_rect()
	if not vs.encloses(plate) or _ctl._notice.get_line_count() != 1:
		return "in fog the line stands at %s on %d lines" % [plate, _ctl._notice.get_line_count()]
	for card: Rect2 in Clarity.card_windows:
		if card.intersects(plate):
			return "in fog the line %s lies on a target window %s" % [plate, card]
	var blocks: Array[Rect2] = []
	blocks.append_array(cards)
	blocks.append_array(Clarity.hud_blocks.filter(func(b: Rect2) -> bool: return b.size.x < vs.size.x * 0.6 and not b.intersects(plate)))
	var room: Vector2 = _ctl.notice_span(plate.position.y, plate.size.y - 12.0, plate.size.x, vs.size.x, blocks)
	if room.y - room.x < plate.size.x:
		return "beside the target window %s there is room from %d to %d, the line needs %d" % [cards, room.x, room.y, plate.size.x]
	print("[hints] in fog: line %s, windows %s now, %s before, room beside it %s" % [plate, Clarity.card_windows, cards, room])
	_fog = 0.0
	_hold = Callable()
	arena.crew.erase(900 + foe.ship_id)
	foe.queue_free()
	arena.ships.erase(foe.ship_id)
	await _wait(0.5)
	return ""


## Locked on with a side shown, the pilot's fixed guns pass the target by: the
## bar offers no click, says why, and names R only while R does something. So
## with the crew's guns: a grey cap, never white. A gun keeps its name.
func _side_on() -> String:
	var out: String = await _side_shown()
	if out != "":
		return out
	var was: int = await _board("Vanguard")
	var gunners: Array = Array(_me.seats()).filter(func(q: String) -> bool: return q.begins_with("gun"))
	for k in gunners.size():
		arena.crew[950 + k] = {"team": _me.team, "ship": _me.ship_id, "seat": gunners[k], "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
		Net.players[950 + k] = "Anna"
	arena._sync_crew.rpc(arena.crew)
	await _wait(1.5)
	out = await _side_shown()
	for k in gunners.size():
		arena.crew.erase(950 + k)
		Net.players.erase(950 + k)
	await _leave(was)
	return out


## A gun that does not reach the target never looks ready: a dark tile under the
## grey cap. All of them short: the head says it; one of them: its own tile does.
## The key row stands low in every ship, never over what you fly to (vision,
## 28 Dec: it lay across the rock, the Exchange and the gate).
## "HOLD SHIFT cruise": a newcomer holds Shift and nothing else (28 Dec: it stood
## still under the word CRUISING). It flies off; with S held too it does not.
## An enemy Outpost near me: with a gun left SHIFT boosts, without one it cruises and
## the row says so; for all else beside it the fight goes on (vision, 29 Dec).
func _dead_base() -> String:
	var base: Node = arena.match_rules.home_base(1 - int(_me.team))
	if base == null:
		return "there is no enemy Outpost"
	var was: int = await _board("Ranger")
	var s: Node = _me
	var home: int = int(s.system)
	s.system = base.system
	var out_way: Vector3 = (base.global_position - (arena.galaxy.system(base.system).offset as Vector3)).normalized()
	var at: Vector3 = base.global_position + out_way.cross(Vector3.UP).normalized() * (base.radius + s.radius + 250.0)
	var left := [1]
	var pin := [true]
	_hold = func() -> void:
		var n := 0
		for i in base.types.size():
			if DesignLib.is_weapon(base.types[i]):
				n += 1
				base.hp[i] = base.max_hp[i] if n <= left[0] else 0.0
		s.set_meta("foe_hit_t", -100.0)   # (its shots at me are a fight of their own)
		for i in s.types.size():
			s.hp[i] = s.max_hp[i]
		for id in arena.ships:   # their ships near it are a fight of their own, too
			var o: Node = arena.ships[id]
			if o != base and o.team != s.team and o.global_position.distance_to(at) < 9000.0:
				o.global_position += Vector3(0, 12000, 0)
		if pin[0]:
			s.global_position = at
			s.velocity = Vector3.ZERO
			s.global_basis = Basis.looking_at((at - base.global_position).normalized(), Vector3.UP)
	await _wait(1.0)
	_ctl._set_heading_from(s)
	var out := ""
	for guns: int in [1, 0]:
		left[0] = guns
		pin[0] = true
		await _wait(4.0)
		var row: String = _ctl._pilot_hud.shift_words
		var fight: bool = ShipSystems.in_fight(s, arena)
		pin[0] = false
		_shift(true)
		await _wait(3.0)
		var state: int = s.cruise_state
		await _snap("dead_base_%d" % guns)
		print("[hints] Outpost with %d gun(s): '%s', held '%s', cruise state %d, %d m/s, %d m off, a fight for all else %s, why '%s'" % [guns, row, _ctl._pilot_hud.shift_words, state, s.velocity.length(), s.global_position.distance_to(base.global_position), fight, ShipSystems._fight_why(s, arena)])
		_shift(false)
		if out == "" and (guns == 1) != (state == 0):
			out = "an Outpost with %d gun(s) beside me: SHIFT reads '%s', cruise state %d" % [guns, row, state]
		if out == "" and guns == 0 and not row.begins_with("cruise"):
			out = "a dead Outpost beside me: SHIFT reads '%s'" % row
		if out == "" and not fight:
			out = "beside an enemy Outpost with %d gun(s) the fight is over for everything" % guns
	s.system = home
	await _leave(was)
	return out


func _shift_alone() -> String:
	var was: int = await _board("Ranger")
	_me.velocity = Vector3.ZERO
	_ctl._set_heading_from(_me)
	await _wait(1.0)
	var out := ""
	for back: bool in [false, true]:
		var from: Vector3 = _me.global_position
		var nose: Vector3 = -_me.global_basis.z
		if back:
			_press_key(KEY_S, true)
			await _wait(1.0)
			from = _me.global_position
		_shift(true)
		await _wait(4.0)
		var far: float = (_me.global_position - from).dot(nose)
		print("[hints] shift alone%s: %d m ahead in 4 s, %d m/s, cruise state %d, row '%s'" % [" with S" if back else "", far, _me.velocity.length(), _me.cruise_state, _ctl._pilot_hud.shift_words])
		_shift(false)
		_press_key(KEY_S, false)
		if not back and (far < 150.0 or not _ctl._pilot_hud.shift_words.begins_with("CRUIS")):
			out = "SHIFT held alone: %d m in 4 s under the words '%s'" % [far, _ctl._pilot_hud.shift_words]
		if back and far > 60.0:
			out = "SHIFT with S flies ahead, %d m" % far
		var let_go: float = _me.velocity.length()
		await _wait(0.4)
		if not back and (_me.velocity.length() > let_go or (_me.inputs.get("helm", {}).get("move", Vector3.ZERO) as Vector3) != Vector3.ZERO):
			out = "SHIFT let go at %d m/s, and it still pushes: %d m/s" % [let_go, _me.velocity.length()]
		var t := 0.0
		while _me.velocity.length() > 3.0 and t < 8.0:
			await _wait(0.2)
			t += 0.2
	# The old rules hold with Shift alone: cruise ends at the system's edge and at dust, and says so.
	var g = arena.galaxy
	var sys: int = g.ship_system(_me)
	var sd: Dictionary = g.system(sys)
	var ways := [["edge", sd.offset + Vector3(1, 0, 0) * (g.Gen.radius_of(sd) * g.EDGE_STOP - 1500.0), Vector3(1, 0, 0), "no cruise: leaving"]]
	var clock: float = g.phenomena.clock()
	for k in 24 * 30 * 8:   # the first dust with 3 km of free way before it
		var from2 := Vector3.RIGHT.rotated(Vector3.UP, TAU * (k % 24) / 24.0) * float(g.Gen.radius_of(sd)) * (0.05 + 0.03 * (k / 24 % 30))
		var way := Vector3.RIGHT.rotated(Vector3.UP, TAU * ((k * 7 + k / 720 * 3) % 24) / 24.0)
		if Phenomena.grit_at(sd, from2 + way * 3000.0, clock) and range(29).all(func(m): return not Phenomena.grit_at(sd, from2 + way * 100.0 * m, clock)):
			ways.append(["dust", sd.offset + from2, way, "cruise stopped"])
			break
	if out == "" and ways.size() < 2:
		out = "no dust edge found to fly at"
	for w: Array in ways if out == "" else []:
		_me.global_position = w[1]
		_me.velocity = Vector3.ZERO
		_me.look_at(w[1] + w[2] * 1000.0)
		_ctl._set_heading_from(_me)
		await _wait(1.0)
		var hull: float = Array(_me.hp).reduce(func(a, b): return a + b, 0.0)
		_shift(true)
		var top := 0.0
		var said := ""
		var in_grit := 0.0
		var t2 := 0.0
		while t2 < 20.0:
			await _wait(0.1)
			t2 += 0.1
			top = maxf(top, _me.velocity.length())
			if _ctl._pilot_hud.shift_words.begins_with(w[3]) or w[0] == "dust" and _ctl._pilot_hud.shift_words.contains("dust"):
				said = _ctl._pilot_hud.shift_words
				if _me.velocity.length() < 60.0:
					break
			if w[0] == "dust" and Phenomena.grit_at(sd, _me.global_position - sd.offset, clock):
				in_grit = maxf(in_grit, _me.velocity.length())
		for k in 100:   # and who keeps holding it is not carried in
			await _wait(0.1)
			if w[0] == "dust" and Phenomena.grit_at(sd, _me.global_position - sd.offset, clock):
				in_grit = maxf(in_grit, _me.velocity.length())
		var lost: float = hull - Array(_me.hp).reduce(func(a, b): return a + b, 0.0)
		print("[hints] shift alone at the %s: top %d m/s, said '%s' after %.1f s, then %d m/s, cruise state %d, in the grit at most %d m/s, hull lost %d" % [w[0], top, said, t2, _me.velocity.length(), _me.cruise_state, in_grit, lost])
		await _snap("shift_" + w[0])
		if said == "" or top < 150.0 or _me.velocity.length() > 90.0 or _me.cruise_state == 2 or lost > 0.5:
			out = "SHIFT alone at the %s: top %d m/s, '%s', then %d m/s, hull lost %d" % [w[0], top, said, _me.velocity.length(), lost]
		_shift(false)
		await _wait(0.5)
	_me.global_position = arena.ships[was].global_position + Vector3(0, 1600, 0)
	await _leave(was)
	return out


func _press_key(k: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.keycode = k
	e.physical_keycode = k
	e.pressed = down
	Input.parse_input_event(e)


func _key_row() -> String:
	var first: int = _me.ship_id
	var out := ""
	var seen := 0
	for name: String in DesignLib.names():
		await _board(name)
		var mine: Node = _me
		_hold = func() -> void: mine.velocity = Vector3.ZERO
		await _wait(1.2)
		# With a gunner aboard, too: the crew's volleys had that place.
		var bar: Control = _ctl._volley_bar
		var row: Rect2 = Clarity.travel_row_rect
		var own: Rect2 = Clarity.own_ship_rect
		if "gun1" in _me.seats():
			arena.crew[950] = {"team": int(_me.team), "ship": _me.ship_id, "seat": "gun1", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0}
			await _wait(1.2)
			var two: Rect2 = Clarity.travel_row_rect
			await _snap("crew_%s" % name.to_lower().replace(" ", "_"))
			print("[hints] %s with a gunner: key row %s, own ship %s, strip %s" % [name, two, Clarity.own_ship_rect, bar.strip])
			if not is_equal_approx(two.position.y, bar.global_position.y + bar.ROW_Y) or two.intersects(Clarity.own_ship_rect):
				out = "%s with a gunner: the key row %s stands on or over the ship %s" % [name, two, Clarity.own_ship_rect]
			arena.crew.erase(950)
			await _wait(0.6)
		if out != "":
			break
		await _snap("row_%s" % name.to_lower().replace(" ", "_"))
		print("[hints] %s: key row %s, weapon bar %s (%s), own ship %s" % [name, row, bar.get_global_rect(), bar.shows, own])
		if not Clarity.travel_row_on():
			out = "%s: no key row" % name
		elif not Saws.words(_me, arena).is_empty():   # (vision, 28 Dec)
			out = "%s: with nobody there its row speaks of the saw: %s" % [name, Saws.words(_me, arena)]
		elif not is_equal_approx(row.position.y, bar.global_position.y + bar.ROW_Y):
			out = "%s: the key row %s left its place under the weapon bar %s" % [name, row, bar.get_global_rect()]
		elif row.position.y < get_viewport().get_visible_rect().size.y * 0.7 or row.intersects(own):
			out = "%s: the key row %s stands high or on the ship %s" % [name, row, own]
		seen += 1
		await _leave(first)
		mine.queue_free()
		arena.ships.erase(mine.ship_id)
		if out != "":
			break
	return out if out != "" or seen > 9 else "only %d ships looked at" % seen


## News over the sunlit side of a moon (vision, 28 Dec): it reads on every frame
## it stands, and it leaves too quickly to be a grey line on a grey world.
func _news_bright() -> String:
	var was: int = await _board("Ranger")
	var sy: Dictionary = arena.galaxy.system(int(_me.system))
	var bodies: Array = sy.planets.filter(func(p): return GalaxyGen.ST.PLANETS[p[3]].solid)
	if bodies.is_empty():
		return "no solid world to look at"
	bodies.sort_custom(func(a, b): return int(a[3] in ["moon", "ice"]) > int(b[3] in ["moon", "ice"]))
	var body: Array = bodies[0]
	var sun: Vector3 = -(body[0] as Vector3).normalized()
	var side: Vector3 = sun.cross(Vector3.UP).normalized()
	var at: Vector3 = sy.offset + body[0] + (sun + side * 0.35).normalized() * float(body[1]) * 1.6
	var look := Transform3D(Basis.looking_at(sy.offset + body[0] - at, Vector3.UP), at)
	_hold = func() -> void:
		_me.velocity = Vector3.ZERO
		_me.global_transform = look
	await _wait(4.0)
	var line := "YOUR Mosquito IS A WRECK: go aboard and shut its power core down, or lose it"
	_ctl.plates.now = {}
	_ctl._show_notice(line)
	await _wait(0.5)
	var note: Control = _ctl._notice
	var out := ""
	if _ctl.notice_now() == "" or not "IS A WRECK" in note.text:
		out = "the news does not stand: '%s'" % note.text
	var full: Array = await _reads(note.get_global_rect())
	await _snap("news_bright")
	_ctl.plates.now.until = _ctl._plate_t
	var t := 0.0
	while _ctl.plates.now.get("text", "") == line and t < 3.0:
		await get_tree().process_frame
		t += get_process_delta_time()
	t = 0.0
	while note.modulate.a > 0.05 and _ctl.plates.now.is_empty() and t < 3.0:
		await get_tree().process_frame
		t += get_process_delta_time()
	print("[hints] news over a %s: world %.2f, backing %.2f, contrast %.1f, gone in %.2f s" % [body[3], full[0], full[1], full[2], t])
	if out == "" and full[0] < 0.1:
		out = "the world behind the news is dark (%.2f): nothing tested" % full[0]
	elif out == "" and full[2] < 9.0:
		out = "the news over a bright world has a contrast of %.1f" % full[2]
	elif out == "" and t > 0.35:
		out = "the news leaves as a grey line for %.2f s" % t
	await _leave(was)
	return out


## The way home with their Core leads through a gate: its way mark names it, and
## "JUMP > X" does not stand beside it; every other gate keeps its name.
func _one_gate() -> String:
	var g: Node = arena.galaxy
	var rules: Node = arena.match_rules
	var team := int(_me.team)
	var foe: Node = rules.home_base(1 - team)
	var was: Dictionary = rules.cores[1 - team].duplicate(true)
	var sys := int(foe.system)
	var to: int = g.route(sys, int(rules.home_base(team).system))[0]
	var place := [Transform3D.IDENTITY]
	_hold = func() -> void:
		_me.velocity = Vector3.ZERO
		_me.system = sys
		_me.global_transform = place[0]
	rules.cores[1 - team].merge({"state": "carried", "carrier": _me.ship_id, "holder": -1}, true)
	var out := ""
	for link: int in g.system(sys).links:
		var gate: Vector3 = g.jump_point(sys, link)
		var way: Vector3 = (gate - g.system(sys).offset).normalized().cross(Vector3.UP).normalized()
		place[0] = Transform3D(Basis.looking_at(-way.rotated(Vector3.UP, 0.12), Vector3.UP), gate + way * 9000.0)
		await _wait(2.5)
		var names: Array = g._flat_labels.map(func(it: Array) -> String: return it[0])
		await _snap("one_gate_%s" % ("home" if link == to else "other%d" % link))
		var marked: bool = Clarity.way_gate == g.system(to).name and Engine.get_process_frames() - Clarity.way_gate_frame <= 3
		var named: bool = names.any(func(n: String) -> bool: return n.begins_with("JUMP > %s" % g.system(link).name))
		print("[gate] towards %s (home leads through %s): way mark %s, own name %s" % [g.system(link).name, g.system(to).name, marked, named])
		if out == "" and link == to and not marked:
			out = "the way home has no mark on its gate"
		elif out == "" and named != (link != to):
			out = "the gate to %s: own name %s, home leads through %s" % [g.system(link).name, named, g.system(to).name]
	# With one Core in our vault and another aboard, my way is home, not to the first.
	var mine: Dictionary = rules.cores[1 - team]
	rules.cores.erase(1 - team)
	rules.cores[3] = was.merged({"state": "captured", "holder": team, "base": 0, "countdown": 200.0}, true)
	rules.cores[1 - team] = mine
	var goals: Array = load("res://scripts/galaxy/objectives.gd").compute(arena, g, rules, team, _me).map(func(q): return q.text)
	rules.cores.erase(3)
	print("[gate] two Cores: %s" % [goals])
	if out == "" and (goals.size() != 2 or not str(goals[0]).begins_with("CARRY THE ")):
		out = "a Core aboard and one in our vault, and the goals are %s" % [goals]
	# Beside the gate SPACE is the gate's jump, held or tapped.
	place[0] = Transform3D(Basis.IDENTITY, g.jump_point(sys, to) + Vector3(0, 0, 300))
	await _wait(1.5)
	for held: float in [1.2, 0.15]:
		_press("jump", true)
		await _wait(held)
		_press("jump", false)
		await _wait(0.5)
		print("[gate] SPACE for %.2f s: charge %.3f, emergency %s" % [held, _me.jump_charge, _me.has_meta("jump_emergency")])
		if out == "" and (_me.jump_charge <= 0.0 or _me.has_meta("jump_emergency")):
			out = "beside the gate SPACE held %.2f s gives charge %.3f, emergency %s" % [held, _me.jump_charge, _me.has_meta("jump_emergency")]
		_press("jump", true)   # a tap ends it
		_press("jump", false)
		await _wait(0.6)
	rules.cores[1 - team] = was
	_hold = Callable()
	return out


## A cruise says how far the gate ahead is and when to let go, W S how fast the
## ship flies, and a cloud never takes the gate's name (29 Dec).
func _way_ahead() -> String:
	var g: Node = arena.galaxy
	var ph: Node = _ctl._pilot_hud
	var sys: int = g.ship_system(_me)
	var link: int = g.system(sys).links[0]
	var gate: Vector3 = g.jump_point(sys, link)
	var way: Vector3 = (gate - g.system(sys).offset).normalized().cross(Vector3.UP).normalized()
	var place := [Transform3D.IDENTITY, Vector3.ZERO]
	_hold = func() -> void:
		_me.global_transform = place[0]
		_me.velocity = place[1]
	var out := ""
	for c: Array in [[40000.0, 900.0, "CRUISING · gate 40 km"], [2700.0, 2600.0, "LET GO: gate 2.7 km"], [40000.0, -900.0, "CRUISING"]]:
		place[0] = Transform3D(Basis.looking_at(-way, Vector3.UP), gate + way * float(c[0]))
		place[1] = -way * float(c[1])
		await _wait(0.6)
		var said: String = ph.cruise_words(_me)
		var mark: String = g.gate_label(link, "", _me.global_position.distance_to(gate))
		var speed: String = ph.speed_words(_me)
		print("[way] %s | %s | %s" % [said, mark, speed])
		if out == "" and said != c[2]:
			out = "%d m from the gate at %d m/s the row reads '%s', not '%s'" % [c[0], c[1], said, c[2]]
		elif out == "" and not g.gate_far(c[0]) in mark:
			out = "the gate's mark reads '%s' at %d m" % [mark, c[0]]
	if out == "" and (ph.speed_words(_me) != "back 900 m/s"):
		out = "flying backwards the key reads '%s'" % ph.speed_words(_me)
	# An enemy we see waits at the gate: the cruise isn't slowed there, and the key says so.
	var foe: Node = await _foe("Ranger", gate + way * 1000.0)
	foe.set_meta("tutorial_safe", true)
	var hold_me := _hold
	_hold = func() -> void:
		hold_me.call()
		foe.velocity = Vector3.ZERO
		foe.inputs = {}
		foe.global_position = gate + way * 1000.0   # (near enough to be seen on a map with haze, too)
	for c: Array in [[2700.0, 1200.0, "LET GO: gate 2.7 km · enemy at the gate, no slowing"], [2900.0, 900.0, "CRUISING · gate 2.9 km · enemy at the gate, no slowing"]]:
		place[0] = Transform3D(Basis.looking_at(-way, Vector3.UP), gate + way * float(c[0]))
		place[1] = -way * float(c[1])
		_me.cruise = true
		await _wait(1.0)
		var said: String = ph.cruise_words(_me)
		print("[way] enemy there: %s" % said)
		await _snap("way_ahead_foe")
		if out == "" and said != c[2]:
			out = "an enemy waits at the gate and the row reads '%s', not '%s'" % [said, c[2]]
	_hold = hold_me
	_me.cruise = false
	foe.alive = false
	arena.ships.erase(foe.ship_id)
	foe.queue_free()
	# A cloud hides ships and worlds, never the gate's name.
	place[0] = Transform3D(Basis.looking_at(-way, Vector3.UP), gate + way * 15000.0)
	place[1] = Vector3.ZERO
	_fog = 600.0
	await _wait(1.0)
	var names: Array = g._flat_labels.map(func(it: Array) -> String: return it[0])
	await _snap("way_ahead_cloud")
	_fog = 0.0
	if out == "" and not names.any(func(n: String) -> bool: return n.begins_with("JUMP > ")):
		out = "in a cloud the gate has no name: %s" % [names]
	_hold = Callable()
	return out


## Your Outpost stands behind a gate, in one line with it: the gate keeps its name.
func _gate_named() -> String:
	var g: Node = arena.galaxy
	var sys: int = g.ship_system(_me)
	var base: Node = arena.economy.team_bases(int(_me.team))[0]
	var out := ""
	var seen := 0
	for link: int in g.system(sys).links:
		var gate: Vector3 = g.jump_point(sys, link)
		var way: Vector3 = (gate - base.global_position).normalized()
		var at: Vector3 = gate + way * 15000.0
		var look := Transform3D(Basis.looking_at(-way, Vector3.UP), at)
		_hold = func() -> void:
			_me.velocity = Vector3.ZERO
			_me.global_transform = look
		await _wait(2.5)
		var names: Array = g._flat_labels.map(func(it: Array) -> String: return it[0])
		var gone := 0
		var at_px: Array = []
		for k in 120:   # and it stays, whatever else is named beside it
			await get_tree().process_frame
			var miss: bool = not g._flat_labels.any(func(it: Array) -> bool: return str(it[0]).begins_with("JUMP > %s" % g.system(link).name))
			gone += int(miss)
			for it: Array in g._flat_labels:
				if str(it[0]).begins_with("JUMP > %s" % g.system(link).name) and (at_px.is_empty() or (at_px[-1] - it[1]).length() > 6.0):
					at_px.append(it[1])
		print("[hints] its name was away in %d of 120 frames, stood at %s" % [gone, at_px])
		if out == "" and gone > 0:
			out = "the name of the gate to %s blinks: away in %d of 120 frames" % [g.system(link).name, gone]
		elif out == "" and at_px.size() > 3:
			out = "the name of the gate to %s jumps about: %s" % [g.system(link).name, at_px]
		await _snap("gate_named_%d" % seen)
		print("[hints] towards the gate to %s: %s" % [g.system(link).name, names])
		seen += 1
		if out == "" and not names.any(func(n: String) -> bool: return n.begins_with("JUMP") and str(g.system(link).name).to_lower() in n.to_lower()):
			out = "the gate to %s, 15 km ahead, has no name: %s" % [g.system(link).name, names]
	_hold = Callable()
	return out if seen > 0 else "no gate here"


## In a fight the name of a world that cannot hurt you soon waits for TAB, a near one
## keeps it, and none ever touches your own ship.
func _fog_lifts() -> String:
	var g: Node = arena.galaxy
	var at: Vector3 = _me.global_position + Vector3(0, 4000, 0)
	_hold = func() -> void:
		_me.global_transform = Transform3D(Basis.IDENTITY, at)
		_me.velocity = Vector3.ZERO
	_ctl._set_heading_from(_me)
	var made := []
	for w: Array in [["GAS GIANT · crushing deep inside", Vector3(-4000, 900, -9000)], ["DUST CLOUD · slows you, grit hurts", Vector3(-1500, 3500, -12000)], ["RADIATION · burns the crew", Vector3(2500, 2600, -8000)]]:
		var l := PhenomenaArt.label(w[0], Vector3.ZERO)
		g._roots[g.view_system].add_child(l)
		l.global_position = at + w[1]
		made.append(l)
	var soft := func(e: Array) -> bool: return not str(e[0]).begins_with("JUMP > ") and not "kill" in str(e[0]) and not str(e[0]).begins_with("STAR")
	await _wait(8.0)   # a match just begun names one danger alone
	_fog = 200.0
	await _wait(1.0)
	var out := ""
	var under: Array = g._flat_labels.filter(soft).map(func(e: Array) -> String: return e[0])
	_fog = INF
	var came := {}   # name -> [seconds, place when it was all there]
	var t0 := Time.get_ticks_msec()
	var before := {}
	while Time.get_ticks_msec() - t0 < 4000:
		await get_tree().process_frame
		var fresh := []
		var now := {}
		for e: Array in g._flat_labels:
			now[e[0]] = true
			if not before.has(e[0]) and soft.call(e) and not came.has(e[0]) and not e[0] in under:
				fresh.append(e[0])
				came[e[0]] = [(Time.get_ticks_msec() - t0) / 1000.0, null]
				if out == "" and float(e[7]) > 0.7 and get_process_delta_time() < 0.1:
					out = "%s is there at once, %.0f %%" % [e[0], float(e[7]) * 100.0]
			if came.has(e[0]) and float(e[7]) >= 1.0:
				if came[e[0]][1] == null:
					came[e[0]][1] = e[1]
				elif out == "" and " · " in str(e[0]) and (came[e[0]][1] as Vector2).distance_to(e[1]) > 8.0:
					out = "%s came at %s and stands at %s" % [e[0], came[e[0]][1], e[1]]
		before = now
		if out == "" and fresh.size() > 1 and get_process_delta_time() < 0.1:
			out = "%s came in one frame" % [fresh]
	await _snap("fog_lifted")
	print("[hints] fog lifts: under it %s, then %s" % [under, came])
	if out == "" and came.size() < 2:
		out = "only %s came out of the fog, nothing tested" % [came.keys()]
	_fog = 200.0
	var going := 0
	for k in 20:
		await get_tree().process_frame
		going = maxi(going, g._going.size())
	if out == "" and going == 0:
		out = "the fog closes, and the names are gone in one frame"
	for l: Node in made:
		l.queue_free()
	_fog = 0.0
	_hold = Callable()
	return out


func _names_wait() -> String:
	var g: Node = arena.galaxy
	var at: Vector3 = _me.global_position + Vector3(0, 2500, 0)
	var foe: Node = await _foe("Dart", at + Vector3(0, 0, -300))
	foe.set_meta("tutorial_safe", true)
	var gap := [300.0]
	_hold = func() -> void:
		_me.velocity = Vector3.ZERO
		_me.global_transform = Transform3D(Basis.IDENTITY, at)
		foe.velocity = Vector3.ZERO
		foe.global_position = at + Vector3(0, 0, -gap[0])
	_ctl._set_heading_from(_me)
	var world := PhenomenaArt.label("GAS GIANT · crushing deep inside", Vector3.ZERO)
	g._roots[g.view_system].add_child(world)
	var out := ""
	for row: Array in [["far, a fight", 30000.0, 300.0, false, false], ["far, a fight, TAB", 30000.0, 300.0, true, true], ["near, a fight", 280.0, 300.0, false, true], ["far, peace", 30000.0, 60000.0, false, true], ["second sun, peace", 30000.0, 60000.0, false, true]]:
		if row[0] == "second sun, peace":   # what kills keeps its name, and that touches no ship of yours either
			world.text = "SECOND SUN · burns close, kills on touch"
		gap[0] = row[2]
		# Right behind your own ship on the screen, where the name wants to lie on it.
		await _wait(0.5)
		var cam: Camera3D = _ctl._split._cams[0] if _ctl._split_on() else get_viewport().get_camera_3d()
		var to: Vector3 = (_me.global_position - cam.global_position).normalized()
		world.global_position = cam.global_position + to * float(row[1])
		world.set_meta("body_local", world.position + Vector3(0, -float(row[1]) * 0.02, 0))
		_tab(row[3])
		var said := []
		for _k in 40:
			await _wait(0.2)
			said = g._flat_labels.filter(func(it: Array) -> bool: return str(it[0]) == world.text)
			if _k > 14 and said.is_empty() != row[4]:
				break
		var plate := Rect2()
		if not said.is_empty():
			var size: Vector2 = ThemeDB.fallback_font.get_string_size(said[0][0], HORIZONTAL_ALIGNMENT_LEFT, -1, said[0][3]) + Vector2(12, 4)
			plate = Rect2(said[0][1] - size * 0.5, size)
		await _snap("names_wait_%s" % str(row[0]).replace(", ", "_").replace(" ", "_").to_lower())
		_tab(false)
		var own := Clarity.own_ship_now()
		print("[hints] a gas giant, %s: soon within %d m, fight %s, named %s at %s, own ship %s" % [row[0], _me.boost_speed() * g.STAR_SOON, Clarity.fight_now, not said.is_empty(), plate, own])
		if out == "" and said.is_empty() == row[4]:
			out = "a gas giant, %s: its name stands %s" % [row[0], not said.is_empty()]
		if out == "" and own.intersects(plate.grow(4.0)):
			out = "a gas giant, %s: its name at %s touches your own ship at %s" % [row[0], plate, own]
	world.queue_free()
	_hold = Callable()
	arena.ships.erase(foe.ship_id)
	foe.queue_free()
	await _wait(0.5)
	return out


## The target window shows its ship alone, whole ships beside it stay in the main
## view, and every layer is as before once the window is closed.
func _lone() -> String:
	var at: Vector3 = _me.global_position + _me.global_basis * Vector3(-60, 40, -420)
	var foe: Node = await _foe("Ranger", at)
	var ally: int = arena.spawn_ship_at(int(_me.team), "Dart", DesignLib.get_design("Dart"), at + Vector3(-25, 5, 8), 0.0, int(_me.system))
	var near: Array = [await _foe("Mosquito", at + Vector3(0, 21, 0)), await _foe("Vanguard", at + Vector3(60, -20, -90)), arena.ships[ally]]
	var spots := {foe: foe.global_position, _me: _me.global_position}
	for f in near:
		spots[f] = f.global_position
	for f in spots:
		f.set_meta("tutorial_safe", true)
	_hold = func() -> void:
		for f in spots.keys():
			f.velocity = Vector3.ZERO
			f.ang_velocity = Vector3.ZERO
			f.global_position = spots[f]
	await _wait(1.5)
	_me.target_id = 0
	await _wait(0.5)
	var out := ""
	var split: Control = _ctl._split
	_me.target_id = foe.ship_id
	await _wait(1.2)
	for tab in [false, true]:
		_tab(tab)
		await _wait(0.8)
		await _snap("lone_tab" if tab else "lone")
		if not _ctl._split_on() or split.cards.is_empty() or split.cards[0] != foe:
			out = "no window on the locked ship"
			break
		var card: int = split._cams[1].cull_mask
		var view: int = split._cams[0].cull_mask
		for o in near:
			if out == "" and _pieces(o, card) > 0:
				out = "%d pieces of %s stand in the window of %s" % [_pieces(o, card), o.design.name, foe.design.name]
			if out == "" and _pieces(o, view) < 1:
				out = "%s is gone from the main view" % o.design.name
		if out == "" and _pieces(foe, card) < 1:
			out = "the target is not in its own window"
	# A hit on the ship beside it glows in the main view alone, from its first frame.
	for _k in 3:
		var glow := Node3D.new()
		glow.add_child(MeshInstance3D.new())
		near[0].add_child(glow)
		await get_tree().process_frame
		await get_tree().process_frame
		if out == "" and glow.get_child(0).layers != Clarity.LAYER_FAR:
			out = "what has just joined a ship beside the target stands in its window"
		await _wait(0.13)
		glow.free()
	_tab(false)
	# Parts come and go on the ships beside it, then I jump: the host stood still
	# here for good (QA, 29 Dec: freed nodes were keys of the list of layers).
	var bits: Array[MeshInstance3D] = []
	for round in 7:
		for o in near:
			for _k in 40 if round == 0 else 10:
				var b := MeshInstance3D.new()
				o.add_child(b)
				bits.append(b)
		await _wait(LoneTarget.AGAIN + 0.1)
		for _o in arena.ships.size():   # one ship in a picture is looked through
			await get_tree().process_frame
		if round < 6:
			for _k in 10 * near.size():
				bits.pop_at(randi() % bits.size()).free()
	if out == "" and not bits.all(func(b: MeshInstance3D) -> bool: return b.layers == Clarity.LAYER_FAR):
		out = "a part built beside the target stands in its window"
	var here := int(_me.system)
	var place: Vector3 = _me.global_position
	_hold = Callable()
	arena.galaxy.place(_me, (here + 1) % arena.galaxy.data.systems.size(), Vector3(0, 40000, 0))
	await _wait(1.5)
	if out == "" and not _ctl.lone.moved.is_empty():
		out = "after the jump %d ships are still on another layer" % _ctl.lone.moved.size()
	if out == "" and not bits.all(func(b: MeshInstance3D) -> bool: return b.layers == 1):
		out = "after the jump a part still stands on another layer"
	for b in bits:
		b.free()
	arena.galaxy.place(_me, here, place)
	_me.target_id = 0
	get_viewport().warp_mouse(Vector2(8, 400))
	var left := 1
	for _k in 60:
		await _wait(0.1)
		left = _ctl.lone.moved.size()
		if left == 0 or _ctl._split_on() and not split.cards.is_empty() and split.cards[0] != foe:
			break
	if out == "" and left > 0 and split.cards.is_empty():
		out = "the window is closed and %d ships are still on another layer" % left
	_hold = Callable()
	for f in [foe] + near:
		arena.ships.erase(f.ship_id)
		f.queue_free()
	await _wait(0.5)
	return out


## Your own ship beside the target is not in its window either: it would be cut.
func _lone_own() -> String:
	var at: Vector3 = _me.global_position + _me.global_basis * Vector3(0, 60, -500)
	var was: Vector3 = _me.global_position
	var foe: Node = await _foe("Citadel", at)
	foe.set_meta("tutorial_safe", true)
	_me.set_meta("tutorial_safe", true)
	var place := [at]
	_hold = func() -> void:
		for p in [[foe, at], [_me, place[0]]]:
			p[0].velocity = Vector3.ZERO
			p[0].ang_velocity = Vector3.ZERO
			p[0].global_position = p[1]
	var split: Control = _ctl._split
	var out := ""
	var looked := 0
	var lines := 0
	var over := 0
	for k in 7:
		place[0] = at + Vector3(0, 0, 1).rotated(Vector3.UP, k * 0.9) * (foe.radius * 0.6 + _me.radius + [2.0, 12.0, 30.0, 60.0, 95.0, 5.0, 20.0][k])
		_me.target_id = foe.ship_id
		await _wait(0.7)
		if not _ctl._split_on() or split.cards.is_empty() or split.cards[0] != foe:
			continue
		looked += 1
		await _snap("lone_own_%d" % k)
		if out == "":
			out = await _window_true(split)
			lines += split.aim_drawn.size()
			over += int(split.corners_drawn.any(func(q: Rect2) -> bool: return q.intersects(split._rects[1])))
			out += "" if out == "" else " (place %d)" % k
		var cut := _pieces(_me, split._cams[1].cull_mask)
		if out == "" and cut > 0:
			out = "%d pieces of your own ship stand in the target's window (place %d)" % [cut, k]
		if out == "" and _pieces(_me, split._cams[0].cull_mask) < 1:
			out = "your own ship is gone from the main view (place %d)" % k
	print("[hints] own ship beside the target: %d aim lines, the bracket reached under the window %d times" % [lines, over])
	if out == "" and (lines == 0 or over == 0):
		out = "%d aim lines and %d brackets under the window: both must happen here" % [lines, over]
	if out == "" and looked < 4:
		out = "the target's window was open in %d of 7 places only" % looked
	_me.target_id = 0
	_hold = Callable()
	_me.global_position = was
	arena.ships.erase(foe.ship_id)
	foe.queue_free()
	await _wait(0.8)
	if out == "" and split.cards.is_empty() and _ctl.lone.moved.has(_me.ship_id):
		out = "the window is closed and your ship is still on another layer"
	return out


## Every aim line starts at the YOU arrow, clear of the word; nothing of the
## target's bracket lies on the window's picture.
func _window_true(split: Control) -> String:
	var img: Image = get_viewport().get_texture().get_image()
	var pic: Image = split._subs[1].get_texture().get_image()
	var win: Rect2 = split._rects[1]
	if split._you_at.is_empty() or split._you_line.is_empty():
		return "no YOU arrow in the target's window"
	if not win.encloses(split._you_at[1]) or not win.encloses(split._you_at[0]):
		return "the YOU arrow %s is cut by the window %s" % [split._you_at, win]
	for l: Array in split.aim_drawn:
		if (l[0] as Vector2).distance_to(split._you_line[0]) > 1.0 or not split._you_at[1].grow(2.0).has_point(l[0]):
			return "an aim line starts at %s, the YOU arrow stands at %s" % [l[0], split._you_at[1]]
		if (l[1] as Vector2).distance_to(split._you_line[1]) > split._tile_px(1, split.cards[0]) * split.cards[0].radius * 1.5:
			return "an aim line ends at %s, far from the target at %s" % [l[1], split._you_line[1]]
		for q in 40:
			if split._you_at[0].grow(-3.0).has_point((l[0] as Vector2).lerp(l[1], q / 39.0)):
				return "an aim line runs through the word YOU"
	var scale := Vector2(img.get_size()) / split.size
	var inside := Rect2(win.position + Vector2(5, 40), win.size - Vector2(10, 45))
	for c: Rect2 in split.corners_drawn:
		var part := c.grow(3.0).intersection(inside)
		var n := 0
		for y in range(int(part.position.y), int(part.end.y)):
			for x in range(int(part.position.x), int(part.end.x)):
				var here := img.get_pixelv(Vector2i(Vector2(x, y) * scale))
				var own := pic.get_pixelv(Vector2i((Vector2(x, y) - win.position) * Vector2(pic.get_size()) / win.size))
				n += int(here.get_luminance() > 0.8 and own.get_luminance() < 0.5)
		if n > 12:
			return "the target's bracket lies on its window (%d px at %s)" % [n, part]
	return ""


## Drawn things of a ship that a camera with this mask sees.
func _pieces(n: Node, mask: int) -> int:
	# (A notifier only tells whether its ship is on the screen, it draws nothing.)
	var c := int(n is VisualInstance3D and not n is Light3D and not n is VisibleOnScreenNotifier3D and n.is_visible_in_tree() and n.layers & mask != 0)
	for k in n.get_children():
		c += _pieces(k, mask)
	return c


func _gun_tab() -> String:
	var was: int = await _board("Vanguard")
	arena._put_in_seat(1, _me.ship_id, "gun1")
	arena._sync_crew.rpc(arena.crew)
	var foe: Node = await _foe("Ranger", _me.global_position + Vector3(0, 0, -400))
	foe.set_meta("tutorial_safe", true)
	_me.target_id = foe.ship_id
	Net.players[900] = "Mara"   # with somebody at the helm: NOBODY FLIES stands before the goal
	arena.crew[900] = {"team": _me.team, "ship": _me.ship_id, "seat": "helm", "walk": 0, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
	_tab(true)
	await _wait(2.0)
	await _snap("gun_tab")
	var gh: Control = arena.match_rules._hud
	var win: Rect2 = _ctl._target_view.get_global_rect()
	var out := ""
	if not _ctl._target_view.is_visible_in_tree():
		out = "no target window at the gun with TAB"
	elif gh.global_position.x + Clarity.under_globe_x + gh._under_globe_room() > win.position.x or not gh.chips_now.is_empty() and Clarity.core_line_rect.intersects(win):
		# (in a fight the line may wait for INCOMING: its room is what counts)
		out = "the line on how to win has %.0f px from %.0f, and the gun's target window begins at %.0f" % [gh._under_globe_room(), Clarity.under_globe_x, win.position.x]
	elif gh.compass_box.intersects(win):
		out = "the compass %s runs under the gun's target window %s" % [gh.compass_box, win]
	_tab(false)
	arena.crew.erase(900)
	Net.players.erase(900)
	_me.target_id = 0
	foe.queue_free()
	arena.ships.erase(foe.ship_id)
	await _leave(was)
	return out


## Ships of several enemy teams in sight: each name has its team's sign, at a gun
## and in the control room too; colour alone told three "Ranger 1" apart there.
func _signs_at_gun() -> String:
	var was: int = await _board("Vanguard")
	var from: Vector3 = _me.global_position + Vector3(0, 1500, 0)   # nobody else beside me
	var them: Array[Node] = []
	_hold = func() -> void:
		_me.velocity = Vector3.ZERO
		_me.global_position = from
		_me.global_basis = Basis.IDENTITY
		for k in them.size():
			them[k].velocity = Vector3.ZERO
			them[k].global_position = from + Vector3(-90.0 + 90.0 * k, -40, -300)
	var out := ""
	await _wait(4.5)   # what an earlier part had in sight is forgotten
	for n in [1, 3]:
		while them.size() < n:
			var id: int = arena.spawn_ship_at(them.size() + 1, "Ranger", DesignLib.get_design("Ranger"), from + Vector3(0, 0, -300), 0.0, int(_me.system))
			arena.ships[id].set_meta("bots_gone", true)
			them.append(arena.ships[id])
		for seat: String in ["gun1", "control"]:
			arena._put_in_seat(1, _me.ship_id, seat)
			arena._sync_crew.rpc(arena.crew)
			await _wait(1.5)
			for _k in 20:   # the shapes are held for 3 s after another part's ships
				if TeamSign.mixed() == (n > 1):
					break
				await _wait(0.3)
			TeamSign.drawn = []   # with no sign on the screen the last one's list would stay
			await _snap("signs_%s_%d" % [seat, n], true)
			var seen := {}
			for d: Array in TeamSign.drawn:
				seen[d[0]] = true
			print("[signs] %d enemy teams, %s: signs of %s" % [n, seat, seen.keys()])
			if out == "" and (n == 1 and seen.has(1) or n == 3 and not seen.has_all([1, 2, 3])):
				out = "%d enemy teams in sight from %s, and the signs drawn are %s" % [n, seat, seen.keys()]
	# Behind my own ship in the picture: every name is there, and none lies on it.
	var m: Control = _ctl._markers
	print("[signs] own ship %s, names %s" % [m._own, m.names_said])
	if out == "" and (not m._own.has_area() or m.names_said.size() < 3 or m.names_said.any(func(q: Rect2) -> bool: return q.intersects(m._own))):
		out = "in the control room my own ship stands at %s and the names of three ships at %s" % [m._own, m.names_said]
	# From the control room a click marks the ship, or its part, under the sight.
	await _put_sight(them[1])
	await _wait(0.5)
	await _snap("control_marks_before", true)
	var hit: Array = _ctl.under_sight(_me)
	var would: String = _ctl._markers.would_mark
	if out == "" and (hit.is_empty() or not would.begins_with(Clarity.part_name(hit[0].types[hit[1]]).to_upper()) or ("DEEP" in would) != (_ctl._markers._would_deep.said != "")):
		out = "the cross is on %s, and the word beside it is '%s'" % [hit, would]
	if out == "" and m._on_other(m.would_box, get_viewport().get_camera_3d().unproject_position(them[1].global_position)):
		out = "the word beside the cross at %s lies on another ship's mark %s" % [m.would_box, m._brackets]
	for b: Rect2 in Clarity.all_blocks():
		if out == "" and b != _ctl._markers.would_box and b.intersects(_ctl._markers.would_box.grow(-1.0)):
			out = "the word beside the cross at %s lies on %s" % [_ctl._markers.would_box, b]
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = true
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_ctl._unhandled_input(e)
	await _wait(1.0)
	await _snap("control_marks", true)
	var beside := get_viewport().get_camera_3d().unproject_position(them[1].global_position)
	if out == "" and (m.part_rect.has_area() or not "TARGET PART: " in _ctl._target_view._stats.text):   # the window says it, the part only has its square (vision, 29 Dec)
		out = "the words TARGET PART stand at %s, and the target window reads '%s'" % [m.part_rect, _ctl._target_view._stats.text]
	if out == "" and _ctl._markers.would_mark != "":
		out = "the marked part is named beside the cross a second time: '%s'" % _ctl._markers.would_mark
	print("[signs] sight on %s, marked ship %d part %d, row %s" % [hit, _me.target_id, _me.target_module, _ctl._volley_bar.mark_now])
	if out == "" and (_me.target_id != them[1].ship_id or _me.target_module < 0 or not _ctl._volley_bar.mark_now):
		out = "a click in the control room marks ship %d part %d, row %s" % [_me.target_id, _me.target_module, _ctl._volley_bar.mark_now]
	# My own ship is whole in the picture, above the rows and below the sight.
	var cam := get_viewport().get_camera_3d()
	var vs := get_viewport().get_visible_rect().size
	for i in _me.types.size():
		var p := cam.unproject_position(_me.global_transform * _me.cell_pos(i))
		if out == "" and (p.y > _ctl._volley_bar.global_position.y + 28.0 or p.y < vs.y * 0.5 or p.x < 0.0 or p.x > vs.x):
			out = "my own ship's part %d stands at %s, the rows begin at %.0f" % [i, p, _ctl._volley_bar.global_position.y]
	_me.target_id = 0
	_me.target_module = -1
	for o in them:
		arena.ships.erase(o.ship_id)
		o.queue_free()
	_hold = Callable()
	await _leave(was)
	return out


## Small news and TAB: with TAB held no news stands on the ships, one that stood
## steps back, and it is there again when the key is let go. No name lies on a
## target window.
func _news_names() -> String:
	var foes: Array = []
	for k in 2:
		var f: Node = await _foe(["Dart", "Mosquito"][k], _me.global_position + _me.global_basis * Vector3(-330 - 60 * k, 60, -760))
		f.set_meta("tutorial_safe", true)
		foes.append(f)
	var news := "SCOUTING: Survey of Vetal complete (+40 Survey Data)"
	var out := ""
	_ctl.goal_read = 99.0
	_ctl.alone_said[_me.ship_id] = true
	_ctl.plates.waiting.clear()
	_ctl.plates.now = {}
	_ctl._show_notice(news)
	await _wait(0.5)
	if _ctl.plates.now.get("text", "") != news:
		out = "in calm flight the news does not stand: %s" % [_ctl.plates.now]
	_tab(true)
	await _wait(1.0)
	var both := 0
	for k in 20:
		await RenderingServer.frame_post_draw
		if out == "" and _ctl._notice.modulate.a > 0.05 and _ctl._notice.visible and "Survey" in _ctl._notice.text:
			out = "with TAB held the news stands at %s" % Clarity.notice_now()
		var boxes: Array = []
		for id in _ctl._split.names_said:
			if int(_ctl._split.names_said[id][2]) >= Engine.get_process_frames() - 1:
				boxes.append(_ctl._split.names_said[id])
		both += int(boxes.size() >= 2)
		for said: Array in boxes + arena.match_rules._hud.ore_said.values():
			for w: Rect2 in arena.match_rules._hud._windows():
				if out == "" and w.intersects(said[1]):
					out = "'%s' lies on the target window %s" % [said[0], w]
	await _snap("news_names")
	if out == "" and both < 15:
		out = "with TAB the names of both ships stand in %d of 20 pictures" % both
	_tab(false)
	await _wait(0.6)
	if out == "" and _ctl.plates.now.get("text", "") != news:
		out = "TAB let go, and the news does not come back: %s" % [_ctl.plates.now]
	for f in foes:
		arena.ships.erase(f.ship_id)
		f.queue_free()
	await _wait(0.5)
	return out


## My sight on that ship, from the control room's own camera.
## A control room without a gun (vision, 29 Dec: the enemy stood behind the own ship
## for 40 s): however the ship is turned, both are in the picture and he is free.
func _room_view() -> String:
	var was: int = await _board("Vanguard")
	var from: Vector3 = _me.global_position + Vector3(0, 3000, 0)
	var pose := {"turn": Basis.IDENTITY, "at": Vector3(0, 0, -150), "spin": 0.0, "at2": Vector3(900, 0, 300)}
	var foe: Node = await _foe("Vanguard", from + pose.at)
	var two: Node = await _foe("Ranger", from + pose.at2)
	foe.set_meta("tutorial_safe", true)
	pose.foes = [foe, two]
	_hold = func() -> void:
		pose.at = Basis(Vector3.UP, deg_to_rad(pose.spin) * get_physics_process_delta_time()) * (pose.at as Vector3)
		for k: Array in [[_me, from]] + ([[pose.foes[0], from + pose.at], [pose.foes[1], from + pose.at2]] if not pose.foes.is_empty() else []):
			k[0].velocity = Vector3.ZERO
			k[0].ang_velocity = Vector3.ZERO
			k[0].global_position = k[1]
		_me.global_basis = pose.turn
	arena._put_in_seat(1, _me.ship_id, "control")
	arena._sync_crew.rpc(arena.crew)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	await _wait(2.0)
	var v: RefCounted = _ctl.room
	var out := ""
	var side := Basis(Vector3.UP, 1.4)
	for c: Array in [["ahead", Basis.IDENTITY, Vector3(0, 0, -150)], ["behind", Basis.IDENTITY, Vector3(20, 30, 130)], ["climbs", Basis(Vector3.RIGHT, 1.0), Vector3(0, 0, -160)],
			["far", Basis.IDENTITY, Vector3(0, 0, -420)], ["far_climbs", Basis(Vector3.RIGHT, 0.9), Vector3(0, 0, -420)], ["far_banks", side * Basis(Vector3.BACK, 1.2), Vector3(0, -120, -400)], ["far_under", Basis.IDENTITY, Vector3(60, -330, -200)], ["near", Basis.IDENTITY, Vector3(0, 0, -105)],
			["out_140", Basis.IDENTITY, Vector3(0, 0, -140)], ["out_175", Basis.IDENTITY, Vector3(0, 0, -175)], ["out_200", Basis.IDENTITY, Vector3(0, 0, -200)], ["out_230", side, Vector3(0, 20, -230)], ["out_260", Basis.IDENTITY, Vector3(0, 0, -260)]]:   # she backs off: both ships whole (film, 29 Dec)
		pose.turn = c[1]
		pose.at = c[2]
		await _wait(4.5)
		await _snap("room_" + c[0])
		var shows := _room_shows(foe, c[0])
		print("[room] %s: pair %s, '%s'" % [c[0], v.pair, shows])
		out = shows if out == "" else out
		if out == "" and (get_viewport().get_visible_rect().size * 0.5 + v.cross).distance_to(get_viewport().get_camera_3d().unproject_position(foe.global_position)) > 8.0:
			out = "%s: my hand is still, and the cross at %s is not on the enemy" % [c[0], v.cross]
	# He flies round me, closer than a turn of the whole view can keep up with.
	pose.turn = Basis.IDENTITY
	pose.at = Vector3(0, 0, -150)
	await _wait(3.0)
	pose.spin = 40.0
	var away := 0
	for _k in 90:
		await get_tree().process_frame
		var bad := _room_shows(foe, "round me")
		if bad != "":
			away += 1
			print("[room] ", bad)
	await _snap("room_round")
	pose.spin = 0.0
	if out == "" and away > 0:
		out = "he flies round me and is not free in %d of 90 frames" % away
	# The cross moves over the picture and a click marks; the edge turns the view on, and it goes back.
	pose.at = Vector3(0, 0, -150)
	await _wait(4.0)
	await _put_sight(foe)
	var hit: Array = _ctl.under_sight(_me)
	if out == "" and (hit.is_empty() or hit[0] != foe or hit[1] < 0):
		out = "the cross stands on the enemy and under it is %s" % [hit]
	var stood: Basis = get_viewport().get_camera_3d().global_basis
	v.push(Vector2(2500, 0))
	await _wait(0.3)
	var went: float = rad_to_deg((-stood.z).angle_to(-get_viewport().get_camera_3d().global_basis.z))
	await _snap("room_edge")
	await _wait(5.0)
	var back: float = rad_to_deg((-stood.z).angle_to(-get_viewport().get_camera_3d().global_basis.z))
	print("[room] the edge turns %.0f degrees, afterwards %.1f" % [went, back])
	if out == "" and (went < 20.0 or back > 3.0):
		out = "pushed against the edge the view turns %.0f degrees, and 5 s later it is %.1f off" % [went, back]
	# Another one locked is the one I see; nobody locked and he goes: the next one; nobody at all: the mouse turns the view.
	_me.target_id = two.ship_id
	pose.at2 = Vector3(300, 0, 200)
	await _wait(4.0)
	await _snap("room_locked")
	if out == "" and v.foe_id != two.ship_id:
		out = "ship %d is locked, the view holds %d" % [two.ship_id, v.foe_id]
	out = _room_shows(two, "locked") if out == "" else out
	_me.target_id = 0
	pose.foes = []
	for o in [foe, two]:
		arena.ships.erase(o.ship_id)
		o.queue_free()
	await _wait(5.0)
	stood = get_viewport().get_camera_3d().global_basis
	_ctl._aim_yaw += 0.5
	await _wait(0.2)
	went = rad_to_deg((-stood.z).angle_to(-get_viewport().get_camera_3d().global_basis.z))
	await _snap("room_nobody")
	if out == "" and (v.foe_id != 0 or v.cross.length() > 2.0 or absf(went - 28.6) > 6.0):
		out = "nobody there: the view holds %d, the cross %s off the middle, half a radian of the mouse turns %.0f degrees" % [v.foe_id, v.cross, went]
	await _leave(was)
	return out


## Is this enemy in the picture, whole ships apart, and my own ship over the rows?
func _room_shows(foe: Node, where: String) -> String:
	var cam := get_viewport().get_camera_3d()
	var vs := get_viewport().get_visible_rect().size
	var p := cam.unproject_position(foe.global_position)
	var own := Rect2(cam.unproject_position(_me.global_position), Vector2.ZERO)
	for i in _me.types.size():
		if not _me.part_gone(i):
			own = own.expand(cam.unproject_position(_me.global_transform * _me.cell_pos(i)))
	if cam.is_position_behind(foe.global_position) or not Rect2(Vector2.ZERO, vs).grow(-20.0).has_point(p):
		return "%s: the enemy stands at %s, not in the picture" % [where, p]
	if own.has_point(p):
		return "%s: the enemy at %s stands behind my own ship %s" % [where, p, own]
	if own.position.x < 0.0 or own.position.y < 0.0 or own.end.x > vs.x or own.end.y > _ctl._volley_bar.global_position.y + 28.0:
		return "%s: my own ship %s is not whole over the rows at %.0f" % [where, own, _ctl._volley_bar.global_position.y]
	for b: Rect2 in _ctl._markers._brackets:
		if b.has_point(p) and Engine.get_process_frames() - Clarity.danger_plate_frame <= 2 and b.grow(6.0).intersects(Clarity.danger_plate):
			return "%s: the plate %s lies on his corners %s" % [where, Clarity.danger_plate, b]
		if b.has_point(p) and b.intersects(Rect2(360, 148, 560, 66)):   # INCOMING at its widest
			return "%s: INCOMING would lie on his corners %s" % [where, b]
		if b.has_point(p) and _ctl._markers.would_mark != "" and b.intersects(_ctl._markers.would_box):
			return "%s: the word '%s' %s lies on the ship between his corners %s" % [where, _ctl._markers.would_mark, _ctl._markers.would_box, b]
	for n: Rect2 in _ctl._markers.names_said:
		if n.grow(8.0).intersects(_ctl._markers._own):
			return "%s: a name %s stands closer than 8 px to my own ship %s" % [where, n, _ctl._markers._own]
	return ""


func _put_sight(on: Node) -> void:
	for _k in 6:
		if _ctl.room.on():   # the cross moves over the picture
			var vs := get_viewport().get_visible_rect().size
			_ctl.room.push(get_viewport().get_camera_3d().unproject_position(on.global_position) - vs * 0.5 - _ctl.room.cross)
		else:
			var d: Vector3 = _me.global_basis.inverse() * (on.global_position - get_viewport().get_camera_3d().global_position).normalized()
			_ctl._aim_yaw = atan2(-d.x, -d.z)
			_ctl._aim_pitch = asin(d.y)
			_ctl._gun_turn_t = -1.0
		await _wait(0.1)


## At a gun nothing from space is written over the target window.
func _gun_window() -> String:
	var was: int = await _board("Vanguard")
	arena._put_in_seat(1, _me.ship_id, "gun1")
	arena._sync_crew.rpc(arena.crew)
	var foe: Node = await _foe("Ranger", _me.global_position + Vector3(0, 0, -400))
	foe.set_meta("tutorial_safe", true)
	var at: Vector3 = _me.global_position
	var g: Node = arena.galaxy
	var turn := [0.0]
	_hold = func() -> void:
		for s in [_me, foe]:
			s.velocity = Vector3.ZERO
			s.ang_velocity = Vector3.ZERO
		_me.global_transform = Transform3D(Basis(Vector3.UP, turn[0]), at)
		foe.global_position = at - _me.global_basis.z * 400.0
	_me.target_id = foe.ship_id
	await _wait(1.0)
	var f: Font = ThemeDB.fallback_font
	var out := ""
	var seen := 0
	for k in 48:
		turn[0] = k * TAU / 48.0
		await _wait(0.25)
		await RenderingServer.frame_post_draw
		var win: Rect2 = _ctl._target_view.get_global_rect() if _ctl._target_view.is_visible_in_tree() else Rect2()
		if not win.has_area():
			continue
		seen += 1
		for it: Array in g._flat_labels:
			var w := f.get_string_size(it[0], HORIZONTAL_ALIGNMENT_LEFT, -1, it[3]).x
			var box := Rect2(it[1] + Vector2(-w * 0.5, -it[3] * 0.6), Vector2(w, it[3] * 1.2))
			if out == "" and box.intersects(win):
				await _snap("gun_window")
				out = "'%s' at %s lies on the target window %s" % [it[0], box, win]
	_me.target_id = 0
	foe.queue_free()
	arena.ships.erase(foe.ship_id)
	await _leave(was)
	return out if out != "" or seen > 20 else "the window was seen only %d times" % seen


## M with the shipyard open: the map in its place, never behind it; Y the other way.
func _one_page() -> String:
	var shop: Control = arena.economy.view.hud
	var gh: Control = arena.match_rules._hud
	var says := func() -> Array: return [shop.panel_open(), gh.map_mode]
	var got := []
	for k: int in [KEY_Y, KEY_M, KEY_Y, KEY_Y, KEY_M, KEY_M, KEY_M]:
		for down: bool in [true, false]:
			var e := InputEventKey.new()
			e.keycode = k
			e.physical_keycode = k
			e.pressed = down
			Input.parse_input_event(e)
			await _wait(0.15)
		got.append(says.call())
		if got.size() == 2:
			await _snap("one_page_map")
	print("[hints] Y M Y Y M M M: %s" % [got])
	return "" if got == [[true, 0], [false, 1], [true, 0], [false, 0], [false, 1], [false, 2], [false, 0]] else "Y M Y Y M M M gives [yard, map] %s" % [got]


## [light of the world beside a plate, of its backing, contrast of its words]
func _reads(r: Rect2) -> Array:
	_view.on = false
	_view._set_all()
	for i in 2:
		await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	_view.on = true
	var k := float(img.get_width()) / get_viewport().get_visible_rect().size.x
	var light := func(x: float, y: float) -> float:
		var c := img.get_pixel(clampi(int(x * k), 0, img.get_width() - 1), clampi(int(y * k), 0, img.get_height() - 1)).srgb_to_linear()
		return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
	var beside: Array = []
	var inside: Array = []
	for i in 200:
		var x: float = r.position.x + r.size.x * (i + 0.5) / 200.0
		beside.append(light.call(x, r.end.y + 6.0))
		for j in 8:
			inside.append(light.call(x, r.position.y + r.size.y * (j + 0.5) / 8.0))
	beside.sort()
	inside.sort()
	var back: float = inside[int(inside.size() * 0.4)]
	var words: float = inside[int(inside.size() * 0.98)]
	return [beside[100], back, (words + 0.05) / (back + 0.05)]


## Loaded and nobody to shoot: the weapon bar goes quiet with its head line, and
## both are back together, with the click that fires at the latest.
func _calm_tile() -> String:
	var was: int = await _board("Ranger")
	var bar: Control = _ctl._volley_bar
	var at: Vector3 = _me.global_position
	var others: Array = arena.ships.values().filter(func(s): return s.team != _me.team and s.global_position.distance_to(at) < 20000.0)
	_hold = func() -> void:
		_me.velocity = Vector3.ZERO
		_me.global_position = at
		for s in others:   # an earlier part's foes: out of every reach
			if is_instance_valid(s):
				s.velocity = Vector3.ZERO
				s.global_position = at + Vector3(0, 30000, 0)
	_me.set_meta("foe_hit_t", -100.0)
	_me.set_meta("last_fire", -100.0)
	var t := 0.0
	while not bar.calm_now and t < 25.0:
		await _wait(0.1)
		t += 0.1
	await _wait(1.0)
	var out := "" if bar.calm_now and bar.head_now == "" else "nobody in reach for %.0f s, head '%s', and the tile is as bright as ever" % [t, bar.head_now]
	await _snap("calm_tile")
	# The shot: every frame drawn with less than a full gun was white before it.
	var guns: Array = range(_me.types.size()).filter(func(i): return bar._white.has(i))
	_mouse(true)
	for i in 30:
		await RenderingServer.frame_post_draw
		if bar._calm_a > 0.0 and out == "" and i > 0:
			out = "frame %d after the click the tile is still calm" % i
		if i == 1:
			await _snap("calm_tile_click")
	_mouse(false)
	await _wait(9.0)
	if out == "" and guns.is_empty():
		out = "no tile looked at"
	t = 0.0
	while not bar.calm_now and t < 15.0:
		await _wait(0.1)
		t += 0.1
	if out == "" and not bar.calm_now:
		out = "after the shot it never went quiet again"
	var foe: Node = await _foe("Ranger", at + Vector3(0, 0, -260))
	foe.set_meta("tutorial_safe", true)
	await _wait(1.0)
	if out == "" and (bar.calm_now or bar.head_now == ""):
		out = "a foe is 260 m away: head '%s', calm %s" % [bar.head_now, bar.calm_now]
	await _snap("calm_tile_foe")
	foe.queue_free()
	await _leave(was)
	return out


func _mouse(down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.position = get_viewport().get_visible_rect().size * 0.5
	e.pressed = down
	Input.parse_input_event(e)


## Cruise is refused with a foe in sight already: the row says that, and speaks
## of a fight only when the rest of the screen does (vision, 28 Dec).
func _foe_in_sight() -> String:
	var at: Vector3 = _me.global_position + Vector3(0, 2500, 0)
	var gap := [900.0]
	var foe: Node = await _foe("Ranger", at + Vector3(0, 0, -900))
	foe.set_meta("tutorial_safe", true)
	_hold = func() -> void:
		_me.velocity = Vector3.ZERO
		_me.global_position = at
		foe.velocity = Vector3.ZERO
		foe.inputs = {}
		foe.global_position = at + Vector3(0, 0, -gap[0])
		_me.set_meta("last_fire", -100.0)
	_me.set_meta("foe_hit_t", -100.0)
	var out := ""
	for row: Array in [[900.0, "boost (no cruise: enemy near)", false], [300.0, "boost (no cruise in a fight)", true], [9000.0, "boost (cruise is back in a moment)", false]]:
		gap[0] = row[0]
		await _wait(1.5)
		await _snap("sight_%d" % row[0])
		print("[hints] foe at %d m: '%s', fight %s" % [row[0], _ctl._pilot_hud.shift_words, Clarity.fight_now])
		if out == "" and (_ctl._pilot_hud.shift_words != row[1] or Clarity.fight_now != row[2]):
			out = "a foe at %d m, fight %s, and SHIFT reads '%s'" % [row[0], Clarity.fight_now, _ctl._pilot_hud.shift_words]
	# SHIFT held as he comes near: the cruise is gone, and the row says so. Pressed
	# again beside him it boosts, and says why it is no cruise (flown, 29 Dec).
	gap[0] = 9000.0
	await _wait(8.0)
	_shift(true)
	for _k in 150:   # (few frames a second: the cruise starts late)
		await _wait(0.1)
		if _ctl._pilot_hud.shift_words.begins_with("CRUISING"):
			break
	var far: String = _ctl._pilot_hud.shift_words
	gap[0] = 950.0
	await _wait(1.5)
	var near: String = _ctl._pilot_hud.shift_words
	await _snap("sight_held")
	_shift(false)
	await _wait(1.5)
	_shift(true)
	await _wait(1.0)
	var again: String = _ctl._pilot_hud.shift_words
	await _snap("sight_boost")
	_shift(false)
	print("[hints] SHIFT held, a foe at 9000 m: '%s', at 950 m: '%s', pressed again: '%s'" % [far, near, again])
	if out == "" and (not far.begins_with("CRUISING") or not near.begins_with("NO CRUISE, enemy near") or again != "BOOSTING (no cruise: enemy near)"):
		out = "SHIFT held, a foe at 9000 m: '%s', at 950 m: '%s', pressed again: '%s'" % [far, near, again]
	_hold = Callable()
	foe.queue_free()
	await _wait(0.5)
	return out


## At an Outpost's gun with a small ship as target: the seat says at once, in white,
## that no part of it can be chosen, and none can be marked. A frigate's can (vision, 29 Dec).
func _roof_small() -> String:
	var was: int = _me.ship_id
	var base: Node = arena.economy.team_bases(int(_me.team))[0]
	var out := ""
	for row: Array in [["Ranger", BattleStations.SMALL_WORDS, -1], ["Vanguard", "", 0]]:
		var away: Vector3 = base.global_basis * Vector3(0, 260, 340)
		var foe: Node = await _foe(row[0], base.global_position + away)
		foe.set_meta("tutorial_safe", true)
		_hold = func() -> void:
			foe.velocity = Vector3.ZERO
			foe.inputs = {}
			foe.global_position = base.global_position + away
		var roof: int = Array(base.types).find(BattleStations.GUN)
		arena._put_in_seat(1, base.ship_id, base.seat_of[roof])
		arena._sync_crew.rpc(arena.crew)
		arena.lock_target(base.ship_id, foe.ship_id)
		await _wait(1.5)
		var sights: Array = _ctl.find_children("*", "Control", true, false).filter(func(c): return "far_said" in c)
		var sight: Control = sights[0] if not sights.is_empty() else null
		var said: String = sight.far_said if sight != null else "no sight"
		await _snap("roof_%s" % row[0].to_lower())
		arena.declare_tile(base.ship_id, foe.ship_id, 0)
		await _wait(0.3)
		print("[hints] at the roof guns, %s: '%s', part marked %d" % [row[0], said, base.target_module])
		if out == "" and (said != row[1] or base.target_module != row[2]):
			out = "at the roof guns a %s reads '%s', marked part %d" % [row[0], said, base.target_module]
		_hold = Callable()
		foe.alive = false
		arena.ships.erase(foe.ship_id)
		foe.queue_free()
		await _wait(0.3)
	await _leave(was)
	return out


## Near is never slower than far (vision, 29 Dec): an enemy busy with somebody else
## lets a ship on its way there cruise until 480 m, and nobody in the fight out of it.
func _near_far() -> String:
	var at: Vector3 = _me.global_position + Vector3(0, 4500, 0)
	var st := {"gap": 1400.0, "mine": 100.0, "its": 100.0, "locks": -1}   # s since either was in action
	var foe: Node = await _foe("Ranger", at + Vector3(0, 0, -1400))
	foe.set_meta("tutorial_safe", true)
	_hold = func() -> void:
		_me.velocity = Vector3.ZERO
		_me.global_position = at
		foe.velocity = Vector3.ZERO
		foe.inputs = {}
		foe.global_position = at + Vector3(0, 0, -st.gap)
		foe.target_id = st.locks
		_me.set_meta("last_fire", -100.0)
		_me.set_meta("foe_hit_t", Defs.game_time() - st.mine)
		foe.set_meta("last_fire", Defs.game_time() - st.its)
	var out := ""
	for c: Array in [["it is busy", 1400.0, 100.0, 2.0, -1, true], ["it is busy, nearer", 700.0, 100.0, 2.0, -1, true], ["it is quiet", 1400.0, 100.0, 100.0, -1, false],
			["I was hit 10 s ago", 1400.0, 10.0, 2.0, -1, false], ["it has me locked", 1400.0, 100.0, 2.0, _me.ship_id, false], ["in the middle", 400.0, 100.0, 2.0, -1, false]]:
		st.gap = c[1]
		st.mine = c[2]
		st.its = c[3]
		st.locks = c[4]
		await _wait(ShipSystems.FIGHT_LINGER + 0.8)
		var free: bool = not ShipSystems.shift_fight(_me, arena) and not arena.galaxy.in_fight(_me)
		print("[hints] %s, %d m: cruise %s, SHIFT reads '%s'" % [c[0], c[1], "free" if free else "refused", _ctl._pilot_hud.shift_words])
		if out == "" and (free != c[5] or free == ("no cruise" in _ctl._pilot_hud.shift_words)):
			out = "%s at %d m: cruise %s and SHIFT reads '%s'" % [c[0], c[1], "free" if free else "refused", _ctl._pilot_hud.shift_words]
	_hold = Callable()
	foe.alive = false
	arena.ships.erase(foe.ship_id)
	foe.queue_free()
	await _wait(0.5)
	return out


## DEEP under the part you point at when moving round does not free it, never
## together with COVERED, and on the crew's line when it is marked (vision, 29 Dec).
## SHIELD HOLDS stands in every target window while your fire ends on one side's
## shield, on its line, whole, inside the window; it goes when you stop.
func _shield_holds() -> String:
	var was: int = await _board("Ranger")
	var s: Node = _me
	var at: Vector3 = s.global_position
	arena._put_in_seat(1, s.ship_id, "gun1")
	arena._sync_crew.rpc(arena.crew)
	var id: int = arena.spawn_ship_at(1 - int(s.team), "Outpost", Outpost.design(), at + Vector3(0, 0, -260), 0.0, int(s.system))
	arena.crew[900 + id] = {"team": 1 - int(s.team), "ship": id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0}
	await _wait(0.5)
	var foe: Node = arena.ships[id]
	s.set_meta("tutorial_safe", true)
	foe.set_meta("tutorial_safe", true)
	_hold = func() -> void:
		s.velocity = Vector3.ZERO
		s.ang_velocity = Vector3.ZERO
		s.global_transform = Transform3D(Basis.IDENTITY, at)
		foe.velocity = Vector3.ZERO
		foe.inputs = {}
		foe.global_transform = Transform3D(Basis.IDENTITY, at + Vector3(0, 0, -260))
	s.target_id = foe.ship_id
	s.target_module = -1
	await _wait(1.5)
	var split: Control = _ctl._split
	var out := ""
	var hit := func(shield: bool) -> void:
		ShieldHolds.hit(s.ship_id, foe, foe.to_global(foe.arc_dir(0) * 40.0), shield, 100.0)
	for who: String in ["gun", "outside", "pilot"]:   # the gunner's small window, the big one with [Z], the pilot's
		var pov := who == "gun"
		foe.remove_meta("shield_holds")
		Clarity.gun_pov = pov
		if who == "pilot":
			Clarity.gun_pov = true
			arena._put_in_seat(1, s.ship_id, "helm")
			arena._sync_crew.rpc(arena.crew)
		await _wait(1.0)
		var said := func() -> String: return _ctl._target_view._stats.text.replace("\n", " ") if pov else split.shield_said
		for k in 3:
			hit.call(true)
		await _wait(0.6)
		if out == "" and said.call().contains("SHIELD HOLDS"):
			out = "the first shells on a full shield, and the window says '%s'" % said.call()
		foe.get_meta("shield_holds")[s.ship_id].since = Defs.game_time() - ShieldHolds.AFTER - 5.0
		hit.call(true)
		await _wait(1.3)
		await _snap("shield_holds_%s" % who)
		var open: String = _ctl._target_view.shield_words.open_said if pov else split.open_said
		if out == "" and not open in ShieldWords.OPEN:
			out = "an Outpost's shield holds, there is a way round it, and the window (%s) says '%s'" % [who, open]
		if out == "" and not said.call().contains(ShieldWords.HOLDS):
			out = "20 s of fire on its shield, and the window (%s) says '%s'" % [who, said.call()]
		if out == "" and who == "outside" and ThemeDB.fallback_font.get_string_size(ShieldWords.HOLDS, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x + 28.0 > split._rects[1].size.x:
			out = "the shield's words run out of the big window"
		foe.get_meta("shield_holds")[s.ship_id].last -= ShieldWords.QUIET + 1.0
		await _wait(0.6)
		if out == "" and said.call().contains("SHIELD HOLDS"):
			out = "I stopped shooting, and the window still says '%s'" % said.call()
	# From every side: the way it names does lead to an open place, as I steer; there it falls silent.
	_hold = Callable()
	var ways := {}
	var hub: Vector3 = foe.global_position
	for k in 72:
		var from: Vector3 = Vector3(0, 0, 260).rotated(Vector3.RIGHT, -[0.0, 0.35, 1.2][k / 24]).rotated(Vector3.UP, TAU * (k % 24) / 24.0)
		s.global_transform = Transform3D(Basis.looking_at(-from, Vector3.UP), hub + from)
		var w := ShieldWords.open_way(s, foe)
		var word: String = ShieldWords.OPEN[w] if w >= 0 else "open here" if ShieldHolds._open(foe, s.global_position, hub) else "none"
		ways[word] = int(ways.get(word, 0)) + 1
		if w < 0:
			continue
		var dir: Vector3 = [-s.global_basis.x, s.global_basis.x, s.global_basis.y, -s.global_basis.y][w]
		var axis: Vector3 = from.cross(dir).normalized()
		var there := range(1, 19).filter(func(d: int) -> bool: return ShieldHolds._open(foe, hub + from.rotated(axis, deg_to_rad(5.0 * d)), hub))
		if out == "" and (there.is_empty() or (from.rotated(axis, 0.1) - from).dot(dir) <= 0.0):
			out = "from %s it says '%s', and that way no place is open" % [from, word]
	print("[hints] round an Outpost: %s" % ways)
	if out == "" and not (ways.has("open here") and ways.has("OPEN FROM ABOVE")):
		out = "round an Outpost it only ever says %s" % ways
	arena.ships.erase(foe.ship_id)
	foe.queue_free()
	arena._put_in_seat(1, was, "helm")
	arena._sync_crew.rpc(arena.crew)
	_me = arena.ships.get(was)
	await _wait(0.5)
	return out


## A mark says who made it, "You" for your own; no name is a seat's name; and the plate
## NOBODY FLIES never lies on a corner round the target (vision, 29 Dec).
func _marked() -> String:
	var was: int = await _board("Ranger")
	var s: Node = _me
	var at: Vector3 = s.global_position
	arena._put_in_seat(1, s.ship_id, "gun1")
	arena._sync_crew.rpc(arena.crew)
	var foe: Node = await _foe("Vanguard", at + Vector3(0, 0, -220))
	foe.set_meta("tutorial_safe", true)
	var off := [Vector3(0, 0, -220)]
	_hold = func() -> void:
		s.velocity = Vector3.ZERO
		s.ang_velocity = Vector3.ZERO
		s.global_transform = Transform3D(Basis.IDENTITY, at)
		foe.velocity = Vector3.ZERO
		foe.inputs = {}
		foe.global_transform = Transform3D(Basis.IDENTITY, at + off[0])
	s.target_id = foe.ship_id
	s.target_module = -1
	await _wait(2.0)
	Clarity.gun_pov = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await _wait(1.0)
	var out := ""
	var split: Control = _ctl._split
	var hud: Control = _ctl.walk_hud
	var drew_in := 0
	for k in 4:
		off[0] = Vector3(0, 0, -[220.0, 120.0, 160.0, 320.0][k])
		await _wait(0.5)
		if not hud.nobody or hud.air_drawn.is_empty():
			out = "nobody flies, and no plate says so"
			break
		var plate: Rect2 = hud.air_drawn[2]
		var corners: Array = split.framed[1]
		var hit: Array = corners.filter(func(q: Rect2) -> bool: return q.intersects(plate))
		var full: Rect2 = split.framed[0]
		drew_in += int(full.intersects(plate) and corners.size() == 4)
		print("[hints] target %s: plate %s, box %s, %d corners" % [off[0], plate, full, corners.size()])
		if k == 0:
			await _snap("marked_plate")
		if not hit.is_empty():
			out = "NOBODY FLIES %s lies on a corner of the target %s" % [plate, hit]
			break
	if out == "" and drew_in == 0:
		out = "the plate never came near the target: this checks nothing"
	if out == "":
		off[0] = Vector3(0, 0, -220)
		var before: String = split.match_said
		if not split.own_head.has_area():
			out = "without TAB the big view does not say which ship is mine"
		_tab(true)
		await _wait(0.8)
		await _snap("marked_tab")
		var hull = _ctl._pilot_hud._ship_rect(s, [split._cams[0], split._rects[0], split._subs[0].get_visible_rect().size])
		for it: Array in arena.galaxy._flat_labels:
			var wide: float = ThemeDB.fallback_font.get_string_size(str(it[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, it[3]).x
			print("[hints] gun, TAB: '%s' at %s, my ship %s" % [it[0], it[1], hull])
			if hull != null and (hull as Rect2).grow(-6.0).intersects(Rect2(it[1] - Vector2(wide * 0.5, it[3] * 0.5), Vector2(wide, it[3]))):
				out = "'%s' lies across my own ship" % it[0]
		if split.own_head.has_area():
			out = "with TAB my ship's title stands over the plan's own at %s" % split.own_head
		elif before != "" or split.match_said != "A match for a frigate or three corvettes":
			out = "a frigate's window says '%s', with TAB '%s'" % [before, split.match_said]
		_tab(false)
		await _wait(0.4)
	if out == "":
		var heard := []
		var hear := func(t: String) -> void: heard.append(t)
		_ctl.said.connect(hear)
		var bridge: int = range(foe.types.size()).filter(func(i: int) -> bool: return foe.types[i] in Defs.BRAINS)[0]
		arena.declare_tile(s.ship_id, foe.ship_id, bridge)
		await _wait(0.4)
		await _snap("marked_mine")
		_ctl.on_ping("Mara", "Dart")
		await _wait(0.3)
		_ctl.said.disconnect(hear)
		var mine: String = heard[0] if heard.size() > 0 else ""
		var hers: String = heard[1] if heard.size() > 1 else ""
		var names := []
		for typed: String in ["", "Player", "Mara", ""]:
			names.append(Net.free_name(typed, names))
		if not mine.begins_with("You marked: Vanguard BRIDGE") or hers != "Mara marked: Dart":
			out = "my mark reads '%s', Mara's '%s'" % [mine, hers]
		elif names != ["Player", "Player 2", "Mara", "Player 3"]:
			out = "four people, three without a name, are called %s" % [names]
	_hold = Callable()
	Clarity.gun_pov = true   # the parts after this one sit in the gun view again
	arena.ships.erase(foe.ship_id)
	foe.queue_free()
	arena._put_in_seat(1, was, "helm")
	arena._sync_crew.rpc(arena.crew)
	_me = arena.ships.get(was)
	await _wait(0.5)
	return out


func _deep() -> String:
	var was: int = await _board("Ranger")
	var s: Node = _me
	var at: Vector3 = s.global_position
	arena._put_in_seat(1, s.ship_id, "gun1")
	arena._sync_crew.rpc(arena.crew)
	var foe: Node = await _foe("Vanguard", at + Vector3(0, 0, -220))
	foe.set_meta("tutorial_safe", true)
	var turn := [Basis.IDENTITY]
	_hold = func() -> void:
		s.velocity = Vector3.ZERO
		s.ang_velocity = Vector3.ZERO
		s.global_transform = Transform3D(Basis.IDENTITY, at)
		foe.velocity = Vector3.ZERO
		foe.inputs = {}
		foe.global_transform = Transform3D(turn[0], at + Vector3(0, 0, -220))
	s.target_id = foe.ship_id
	s.target_module = -1
	await _wait(2.0)
	Clarity.gun_pov = false   # [Z]: the ship from outside, the pointer aims
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await _wait(1.0)
	var split: Control = _ctl._split
	if split._holders[1].modulate.a < 1.0:
		return "outside view at a gun: the target's picture is see-through (%.1f), its ship is not there" % split._holders[1].modulate.a
	var bridge: int = range(foe.types.size()).filter(func(i: int) -> bool: return foe.types[i] in Defs.BRAINS)[0]
	var seen := {}   # part -> words, over all sides
	var deep_seen := false
	var out := ""
	for k in 12:
		turn[0] = Basis.from_euler(Vector3([0.0, 0.5, -0.5][k % 3], TAU * k / 12.0, 0.0))
		await _wait(0.6)
		# Where in the window the bridge shows, and one gun beside it.
		var spots := {}
		var w: Rect2 = split._rects[1]
		for gx in 40:
			for gy in 30:
				var q: Vector2 = w.position + Vector2((gx + 0.5) / 40.0, (gy + 0.5) / 30.0) * w.size
				if split._view_at(q) != 1 or q.y - w.position.y < 40.0:
					continue
				var local: Vector2 = (q - w.position) * (Vector2(split._subs[1].size) / w.size)
				var hit: Array = split.ray_tile(foe, split._cams[1].project_ray_origin(local), split._cams[1].project_ray_normal(local))
				if not hit.is_empty() and (hit[0] == bridge or foe.types[hit[0]] in ["cannon_s", "turret", "engine"] or str(foe.seat_of[hit[0]]).begins_with("gun")):
					spots[hit[0]] = q
		for part: int in spots:
			get_viewport().warp_mouse(spots[part])
			await _wait(0.7)
			if split.hover_tile != part:
				continue
			var c: Dictionary = PartDepth.cover(foe, part, s.global_position, true)
			var words: String = split.note_said
			if out == "" and (split.note_boxes.any(func(o: Rect2) -> bool: return o.intersects(split.note_rect)) or not split._rects[1].encloses(split.note_rect)):
				out = "the words '%s' at %s lie on the boxes %s of what they speak of" % [words, split.note_rect, split.note_boxes]
			seen[part] = words
			if words.contains("DEEP"):
				deep_seen = true
				await _snap("deep_%s" % foe.types[part])
			if out == "" and words.contains("DEEP") and (words.contains("COVERED") or c.share < PartDepth.SHARE):
				out = "%s reads '%s', and %d hit points in front, %d %% of all sides" % [foe.types[part], words, c.here, roundi(c.share * 100.0)]
			if out == "" and not words.contains("DEEP") and c.here >= PartDepth.COVER and c.share >= PartDepth.SHARE:
				out = "%s lies deep and reads '%s'" % [foe.types[part], words]
	print("[hints] a Vanguard from 12 sides: %s, its bridge covered from %d %%" % [seen, roundi(PartDepth.share(foe, bridge) * 100.0)])
	if out == "" and seen.is_empty():
		out = "no part could be pointed at"
	# At the border it does not flip: on at COVER, off only below LEAVE.
	var w0 := DeepWords.new()
	if out == "" and (DeepWords.words({"deep": true, "every": true}) != "DEEP: covered from every side" or DeepWords.words({"deep": true, "every": false}) != "DEEP: covered from most sides" or DeepWords.words({"deep": false, "every": true}) != ""):
		out = "the two wordings are mixed up"
	var changes := 0
	var last := ""
	for k in 60:
		var a := TAU * k / 60.0
		var t := w0.of(foe, bridge, foe.global_position + Vector3(sin(a), 0.2, cos(a)) * 200.0, k * 0.5)   # once round in 30 s
		changes += int(k > 0 and t != last)
		last = t
	print("[hints] once round it the bridge changes its word %d times" % changes)
	if out == "" and changes > 4:
		out = "once round a Vanguard its bridge changes between DEEP and not %d times" % changes
	# Marked, the crew's line says it to everybody aboard, and the gunner's window.
	Clarity.gun_pov = true
	var heard := []
	var hear := func(t: String) -> void: heard.append(t)
	_ctl.said.connect(hear)
	for deep: bool in [true, false]:
		var side: Array = range(60).map(func(k: int) -> Basis: return Basis(Vector3.UP, TAU * k / 60.0)).filter(func(b: Basis) -> bool:
			foe.global_transform = Transform3D(b, at + Vector3(0, 0, -220))
			return PartDepth.deep(foe, bridge, s.global_position) == deep)
		if side.is_empty():
			continue
		turn[0] = side[side.size() / 2]
		await _wait(0.5)
		_ctl.plates.now = {}
		_ctl.plates.waiting.clear()
		heard.clear()
		arena.declare_tile(s.ship_id, foe.ship_id, bridge)
		await _wait(0.8)
		await _snap("deep_marked_%s" % deep)
		var line: String = heard.filter(func(t: String) -> bool: return " marked: " in t).back() if heard.any(func(t: String) -> bool: return " marked: " in t) else ""
		print("[hints] the bridge is marked, deep %s: '%s'" % [deep, line])
		if out == "" and line.contains("DEEP") != deep:
			out = "the bridge is marked, deep %s, and the crew reads '%s'" % [deep, line]
		if out == "" and _ctl._target_view._stats.text.contains("DEEP") != deep:
			out = "the bridge is marked, deep %s, and the gunner's window reads '%s'" % [deep, _ctl._target_view._stats.text]
	_ctl.said.disconnect(hear)
	_hold = Callable()
	arena.ships.erase(foe.ship_id)
	foe.queue_free()
	arena._put_in_seat(1, was, "helm")
	arena._sync_crew.rpc(arena.crew)
	_me = arena.ships.get(was)
	await _wait(0.5)
	return out


## The second person aboard, who does not fly (specs/second-person-plan.md).
const DANA := 9700
func _second() -> String:
	var was: int = await _board("Vanguard")
	var s: Node = _me
	var at: Vector3 = s.global_position
	arena.crew[DANA] = {"team": int(s.team), "ship": s.ship_id, "seat": "", "walk": 0, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
	Net.players[DANA] = "Dana"
	arena._put_in_seat(1, s.ship_id, "gun1")
	arena._put_in_seat(DANA, s.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	var spot := [Vector3(0, 0, -6000)]
	var foe: Node = await _foe("Ranger", at + spot[0])
	foe.set_meta("tutorial_safe", true)
	_hold = func() -> void:
		s.velocity = Vector3.ZERO
		s.ang_velocity = Vector3.ZERO
		s.global_position = at
		s.global_basis = Basis.IDENTITY
		foe.velocity = Vector3.ZERO
		foe.inputs = {}
		foe.global_position = at + spot[0]
	var bar: Control = _ctl._volley_bar
	var sight: Control = _ctl.find_child("GunSight", true, false)
	var screen: Vector2 = get_viewport().get_visible_rect().size
	var out := await _second_at_gun(s, foe, spot, bar, sight, screen)
	if out == "":
		out = await _second_alone(s, spot, bar)
	if out == "":
		spot[0] = Vector3(0, 0, -60000)
		out = await _second_sits(s, bar)
	arena.crew.erase(DANA)
	arena.avatar_pos.erase(DANA)
	Net.players.erase(DANA)
	foe.queue_free()
	await _leave(was)
	return out


func _second_at_gun(s: Node, foe: Node, spot: Array, bar: Control, sight: Control, screen: Vector2) -> String:
	await _wait(2.0)
	_tab(true)   # the key row stands with TAB whatever was fired before
	await _wait(0.5)
	await _snap("second_calm")
	var low: float = bar.global_position.y + 40.0
	if bar.strip or not sight.keys_box.has_area() or sight.keys_box.position.y < low or sight.keys_box.end.y > screen.y:
		return "at a gun in calm: crew's volleys %s, key row %s, bar down to %.0f" % [bar.strip, sight.keys_box, low]
	if _ctl.ship_bar._keys[0][1] != "stand up":
		return "at a gun F reads '%s'" % [_ctl.ship_bar._keys[0]]
	spot[0] = Vector3(0, 0, -300)
	await _wait(0.5)
	arena.lock_target(s.ship_id, foe.ship_id)
	await _wait(2.5)
	await _snap("second_lock")
	if not bar.strip or sight.keys_box.has_area() and (sight.keys_box.position.y < bar.global_position.y + bar.under_tiles() or sight.keys_box.end.y > screen.y):
		return "at a gun with a target: crew's volleys %s, key row %s" % [bar.strip, sight.keys_box]
	_tab(false)
	for row: Array in [["high on the right", Vector3(200, 100, -230), "GUNS READY - AIM AT THE TARGET"], ["below and behind", Vector3(0, -250, 200), "NO ARC TO THE TARGET"]]:
		spot[0] = row[1]
		var t := 0.0
		while bar.head_now.begins_with("CHARGING") or t < 1.0:
			await _wait(0.2)
			t += 0.2
			if t > 15.0:
				break
		await _snap("second_%s" % row[0].replace(" ", "_"))
		print("[hints] target %s: '%s'" % [row[0], bar.head_now])
		if bar.head_now != row[2]:
			return "the target is %s, my sight is not on it, and the bar reads '%s'" % [row[0], bar.head_now]
	spot[0] = Vector3(0, 0, -300)
	for i in s.types.size():
		if s.seat_of[i] == "gun1":
			s.set_module_hp(i, 0.0)
	await _wait(1.5)
	await _snap("second_broken")
	if bar.head_now != "" or bar.note_now != "":
		return "my gun is broken, the tiles say it, and the bar says '%s' and '%s', too" % [bar.head_now, bar.note_now]
	for i in s.types.size():
		s.set_module_hp(i, s.max_hp[i])
	return ""


## Dana is shot in her seat: whoever sits nearest reads it, with the one order.
func _second_alone(s: Node, _spot: Array, _bar: Control) -> String:
	var hud: Control = _ctl.walk_hud
	await _wait(1.0)
	if hud.nobody:
		return "Dana flies, and the plate says that nobody does"
	arena.crew[DANA].merge({"seat": "", "ship": 0, "hp": 0.0, "dead": 30.0}, true)
	arena._sync_crew.rpc(arena.crew)
	await _wait(2.5)
	await _snap("second_nobody_flies")
	if not hud.nobody or hud.air_drawn[0] != hud.NOBODY or hud.air_drawn[1][1] != "stand up, go to the bridge":
		return "the pilot is dead, I sit at a gun and read %s" % [hud.air_drawn]
	# A pilot dies because the ship is being shot: both plates stand at once, INCOMING
	# on its own height, whole, in one line or two, and the order under it (vision).
	var alone: float = hud.air_drawn[2].position.y
	_ctl._shot_incoming = true
	await _wait(0.6)
	await _snap("second_nobody_and_incoming")
	var shot: Rect2 = _ctl._incoming_rect
	var plate: Rect2 = hud.air_drawn[2] if hud.nobody else Rect2()
	_ctl._shot_incoming = false
	print("[hints] INCOMING %s, NOBODY FLIES %s (alone at %d)" % [shot, plate, int(alone)])
	if not shot.has_area() or not plate.has_area():
		return "a volley comes in while nobody flies, and only one of the two plates stands: %s, %s" % [shot, plate]
	if shot.grow(2.0).intersects(plate) or absf(shot.position.y + 2.0 - _ctl.INCOMING_Y) > 1.0 or not Rect2(Vector2.ZERO, hud.size).encloses(shot) or not is_equal_approx(plate.position.y, alone):
		return "INCOMING %s and NOBODY FLIES %s do not stand clear of each other at their own heights" % [shot, plate]
	# Somebody else is on foot already: that one goes, and I read who.
	const EVE := 9701
	arena.crew[EVE] = {"team": int(s.team), "ship": 0, "seat": "", "walk": s.ship_id, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
	Net.players[EVE] = "Eve"
	arena.avatar_pos[EVE] = [s.ship_id, ShipInterior.tile_center(ShipInterior.nearest_walkable(s, ShipInterior.seat_tile(s, "helm") + Vector3i(1, 0, 2))), 0.0, ""]
	arena._sync_crew.rpc(arena.crew)
	await _wait(1.0)
	await _snap("second_eve_goes")
	var goes: String = hud.air_drawn[1][1] if hud.nobody else "nothing"
	arena.crew.erase(EVE)
	arena.avatar_pos.erase(EVE)
	Net.players.erase(EVE)
	if goes != "Eve goes to the bridge":
		return "Eve is on foot beside the bridge, and at my gun I read '%s'" % goes
	arena.crew[DANA].merge({"seat": "helm", "ship": s.ship_id, "hp": 100.0, "dead": 0.0}, true)
	arena._sync_crew.rpc(arena.crew)
	await _wait(0.6)
	return "Dana is back, and the plate stands" if hud.nobody else ""


func _second_sits(s: Node, bar: Control) -> String:
	for k in 60:   # in peace
		if not Clarity.fight_now:
			break
		await _wait(0.5)
	arena._put_in_seat(1, s.ship_id, "control")
	arena._sync_crew.rpc(arena.crew)
	await _wait(1.5)
	await _snap("second_control")
	# What the seat is for once, then nothing in the middle (vision, 29 Dec); the
	# ship bar's key row has the key, and in trouble it stands in the middle too.
	var first: String = bar.head_now
	await _wait(7.0)
	var later: String = bar.head_now if bar.shows else ""
	if not first.begins_with("CONTROL ROOM: you ") or later != "":
		return "in the control room it reads '%s', 7 s later '%s'" % [first, later]
	var room := ShipInterior.nearest_walkable(s, ShipInterior.seat_tile(s, "gun1"))
	s.fires[room] = 1.0
	await _wait(0.4)
	var says: String = bar.head_now
	arena.lockdown(s.ship_id)
	await _wait(0.5)
	var locked: String = bar.head_now
	s.fires.erase(room)
	if says != "[L] lock all doors" or locked != "[L] open all doors":
		return "a fire aboard, and the control room reads '%s', with all doors locked '%s'" % [says, locked]
	arena.lockdown(s.ship_id)
	arena._put_on_foot(1, s.ship_id, ShipInterior.tile_center(ShipInterior.nearest_walkable(s, ShipInterior.seat_tile(s, "gun1"))))
	arena._sync_crew.rpc(arena.crew)
	await _wait(2.0)
	await _snap("second_foot")
	var rows := str(_ctl.walk_hud.rows_drawn)
	return "" if "MAN GUN 1" in rows else "beside my gun the row reads %s" % rows


## A loose Core says how it is taken, near it and not from afar.
func _loose() -> String:
	var rules: Node = arena.match_rules
	var gh: Control = rules._hud
	var out := ""
	var at: Vector3 = _me.global_position + Vector3(0, 2500, 0)
	_hold = func() -> void:
		_me.velocity = Vector3.ZERO
		_me.global_position = at
	for t: int in [1 - int(_me.team), int(_me.team)]:
		var was: Dictionary = rules.cores[t].duplicate(true)
		for far: float in [1500.0, 220.0]:
			rules.cores[t].merge({"state": "dropped", "pos": at + Vector3(0, 0, -far), "sys": int(_me.system), "carrier": 0}, true)
			gh.core_said = ""
			await _wait(1.2)
			var said: String = gh.core_said
			await _snap("loose_%d_%d" % [t, far])
			print("[hints] a loose Core at %d m: '%s'" % [far, said])
			if out == "" and (not " CORE · loose" in said or said.ends_with(" · fly into it") != (far < 500.0)):
				out = "a loose Core %d m away reads '%s'" % [far, said]
		rules.cores[t].merge(was, true)
	_hold = Callable()
	return out


## With TAB a rock says what it is to who points at it, and only then.
func _rock_word() -> String:
	var econ: Node = arena.economy
	if econ == null:
		return "nothing to mine in this run" if "--economy" in OS.get_cmdline_user_args() else ""
	var k := -1
	for i in econ.rock_info.size():
		if k < 0 and econ.rock_info[i].amount > 0.01 and econ.asteroids.minable(i) and econ.rock_sys(i) == int(_me.system):
			k = i
	if k < 0:
		return "no ore rock in this system"
	var was: Vector3 = _me.global_position
	var spot: Vector3 = arena.rocks[k][0] + Vector3(0, 0, float(arena.rocks[k][1]) + 220.0)
	arena.galaxy.place(_me, int(_me.system), spot)
	_hold = func() -> void:
		_me.velocity = Vector3.ZERO
		_me.ang_velocity = Vector3.ZERO
		_me.global_position = spot
		_me.global_basis = Basis.IDENTITY
	_ctl._set_heading_from(_me)
	await _wait(1.5)
	var out := "" if econ.view.hud.rock_said == "" else "without TAB it says '%s'" % econ.view.hud.rock_said
	# Its name at the nose: whole, also beside a print's long line, and not in a fight.
	var eh: Control = econ.view.hud
	var job := {"team": int(_me.team), "design": "Prospector", "peer": -1, "yard": 0, "free": false, "order": range(40), "costs": range(40).map(func(_k): return {"ferrite": 25.0}),
		"core": 1, "next": 0, "work": 0.0, "paid": 0.0, "value": 1000.0, "launch": false, "left": 60.0, "total": 60.0, "started": true}
	econ.prints.append(job)
	for off: float in [64.0, 0.0]:
		eh._rock_name_spot = 1 if off == 0.0 else 0
		await _wait(1.0)
		var under: Array = Clarity.all_blocks().filter(func(b: Rect2) -> bool: return b != eh._rock_box and b.intersects(eh._rock_box))
		print("[rock] '%s' at %s, under %s, place %d" % [eh.rock_named, eh._rock_box, under, eh._rock_name_spot])
		if out == "" and (not " rock  " in eh.rock_named or not under.is_empty()):
			out = "the rock's name '%s' at %s, under %s" % [eh.rock_named, eh._rock_box, under]
	await _snap("rock_name")
	econ.prints.erase(job)
	_tab(true)
	await _wait(0.8)
	var split: Control = _ctl._split
	var p: Vector2 = split._project(0, arena.rocks[k][0]) if _ctl._split_on() else get_viewport().get_camera_3d().unproject_position(arena.rocks[k][0])
	get_viewport().warp_mouse(p)
	await _wait(0.5)
	var said: String = econ.view.hud.rock_said
	await _snap("rock_word")
	# Pure metal between the homes: the same rock by its other name.
	econ.rock_info[k]["pure"] = true
	await _wait(0.4)
	var want_pure := "PURE %s · comes aboard refined: four times as much fits" % str(EconDefs.ore_info(econ.rock_info[k].material).name).to_upper()
	if out == "" and econ.view.hud.rock_said != ("RARE" if Items.is_rare(econ.rock_info[k].material) else want_pure):
		out = "pointed at a pure rock it says '%s'" % econ.view.hud.rock_said
	await _snap("rock_word_pure")
	econ.rock_info[k].erase("pure")
	await _wait(0.4)
	print("[hints] rock under the pointer at %s: '%s'" % [p, said])
	var plate: Rect2 = econ.view.hud.rock_word_box
	for o: Array in arena.match_rules._hud.ore_said.values():
		if out == "" and plate.intersects(o[1]):
			out = "'%s' lies under the words about the rock" % o[0]
	if out == "" and not plate.has_area():
		out = "the words about the rock have no plate"
	get_viewport().warp_mouse(p - Vector2(0, p.y - 150.0))
	_tab(false)
	await _wait(0.4)
	if out == "" and said.trim_prefix("RARE · ") != "%s ORE · cut by a mining laser or a gunner's gun" % str(EconDefs.ore_info(econ.rock_info[k].material).name).to_upper():
		out = "pointed at a rock with %s it says '%s'" % [econ.rock_info[k].material, said]
	if out == "" and econ.view.hud.rock_said != "":
		out = "TAB let go, and the rock still speaks"
	arena.galaxy.place(_me, int(_me.system), was)
	_hold = Callable()
	return out


## A gun beyond its reach beside others that are not: its whole name stands on the
## tile next to TOO FAR (28 Dec: the Sawfish's HOOK read HO).
func _hook_tile() -> String:
	var bar: Control = _ctl._volley_bar
	var foe: Node = await _foe("Ranger", _me.global_position - _me.global_basis.z * 420.0)
	foe.set_meta("tutorial_safe", true)
	_me.target_id = foe.ship_id
	await _wait(1.5)
	await _snap("hook_tile")
	var out := ""
	if bar.caps_now.is_empty():
		out = "at 420 m no tile says TOO FAR"
	elif not bar.cut_now.is_empty():
		out = "no room on their tiles for the names of %s" % [bar.cut_now.values()]
	_me.target_id = 0
	arena.ships.erase(foe.ship_id)
	foe.queue_free()
	await _wait(0.5)
	return out


## A finished order: the line tells it in flight and stands until you know it. It
## goes when the yard's page has said it, and the moment you sit in that ship.
func _ship_ready() -> String:
	var econ: Node = arena.economy
	if econ == null:
		return "nothing to print in this run" if "--economy" in OS.get_cmdline_user_args() else ""
	var line := "GLEANER" + Economy.READY_LINE
	var team := int(_me.team)
	var yard = econ.yard_of(team)
	if yard == null:
		return "no yard"
	var me: int = multiplayer.get_unique_id()
	var page: Control = econ.view.hud._yard
	var out := ""
	_ctl.goal_read = 99.0   # how the match is won has been read: lines take turns, here only this one counts
	_ctl.alone_said[_me.ship_id] = true
	_ctl.plates.waiting.clear()
	_ctl.plates.now = {}   # YOU ARE, right after the start
	for _k in 80:   # YOU ARE: PILOT, right after the start, has its turn first
		if _ctl.plates.now.is_empty():
			break
		await _wait(0.1)
	for way in ["page", "helm"]:
		econ.prints.clear()
		econ.set_materials(yard, {"ferrite": 3000.0, "volatiles": 900.0})
		econ.order_print(team, "Gleaner", me)
		for _i in 90:
			if not econ.ready_for.is_empty():
				break
			econ._step_prints(1.0)
		if econ.ready_for.is_empty():
			return "the Gleaner is never ready"
		var id: int = econ.ready_for.keys()[0]
		for _k in 25:   # longer than a line without its ship may stand
			await _wait(0.1)
			if _ctl.plates.now.get("text", "") == line:
				_ctl.plates.now.until = _ctl._plate_t + 60.0   # its time does not run out: only its reason may take it
		await _snap("ready_" + way)
		if out == "" and not _ctl.plates.holds(line):
			out = "a finished ship says nothing in flight: %s" % [_ctl.plates.now]
		if way == "page":
			page.open()
			await _wait(1.0)
			await _snap("ready_page_open")
			if out == "" and _ctl.plates.holds(line):
				out = "the yard's page says it, and the line stays"
			page.visible = false
			await _wait(0.6)
			if out == "" and _ctl.plates.holds(line):
				out = "the line comes back after the page"
			arena.ships[id].alive = false
			econ.ready_for.erase(id)
			await _wait(0.6)
			arena.ships[id].alive = true
		else:
			var old := int(_me.ship_id)
			for _k in 90:   # out of the fight of the part before, and 10 s after it
				if Respawn.change(arena, me, arena.ships[id]).st == "ready":
					break
				await _wait(0.5)
			arena.request_seat.rpc_id(1, id, "helm")
			await _wait(0.8)
			if out == "" and int(arena.crew[me].ship) != id:
				out = "nobody took the helm of the Gleaner"
			await _wait(0.6)
			await _snap("ready_aboard")
			if out == "" and (_ctl.plates.holds(line) or _ctl._notice.modulate.a > 0.05 and "IS READY" in _ctl._notice.text):
				out = "aboard the Gleaner the line still says to board it"
			arena.crew[me]["hold"] = 0.0   # (10 s between two changes: _change_page looks at that)
			arena.request_seat.rpc_id(1, old, "helm")
			await _wait(1.0)
	econ.prints.clear()
	return out


## Tab held: ore says its name and distance on the rock itself, three fields at
## most, in the picture only; Tab let go, in a fight and for an empty field nothing.
func _ore_names() -> String:
	var econ: Node = arena.economy
	if econ == null:
		return "nothing to mine in this run" if "--economy" in OS.get_cmdline_user_args() else ""
	var gh: Control = arena.match_rules._hud
	var sys := int(_me.system)
	var near := {}   # field -> [metres, rock]
	for i in econ.rock_info.size():
		var info: Dictionary = econ.rock_info[i]
		if int(info.get("pocket", -1)) >= 0 and econ.rock_sys(i) == sys and info.amount > 0.01 and econ.asteroids.minable(i):
			var d: float = _me.global_position.distance_to(arena.rocks[i][0])
			if d < near.get(info.pocket, [INF])[0]:
				near[info.pocket] = [d, i]
	if near.is_empty():
		return "no ore field in this system"
	var f = near.keys()[0]
	for k in near:
		if near[k][0] < near[f][0]:
			f = k
	var was: Vector3 = _me.global_position
	var rock: Vector3 = arena.rocks[near[f][1]][0]
	var from := Vector3(was.x - rock.x, 0.0, was.z - rock.z).normalized()   # level: parts before this one leave the ship high above the field
	var spot: Vector3 = rock + from * (float(arena.rocks[near[f][1]][1]) + 1500.0)
	arena.galaxy.place(_me, sys, spot)
	_hold = func() -> void:
		_me.velocity = Vector3.ZERO
		_me.ang_velocity = Vector3.ZERO
		_me.global_position = spot
		_me.look_at(rock)
	await _wait(0.2)   # it looks there first: the view took the way it pointed before
	_ctl._set_heading_from(_me)
	await _wait(1.5)
	var out := "" if gh.ore_said.is_empty() else "without TAB: %s" % gh.ore_said
	_tab(true)
	for _k in 30:
		await _wait(0.1)
		if gh.ore_said.has(f):
			break
	get_viewport().warp_mouse(Vector2(8, 8))
	await _wait(0.5)
	await _snap("ore_names")
	var said: Dictionary = gh.ore_said.duplicate(true)
	print("[hints] ore by name with TAB: ", said.values().map(func(v): return v[0]))
	if out == "" and not said.has(f):
		out = "1.5 km before a field, TAB does not name its ore: %s" % said
	if out == "" and said.size() > 3:
		out = "%d names of ore at once" % said.size()
	for k in said:
		var i: int = said[k][2]
		var want := "%s ORE" % gh._mat_names([econ.rock_info[i].material]).to_upper()
		if out == "" and not str(said[k][0]).begins_with(want):
			out = "a rock with %s is called '%s'" % [econ.rock_info[i].material, said[k][0]]
		if out == "" and Clarity.own_ship_now().intersects(said[k][1]):
			out = "'%s' lies on my own ship" % said[k][0]
	# A pure rock has its name and its way like any other ore.
	if said.has(f) and not Items.is_rare(econ.rock_info[said[f][2]].material):
		var pr: Dictionary = econ.rock_info[said[f][2]]
		pr["pure"] = true
		await _wait(0.4)
		await _snap("ore_names_pure")
		var now := str(gh.ore_said.get(f, [""])[0])
		if out == "" and now != "PURE %s  %s" % [str(EconDefs.ore_info(pr.material).name).to_upper(), str(said[f][0]).get_slice("  ", 1)]:
			out = "a pure rock in the field is called '%s'" % now
		pr.erase("pure")
	# In a dark cloud what one cannot see there has no name.
	_fog = 300.0
	await _wait(0.4)
	if out == "" and not gh.ore_said.is_empty():
		out = "in a dark nebula ore 1.5 km away says %s" % [gh.ore_said.values()[0][0]]
	_fog = 1600.0
	await _wait(0.4)
	if out == "" and not gh.ore_said.has(f):
		out = "in a cloud with 1.6 km of sight the ore 1.5 km away is silent"
	_fog = INF
	await _wait(0.4)
	_fog = 0.0
	# An empty field is silent.
	var kept := {}
	for i in econ.rock_info.size():
		if int(econ.rock_info[i].get("pocket", -1)) == int(f) and econ.rock_sys(i) == sys:
			kept[i] = econ.rock_info[i].amount
			econ.rock_info[i].amount = 0.0
	await _wait(0.3)
	if out == "" and gh.ore_said.has(f):
		out = "an empty field still says %s" % [gh.ore_said[f][0]]
	for i in kept:
		econ.rock_info[i].amount = kept[i]
	await _wait(0.3)
	ShipSystems.mark_foe_hit(_me, 1 - int(_me.team))
	await _wait(0.6)
	if out == "" and Clarity.fight_now and not gh.ore_said.is_empty():
		out = "ore names stand in a fight"
	if out == "" and not Clarity.fight_now:
		out = "the staged hit made no fight"
	_me.set_meta("foe_hit_t", -100.0)
	_tab(false)
	await _wait(0.4)
	arena.galaxy.place(_me, sys, was)
	_hold = Callable()
	return out


## A gun beyond its reach beside others that are not: its whole name stands on the
## tile next to TOO FAR (28 Dec: the Sawfish's HOOK read HO).
func _too_far() -> String:
	var was: int = await _board("Dart")
	var at: Vector3 = _me.global_position
	var reach: Dictionary = {}
	for i in _me.types.size():
		if Defs.MODULES[_me.types[i]].has("weapon"):
			reach[i] = Defs.part_reach(_me.types[i])
	var least: float = reach.values().min()
	var most: float = reach.values().max()
	var foe: Node = await _foe("Ranger", at + Vector3(0, 0, -200))
	foe.set_meta("tutorial_safe", true)
	var gap := [200.0]
	_hold = func() -> void:
		_me.velocity = Vector3.ZERO
		_me.global_position = at
		_me.store = _me.store_max.duplicate()
		foe.velocity = Vector3.ZERO
		foe.inputs = {}
		foe.global_position = at + Vector3(0, 0, -gap[0])
	_ctl._set_heading_from(_me)
	await _wait(0.8)
	await _right_click()
	await _wait(6.0)
	var bar: Control = _ctl._volley_bar
	var out := "" if reach.size() > 1 and least < most else "the Dart's guns reach equally far %s: take another ship" % [reach.values()]
	for row: Array in [[200.0, "VOLLEY READY - CLICK TO FIRE", "near"], [(least + most) / 2.0, "", "between"], [most + 200.0, "OUT OF RANGE: Ranger", "far"], [most * 0.99, "OUT OF RANGE: Ranger", "edge"], [200.0, "VOLLEY READY - CLICK TO FIRE", "back"]]:
		gap[0] = row[0]
		await _wait(1.5)
		await _snap("too_far_%s" % row[2])
		print("[hints] Dart at %d m, reach %s: '%s', capped %s, white %s" % [row[0], reach.values(), bar.head_now, bar.caps_now.keys(), bar._white])
		for g: int in reach:
			var short: bool = reach[g] < row[0] or row[2] == "edge"
			if out == "" and (bar.caps_now.has(g) != short or short and bar._white.get(g, 0.0) > 0.0 or not short and bar._white.get(g, 0.0) < 1.0):
				out = "at %d m the tile of a gun that reaches %d m %s" % [row[0], reach[g], "looks ready" if short else "looks as if it did not reach"]
		if out == "" and row[1] != "" and not bar.head_now.begins_with(row[1]):
			out = "at %d m the bar reads '%s'" % [row[0], bar.head_now]
		if out == "" and row[2] == "edge" and int(bar.head_now.get_slice(", reach ", 1)) >= row[0]:   # QA of the raid: "Outpost 555 m, reach 560 m"
			out = "nearer than the reach it names it still reads '%s'" % bar.head_now
		if out == "" and row[2] == "between" and not bar.head_now.contains("GUNS CAN HIT IT"):
			out = "with one gun short the bar reads '%s'" % bar.head_now
	if _ctl.pilot_locked():
		await _right_click()
	_hold = Callable()
	arena.crew.erase(900 + foe.ship_id)
	foe.queue_free()
	arena.ships.erase(foe.ship_id)
	await _leave(was)
	return out


## The pilot's own guns switched off for want of crew: the bar says that, never a
## charge that will not come (CHARGING 0 % for good, 28 Dec).
func _guns_off() -> String:
	var was: int = await _board("Vanguard")
	await _wait(1.0)
	_hold = func() -> void:
		for i in _me.types.size():
			if _me.seat_of[i] == "helm" and Defs.MODULES[_me.types[i]].has("weapon"):
				_me.online[i] = 0
	await _wait(3.0)
	var bar: Control = _ctl._volley_bar
	await _snap("guns_off")
	print("[hints] pilot's guns off: '%s'" % bar.head_now)
	var out := "" if bar.head_now == "GUNS OFF: TOO FEW CREW" else "the pilot's guns are off and the bar reads '%s'" % bar.head_now
	var dry: int = RefusedShot.refused
	RefusedShot.press(_me, "helm")
	if out == "" and RefusedShot.refused != dry + 1:
		out = "the pilot's guns are off, and a click at them is not refused"
	_hold = Callable()
	await _leave(was)
	return out


## Locked on and flown into the enemy (a ram, 28 Dec): your own ship is never off
## your own screen, however he passes you, and never fills it either.
func _ram_view() -> String:
	var was: int = await _board("Dart")
	var at: Vector3 = _me.global_position
	var foe: Node = await _foe("Mosquito", at + Vector3(0, 0, -200))
	foe.set_meta("tutorial_safe", true)
	var gap := [200.0, 0.0]   # metres ahead of me (below 0: behind), metres we both went sideways
	_hold = func() -> void:
		_me.global_position = at + Vector3(gap[1], 0, 0)
		_me.velocity = Vector3.ZERO
		foe.velocity = Vector3.ZERO
		foe.inputs = {}
		foe.global_position = _me.global_position + Vector3(0, 5, -gap[0])
	_ctl._set_heading_from(_me)
	await _wait(0.8)
	await _right_click()
	await _wait(3.0)
	var out := "" if _ctl.pilot_locked() else "the lock did not take"
	var worst := 0.0
	var widest := 0.0
	var gone := 0
	var under := 0   # ... with the target window on it
	var row := 0
	var longest := 0   # pictures in a row: a single one nobody sees (GitHub, 28 Dec)
	var seen := 0
	var secs := 0.0
	while secs < 14.0 and out == "":
		await get_tree().process_frame
		var dt := minf(get_process_delta_time(), 0.1)
		secs += dt
		# In from 200 m, through him, 40 m on, back through him, and away.
		gap[0] = 200.0 - 45.0 * secs if secs < 5.4 else -43.0 + 30.0 * (secs - 5.4)
		gap[1] += 40.0 * dt
		await RenderingServer.frame_post_draw
		var cam: Camera3D = _ctl._split._cams[0] if _ctl._split_on() else get_viewport().get_camera_3d()
		var q: Vector3 = cam.global_transform.affine_inverse() * Smooth.pos(_me)
		var tn := tan(deg_to_rad(cam.fov) * 0.5)
		var z := -q.z
		var off := INF if z <= 0.1 else maxf(absf(q.x) / (z * tn) * 9.0 / 16.0, absf(q.y) / (z * tn))   # 1 = the edge
		seen += 1
		if off > 0.9:
			gone += 1
			if gone == 1:
				await _snap("ram_gone")
		worst = maxf(worst, minf(off, 99.0))
		if _ctl._split._holders[1].visible and _ctl._split._rects[1].intersects(Clarity.own_ship_rect):
			under += 1
			row += 1
			longest = maxi(longest, row)
			print("[hints] ram: window %s on own ship %s at %.1f s, %.2f s since the last picture" % [_ctl._split._rects[1], Clarity.own_ship_rect, secs, get_process_delta_time()])
			if under == 1:
				await _snap("ram_under")
		else:
			row = 0
		widest = maxf(widest, float(_me.radius) / (maxf(z, 0.1) * tn))
		if int(secs) != int(secs - dt):
			await _snap("ram_%04.1f" % secs)
	print("[hints] ram: own ship farthest out %.2f of the half picture, biggest %.2f of its height, off it in %d of %d pictures, under the target window in %d" % [worst, widest, gone, seen, under])
	if out == "" and gone > 0:
		out = "your own ship is off the picture in %d of %d frames as the enemy passes you" % [gone, seen]
	if out == "" and longest > 1:
		out = "the target window lies on your own ship in %d of %d frames, %d in a row" % [under, seen, longest]
	if _ctl.pilot_locked():
		await _right_click()
	_hold = Callable()
	arena.crew.erase(900 + foe.ship_id)
	foe.queue_free()
	arena.ships.erase(foe.ship_id)
	await _leave(was)
	return out


func _side_shown() -> String:
	var at: Vector3 = _me.global_position
	var foe: Node = await _foe("Ranger", at + Vector3(0, 0, -200))
	foe.set_meta("tutorial_safe", true)
	_hold = func() -> void:
		_me.velocity = Vector3.ZERO
		_me.global_position = at
		_me.store = _me.store_max.duplicate()
		foe.velocity = Vector3.ZERO
		foe.inputs = {}
		foe.global_position = at + Vector3(0, 0, -200)
	_ctl._set_heading_from(_me)
	await _wait(0.8)
	await _right_click()
	var bar: Control = _ctl._volley_bar
	var what: String = _me.design.name.to_lower()
	var out := "" if _ctl.pilot_locked() else "a Ranger 200 m ahead is not locked on"
	await _wait(7.0)
	await _snap("side_on_%s_nose" % what)
	var names: Dictionary = bar.tiles_now.duplicate()
	if out == "" and not (bar.head_now.begins_with("VOLLEY READY") and bar.capped.is_empty()):
		out = "nose on, the bar reads '%s', capped %s" % [bar.head_now, bar.capped.keys()]
	var hook: bool = "hook" in _me.types
	var crew: bool = bar.strip
	for row: Array in [[KEY_H, "YOUR NOSE IS OFF IT · [R] nose to it"], [KEY_R, "VOLLEY READY - CLICK TO FIRE"]]:
		var key := OS.get_keycode_string(row[0])
		var last := ""
		var seen := []
		var lit := false
		for down: bool in [true, false]:
			var e := InputEventKey.new()
			e.keycode = row[0]
			e.physical_keycode = row[0]
			e.pressed = down
			Input.parse_input_event(e)
		var t := 0.0
		while t < 6.0:
			await get_tree().process_frame
			t += get_process_delta_time()
			if bar.head_now != last:
				last = bar.head_now
				if not last.contains("GUNS CAN HIT IT"):   # true for a moment: one gun is round before the other
					seen.append(last)
			lit = lit or bar.nose_off and (bar._was_ready or crew and not bar.capped.has("helm"))
		await _snap("side_on_%s_%s" % [what, "side" if row[0] == KEY_H else "back"])
		print("[hints] %s, %s: %s, capped %s, tiles %s" % [what, key, seen, bar.capped.keys(), bar.tiles_now.values()])
		if out != "":
			continue
		if last != row[1] or seen.size() > 3:   # each word once: nothing flickers in the turn
			out = "%s, after %s the bar reads %s" % [what, key, seen]
		elif lit:
			out = "%s, side on, the bar still lights up as ready" % what
		elif bar.tiles_now != names:
			out = "%s, after %s the guns %s are called %s" % [what, key, names.values(), bar.tiles_now.values()]
		elif _ctl._split.window_ring != (row[0] == KEY_R):
			out = "%s, after %s the ring of the nose guns in the target window is %s" % [what, key, _ctl._split.window_ring]
		elif hook and (bar.tool_now.contains("fire the hook") or bar.tool_now.contains("fires the hook")) != (row[0] == KEY_R):
			out = "%s, after %s the row under the bar reads '%s'" % [what, key, bar.tool_now]
		elif crew and (row[0] == KEY_H) != bar.capped.keys().any(func(q: String) -> bool: return q != "helm"):
			out = "%s, after %s the capped gun seats are %s" % [what, key, bar.capped.keys()]
	if _ctl.pilot_locked():
		await _right_click()
	_hold = Callable()
	arena.crew.erase(900 + foe.ship_id)
	foe.queue_free()
	arena.ships.erase(foe.ship_id)
	await _wait(0.5)
	return out


## Alarms come on top of the ship bar: nothing that stood there moves, not when they
## come, not when one goes (vision, 28 Dec: 3.1 % of the picture in one frame).
func _bar_still() -> String:
	var bar: Control = _ctl.ship_bar
	var stands := func(alarms: bool) -> Dictionary:
		var out := {}
		for r in bar._rects:
			if (r.size() > 3) == alarms:
				var who: String = str(bar._sys[r[2]].key) if r[1] == "sys" else "%s %d" % [r[1], r[2]]
				out[who] = Rect2(bar.global_position + (r[0] as Rect2).position * bar._scale, (r[0] as Rect2).size * bar._scale)
		out["keys" if not alarms else "none"] = Rect2(bar.global_position + Vector2(0, bar._top * bar._scale), Vector2.ONE) if not alarms else Rect2()
		return out
	await _wait(1.0)
	var calm: Dictionary = stands.call(false)
	var hurt := []
	var kinds := {}
	for g: Dictionary in bar._sys:   # one part of every kind that has only an icon while all is well, and two with a row
		if not g.parts.is_empty() and (not bar._is_main(g) or g.key in ["shield", "medbay"]):
			hurt.append(g.parts[0])
			kinds[g.parts[0]] = g.key
	await _snap("bar_calm")
	var out := ""
	var top := 0
	var before: Dictionary = {}
	for i: int in hurt + [-1]:
		if i >= 0:
			_me.set_module_hp(i, 0.0)
		else:
			_me.set_module_hp(hurt[0], _me.max_hp[hurt[0]])   # mended: its row goes, the others stay
		await _wait(0.8)
		var now: Dictionary = stands.call(false)
		for k in calm:
			if out == "" and now.has(k) and (now[k] as Rect2).position.distance_to(calm[k].position) > 0.6:
				out = "after %s broke '%s' moved from %s to %s" % [kinds.get(i, "nothing"), k, calm[k].position, now[k].position]
			if out == "" and not now.has(k):
				out = "after %s broke '%s' has left the bar" % [kinds.get(i, "nothing"), k]
		var al: Dictionary = stands.call(true)
		for k in before:
			if out == "" and al.has(k) and k != "none" and (al[k] as Rect2).position.distance_to(before[k].position) > 0.6:
				out = "the alarm '%s' moved from %s to %s" % [k, before[k].position, al[k].position]
		before = al
		top = maxi(top, al.size() - 1)
	await _snap("bar_alarms")
	for i: int in hurt:
		_me.set_module_hp(i, _me.max_hp[i])
	await _wait(0.5)
	print("[hints] the ship bar under %d alarms at once, %d parts broken in turn" % [top, hurt.size()])
	if out == "" and top < 2:
		out = "only %d alarms came" % top
	return out


## A fallen control room's note: what is gone, and that the cockpit is next only
## where it is (any ship; here a Citadel whose rooms are moved about).
func _room_gone() -> String:
	var s: Node = await _foe("Citadel", _me.global_position + Vector3(0, 900, 0))
	var Bar := preload("res://scripts/clarity/ship_bar.gd")
	s.cells = s.cells.duplicate()
	s.sizes = s.sizes.duplicate()
	var rooms := []
	var brain := -1
	for i in s.types.size():
		if "doors" in Defs.MODULES[s.types[i]].get("controls", []):
			rooms.append(i)
		elif brain < 0 and s.types[i] in Defs.BRAINS:
			brain = i
	var out := ""
	if rooms.is_empty() or brain < 0:
		out = "the Citadel has %d control rooms and cockpit %d" % [rooms.size(), brain]
	else:
		var r: int = rooms[0]
		var far := Vector3i(60, 0, 0)   # beside the ship, where nothing else stands
		s.cells[brain] = far
		s.cells[r] = far + Vector3i(0, 0, -s.sizes[r].z - 1)
		var wall := -1
		for i in s.types.size():
			if s.sizes[i] == Vector3i.ONE and i != r and i != brain:
				wall = i
				break
		var words := func() -> String: return " / ".join(Bar.fallen_room(s))
		var gone := "Doors can no longer be locked from afar"
		var next := "The %s is next behind it" % Clarity.brain_word(s).to_lower()
		if words.call() != "":
			out = "with the room standing the note says '%s'" % words.call()
		for q: int in rooms:
			s.hp[q] = 0.0
		if out == "" and words.call() != gone + " / " + next:
			out = "the cockpit behind the fallen room reads '%s'" % words.call()
		s.cells[r] = far + Vector3i(0, 0, s.sizes[brain].z + 1)
		if out == "" and words.call() != gone:
			out = "the cockpit in front of the fallen room reads '%s'" % words.call()
		s.cells[r] = far + Vector3i(0, 0, -s.sizes[r].z - 1)
		s.cells[wall] = far + Vector3i(0, 0, -1)   # a plate between them, all across
		s.sizes[wall] = Vector3i(s.sizes[r].x, s.sizes[r].y, 1)
		if out == "" and words.call() != gone:
			out = "with a part between room and cockpit it reads '%s'" % words.call()
	arena.ships.erase(s.ship_id)
	s.queue_free()
	await _wait(0.3)
	return out


## Flying free with a target the bar, the window's lines and the shots themselves
## say the same (vision, 28 Dec: CLICK TO FIRE over a window without a line). The
## nose goes round from the target to behind it and a volley is fired at each place.
func _one_word() -> String:
	var was: Vector3 = _me.global_position
	var at: Vector3 = was + Vector3(0, 5000, 0)   # out of reach of the Outpost's own guns
	var foe: Node = await _foe("Vanguard", at + Vector3(0, 0, -320))
	foe.shield_max = 0.0
	foe.shield_hp = 0.0
	var turn := [0.0]
	_hold = func() -> void:
		_me.velocity = Vector3.ZERO
		_me.ang_velocity = Vector3.ZERO
		_me.global_transform = Transform3D(Basis(Vector3.UP, turn[0]), at)
		_me.target_id = foe.ship_id
		foe.velocity = Vector3.ZERO
		foe.ang_velocity = Vector3.ZERO
		foe.global_transform = Transform3D(Basis.IDENTITY, at + Vector3(0, 0, -320))
	var bar: Control = _ctl._volley_bar
	var out := ""
	var said := {}
	# 5 and not 6 degrees: the game bends up to 8, and on a slow machine the ship
	# sways a degree or two between two frames of this hold.
	for deg: float in [0.0, 5.0, 25.0, 90.0, 180.0, 0.0]:
		turn[0] = deg_to_rad(deg)
		Supply.fill_all(_me)   # eight volleys gone past at 5 degrees empty the guns: then the bar says NO BATTERY
		_ctl._set_heading_from(_me)
		var full := false
		for _k in 60:   # loaded, and the word has settled
			await _wait(0.2)
			full = _ctl.seat_charge(_me, "helm") >= 1.0
			if full and _k > 5:
				break
		var ready: bool = bar.head_now.begins_with("VOLLEY READY")
		var lines: int = _ctl._split.aim_drawn.size()
		await _snap("one_word_%d" % roundi(deg))
		var word: String = bar.head_now
		var clicks: bool = bar.click_hits
		foe.fires.clear()   # what burns on in it is no hit
		foe.breaches.clear()
		await _wait(1.0)
		var hit := false
		# At 5 degrees the bolts bend only onto the foe's nearest edge, and their own
		# scatter carries more than half the volleys past it: ten in a row are a fault.
		for go in 10 if ready else 1:
			for _k in 60:
				if _ctl.seat_charge(_me, "helm") >= 1.0:
					break
				await _wait(0.2)
			foe.last_hit = -100.0
			_ctl._volley += 1
			var fired := Defs.game_time()
			while Defs.game_time() - fired < 6.0:   # its slowest bolt is there or past, on a slow machine too
				await _wait(0.1)
			hit = foe.last_hit > 0.0
			if hit:
				break
			print("[hints] nose %d deg off, volley %d: no hit, loaded %.2f" % [roundi(deg), go + 1, _ctl.seat_charge(_me, "helm")])
		print("[hints] nose %d deg off: '%s', %d lines, click_hits %s, the volley hit %s" % [roundi(deg), word, lines, clicks, hit])
		said[deg] = hit
		if out == "" and (not full or ready != (lines > 0) or ready != clicks or ready != hit):
			out = "nose %d degrees off the target: loaded %s, the bar says ready %s, the window has %d lines, the volley hit %s" % [roundi(deg), full, ready, lines, hit]
	if out == "" and (not said[0.0] or said[90.0]):
		out = "the volleys hit %s: the test proves nothing" % said
	_me.target_id = 0
	_hold = Callable()
	_me.global_position = was
	arena.ships.erase(foe.ship_id)
	foe.queue_free()
	await _wait(0.5)
	return out


## The pilot's ring stands in the target window only while the nose guns reach the
## target: below an Outpost it stood in empty space (vision, 28 Dec).
func _ring() -> String:
	var at: Vector3 = _me.global_position
	var foe: Node = await _foe("Outpost", at + Vector3(0, 0, -300))
	foe.set_meta("tutorial_safe", true)
	var deep := [0.0]
	_hold = func() -> void:
		_me.velocity = Vector3.ZERO
		_me.ang_velocity = Vector3.ZERO
		_me.global_transform = Transform3D(Basis.IDENTITY, at)
		_me.target_id = foe.ship_id
		foe.velocity = Vector3.ZERO
		foe.global_transform = Transform3D(Basis(Vector3.UP, 0.6), at + Vector3(0, deep[0], -300))
	_ctl._set_heading_from(_me)
	var out := ""
	for row: Array in [["on", 0.0, true], ["above", 60.0, false], ["below", -60.0, false], ["again", 0.0, true]]:
		deep[0] = row[1]
		await _wait(2.0)
		await _snap("ring_%s" % row[0])
		if out == "" and _ctl._split.window_ring != row[2]:
			out = "an Outpost 300 m ahead, %d m up: the ring in its window is %s" % [int(row[1]), "missing" if row[2] else "beside it"]
	_hold = Callable()
	arena.crew.erase(900 + foe.ship_id)
	foe.queue_free()
	arena.ships.erase(foe.ship_id)
	await _wait(0.5)
	return out


## The saw at the bow and at the stern of our ship.
func _sawn() -> String:
	var foe: Node = await _foe("Sawfish", _me.global_position + Vector3(0, 0, -200))
	var arm: int = Saws.arms(foe)[0]
	var at: Vector3 = _me.global_position
	var front := [true]
	_hold = func() -> void:
		_me.velocity = Vector3.ZERO
		_me.ang_velocity = Vector3.ZERO
		_me.global_position = at
		_me.global_basis = Basis.IDENTITY
		foe.velocity = Vector3.ZERO
		foe.online.fill(1)
		foe.inputs["helm"] = {"saw": true}
		foe.global_basis = Basis(Vector3.UP, PI if front[0] else 0.0)
		# The disc in the outermost part of that side.
		var k := 0
		for i in _me.types.size():
			if _me.hp[i] > 0.0 and (_me.cells[i].z < _me.cells[k].z) == front[0] and _me.cells[i].z != _me.cells[k].z:
				k = i
		_me.hp[k] = _me.max_hp[k]
		foe.global_position += _me.global_transform * _me.cell_pos(k) - foe.global_transform * Saws.disc(foe, arm)
	for side: bool in [true, false]:
		front[0] = side
		await _wait(1.0)
		var text: String = _ctl._incoming.text
		await _snap("sawn_%s" % ("bow" if side else "stern"))
		var way := "[%s] + [HOLD SHIFT]  tear free: you lose it%s" % ["S" if side else "W", " and the part behind" if Saws.price_behind(_me, arena) >= 0 else ""]
		if not text.begins_with("SAW IN YOUR ") or text.get_slice("\n", 1) != way:
			return "sawn on at the %s the plate reads '%s'" % ["bow" if side else "stern", text.replace("\n", " / ")]
	# A last cockpit nearly gone: the saw's plate alone, and with the disc in it no
	# order that costs the ship (QA round 95).
	var brain := NearEnd.last_of(_me, "brain")
	var whole: float = _me.hp[brain]
	_me.hp[brain] = _me.max_hp[brain] * 0.18
	await _wait(1.0)
	var two: bool = NearEnd.is_line(_ctl.notice_now())
	foe.saws = PackedInt32Array([arm, _me.ship_id, brain])
	var stood: Vector3 = foe.global_position
	foe.global_position += _me.global_transform * _me.cell_pos(brain) - foe.global_transform * Saws.disc(foe, arm)
	var last: String = _ctl._saw_text(_me)
	# Its teeth only scrape there: backing off is free, so it says that. And with
	# one part left before the cockpit it says what comes next.
	foe.global_position += _me.global_basis.x * 1.5 * _me.CELL
	var scrape: String = _ctl._saw_text(_me) if Saws.scrapes(_me, brain, foe) else "SAW AT YOUR \nit bites"
	foe.global_position -= _me.global_basis.x * 1.5 * _me.CELL
	var hps: PackedFloat32Array = _me.hp.duplicate()
	var near: Array = range(_me.types.size()).filter(func(i): return i != brain and _me.hp[i] > 0.0 and not Saws.vital(_me, i))
	near.sort_custom(func(a, b): return _me.cell_pos(a).distance_to(_me.cell_pos(brain)) < _me.cell_pos(b).distance_to(_me.cell_pos(brain)))
	for i: int in near.slice(1):
		_me.hp[i] = 0.0
	foe.saws = PackedInt32Array([arm, _me.ship_id, near[0]])
	var next: String = _ctl._saw_text(_me)
	_me.hp = hps
	foe.global_position = stood
	_me.hp[brain] = whole
	if not scrape.begins_with("SAW AT YOUR ") or not "get clear" in scrape or not " NEXT\n" in next or not next.ends_with("now: you lose only it"):
		return "at the cockpit: scraping '%s', one part before it '%s'" % [scrape.replace("\n", " / "), next.replace("\n", " / ")]
	if two:
		return "with a saw in the hull a second plate says '%s'" % _ctl.notice_now().replace("\n", " / ")
	if not last.contains("get clear") and not last.ends_with("shoot the saw arm") or "lost" in last:
		return "with the saw in the last cockpit the plate reads '%s'" % last.replace("\n", " / ")
	return ""


## His pilot reels us in: warned from the first pull, before the disc touches.
## The same line in our own hands: the saw's key reels in, and only then.
func _reeled() -> String:
	var foe: Node = arena.ships.values().filter(func(s): return s.team != _me.team and "saw" in s.types).back()
	var at: Vector3 = _me.global_position
	var pulls := [true]
	_hold = func() -> void:
		_me.velocity = Vector3.ZERO
		_me.global_position = at
		_me.global_basis = Basis.IDENTITY
		foe.velocity = Vector3.ZERO
		foe.inputs["helm"] = {}
		foe.saws = PackedInt32Array()
		foe.global_basis = Basis(Vector3.UP, PI)
		foe.global_position = at + Vector3(0, 0, -120)
		foe.hook_on = "ship:%d:0" % _me.ship_id if pulls[0] else ""
		foe.hook_mod = foe.types.find("hook")
		foe.reeling = pulls[0]
		_me.online.fill(1)
		_me.hook_on = "" if pulls[0] else "ship:%d:0" % foe.ship_id
		_me.hook_mod = _me.types.find("hook")
	await _wait(0.6)
	var text: String = _ctl._incoming.text
	await _snap("reeled_in")
	if text != "SAW PULLS YOU IN\n[HOLD SHIFT]  boost, it tears the line":
		return "reeled in to a saw the plate reads '%s'" % text.replace("\n", " / ")
	if _ctl.walk_hud._chips(_me).any(func(c): return str(c[1]).begins_with("HOOKED")):
		return "the pull to a saw is told twice"
	pulls[0] = false
	await _wait(0.6)
	var mine := Saws.words(_me, arena)
	await _snap("reel_in")
	_me.hook_on = ""
	foe.hook_on = ""
	_hold = Callable()
	if mine != [true, "reel in"] or _ctl._incoming.text.contains("SAW"):
		return "with our hook in them the saw's key reads %s, the plate '%s'" % [mine, _ctl._incoming.text]
	await _wait(0.3)
	var still := Saws.words(_me, arena)
	foe.queue_free()   # else it saws on beside the next parts
	arena.ships.erase(foe.ship_id)
	return "" if not true in still else "without a hook the saw's key still reads %s" % [still]


## An enemy's disc lies inside its bracket from every side, and no name on it
## (vision, 28 Dec); with the arm off the bracket is the hull's again.
func _disc_clear() -> String:
	var was: int = await _board("Ranger")
	var foe: Node = await _foe("Sawfish", _me.global_position + Vector3(0, 0, -120))
	foe.set_meta("tutorial_safe", true)
	var arm: int = Saws.arms(foe)[0]
	var at: Vector3 = _me.global_position
	var set_by := [120.0, Basis.IDENTITY]
	_hold = func() -> void:
		for s in [_me, foe]:
			s.velocity = Vector3.ZERO
			s.ang_velocity = Vector3.ZERO
		_me.global_transform = Transform3D(Basis.IDENTITY, at)
		foe.global_transform = Transform3D(set_by[1], at + Vector3(0, 0, -set_by[0]))
	var sv: Control = _ctl._split
	var out := ""
	var seen := 0
	for locked: bool in [false, true]:
		_me.target_id = foe.ship_id if locked else 0
		for far: float in [60.0, 120.0, 300.0]:
			for turn: Array in [[0.0, 0.0], [90.0, 0.0], [180.0, 0.0], [-90.0, 0.0], [90.0, 35.0], [0.0, 80.0]]:
				set_by[0] = far
				set_by[1] = Basis(Vector3.UP, deg_to_rad(turn[0])) * Basis(Vector3.RIGHT, deg_to_rad(turn[1]))
				await _wait(0.35)
				var cam: Camera3D = sv._cams[0]
				var mid: Vector3 = foe.global_transform * Saws.disc(foe, arm)
				var disc := Rect2(cam.unproject_position(mid), Vector2.ZERO)
				for d: Vector3 in [cam.global_basis.x, -cam.global_basis.x, cam.global_basis.y, -cam.global_basis.y]:
					disc = disc.expand(cam.unproject_position(mid + d * SawArt.R))
				var here: Array = sv._marks_at.filter(func(r: Rect2) -> bool: return r.has_point(cam.unproject_position(foe.global_position)))
				if here.is_empty():
					continue
				seen += 1
				if turn[0] == 90.0 and turn[1] == 0.0 and far == 120.0:
					await _snap("disc_%s" % ("target" if locked else "seen"))
				if out == "" and not (here[0] as Rect2).grow(3.0).encloses(disc):
					out = "at %d m, turned %s, the disc %s sticks out of the bracket %s" % [int(far), turn, disc, here[0]]
				for n: Rect2 in sv._names_placed:
					if out == "" and n.intersects(disc):
						out = "at %d m, turned %s, a name %s lies on the disc %s" % [int(far), turn, n, disc]
	foe.hp[arm] = 0.0
	if out == "" and not is_equal_approx(Saws.frame(foe), foe.radius):
		out = "the arm is off, and the bracket still counts it"
	print("[hints] the disc looked at %d times" % seen)
	_me.target_id = 0
	foe.queue_free()
	arena.ships.erase(foe.ship_id)
	await _leave(was)
	return out if out != "" or seen > 24 else "the enemy's bracket seen only %d times" % seen


## Sawn on with somebody at a gun: "shoot the saw arm" only while that gun reaches
## it, with the sign on the arm; else the title alone, never the pilot's order.
func _saw_seats() -> String:
	var was: int = await _board("Vanguard")
	arena.crew[DANA] = {"team": int(_me.team), "ship": _me.ship_id, "seat": "", "walk": 0, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
	arena._put_in_seat(1, _me.ship_id, "gun1")
	arena._put_in_seat(DANA, _me.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	var foe: Node = await _foe("Sawfish", _me.global_position + Vector3(0, 0, -200))
	var arm: int = Saws.arms(foe)[0]
	var at: Vector3 = _me.global_position
	var side := [Vector3(0, 0, -1)]
	_hold = func() -> void:
		_me.online.fill(1)
		foe.online.fill(1)
		foe.inputs["helm"] = {"saw": true}
		for s in [_me, foe]:
			s.velocity = Vector3.ZERO
			s.ang_velocity = Vector3.ZERO
			s.hp = s.max_hp.duplicate()
		_me.global_transform = Transform3D(Basis.IDENTITY, at)
		foe.global_basis = Basis.looking_at(-side[0], Vector3.UP if absf(side[0].y) < 0.5 else Vector3.RIGHT)
		var k := 0
		for i in _me.types.size():
			if _me.cell_pos(i).dot(side[0]) > _me.cell_pos(k).dot(side[0]):
				k = i
		foe.global_position += _me.global_transform * _me.cell_pos(k) - foe.global_transform * Saws.disc(foe, arm)
	_me.target_id = foe.ship_id
	var out := ""
	var told := {true: 0, false: 0}
	for d: Vector3 in [Vector3.FORWARD, Vector3.BACK, Vector3.LEFT, Vector3.RIGHT, Vector3.UP, Vector3.DOWN]:
		side[0] = d
		for k in 10:   # the bite comes a beat after the disc is there
			await _wait(0.4)
			if not Saws.on_us(_me, arena).is_empty():
				break
		await _wait(1.2)   # past the second a gun counts as reaching after it swung off
		var text: String = _ctl._incoming.text
		var can: bool = BoarderNeeds.reaches(_me, "gun1", [arm], foe, "test")
		BoarderNeeds._reached.erase("gun1test")
		if Saws.on_us(_me, arena).is_empty():
			continue
		told[can] += 1
		await _snap("gun_sawn_%s_%d" % ["order" if can else "none", told[can]])
		var signs: int = _marks_on_arm()
		if can and out == "":   # whoever saws need not be the target
			_me.target_id = 0
			for k in 6:   # the window closes first; a slow machine draws two pictures in that time
				await _wait(0.4)
				if not _ctl._markers.pod_marks.is_empty():
					break
			if _ctl._markers.pod_marks.is_empty():
				out = "not our target, and its arm wears no sign"
			_me.target_id = foe.ship_id
		print("[hints] gun 1, saw from %s, reaches %s: '%s', signs %d" % [d, can, text.replace("\n", " / "), signs])
		if out == "" and (not text.begins_with("SAW IN YOUR ") or text.contains(SawOrder.ARM) != can or "pilot" in text or "SHIFT" in text or (not can and text.contains("\n"))):
			out = "saw from %s, gun 1 reaches the arm: %s, and it reads '%s'" % [d, can, text.replace("\n", " / ")]
		elif out == "" and (signs > 0) != can:
			out = "saw from %s, the order stands: %s, and the arm wears %d signs" % [d, can, signs]
	arena._put_in_seat(DANA, 0, "")
	arena.crew.erase(DANA)
	arena._put_in_seat(1, _me.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	_me.target_id = 0
	foe.queue_free()
	arena.ships.erase(foe.ship_id)
	await _leave(was)
	return out if out != "" or told[true] > 0 and told[false] > 0 else "both cases wanted, seen %s" % told


func _marks_on_arm() -> int:
	var out := 0
	for c: Node in [_ctl._split, _ctl._target_view, _ctl._markers if "_markers" in _ctl else null]:
		if c != null and is_instance_valid(c) and c.is_visible_in_tree():
			out += c.pod_marks.size()
	return out


## At the helm, the disc in the last cockpit and our guns quicker than it: the pilot's
## order is the arm, and it wears the sign on the pilot's own screen.
func _saw_pilot() -> String:
	var was: int = await _board("Ranger")
	var brain := NearEnd.last_of(_me, "brain")
	var foe: Node = await _foe("Sawfish", _me.global_position + Vector3(0, 0, -200))
	var arm: int = Saws.arms(foe)[0]
	var at: Vector3 = _me.global_position
	# Nothing left beside the cockpit in front, and an arm nearly through.
	var gone: Array = range(_me.types.size()).filter(func(i: int) -> bool: return i != brain and not (_me.seat_of[i] == "helm" and Defs.MODULES[_me.types[i]].has("weapon")) and _me.cell_pos(i).distance_to(_me.cell_pos(brain)) < 9.0 and not Saws.vital(_me, i))
	_hold = func() -> void:
		_me.online.fill(1)
		foe.online.fill(1)
		foe.inputs["helm"] = {"saw": true}
		for s in [_me, foe]:
			s.velocity = Vector3.ZERO
			s.ang_velocity = Vector3.ZERO
		_me.hp = _me.max_hp.duplicate()
		for i: int in gone:
			_me.hp[i] = 0.0
		foe.hp[arm] = 20.0   # so little that 36 a second is quicker than the saw in 80
		_me.global_transform = Transform3D(Basis.IDENTITY, at)
		foe.global_basis = Basis(Vector3.UP, PI)
		foe.global_position += _me.global_transform * _me.cell_pos(brain) - foe.global_transform * Saws.disc(foe, arm)
	_me.target_id = foe.ship_id
	for k in 10:
		await _wait(0.4)
		if _ctl._incoming.text != "":
			break
	await _wait(1.0)
	var text: String = _ctl._incoming.text
	await _snap("pilot_shoots_the_arm")
	var signs := _marks_on_arm()
	var sv: Control = _ctl._split
	var over: int = sv.own_marks.filter(func(q: Rect2) -> bool: return sv.pod_marks.any(func(o: Rect2) -> bool: return o.intersects(q))).size()
	var none: bool = sv.own_marks.is_empty()
	# What was lost keeps its fact over it, its order comes back once the saw is out.
	_ctl.plates.now = {}
	_ctl._show_notice(_ctl.loss_words("o2", "BROKEN"))
	await _wait(0.5)
	await _snap("fact_over_the_order")
	var bare: String = _ctl.notice_now()
	var whole := ""
	var keep := _hold
	_hold = func() -> void:
		keep.call()
		foe.global_position += Vector3(0, 0, -400)
	for k in 8:
		await _wait(0.4)
		whole = _ctl.notice_now()
		if _ctl._incoming.text == "" and whole != bare:
			break
	print("[hints] the loss over it: '%s', after it '%s'" % [bare, whole])
	print("[hints] own marks %d, on the sign %d" % [sv.own_marks.size(), over])
	print("[hints] pilot: '%s', signs %d" % [text.replace("\n", " / "), signs])
	_me.target_id = 0
	foe.queue_free()
	arena.ships.erase(foe.ship_id)
	await _leave(was)
	if bare != "O2 GENERATOR BROKEN: air runs out" or not whole.begins_with(bare + ", go there and hold "):
		return "over the saw's order the loss reads '%s', after it '%s'" % [bare, whole]
	if over > 0 or none:
		return "%d marks of our own lost parts stand in the sign on the arm, none at all: %s" % [over, none]
	return "" if text.ends_with(SawOrder.ARM) and signs > 0 else "at the helm, the saw in the last cockpit: '%s', %d signs" % [text.replace("\n", " / "), signs]


## Our own saw bites: SHIFT and SPACE keep their places in the key row.
func _saw_keys() -> String:
	var was: int = await _board("Sawfish")
	var foe: Node = await _foe("Vanguard", _me.global_position + Vector3(0, 0, -300))
	foe.set_meta("tutorial_safe", true)
	var arm: int = Saws.arms(_me)[0]
	var at: Vector3 = _me.global_position
	var on := [false]
	_hold = func() -> void:
		for s in [_me, foe]:
			s.velocity = Vector3.ZERO
			s.ang_velocity = Vector3.ZERO
			s.hp = s.max_hp.duplicate()
			s.online.fill(1)
		_me.global_transform = Transform3D(Basis.IDENTITY, at)
		foe.global_basis = Basis.IDENTITY
		var k := 0
		for i in foe.types.size():
			if foe.cells[i].z > foe.cells[k].z:
				k = i
		foe.global_position += _me.global_transform * Saws.disc(_me, arm) - foe.global_transform * foe.cell_pos(k)
		if not on[0]:
			foe.global_position.z -= 60.0
	_me.target_id = foe.ship_id
	ShipSystems.mark_foe_hit(_me, int(foe.team))
	var ph: Control = _ctl._pilot_hud
	await _wait(2.5)
	var before: Rect2 = Clarity.travel_row_rect
	var said: String = ph.row_words
	await _snap("saw_keys_before")
	on[0] = true
	await _wait(1.2)
	var now: Rect2 = Clarity.travel_row_rect
	await _snap("saw_keys_bite")
	print("[hints] key row '%s' at %s, with the saw '%s' at %s" % [said, before, ph.row_words, now])
	var out := ""
	if not ph.row_words.begins_with(said.get_slice(", saw", 0)) or not ph.row_words.ends_with("saw"):
		out = "the row reads '%s' before and '%s' at the bite" % [said, ph.row_words]
	elif absf(now.position.x - before.position.x) > 1.0 or absf(now.position.y - before.position.y) > 1.0:
		out = "the keys moved: %s before, %s at the bite" % [before, now]
	elif _ctl._volley_bar.head_now.contains("2/2 GUNS"):
		out = "every gun can hit it, and the title counts them: '%s'" % _ctl._volley_bar.head_now
	_me.target_id = 0
	foe.queue_free()
	arena.ships.erase(foe.ship_id)
	await _leave(was)
	return out


## A bot of theirs shoots at us in our seat, the room on fire: the shooter is
## told first, with the key to stand up; when it is down, the fire again.
func _shot_at(id: int, bot: int) -> String:
	var I := preload("res://scripts/interior/interior.gd")
	var hud: Control = _ctl.walk_hud
	var seat: Vector3i = I.seat_tile(_me, "helm")
	var from: Vector3 = arena.avatar_pos[bot][1]
	_me.fires[seat] = 1.0
	for k in 3:
		arena._hand_shot_fx.rpc(id, from, I.tile_center(seat), arena.crew[bot].team, 1, bot)
		await _wait(0.3)
	var said: Array = hud.air_drawn.duplicate()
	arena._shot_at_me[2] = Defs.game_time()
	await _snap("shot_at")
	arena.crew[bot]["dead"] = 1.0   # it is down: nothing may claim a shooter
	await _wait(0.3)
	var after: Array = hud.air_drawn.duplicate()
	_me.fires.erase(seat)
	if said.is_empty() or said[0] != "BOARDER SHOOTS YOU" or said[1] != ["F", "stand up and shoot back"]:
		return "shot at in the seat the plate reads %s" % [said]
	if Clarity.card_windows.any(func(c): return c.intersects(said[2])):
		return "the shooter's plate %s lies on the target window" % said[2]
	if after.is_empty() or after[0] != "THIS ROOM: FIRE":
		return "with the shooter gone the plate reads %s" % [after]
	return ""


## Shot at on foot; and the title of a warning is nobody who marks.
func _titles() -> String:
	# On foot the shooter is told in the one row at the bottom, over no figure.
	var I := preload("res://scripts/interior/interior.gd")
	var here: Vector3 = I.tile_center(I.nearest_walkable(_me, I.seat_tile(_me, "helm") + Vector3i(1, 0, 2)))
	arena._put_on_foot(1, _me.ship_id, here)
	arena.crew[961] = {"team": 1 - int(_me.team), "ship": 0, "seat": "", "walk": _me.ship_id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	arena.avatar_pos[961] = [_me.ship_id, here + Vector3(0, 0, -1.2), 0.0]
	arena._sync_crew.rpc(arena.crew)
	await _wait(1.0)
	_me.fires[I.tile_of(here)] = 0.6
	arena._hand_shot_fx.rpc(_me.ship_id, here + Vector3(0, 0.9, -1.2), here, 1 - int(_me.team), 1, 961)
	await _wait(0.4)
	var hud: Control = _ctl.walk_hud
	var rows: Array = hud.rows_drawn.map(func(r): return r[0])
	var plate: Array = hud.air_drawn.duplicate()
	arena._shot_at_me[2] = Defs.game_time()   # a busy machine is slow to take the picture
	await _snap("shot_at_on_foot")
	var tag: Label3D = arena._avatars[961].get_node("NameTag")
	if tag.text != "BOARDER":
		return "an enemy on foot in our ship is called '%s'" % tag.text
	# Hand to hand with one of ours: two names, both free.
	arena.crew[962] = {"team": _me.team, "ship": 0, "seat": "", "walk": _me.ship_id, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
	arena.avatar_pos[962] = [_me.ship_id, here + Vector3(0.1, 0, -1.3), 0.0]
	await _wait(0.6)
	await _snap("names_hand_to_hand")
	var names := [961, 962].map(func(p): return arena._avatars[p].get_meta("tag_at", null))
	if names.has(null):
		return "the names of two hand to hand were never placed: %s" % [names]
	arena.crew.erase(962)
	arena.avatar_pos.erase(962)
	# The plate goes when he leaves off, not when its six seconds are up.
	_ctl.plates.now = {}
	_ctl._show_notice("BOARDER BREAKING THE COCKPIT")
	var broke_first: String = _ctl.plates.now.get("text", "")
	await _wait(1.8)
	var broke_then: String = _ctl.plates.now.get("text", "")
	if not broke_first.begins_with("BOARDER BREAKING") or broke_then == broke_first:
		arena.crew.erase(961)
		arena.avatar_pos.erase(961)
		return "nobody breaks the cockpit, the plate reads '%s', later '%s'" % [broke_first, broke_then]
	# One deck under your feet: the floor hides his name as it hides him.
	arena.avatar_pos[961] = [_me.ship_id, here + Vector3(0, -3, 0.2), 0.0]
	await _wait(0.6)
	var through: bool = tag.no_depth_test
	if names[0].intersects(names[1]) or through:
		arena.crew.erase(961)
		arena.avatar_pos.erase(961)
		return "a friend's name lies on the boarder's: %s" % [names] if not through else "the name of a boarder one deck below stands in your room"
	_me.fires.clear()
	arena.crew.erase(961)
	arena.avatar_pos.erase(961)
	if rows != ["BOARDER SHOOTS YOU: shoot back"] or not plate.is_empty():
		return "shot at on foot the rows read %s, the plate %s" % [rows, plate]
	var fought: bool = Clarity.fighting
	var line: String = _ctl._incoming.text
	Clarity.fighting = true
	var tops := {}
	for text: String in ["", "INCOMING 1 laser 2.0 s", "INCOMING 1 laser 2.0 s\n1 rocket"]:
		_ctl._incoming.text = text
		tops[hud._big_top()] = true
	Clarity.fighting = fought
	_ctl._incoming.text = line
	if tops.size() != 1:
		return "in a fight the big plate stands at %s, by what comes in" % [tops.keys()]
	return "a warning's title counts as a person who marks" \
		if _ctl.is_person("YOUR Mosquito IS A WRECK") or not _ctl.is_person("Mara") or _ctl.is_person("EMERGENCY JUMP") else ""


## A warhead on its way: one order, by the shield, and never "fly away".
func _warhead() -> String:
	_hold = Callable()
	var spot: Vector3 = _me.global_position + Vector3(0, -900, 900)
	var id: int = arena.spawn_ship_at(int(_me.team), "Redoubt", DesignLib.get_design("Redoubt"), spot, 0.0, int(_me.system))
	await _wait(0.5)
	arena._put_in_seat(1, id, "helm")
	arena._sync_crew.rpc(arena.crew)
	_me = arena.ships.get(id)
	var foe: Node = await _foe("Watchtower", spot + Vector3(0, 0, -600))
	var pose := [Basis.IDENTITY, [], false]   # how we lie, the shields that are down, do we fly towards it
	_hold = func() -> void:
		_me.velocity = Vector3(0, 0, -15) if pose[2] else Vector3.ZERO
		_me.ang_velocity = Vector3.ZERO
		if not pose[2]:
			_me.global_position = spot
		_me.global_basis = pose[0]
		_me.set_meta("bots_gone", true)   # nobody shoots it down
		foe.velocity = Vector3.ZERO
		foe.global_position = spot + Vector3(0, 0, -600)
		foe.inputs["helm"] = {}
		for i in _me.cooldown.size():
			_me.cooldown[i] = 9.0
		for k in _me.shield_arc_hp.size():
			_me.shield_arc_hp[k] = 0.0 if k in pose[1] else _me.arc_max(k)
	var sides := {}
	for k in _me.shield_mods.size():
		sides[k] = _me.arc_dir(k)
	var not_right: Array = sides.keys().filter(func(k): return sides[k].x < 0.7)
	var not_left: Array = sides.keys().filter(func(k): return sides[k].x > -0.7)
	var not_front: Array = sides.keys().filter(func(k): return sides[k].z > -0.7)
	if not_right.size() == sides.size() or not_left.size() == sides.size():
		return "the Redoubt's shields point %s" % [sides]
	await _wait(0.5)
	foe.target_id = _me.ship_id
	arena.fire(foe, Warhead.WEAPON, foe.global_position + Vector3(0, foe.radius + 6.0, 0), Vector3(0, 45, 0), "gun1")
	await _wait(1.5)
	var nodes := func() -> Array: return arena._proj_nodes.values().filter(func(m): return m.get_meta("weapon") == Warhead.WEAPON and not m.get_meta("ended", false))
	if nodes.call().is_empty():
		return "the warhead does not fly"
	# [picture, how we lie, shields down, the order]
	var from := Vector3.FORWARD   # the last stretch comes in flat, from ahead
	var flat := Basis.IDENTITY
	for e: Array in [["front", flat, [], "keep your front to it"], ["away", Basis(Vector3.UP, 2.0), not_front, "[HOLD D]  turn your front to it"],
			["left", flat, not_left, "[HOLD D]  turn your left side to it"], ["right", flat, not_right, "[HOLD A]  turn your right side to it"],
			["left_near", Basis(Quaternion(Vector3.LEFT, from)), not_left, "keep your left side to it"], ["none", flat, sides.keys(), "shoot it down"]]:
		pose[0] = e[1]
		pose[1] = e[2]
		WarheadWarn.clear()   # a new flight: else the order before stands its 3 s
		_ctl._set_heading_from(_me)
		await _wait(0.8)
		var text: String = _ctl._incoming.text
		var lies := 0   # a star's name stood across WARHEAD (29 Dec)
		var said_on := []
		for _k in (4 if e[0] == "left_near" else 0):   # (its flight is short)
			await RenderingServer.frame_post_draw
			var sign: Rect2 = _ctl._body_warn._way_own if _ctl._body_warn.warhead_rect.has_area() else Rect2()
			var over: Array = arena.galaxy.name_faults([sign]) if sign.has_area() else []
			lies += int(not over.is_empty())
			said_on = over if not over.is_empty() else said_on
		print("[warhead] %s: names on its sign in %d of 4 pictures %s" % [e[0], lies, said_on])
		if lies > 1:
			return "a warhead, %s: %s" % [e[0], said_on]
		await _snap("warhead_%s" % e[0])
		var order := text.get_slice("\n", 1)
		if not text.begins_with("ANTIMATTER WARHEAD   ") or order != e[3]:
			return "a warhead, %s: the plate reads '%s'" % [e[0], text.replace("\n", " / ")]
	# What the order promises is what happens, and when.
	pose[0] = flat
	pose[1] = []
	pose[2] = true
	var struck := false
	var said := -1.0
	var t0 := 0.0
	while not nodes.call().is_empty():
		await get_tree().physics_frame
		if said < 0.0 and WarheadWarn.secs < 5.0:
			said = WarheadWarn.secs
			t0 = Defs.game_time()
			struck = true
	var took := Defs.game_time() - t0
	print("  the warhead: said %.1f s, took %.1f s" % [said, took])
	if not struck or absf(took - said) > 0.7:
		return "said it strikes in %.1f s, it took %.1f s" % [said, took]
	if not _me.alive or _me.health_fraction() < 0.9:
		return "told to keep the shield to it, and the hull took it"
	return await _doors(foe)


## At the gun that fires one: over the open doors no line calls for a click.
func _doors(foe: Node) -> String:
	var spot: Vector3 = _me.global_position + Vector3(0, -900, 0)
	var id: int = arena.spawn_ship_at(int(_me.team), "Watchtower", DesignLib.get_design("Watchtower"), spot, 0.0, int(_me.system))
	await _wait(0.5)
	_me = arena.ships.get(id)
	var tube: int = _me.types.find(Warhead.LAUNCHER)
	arena._put_in_seat(1, id, _me.seat_of[tube])
	arena._sync_crew.rpc(arena.crew)
	var gap := [500.0]
	_hold = func() -> void:
		_me.velocity = Vector3.ZERO
		_me.ang_velocity = Vector3.ZERO
		_me.global_position = spot
		_me.global_basis = Basis.IDENTITY
		foe.velocity = Vector3.ZERO
		foe.global_position = spot + Vector3(0, 0, -gap[0])
	_me.target_id = foe.ship_id
	if not Warhead.load_one(_me, tube):
		return "the Watchtower's launcher takes no warhead"
	await _wait(1.0)
	Warhead.open(_me, tube, _me.seat_of[tube], arena)
	await _wait(1.0)
	var said := [_ctl._volley_bar.head_now]
	await _snap("doors_open")
	gap[0] = 120.0
	await _wait(0.5)
	said.append(_ctl._volley_bar.head_now)
	await _snap("doors_close")
	Warhead._shut(_me)
	if not said[0].begins_with("WARHEAD LEAVES IN ") or said[1] != "TOO CLOSE: it needs %d m" % roundi(Warhead.NEAR):
		return "over the open doors the weapon bar reads %s" % [said]
	return ""


## Empty seats: NO ONE and nothing else at every gun nobody sits at, four in one
## row until Tab, none in the pilot's weapon bar; the control room's guns carry
## the mark of who is in it.
func _empty_seats() -> String:
	var was: int = _me.ship_id
	var bar: Control = _ctl.ship_bar
	var guns := func() -> Array: return bar._sys.filter(func(g): return str(g.key).begins_with("gun"))
	var out := ""
	for name: String in ["Wayfarer", "Ranger", "Vanguard", "Citadel"]:
		var spot: Vector3 = _me.global_position + Vector3(0, 1200, 0)
		var id: int = arena.spawn_ship_at(int(_me.team), name, DesignLib.get_design(name), spot, 0.0, int(_me.system))
		await _wait(0.5)
		arena._put_in_seat(1, id, "helm")
		arena._sync_crew.rpc(arena.crew)
		_me = arena.ships.get(id)
		_me.set_meta("tutorial_safe", true)
		var seats: PackedStringArray = _me.seat_of.duplicate()
		_hold = func() -> void:
			_me.velocity = Vector3.ZERO
			_me.global_position = spot
		await _wait(1.5)
		var rows: Array = guns.call()
		await _snap("empty_" + name.to_lower())
		if rows.is_empty() and name in ["Vanguard", "Citadel"] or rows.any(func(g): return bar._row_tag(g) != "NO ONE" or g.word != ""):
			out = "%s alone: %s" % [name, rows.map(func(g): return [g.name, bar._row_tag(g), g.word])]
		elif _ctl._volley_bar.seats_now.values().any(func(w): return "NO ONE" in w) and _ctl._volley_bar.strip:
			out = "the pilot's weapon bar shows a gun nobody can fire: %s" % _ctl._volley_bar.seats_now
		if name == "Vanguard" and out == "":   # a second person, at GUN 1
			arena.crew[950] = {"team": _me.team, "ship": id, "seat": "gun1", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
			Net.players[950] = "Anna"
			await _wait(0.6)
			await _snap("two_vanguard")
			var tags: Array = guns.call().map(func(g): return bar._row_tag(g))
			arena.crew.erase(950)
			if tags.count("NO ONE") != tags.size() - 1:
				out = "with a second person at GUN 1 the guns say %s" % [tags]
			await _wait(0.4)
		if name == "Vanguard" and out == "":   # the same ship with a fourth gunner
			var last: Array = range(_me.types.size()).filter(func(i): return str(_me.seat_of[i]).begins_with("gun") and _me.seat_of.count(_me.seat_of[i]) > 1)
			_me.seat_of[last[-1]] = "gun4"
			_me.design.seats.append("gun4")
			await _wait(0.6)
			rows = guns.call()
			await _snap("empty_folded")
			_tab(true)
			await _wait(0.6)
			var open: int = guns.call().size()
			_tab(false)
			_me.seat_of = seats
			_me.design.seats.erase("gun4")
			if rows.size() != 1 or rows[0].name != "GUNS 1 TO 4" or bar._row_tag(rows[0]) != "NO ONE" or open != 4:
				out = "four empty guns: %s, with Tab %d rows" % [rows.map(func(g): return g.name), open]
		elif name == "Citadel" and out == "":
			arena.crew[950] = {"team": _me.team, "ship": id, "seat": "control", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
			await _wait(1.0)
			var room: Array = bar._sys.filter(func(g): return g.key == "control")
			var run: Array = guns.call().filter(func(g): return g.has("linked"))
			await _snap("control_room")
			var n: int = run.reduce(func(a, g): return a + int(g.linked), 0)
			var on: int = run.reduce(func(a, g): return a + g.parts.filter(func(i): return _me.is_online(i) and ControlLinks.gun_seat(_me, i, true) == "control").size(), 0)
			if n == 0 or room[0].runs != on or room[0].idle != n - on or [bar.room_line(3, 1), bar.room_line(0, 1)] != ["runs 3 guns", "1 gun OFF"] or run.any(func(g): return bar._row_tag(g) in ["NO ONE", ""]):
				out = "in the control room %s, the guns %s" % [room.map(func(g): return g.runs), run.map(func(g): return [g.name, g.linked, bar._row_tag(g)])]
			arena.crew.erase(950)
			if out == "":   # and with me in it they are mine, never my own initials
				arena._put_in_seat(1, id, "control")
				arena._sync_crew.rpc(arena.crew)
				await _wait(1.0)
				await _snap("control_room_me")
				var mine: Array = guns.call().filter(func(g): return g.has("linked")).map(func(g): return bar._row_tag(g))
				if mine.is_empty() or mine.any(func(t): return t != "YOU"):
					out = "I am in the control room, and the guns I fire say %s" % [mine]
		if out != "":
			break
	_hold = Callable()
	arena._put_in_seat(1, was, "helm")
	arena._sync_crew.rpc(arena.crew)
	_me = arena.ships.get(was)
	await _wait(0.5)
	return out


## Another ship of ours under me, at `seat`; `done` brings me back.
var _boarded := 0   # a place of its own for each: a saw ate the ship of the part before


func _board(name: String) -> int:
	var was: int = _me.ship_id
	var id: int = arena.spawn_ship_at(int(_me.team), name, DesignLib.get_design(name), _me.global_position + Vector3(300.0 * _boarded, 1600, 0), 0.0, int(_me.system))
	await _wait(0.5)
	_boarded += 1
	arena._put_in_seat(1, id, "helm")
	arena._sync_crew.rpc(arena.crew)
	_me = arena.ships.get(id)
	_me.set_meta("tutorial_safe", true)
	await _wait(1.0)
	return was


func _leave(was: int) -> void:
	_hold = Callable()
	arena._put_in_seat(1, was, "helm")
	arena._sync_crew.rpc(arena.crew)
	_me = arena.ships.get(was)
	await _wait(0.5)


## An enemy who jumps out: the words that say so lie on no ship's name (QA, 29 Dec).
func _jump_words() -> String:
	var foe: Node = await _foe("Ranger", _me.global_position + _me.global_basis * Vector3(0, 30, -300))
	var rh: Control = _ctl.get_tree().root.find_children("*", "Control", true, false).filter(func(c): return "jump_words" in c).front()
	var was_target: int = _me.target_id
	var out := ""
	for row: Array in [["ahead", Vector3(0, 30, -300), false], ["near", Vector3(40, 20, -110), false], ["target", Vector3(0, 30, -300), true], ["target_near", Vector3(40, 20, -110), true], ["low", Vector3(-60, -70, -260), false]]:
		_hold = func() -> void:
			foe.jump_charge = 0.4
			foe.jump_note = "EMERGENCY JUMP"
			foe.global_position = _me.global_position + _me.global_basis * row[1]
			_me.target_id = foe.ship_id if row[2] else 0
		await _wait(1.0)
		await _snap("jump_words_" + row[0])
		var said: Array = rh.jump_words.get(foe.ship_id, [])
		var name: Array = _ctl._split.names_said.get(foe.ship_id, [])
		print("[hints] jumping out, %s: %s, its name %s, bracket %s" % [row[0], said, name, Clarity.target_bracket if row[2] else Rect2()])
		if out != "":
			continue
		if said.is_empty() or Engine.get_process_frames() - int(said[2]) > 3 or not str(said[0]).begins_with("JUMPING OUT"):
			out = "%s: nothing says that they jump out (%s)" % [row[0], said]
		elif not name.is_empty() and Engine.get_process_frames() - int(name[2]) <= 3 and (name[1] as Rect2).intersects(said[1]):
			out = "%s: '%s' at %s lies on '%s' at %s" % [row[0], said[0], said[1], name[0], name[1]]
		elif Clarity.card_windows.any(func(c: Rect2) -> bool: return c.intersects(said[1])):
			out = "%s: JUMPING OUT lies on the target window" % row[0]
		elif Clarity.own_ship_now().intersects(said[1]):
			out = "%s: '%s' at %s lies on my own ship %s" % [row[0], said[0], said[1], Clarity.own_ship_now()]
		elif Clarity.nose_now().intersects(said[1]):
			out = "%s: '%s' at %s lies across my aim %s" % [row[0], said[0], said[1], Clarity.nose_now()]
		elif row[2] and Clarity.target_bracket.intersects(said[1]):
			out = "%s: '%s' at %s lies on the target's bracket %s" % [row[0], said[0], said[1], Clarity.target_bracket]
	_hold = Callable()
	_me.target_id = was_target
	arena.ships.erase(foe.ship_id)
	foe.queue_free()
	await _wait(0.5)
	return out


## News comes in over a moment and never moves while it stands, whatever the YOU plate
## above it does; an alarm is whole at once (vision, 29 Dec).
func _news_soft() -> String:
	_hold = func() -> void:
		_me.velocity = Vector3.ZERO
	var out := ""
	var n: Label = _ctl._notice
	var clear := func() -> void:
		_ctl.plates = TopPlates.new()
		n.text = ""
		n.modulate.a = 0.0
	for row: Array in [["SCOUTING: Discovered Morqutir", true], ["2 FINDS in Kera: a wreck and a cache", true], [Objectives.WIN, true], ["Survey complete: 3 ore fields", true],
			["BOARDERS IN THE REACTOR: 2", false], ["YOUR OUTPOST UNDER ATTACK: at home", false], ["GUN 1 BROKEN, go there and hold {fix}", false], ["TARGET Ranger", false]]:
		clear.call()
		await _wait(0.3)
		_ctl._show_notice(row[0])
		var first: float = n.modulate.a * n.self_modulate.a
		await _wait(0.6)
		var then: float = n.modulate.a * n.self_modulate.a if n.text != "" and str(_ctl.plates.now.get("text", "")) == row[0] else -1.0
		print("[hints] '%s' comes in at %.2f, then %.2f" % [row[0].left(30), first, then])
		if out == "" and then < 0.99:
			out = "'%s' never stood whole (%.2f)" % [row[0], then]
		elif out == "" and row[1] != (first < 0.05):
			out = "'%s' begins at %.2f" % [row[0], first]
	# News after news: the old one leaves as softly.
	clear.call()
	_ctl._show_notice("Survey complete: 3 ore fields")
	await _wait(0.6)
	_ctl._show_notice("Print finished: Dart")
	var leaves: Node = n.get_parent().get_node_or_null("NoticeLeaves")
	if out == "" and (leaves == null or not str(leaves.text).begins_with("Survey") or n.self_modulate.a > 0.05):
		out = "one line is swapped for the next in one frame"
	await _wait(0.6)
	if out == "" and n.get_parent().get_node_or_null("NoticeLeaves") != null:
		out = "the old line never left"
	# The YOU plate comes, goes, comes with two lines: the news stays where it is.
	for first_you: String in ["GLOWING NEBULA · nobody sees past 600 m", ""]:
		clear.call()
		_you_line = first_you
		await _wait(0.4)
		_ctl._show_notice("Survey complete: 3 ore fields")
		await _wait(0.5)
		var home: Rect2 = Clarity.notice_now()
		await _snap("news_soft_%s" % ("you" if first_you != "" else "bare"))
		_you_line = "" if first_you != "" else "GLOWING NEBULA · nobody sees past 600 m"
		await _wait(0.7)
		await _snap("news_soft_%s_then" % ("you" if first_you != "" else "bare"))
		var now := Clarity.notice_now()
		print("[hints] news at %s, then %s with YOU %s" % [home, now, Clarity.you_now()])
		if out == "" and (not home.has_area() or home.position.distance_to(now.position) > 0.6):
			out = "news moves from %s to %s as the YOU plate %s" % [home, now, "goes" if first_you != "" else "comes"]
		elif out == "" and _you_line != "" and (not Clarity.you_now().has_area() or Clarity.you_now().intersects(now)):
			out = "the YOU plate at %s has no place over the news at %s" % [Clarity.you_now(), now]
	# A second line of the YOU plate: nothing under it moves.
	var bw: Control = _ctl._body_warn
	var tall := [bw.fog_spot(Vector2(478, 52), Vector2(1280, 720), [], Rect2(), func(r): return r.intersects(Clarity.notice_now())), bw.fog_spot(Vector2(300, 29), Vector2(1280, 720), [], Rect2(), func(r): return r.intersects(Clarity.notice_now()))]
	if out == "" and (absf(tall[0].end.y - tall[1].end.y) > 0.5 or tall[0].intersects(Clarity.notice_now()) or not Clarity.notice_now().has_area()):
		out = "the YOU plate hops as it loses a line: %s, %s, news %s" % [tall[0], tall[1], Clarity.notice_now()]
	_you_line = ""
	clear.call()
	_hold = Callable()
	return out


## The ring on a jumping enemy's drive, and the words to hit it, only where a shot from
## me meets the drive; covered it is the quiet ring and what to do (vision, 29 Dec).
func _drive_ring() -> String:
	var rh: Control = _ctl.get_tree().root.find_children("*", "Control", true, false).filter(func(c): return "jump_words" in c).front()
	var was_target: int = _me.target_id
	var out := ""
	var seen := {}
	for row: Array in [["Ranger", "bow", 0.0, 260.0], ["Ranger", "stern", PI, 260.0], ["Ranger", "side", PI / 2.0, 260.0], ["Vanguard", "bow", 0.0, 320.0], ["Vanguard", "stern", PI, 320.0],
			["Citadel", "bow", 0.0, 420.0], ["Citadel", "stern", PI, 420.0], ["Citadel", "deep", PI, 420.0], ["Ranger", "far", PI, 1050.0]]:
		var plan: Dictionary = DesignLib.get_design(row[0])
		if row[1] == "deep":   # no ship of ours has its drive that deep: one somebody built
			plan.cells = plan.cells.filter(func(c): return c[0] != "jump_l")
			for c: Array in plan.cells:
				if c[1] == -2 and c[2] == 0 and c[3] == 1:
					c[0] = "jump"
		var foe: Node = await _foe(row[0], _me.global_position + _me.global_basis * Vector3(0, 30, -row[3]), plan)
		var began := Defs.game_time()
		var drives := range(foe.types.size()).filter(func(i): return foe.hp[i] > 0.0 and not foe.ghost[i] and float(Defs.MODULES[foe.types[i]].get("jump", 0)) > 0.0)
		_hold = func() -> void:
			foe.jump_charge = 0.2 + (Defs.game_time() - began) / Defs.EMERGENCY_CHARGE
			foe.jump_note = "EMERGENCY JUMP"
			foe.global_position = _me.global_position + _me.global_basis * Vector3(0, 30, -row[3])
			foe.global_basis = _me.global_basis * Basis(Vector3.UP, PI + row[2])   # 0 = nose on
			_me.target_id = foe.ship_id
		await _wait(1.5)
		await _snap("drive_%s_%s" % [str(row[0]).to_lower(), row[1]])
		var said := str((rh.jump_words.get(foe.ship_id, [""]) as Array)[0])
		var rings: Array = (rh.jump_rings.get(foe.ship_id, [[]]) as Array)[0] if "jump_rings" in rh else drives.map(func(i): return [i, "shoot"])
		# What a shot meets, tile by tile, from my ship to the drive.
		var free := drives.any(func(i):
			var at: Vector3 = foe.global_transform * foe.cell_pos(i)
			return foe.raycast_module(_me.global_position, at + (at - _me.global_position).normalized() * 0.4 * foe.CELL) == i)
		print("[hints] drive ring, %s %s (my guns reach %d m): drives %s free %s, said '%s', rings %s" % [row[0], row[1], DriveMark.reach(_me), drives, free, said, rings])
		var hit := said.contains("HIT THE JUMP DRIVE")
		var shoot := rings.any(func(r): return r[1] == "shoot")
		if out == "" and not drives.is_empty():
			if not said.begins_with("JUMPING OUT"):
				out = "%s %s: nothing says that they jump out ('%s')" % [row[0], row[1], said]
			elif RegEx.create_from_string("^JUMPING OUT  \\d+ s").search(said) == null:
				out = "%s %s: no seconds left in '%s'" % [row[0], row[1], said]
			elif row[1] == "far":
				if hit or not rings.is_empty():
					out = "a drive no gun reaches is marked: '%s' %s" % [said, rings]
			elif hit != free or shoot != free:
				out = "%s %s: a shot %s the drive, the screen says '%s' with %s" % [row[0], row[1], "meets" if free else "does not meet", said, rings]
			elif not free and (not said.contains("DRIVE DEEP: covered from " if row[1] == "deep" else "DRIVE COVERED: move and it is free") or rings.is_empty()):
				out = "%s %s: a covered drive is not called so: '%s' with %s" % [row[0], row[1], said, rings]
		if not drives.is_empty() and row[1] != "far":
			seen[free] = true
		_hold = Callable()
		arena.ships.erase(foe.ship_id)
		foe.queue_free()
		await _wait(0.3)
	_me.target_id = was_target
	if out == "" and seen.size() < 2:
		out = "the staging never showed a free and a covered drive (%s)" % [seen]
	return out


## Who you are is said of the seat you sit in: it goes when you take another, also
## while it waits (seen 29 Dec: YOU ARE: PILOT of Corvette Sawfish at a Vanguard's gun).
func _greets() -> String:
	var said := func() -> Array: return ([_ctl.plates.now] + _ctl.plates.waiting).map(func(e): return str(e.get("text", ""))).filter(func(t): return t.begins_with("YOU ARE: "))
	var out := ""
	var home: int = _me.ship_id
	for name: String in ["Ranger", "Vanguard"]:
		await _board(name)
		var now: Array = said.call()
		print("[hints] aboard the %s: %s" % [name, now])
		if out == "" and (now.size() != 1 or not str(now[0]).ends_with(name)):
			out = "I sit in the %s and read %s" % [name, now]
	await _snap("greets")
	arena._put_in_seat(1, _me.ship_id, "gun1")
	arena._sync_crew.rpc(arena.crew)
	await _wait(0.5)
	var after: Array = said.call()
	await _snap("greets_gun")
	print("[hints] at its gun: %s, the plate '%s'" % [after, _ctl.notice_now()])
	if out == "" and (not after.is_empty() or _ctl.notice_now().begins_with("YOU ARE")):
		out = "I sit at the gun and read %s ('%s')" % [after, _ctl.notice_now()]
	await _leave(home)
	return out


func _helm_says() -> Array:
	return _ctl.walk_hud.helm_drawn.map(func(l): return l[0])


## I leave the helm of a moving ship: the words and the seconds, against what
## the ship really does (specs/no-automation-screen-plan.md, sections 4 and 9).
func _empty_helm() -> String:
	var was := await _board("Citadel")
	var bad := await _helm_left()
	arena.crew.erase(951)
	arena.evas.erase(951)
	await _leave(was)
	return bad


func _helm_left() -> String:
	var s: Node = _me
	var bar: Control = _ctl.ship_bar
	var foot := func() -> void:
		arena._put_on_foot(1, s.ship_id, ShipInterior.open_spot(s, ShipInterior.seat_tile(s, "helm"), ShipInterior.tile_center(ShipInterior.seat_tile(s, "helm"))))
		arena._sync_crew.rpc(arena.crew)
	s.velocity = Vector3(0, 0, -12)
	s.target_id = 0
	var tail: String = _ctl._flies_on(s)
	var then: Array = HelmLines.off_then(s)
	var on: PackedByteArray = s.online.duplicate()
	foot.call()
	s.autopilot = {}
	s.velocity = Vector3(0, 0, -12)
	await _wait(0.5)
	await _snap("helm_0")
	var first := _helm_says()
	var row: Dictionary = bar._sys.filter(func(g): return g.key == "helm")[0]
	var says_row := [row.get("auto", ""), bar._row_tag(row)]
	if first.is_empty() or not str(first[0]).begins_with("AUTOPILOT KEEPS COURSE: 5:00") and not str(first[0]).begins_with("AUTOPILOT KEEPS COURSE: 4:5") or not str(says_row[0]).begins_with("AUTOPILOT 4:5") and says_row[0] != "AUTOPILOT 5:00" or says_row[1] != "":
		return "just left: %s, the bar's row %s" % [first, says_row]
	if then.is_empty() != (first.size() < 2) or then.is_empty() != tail.begins_with("the autopilot"):
		return "goes off: %s, on foot it says %s, at the helm '%s'" % [then, first, tail]
	# The last second it names is the second in which they go.
	var shot := false
	var n := 0.0
	var last := ""
	while s.online == on and n < 15.0:
		last = str(_helm_says()[1]) if _helm_says().size() > 1 else ""
		if not shot and "IN 4 s" in last:
			shot = true
			await _snap("helm_9")
		await _wait(0.1)
		n += 0.1
	var gone := range(s.types.size()).filter(func(i): return on[i] == 1 and s.online[i] != 1 and not s.types[i] in Defs.BRAINS and CrewDrones.worked(s, i))
	await _wait(0.4)
	await _snap("helm_13")
	# Each of them says so in its row of the bar as well, never NO CREW.
	for g: Dictionary in bar._sys:
		if g.parts.any(func(i): return i in then) and g.word == "" or g.word in ["NO CREW", "TOO FEW CREW"]:   # one cause, one name (vision, 25 Dec)
			return "nobody at the helm, and the row %s says '%s'" % [g.name, g.word]
	if not then.is_empty() and (not " OFF IN 1 s: nobody at the helm" in last or gone != then or _helm_says().size() < 2 or not str(_helm_says()[1]).ends_with(" OFF: nobody at the helm")):
		return "the last word before it was '%s', named %s, gone %s, then %s" % [last, then, gone, _helm_says()]
	if then.is_empty():
		return "nothing goes off on a Citadel: pick a ship that shows it"
	var c: int = Supply.cockpit_of(s)
	s.store[c] = s.store_max[c] * 0.15
	await _wait(0.5)
	await _snap("helm_low")
	if not _ctl.walk_hud.helm_drawn[0][1] or not ": 0:4" in _helm_says()[0]:
		return "45 s of energy: %s" % [_ctl.walk_hud.helm_drawn]
	s.store[c] = 0.0
	await _wait(0.5)
	await _snap("helm_dry")
	if _helm_says()[0] != "NO ENERGY: the ship drifts. Bring a battery to the bridge" and not str(_helm_says()[0]).begins_with("NO ENERGY: the ship drifts. Bring a battery to the "):
		return "no energy: %s" % [_helm_says()]
	Supply.charge(s, 1.0)
	arena.crew[951] = {"team": s.team, "ship": 0, "seat": "", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}, "eva": true, "out_of": s.ship_id}
	Net.players[951] = "Anna"
	arena.evas[951] = {"pos": s.global_position + Vector3(0, 60, 0), "vel": Vector3.ZERO, "want": Vector3.ZERO, "air": 80.0, "team": s.team, "sys": int(s.system), "from": s.ship_id}
	await _wait(0.5)
	await _snap("helm_waits")
	if _helm_says()[0] != "THE SHIP WAITS FOR ANNA":
		return "somebody is outside: %s" % [_helm_says()]
	arena.crew.erase(951)
	arena.evas.erase(951)
	# Back at the helm: nothing said when it is as I left it, one line when not.
	var read := []
	for why in ["as it was", "gone"]:
		var foe: Node = await _foe("Dart", s.global_position + Vector3(0, 0, -350))
		arena._put_in_seat(1, s.ship_id, "helm")
		arena._sync_crew.rpc(arena.crew)
		await _wait(0.6)
		arena.lock_target(s.ship_id, foe.ship_id)
		await _wait(0.4)
		_ctl._lock_on = true
		await _wait(0.6)
		s.hold_set = false
		foot.call()
		await _wait(1.0)
		# Nobody at the helm: the distance of that moment is held, set by hand or
		# not, and it stays that number when the enemy comes closer (vision, 25 Dec).
		var said: String = _helm_says()[0].get_slice(":", 0)
		var kept: float = s.hold_range
		foe.global_position = s.global_position + (foe.global_position - s.global_position).normalized() * (kept - 100.0)
		foe.velocity = Vector3.ZERO
		await _wait(0.3)
		var near: float = s.global_position.distance_to(foe.global_position)
		var now_words: String = _helm_says()[0]
		await _snap("helm_near_" + why.get_slice(" ", 0))
		if not now_words.begins_with(said + ", NOW ") or absf(now_words.get_slice("NOW ", 1).to_float() - near) > 12.0:
			return "it cannot hold %.0f m yet, the enemy is at %.0f: '%s'" % [kept, near, now_words]
		var secs := 0.3
		while secs < 45.0 and absf(s.global_position.distance_to(foe.global_position) - kept) > 8.0:
			await _wait(0.5)
			secs += 0.5
		var stands: float = s.global_position.distance_to(foe.global_position)
		if not said.begins_with("AUTOPILOT HOLDS") or _helm_says()[0].get_slice(":", 0) != said or near > kept - 80.0 or absf(stands - kept) > 8.0:
			return "no distance set, the enemy came from %.0f to %.0f m: '%s', then '%s' at %.0f m after %.0f s" % [kept, near, said, _helm_says()[0], stands, secs]
		await _snap("helm_holds_" + why.get_slice(" ", 0))
		read.append(_helm_says()[0])
		if why == "gone":
			for i in foe.types.size():
				if Defs.family(foe.types[i]) == "reactor":
					foe.set_module_hp(i, 0.0)
			foe._check_destroyed(arena)
			await _wait(1.0)
			if is_instance_valid(foe) and foe.alive and foe.wreck < 0.0:
				return "the test's enemy does not die"
		_ctl.plates.now = {}
		_ctl._notice.text = ""
		arena._put_in_seat(1, s.ship_id, "helm")
		arena._sync_crew.rpc(arena.crew)
		await _wait(0.6)
		await _snap("helm_back_" + why.get_slice(" ", 0))
		read.append(_ctl.notice_now())
	if not read[0].begins_with("AUTOPILOT HOLDS ") or not " TO DART" in read[0] or "LOCK LOST" in read[1] or "DRIFTED" in read[1] or not read[3].begins_with("LOCK LOST: RED Dart"):
		return "locked on, away and back: %s" % [read]
	return ""


## A bought crewmate: its chip, and its job by a real click with Tab held.
func _crewmate() -> String:
	var was := await _board("Vanguard")
	_me.crew_drones = 2
	var spot: Vector3 = _me.global_position
	_hold = func() -> void:
		_me.velocity = Vector3.ZERO
		_me.global_position = spot
	await _wait(1.0)
	var bad := await _mate_told()
	_tab(false)
	await _leave(was)
	return bad


## A crewmate has GUN 1 as its job, on the way there or dead and back in a while: the
## arrow on foot leaves that gun alone, else it turns round for you (QA, 29 Dec).
func _mates_gun() -> String:
	var over: Control = _ctl._crew_overlay
	var gun := ShipInterior.tile_center(ShipInterior.seat_tile(_me, "gun1"))
	var from: Array = ShipInterior.tiles(_me).keys().map(func(t: Vector3i) -> Vector3: return ShipInterior.tile_center(t)).filter(func(q: Vector3) -> bool:
		return ShipInterior.can_stand(_me, q) and absf(q.y - gun.y) < 0.5 and q.distance_to(gun) > 3.5)
	from.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.distance_to(gun) < b.distance_to(gun))
	arena._put_on_foot(1, _me.ship_id, from[0])
	arena._sync_crew.rpc(arena.crew)
	_me.set_meta("dev_people", ["helm"])
	var out := ""
	for job: String in ["", "gun1", CrewDrones.GONE + "gun1"]:
		var till := Time.get_ticks_msec() + 1200
		while Time.get_ticks_msec() < till:
			_me.crew_jobs = PackedStringArray([job if job != "" else "carry", "carry"])
			await get_tree().process_frame
		await _snap("mates_gun_%d" % ["", "gun1", CrewDrones.GONE + "gun1"].find(job))
		print("[hints] near GUN 1, a crewmate's job '%s': the arrow says '%s'" % [job, over.job_said])
		if out == "" and over.job_said.begins_with("TO GUN 1") != (job == ""):
			out = "near GUN 1, a crewmate's job '%s': the arrow says '%s'" % [job, over.job_said]
	_me.remove_meta("dev_people")
	arena._put_in_seat(1, _me.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	await _wait(0.6)
	return out


func _mate_told() -> String:
	var bar: Control = _ctl.ship_bar
	var chip := func(n: int) -> Dictionary:
		var m: Array = bar._crew.filter(func(e): return e.get("mate", -1) == n)
		return m[0] if not m.is_empty() else {}
	if chip.call(0).get("does", "") != "CARRIES" or chip.call(1).is_empty() or bar._crew[0].has("mate"):
		return "two crewmates: %s" % [bar._crew.map(func(e): return [e.name, e.get("does", "")])]
	await _snap("mate_carries")
	# Over a head (vision, 29 Dec): CREWMATE at home, else whose crew it is.
	var was_team: int = _me.team
	var said := []
	for t: int in [was_team, 1 - was_team, MatchRules.PIRATE_TEAM]:
		_me.team = t
		said.append(CrewDrones.tag(_me, was_team))
	_me.team = was_team
	if said != ["CREWMATE", Clarity.TEAM_NAMES[1 - was_team] + " CREW", "PIRATE"]:
		return "over a head at home, on an enemy's ship and a pirate's stands %s" % [said]
	_tab(true)
	await _wait(0.4)
	var shots: int = _ctl._volley
	var rect := Rect2()
	for r in bar._rects:
		if r[1] == "crew" and bar._crew[r[2]].get("mate", -1) == 0:
			rect = r[0]
	await _click(bar.global_position + rect.get_center() * bar._scale)
	await _snap("mate_choice")
	var rows: Array = bar.menu_rows.duplicate()
	if rows.map(func(r): return r[1]) != ["carry", "gun1", "gun2", "gun3"]:
		return "a click on its chip offers %s" % [rows]
	if not Clarity.travel_row_on() or rows.any(func(r): return (r[0] as Rect2).grow(5.0).intersects(Clarity.travel_row_rect)):
		return "JOB lies on the travel keys %s" % Clarity.travel_row_rect
	await _click((rows[1][0] as Rect2).get_center())
	_tab(false)
	await _wait(0.5)
	if Array(_me.crew_jobs) != ["gun1", "carry"] or _ctl._volley != shots:
		return "after the click its jobs are %s, shots %d" % [_me.crew_jobs, _ctl._volley - shots]
	var went: String = chip.call(0).get("does", "")
	var t := 0.0
	while not "gun1" in _me.hand_seats and t < 60.0:
		await _wait(0.25)
		t += 0.25
	await _wait(0.5)
	await _snap("mate_gun")
	var row: Dictionary = bar._sys.filter(func(g): return g.key == "gun1")[0]
	if went != "TO GUN 1" or chip.call(0).get("does", "") != "GUN 1" or bar._row_tag(row) != "CREWMATE" or row.word == "NO ONE":
		return "sent to GUN 1: '%s', then '%s', its row says %s" % [went, chip.call(0).get("does", ""), bar._row_tag(row)]
	arena.drone_down(_me, "gun1")
	await _wait(0.6)
	await _snap("mate_dead")
	var dead: String = chip.call(0).get("does", "")
	if not (dead == "DEAD" or dead.begins_with("BACK IN ")) or not chip.call(0).has("dead"):
		return "shot at its gun, its chip says %s" % [chip.call(0)]
	return await _mates_gun()


func _click(at: Vector2) -> void:
	get_viewport().warp_mouse(at)
	await _wait(0.2)
	for down in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = down
		ev.position = at
		ev.global_position = at
		Input.parse_input_event(ev)
		await _wait(0.1)
	await _wait(0.3)


## A pirate nest on the system map: what it holds, only for who points at it,
## only in a scouted system, and gone with the nest (economy's plan, 25 Dec).
func _nest() -> String:
	const Pir := preload("res://scripts/match/pirates.gd")
	var gh: Control = arena.match_rules._hud
	var g = arena.galaxy
	var pir: Node = arena.get_node("Pirates")
	var sys: int = range(g.system_count()).filter(func(k): return k != int(_me.system) and g.system(k).homes.is_empty())[0]   # nobody of ours is there
	# (South-west: on map 5 the north-east is so full of marks that no place for its plate is free.)
	var at: Vector3 = g.to_world(sys, Vector3(-GalaxyGen.radius_of(g.system(sys)) * 0.4, 0, GalaxyGen.radius_of(g.system(sys)) * 0.3))
	var nest: Node = arena.ships[arena.spawn_ship_at(Pir.PIRATE_TEAM, Pir.NEST_NAME, Pir.nest_design(), at, 0.0, sys)]
	var guard: Node = arena.ships[arena.spawn_ship_at(Pir.PIRATE_TEAM, "Dart", DesignLib.get_design("Dart"), at + Vector3(0, 200, 0), 0.0, sys)]
	pir._info[nest.ship_id] = {"mode": "nest", "home": at, "dest": at, "system": sys}
	pir._info[guard.ship_id] = {"mode": "guard", "home": at, "dest": at, "system": sys}
	pir._fill(nest, 5, sys, Vector3.ZERO)
	var planned: Array = g.system(sys).get("nests", [])
	g.system(sys)["nests"] = [at - (g.system(sys).offset as Vector3)]   # what the home's scouts told
	var known = g.known[_me.team].duplicate()
	var map: int = gh.map_mode
	gh.map_mode = 1
	gh.shot_sys = sys
	g.known[_me.team][sys] = 2
	var saw: Dictionary = g.last_seen.get(_me.team, {})   # an earlier part's ship was there: then the map tells what it saw
	var before = saw.get(sys)
	saw.erase(sys)
	var out := await _nest_pointed(gh, nest, guard, sys)
	if before != null:
		saw[sys] = before
	_tab(false)
	g.known[_me.team] = known
	g.system(sys)["nests"] = planned
	gh.map_mode = map
	gh.shot_sys = -1
	for s in [nest, guard]:
		pir._info.erase(s.ship_id)
		s.alive = false
		arena.ships.erase(s.ship_id)
		s.queue_free()
	await _wait(0.5)
	return out


## A pilot who shoots at ore with no mining laser aboard is told once why none
## comes (vision, 25 Dec). Only where there are goods (--economy).
func _pilot_ore() -> String:
	var econ = arena.economy
	if econ == null:
		return "nothing to mine in this run" if "--economy" in OS.get_cmdline_user_args() else ""
	var k := -1
	for i in econ.rock_info.size():
		if k < 0 and econ.rock_info[i].amount > 0.01 and econ.asteroids.minable(i) and econ.rock_sys(i) == int(_me.system):
			k = i
	if k < 0:
		return "no ore here to shoot at"
	var said: Array = []
	var hear := func(t: String) -> void: said.append(t)
	_ctl.said.connect(hear)
	_me.remove_meta("ore_told")
	_me.set_meta("foe_hit_t", -100.0)
	var tools: Array = range(_me.types.size()).filter(func(i): return _me.types[i] == "mining")
	var bolt := {"owner": _me.ship_id, "seat": "helm", "weapon": "laser", "vel": Vector3.FORWARD * 400.0}
	for n in 3:
		GunCut.hit(arena, bolt, arena.rocks[k], arena.rocks[k][0])
		await _wait(0.2)
	await _snap("pilot_ore")
	_ctl.said.disconnect(hear)
	var want := 1 if tools.all(func(i): return _me.hp[i] <= 0.0) else 0
	var times: int = said.filter(func(t): return t.begins_with(GunCut.PILOT_LINE)).size()
	# An order only where somebody aboard can follow it; white, for it is no danger.
	var cutters: Array = range(_me.types.size()).filter(func(i): return GunCut.cuts(_me, i))
	var full := GunCut.pilot_line(_me)
	if full.contains("somebody") != cutters.any(func(i): return _me.is_online(i)) or EconHudS.notice_col(full) != EconHudS.TEXT:
		return "with %d guns that cut ore aboard the pilot reads '%s'" % [cutters.size(), full]
	return "" if times == want else "three pilot shots at ore, %d mining lasers aboard, and I am told %d times: %s" % [tools.size(), times, said]


const EconHudS := preload("res://scripts/economy/econ_hud.gd")

## The row's two keys speak of one fight: seconds after it SHIFT still boosts, and
## then the emergency jump stands beside it (vision, 28 Dec).
func _one_fight() -> String:
	var bad := await _one_row()
	return bad if bad != "" else _own_names()


## A name far from its bracket has a line to it, and two arrows at the edge with
## their names never stand so close that one could be the other's (vision, 28 Dec).
func _own_names() -> String:
	var sv: Control = _ctl._split
	var mark := Rect2(400, 300, 40, 40)
	if not sv.tie_line(mark, Rect2(400, 270, 90, 20)).is_empty() or sv.tie_line(mark, Rect2(400, 200, 90, 20)).size() != 2:
		return "a name's line to its bracket: near %s, far %s" % [sv.tie_line(mark, Rect2(400, 270, 90, 20)), sv.tie_line(mark, Rect2(400, 200, 90, 20))]
	sv._names_placed.clear()
	sv._edge_placed.clear()
	var view: Rect2 = sv._rects[0]
	var at := Vector2(view.end.x - 28.0, view.get_center().y)
	for k in 3:   # three ships behind the same edge
		sv.edge_spot(at + Vector2(0, k * 6.0), Vector2.RIGHT, 110.0, 14, false, true)
	var p: Array = sv._edge_placed.duplicate()
	sv._names_placed.clear()
	sv._edge_placed.clear()
	if p.size() < 4:
		return "three ships behind one edge, and %d arrows have a name" % (p.size() / 2)
	for i in p.size():
		for k in i:
			if i / 2 != k / 2 and (p[i] as Rect2).grow(sv.EDGE_APART).intersects(p[k]):
				return "two arrows at the edge stand together: %s and %s" % [p[i], p[k]]
	return ""


func _one_row() -> String:
	_me.set_meta("foe_hit_t", -100.0)
	await _wait(3.0)
	var ph: Control = _ctl._pilot_hud
	var calm: String = ph.row_words
	_hold = func() -> void: _me.set_meta("fight_until", Defs.game_time() + 1.0)
	await _wait(0.8)
	var late: String = ph.row_words
	await _snap("late_fight")
	_hold = Callable()
	await _wait(1.5)
	if not "boost" in late or not "jump" in late:
		return "as a fight dies down the row reads '%s'" % late
	return "" if not "emergency jump" in calm else "in calm flight the row reads '%s'" % calm


## Nothing lies on your own ship, a deadly thing's name least of all: it finds
## another place and is never lost (vision, 25 Dec: COMET lay across the ship).
func _bare_ship() -> String:
	var g = arena.galaxy
	var comet := Node3D.new()
	arena.add_child(comet)
	var l := PhenomenaArt.label("COMET · the head kills on touch, the tail hides you", Vector3(0, 20, 0), Color(0.85, 0.92, 1.0))
	l.add_to_group("world_labels")
	comet.add_child(l)
	_me.set_meta("tutorial_safe", true)
	var spot: Vector3 = _me.global_position
	var full := [false, 0.0]
	_hold = func() -> void:
		_me.velocity = Vector3.ZERO
		_me.ang_velocity = Vector3.ZERO
		_me.global_position = spot
		ShipSystems.mark_foe_hit(_me, 1 - int(_me.team))
		if full[0]:   # a full screen: one strip is left, 24 px wider than the words need
			Clarity.add_mark(Rect2(0, 0, 310, 720))
			Clarity.add_mark(Rect2(310.0 + full[1] + 24.0, 0, 1280, 720))
		# Marks close on every side of it, as in a crowded fight: a name fits in only across the ship.
		var own := Clarity.own_ship_now()
		for m: Rect2 in [Rect2(own.position - Vector2(330, 160), Vector2(own.size.x + 660, 156)), Rect2(own.position - Vector2(330, 0), Vector2(170, own.size.y)), Rect2(own.end - Vector2(-160, own.size.y), Vector2(170, own.size.y))]:
			Clarity.add_mark(m)
	await _wait(2.5)
	var out := ""
	var cam: Camera3D = _ctl._split._cams[0] if _ctl._split_on() else get_viewport().get_camera_3d()
	const OFFS := [Vector2(0, 0), Vector2(0.6, 0), Vector2(-0.6, 0.3), Vector2(0, -0.6), Vector2(0.9, 0.9), Vector2(0, 0.9)]
	var round_2 := 0
	for off: Vector2 in OFFS + OFFS:
		round_2 += 1
		if round_2 == OFFS.size() + 1 and out == "":
			for it: Array in g._flat_labels:
				if str(it[0]) == l.text:
					full[1] = ThemeDB.fallback_font.get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, it[3]).x + 26.0
					full[0] = true
		var own := Clarity.own_ship_now()
		comet.global_position = cam.project_position(own.get_center() + off * own.size * 0.5, 4000.0)
		await _wait(0.5)
		if out != "":
			continue
		var here: Array = []
		for _k in 20:   # labels are laid out a few times a second
			here = g._flat_labels.filter(func(it): return str(it[0]) == l.text)
			if not here.is_empty():
				break
			await _wait(0.1)
		await _snap("bare_ship_%s%d_%d" % ["full_" if full[0] else "", off.x * 10, off.y * 10])
		if here.is_empty():
			out = "a deadly thing behind my ship (%s%s) has lost its name" % [off, ", full screen" if full[0] else ""]
			continue
		if not l.text in g._tied:
			out = "nothing says where the thing behind my ship (%s) is: no line, no tick" % off
		for it: Array in g._flat_labels:
			var w: float = ThemeDB.fallback_font.get_string_size(it[0], HORIZONTAL_ALIGNMENT_LEFT, -1, it[3]).x
			if Rect2(it[1] + Vector2(-w * 0.5 - 4.0, -it[3] * 0.6), Vector2(w + 8.0, it[3] * 1.2)).intersects(Clarity.own_ship_now()):
				out = "'%s' lies across my own ship %s (%s)" % [it[0], Clarity.own_ship_now(), off]
	comet.queue_free()
	_hold = Callable()
	_me.set_meta("foe_hit_t", -100.0)
	await _wait(0.4)
	return out


## Every mark and every region's name on the system map of every system answers
## to a real mouse; its plate is on the map, off its own mark, off YOU; a name
## with no note is in this list. Then a find is emptied and a contract gone while
## nobody of ours is there (specs/map-notes-plan.md; vision, 25 Dec).
const SILENT := ["YOUR OUTPOST", "OUTPOST"]   # ships and bases, no marks of the place
func _marks() -> String:
	var gh: Control = arena.match_rules._hud
	var g = arena.galaxy
	var team := int(_me.team)
	var econ = arena.economy
	var known = g.known[team].duplicate()
	var map: int = gh.map_mode
	for k in g.system_count():
		g.known[team][k] = 1
	await _wait(3.0)   # the finds come out, the snapshot comes round
	for k in g.system_count():
		g.last_seen.get_or_add(team, {})[k] = {"ore": g.ore_now(k), "nests": g.nests_now(k), "finds": g.finds_now(k), "shop": g.shop_now(k)}
	gh.map_mode = 1
	_tab(true)
	await _wait(0.4)
	var out := ""
	var told := {}
	var here := int(_me.system)
	var rules: Node = arena.match_rules
	_stands_at = float(rules.clock)   # the beams stand while the mouse goes round
	for k in g.system_count():
		gh.shot_sys = k
		await _wait(0.4)
		var points: Array = []   # [place, name it must say, words]
		for m: Array in gh.note_marks:
			if m.size() < 6 or not (m[5] as Rect2).has_area():
				points.append([m[0], m[1]])
		for l: Array in gh._ml_log:
			if l[0] in SweepWarn.NAME.values():   # on its line, and no world nearer that could be called so
				var near := func(u: Rect2) -> float: return maxf(0.0, maxf(maxf(u.position.x - l[1].end.x, l[1].position.x - u.end.x), maxf(u.position.y - l[1].end.y, l[1].position.y - u.end.y)))
				if gh._ml_beam_at.all(func(u): return near.call(u) > 6.0) and out == "":
					out = "%s: the name %s is off its beam" % [g.system(k).name, l[0]]
			points.append([(l[1] as Rect2).get_center(), "", l[0]])
		if out == "":
			out = _crowded(gh, g.system(k).name)
		for p: Array in points:
			if out != "":
				break
			for _again in 3:   # what turns or drifts has gone on since the list was made
				var now_at := Vector2.INF
				for q: Array in (gh.note_marks.map(func(m): return [m[0], m[1]]) if p[1] != "" else gh._ml_log.map(func(l): return [(l[1] as Rect2).get_center(), l[0]])):
					if q[1] == (p[1] if p[1] != "" else p[2]) and q[0].distance_to(p[0]) < now_at.distance_to(p[0]):   # (its name may have changed sides)
						now_at = q[0]
				p[0] = now_at if now_at != Vector2.INF else p[0]
				get_viewport().warp_mouse(p[0])
				await _wait(0.1)
				for _f in 3:   # a slow machine draws fewer pictures than that
					await RenderingServer.frame_post_draw
				var asked: String = p[1] if p[1] != "" else p[2] if gh._region_notes.has(p[2]) else ""
				if gh.note_said != "" and (asked == "" or asked in gh.note_names):
					break
			var words: String = gh.note_said
			var what: String = p[1] if p[1] != "" else p[2]
			if words == "":
				if p[1] == "" and (SILENT.any(func(w): return what.begins_with(w)) or arena.ships.values().any(func(s): return s.display_name() in what)):
					continue
				out = "%s: %s says nothing" % [g.system(k).name, what]
			elif not what in gh.note_names and (p[1] != "" or gh._region_notes.has(what)):
				out = "%s: at %s the plate tells of %s" % [g.system(k).name, what, gh.note_names]
			elif words.length() > 130:
				out = "%s: %s takes %d letters" % [g.system(k).name, what, words.length()]
			elif not get_viewport().get_visible_rect().encloses(gh.note_box):
				out = "%s: the plate of %s leaves the screen: %s" % [g.system(k).name, what, gh.note_box]
			elif gh.note_box.has_point(get_viewport().get_mouse_position()) or gh._you_box.has_area() and gh.note_box.intersects(gh._you_box):
				out = "%s: the plate of %s at %s lies on it, or on YOU %s" % [g.system(k).name, what, gh.note_box, gh._you_box]
			var twice := {}   # a home's ore fields that say the same are one line (29 Dec)
			for k2 in range(0, gh.note_lines.size() - 1):
				if str(gh.note_lines[k2]).ends_with(" FIELD") and twice.has(str(gh.note_lines[k2]) + gh.note_lines[k2 + 1]):
					out = "%s: the plate of %s says the same twice: %s" % [g.system(k).name, what, gh.note_lines]
				twice[str(gh.note_lines[k2]) + gh.note_lines[k2 + 1]] = true
			if not told.has(what.get_slice(" TO ", 0)):
				told[what.get_slice(" TO ", 0)] = words
				await _snap("mark_" + what.get_slice(" TO ", 0).to_lower().replace(" ", "_").replace(">", "to"))
				if what in SweepWarn.NAME.values() and out == "":   # it turns on, and you still read
					var from: Rect2 = gh.note_box
					_stands_at = -1.0
					var till := Time.get_ticks_msec() + 2000   # seconds of the reader: a loaded machine's match runs slower
					while Time.get_ticks_msec() < till:
						await get_tree().process_frame
					if gh.note_said != words or gh.note_box != from:
						out = "%s: %s turned on, and its plate says '%s' at %s, not %s" % [g.system(k).name, what, gh.note_said, gh.note_box, from]
					_stands_at = float(rules.clock)
		if out != "":
			await _snap("mark_wrong")
			break
	print("  marks: ", told)
	print("  names: ", named)
	if out == "":
		out = await _far()
		gh.map_mode = 1
	_stands_at = -1.0
	# Somebody else empties a find and does a contract while we are away.
	var spot := -1
	for k in g.system_count():
		if k != here and econ != null and not g.finds_now(k).is_empty():
			spot = k
	if out == "" and econ != null and spot < 0:
		out = "no find to empty in this galaxy" if "--economy" in OS.get_cmdline_user_args() else ""
	if out == "" and spot >= 0:
		out = await _emptied(gh, spot, team)
	_tab(false)
	gh.shot_sys = -1
	gh.map_mode = map
	g.known[team] = known
	g.last_seen.erase(team)
	await _wait(0.4)
	return out


## The galaxy map: no distance lies on a system's words.
func _far() -> String:
	var gh: Control = arena.match_rules._hud
	var out := ""
	var was: int = gh.map_mode
	gh.shot_sys = -1
	gh.map_mode = 2
	await _wait(0.5)
	await _snap("galaxy_map")
	if gh.gm_far.is_empty():
		out = "the galaxy map prints no distance"
	for i in gh.gm_far.size():
		var box: Rect2 = gh.gm_far[i][1]
		if gh._gm_words.filter(func(u: Rect2) -> bool: return u != box and u.intersects(box)).size() > 0:
			out = "galaxy map: %s lies on other words" % gh.gm_far[i][0]
	gh.map_mode = was
	return out


## Names keep air between them, what hurts is always named, what has no name on the
## map answers when it is pointed at (the points of _marks hold it), and no word
## stands twice in one place (specs/map-names-plan.md).
var named := {}   # rank -> names printed, and "away" -> names that stayed away
func _crowded(gh: Control, where: String) -> String:
	for i in gh._ml_log.size():
		var a: Array = gh._ml_log[i]
		named[a[4]] = int(named.get(a[4], 0)) + 1
		for k in i:
			var b: Array = gh._ml_log[k]
			var air: Rect2 = (a[1] as Rect2).grow_individual(gh.BREATH[0], gh.BREATH[1], gh.BREATH[0], gh.BREATH[1])
			if air.intersects(b[1]):
				if maxi(a[4], b[4]) >= gh.FETCH or (a[1] as Rect2).intersects(b[1]):
					return "%s: no air between %s and %s" % [where, a[0], b[0]]
				named["tight"] = str(named.get("tight", "")) + " %s|%s" % [a[0], b[0]]
			if a[0] == b[0] and (a[3] as Vector2).distance_to(b[3]) < gh.TWICE:
				return "%s: %s stands twice in one place" % [where, a[0]]
	for a: Array in gh._ml_away:
		named["away"] = str(named.get("away", "")) + " " + str(a[0])
		if a[2] < gh.FETCH:
			return "%s: %s hurts and is not named" % [where, a[0]]
	return ""


func _emptied(gh: Control, spot: int, team: int) -> String:
	var g = arena.galaxy
	var econ = arena.economy
	var names := ["DERELICT", "CACHE", "ABANDONED SHIP"]
	var marks := func() -> int: return gh.note_marks.filter(func(m): return m[1] in names and not (m[5] as Rect2).has_area()).size()
	var card := func(sys: int) -> String: return "\n".join(gh.card_lines(sys, team, true).map(func(l): return str(l[0])))
	gh.shot_sys = spot
	await _wait(0.4)
	var before: int = marks.call()
	if before == 0 or not "as last seen: " in card.call(spot):
		return "%d finds marked, and the long card reads '%s'" % [before, card.call(spot)]
	econ.finds.placed = econ.finds.placed.filter(func(p): return int(p.sys) != spot)
	await _wait(2.5)
	if marks.call() != before:
		return "a find emptied while nobody of ours was there: %d marks, %d before" % [marks.call(), before]
	var shop: Dictionary = econ.merchants.stations[0] if not econ.merchants.stations.is_empty() else {}
	var board := func() -> String: return "" if shop.is_empty() else gh.shop_words(g.shop_known(team, int(shop.sys)))
	var said: String = board.call()
	if not shop.is_empty():
		# (Fewer than two would be filled up again at once.)
		shop.quests = shop.quests.slice(1) if shop.quests.size() > 2 else shop.quests + [{"id": 9001, "kind": "deliver", "item": "ferrite", "n": 1.0, "reward": 1.0, "until": 1.0e9, "text": "x"}]
		await _wait(0.5)
		if board.call() != said:
			return "a contract is gone while nobody of ours was there, and the board says '%s'" % board.call()
	var out := ""
	for sys: int in [spot] + ([int(shop.sys)] if not shop.is_empty() else []):
		var scout: Node = arena.ships[arena.spawn_ship_at(team, "Dart", DesignLib.get_design("Dart"), g.to_world(sys, Vector3(0, GalaxyGen.radius_of(g.system(sys)) * 0.5, 0)), 0.0, sys)]
		await _wait(0.6)
		if sys == spot and marks.call() != 0:
			out = "a ship of ours is there, and the emptied finds still stand"
		elif sys != spot and board.call() == said:
			out = "a ship of ours is at the Exchange, and the board still says '%s'" % said
		scout.alive = false
		await _wait(0.4)
		arena.ships.erase(scout.ship_id)
		scout.queue_free()
	return out


func _nest_pointed(gh: Control, nest: Node, guard: Node, sys: int) -> String:
	var g = arena.galaxy
	var skulls := func() -> Array: return gh.note_marks.filter(func(m): return m[1] == "PIRATE NEST" and m.size() < 6)   # (its printed name answers, too)
	await _wait(3.0)   # the snapshot comes round
	if skulls.call().size() != 1 or gh.note_said != "":
		return "the map marks %s, and says '%s' with nobody pointing" % [skulls.call(), gh.note_said]
	var at: Vector2 = skulls.call()[0][0]
	await _snap("nest_map")
	get_viewport().warp_mouse(at)   # the mouse still steers: it points at nothing
	await _wait(0.3)
	if gh.note_said != "":
		return "the mouse steers the ship, and the nest says '%s'" % gh.note_said
	_tab(true)
	await _wait(0.5)
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		return "TAB on the open map does not free the pointer"
	if gh.note_said.begins_with("Holds") or skulls.call().any(func(m): return m[2] == gh.note_said):
		return "the pointer is not on the nest yet, and it says '%s'" % gh.note_said
	get_viewport().warp_mouse(at + Vector2(3, 2))
	# Scouted by the home's help: a nest stands there, nothing more. What it
	# holds and who guards it is live while a ship of yours is there, and as
	# last seen after that, whoever raids it meanwhile (vision, 25 Dec).
	var far: Vector3 = g.to_world(sys, Vector3(0, GalaxyGen.radius_of(g.system(sys)) * 0.5, 0))
	var scout: Node = null
	var wrong := ""
	for step: Array in [   # [shot, scout there, what happens first, the plate, old, the card]
			["nest_unvisited", false, null, "not visited: what it holds is unknown", false, "1 nest, not visited"],
			["nest_pointed", true, null, "One guard.", false, "(1 nest)"],
			["nest_last_seen", false, null, "One guard.", true, "(1 nest, as last seen)"],
			["", false, guard, "One guard.", true, "(1 nest, as last seen)"],
			["", true, null, "No guards.", false, "(1 nest)"],
			["", false, null, "No guards.", true, "(1 nest, as last seen)"],
			["nest_raided_away", false, nest, "No guards.", true, "(1 nest, as last seen)"],
			["nest_gone", true, null, "", false, ""]]:
		if step[1] and scout == null:
			scout = arena.ships[arena.spawn_ship_at(_me.team, "Dart", DesignLib.get_design("Dart"), far, 0.0, sys)]
		elif scout != null:
			scout.alive = step[1]
		if step[2] != null:
			step[2].alive = false
			await _wait(2.5)
		await _wait(0.5)
		if step[0] != "":
			await _snap(step[0])
		var card: String = gh.card_lines(sys, _me.team).map(func(l): return str(l[0])).filter(func(l): return l.begins_with("Pirates:"))[0]
		var fine: bool = gh.note_said.ends_with(step[3]) and gh.note_old == step[4] and card.ends_with(step[5]) if step[3] != "" \
			else skulls.call().is_empty() and not gh.note_said.begins_with("Holds") and not "nest" in card
		if fine and " guard" in step[3]:
			fine = gh.note_said.begins_with("Holds 160 Volatiles, ")
		if not fine:
			wrong = "a ship of ours there: %s, just lost: %s. The nest says '%s' (old: %s), the card '%s'" % [step[1], step[2] != null, gh.note_said, gh.note_old, card]
			break
		var box: Rect2 = gh.note_box
		if step[3] != "" and (box.has_point(at) or not get_viewport().get_visible_rect().encloses(box)):
			wrong = "its plate %s lies on the skull at %s, or leaves the screen" % [box, at]
			break
		for l: Array in gh._ml_log:
			if (l[1] as Rect2).intersects(box):
				wrong = "its plate %s covers the name %s" % [box, l]
	if wrong == "" and Clarity.informed:
		wrong = "TAB on the map brings up more than the pointer"
	if wrong == "":
		scout.alive = false
		await _wait(0.3)
		g.last_seen.erase(_me.team)
		wrong = await _ore_pointed(gh, at, sys, scout)
	if scout != null:
		scout.alive = false
		await _wait(0.3)
		arena.ships.erase(scout.ship_id)
		scout.queue_free()
	g.last_seen.erase(_me.team)
	if wrong != "":
		return wrong
	g.known[_me.team][sys] = 0
	await _wait(0.4)
	var afar := ["GATE TO", "WORMHOLE", "LANDING", "HEAT", "SUNS SWING", "OPENING", "DISC", "RADIATION"]   # known from afar, like the card
	if gh.note_said != "" or gh.note_marks.any(func(m): return not afar.any(func(w): return str(m[1]).begins_with(w))):
		return "nobody scouted here, and the map says '%s' of %s" % [gh.note_said, gh.note_marks.map(func(m): return m[1])]
	g.known[_me.team][sys] = 2
	# The galaxy map: the same key, and the system you point at has the card.
	gh.map_mode = 2
	await _wait(0.4)
	var there := Vector2.INF
	for m: Array in gh.system_marks:
		if m[1] == sys:
			there = m[0]
	get_viewport().warp_mouse(there)
	await _wait(0.4)
	await _snap("galaxy_pointed")
	if gh.card_of != sys:
		return "pointing at %s on the galaxy map, the card is %s's" % [arena.galaxy.system(sys).name, gh.card_of]
	return ""


## An ore field on the map tells what your own team last saw: nothing before
## the first visit, live while a ship of yours is there, and no enemy mining
## there after you left shows (vision, 25 Dec).
func _ore_pointed(gh: Control, nest: Vector2, sys: int, scout: Node) -> String:
	var ores: Array = gh.note_marks.filter(func(m): return m[1].ends_with(" FIELD") and m[1] != "METEOR FIELD" and m[0].distance_to(nest) > 40.0)
	if ores.is_empty():
		return "no ore field on the map to point at"
	var rocks: Array = arena.rock_info.filter(func(r): return r.system == sys and r.kind == "rock" and r.pocket >= 0)
	var full: Array = rocks.map(func(r): return r.amount)
	var mine := func(part: float) -> void:
		for r in rocks:
			r.amount = r.max_amount * part
	var said: Array = []
	var look := func(shot: String) -> void:
		await _wait(0.5)
		if shot != "":
			await _snap(shot)
		said.append(gh.note_said.trim_prefix("rich, ") + (", old" if gh.note_old else ""))
	get_viewport().warp_mouse(ores[0][0])
	await look.call("ore_unseen")
	scout.alive = true
	get_viewport().warp_mouse(nest)
	await _wait(0.5)
	var beside := Rect2i(Vector2i((ores[0][0] as Vector2) * get_viewport().get_screen_transform().get_scale()) + Vector2i(9, -8), Vector2i(26, 14))
	var plain := get_viewport().get_texture().get_image().get_region(beside)
	mine.call(0.8)
	await _wait(0.5)
	if get_viewport().get_texture().get_image().get_region(beside).get_data() != plain.get_data():
		return "with ore gone, something stands beside the field and nobody points at it"
	get_viewport().warp_mouse(ores[0][0])
	await look.call("")
	scout.alive = false
	await _wait(0.5)
	mine.call(0.3)   # somebody else digs while nobody of ours is there
	await look.call("ore_pointed")
	scout.alive = true
	await look.call("")
	for k in rocks.size():
		rocks[k].amount = full[k]
	var want := ["not visited: how much is left is unknown", "80 % left", "80 % left, old", "30 % left"]
	return "" if said == want else "an ore field says %s, not %s" % [said, want]


## A locked fight in a ship with too few people for all of it.
func _calm() -> String:
	_hold = Callable()
	var foe = arena.ships.values().filter(func(s): return s.team != _me.team and "saw" in s.types).back()
	if foe == null:   # this part alone
		foe = await _foe("Sawfish", _me.global_position + Vector3(0, -3000, 0))
	foe.inputs = {}
	var spot: Vector3 = _me.global_position + Vector3(0, 900, 0)
	var id := 0
	for name: String in ["Citadel", "Siege Barge", "Vanguard", "Redoubt", "Ravager"]:   # one where two people leave something off
		id = arena.spawn_ship_at(int(_me.team), name, DesignLib.get_design(name), spot, 0.0, int(_me.system))
		await _wait(0.5)
		arena._put_in_seat(1, id, "helm")
		# Somebody at a gun, so that the crew's volleys show, and all guns are theirs:
		# more than two people have Command Points for.
		var tried: Node = arena.ships.get(id)
		for i in tried.types.size():
			if str(tried.seat_of[i]).begins_with("gun"):
				tried.seat_of[i] = "gun1"
		arena.crew[950] = {"team": tried.team, "ship": id, "seat": "gun1", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
		arena._sync_crew.rpc(arena.crew)
		await _wait(1.5)
		print("[hints] %s with two people: off %s" % [name, tried.offline_parts("control").map(func(i): return tried.types[i])])
		if not tried.offline_parts("control").is_empty():
			break
		spot += Vector3(0, 600, 0)
	_me = arena.ships.get(id)
	arena.crew[950] = {"team": _me.team, "ship": id, "seat": "gun1", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	_hold = func() -> void:
		_me.velocity = Vector3.ZERO
		_me.global_position = spot
		_me.global_basis = Basis.IDENTITY
		foe.velocity = Vector3.ZERO
		foe.global_position = spot + Vector3(0, 0, -300)
		foe.inputs["helm"] = {}
		_me.set_meta("bots_gone", true)   # a working station would send new ones
	_ctl._set_heading_from(_me)
	await _wait(1.0)
	_ctl._forget_target = true
	await _right_click()
	await _wait(0.5)
	var hud: Control = _ctl._pilot_hud
	var bar: Control = _ctl._volley_bar
	if not _ctl.pilot_locked() or not hud.hold_shown:
		return "after the lock (%s) the hold is not told" % _ctl.pilot_locked()
	if not _me.bots_left or bar.seats_now.has("gun2") or str(bar.seats_now.get("gun1", "NO ONE")).contains("NO ONE"):   # only guns somebody can fire
		return "with the bots gone (%s) the crew's volleys read %s" % [_me.bots_left, bar.seats_now]
	if not bar.note_now.begins_with("OFF: ") or not bar.note_now.contains("BALANCED   [P] change"):
		return "at first the line about what is off reads '%s'" % bar.note_now
	if _ctl.ship_bar._keys[0][1] != "stand up":
		return "with nothing broken F reads '%s'" % [_ctl.ship_bar._keys[0]]
	await _snap("calm_first")
	await _wait(bar.OFF_WHOLE + 0.5)
	var off: int = _me.offline_parts("control").size()
	if hud.hold_shown or bar.note_now != "%d system%s OFF   BALANCED   [P] change" % [off, "" if off == 1 else "s"]:
		return "later the hold still stands (%s), the line reads '%s'" % [hud.hold_shown, bar.note_now]
	# Tab brings both back whole.
	_ctl._shot_info = true
	await _wait(0.4)
	var whole: bool = hud.hold_shown and bar.note_now.begins_with("OFF: ")
	_ctl._shot_info = false
	if not whole:
		return "with Tab the hold (%s) or the line '%s' is not whole" % [hud.hold_shown, bar.note_now]
	# P answers each time, in a fight too: what the choice does once, then its name,
	# and the calm line keeps it (vision, 29 Dec).
	var told := {}
	for k in 8:
		for down: bool in [true, false]:
			var e := InputEventKey.new()
			e.keycode = KEY_P
			e.physical_keycode = KEY_P
			e.pressed = down
			Input.parse_input_event(e)
			await get_tree().process_frame
		await _wait(0.6)
		var name := StaysOn.name_of(_me)
		var had: int = SeatFirst.shields_on(_me, k % 4)
		var has: int = SeatFirst.shields_on(_me, _me.cp_mode)
		if not told.has(name) and has == had:
			told[name] = true
			name += ": " + StaysOn.WHAT[name]
		elif has != had:
			name += " · %d SHIELD%s %s" % [absi(has - had), "" if absi(has - had) == 1 else "S", "ON" if has > had else "OFF"]
		var want := name
		name = StaysOn.name_of(_me)
		var said: Array = [_ctl.plates.now.get("text", ""), _ctl.plates.aside.get("text", "")]
		print("[hints] P %d: %s, under the bar '%s'" % [k + 1, said, bar.note_now])
		if k in [1, 5]:
			await _snap("p_answer_%d" % k)
		if not _me.offline_parts("control").is_empty() and not "%s   [P] change" % name in bar.note_now:
			return "%s is on, and P's hint reads '%s'" % [name, bar.note_now]
		if said.filter(func(l): return StaysOn.is_line(l)).size() > 1:
			return "P pressed again, and the old answer still stands: %s" % [said]
		if not want in said or name != Defs.CP_MODES[(k + 1) % 4].name:
			return "P pressed %d times: the choice is %s and the screen says %s" % [k + 1, name, said]
	# Something burns and somebody is aboard.
	for i in _me.types.size():
		if Defs.family(_me.types[i]) == "medbay":
			_me.set_module_hp(i, 0.0)
	arena.crew[960] = {"team": foe.team, "ship": 0, "seat": "", "walk": id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	var I := preload("res://scripts/interior/interior.gd")
	arena.avatar_pos[960] = [id, I.tile_center(I.nearest_walkable(_me, I.seat_tile(_me, "helm") + Vector3i(1, 0, 2))), 0.0]
	# A bot of theirs beside them.
	var bot := BotBoard.make(arena, foe, "gun1")
	arena.crew[bot]["walk"] = id
	arena.avatar_pos[bot] = [id, arena.avatar_pos[960][1], 0.0]
	await _wait(0.6)
	await _snap("calm_later")
	var blind: Array = _ctl.ship_bar._crew.filter(func(e): return e.foe and e.where != _ctl.boarder_room(_me, e.peer) or e.where == "")
	if not blind.is_empty():
		return "a boarder's chip does not say its true room: %s" % [blind]
	var names: Array = _ctl.ship_bar._crew.filter(func(e): return e.foe).map(func(e): return e.name)
	names.sort()
	var bar_at: Rect2 = _ctl.ship_bar.get_global_rect()
	var shape: bool = TeamSign.drawn.filter(func(n): return n[0] == foe.team and bar_at.intersects(n[1])).size() == 2
	var shot: String = await _shot_at(id, bot)
	arena.crew.erase(bot)
	arena.avatar_pos.erase(bot)
	await _wait(0.5)
	if shot != "":
		return shot
	if names != ["BOARDER", "BOARDER"]:
		return "a person and a bot aboard read %s" % [names]
	if not shape:
		return "the two boarders' chips do not both show their team's shape (%s)" % [TeamSign.drawn]
	# A broken medbay does not call the pilot out of a fight (vision, 29 Dec), in peace it does.
	if _ctl.ship_bar._keys[0][1] != ("stand up" if ShipSystems.in_fight(_me, arena) else "stand up and fix") or _ctl.ship_bar._foot.contains("stand up"):
		return "with a broken medbay F reads %s, the foot '%s'" % [_ctl.ship_bar._keys[0], _ctl.ship_bar._foot]
	var chip: Rect2 = _ctl.ship_bar.foe_chip
	var ink := get_viewport().get_texture().get_image().get_pixelv(Vector2i(chip.end - Vector2(10, 10)))
	arena.crew.erase(950)
	arena.crew.erase(960)
	if not chip.has_area() or absf(ink.r - 0.64) > 0.12 or absf(ink.g - 0.25) > 0.12:
		return "the boarder's chip %s is not filled (%s)" % [chip, ink]
	return ""


## Only a click fires. A pilot who clicked before and stands up, sits down again, or
## takes the helm of the next ship looses no volley with it (29 Dec: each of them did).
func _sits_quiet() -> String:
	var first: Node = _me
	var was: Vector3 = _me.global_position
	var seat: Vector3i = ShipInterior.seat_tile(_me, "helm")
	var gun: int = range(_me.types.size()).filter(func(i): return _me.seat_of[i] == "helm" and Defs.MODULES[_me.types[i]].has("weapon"))[0]
	arena.galaxy.place(_me, int(_me.system), was + Vector3(0, 3000, 0))
	var full := func() -> bool:
		for _k in 100:
			await _wait(0.1)
			if _me.charges[gun] >= 1.0:
				return true
		return false
	var kept := func() -> bool:   # nothing left the gun for a second
		var had: float = _me.charges[gun]
		for _k in 20:   # (an empty ship's guns lose their charge slowly: only a drop at one go is a shot)
			await _wait(0.05)
			if _me.charges[gun] < had - 0.4:
				return false
			had = _me.charges[gun]
		return true
	var out := "" if await full.call() else "the pilot's gun never loads"
	_ctl._volley += 1
	if out == "" and await kept.call():
		out = "a click fires nothing: nothing was tested"
	if not await full.call() and out == "":
		out = "the gun does not load again"
	var says := []
	arena._put_on_foot(1, _me.ship_id, ShipInterior.tile_center(seat))
	arena._sync_crew.rpc(arena.crew)
	says.append(["stands up", await kept.call()])
	await full.call()
	arena._put_in_seat(1, _me.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	says.append(["sits down again", await kept.call()])
	var id: int = arena.spawn_ship_at(int(first.team), "Sawfish", DesignLib.get_design("Sawfish"), first.global_position + Vector3(0, 900, 0), 0.0, int(first.system))
	await _wait(0.5)
	_me = arena.ships.get(id)
	_me.cooldown[gun] = 0.0   # with nobody aboard its guns lose their charge: loaded by hand, or a slow machine tests nothing
	_me.charges[gun] = 1.0
	arena._put_in_seat(1, id, "helm")
	arena._sync_crew.rpc(arena.crew)
	says.append(["takes the helm of the next ship", await kept.call()])
	await full.call()   # on a slow machine it had lost some charge before its pilot sat, and a click at a gun half loaded fires nothing
	print("[hints] the next ship's gun stands at %.2f" % _me.charges[gun])
	_ctl._volley += 1
	var fires: bool = not await kept.call()
	print("[hints] quiet when one %s, a click there fires %s" % [says, fires])
	for row: Array in says:
		if out == "" and not row[1]:
			out = "who %s looses a volley nobody clicked" % row[0]
	if out == "" and not fires:
		out = "in the next ship the first click fires nothing"
	arena._put_in_seat(1, first.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	_me = first
	arena.galaxy.place(_me, int(_me.system), was)
	await _wait(0.5)
	return out


## A Thresher at a hot wreck, then biting one: told in place of the hook's words.
func _grinds() -> String:
	_hold = Callable()
	arena._put_in_seat(1, _me.ship_id, "helm")
	var spot: Vector3 = _me.global_position + Vector3(900, 900, 0)
	var id: int = arena.spawn_ship_at(int(_me.team), "Thresher", DesignLib.get_design("Thresher"), spot, 0.0, int(_me.system))
	await _wait(0.5)
	arena._put_in_seat(1, id, "helm")
	arena._sync_crew.rpc(arena.crew)
	_me = arena.ships.get(id)
	var hot: Node = await _foe("Ranger", spot + Vector3(0, 0, -200))
	var mouth := Grinder.mouth(_me, _me.types.find("grinder"))
	var near := [true]
	var hot_id: int = hot.ship_id
	_hold = func() -> void:
		_me.velocity = Vector3.ZERO
		_me.global_position = spot
		_me.global_basis = Basis.IDENTITY
		_me.online.fill(1)
		var prey = arena.ships.get(hot_id)   # by id: a lambda that holds a freed ship complains every tick
		if near[0] and prey != null:
			prey.velocity = Vector3.ZERO
			prey.global_position = spot + mouth + Vector3(0, 0, -prey.radius - 6.0)
			prey.wreck = 40.0
	_ctl._set_heading_from(_me)
	await _wait(1.0)
	var bar: Control = _ctl._volley_bar
	var said: String = bar.tool_now
	await _snap("wreck_hot")
	near[0] = false
	arena.crew.erase(900 + hot.ship_id)
	arena.ships.erase(hot.ship_id)
	hot.queue_free()
	var econ: Node = arena.economy
	var w: int = econ.add_wreck(spot + mouth + Vector3(0, 0, -12), 10.0, {"ferrite": 800.0}, 1, null, false, [], Basis.IDENTITY, econ.sys_of(_me))
	await _wait(4.0)
	var eats: String = bar.tool_now
	await _snap("grinding")
	var note := Rect2(bar.global_position + bar.note_rect.position, bar.note_rect.size)
	_me.hook_mod = _me.types.find("hook")
	_me.hook_on = "wreck:%d" % w
	var held: String = _ctl.tool_words(_me, str(_me.seat_of[_me.hook_mod]))
	_me.hook_on = ""
	econ.wrecks.erase(w)
	await _wait(1.0)
	var idle: String = bar.tool_now
	_hold = Callable()
	if said != "WRECK TOO HOT TO GRIND: 40 s":
		return "at a hot wreck the row reads '%s'" % said
	if not eats.begins_with("GRINDING A WRECK: ") or not eats.contains(" % left, ") or not eats.ends_with(" Ferrite"):
		return "while it grinds the row reads '%s'" % eats
	if note.intersects(Clarity.travel_row_rect) or note.end.x > get_viewport().get_visible_rect().size.x - 4.0 or note.position.x < 4.0:
		return "the grinder's row %s lies on the key row %s or runs out of the screen" % [note, Clarity.travel_row_rect]
	if not held.ends_with("[CLICK] let go of the hook"):
		return "grinding on the hook the row reads '%s'" % held
	return "" if not Grinder.is_meal(idle) else "with no wreck left the row still reads '%s'" % idle


## A ram at a ship with spike plates: the plates' line only while they can meet
## it, never without a whole one, and it does not change its mind.
func _plates() -> String:
	_hold = Callable()
	var spot: Vector3 = _me.global_position + Vector3(900, 0, 900)
	var id: int = arena.spawn_ship_at(int(_me.team), "Shell", DesignLib.get_design("Shell"), spot, 0.0, int(_me.system))
	await _wait(0.5)
	arena._put_in_seat(1, id, "helm")
	arena._sync_crew.rpc(arena.crew)
	_me = arena.ships.get(id)
	var foe: Node = await _foe("Bomber", spot + Vector3(0, 0, -300))
	foe.set_meta("bots_gone", true)
	var spikes: Array = range(_me.types.size()).filter(func(i): return _me.types[i] == "spikes")
	if spikes.is_empty():
		return "the Shell has no spike plates"
	# A run of 16 m/s, `gap` m from hull to hull, the bow `off` radians away from it.
	var run := [100.0, 0.0]
	_hold = func() -> void:
		_me.velocity = Vector3.ZERO
		_me.ang_velocity = Vector3.ZERO
		_me.global_position = spot
		_me.global_basis = Basis(Vector3.UP, run[1])
		foe.global_position = spot + Vector3(0, 0, -(_me.radius + foe.radius + run[0]))
		foe.global_basis = Basis(Vector3.UP, PI)
		foe.velocity = Vector3(0, 0, 16)
		foe.inputs["helm"] = {}
	var turns := "[A] or [D]  turn away"
	for e: Array in [["keep", 40.0, 0.0, true, "keep your plates to it"], ["turn", 55.0, 1.6, true, "[D]  turn your plates to it"], ["left", 55.0, -1.6, true, "[A]  turn your plates to it"],
			["late", 12.0, 2.6, true, turns], ["none", 40.0, 0.0, false, turns]]:
		run[0] = 400.0   # that ram is over
		for i in spikes:
			_me.hp[i] = _me.max_hp[i] if e[3] else 0.0
		await _wait(1.3)
		run[0] = e[1]
		run[1] = e[2]
		await _wait(0.4)
		var text: String = _ctl._incoming.text
		await _snap("ram_%s" % e[0])
		if not text.begins_with("INCOMING RAM") or text.get_slice("\n", 1) != e[4]:
			return "a ram, %s: the plate reads '%s' (%s)" % [e[0], text.replace("\n", " / "), ShipSystems.ram_coming(_me, arena)]
		if e[0] == "turn":
			run[0] = 12.0   # too late by now, and still the same word
			await _wait(0.3)
			if _ctl._incoming.text.get_slice("\n", 1) != e[4]:
				return "the ram's line changed to '%s'" % _ctl._incoming.text
			for i in spikes:
				_me.hp[i] = 0.0
			await _wait(0.3)
			if _ctl._incoming.text.get_slice("\n", 1) != turns:
				return "the last plate broke and the line reads '%s'" % _ctl._incoming.text
	return ""


## A hurt part's name beside your own ship says what is wrong there, one word,
## the ship bar's own and its first (vision, 28 Dec).
func _hurt_word() -> String:
	_hold = Callable()
	var was: Node = _me
	# A shuttle: on a bigger ship the parts are too small for names.
	var id: int = arena.spawn_ship_at(int(_me.team), "Dart", DesignLib.get_design("Dart"), _me.global_position + Vector3(0, 900, 0), 0.0, int(_me.system))
	await _wait(0.5)
	arena._put_in_seat(1, id, "helm")
	arena._sync_crew.rpc(arena.crew)
	_me = arena.ships.get(id)
	_me.set_meta("tutorial_safe", true)
	var foe: Node = await _foe("Bomber", _me.global_position + Vector3(0, 0, -200))
	foe.set_meta("bots_gone", true)
	var core: int = range(_me.types.size()).filter(func(i): return Defs.family(_me.types[i]) == "reactor")[0]
	var other: int = range(_me.types.size()).filter(func(i): return Defs.family(_me.types[i]) == "thruster")[0]
	var at: Vector3i = _me.cells[core]
	var bad := ""
	for e: Array in [["damaged", false, false, ""], ["burning", true, false, " · FIRE"], ["holed", false, true, " · BREACH"], ["both", true, true, " · FIRE"], ["shot", false, false, " · BROKEN"]]:
		var part: int = other if e[0] == "shot" else core
		_hold = func() -> void:
			_me.fires = {at: 1.0} if e[1] else {}
			_me.breaches = {at: 0.0} if e[2] else {}
			_me.hp[core] = _me.max_hp[core] * (0.6 if part == core else 1.0)
			_me.hp[other] = 0.0 if part == other else _me.max_hp[other]
		await _wait(1.0)
		var want: String = Clarity.part_name(_me.types[part]).to_upper() + str(e[3])
		var there: Array = _ctl._split.own_labels.keys()
		await _snap("hurt_" + str(e[0]))
		if bad == "" and not want in there:
			bad = "%s, and beside the ship stands %s, not '%s'" % [e[0], there, want]
	_hold = Callable()
	_me = was
	arena._put_in_seat(1, was.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	arena.ships[id].set_meta("bots_gone", true)
	await _wait(0.5)
	return bad


## An Outpost under fire tells its own team, once, and not in the same breath as
## news of the Core. Nobody else hears of it.
func _outpost() -> String:
	_hold = Callable()
	var rules: Node = arena.match_rules
	var own: Node = rules.home_base(int(_me.team))
	var theirs: Node = rules.home_base(1 - int(_me.team))
	if own == null or theirs == null:
		return "there are no two Outposts"
	# Whether the words come up within `secs` of a hit on base b.
	var heard := func(b: Node, secs: float) -> bool:
		_ctl._show_notice("")
		if b != null:
			ShipSystems.mark_foe_hit(b, 1 - int(b.team))
		var to: float = Defs.game_time() + secs
		while Defs.game_time() < to:
			await get_tree().process_frame
			if "OUTPOST UNDER ATTACK" in _ctl._notice.text:
				return true
		return false
	if await heard.call(theirs, 3.0):
		return "the enemy's Outpost is hit, and we read '%s'" % _ctl._notice.text
	rules._tell_own(int(_me.team), "CORE", "YOUR CORE is back in its vault")
	if await heard.call(own, 1.0):
		return "the Outpost's call comes in the same breath as news of the Core"
	if not await heard.call(null, 3.0):
		return "our Outpost is hit, and nobody says so"
	var words: String = _ctl._notice.text
	var far: float = _me.global_position.distance_to(own.global_position)
	if arena.same_system(_me, own):
		if not words.begins_with("YOUR OUTPOST UNDER ATTACK: here, ") or absf(float(words.get_slice("here, ", 1).replace(",", "")) - far) > 30.0:
			return "our Outpost is hit, %d m from us, and the plate reads '%s'" % [far, words]
	elif words != "YOUR OUTPOST UNDER ATTACK: in %s" % arena.galaxy.system(int(own.system)).name:
		return "our Outpost is hit, and the plate reads '%s'" % words
	if Sfx.news_last != "base_blow":
		return "our Outpost is hit, and the last news sound is '%s'" % Sfx.news_last
	await _wait(0.1)
	if _ctl._notice.get_theme_stylebox("normal") != _ctl._notice_board:
		return "our Outpost is hit, and it is not on the warning plate"
	await _snap("outpost")
	await _wait(8.0)   # the first plate goes
	if await heard.call(own, 3.0):
		return "the Outpost calls again within a minute"
	if CrewLine.mending(1.0) != -1 or CrewLine.mending(0.99) != 95 or CrewLine.mending(0.61) != 60:
		return "repairing: whole %d, nearly whole %d, 61 %% reads %d" % [CrewLine.mending(1.0), CrewLine.mending(0.99), CrewLine.mending(0.61)]
	return ""


## Our Outpost loses its command deck (vision, 29 Dec): one line counts to the rest
## going off and names the guns that stay, the rows of what is off say NO COMMAND,
## GUN CONTROL has a row only now, and nothing asks for a pilot or more crew.
func _no_command() -> String:
	var own: Node = arena.match_rules.home_base(int(_me.team))
	var bar: Node = _ctl.ship_bar
	var deck: int = own.types.find("command")
	var desk: int = own.types.find("gun_desk")
	if desk < 0:
		return "this Outpost has no gun control place"
	arena._put_on_foot(1, own.ship_id, ShipInterior.tile_center(ShipInterior.nearest_walkable(own, ShipInterior.seat_tile(own, "gun1"))))
	arena._sync_crew.rpc(arena.crew)
	var dead := {}
	_hold = func() -> void:
		for i in own.types.size():
			own.hp[i] = 0.0 if dead.has(i) else own.max_hp[i]
	await _wait(6.0)
	var row := func(key: String) -> Dictionary:
		for g: Dictionary in bar._sys:
			if g.key == key:
				return g
		return {}
	var lines := func() -> String: return " | ".join(HelmLines.lines(arena, own, false).map(func(l): return str(l[0])))
	if not row.call("gun_desk").is_empty() or lines.call() != "":
		return "in peace the Outpost's bar has a row GUN CONTROL, or reads '%s'" % lines.call()
	dead[deck] = true
	await _wait(3.0)
	var count: String = lines.call()
	print("NO COMMAND: ", count, " | ", own.helm_manned, " ", own.helm_empty_for)
	await _snap("nocommand_count")
	if not RegEx.create_from_string("GUNS OFF IN \\d+ s · .*GUN \\d.* stay \\| A gun you sit at fires$").search(count) or _ctl.walk_hud.helm_drawn.is_empty():
		return "the command deck is broken and the line reads '%s'" % count
	await _wait(Defs.CP_HOLD_SECONDS)
	var on: Array = range(own.types.size()).filter(func(i): return own.is_online(i) and own.hp[i] > 0.0 and Defs.MODULES[own.types[i]].has("weapon"))
	for i: int in on:
		var name: String = str(own.seat_of[i]).replace("gun", "GUN ")
		if not name in count:
			return "the line '%s' does not name %s, which still fires" % [count, name]
	if on.is_empty() or lines.call() != "":
		return "%d guns are on and the line still reads '%s'" % [on.size(), lines.call()]
	var name: String = row.call("gun_desk").get("name", "")
	if name != "GUN CONTROL":
		return "the row of the gun control place reads '%s'" % name
	for g: Dictionary in bar._sys:
		print("NO COMMAND row ", g.name, ": ", g.word, " off ", g.off, " of ", g.parts.size(), " ", bar._sys_lines(g).map(func(l): return l[0]))
		var off: int = g.parts.filter(func(i): return own.hp[i] > 0.0 and not own.is_online(i)).size()
		if off > 0 and g.key != "helm" and g.word != "NO COMMAND":
			return "%s has %d of %d off and reads '%s'" % [g.name, off, g.parts.size(), g.word]
		if g.word in ["TOO FEW CREW", "NO PILOT", "NO CREW"]:
			return "%s reads %s, but nobody could stand in for the command deck" % [g.name, g.word]
	await _snap("nocommand_off")
	if not "Go there" in str(bar.no_command_lines(own)) or not "COMMAND DECK is BROKEN" in own.offline_note("gun1"):
		return "a broken command deck: '%s', at a gun '%s'" % [bar.no_command_lines(own), own.offline_note("gun1")]
	_ctl._show_help = true
	await _wait(0.6)
	await _snap("nocommand_f1")
	_ctl._show_help = false
	if not "a gun you sit at always fires" in str(KeyWords.lines("walk", _ctl)):
		return "F1 in the Outpost does not say that a gun you sit at always fires"
	await _wait(0.4)
	# A person at a gun fires it without a command deck (the rule of every ship): the
	# key says so, and it is true at the seat.
	var key: String = str(_ctl.walk_info.get("acts", []).map(func(a): return str(a[1])).filter(func(t): return t.begins_with("MAN GUN")))
	print("NO COMMAND key: ", key, " all: ", _ctl.walk_info.get("acts", []))
	if not "MAN GUN 1, all 3 guns fire while you sit there" in key or "NO COMMAND" in str(_ctl.walk_info.get("acts", [])):
		return "beside GUN 1, two of its three guns off, the rows read %s" % [_ctl.walk_info.get("acts", [])]
	for seat: String in ["gun1", "gun3"]:
		arena._put_in_seat(1, own.ship_id, seat)
		arena._sync_crew.rpc(arena.crew)
		await _wait(5.0)
		var no: String = RefusedShot.VolleyBar.seat_out(own, seat)
		var head: String = _ctl._volley_bar.head_now
		var was_told: int = RefusedShot.refused
		RefusedShot.press(own, seat)
		print("NO COMMAND seat ", seat, ": out '", no, "', head '", head, "', note '", _ctl._volley_bar.note_now, "', dry clicks ", RefusedShot.refused - was_told, " why '", RefusedShot.why(own, seat), "'")
		await _snap("nocommand_" + seat)
		if no != "" or "NO COMMAND" in head or RefusedShot.refused != was_told or range(own.types.size()).any(func(i): return own.seat_of[i] == seat and not own.is_online(i)):
			return "at %s: seat out '%s', the bar reads '%s', %d dry clicks" % [seat, no, head, RefusedShot.refused - was_told]
	arena._put_on_foot(1, own.ship_id, ShipInterior.tile_center(ShipInterior.nearest_walkable(own, ShipInterior.seat_tile(own, "gun3"))))
	arena._sync_crew.rpc(arena.crew)
	# Lost for good: nobody is sent there.
	if own.lost.size() < own.types.size():
		own.lost.resize(own.types.size())
	own.ghost[deck] = 1
	own.lost[deck] = 1
	await _wait(3.0)
	print("NO COMMAND lost: ", bar.no_command_lines(own), " ", own.offline_note("gun1"), " row ", row.call("helm").get("word", ""), " ", _ctl.walk_info.get("acts", []))
	await _snap("nocommand_lost")
	var lost_said: String = str(bar.no_command_lines(own))
	var lost_key: String = str(_ctl.walk_info.get("acts", []))
	own.ghost[deck] = 0
	own.lost[deck] = 0
	if not "is LOST" in lost_said or "Go there" in lost_said or not "MAN GUN 3, all 2 guns fire while you sit there" in lost_key:
		return "the deck is lost for good: %s, beside GUN 3 %s" % [lost_said, lost_key]
	dead[desk] = true
	await _wait(2.0)
	if bar.no_command_lines(own).size() != 1 or HelmLines.staying(own) != "":
		return "gun control is broken too, and pointing reads %s" % [bar.no_command_lines(own)]
	await _snap("nocommand_none")
	dead.clear()
	await _wait(2.0)
	return "" if row.call("gun_desk").is_empty() else "all is whole again and the row GUN CONTROL stays"


## The Outpost calls when it sees armed ships come (vision, 29 Dec): amber and with the
## call for who is in its system, white and silent elsewhere, quiet after the Lookout,
## never of a cloaked ship, once a raid, and gone with the first hit.
func _base_sees() -> String:
	var rules: Node = arena.match_rules
	var mine := int(_me.team)
	var own: Node = rules.home_base(mine)
	var red: String = Clarity.TEAM_NAMES[1 - mine]
	var g = arena.galaxy
	var at := int(own.system)
	var place := str(g.system(at).name)
	var out := Vector3.UP
	var edge: float = minf(g.sensor_range(own), 4000.0) - 100.0   # this system dims what it sees
	var them: Array[Node] = []
	var clear := func() -> void:
		for o in them:
			arena.crew.erase(950)
			arena.crew.erase(951)
			if is_instance_valid(o):
				o.alive = false
				arena.ships.erase(o.ship_id)
				o.queue_free()
		them.clear()
		rules.base_sight._met.clear()
		rules._base_hits[own.ship_id] = [int(own.get_meta("foe_hit_n", 0)), -INF]
		_ctl.closing._met = false
		_ctl._show_notice("")
		_ctl.plates.now = {}
		_ctl.plates.waiting = []
	for o in SightCall.seen(arena, own):
		them.append(o)
	var far: int = (at + 1) % 3   # seed 5 has three systems
	var ferry: Node = arena.ships[arena.spawn_ship_at(mine, "Mosquito", DesignLib.get_design("Mosquito"), Vector3(0, 4000, 0), 0.0, far)]
	ferry.set_meta("bots_gone", true)
	var bad := ""
	for what: String in ["home", "elsewhere", "lookout", "lookout, elsewhere", "cloaked", "hit"]:
		clear.call()
		if what.ends_with("elsewhere"):
			arena._put_in_seat(1, ferry.ship_id, "helm")
		else:
			arena._put_on_foot(1, own.ship_id, ShipInterior.tile_center(ShipInterior.nearest_walkable(own, ShipInterior.seat_tile(own, "gun1"))))
		arena._sync_crew.rpc(arena.crew)
		await _wait(5.0)   # the line that names my seat goes first
		for k in 2:
			var kind := "Shade" if what == "cloaked" else "Mosquito"
			var o: Node = arena.ships[arena.spawn_ship_at(1 - mine, kind, DesignLib.get_design(kind), own.global_position + out * edge + Vector3(80.0 * k, 0, 0), 0.0, at)]
			o.set_meta("bots_gone", true)
			them.append(o)
			if what == "cloaked":
				arena.crew[950 + k] = {"team": 1 - mine, "ship": o.ship_id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0}   # nobody aboard, no cloak
				o.cloak = Cloak.HIDDEN
				o.cloak_t = 60.0
		# Any friend within Cloak.SEE rightly sees a cloaked ship: whoever an earlier
		# scene left on their way stands behind the Outpost.
		for q in arena.ships.values():
			if q.team == mine and q != own and arena.same_space(q, own) and (q.global_position - own.global_position).dot(out) > 500.0:
				q.global_position = own.global_position - out * 1500.0 + Vector3(60.0 * (q.ship_id % 40), 0, 0)
				q.velocity = Vector3.ZERO
		var t0 := Defs.game_time()
		_hold = func() -> void:
			for k in them.size():
				if is_instance_valid(them[k]):
					them[k].global_position = own.global_position + out * maxf(edge - 120.0 * (Defs.game_time() - t0), 1700.0) + Vector3(80.0 * k, 0, 0)
					them[k].velocity = out * -120.0
		arena.economy.roof._raids[own.ship_id] = {"told": true, "known": them.map(func(o): return o.ship_id), "first": 0.0, "last": 1e9, "came": [], "gate": "", "words": "", "hits": 0} if what.begins_with("lookout") else {}
		var eye: int = Roof.parts_of(own, "lookout")[0]
		if what.begins_with("lookout"):
			own.set_module_hp(eye, own.max_hp[eye])
		else:
			own.set_module_hp(eye, 0.0)
			own.ghost[eye] = 1
			arena.economy.roof._raids.erase(own.ship_id)
		var said: Array = []
		var hear := func(x: String) -> void:
			if x != "":
				said.append(x)
		_ctl.said.connect(hear)
		var rang: int = _ctl.closing.told
		await _wait(3.5)
		var stood: String = _ctl.notice_now()
		var board: bool = stood != "" and _ctl._notice.get_theme_stylebox("normal") == _ctl._notice_board
		if what == "home" and Closing.shown.size() != 2:
			bad = "the Outpost's line names two raiders, and %d are marked" % Closing.shown.size()
			break
		await _snap("base_sees_" + what.replace(", ", "_"))
		var gone := ""
		if what == "hit":
			ShipSystems.mark_foe_hit(own, 1 - mine)
			await _wait(1.6)
			gone = _ctl.notice_now()
		else:
			await _wait(5.0)
		if what == "cloaked" and said.filter(func(x): return x.contains(red)).is_empty():
			for o in them:   # the same two, seen: told at once
				o.cloak = Cloak.OFF
			await _wait(3.0)
			if not said.has("2 %s SHIPS CLOSING · on your Outpost" % red):
				bad = "two cloaked raiders drop their cloak in sight of my Outpost, and it says %s" % [said]
				break
			said = []
			rang = _ctl.closing.told
		_ctl.said.disconnect(hear)
		rang = _ctl.closing.told - rang
		said = said.filter(func(x): return x.contains(red))
		print("[sees] %s: said %s, stood '%s', amber %s, calls %d%s" % [what, said, stood, board, rang, "" if gone == "" else ", after the hit '%s'" % gone])
		var loud := "2 %s SHIPS CLOSING · on your Outpost" % red
		var want: Array = {"home": [loud, true, 1], "elsewhere": ["HOME: 2 %s SHIPS near your Outpost in %s" % [red, place], false, 0], "lookout": ["HOME: 2 %s SHIPS near your Outpost" % red, false, 0], "lookout, elsewhere": ["", false, 0], "cloaked": ["", false, 0], "hit": [loud, true, 1]}[what]
		if said != ([want[0]] if want[0] != "" else []) or want[0] != "" and stood != want[0] or board != want[1] or rang != want[2] or gone.contains("CLOSING"):
			bad = "two raiders in sight of my Outpost, %s: said %s, stood '%s', amber %s, calls %d, after the hit '%s'" % [what, said, stood, board, rang, gone]
			break
	_hold = Callable()
	clear.call()
	arena.economy.roof._raids.erase(own.ship_id)
	arena._put_in_seat(1, _me.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	arena.ships.erase(ferry.ship_id)
	ferry.queue_free()
	await _wait(0.5)
	return bad


## In a fight: an attack on your base or post and your Core in enemy hands stand
## on the warning plate in white, good news never does; and only while it is true
## (vision, 28 Dec).
func _alarms() -> String:
	_hold = Callable()
	var rules: Node = arena.match_rules
	var mine := int(_me.team)
	var red: String = Clarity.TEAM_NAMES[1 - mine]
	var home: Node = rules.home_base(mine)
	var den: Node = rules.home_base(1 - mine)
	var post: Node = arena.economy.posts.raise(mine, _me.global_position + Vector3(500, 0, 0), 0.0, int(_me.system))
	var foe: Node = await _foe("Bomber", _me.global_position + Vector3(0, 0, -200))
	foe.set_meta("bots_gone", true)
	await _wait(1.0)
	if not Clarity.fight_now:
		return "a foe at 200 m, and it is no fight"
	var bad: String = await _alarm("CONTRACT DONE: 40 Ferrite", func() -> void: _ctl._show_notice("CONTRACT DONE: 40 Ferrite"), false, "good")
	if bad != "":
		return bad
	bad = await _alarm("YOUR OUTPOST UNDER ATTACK: here, ", func() -> void: arena._warn_base(home, "YOUR OUTPOST UNDER ATTACK", "in Kera"), true, "outpost")
	if bad != "":
		return bad
	var called := "YOUR %s UNDER ATTACK" % post.mark_name().to_upper()
	var hit := func() -> void: arena._warn_base(post, called, "in Kera, marked on the map")
	bad = await _alarm(called + ": here, ", hit, true, "post")
	if bad != "":
		return bad
	bad = await _alarm(called + ": here, ", hit, true, "")
	post.alive = false   # shot down: nothing is left to save
	await _wait(0.4)
	if bad == "" and called in _ctl.notice_now():
		bad = "the post is gone, and the plate still reads '%s'" % _ctl.notice_now()
	post.alive = true
	if bad != "":
		return bad
	bad = await _long_alarms()
	if bad != "":
		return bad
	# Our Core: stolen, in their vault, back.
	bad = await _alarm("%s STOLE YOUR CORE: " % red, func() -> void:
		rules._drop_core(mine, foe.global_position + Vector3(0, 20, 0), "its vault was breached")
		rules.cores[mine].sys = int(foe.system), true, "stolen")
	if bad != "":
		return bad
	await _wait(4.5)
	var near: Node = await _foe("Bomber", _me.global_position + Vector3(0, 60, -200))   # the fight goes on
	near.set_meta("bots_gone", true)
	bad = await _alarm("%s HAS YOUR CORE: " % red, func() -> void:
		foe.system = int(den.system)
		foe.global_position = den.global_position + Vector3(0, 60, 60), true, "held")
	if bad != "":
		return bad
	rules.cores[mine].merge({"state": "home", "base": home.ship_id, "holder": -1, "carrier": 0}, true)
	_ctl.plates.now.until += 10.0
	await _wait(2.0)
	if "HAS YOUR CORE" in _ctl.notice_now():
		return "our Core is home, and the plate still reads '%s'" % _ctl.notice_now()
	for o: Node in [foe, near]:   # the parts after this one fly in peace
		arena.crew.erase(900 + o.ship_id)
		o.global_position += Vector3(0, 0, -20000)
	await _wait(4.5)
	return ""


## The longest names the game takes (a system 24 letters, a ship 40): the warning goes on two rows and
## touches neither the target window nor the store and the globe (vision, 28 Dec).
func _long_alarms() -> String:
	# The picture from outside, on foot: no ship of ours or theirs is cut in its title.
	var f: Font = _ctl._window_title.get_theme_font("font")
	var f_size: int = _ctl._window_title.get_theme_font_size("font_size")
	for of: String in ["YOUR SHIP", "YOUR OUTPOST", "YOUR FIELD POST"]:
		for name: String in DesignLib.names() + ["Field post 2"]:
			var fit: Array = _ctl.fit_title(f, "%s · target %s 2" % [of, name], ", 2.1 km", _ctl._window_title.get_meta("size", f_size))
			if fit[1] < f_size:
				print("[hints] title on foot: %s" % [fit])
			if "…" in fit[0] or fit[1] < 14:
				return "the title on foot reads '%s' in size %d" % fit
	var name := "Wanderer Of Many Moons W"
	var ship := "The Wanderer Of Many Moons And Wide Worlds".left(40)
	var at := 0
	for line: String in ["YELLOW STOLE YOUR CORE: stop the %s 12" % ship.trim_prefix("The "), "YELLOW HAS YOUR CORE: take it back within 5 min or your team is out",
			"YOUR FIELD POST 12 UNDER ATTACK: in %s, marked on the map" % name, "YOUR OUTPOST UNDER ATTACK: in %s" % name]:
		var bad: String = await _alarm(line, func() -> void: _ctl._show_notice(line), true, "long_%d" % at)
		at += 1
		if bad != "":
			return bad
		var plate: Rect2 = _ctl._notice.get_global_rect()
		var rows: int = _ctl._notice.get_line_count()
		print("  %d rows, %s: %s" % [rows, plate, line])
		if rows > 2:
			return "'%s' stands on %d rows" % [line, rows]
		for b: Rect2 in _ctl._stands_blocks():
			if b.has_area() and b.grow(8.0).intersects(plate):
				return "'%s' at %s touches %s" % [line, plate, b]
	return ""


## What `cause` makes the plate say in a fight, and on which plate it stands.
func _alarm(words: String, cause: Callable, warning: bool, still: String) -> String:
	_ctl.plates.now = {}
	_ctl.plates.waiting = []
	_ctl._notice.modulate.a = 0.0
	await _wait(0.1)
	cause.call()
	var to: float = Defs.game_time() + 12.0
	while not _ctl.notice_now().begins_with(words) and Defs.game_time() < to:
		await get_tree().process_frame
	if not _ctl.notice_now().begins_with(words):
		return "in a fight '%s' never stands, but '%s'" % [words, _ctl.notice_now()]
	await _wait(0.1)
	var on: bool = _ctl._notice.get_theme_stylebox("normal") == _ctl._notice_board
	var ink: Color = _ctl._notice.get_theme_color("font_color")
	if still != "":
		await _snap("alarm_" + still)
	return "" if on == warning and ink == Color.WHITE else "in a fight '%s' stands on the %s plate, its words %s" % [words, "warning" if on else "plain", ink]


## Alone in your own Outpost while it is shot at (vision, 29 Dec): the broken
## reactor, then a gun that reaches a raider, then your ship. Holes, fires and
## broken parts elsewhere are orders only from the third person on.
func _lone_raid() -> String:
	var b: Node = arena.match_rules.home_base(int(_me.team))
	var over: Control = _ctl._crew_overlay
	var fam := func(f: String) -> Array: return range(b.types.size()).filter(func(k): return Defs.family(b.types[k]) == f)
	var core: int = fam.call("reactor")[0]
	var tiles: Array = ShipInterior.reachable(b, ShipInterior.nearest_walkable(b, b.cells[core])).keys().filter(func(t): return ShipInterior.walkable(b, t))
	var gun_at: Array = b.seats().map(func(q): return ShipInterior.seat_tile(b, q))
	# I stand where no gun is, the hole and the fire are rooms away.
	var apart := func(t: Vector3i, from: Array) -> bool: return from.all(func(q): return not Hazards.same_room(b, t, q) and Vector3(t - q).length() > 2.5)
	var here: Vector3i = tiles.filter(func(t): return apart.call(t, gun_at + [b.cells[core]]))[0]
	var away: Array = tiles.filter(func(t): return apart.call(t, gun_at + [b.cells[core], here]))
	var foe: Node = await _foe("Vanguard", b.global_position + Vector3(0, 0, -300))
	foe.system = b.system
	foe.set_meta("tutorial_safe", true)
	b.set_meta("tutorial_safe", true)
	var stands := [Vector3(0, 0, -300)]
	var st := {"holes": {}, "fires": {}, "broken": []}
	var was: PackedFloat32Array = b.hp.duplicate()
	_hold = func() -> void:
		if is_instance_valid(foe):
			foe.global_position = b.global_position + stands[0]
			foe.velocity = Vector3.ZERO
		for i in b.hp.size():
			b.hp[i] = 0.0 if i in st.broken else was[i]
		b.fires = st.fires.duplicate()
		b.breaches = st.holes.duplicate()
		for q: Vector3i in tiles:   # the words are looked at, not the air
			b.air[q] = 100.0
		if stands[0] != Vector3.ZERO:
			ShipSystems.mark_foe_hit(b, 1 - int(b.team))
			b.set_meta("last_action", Defs.game_time())
	var raid := _hold
	arena._put_on_foot(1, b.ship_id, ShipInterior.tile_center(here))
	arena._sync_crew.rpc(arena.crew)
	# From which side do guns reach it, and where is it past them all?
	var hit := Vector3.ZERO
	for d: Vector3 in [Vector3(0, 0, -300), Vector3(0, 0, 300), Vector3(300, 0, 0), Vector3(-300, 0, 0), Vector3(0, 250, 0), Vector3(200, 100, 200)]:
		stands[0] = d
		await _wait(0.6)
		var reach: Array = b.seats().filter(func(q): return q.begins_with("gun") and IdleGun.bears(arena, b, q) == 1)
		print("[raid] a raider at %s: %s reach it" % [d, reach])
		if reach.size() >= 2:
			hit = d
			break
	if hit == Vector3.ZERO:
		return "no place where two guns of the Outpost reach a raider"
	var out := ""
	var mates := []
	# On its deck the broken reactor has its own word, from afar it is a room's name.
	var floor_of: Array = tiles.filter(func(t): return t.y == b.cells[core].y and not ShipInterior.in_reach(b, ShipInterior.tile_center(t), core))
	if floor_of.is_empty():
		return "nobody can stand away from the Outpost's reactor on its deck"
	floor_of.sort_custom(func(x, y): return Vector3(x - b.cells[core]).length_squared() < Vector3(y - b.cells[core]).length_squared())
	st.broken = [core]
	arena._put_on_foot(1, b.ship_id, ShipInterior.tile_center(floor_of[-1]))
	arena._sync_crew.rpc(arena.crew)
	arena.crew[1]["hold"] = 0.0
	await _wait(2.6)
	print("[raid] on the reactor's deck: '%s'" % over.job_said)
	await _snap("lone_reactor_deck")
	if over.job_part != core or not over.job_said.begins_with(BaseRaid.REACTOR):
		out = "the Outpost's reactor is broken on my deck, and the arrow says '%s'" % over.job_said
	arena._put_on_foot(1, b.ship_id, ShipInterior.tile_center(here))
	arena._sync_crew.rpc(arena.crew)
	for what: String in [] if out != "" else ["reactor", "whole", "holes", "own room", "two", "past", "past, own room", "three", "over"]:
		arena.crew[1]["hold"] = 0.0   # I left my ship long ago
		st.holes = {} if what == "whole" else {away[0]: 0.0}
		st.fires = {} if what == "whole" else {away[-1]: 0.6}
		st.broken = [fam.call("cargo")[0]] if what != "whole" else []
		if what == "reactor":
			st.broken.append(core)
		if what.ends_with("own room"):
			st.holes[here] = 0.0
		stands[0] = Vector3(0, -2500, 0) if what in ["past", "past, own room", "three"] else Vector3.ZERO if what == "over" else hit
		for p in mates:
			arena.crew.erase(p)
			arena.avatar_pos.erase(p)
		mates = [88] if what.ends_with("two") else [88, 89] if what == "three" else []
		for k in mates.size():
			arena.crew[mates[k]] = {"team": int(b.team), "ship": 0, "seat": "", "walk": b.ship_id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
			arena.avatar_pos[mates[k]] = [b.ship_id, ShipInterior.tile_center(away[(k + 1) * away.size() / 3]), 0.0]
		if what == "over":
			foe.global_position = b.global_position + Vector3(0, 20000, 0)
			stands[0] = Vector3(0, 20000, 0)
			_hold = func() -> void:
				b.breaches = st.holes.duplicate()
				b.fires = st.fires.duplicate()
				foe.global_position = b.global_position + stands[0]
				b.set_meta("foe_hit_t", -100.0)
				b.set_meta("last_action", -100.0)
		await _wait(4.0 if what.begins_with("past") or what == "over" else 2.6)
		b.air[here] = 100.0
		await _snap("lone_" + what.replace(" ", "_"))
		var first: String = str(over.troubles_said[0]) if not over.troubles_said.is_empty() else ""
		var acts: Array = _ctl.walk_info.get("acts", [])
		var kinds: Array = over.jobs.values().map(func(j): return j[1])
		print("[raid] %s: arrow %s '%s', jobs %s, first row %s" % [what, first, over.job_said, kinds, acts.slice(0, 1)])
		var good := false
		var none: bool = not acts.is_empty() and acts[0] == ["", BaseRaid.NO_GUN]
		match what:
			"whole", "holes": good = first == "GUN" and over.job_said.begins_with("TO GUN ") and not kinds.any(func(k): return k in ["FIRE", "HULL BREACH", "BROKEN"])
			"reactor": good = first == "BROKEN" and over.job_part == core and "GUN" in kinds
			"own room": good = first == "HULL BREACH" and ShipInterior.tile_of(ShipInterior.tile_center(over.job_at)) == here
			"two": good = first == "GUN" and over.share.has_job(88) and over.share.job_of(88) != over.job_part and over.jobs[over.share.job_of(88)][1] == "GUN"
			"past": good = first == "" and over.job_said == "" and none and acts.any(func(a): return a[0] == "Y")
			"past, own room": good = first == "HULL BREACH" and not none
			"three": good = kinds.size() == 1
			"over": good = first in ["FIRE", "HULL BREACH"]
		if none != (what == "past") or acts.any(func(a): return "at the dock" in str(a[1])):
			good = false   # the ship at the dock is offered in the yard, never ordered
		if not good:
			out = "a raid on my Outpost, %s: the arrow says %s '%s', jobs %s, rows %s" % [what, first, over.job_said, kinds, acts]
			break
	if out == "":
		await _wait(6.5)   # the news of the raid before it has gone
		arena._warn_base(b, "YOUR OUTPOST UNDER ATTACK", "in Sentir")
		await _wait(0.6)
		await _snap("lone_here")
		if _ctl.notice_now() != "YOUR OUTPOST UNDER ATTACK: here":
			out = "I stand in my Outpost under fire and the news says '%s'" % _ctl.notice_now()
	if out == "":   # Y is the yard, also when no gun reaches them
		stands[0] = Vector3(0, -2500, 0)
		_hold = raid
		await _wait(4.0)
		var yard: Node = arena.economy.view.hud
		_press_key(KEY_Y, true)
		_press_key(KEY_Y, false)
		await _wait(0.9)
		if not yard.panel_open() or int(arena.crew[1].ship) != 0:
			out = "Y under fire: the yard is open %s, I sit in ship %d" % [yard.panel_open(), int(arena.crew[1].ship)]
		_press_key(KEY_Y, true)
		_press_key(KEY_Y, false)
	# At a gun a crewmate holds: one key takes the seat.
	if out == "":
		stands[0] = hit
		arena._put_on_foot(1, b.ship_id, ShipInterior.tile_center(ShipInterior.nearest_walkable(b, ShipInterior.seat_tile(b, "gun1"))))
		arena._sync_crew.rpc(arena.crew)
		await _wait(0.8)
		if not "gun1" in arena.drone_seats(b) or not _ctl.walk_info.get("acts", []).any(func(a): return str(a[1]).begins_with("MAN GUN")):
			out = "a crewmate at gun 1 (%s), and I read %s" % [arena.drone_seats(b), _ctl.walk_info.get("acts", [])]
	if out == "" and not _ctl.ship_bar.low_cut.is_empty():
		out = "a chip of the crew is cut: %s" % [_ctl.ship_bar.low_cut]
	_hold = Callable()
	# The next part begins in peace, at the helm.
	arena.crew.erase(900 + int(foe.ship_id))
	arena.ships.erase(foe.ship_id)
	foe.queue_free()
	arena._put_in_seat(1, _me.ship_id, "helm")
	await _wait(1.0)
	return out


## Armed enemies come at you in peace (vision, 29 Dec): told once a meeting, one
## line for the group, on the amber plate; never of who stands still, is unarmed, a
## miner or cloaked, never in a fight; the next meeting is told again.
func _closes() -> String:
	var sight: SightCall = arena.match_rules.base_sight   # my own ship's line alone; the Outpost's is _base_sees
	arena.match_rules.base_sight = null
	var bad := await _closes_on_me()
	arena.match_rules.base_sight = sight
	return bad


func _closes_on_me() -> String:
	var from: Vector3 = _me.global_position
	var st := {"m": 3400.0, "v": 0.0, "t": Defs.game_time(), "way": -1.0}   # way: -1 ahead of me, 1 behind
	var them: Array[Node] = []
	var spawn := func(design: String, team: int) -> void:
		var o: Node = arena.ships[arena.spawn_ship_at(team, design, DesignLib.get_design(design), from + Vector3(80.0 * them.size(), 0, -st.m), 0.0, int(_me.system))]
		o.set_meta("bots_gone", true)
		them.append(o)
	_hold = func() -> void:
		_me.global_position = from
		_me.velocity = Vector3.ZERO
		st.m = maxf(st.m - st.v * (Defs.game_time() - st.t), 300.0)
		st.t = Defs.game_time()
		for k in them.size():
			if is_instance_valid(them[k]):
				them[k].global_position = from + Vector3(80.0 * k, 0, st.way * st.m)
				them[k].velocity = Vector3(0, 0, -st.way * st.v)
	var stands := func() -> String: return _ctl.notice_now() if Closing.MARK in _ctl.notice_now() else ""
	var clear := func() -> void:
		for o in them:
			if is_instance_valid(o):
				o.alive = false
				arena.ships.erase(o.ship_id)
				o.queue_free()
		them.clear()
		_ctl.closing._met = false
		_ctl.closing._gone = 0.0
	_me.global_basis = Basis.IDENTITY
	_ctl._set_heading_from(_me)
	for o in Closing.foes(arena, _me, Closing.FAR):   # an earlier part's enemy
		o.alive = false
		arena.ships.erase(o.ship_id)
		o.queue_free()
	await _wait(2.0)
	if not Closing.foes(arena, _me, Closing.FAR).is_empty() or ShipSystems.in_fight(_me, arena):
		return "it does not begin in peace: %s" % [Closing.foes(arena, _me, Closing.FAR).map(func(o): return o.display_name())]
	# Who is not told of.
	for quiet: Array in [["stands still", "Mosquito", 0.0], ["a miner", "Prospector", 60.0], ["cloaked", "Shade", 60.0]]:
		clear.call()
		st.m = 1700.0
		st.v = quiet[2]
		spawn.call(quiet[1], 8 if quiet[0] != "a miner" else 1)
		if quiet[0] == "cloaked":
			arena.crew[950] = {"team": 8, "ship": them[0].ship_id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0}
			them[0].cloak = Cloak.HIDDEN
			them[0].cloak_t = 30.0
		await _wait(2.0)
		arena.crew.erase(950)
		print("[closing] %s: '%s'" % [quiet[0], _ctl.closing.line])
		if _ctl.closing.line != "" or stands.call() != "":
			return "%s, and the plate says '%s'" % [quiet[0], stands.call()]
	# One comes slowly: from the word on the way out stands in the key row, also after
	# the line went and long before the fight (QA's miner, 29 Dec: it came 0.7 s late).
	clear.call()
	await _wait(0.5)
	var way := func() -> bool: return _ctl._pilot_hud.space_words.begins_with("emergency jump")
	if way.call():
		return "in peace the row says '%s'" % _ctl._pilot_hud.space_words
	st.m = 2060.0
	st.v = 12.0
	spawn.call("Mosquito", 8)
	st.m = 2060.0
	var wait := 0.0
	while _ctl.closing.line == "" and wait < 15.0:
		if way.call():
			return "nobody is told of yet, and the row says '%s'" % _ctl._pilot_hud.space_words
		await _wait(0.1)
		wait += 0.1
	await _wait(0.1)
	if _ctl.closing.line == "" or not way.call():
		return "'%s' stands, and the row says '%s'" % [_ctl.closing.line, _ctl._pilot_hud.space_words]
	var row: String = _ctl._pilot_hud.space_words
	await _snap("closing_slow")
	await _wait(7.0)
	print("[closing] slow: '%s', %d m, line '%s', then '%s'" % [row, int(st.m), _ctl.closing.line, _ctl._pilot_hud.space_words])
	if _ctl.closing.line != "" or ShipSystems.in_fight(_me, arena) or _ctl._pilot_hud.space_words != row:
		return "the line went at %d m (fight %s) and the row turned from '%s' to '%s'" % [int(st.m), ShipSystems.in_fight(_me, arena), row, _ctl._pilot_hud.space_words]
	clear.call()
	await _wait(0.8)
	if way.call():
		return "the slow one is gone, and the row still says '%s'" % _ctl._pilot_hud.space_words
	# Two pirates come.
	var n: int = _ctl.closing.told
	st.m = 2300.0
	st.v = 150.0
	spawn.call("Mosquito", 8)
	spawn.call("Mosquito", 8)
	st.m = 2300.0
	await _wait(1.0)
	if stands.call() != "":
		return "at %d m the plate says '%s'" % [int(st.m), stands.call()]
	var t := 0.0
	while stands.call() == "" and t < 5.0:
		await _wait(0.1)
		t += 0.1
	var first: String = stands.call()
	var board: bool = _ctl._notice.get_theme_stylebox("normal") == _ctl._notice_board
	await _wait(1.5)
	await _snap("closing")
	var later: String = stands.call()
	var marks: int = _ctl._split._marks_at.size()
	for k in 20:   # the list is filled anew each frame: the best of a few
		await get_tree().process_frame
		marks = maxi(marks, _ctl._split._marks_at.size())
	if marks < 2:
		return "'%s' stands, and nothing marks them ahead of me (%d marks, drawn %s, simple %s, map %s, mine %s, in sight %s, shown %s)" % [later, marks, _ctl._split.visible, Clarity.simple(), Clarity.map_open, _ctl._split.mine.display_name() if _ctl._split.mine else "-", them.map(func(o): return Clarity.in_sight(_me, o)), Closing.shown.keys()]
	print("[closing] '%s', then '%s', on the amber plate %s" % [first, later, board])
	if first != "2 PIRATES CLOSING · 2.0 km" or not board or not later.begins_with("2 PIRATES CLOSING · 1.") or later == first:
		return "two pirates come, and the plate says '%s', then '%s' (amber plate %s)" % [first, later, board]
	# Named, so a right click takes it, also past the sight radius.
	_ctl._pilot_toggle_lock()
	await _wait(0.2)
	print("[closing] right click at %d m: locked %s" % [int(st.m), _ctl.pilot_locked()])
	if not _ctl.pilot_locked():
		return "the plate names them at %d m and a right click locks on to nobody" % int(st.m)
	_ctl._pilot_toggle_lock()
	st.m = 900.0
	await _wait(4.4)
	if stands.call() != "" or _ctl.closing.told != n + 1:
		return "after its seconds it still says '%s', told %d times" % [stands.call(), _ctl.closing.told - n]
	st.m = 1800.0   # they turn round within the same meeting
	await _wait(1.0)
	if _ctl.closing.told != n + 1:
		return "one meeting, told twice"
	# A new one: half a minute with nobody near.
	st.v = 0.0
	st.m = 9000.0
	_ctl.closing._gone = Closing.AGAIN - 1.0
	await _wait(2.0)
	clear.call()
	st.m = 2050.0
	st.way = 1.0
	st.v = 900.0   # as fast as those of sound's flight: the fight is there within two seconds
	spawn.call("Ranger", 1)
	t = 0.0
	while _ctl.closing.told == n + 1 and t < 5.0:
		await _wait(0.05)
		t += 0.05
	first = _ctl.closing.line
	var seen := 0.0
	await _snap("closing_behind")
	var both := ""   # the first shots fly while it stands: INCOMING at its own height, whole, and clear of it
	while stands.call() != "" and seen < 9.0:
		if ShipSystems.in_fight(_me, arena) and both == "":
			_ctl._shot_incoming = true
			await _wait(0.3)
			seen += 0.3
			await _snap("closing_incoming")
			var shot: Rect2 = _ctl._incoming_rect
			var plate: Rect2 = _ctl._notice.get_global_rect()
			both = "INCOMING %s, the line '%s' %s" % [shot, stands.call(), plate]
			if not shot.has_area() or absf(shot.position.y + 2.0 - _ctl.INCOMING_Y) > 1.0 or stands.call() == "" or shot.grow(2.0).intersects(plate):
				return "the first shots fly: " + both
		await _wait(0.1)
		seen += 0.1
	_ctl._shot_incoming = false
	print("[closing] ", both)
	if both == "":
		return "the fight began and the line did not stand into it"
	print("[closing] fast: '%s', stood %.1f s, a fight %s" % [first, seen, ShipSystems.in_fight(_me, arena)])
	var fight: bool = ShipSystems.in_fight(_me, arena)
	clear.call()
	_hold = Callable()
	if not first.begins_with("RED RANGER CLOSING · ") or seen < 2.4 or seen > 4.5 or not fight:
		return "a fast one: '%s' stood %.1f s, a fight %s" % [first, seen, fight]
	return ""


## In my suit outside: the lines about the base stand under the suit's air, never on
## my own body, and pirates that come at the ship I left are told there too. In that
## fight a print's progress goes.
func _suit_out() -> String:
	var ship: Node = _me
	var from: Vector3 = ship.global_position + Vector3(0, 4000, 0)
	var st := {"m": 2600.0, "v": 0.0, "t": Defs.game_time()}
	var them: Array[Node] = []
	_hold = func() -> void:
		ship.global_position = from
		ship.velocity = Vector3.ZERO
		st.m = maxf(st.m - st.v * (Defs.game_time() - st.t), 300.0)
		st.t = Defs.game_time()
		for k in them.size():
			them[k].global_position = from + Vector3(80.0 * k, 0, -st.m)
			them[k].velocity = Vector3(0, 0, st.v)
	await _wait(1.0)
	_ctl.closing._met = false
	arena.eva_start(1, from + Vector3(0, ship.radius + 3.0, 0), Vector3.ZERO, ship)
	await _wait(1.5)
	await _snap("suit_calm", true)
	var plate: Rect2 = Clarity.top_plate
	var body := Rect2(get_viewport().get_visible_rect().size * 0.5 - Vector2(60, 100), Vector2(120, 200))
	var lines := Rect2(Clarity.under_globe_x, Clarity.under_globe - 18.0, 420, 60)
	var out := "" if not lines.intersects(body) and not lines.intersects(Clarity.top_plate) else "outside, the lines about the base stand at %s, my body at %s, the air at %s" % [lines, body, Clarity.top_plate]
	if out == "" and preload("res://scripts/economy/econ_hud.gd").print_hushed(false):
		out = "in peace outside, a print's progress is gone"
	for k in 2:
		var o: Node = arena.ships[arena.spawn_ship_at(8, "Mosquito", DesignLib.get_design("Mosquito"), from + Vector3(80.0 * k, 0, -2600), 0.0, int(ship.system))]
		o.set_meta("bots_gone", true)
		them.append(o)
	st.v = 200.0
	var t := 0.0
	while not Closing.MARK in _ctl.notice_now() and t < 6.0:
		await _wait(0.1)
		t += 0.1
	await _wait(0.6)   # the second one comes within its range a moment later
	var said: String = _ctl.notice_now()
	await _snap("suit_closing", true)
	st.m = 320.0
	await _wait(1.0)
	var hushed: bool = preload("res://scripts/economy/econ_hud.gd").print_hushed(false)
	await _wait(3.0)
	var wide: float = Clarity.top_plate.size.x
	await _snap("suit_fight", true)
	print("[suit] lines at %s, '%s' after %.1f s, a print is quiet in the fight %s" % [lines, said, t, hushed])
	if out == "" and not said.begins_with("2 PIRATES CLOSING · "):
		out = "outside, two pirates come at my ship, and the plate says '%s'" % said
	if out == "" and (wide <= plate.size.x or Clarity.top_plate.size.y != plate.size.y):
		out = "outside in a fight the plate is %s, in peace %s: no warning, or it grew down" % [Clarity.top_plate, plate]
	if out == "" and not hushed:
		out = "outside in a fight, a print's progress still stands"
	for o in them:
		o.alive = false
		arena.ships.erase(o.ship_id)
		o.queue_free()
	them.clear()
	_hold = Callable()
	arena.evas.erase(1)   # the hatch is out of reach from here
	arena.crew[1].erase("eva")
	arena._put_in_seat(1, ship.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	await _wait(1.0)
	if out == "" and (Clarity.suit_fight or arena.crew[1].get("eva", false)):
		out = "back at the helm, and it still counts me as outside"
	return out


## What a fight tells the second and third person aboard (vision, 29 Dec): the last
## warning for as long as it is true, my own station and all shields, who pulls us;
## nobody else's station, no wreck to go for, no gate's name on the cross, no print.
func _loss_told() -> String:
	var was: int = await _board("Vanguard")
	_me.remove_meta("tutorial_safe")
	var ship: Node = _me
	var from: Vector3 = ship.global_position + Vector3(0, 5000, 0)
	var foe: Node = arena.ships[arena.spawn_ship_at(1, "Vanguard", DesignLib.get_design("Vanguard"), from + Vector3(0, -40, -312), 0.0, int(ship.system))]
	foe.set_meta("bots_gone", true)
	_hold = func() -> void:
		ship.global_position = from
		ship.velocity = Vector3.ZERO
		ship.global_basis = Basis.IDENTITY
		foe.velocity = Vector3.ZERO
		foe.global_position = from + Vector3(0, -40, -312)
		foe.tractor_on = "ship:%d" % ship.ship_id
	var out := ""
	var brk := func(s: Node, fam: String) -> void:
		for i in s.types.size():
			if s.seat_of[i] == fam and Defs.MODULES[s.types[i]].has("weapon") or Defs.family(s.types[i]) == fam:
				s.hp[i] = 0.0
	arena._put_in_seat(1, ship.ship_id, "control")
	arena._sync_crew.rpc(arena.crew)
	await _wait(3.0)
	if not Clarity.fight_now:
		out = "there is no fight: nothing was tested"
	_ctl.plates.now = {}
	_ctl.plates.waiting = []
	var wreck := "RED Shuttle Mosquito 3 IS A WRECK: go aboard and shut its power core down to take it"
	_ctl._show_notice(wreck)
	brk.call(ship, "gun2")
	await _wait(1.5)
	if out == "" and (_ctl.notice_now() != "" or not _ctl.plates.aside.is_empty()):
		out = "a friend's gun is broken and an enemy is a wreck, and the control room reads '%s' %s" % [_ctl.notice_now(), _ctl.plates.aside]
	for l in arena.galaxy._gate_labels:
		if out == "" and is_instance_valid(l[0]) and l[0].is_visible_in_tree():
			out = "in the fight the control room reads '%s'" % l[0].text
	for w: Array in [["LOST 1", "REACTOR LOST: 1 left, "], ["BROKEN 2", "REACTOR BROKEN: 2 left, "]]:
		if out == "" and not _ctl.loss_words("reactor", w[0]).begins_with(w[1]):
			out = "a lost reactor reads '%s'" % _ctl.loss_words("reactor", w[0])
	var two := 0
	for n: String in DesignLib.names():   # a ship with a second reactor loses its first
		var hull: Array = DesignLib.normalize(DesignLib.get_design(n)).cells.filter(func(c: Array) -> bool: return Defs.family(c[0]) == "reactor")
		if hull.size() < 2 or two > 0:
			continue
		var big: Node = arena.ships[arena.spawn_ship_at(int(ship.team), n, DesignLib.get_design(n), from + Vector3(0, 3000, 0), 0.0, int(ship.system))]
		two = hull.size()
		var was_ok: String = _ctl.loss_state(big, "reactor")
		big.hp[range(big.types.size()).filter(func(i: int) -> bool: return Defs.family(big.types[i]) == "reactor")[0]] = 0.0
		if out == "" and (was_ok != "" or _ctl.loss_state(big, "reactor") != "BROKEN %d" % (two - 1)):
			out = "%s lost one of %d reactors, and that reads '%s', before it '%s'" % [n, two, _ctl.loss_state(big, "reactor"), was_ok]
		big.alive = false
		arena.ships.erase(big.ship_id)
		big.queue_free()
	if out == "" and two == 0:
		out = "no ship has two reactors: nothing was tested"
	brk.call(ship, "shield")
	await _wait(0.8)
	await _snap("loss_shields", true)
	if out == "" and not _ctl.notice_now().begins_with("SHIELDS "):
		out = "all shields are gone, and the control room reads '%s'" % _ctl.notice_now()
	arena._put_in_seat(1, ship.ship_id, "gun1")
	arena._sync_crew.rpc(arena.crew)
	await _wait(4.0)
	for i in ship.types.size():
		if ship.types[i] in Defs.BRAINS:
			ship.hp[i] = ship.max_hp[i] * 0.33
	await _wait(6.5)   # its first four seconds are over
	var stood: String = _ctl.notice_now()
	await _snap("loss_warning", true)
	if out == "" and not NearEnd.is_line(stood):
		out = "the bridge is at 33 %% after 6 s, and the line reads '%s'" % stood
	var hud: Control = _ctl.walk_hud
	print("[loss] warning '%s', chip '%s' at %s, globe %s" % [stood, hud.held_said, hud.held_box, _ctl._globe.get_global_rect()])
	if out == "" and (not hud.held_said.contains(Sides.named(foe, foe.mark_name())) or not hud.held_said.contains(" m") or not get_viewport().get_visible_rect().encloses(hud.held_box)):
		out = "a tractor holds us, and the chip reads '%s' at %s" % [hud.held_said, hud.held_box]
	brk.call(ship, "gun1")
	await _wait(0.8)
	var mine: String = _ctl.notice_now()
	await _snap("loss_station", true)
	await _wait(5.0)
	if out == "" and not mine.begins_with("YOUR STATION IS ") or out == "" and not NearEnd.is_line(_ctl.notice_now()):
		out = "my gun is broken: '%s', and after it stands '%s'" % [mine, _ctl.notice_now()]
	var far := ""   # the first bench a person can stand at
	for t: Vector3i in ShipInterior.tiles(ship):
		if far == "" and ShipInterior.walkable(ship, t) and ShipInterior.can_stand(ship, ShipInterior.tile_center(t)):
			arena._put_on_foot(1, ship.ship_id, ShipInterior.tile_center(t))
			far = str(t)
	arena._sync_crew.rpc(arena.crew)
	await _wait(1.5)
	await _snap("loss_foot", true)
	if out == "" and (not NearEnd.is_line(_ctl.notice_now()) or not preload("res://scripts/economy/econ_hud.gd").print_hushed(false)):
		out = "on foot in the fight the line reads '%s', a print is quiet %s" % [_ctl.notice_now(), Clarity.walk_fight]
	for i in ship.types.size():
		ship.hp[i] = ship.max_hp[i]
	await _wait(1.0)
	if out == "" and NearEnd.is_line(_ctl.notice_now()):
		out = "the bridge is whole again, and '%s' stands" % _ctl.notice_now()
	foe.alive = false
	arena.ships.erase(foe.ship_id)
	foe.queue_free()
	await _leave(was)
	return out


## The last warning, one order for each seat and only while it is true (vision,
## 29 Dec, specs/last-warning-plan.md): the reactor at 85, 75, 55 and 25 %, for the
## pilot, the nearest gunner, the other gunner and somebody on foot.
func _end_orders() -> String:
	var was: int = await _board("Vanguard")
	_me.remove_meta("tutorial_safe")
	var ship: Node = _me
	var part: int = NearEnd.last_of(ship, "heart")
	var from: Vector3 = ship.global_position + Vector3(0, 5000, 0)
	var foe: Node = arena.ships[arena.spawn_ship_at(1, "Vanguard", DesignLib.get_design("Vanguard"), from + Vector3(0, 0, -312), 0.0, int(ship.system))]
	foe.set_meta("bots_gone", true)
	var helps := Vector3.ZERO
	var useless := Vector3.ZERO
	for side: Vector3 in [Vector3.FORWARD, Vector3.LEFT, Vector3.RIGHT, Vector3.UP, Vector3.DOWN, Vector3.BACK]:
		if NearEnd.turning_helps(ship, part, ship.global_position + side * 312.0):
			helps = side
		else:
			useless = side
	var st := {"f": 1.0, "side": useless}
	_hold = func() -> void:
		ship.global_position = from
		ship.velocity = Vector3.ZERO
		ship.global_basis = Basis.IDENTITY
		foe.velocity = Vector3.ZERO
		foe.global_position = from + st.side * 312.0
		ship.hp[part] = ship.max_hp[part] * st.f
		_ctl._fx.last_shooter = foe.ship_id
	var out := "" if helps != Vector3.ZERO and useless != Vector3.ZERO else "turning helps from every side or from none: nothing tested"
	var put := func(p: int, seat: String) -> void:
		arena.crew[p] = {"team": int(ship.team), "ship": ship.ship_id, "seat": seat, "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	var seats: Array = ["control"]
	for i in ship.types.size():
		if str(ship.seat_of[i]).begins_with("gun") and not ship.seat_of[i] in seats:
			seats.append(ship.seat_of[i])
	var far := func(seat: String) -> float: return ShipInterior.tile_center(ShipInterior.seat_tile(ship, seat)).distance_to(ShipInterior.tile_center(ship.cells[part]))
	seats.sort_custom(func(a: String, b: String) -> bool: return far.call(a) < far.call(b))
	var near: String = seats[0]
	var other: String = seats[-1]
	var mend := "\n" + Keybinds.fmt(NearEnd.MEND)
	var turn := "\n" + NearEnd.TURN
	# [name, my seat, friends {peer: seat}, side, what the order is at 85, 75, 55, 25 % (null = no line)]
	for case: Array in [
			["pilot, turning helps", "helm", {950: near, 951: other}, helps, [null, turn, turn, turn]],
			["pilot, turning is no use", "helm", {950: near, 951: other}, useless, [null, null, "", ""]],
			["pilot alone", "helm", {}, useless, [null, null, "", ""]],
			["nearest gunner of three", near, {950: "helm", 951: other}, useless, [null, mend if NearEnd.MEND_AT >= 0.75 else null, mend, mend]],
			["the other gunner", other, {950: "helm", 951: near}, useless, [null, null, "", ""]],
			["gunner, two aboard", near, {950: "helm"}, useless, [null, null, mend, mend]],
			["gunner, a friend mends", near, {950: "helm", 951: ""}, useless, [null, null, "\nMATE MENDS IT", "\nMATE MENDS IT"]]]:
		if OS.has_environment("END_SHORT"):
			break
		for p in [950, 951]:
			arena.crew.erase(p)
			arena.avatar_pos.erase(p)
		Net.players[951] = "Mate"
		st.f = 1.0
		st.side = case[3]
		arena._put_in_seat(1, ship.ship_id, case[1])
		for p: int in case[2]:
			put.call(p, case[2][p])
			if case[2][p] == "":
				arena.crew[p]["walk"] = ship.ship_id
				for t: Vector3i in ShipInterior.tiles(ship):
					if ShipInterior.walkable(ship, t) and ShipInterior.in_reach(ship, ShipInterior.tile_center(t), part):
						arena.avatar_pos[p] = [ship.ship_id, ShipInterior.tile_center(t), 0.0]
		arena._sync_crew.rpc(arena.crew)
		await _wait(1.5)
		_ctl.near_end = NearEnd.new()
		var shares := [0.85, 0.75, 0.55, 0.25]
		for k in 4:
			_ctl.plates.now = {}
			_ctl.plates.waiting = []
			st.f = shares[k]
			await _wait(1.6)
			var said: String = _ctl.notice_now()
			var want = case[4][k]
			var good: bool = not NearEnd.is_line(said) if want == null else NearEnd.is_line(said) and said.begins_with("REACTOR %d %%" % roundi(shares[k] * 100.0)) and (said.get_slice("\n", 1) if "\n" in said else "") == str(want).trim_prefix("\n")
			print("[end] %s, %d %%: '%s'" % [case[0], roundi(shares[k] * 100.0), said.replace("\n", " / ")])
			if out == "" and case[1] == "helm" and _ctl._split.rings_drawn.any(func(r: Array) -> bool: return r[1] == ship.ship_id and r[2] == part) != (want != null):
				out = "%s, the reactor at %d %%: line '%s', and the ring on the hull does not go with it" % [case[0], roundi(shares[k] * 100.0), said]
			if out == "" and NearEnd.is_line(said) and _ctl._board_plate() == said.ends_with(NearEnd.MENDS):
				out = "%s, the reactor at %d %%: '%s' stands on the %s plate" % [case[0], roundi(shares[k] * 100.0), said, "amber" if _ctl._board_plate() else "white"]
			# Shots that only are counted, or are the pilot's to dodge, leave a gunner's
			# line as it is, its order and its white (QA, 29 Dec).
			if out == "" and k == 2 and case[1] != "helm":
				var plate: bool = _ctl._board_plate()
				_ctl._shot_incoming = true
				await _wait(1.5)
				if _ctl.notice_now() != said or _ctl._board_plate() != plate:
					out = "%s, INCOMING comes: '%s' turns into '%s', on the %s plate" % [case[0], said, _ctl.notice_now(), "amber" if _ctl._board_plate() else "white"]
				if case[0] in ["nearest gunner of three", "gunner, a friend mends"]:
					await _snap("end_incoming_" + case[0].replace(" ", "_").replace(",", ""), true)
				_ctl._shot_incoming = false
				await _wait(0.3)
			if k in [1, 2]:
				await _snap("end_%s_%d" % [case[0].replace(" ", "_").replace(",", ""), roundi(shares[k] * 100.0)], true)
			if out == "" and not good:
				out = "%s, the reactor at %d %%: '%s', it should end with '%s'" % [case[0], roundi(shares[k] * 100.0), said, want]
	for q: Array in [["", false, false], ["INCOMING  2 lasers S   0.4 s\n1 cannon S", true, false], ["INCOMING  1 rocket S   3.1 s\n[A] or [D]  turn away", true, true],
			["INCOMING  1 rocket S   3.1 s\npilot: break sideways", false, false], ["INCOMING  1 cannon M   0.9 s\nturn a shield to it", true, true], ["INCOMING  1 cannon M   0.9 s\nturn a shield to it", false, false],
			["INCOMING RAM   3 s\npilot: break sideways", false, true], ["TURN AWAY   120 m\nSTAR · kills on touch", false, true]]:
		if out == "" and _ctl.orders_seat(q[0], q[1]) != q[2]:
			out = "'%s' counts as an order for %s: %s" % [q[0], "the pilot" if q[1] else "a gunner", not q[2]]
	# The gun's room shot off from the reactor: no order nobody can follow (film, 29 Dec).
	for p in [950, 951]:
		arena.crew.erase(p)
		arena.avatar_pos.erase(p)
	put.call(950, "helm")
	arena._put_in_seat(1, ship.ship_id, other)
	arena._sync_crew.rpc(arena.crew)
	var kept := [ship.hp.duplicate(), ship.ghost.duplicate(), ship.lost.duplicate()]
	var mine: int = ShipInterior.seat_part(ship, other)
	ship.lost.resize(ship.types.size())
	st.f = 0.55
	for i in ship.types.size():
		if i != mine and i != part and not ship.types[i] in Defs.BRAINS and ship.cells_of(i).any(func(c: Vector3i) -> bool: return ShipInterior.NEIGHBOURS.any(func(d: Vector3i) -> bool: return (c + d) in ship.cells_of(mine))):
			ship.hp[i] = 0.0
			ship.ghost[i] = 1
			ship.lost[i] = 1
	await _wait(2.5)
	var no_way: String = _ctl.notice_now()
	var bar_says: String = _ctl._volley_bar.dry_head(ship, [])
	print("[end] shot off: '%s' and '%s'" % [no_way.replace("\n", " / "), bar_says])
	await _snap("end_shot_off", true)
	if out == "" and (not no_way.ends_with("\n" + NearEnd.CUT) or not "no way to the REACTOR" in bar_says):
		out = "the gun is shot off from the reactor, and it reads '%s' and '%s'" % [no_way, bar_says]
	for i in ship.types.size():
		ship.hp[i] = kept[0][i]
		ship.ghost[i] = kept[1][i]
	ship.lost = kept[2]
	await _wait(1.0)
	# On foot the arrow leads to the hurt reactor, not only to a broken one.
	for p in [950, 951]:
		arena.crew.erase(p)
		arena.avatar_pos.erase(p)
	st.f = 0.55
	put.call(950, "helm")   # somebody flies, or the empty cockpit goes first
	arena._put_in_seat(1, ship.ship_id, near)
	arena._sync_crew.rpc(arena.crew)
	await _wait(1.0)
	_press_key(KEY_F, true)
	await _wait(0.1)
	_press_key(KEY_F, false)
	await _wait(2.0)
	var over: Control = _ctl._crew_overlay
	print("[end] on foot: '%s', part %d of %d, line '%s'" % [over.job_said, over.job_part, part, _ctl.notice_now().replace("\n", " / ")])
	await _snap("end_on_foot", true)
	if out == "" and (over.job_part != part or not over.job_said.begins_with("MEND")):
		out = "stood up to mend the reactor, and the arrow says '%s'" % over.job_said
	if out == "" and "\n" in _ctl.notice_now():
		out = "on foot the line still has an order: '%s'" % _ctl.notice_now()
	# A fire in the reactor's own room goes first: it eats what you mend (crew, 29 Dec).
	var burns: Dictionary = ship.fires
	var keep_st: Callable = _hold
	_hold = func() -> void:
		keep_st.call()
		burns[ship.cells[part]] = 0.5
	await _wait(2.0)
	print("[end] on foot, its room burns: '%s'" % over.job_said)
	await _snap("end_on_foot_fire", true)
	if out == "" and not "FIRE" in over.job_said:
		out = "the reactor's own room burns, and the arrow says '%s'" % over.job_said
	_hold = keep_st
	burns.clear()
	await _wait(2.0)
	if out == "" and not over.job_said.begins_with("MEND"):
		out = "the fire is out, and the arrow says '%s'" % over.job_said
	Net.players.erase(951)
	ship.hp[part] = ship.max_hp[part]
	foe.alive = false
	arena.ships.erase(foe.ship_id)
	foe.queue_free()
	await _leave(was)
	return out


## A gas flash is told to who is in a cloud, and to nobody else (vision, 29 Dec).
func _gas_flash() -> String:
	_hold = Callable()
	var ph: Node = arena.galaxy.phenomena
	var s: Dictionary = arena.galaxy.system(int(_me.system))
	var was: Array = s.get("gas", [])
	var out := ""
	for far: float in [9000.0, 0.0]:
		s["gas"] = [[_me.global_position - s.offset + Vector3(far, 0, 0), 600.0]]
		ph._events["%d:gasflash" % s.id] = {"next": arena._time + 3.0, "warned": false}
		_ctl.plates.now = {}
		_ctl.plates.waiting = []
		ph._event(s, "gasflash", arena._time, [500.0, 600.0], 4.0, "GAS FLASH", "A gas cloud is about to flash (%d s): leave the clouds")
		await _wait(0.6)
		var told: bool = "GAS FLASH" in _ctl.notice_now()
		print("[gas] a cloud %d m away: '%s'" % [int(far), _ctl.notice_now()])
		if told != (far == 0.0) and out == "":
			out = "a gas flash, the cloud %d m away, and I read '%s'" % [int(far), _ctl.notice_now()]
	s["gas"] = was
	ph._events.erase("%d:gasflash" % s.id)
	return out


## A tractor lets go (specs/sound-v024-plan.md, 4): aboard the ship it held and the one
## that held; not when it slips, not while another still holds. At nothing: the dry click.
func _let_go() -> String:
	if DisplayServer.get_name() == "headless":
		return "needs a display (xvfb): headless plays no sound, so it would pass whatever the code does"
	var was: int = await _board("Vanguard")
	var ship: Node = _me
	var at: Vector3 = ship.global_position + Vector3(0, 6000, 0)
	var foes := []
	for x in [-1, 1]:
		var o: Node = arena.ships[arena.spawn_ship_at(1 - int(ship.team), "Vanguard", DesignLib.get_design("Vanguard"), at + Vector3(150 * x, 0, -300), 0.0, int(ship.system))]
		o.set_meta("bots_gone", true)
		foes.append(o)
	var on := [false, false, false]   # the two foes' beams on us, ours on the first
	var me_key := "ship:%d" % ship.ship_id
	var rest := [0.0]
	_hold = func() -> void:
		ship.global_position = at
		ship.velocity = Vector3.ZERO
		for k in 2:
			foes[k].global_position = at + Vector3(300 * k - 150, 0, -300)
			foes[k].velocity = Vector3.ZERO
			foes[k].tractor_on = me_key if on[k] else ""
			foes[k].tractor_time = 5.0   # fresh: no hold here is sat out by itself
		ship.tractor_on = "ship:%d" % foes[0].ship_id if on[2] else ""
		ship.tractor_time = 5.0
		if "beam_rest" in ship:
			ship.set("beam_held", 0.0)
			ship.set("beam_free", Defs.game_time() + rest[0])
			ship.set("beam_rest", rest[0])
	await _wait(2.5)
	var bad := []
	var row := func(what: String, steps: Array, right: Array) -> void:
		TractorSound.let_go.clear()
		for st: Array in steps:
			on[st[0]] = st[1]
			await _wait(st[2])
		var got: Array = TractorSound.let_go.duplicate()
		print("[let go] %s: %s" % [what, got])
		if got != right:
			bad.append("%s rang %s, not %s" % [what, got, right])
		TractorSound.let_go.clear()
	await row.call("a beam lets go, half a second later", [[0, true, 2.0], [0, false, 0.5]], [])
	await _wait(2.0)
	await row.call("and 2 s later", [[0, true, 2.0], [0, false, 2.0]], ["held"])
	await row.call("it slips and takes us again", [[0, true, 2.0], [0, false, 0.4], [0, true, 2.0]], [])
	await row.call("one of two lets go", [[1, true, 1.0], [0, false, 2.0]], [])
	await row.call("the second too", [[1, false, 2.0]], ["held"])
	await row.call("ours lets go", [[2, true, 2.0], [2, false, 2.0]], ["holder"])
	if "beam_rest" in ship:   # a whole hold sat out (jump-tractor): no beam takes us now, so at once
		on[0] = true
		await _wait(2.0)
		TractorSound.let_go.clear()
		on[0] = false
		rest[0] = 20.0
		await _wait(0.4)
		print("[let go] after a whole hold, 0.4 s later: %s" % [TractorSound.let_go])
		if TractorSound.let_go != ["held"]:
			bad.append("after a whole hold it rang %s" % [TractorSound.let_go])
		rest[0] = 0.0
	# Pressed at nothing: the click, for the one who pressed.
	ship.target_id = 0
	var gun: int = range(ship.types.size()).filter(func(i): return Defs.MODULES[ship.types[i]].has("weapon"))[0]
	for seat: String in [ControlLinks.gun_seat(ship, gun, ship.control_guns), "helm" if ControlLinks.gun_seat(ship, gun, ship.control_guns) != "helm" else "gun1"]:
		arena._put_in_seat(1, ship.ship_id, seat)
		arena._sync_crew.rpc(arena.crew)
		await _wait(0.5)
		arena.presses_heard.clear()
		ShipSystems._tractor_grab(ship, gun, Vector3.UP, Defs.WEAPONS.tractor, arena)
		await _wait(0.3)
		var mine: bool = seat == ControlLinks.gun_seat(ship, gun, ship.control_guns)
		print("[let go] pressed at nothing, I sit at %s, the tractor is %s: %s" % [seat, "mine" if mine else "another's", arena.presses_heard])
		if arena.presses_heard != ([arena.EMPTY] if mine else []):
			bad.append("a tractor pressed at nothing, at %s: %s" % [seat, arena.presses_heard])
	await _leave(was)
	for o in foes:
		o.global_position += Vector3(0, 30000, 0)
	return "; ".join(bad)


## Many hits on us at once: every one thuds, their sum stays under one ceiling, and an own
## part's break or the hull alarm stays above it. Far launches step back unless meant for us.
func _one_thud() -> String:
	if DisplayServer.get_name() == "headless":
		return "needs a display (xvfb): headless plays no sound, so it would pass whatever the code does"
	var was: int = await _board("Ranger")
	var ship: Node = _me
	await _wait(1.0)
	var bad := ""
	for row: Array in [["one", 1, 0.0], ["nine at once", 9, 0.0], ["nine in a row", 9, 0.05], ["nine and a break", 9, 0.05], ["nine and the hull alarm", 9, 0.05]]:
		HitThuds._live.clear()
		HitThuds._hits.clear()
		var above := 0
		HitThuds._above.clear()
		var top := -90.0
		var over := false
		var softest := 0.0
		for i in row[1]:
			Sfx._hit("hit_hull", ship.global_position, 0.0, 3.0)
			Sfx.thud(-2.0, ship.global_position)
			if not HitThuds._live.is_empty():
				softest = minf(softest, HitThuds._live[-1].volume_db)
			if i == 4 and "break" in row[0]:
				Sfx.part_break("thruster", ship.global_position, 0.0, true)
			if i == 4 and "alarm" in row[0]:
				Sfx._ring_alert("alert_breach", 0.0)
			top = maxf(top, HitThuds.now_db())
			above = maxi(above, HitThuds._above.size())
			over = over or HitThuds.now_db() > HitThuds._ceiling() + 0.1
			if row[2] > 0.0:
				await _wait(row[2])
				over = over or HitThuds.now_db() > HitThuds._ceiling() + 0.1
		print("[one thud] %s: loudest %.1f, softest thud at %.1f, over %s, things above them %d" % [row[0], top, softest, over, above])
		if row[0] == "nine at once":   # two more follow, and nobody takes the voice of the first
			var first: Node = HitThuds._live[0]
			var most := 1
			var kept := true
			for k in 6:
				await _wait(0.05)
				most = maxi(most, HitThuds._live.size())
				kept = kept and (not is_instance_valid(first) or first.volume_db > -6.5)
				over = over or HitThuds.now_db() > HitThuds._ceiling() + 0.1
			print("[one thud] nine at once: %d are heard, the first keeps its level %s" % [most, kept])
			if most != 3 or not kept or HitThuds._waiting != 0:
				bad += "nine at once: %d heard, the first whole %s; " % [most, kept]
		if over or top > HitThuds.CEILING + 0.1:
			bad += "%s: %.1f dB; " % [row[0], top]
		if row[1] == 1 and absf(top + 16.7) > 0.3:
			bad += "one thud alone is %.1f dB; " % top
		if row[0] == "nine in a row" and softest < -14.0:
			bad += "in a row one thud falls to %.1f; " % softest
		if ("and" in row[0]) and above != 1:
			bad += "%s: nothing stays above the thuds; " % row[0]
		await _wait(1.5)
	# A missile leaves far off: for somebody else, for us, from us; and nearby.
	var ear: Vector3 = Ear.at(ship)
	var foe := int(ship.ship_id) + 5000
	var level := func(far: float, target: int, owner: int) -> float:
		Sfx._voices.erase("missile_launch_m")
		arena._spawn_proj_visual(990000 + int(far) + target + owner, "rocket_m", ear + Vector3(far, 0, 0), Vector3(0, 0, 50), target, owner, 1 - int(ship.team), "gun1", -1, int(ship.system))
		return Sfx._voices.missile_launch_m[-1].volume_db
	var near: float = level.call(250.0, foe, foe)
	var got := [level.call(400.0, foe, foe) - near, level.call(400.0, int(ship.ship_id), foe) - near, level.call(400.0, foe, int(ship.ship_id)) - near, level.call(400.0, 0, foe) - near]
	print("[one thud] a launch 400 m off, against one near: for another %.1f, for us %.1f, ours %.1f, for nobody %.1f" % got)
	if absf(got[0] + 3.0) > 0.1 or got.slice(1).any(func(d): return absf(d) > 0.1):
		bad += "far launches: %s" % [got]
	await _leave(was)
	return bad


## A gun, a hit or a blast beside us keeps its voice, however many far ones of the
## same kind follow; and with six near ones a far one is not heard at all.
func _near_voice() -> String:
	if DisplayServer.get_name() == "headless":
		return "needs a display (xvfb): headless plays no sound, so it would pass whatever the code does"
	var was: int = await _board("Ranger")
	await _wait(1.0)
	var bad := ""
	var ear: Vector3 = Ear.at(_me)
	for snd: String in ["cannon_fire_m", "laser_fire_l", "missile_launch_m", "hit_laser", "hit_shield", "explosion_small", "rock_hit"]:
		Sfx._voices.erase(snd)
		var near := Sfx.play(snd, ear + Vector3(40, 0, 0))
		var full: float = near.volume_db
		for k in 12:
			Sfx.play(snd, ear + Vector3(0, 0, 900 + 10 * k))
		await get_tree().process_frame
		await get_tree().process_frame
		var kept: bool = is_instance_valid(near) and is_equal_approx(near.volume_db, full) and Sfx._voices[snd].size() <= Sfx.MAX_VOICES
		Sfx._voices.erase(snd)
		var six := range(Sfx.MAX_VOICES).map(func(k): return Sfx.play(snd, ear + Vector3(40 + k, 0, 0)))
		var levels := six.map(func(p): return p.volume_db)
		var far := Sfx.play(snd, ear + Vector3(0, 0, 1500))
		var close := Sfx.play(snd, ear + Vector3(0, 0, 10))
		await get_tree().process_frame
		await get_tree().process_frame
		var left := range(six.size()).filter(func(k): return is_instance_valid(six[k]) and is_equal_approx(six[k].volume_db, levels[k])).size()
		print("[near voice] %s: the near one of thirteen kept %s; of six near ones %d are left, a far one %.0f dB, a close one heard %s" % [snd, kept, left, far.volume_db, close in Sfx._voices[snd]])
		if not kept or left != Sfx.MAX_VOICES - 1 or far.volume_db > -70.0 or not close in Sfx._voices[snd]:
			bad += "%s: near kept %s, %d of six left, far %.0f; " % [snd, kept, left, far.volume_db]
	# Faint far ones do not push the near one down, equal ones still do.
	for snd: String in ["cannon_fire_m", "missile_launch_m"]:
		Sfx._voices.erase(snd)
		var alone: float = Sfx.play(snd, ear + Vector3(40, 0, 0)).volume_db
		Sfx._voices.erase(snd)
		for k in 4:
			Sfx.play(snd, ear + Vector3(0, 0, 1200))
		var after: float = Sfx.play(snd, ear + Vector3(40, 0, 0)).volume_db
		var second: float = Sfx.play(snd, ear + Vector3(40, 0, 0)).volume_db
		print("[near voice] %s after four far ones: %.1f dB, a second near one %.1f dB" % [snd, after - alone, second - alone])
		if absf(after - alone) > 0.1 or absf(second - alone + 2.5) > 0.1:
			bad += "%s starts %.1f dB softer for far ones, %.1f for a near one; " % [snd, after - alone, second - alone]
	# Hits through our own hull set their level after they start.
	Sfx._voices.erase("hit_hull")
	for k in 8:
		Sfx.play("hit_hull", ear + Vector3(40, 0, 0))
	var ours := Sfx.through_hull("hit_hull", ear + Vector3(0, 0, 900), 3.0, null)
	print("[near voice] a hit through the hull beside eight others: %.1f dB" % ours.volume_db)
	if ours.volume_db < -20.0:
		bad += "a hit on us is not heard; "
	await _leave(was)
	return bad


## Every sound that carries a count makes the ship's own hum step back while it is heard,
## one too far off does not; and the hum has a volume of its own.
func _count_room() -> String:
	if DisplayServer.get_name() == "headless":
		return "needs a display (xvfb): headless plays no sound, so it would pass whatever the code does"
	var was: int = await _board("Ranger")
	await _wait(1.0)
	var own: Node = arena.get_node("OwnShipSound")
	var bad := ""
	var here := Node3D.new()
	_me.add_child(here)
	for snd: String in Sfx.COUNTS:
		if Sfx.stream(snd) == null:
			bad += "no sound %s; " % snd
			continue
		Sfx._counting.clear()
		Sfx._count_ms = -100000
		var p: Node = Sfx.loop(snd, here) if snd.ends_with("_loop") else (Sfx.danger(snd) if float(Sfx.MIX.get(snd, [0.0, 60.0])[1]) == 0.0 else Sfx.play(snd, Ear.at(_me)))
		if p is AudioStreamPlayer3D:
			p.unit_size = maxf(p.unit_size, 10.0)
		await get_tree().process_frame
		if not Sfx.counting():
			bad += "%s makes no room; " % snd
		p.queue_free()
	await get_tree().process_frame
	Sfx._count_ms = -100000
	var far := Sfx.play("jump_tick", Ear.at(_me) + Vector3(0, 0, 60000))
	await get_tree().process_frame
	if Sfx.counting():
		bad += "a jump 60 km off makes room; "
	far.queue_free()
	Sfx._count_ms = -100000
	for k in 60:
		await get_tree().process_frame
	var before: float = own._p.ship_hum_loop.volume_db
	var near := Sfx.danger("mine_tick")
	var under := 0.0
	var least := before
	for k in 20:   # the least of it: sound runs by the wall's clock, a slow guard's game does not
		await get_tree().process_frame
		under = minf(under, own._room)
		least = minf(least, own._p.ship_hum_loop.volume_db)
	if under > -6.0 or least > before - 3.0:
		bad += "the hum goes from %.1f to %.1f only; " % [before, least]
	# A second count four seconds after the first: down once, not down, up and down again.
	if is_instance_valid(near):
		near.stop()
	Sfx._counting.clear()
	Sfx._count_ms = Time.get_ticks_msec() - 4000
	var most := -100.0
	for k in 10:
		await get_tree().process_frame
		if Time.get_ticks_msec() - Sfx._count_ms < 4900:
			most = maxf(most, own._room)
	if most > -6.0:
		bad += "between two counts the hum comes back to %.1f; " % most
	Sfx._count_ms = -100000
	await _wait(3.0)
	if own._room < -0.5:
		bad += "after the last count the hum stays at %.1f; " % own._room
	if own._p.ship_hum_loop.bus != Sfx.cat_bus("hum", Sfx.BUS_IN) or AudioServer.get_bus_index(own._p.ship_hum_loop.bus) < 0:
		bad += "the hum has no volume of its own; "
	print("[count room] %d counts, the hum %.1f dB, during a tick %.1f, room %.1f" % [Sfx.COUNTS.size(), before, least, under])
	if is_instance_valid(near):
		near.queue_free()
	here.queue_free()
	await _leave(was)
	return bad


## The dock has you: one clack as you come in, none when you begin there. Of many crates at
## most six are heard, the last one always, the conveyor steps back meanwhile. A part paid
## is one sound, a whole ship ends in the hatch, and the bell of a ship comes after it.
func _dock_reward() -> String:
	if DisplayServer.get_name() == "headless":
		return "needs a display (xvfb): headless plays no sound, so it would pass whatever the code does"
	var bad := ""
	var e: Node = arena.economy
	var base: Node = e.yard_of(int(_me.team))
	var home: Vector3 = _me.global_position
	var sys: int = _me.system
	var rang := func(n: String) -> int: return Sfx._voices.get(n, []).size()
	_me.system = base.system
	var out: Vector3 = base.global_position + Vector3(0, base.radius + 900.0, 0)
	var dock: Vector3 = base.global_position + Vector3(0, base.radius + 60.0, 0)
	var got := []
	for spot: Vector3 in [out, dock, out, dock]:   # in, out and in again at once: one clack
		Sfx._voices.erase("dock_has")
		for k in 30:
			_me.global_position = spot
			_me.velocity = Vector3.ZERO
			await _wait(0.1)
		got.append(rang.call("dock_has"))
	print("[dock reward] clacks out, in, out, in: ", got)
	if got != [0, 1, 0, 0]:
		bad += "clacks out, in, out, in %s; " % [got]
	Sfx._voices.erase("dock_has")
	DockSound._has_t = -100.0
	for k in 50:   # flies past at 60 m/s, in reach for 3 s
		_me.global_position = dock if k >= 10 and k < 40 else out
		_me.velocity = Vector3(60, 0, 0)
		await _wait(0.1)
	if rang.call("dock_has") != 0:
		bad += "a clack for a ship that only flies past; "
	for v: float in [20.0, 3.0]:   # caught by the dock: once it lies there, not on the way in
		for k in 12:
			_me.global_position = dock
			_me.velocity = Vector3(v, 0, 0)
			await _wait(0.1)
		print("[dock reward] in reach at %.0f m/s: %d clacks" % [v, rang.call("dock_has")])
		if rang.call("dock_has") != (1 if v < 4.0 else 0):
			bad += "in reach at %.0f m/s: %d clacks; " % [v, rang.call("dock_has")]
	Sfx._voices.erase("dock_has")
	DockSound._ship = 0   # as if you came aboard here
	for k in 20:
		_me.global_position = dock
		await _wait(0.1)
	if rang.call("dock_has") != 0:
		bad += "a clack for a ship that lay there already; "
	DockSound._crates = 0
	var heard := 0
	var least := 0.0
	for k in 14:
		if DockSound.crate(arena, _me, base, base.global_position, k == 13):
			heard += 1
		await _wait(0.4)
		least = minf(least, DockSound._room)
	print("[dock reward] of 14 crates %d heard, the conveyor %.1f dB" % [heard, least])
	if heard != 6 or least > -5.9:
		bad += "of 14 crates %d heard, conveyor %.1f dB; " % [heard, least]
	if DockSound.crate(arena, null, base, base.global_position, true):
		bad += "a crate of somebody else is heard aboard your ship; "
	await _wait(3.0)
	if DockSound._room < -0.1:
		bad += "the conveyor stays down; "
	for n in ["ui:part_paid", "ui:ship_paid"]:
		Sfx._voices.erase(n)
	Sfx.news_rung.erase("ship_ready")
	DockSound.paid(arena, 4, 0.6, true)
	arena._ship_ready_heard()
	var seen := {}   # a part's sound is over before the sweep is: count each as it comes
	var early := 0
	for k in 18:
		await _wait(0.05)
		for n in ["ui:part_paid", "ui:ship_paid"]:
			for p in Sfx._voices.get(n, []):
				if is_instance_valid(p):
					seen.get_or_add(n, {})[p.get_instance_id()] = true
		if k == 10:
			early = int(Sfx.news_rung.get("ship_ready", 0))
	var row := [seen.get("ui:part_paid", {}).size(), seen.get("ui:ship_paid", {}).size(), early]
	for k in 60:
		await _wait(0.1)
		if int(Sfx.news_rung.get("ship_ready", 0)) > 0:
			break
	row.append(int(Sfx.news_rung.get("ship_ready", 0)))
	print("[dock reward] parts, hatch, bell too early, bell: ", row)
	if row != [4, 1, 0, 1]:
		bad += "parts, hatch, bell too early, bell: %s; " % [row]
	_me.system = sys
	_me.global_position = home
	return bad


## A laser on one rock for minutes: it sinks twice, is news again at the next rock, and is
## gone the moment the hold is full.
func _long_rock() -> String:
	if DisplayServer.get_name() == "headless":
		return "needs a display (xvfb): headless plays no sound, so it would pass whatever the code does"
	var was: int = await _board("Prospector")
	await _wait(1.0)
	WorkSound._full = false
	var i: int = _me.types.find("mining")
	var now := 1000.0
	var got := []
	#             rock, s at it
	for row: Array in [[7, 4.0], [7, 12.0], [7, 20.0], [8, 3.0], [7, 3.0], [8, 12.0]]:
		for k in int(row[1] * 10.0):
			now += 0.1
			WorkSound._laser(arena, [_me.ship_id, i, "rock", row[0]], now)
		got.append(roundi(WorkSound._lasers["%d/%d" % [_me.ship_id, i]].p.volume_db))
	var from: int = got[0]
	got = got.map(func(v): return v - from)
	WorkSound._full = true
	WorkSound._lasers.clear()
	WorkSound._laser(arena, [_me.ship_id, i, "rock", 8], now + 0.1)
	var left := WorkSound._lasers.size()
	WorkSound._full = false
	WorkSound._worked.clear()
	print("[long rock] after 4, 16, 36 s, a new rock, back at once, 18 s on: %s; lasers with a full hold: %d" % [got, left])
	await _leave(was)
	return "" if got.slice(0, 4) == [0, -10, -14, 0] and got[4] > -4 and got[5] == -10 and left == 0 else "levels %s, lasers with a full hold %d" % [got, left]


## An Outpost's command deck falls: what goes off for it is heard at a gun, once, and not before.
func _deck_falls() -> String:
	if DisplayServer.get_name() == "headless":
		return "needs a display (xvfb): headless plays no sound, so it would pass whatever the code does"
	var was: int = _me.ship_id
	var own: Node = arena.match_rules.home_base(int(_me.team))
	var deck: int = own.types.find("command")
	arena._put_in_seat(1, own.ship_id, "gun1")
	arena._sync_crew.rpc(arena.crew)
	await _wait(4.0)
	var on: Callable = func() -> int: return range(own.types.size()).filter(func(i): return own.is_online(i) and own.hp[i] > 0.0).size()
	Sfx._voices.erase("power_off")
	var ran: int = on.call()
	own.set_module_hp.rpc(deck, 0.0)
	await _wait(Defs.CP_HOLD_SECONDS - 3.0)
	var early: int = Sfx._voices.get("power_off", []).size()
	await _wait(5.0)
	var rang: int = Sfx._voices.get("power_off", []).size()
	print("[deck] %d parts ran, now %d; the winding down rang %d times before, %d after" % [ran, on.call(), early, rang])
	var boarder: bool = true
	arena.crew[1].team = 1 - int(own.team)
	boarder = SelfSound._deck_lost(arena, own)
	arena.crew[1].team = own.team
	own.set_module_hp.rpc(deck, own.max_hp[deck])
	arena._put_in_seat(1, was, "helm")
	arena._sync_crew.rpc(arena.crew)
	if on.call() >= ran:
		return "nothing went off as the command deck fell: nothing was tested"
	return "" if early == 0 and rang == 1 and not boarder else "the command deck falls: rang %d times too early, %d in all, a boarder is told %s" % [early, rang, boarder]


## A roof gun has a hard shell again: once, with the first after none, at that seat alone.
func _shell_back() -> String:
	if DisplayServer.get_name() == "headless":
		return "needs a display (xvfb): headless plays no sound, so it would pass whatever the code does"
	var was: int = _me.ship_id
	var own: Node = arena.match_rules.home_base(int(_me.team))
	var guns: Array = range(own.types.size()).filter(func(i): return BattleStations.is_roof(own, i))
	BattleStations.on(own, arena)
	var bad := []
	for row: Array in [[own.seat_of[guns[0]], 1], ["gun1", 0]]:
		var st: Dictionary = own.get_meta("battle")
		st["shot"] = {}
		st.shells = {}
		for i in guns:
			st.shells[i] = 0.0
			st.shot[i] = Defs.game_time() + 1000.0   # it has just fired: nothing comes back by itself
		arena._put_in_seat(1, own.ship_id, row[0])
		arena._sync_crew.rpc(arena.crew)
		await _wait(1.5)
		ShellSound.home = 0
		var rang := []
		for n: int in [0, 1, 2, 3]:
			for i in guns:
				st.shells[i] = float(n)
			await _wait(0.4)
			rang.append(ShellSound.home)
		print("[shells] at %s, 0, 1, 2, 3 shells in each gun: rang %s" % [row[0], rang])
		if rang != [0, row[1], row[1], row[1]]:
			bad.append("at %s the shell that is back rang %s" % [row[0], rang])
		st.shells = {}
		st["shot"] = {}
	arena._put_in_seat(1, was, "helm")
	arena._sync_crew.rpc(arena.crew)
	return "; ".join(bad)


## A ship is changed at the dock: its old rooms are lifted off once, nothing at all if none
## go; the last stroke ends it; the bell only for its owner in the same system out of earshot.
func _yard_lifts() -> String:
	if DisplayServer.get_name() == "headless":
		return "needs a display (xvfb): headless plays no sound, so it would pass whatever the code does"
	var was: int = _me.ship_id
	var e: Node = arena.economy
	var base: Node = e.yard_of(int(_me.team))
	var id: int = arena.spawn_design(int(_me.team), "Ranger", base.global_position + Vector3(0, base.radius + 40.0, 0), 0.0, 0, {}, e.sys_of(base))
	arena.request_seat.rpc_id(1, id, "helm")
	await _wait(6.0)
	var bad := []
	for n in [1, 2]:
		e.set_materials(base, {"ferrite": 900.0, "volatiles": 200.0})
		Sfx._voices.erase("yard_lift")
		Sfx._voices.erase("yard_done")
		Sfx.news_rung.erase("ship_ready")
		var goes: int = RefitYard.diff(arena.ships[id], GrowSteps.drawing(n)).goes.size()
		var why := RefitYard.order(e, 1, id, GrowSteps.drawing(n))
		if why != "":
			bad.append("refused: " + why)
			break
		for k in 900:
			await _wait(0.1)
			if RefitYard.job_of(e, id) == null:
				break
		await _wait(1.5)
		var got := [Sfx._voices.get("yard_lift", []).size(), Sfx._voices.get("yard_done", []).size(), int(Sfx.news_rung.get("ship_ready", 0))]
		print("[yard] %s, %d old rooms go: lifted off, last stroke, bell: %s" % [GrowSteps.ADDS[n - 1][0], goes, got])
		if got != [1 if goes > 0 else 0, 1, 0]:
			bad.append("%s, %d rooms go, aboard: %s" % [GrowSteps.ADDS[n - 1][0], goes, got])
	var s: Node = arena.ships[id]
	arena._put_in_seat(1, was, "helm")
	arena._sync_crew.rpc(arena.crew)
	var me: Node = arena.ships[was]
	var home: Vector3 = me.global_position
	var sys: int = me.system
	for row: Array in [["beside the yard", 60.0, int(base.system), 0], ["2 km away", 2000.0, int(base.system), 1], ["in another system", 2000.0, int(base.system) + 1, 0]]:
		me.system = row[2]
		me.global_position = base.global_position + Vector3(0, base.radius + row[1], 0)
		Sfx.news_rung.erase("ship_ready")
		RefitYard._bell(e, {"peer": 1}, s, base)
		var rang := int(Sfx.news_rung.get("ship_ready", 0))
		print("[yard] done while I am %s: the bell rings %d times" % [row[0], rang])
		if rang != row[3]:
			bad.append("the bell %s: %d" % [row[0], rang])
	me.system = sys
	me.global_position = home
	# A planned room built by hand is heard as a mend is, on foot aboard; the yard's is not.
	e.set_materials(base, {"ferrite": 900.0, "volatiles": 200.0})
	var part: int = range(s.types.size()).filter(func(i): return Defs.family(s.types[i]) in ["shield", "medbay", "oxygen", "reactor", "thruster"])[0]
	_hold = func() -> void:   # away from the dock, which would build it itself
		s.global_position = base.global_position + Vector3(0, base.radius + 3000.0, 0)
		s.velocity = Vector3.ZERO
	for by: String in ["the yard", "hand"]:
		e._rebuild_paid[Vector2i(id, part)] = true
		s.set_module_hp.rpc(part, 0.0)
		s.ghost[part] = 1
		arena._put_on_foot(1, id, ShipInterior.tile_center(ShipInterior.nearest_walkable(s, ShipInterior.tile_of(s.cell_pos(part)))))
		arena._sync_crew.rpc(arena.crew)
		await _wait(1.0)
		Sfx._voices.erase("works_again")
		var held := 0.0
		if by == "hand":
			while s.hp[part] < s.max_hp[part] and held < 60.0:
				arena.work(id, part, 0.1)
				held += 0.1
				await _wait(0.1)
		else:
			s.set_module_hp.rpc(part, s.max_hp[part])
		await _wait(0.3)
		var hand: int = Sfx._voices.get("works_again", []).size()
		print("[yard] a planned %s built by %s, R held %.1f s, %d of %d: heard %d times" % [s.types[part], by, held, int(s.hp[part]), int(s.max_hp[part]), hand])
		if hand != int(by == "hand") or s.hp[part] < s.max_hp[part]:
			bad.append("a planned room built by %s rang %d times" % [by, hand])
	_hold = Callable()
	arena._put_in_seat(1, was, "helm")
	arena._sync_crew.rpc(arena.crew)
	return "; ".join(bad)


## What had no sound up to v0.21 (specs/sound-count-v022.md): an enemy left as a wreck,
## TURN AWAY, a jump into a lone black hole, refused presses at the helm, a lost lock.
func _unheard() -> String:
	if DisplayServer.get_name() == "headless":
		return "needs a display (xvfb): headless plays no sound, so it would pass whatever the code does"
	var bad := []
	var rang := func(cue: String) -> int:   # players of it since they were last forgotten
		return Sfx._voices.get(cue, []).size()
	var clear := func() -> void:
		await _wait(0.5)
		for q in ["wreck_down", "ui:build_invalid", "ui:lock_off", "ui:dry_click"]:
			Sfx._voices.erase(q)
		Sfx._alert_ms.clear()
		arena.presses_heard.clear()
	var want := func(what: String, got: Variant, right: Variant) -> void:
		print("[unheard] %s: %s" % [what, got])
		if got != right:
			bad.append("%s: %s, not %s" % [what, got, right])
	var home: Vector3 = _me.global_position
	var at: Vector3 = home + Vector3(0, 2500, 0)
	var stand := [at]   # a lambda keeps its own copy of a plain value
	_hold = func() -> void:
		_me.velocity = Vector3.ZERO
		_me.global_position = stand[0]
	# A beaten enemy, far off, near; and a friend's ship, which has its bell.
	for row: Array in [["enemy 300 m off", 1 - int(_me.team), 300.0, 1], ["enemy 4 km off", 1 - int(_me.team), 4000.0, 0], ["friend 300 m off", int(_me.team), 300.0, 0]]:
		await clear.call()
		var id: int = arena.spawn_ship_at(row[1], "Ranger", DesignLib.get_design("Ranger"), at + Vector3(0, 0, -row[2]), 0.0, int(_me.system))
		await _wait(0.4)
		var o: Node = arena.ships[id]
		Hulk.start(arena, o)
		arena._wreck_fx.rpc(id)
		await _wait(0.8)
		want.call("wreck of an " + row[0] if row[3] == 1 else "wreck, " + row[0], rang.call("wreck_down"), row[3])
		if row[3] == 1:
			var p: AudioStreamPlayer3D = Sfx._voices["wreck_down"][0]
			print("[unheard] at %d m its level is %.1f dB, at most %.1f" % [int(row[2]), p.volume_db - 20.0 * log(float(row[2]) / p.unit_size) / log(10.0), p.max_db])
		arena.remove_ship(id) if arena.has_method("remove_ship") else o.set("visible", false)
	# Refused at the helm.
	await clear.call()
	_me.target_id = 0
	at += Vector3(0, 9000, 0)   # nobody in sight up there
	stand[0] = at
	_ctl._lock_on = false
	await _wait(1.0)
	_ctl._pilot_toggle_lock()
	var none: bool = _ctl._no_lock != "" and not _ctl._lock_on
	want.call("lock with nobody there", [none, rang.call("ui:build_invalid")], [true, 1])
	await clear.call()
	_ctl._jump_presses += 1
	await _wait(0.5)
	want.call("jump away from a gate", arena.presses_heard.duplicate(), [arena.NO])
	# The lock goes by itself; letting go is silent.
	for own in [true, false]:
		await clear.call()
		var foe: Node = await _foe("Ranger", at + Vector3(0, 0, -400))
		_ctl._call("lock_target", [_me.ship_id, foe.ship_id])
		_me.target_id = foe.ship_id
		_ctl._lock_on = true
		await _wait(0.5)
		var was_on: bool = _ctl._lock_on
		if own:
			_ctl._pilot_toggle_lock()
		else:
			arena.galaxy.place(foe, (int(_me.system) + 1) % arena.galaxy.data.systems.size(), Vector3(0, 30000, 0) + arena.galaxy.system((int(_me.system) + 1) % arena.galaxy.data.systems.size()).offset)
		await _wait(0.8)
		want.call("lock let go" if own else "lock lost", [was_on, rang.call("ui:lock_off")], [true, 0 if own else 1])
	# A jump with no way back: at the first and the last of its three lines.
	await clear.call()
	var g: Node = arena.galaxy
	var to := (int(_me.system) + 1) % int(g.data.systems.size())
	var kind: String = g.data.systems[to].type
	g.data.systems[to].type = "lone_bh"
	var j := {"to": to, "warned": 0, "total": 10.0, "t": 10.0}
	var heard := []
	for left: float in [9.8, 4.9, 2.9]:
		j.t = left
		g._lone_hole_warnings(_me, j)
		heard.append(arena.presses_heard.size())
	g.data.systems[to].type = kind
	want.call("a jump into a lone hole", [heard, arena.presses_heard.all(func(q: int) -> bool: return q == arena.LOST)], [[1, 1, 2], true])
	# Down to a world: once when it turns red, again only after it was clear.
	await clear.call()
	var w: Control = _ctl._body_warn
	var sy: Dictionary = g.system(int(_me.system))
	if sy.planets.is_empty():
		bad.append("no world here to fly at")
	else:
		var c: Vector3 = sy.offset + sy.planets[0][0]
		var r := float(sy.planets[0][1])
		var said := []
		var before: int = w.rings
		for h: float in [9000.0, 150.0, 0.5 * (w.DANGER_M + w.CAUTION_M), 150.0, 20000.0, 150.0]:   # third: orange, not yet clear
			stand[0] = c + Vector3.UP * (r + h)
			g.place(_me, int(_me.system), stand[0])
			await _wait(1.2)
			said.append([int(h), int(w._w.get("level", -1)), w.rings - before])
		print("[unheard] over a world: ", said)
		if said.map(func(q: Array) -> int: return q[2]) != [0, 1, 1, 1, 1, 2]:
			bad.append("TURN AWAY over a world: %s" % [said])
	g.place(_me, int(_me.system), home)   # the next part starts from here
	# Your system's star turns to strange matter: once, and not for a system you are not in.
	stand[0] = home
	var ph: Node = g.phenomena
	var turns := []
	for sys: int in [to, int(_me.system)]:
		Sfx._voices.erase("sp_star_turns")
		Sfx._voices.erase("sp_star_begins")
		ph.seed_system(sys, -1)
		await _wait(1.0)
		turns.append(rang.call("sp_star_begins"))
		ph.seeds[sys].at = ph.clock() - float(ph.seeds[sys].dur) * 0.6 + 1.0   # it turns in a second
		await _wait(0.6)
		var early: int = rang.call("sp_star_turns")
		await _wait(2.5)
		turns.append([early, rang.call("sp_star_turns"), ph._star_told.has(sys)])
		await _wait(3.0)
		turns.append(rang.call("sp_star_turns"))
		ph.seeds.erase(sys)
	want.call("a star turns: elsewhere, here", turns, [0, [0, 0, true], 0, 1, [0, 1, true], 1])
	_hold = Callable()
	return "; ".join(bad)


## A sleeping star wakes: the hum of its count only near it, the swell of its flare once
## and all over its system, nothing for who is elsewhere or comes later (vision, 29 Dec).
func _star_wakes() -> String:
	if DisplayServer.get_name() == "headless":
		return "needs a display (xvfb): headless plays no sound"
	var g: Node = arena.galaxy
	var ph: Node = g.phenomena
	var home: Vector3 = _me.global_position
	var stand := [home]
	_hold = func() -> void:
		_me.velocity = Vector3.ZERO
		_me.global_position = stand[0]
	var bad := ""
	var here := int(_me.system)
	var there: int = g.data.systems.filter(func(x: Dictionary) -> bool: return int(x.id) != here)[0].id
	#            who                           its system, m from it, the flare in s, hum, swell, hum still on
	for row: Array in [["near it", here, 2000.0, WakeStar.COUNT, 1, 1], ["8 km off", here, 8000.0, 8.0, 0, 1], ["in another system", there, 2000.0, 8.0, 0, 0],
			["who comes 3 s after the flare", here, 2000.0, -3.0, 0, 0], ["who comes 10 s before it", here, 2000.0, 10.0, 1, 1]]:
		var s: Dictionary = g.system(row[1])
		var had = s.get("wake")
		var at: Vector3 = home - g.system(here).offset + Vector3(0, 0, -float(row[2]))
		for q in ["sp_wake_count", "sp_wake_swell"]:
			Sfx._voices.erase(q)
		s["wake"] = [{"at": at, "t0": ph.clock() + float(row[3]), "hurt": 0.0, "hit_t": -100.0, "told": ph.clock() + float(row[3])}]
		s.wake[0].told = s.wake[0].t0   # the guard's own: no shields taken, no news
		var from := -1.0   # read at once: sound runs by the wall's clock, a slow guard's game does not
		for k in 20:
			await get_tree().process_frame
			var hum: Array = Sfx._voices.get("sp_wake_count", [])
			if from < 0.0 and not hum.is_empty() and is_instance_valid(hum[0]) and hum[0].get_playback_position() > 0.0:
				from = hum[0].get_playback_position()
		if Sfx.counting() != (row[4] == 1):   # the ship's own hum makes room for it
			bad += "%s: our own hum steps back %s; " % [row[0], Sfx.counting()]
		await _wait(maxf(0.0, float(row[3])) + 3.0)
		var got := [Sfx._voices.get("sp_wake_count", []).size(), Sfx._voices.get("sp_wake_swell", []).size()]
		print("[star wakes] %s: hum and swell %s, the hum at %.1f s of it" % [row[0], got, from])
		if got != [row[4], row[5]] or from >= 0.0 and absf(from - (WakeStar.COUNT - float(row[3]))) > 0.6:
			bad += "%s: %s, the hum at %.1f; " % [row[0], got, from]
		if had == null:
			s.erase("wake")
		else:
			s["wake"] = had
		await _wait(6.0)
	# Who flies off during the count: the hum goes, the swell is still heard.
	Sfx._voices.erase("sp_wake_count")
	Sfx._voices.erase("sp_wake_swell")
	var sy: Dictionary = g.system(here)
	var t0: float = ph.clock() + WakeStar.COUNT
	sy["wake"] = [{"at": home - sy.offset + Vector3(0, 0, -4000), "t0": t0, "told": t0, "hurt": 0.0, "hit_t": -100.0}]
	await _wait(0.5)
	stand[0] = home + Vector3(0, 0, 3000)
	var left_db := 0.0
	for k in 32:
		await get_tree().process_frame
		for p in Sfx._voices.get("sp_wake_count", []):
			if is_instance_valid(p):
				left_db = minf(left_db, p.volume_db)
	await _wait(WakeStar.COUNT - 2.0 + 0.5)
	print("[star wakes] flown off: the hum at %.0f dB, swell %d" % [left_db, Sfx._voices.get("sp_wake_swell", []).size()])
	if left_db > -50.0 or Sfx._voices.get("sp_wake_swell", []).size() != 1:
		bad += "flown off: the hum still at %.0f dB, swells %d" % [left_db, Sfx._voices.get("sp_wake_swell", []).size()]
	sy.erase("wake")
	stand[0] = home
	await _wait(0.3)
	if Sfx.counting():
		bad += "our own hum never comes back; "
	_hold = Callable()
	return bad


## What must not ring: a star's eruption that let go before you came, and the alarm
## for low energy at a gun when only the pilot has left (v0.21 had both).
func _not_yours() -> String:
	if DisplayServer.get_name() == "headless":
		return "needs a display (xvfb): headless plays no sound, so it would pass whatever the code does"
	var sy: Dictionary = arena.galaxy.system(int(_me.system))
	var others := get_tree().root.find_children("*", "StarActivity", true, false)
	for o in others:
		o.set_process(false)
	var clock: Callable = StarActivity.clock_fn
	var at := [1.0e9, 0.0]   # [when one loop of ours has just let go, how long it lives]
	for k in 4000:
		var hit: Array = Phenomena.prominences(sy, k * 0.5).filter(func(l): return int(l.fate) != 0 and float(l.p) > 0.45 and float(l.p) < 0.55)
		if hit.size() > 0:
			at = [float(hit[0].t0) + 0.45 * float(hit[0].dur), float(hit[0].dur)]
			break
	if at[1] == 0.0:
		return "no star here that erupts"
	var t := [at[0] + 0.02 * at[1]]
	StarActivity.clock_fn = func() -> float: return t[0]
	var star := StarActivity.make_for(sy, 0, Color.WHITE)
	add_child(star)
	var n0 := StarActivity.rung
	await _wait(0.3)
	var late := StarActivity.rung - n0
	t[0] = at[0] - 0.005 * at[1]
	await _wait(0.3)
	n0 = StarActivity.rung
	t[0] = at[0] + 0.005 * at[1]
	await _wait(0.3)
	var there := StarActivity.rung - n0
	star.queue_free()
	StarActivity.clock_fn = clock
	for o in others:
		o.set_process(true)
	print("[not yours] an eruption that is over rings %d times, one that lets go %d times" % [late, there])
	if late != 0 or there < 1:
		return "a star's eruption: over before you came %d, while you are there %d" % [late, there]
	# At a gun while the pilot leaves the helm: what needs a pilot goes off, and that is no lack of energy.
	var home: Vector3 = _me.global_position
	var van: Node = arena.ships[arena.spawn_ship_at(int(_me.team), "Vanguard", DesignLib.get_design("Vanguard"), home + Vector3(0, 900, 0), 0.0, int(_me.system))]
	arena._put_in_seat(1, van.ship_id, "gun1")
	arena.crew[901] = {"team": _me.team, "ship": van.ship_id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	arena._sync_crew.rpc(arena.crew)
	await _wait(3.0)
	Sfx._alert_ms.clear()
	var ran: int = arena._alert_state.ran.size()
	arena.crew.erase(901)
	arena._sync_crew.rpc(arena.crew)
	await _wait(Defs.CP_HOLD_SECONDS + 3.0)
	var off: bool = arena._alert_state.ran.size() < ran
	var alarm := Sfx._alert_ms.has("low_energy")
	# With a pilot: silent for a gun just built that takes the points of another, and for P;
	# four of the crew gone and something dark for it: the alarm.
	for p in [901, 902, 903, 904, 905]:
		arena.crew[p] = {"team": _me.team, "ship": van.ship_id if p == 901 else 0, "seat": "helm" if p == 901 else "", "walk": 0 if p == 901 else van.ship_id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	for p in [902, 903, 904, 905]:
		arena.avatar_pos[p] = [van.ship_id, ShipInterior.tile_center(ShipInterior.seat_tile(van, "helm")), 0.0]
	arena._sync_crew.rpc(arena.crew)
	var gun: int = range(van.types.size()).filter(func(i): return Defs.MODULES[van.types[i]].has("weapon"))[0]
	var rows := []
	var shown := func(what: String, right: bool, act: Callable) -> void:
		await _wait(2.0)
		var had: Dictionary = arena._alert_state.ran
		Sfx._alert_ms.clear()
		act.call()
		await _wait(1.5)
		var lost: bool = had.keys().any(func(i): return van.hp[i] > 0.0 and not arena._alert_state.ran.has(i))
		rows.append([what, "goes dark %s" % lost, "rings %s" % Sfx._alert_ms.has("low_energy"), Sfx._alert_ms.has("low_energy") == right])
		print("[not yours] ", rows[-1])
	await shown.call("four of the crew are gone", true, func() -> void:
		for p in [902, 903, 904, 905]:
			arena.crew.erase(p)
			arena.avatar_pos.erase(p)
		arena._sync_crew.rpc(arena.crew))
	# Now they are short, so that both of these take from another.
	van.hp[gun] = 0.0
	await shown.call("a gun is built", false, func() -> void: van.hp[gun] = van.max_hp[gun])
	for k in Defs.CP_MODES.size():
		await shown.call("P is pressed", false, func() -> void: van.cp_mode = (van.cp_mode + 1) % Defs.CP_MODES.size())
	if not rows.slice(1).any(func(x): return x[1] == "goes dark true"):
		return "neither a new gun nor P took anything from another part: this proves nothing"
	arena.crew.erase(901)
	if rows.any(func(x): return not x[3]):
		return "low energy: %s" % [rows.filter(func(x): return not x[3])]
	arena._put_in_seat(1, _me.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	await _wait(0.5)
	print("[not yours] at a gun, the pilot leaves: systems go off %s, low energy rings %s" % [off, alarm])
	return "" if off and not alarm else "at a gun, the pilot leaves: systems go off %s, low energy rings %s" % [off, alarm]


## A Core loose in space, a Core its owners have back, a crewmate who dies at their
## seat (vision, 29 Dec): each rings once, right for the side you are on.
func _core_and_seat() -> String:
	if DisplayServer.get_name() == "headless":
		return "needs a display (xvfb): headless plays no sound, so it would pass whatever the code does"
	var bad := []
	var want := func(what: String, got: Variant, right: Variant) -> void:
		print("[core and seat] %s: %s" % [what, got])
		if got != right:
			bad.append("%s: %s, not %s" % [what, got, right])
	var rules: Node = arena.match_rules
	var mine := int(_me.team)
	var home: Vector3 = _me.global_position
	_hold = func() -> void:
		_me.velocity = Vector3.ZERO
		_me.global_position = home
	var spot := home
	for t: int in [mine, 1 - mine]:
		var c: Dictionary = rules.cores[t]
		var was := c.duplicate()
		var own := t == mine
		for how: String in ["out of a vault", "from a thief", "never taken"]:
			spot += Vector3(0, 3000, 0)   # clear of the ship that took the last one
			var held := how == "out of a vault"
			await _wait(2.5)   # the news before is over
			Sfx.news_rung.clear()
			rules._taker.erase(t)
			if how == "from a thief":
				rules._taker[t] = 1 - t
			c.merge({"state": "captured" if held else "carried", "holder": 1 - t if held else -1, "countdown": 200.0}, true)
			rules._drop_core(t, spot, "guard")
			c.sys = int(_me.system)
			await _wait(1.5)
			want.call("%s Core falls loose" % ("our" if own else "their"), Sfx.news_rung.duplicate(), {"core_loose_bad" if own else "core_loose_good": 1})
			Sfx.news_rung.clear()
			var ship: Node = _me
			if not own:
				ship = await _foe("Ranger", spot)
				ship.set_meta("tutorial_safe", true)
			c.pos = ship.global_position
			await _wait(2.5)
			want.call("its owners have it back, " + how, [c.state, Sfx.news_rung.duplicate()],
					["carried", {"core_taken_good" if own else "core_taken_good" if how == "never taken" else "core_taken_bad": 1}])
		rules._taker.erase(t)
		c.clear()
		c.merge(was)
	# A Vanguard's pilot dies while I sit at its gun, stand as a boarder beside them, or in another room.
	var van: Node = arena.ships[arena.spawn_ship_at(mine, "Vanguard", DesignLib.get_design("Vanguard"), home + Vector3(0, 900, 0), 0.0, int(_me.system))]
	var helm := ShipInterior.tile_center(ShipInterior.seat_tile(van, "helm"))
	var room: Vector3i = ShipInterior.tile_of(helm)
	var away: Array = ShipInterior.tiles(van).keys().filter(func(q: Vector3i) -> bool: return ShipInterior.walkable(van, q) and not Hazards.same_room(van, q, room) and ShipInterior.tile_center(q).distance_to(helm) < 12.0)
	if away.is_empty():
		bad.append("no other room near the helm")
		away = [room]
	for row: Array in [["friend at a gun", mine, "", "", 1], ["boarder in that room", 1 - mine, "", helm, 1], ["boarder in another room", 1 - mine, "", ShipInterior.tile_center(away[0]), 0],
			["they left the match", mine, "left", "", 0]]:
		arena._put_in_seat(1, van.ship_id, "gun1")
		arena.crew[1].team = row[1]
		if row[3] is Vector3:
			arena.set_meta("snd_ear", row[3])
		arena.crew[901] = {"team": mine, "ship": van.ship_id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
		Sfx._voices.erase("crew_fall")
		arena._kill(901, row[2])
		await _wait(0.4)
		want.call("the pilot dies, " + row[0], Sfx._voices.get("crew_fall", []).size(), row[4])
		arena.remove_meta("snd_ear")
		arena.crew.erase(901)
		arena.crew[1].team = mine
		await _wait(1.2)
	# Crewmates and bot boarders are people, softer than a player; a watch drone is a machine (G, 29 Dec).
	arena._put_on_foot(1, van.ship_id, ShipInterior.tile_center(ShipInterior.nearest_walkable(van, ShipInterior.seat_tile(van, "helm"))))
	arena._sync_crew.rpc(arena.crew)
	await _wait(0.5)
	var here: Vector3 = arena._ear_in(van)
	var loud := {}
	for row: Array in [["a player falls", func() -> void: arena._floor_heard("crew_fall", van.ship_id, here), "crew_fall", "drone_break"],
			["a crewmate falls at a station", func() -> void: arena.hurt_drone(van, "helm", 999.0), "crew_fall", "drone_break"],
			["a crewmate falls on their feet", func() -> void: arena.bay_drone_gone.rpc(van.ship_id, here, true), "crew_fall", "drone_break"],
			["a watch drone breaks", func() -> void: arena.bay_drone_gone.rpc(van.ship_id, here), "drone_break", "crew_fall"],
			["crew at a station shoots", func() -> void: arena._hand_shot_fx.rpc(van.ship_id, here, here + Vector3(1, 0, 0), mine), "hand_shot", "hand_shot_drone"],
			["a watch drone shoots", func() -> void: arena._hand_shot_fx.rpc(van.ship_id, here, here + Vector3(1, 0, 0), mine, 0, 0, true), "hand_shot_drone", "hand_shot"]]:
		for q in ["crew_fall", "drone_break", "hand_shot", "hand_shot_drone"]:
			Sfx._voices.erase(q)
		row[1].call()
		if row[0].begins_with("a crewmate falls"):   # heard as the figure lands
			want.call(row[0] + ", at once", Sfx._voices.get("crew_fall", []).size(), 0)
			await _wait(0.6)
		var rang: Array = Sfx._voices.get(row[2], [])
		want.call(row[0], [rang.size(), Sfx._voices.get(row[3], []).size()], [1, 0])
		loud[row[0]] = rang[0].volume_db if rang.size() > 0 else 0.0
		await _wait(1.2)
	# A watch drone rolls: heard while it drives, silent when it stands.
	var f := Node3D.new()
	van.interior.add_child(f)
	f.position = here
	var d := {"at": here, "kind": "watch"}
	var rolling := []
	for made: float in [0.05, 0.0]:
		for k in 40:
			MateSound.rolls(van, f, d, made, 0.05)
			await get_tree().process_frame
		rolling.append(f.has_node("Roll"))
	f.queue_free()
	want.call("a watch drone drives, stands", rolling, [true, false])
	# Everybody's steps by one rule: clear beside you, nothing behind a wall or a deck away, never at a seat.
	var shut: Array = ShipInterior.tiles(van).keys().filter(func(q: Vector3i) -> bool: return ShipInterior.walkable(van, q) and not ShipInterior.line_of_sight(van, here, ShipInterior.tile_center(q)))
	var worst := -INF
	for q: Vector3i in shut:
		worst = maxf(worst, MateSound.foot_db(van, ShipInterior.tile_center(q)))
	want.call("steps beside me, behind a wall or a deck away (%d places)" % shut.size(), [MateSound.foot_db(van, here) > -1.0, worst < -15.0], [true, true])
	want.call("a player's step is a little louder than a crewmate's", Sfx.level("player_step") - Sfx.level("mate_step"), 4.0)
	var enemy: int = arena.crew[1].team
	arena.crew[902] = {"team": 1 - enemy, "ship": 0, "seat": "", "walk": van.ship_id, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
	Sfx._voices.erase("player_step")
	for k in 40:
		arena.avatar_pos[902] = [van.ship_id, here + Vector3(0.12 * k - 2.4, 0, 0), 0.0, ""]
		await get_tree().process_frame
	want.call("an enemy boarder walks by, heard", Sfx._voices.get("player_step", []).size() > 0, true)
	arena.crew.erase(902)
	arena.avatar_pos.erase(902)
	print("[core and seat] levels ", loud)
	if loud["a crewmate falls on their feet"] > loud["a player falls"] - 5.0:
		bad.append("a crewmate falls as loud as a player")
	arena._put_in_seat(1, van.ship_id, "gun1")
	want.call("at a seat no steps", MateSound.foot_db(van, here), HandSound.OFF)
	arena._put_in_seat(1, _me.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	await _wait(0.5)
	_hold = Callable()
	return "; ".join(bad)


## A boarder breaks a door with a watch drone behind it: its turn rings there, once, a
## full second or more before its first shot, however soon the door gives, and the line is
## a warning. Without a drone: neither (vision, 29 Dec).
func _door_drone() -> String:
	if DisplayServer.get_name() == "headless":
		return "needs a display (xvfb): headless plays no sound"
	var foe: Node = await _foe("Vanguard", _me.global_position + Vector3(0, 2500, 0))
	foe.set_meta("tutorial_safe", true)
	for k in 3:   # hands enough for the bay's power
		arena.crew[910 + k] = {"team": foe.team, "ship": foe.ship_id, "seat": ["helm", "control", "gun1"][k], "walk": 0, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
	var bay: int = range(foe.types.size()).filter(func(i: int) -> bool: return Defs.family(foe.types[i]) == "medbay")[0]
	foe.types[bay] = "drones_watch"
	var door := Vector4i.ZERO
	for k: Vector4i in foe.doors.keys():
		if k.w < 2 and ShipInterior.door_tiles(k).all(func(q: Vector3i) -> bool: return ShipInterior.walkable(foe, q)):
			door = k
	var there := ShipInterior.tile_center(ShipInterior.door_tiles(door)[0])
	var here := ShipInterior.tile_center(ShipInterior.door_tiles(door)[1])
	var bad := ""
	for row: Array in [["a closed door", 0.0, true, false], ["a door that gives at once", 0.95, true, false], ["I let go and start again", 0.0, true, true], ["no drone behind it", 0.0, false, false]]:
		foe.house_drones = {}
		BayDrones._minds(foe).erase(bay)
		foe.remove_meta("drone_turns")
		arena._set_door(foe, door, ShipInterior.DOOR_CLOSED)
		arena._door_hurt[[foe.ship_id, door]] = row[1]
		arena.crew[1].hp = Defs.CREW_HP
		arena._put_on_foot(1, foe.ship_id, here)
		arena._sync_crew.rpc(arena.crew)
		await _wait(FORGETS_LINE)
		if row[2]:
			BayDrones._put(foe, bay, {"kind": "watch", "hp": BayDrones.HP.watch, "at": there, "yaw": 0.0, "job": ""})
		Sfx._voices.erase("drone_turn")
		Sfx._voices.erase("hand_shot_drone")
		var rang := -1.0
		var rings := 0
		var shot := -1.0
		var line := ["", false]
		var t := 0.0
		while t < 6.0 and shot < 0.0:
			var step := get_physics_process_delta_time()
			t += step
			if foe.doors[door] != ShipInterior.DOOR_BROKEN:
				if row[2]:
					foe.house_drones[bay].at = there   # it waits there
				if not row[3] or t < 1.0 or t > 1.8:
					arena._work_door(arena.crew[1], foe, door, here, step)
			await get_tree().physics_frame
			rings = maxi(rings, Sfx._voices.get("drone_turn", []).size())
			if rang < 0.0 and rings > 0:
				rang = t
			if shot < 0.0 and not Sfx._voices.get("hand_shot_drone", []).is_empty():
				shot = t
			if _ctl.notice_now() == BayDrones.HEARD:
				line = [BayDrones.HEARD, _ctl._board_plate()]
		print("[door drone] %s: rang %.2f (%d), shot %.2f, line %s" % [row[0], rang, rings, shot, line])
		if row[2] and (rang < 0.0 or shot < 0.0 or shot - rang < BayDrones.AIM - 0.03 or rings != 1 or line != [BayDrones.HEARD, true]) \
				or not row[2] and (rings > 0 or shot >= 0.0 or line[0] != ""):
			bad += "%s: rang %.2f, %d times, shot %.2f, line %s; " % [row[0], rang, rings, shot, line]
	for k in 3:
		arena.crew.erase(910 + k)
	arena.crew[1].hp = Defs.CREW_HP
	arena._put_in_seat(1, _me.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	await _wait(0.5)
	return bad

const FORGETS_LINE := 8.0   # s until the line before is gone


## On foot in your own Outpost: with nothing wrong no arrow, and the way to a
## ship is the first row; a fire, a broken machine or an attack brings the
## arrow back (vision, 28 Dec).
func _calm_base() -> String:
	_hold = Callable()
	var b: Node = arena.match_rules.home_base(int(_me.team))
	if b == null:
		return "there is no Outpost"
	var over: Control = _ctl._crew_overlay
	var i: int = range(b.types.size()).filter(func(k): return Defs.family(b.types[k]) == "reactor")[0]
	var here: Vector3i = ShipInterior.nearest_walkable(b, b.cells[i])   # not at the command seat: there no arrow is right
	var full: float = b.hp[i]
	arena._put_on_foot(1, b.ship_id, ShipInterior.tile_center(here))
	arena._sync_crew.rpc(arena.crew)
	await _wait(1.5)
	var out := ""
	for what: String in ["calm", "fire", "calm again", "broken", "mended", "hole", "sealed", "boarder", "boarder gone", "attacked"]:
		match what:
			"fire": b.fires[here] = 0.5
			"calm again": b.fires.clear()
			"broken": b.hp[i] = 0.0
			"mended": b.hp[i] = full
			"hole": b.breaches[here] = 0.5
			"sealed": b.breaches.clear()
			"boarder":   # rooms away, where a friend sees them
				var there := here
				for t: Vector3i in ShipInterior.reachable(b, here):
					if (t - here).length_squared() > (there - here).length_squared() and ShipInterior.walkable(b, t):
						there = t
				arena.crew[88] = {"team": int(b.team), "ship": 0, "seat": "", "walk": b.ship_id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 1, "item": {}}
				arena.avatar_pos[88] = [b.ship_id, ShipInterior.tile_center(there), 0.0]
				arena.crew[89] = {"team": 1 - int(b.team), "ship": 0, "seat": "", "walk": b.ship_id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
				arena.avatar_pos[89] = [b.ship_id, ShipInterior.tile_center(there), 0.0]
			"boarder gone":
				for p in [88, 89]:
					arena.crew.erase(p)
					arena.avatar_pos.erase(p)
			"attacked":   # and whoever did it is gone (an earlier part's enemy near here would be a raider)
				for o: Node in arena.ships.values().filter(func(o: Node) -> bool: return o.team != b.team and o.global_position.distance_to(b.global_position) < 2.0 * BaseRaid.NEAR):
					arena.ships.erase(o.ship_id)
					o.queue_free()
				ShipSystems.mark_foe_hit(b, 1 - int(b.team))
				b.set_meta("last_action", Defs.game_time())
		await _wait(0.8)
		await _snap("base_" + what.replace(" ", "_"))
		var acts: Array = _ctl.walk_info.get("acts", [])
		var calm: bool = what in ["calm", "calm again", "mended", "sealed", "boarder gone", "attacked"]
		# Alone it is first in trouble too: nothing at hand stood here for it to follow.
		var first: bool = not acts.is_empty() and acts[0][0] == "Y" and (calm and what != "attacked" or acts.size() > 1)
		print("[hints] Outpost %s: arrow '%s', troubles %s, rows %s" % [what, over.job_said, over.troubles_said, acts])
		# Attacked, and nobody is near any more: no order, a ship neither (vision, 29 Dec), and no word on "them".
		if (calm and what != "attacked") != first or calm != (over.job_said == "" and over.troubles_said.is_empty()) or ["", BaseRaid.NO_GUN] in acts:
			out = "in the Outpost, %s: the arrow says '%s' %s, the rows are %s" % [what, over.job_said, over.troubles_said, acts]
			break
	b.fires.clear()
	b.breaches.clear()
	for p in [88, 89]:
		arena.crew.erase(p)
		arena.avatar_pos.erase(p)
	b.hp[i] = full
	arena._put_in_seat(1, _me.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	await _wait(1.0)
	return out


## Your ship dies: what you saw last fades into the view of the breakup, no
## hard cut (vision, 24 Dec).
func _dies() -> String:
	_hold = Callable()
	_view.on = false   # here the picture itself is measured
	await _wait(0.5)
	var eye: Transform3D = (_ctl._split._cams[0] as Camera3D).global_transform if _ctl._split_on() else get_viewport().get_camera_3d().global_transform
	for i in _me.types.size():
		if Defs.family(_me.types[i]) == "reactor":
			_me.set_module_hp(i, 0.0)
	var last := _light()
	# What stood under a panel does not count: the panels go with the ship.
	var panels: Array = Clarity.hud_blocks + Clarity.card_windows + Clarity.extra_blocks()
	var cell := get_viewport().get_visible_rect().size / Vector2(64, 36)
	var open := range(last.size()).filter(func(i): return not panels.any(func(p): return p.grow(4.0).intersects(Rect2(Vector2(i % 64, i / 64) * cell, cell))))
	var first := -1.0   # how much of the last view the first frame shows
	var before := get_viewport().get_texture().get_image()
	Engine.time_scale = 0.25   # a slow machine's few frames would each take a big step of the fade; a cut stays a cut
	_me._check_destroyed(arena)
	var worst := 0.0
	var shown := 0.0
	var t := 0.0
	while t < 1.2:
		await RenderingServer.frame_post_draw
		var now := _light()
		var jump := 0
		for i in open:
			jump += int(absi(now[i] - last[i]) > 40)
		if _dir != "":
			var img := get_viewport().get_texture().get_image()
			if float(jump) / open.size() > maxf(worst, 0.05):   # the two frames of the worst jump
				before.save_jpg(_dir + "/dies_jump_a.jpg")
				img.save_jpg(_dir + "/dies_jump_b.jpg")
				print("  jump of %.3f at %.2f s, the last view at %.2f" % [float(jump) / open.size(), t, _ctl._death_fade.modulate.a if _ctl._death_fade else -1.0])
			before = img
		worst = maxf(worst, float(jump) / open.size())
		last = now
		if _ctl._death_fade != null and _ctl._death_fade.visible:
			shown = maxf(shown, _ctl._death_fade.modulate.a)
			if first < 0.0:
				first = shown
			if _dir != "" and t < 0.5:
				get_viewport().get_texture().get_image().save_jpg("%s/dies_%03d.jpg" % [_dir, int(t * 1000)])
		await get_tree().process_frame
		t += get_process_delta_time()
	Engine.time_scale = 1.0
	print("  %d %% of the view is free of panels" % (100 * open.size() / last.size()))
	print("  death: at most %.1f %% of the view jumps in one frame" % (worst * 100.0))
	var gone: bool = not is_instance_valid(_me) or not _me.alive
	if not gone or shown <= 0.0 or _ctl._death_fade.visible:
		return "the ship dies (%s) and the last view stands with %.2f, still there after 1.2 s: %s" % [gone, shown, _ctl._death_fade.visible]
	if first < 0.9:   # the long frame of the breakup ate half the fade: a cut (24 Dec)
		return "your last view starts at %.2f as you die, a cut" % first
	if worst > 0.15:   # one black frame between the two cameras is 28 %
		return "%.0f %% of the view jumps in one frame as you die" % (worst * 100.0)
	if _ctl._cross.visible:
		return "an aim mark stands before you while you are dead"
	if not Clarity.fight_seen:
		return "my ship breaks up, and the names of worlds and dust come up over it"
	# The yard opened in these first seconds: one line above it, none half under it.
	if arena.economy != null:
		var y: Control = arena.economy.view.hud._yard
		y.open()
		await _wait(0.6)
		var held: bool = not is_instance_valid(_ctl.dead_watch) or _ctl.dead_watch == null
		var strip: String = _ctl._hud.text
		if _dir != "":
			get_viewport().get_texture().get_image().save_png(_dir + "/dies_yard.png")
		y.visible = false
		print("  the yard open at once: '%s' (still at your wreck: %s)" % [strip, held])
		if "\n" in strip or not "RESPAWN" in strip:
			return "the yard stands over the lines of your lost ship: '%s'" % strip
	if _ctl._death_cam.global_position.distance_to(eye.origin) > 5.0:
		return "the last view stands %.0f m from where you looked" % _ctl._death_cam.global_position.distance_to(eye.origin)
	return ""


## The view in 64 x 36 blocks of brightness, as tools/flash_check.py sees it.
func _light() -> PackedByteArray:
	var img := get_viewport().get_texture().get_image()
	img.resize(64, 36, Image.INTERPOLATE_TRILINEAR)
	img.convert(Image.FORMAT_L8)
	return img.get_data()


## The second person with nothing to do reads what the yard waits for, with its
## key only while that key helps them (vision, 28 Dec, specs/calm-seat-plan.md).
func _calm_seat() -> String:
	var econ: Node = arena.economy
	if econ == null:
		return "nothing to print in this run" if "--economy" in OS.get_cmdline_user_args() else ""
	var team := int(_me.team)
	var yard = econ.yard_of(team)
	var hud: Control = econ.view.hud
	var was: int = await _board("Ranger")
	var s: Node = _me
	arena.crew[DANA] = {"team": team, "ship": s.ship_id, "seat": "", "walk": 0, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
	Net.players[DANA] = "Dana"
	var sit := func(me: String, dana: String) -> void:
		arena._put_in_seat(DANA, s.ship_id, "crew" if dana == "" else dana)
		arena._put_in_seat(1, s.ship_id, me)
		arena._put_in_seat(DANA, s.ship_id, dana)
		arena._sync_crew.rpc(arena.crew)
	var gun := ""
	for i in s.types.size():
		if str(s.seat_of[i]).begins_with("gun"):
			gun = s.seat_of[i]
	if gun == "":
		return "the Ranger has no gunner's seat"
	econ.prints.clear()
	econ.bank_owed.erase(team)   # nothing comes in by itself while this looks
	econ.set_materials(yard, {})
	econ.order_print(team, "Gleaner", 1)
	var scrip: float = econ.merchants.team_scrip(team)
	econ.merchants.add_scrip(team, 3000.0 - scrip)
	var said := func() -> String: return "" if hud.job_said.is_empty() else hud.job_said[0]
	sit.call(gun, "helm")
	for _k in 20:
		econ.set_materials(yard, {})   # (an Outpost earns a little by itself)
		await _wait(0.5)
	await _snap("calm_seat_10s")
	print("[hints] after 10 s: '%s'" % said.call())
	var out := ""
	if not " waits for " in said.call() or "materials" in said.call():
		out = "an order that cannot begin reads '%s'" % said.call()
	elif "[Y]" in said.call():
		out = "the key stands after 10 s"
	for _k in 60:
		await _wait(0.5)
		if "[Y]" in said.call():
			break
	await _snap("calm_seat_key")
	print("[hints] with nothing to do: '%s' %s" % [said.call(), [hud.calm.idle, hud.calm._since]])
	if out == "" and not "[Y]" in said.call():
		out = "nothing to do, the yard sells it, and no key: '%s'" % said.call()
	if out == "":   # the key does what it says
		_press_key(KEY_Y, true)
		_press_key(KEY_Y, false)
		await _wait(0.6)
		if not hud.panel_open():
			out = "[Y] at the gun opens nothing"
		elif "[Y]" in said.call():
			out = "the yard is open and the key still stands"
		hud.close_panels()
		await _wait(0.5)
	for row: Array in [["without Scrip", func() -> void: econ.merchants.add_scrip(team, -econ.merchants.team_scrip(team))],
			["at the helm", func() -> void:
				econ.merchants.add_scrip(team, 3000.0)
				sit.call("helm", gun)],
			["with nobody at the helm", func() -> void:
				sit.call(gun, "helm")
				arena.crew[DANA].seat = ""
				arena.crew[DANA].ship = 0]]:
		if out != "":
			break
		row[1].call()
		hud.calm._since = CalmSeat.AFTER + 5.0
		await _wait(1.0)
		hud.calm._since = CalmSeat.AFTER + 5.0 if hud.calm._free else 0.0
		await _wait(0.3)
		print("[hints] %s: '%s'" % [row[0], said.call()])
		if not " waits" in said.call() or "[Y]" in said.call():
			out = "%s the plate reads '%s'" % [row[0], said.call()]
	if out == "":
		arena.crew[DANA].ship = s.ship_id
		sit.call(gun, "helm")
		hud.calm._since = CalmSeat.AFTER + 5.0
		var foe: Node = await _foe("Ranger", s.global_position + Vector3(0, 0, -250))   # (a dark nebula hides it past 300 m)
		foe.set_meta("tutorial_safe", true)
		await _wait(1.0)
		if hud.calm.idle:
			out = "an enemy 250 m off, and I am free for the yard"
		foe.queue_free()
		arena.ships.erase(foe.ship_id)
	econ.prints.clear()
	arena.crew.erase(DANA)
	Net.players.erase(DANA)
	await _leave(was)
	return out


## The note of a row in the ship bar keeps a clear gap to your own ship, whatever
## its size (vision, 28 Dec: it ended right at the Citadel's edge).
func _note_gap() -> String:
	var bar: Control = _ctl.ship_bar
	var out := ""
	for name in ["Dart", "Ranger", "Vanguard", "Citadel", "Redoubt", "Siege Barge"]:
		var was: int = await _board(name)
		_tab(true)
		await _wait(1.5)
		var least := INF
		for g in bar._sys.size():
			bar._fake = "sys:%d" % g
			await _wait(0.15)
			var own: Rect2 = Clarity.own_ship_rect
			var tip: Rect2 = bar._tip_rect
			if not tip.has_area():
				continue
			var gap := maxf(maxf(own.position.x - tip.end.x, tip.position.x - own.end.x), maxf(own.position.y - tip.end.y, tip.position.y - own.end.y))
			if gap < least:
				least = gap
				await _snap("note_" + name.to_lower().replace(" ", "_"))
			if out == "" and gap < 10.0:
				out = "%s: the note of %s %s stands %.0f px from the ship %s" % [name, bar._sys[g].name, tip, gap, own]
		print("[hints] %s: least gap %.0f px, ship %s" % [name, least, Clarity.own_ship_rect])
		bar._fake = ""
		_tab(false)
		await _leave(was)
	return out


## A broken station gives one order: mend it. Not "man it" beside it.
func _one_order() -> String:
	var bar: Control = _ctl.ship_bar
	var was: int = await _board("Citadel")
	var out := ""
	_tab(true)
	for broken in [false, true]:
		if broken:
			for i in _me.types.size():
				if Defs.family(_me.types[i]) == "control" or str(_me.seat_of[i]).begins_with("gun"):
					_me.set_module_hp(i, 0.0)
		await _wait(1.0)
		for g: Dictionary in bar._sys:
			if g.key != "control" and not str(g.get("seat", "")).begins_with("gun"):
				continue
			var lines: Array = bar._sys_lines(g).map(func(l: Array) -> String: return l[0])
			var man: bool = lines.any(func(l: String) -> bool: return "man it" in l)
			var mend: bool = lines.any(func(l: String) -> bool: return "BROKEN" in l)
			print("[hints] %s, broken %s: %s" % [g.name, broken, lines])
			if out == "" and (man == broken or mend != broken):
				out = "%s, broken %s, reads %s" % [g.name, broken, lines]
	_tab(false)
	await _leave(was)
	return out


## The first system that breaks in a fight draws the jump key bright for 4 s, and
## never while the jump would be refused (vision, 28 Dec, specs/first-break-plan.md).
## The bar stays where it is in the frame the target dies.
func _bright_key() -> String:
	var ph: Control = _ctl._pilot_hud
	var fb: FirstBreak = _ctl.first_break
	var out := ""
	var longest := "Vanguard"
	for n: String in DesignLib.names():
		if DesignLib.get_design(n).get("category", "") in ["Allrounder", "Offensive", "Defensive", "Boarding", "Behemoth"] and _long(n) > _long(longest):
			longest = n
	for way in ["free", "locked", "longest_locked", "refused", "refused_locked"]:
		var refused: bool = way.begins_with("refused")
		var was: int = await _board(longest if way == "longest_locked" else "Vanguard")
		var s: Node = _me
		var at: Vector3 = s.global_position
		var foe: Node = await _foe("Ranger", at + Vector3(0, 0, -350))
		foe.set_meta("tutorial_safe", true)
		_hold = func() -> void:
			s.velocity = Vector3.ZERO
			s.global_position = at
			s.global_basis = Basis.IDENTITY
			if is_instance_valid(foe):
				foe.velocity = Vector3.ZERO
				foe.global_position = at + Vector3(0, 0, -350)
				foe.inputs = {}
			for i in s.types.size():
				if refused and Defs.MODULES[s.types[i]].has("jump"):
					s.hp[i] = 0.0
		if way.ends_with("locked"):
			_ctl._set_heading_from(s)
			await _wait(0.5)
			await _right_click()
		else:
			arena.lock_target(s.ship_id, foe.ship_id)
		await _wait(3.0)
		if out == "" and _ctl.pilot_locked() != way.ends_with("locked"):
			out = "%s: locked on is %s" % [way, _ctl.pilot_locked()]
		if ph.bright_key != "":
			out = "the jump key is bright before anything broke"
		# INCOMING has one place, with and without the line; the key none on my ship.
		_ctl._shot_incoming = true
		await _wait(0.5)
		var shot: Rect2 = Clarity.incoming_now
		for i in s.types.size():
			if Defs.family(s.types[i]) == "shield":
				s.set_module_hp(i, 0.0)
		var lit := 0.0
		var said := ""
		for _k in 30:
			await _wait(0.2)
			if ph.bright_key != "":
				lit += 0.2
				if out == "":
					out = _way_out_bad(way, shot)
				if said == "" and lit > 1.0:
					said = ph.bright_key
					await _snap("bright_key_" + way)
			elif refused and _k == 5:
				await _snap("bright_key_" + way)
		_ctl._shot_incoming = false
		if way.ends_with("locked"):
			print("[hints] %s: key %s, ship %s" % [way, ph.way_out_rect, Clarity.own_ship_rect])
		print("[hints] %s (%s): key bright %.1f s, '%s', line '%s', can leave %s" % [way, longest if way == "longest_locked" else "Vanguard", lit, said, fb.line, FirstBreak.can_leave(s, arena)])
		if out == "" and refused and lit > 0.0:
			out = "the jump is refused and its key was bright for %.1f s" % lit
		elif out == "" and not refused and (lit < 3.0 or lit > 5.0 or not said.begins_with("HOLD ")):
			out = "the shield broke and the jump key was bright for %.1f s: '%s'" % [lit, said]
		if not refused:
			var bar: Control = _ctl._volley_bar
			var y: float = bar.position.y
			arena.ships.erase(foe.ship_id)
			foe.queue_free()
			await get_tree().process_frame
			await get_tree().process_frame
			print("[hints] target gone: the bar went %.1f px" % (bar.position.y - y))
			if out == "" and absf(bar.position.y - y) > 0.1:
				out = "in the frame the target goes the bar moves by %.1f px" % (bar.position.y - y)
			await _wait(2.0)
			if out == "" and absf(bar.position.y - y) < 0.1:
				print("[hints] (the bar has one height with and without a target here)")
		else:
			arena.ships.erase(foe.ship_id)
			foe.queue_free()
		await _leave(was)
	return out


## Locked on from afar the longest ship stands before you in the middle, not small
## at the edge beside an enemy that is a dot; close by both are in the picture.
func _long_ship() -> String:
	return await _lock_long(_long_views)

## The shortest one keeps the same gap to the weapon bar.
func _short_ship() -> String:
	var small := "Dart"
	for n: String in DesignLib.names():
		if not DesignLib.get_design(n).get("category", "") in ["", "Base", "Test", "Frame"] and _long(n) < _long(small):
			small = n
	return await _lock_long(_stern_gap, small)

func _long_slow() -> String:
	return await _lock_long(_long_through)

func _long_hit() -> String:
	return await _lock_long(_long_shot)


func _lock_long(part: Callable, design := "Lighthouse") -> String:
	var was: int = await _board(design)
	var s: Node = _me
	var at: Vector3 = s.global_position
	var gap := [350.0]
	var foe: Node = await _foe("Ranger", at + Vector3(0, 0, -350))
	foe.set_meta("tutorial_safe", true)
	_hold = func() -> void:
		s.velocity = Vector3.ZERO
		s.global_position = at
		s.global_basis = Basis.IDENTITY
		foe.velocity = Vector3.ZERO
		foe.global_position = at + Vector3(0, 0, -gap[0])
		foe.inputs = {}
	_ctl._set_heading_from(s)
	await _wait(0.5)
	await _right_click()
	var out: String = await part.call(gap)
	arena.ships.erase(foe.ship_id)
	foe.queue_free()
	await _leave(was)
	return out


func _stern_gap(_gap: Array) -> String:
	await _wait(3.0)
	await _snap("short_ship")
	var gap: float = _ctl._volley_bar.global_position.y - 18.0 - Clarity.own_ship_rect.end.y
	print("[hints] the shortest ship %s: %.0f px over the bar's head line" % [Clarity.own_ship_rect, gap])
	return "" if _ctl.pilot_locked() and not _ctl._pair and gap >= 20.0 else "the shortest ship locked on at 350 m stands %.0f px over the weapon bar's head line" % gap


func _long_views(gap: Array) -> String:
	var out := ""
	for row: Array in [[350.0, false], [200.0, true], [300.0, true], [350.0, false], [600.0, false]]:
		gap[0] = row[0]
		await _wait(5.8)   # the dwell and the glide
		await _snap("long_ship_%d" % row[0])
		var own: Rect2 = Clarity.own_ship_rect
		var mid: float = get_viewport().get_visible_rect().size.x * 0.5
		print("[hints] Lighthouse on a Ranger at %d m: close view %s, ship %s" % [row[0], _ctl._pair, own])
		if out == "" and (not _ctl.pilot_locked() or _ctl._pair != row[1] or not row[1] and absf(own.get_center().x - mid) > 40.0):
			out = "the longest ship locked on at %d m: close view %s, it stands at %s" % [row[0], _ctl._pair, own]
		var head: float = _ctl._volley_bar.global_position.y - 18.0
		if out == "" and not row[1] and head - own.end.y < 20.0:
			out = "at %d m the stern stands %.0f px over the weapon bar's head line" % [row[0], head - own.end.y]
		if out == "" and Clarity.card_windows.is_empty():
			out = "at %d m the target window is not up" % row[0]
	return out


func _long_through(gap: Array) -> String:
	var out := ""
	# Slowly through the two distances and back: one change each way.
	gap[0] = 200.0
	await _wait(5.8)
	for row: Array in [[200.0, 335.0, true], [335.0, 260.0, false]]:
		var on: bool = _ctl._pair
		var turns := 0
		var where := 0.0
		for k in 50:
			gap[0] = lerpf(row[0], row[1], k / 49.0)
			await _wait(0.2)
			if _ctl._pair != on:
				on = _ctl._pair
				turns += 1
				where = gap[0]
		print("[hints] Lighthouse from %d to %d m: %d change(s), at %d m" % [row[0], row[1], turns, where])
		if out == "" and (turns != 1 or on == row[2]):
			out = "from %d to %d m the view of the longest ship changes %d times" % [row[0], row[1], turns]
	return out


func _long_shot(gap: Array) -> String:
	var out := ""
	await _wait(3.0)
	# An arrow at the edge lies on no key row and not on my ship.
	for dir: Vector3 in [Vector3(0, 0, 1), Vector3(1, 0, 0.6), Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0.6, 1, 0)]:
		gap[0] = 350.0
		await _wait(0.6)
		var mark := Rect2(_ctl._range_hud.edge_spot(dir)[0], Vector2.ZERO).grow(_ctl._range_hud.HIT_R)
		var over: Array = _ctl._pilot_hud.small_rows.filter(func(b: Rect2) -> bool: return b.intersects(mark))
		print("[hints] arrow to %s: %s" % [dir, mark])
		if out == "" and (not over.is_empty() or mark.intersects(Clarity.own_ship_rect) or Clarity.under_hud(mark)):
			out = "to %s: the arrow %s lies on something: rows %s, ship %s" % [dir, mark, over, Clarity.own_ship_rect]
	return out


func _long(design: String) -> int:
	var z := [99, -99]
	for e: Array in DesignLib.normalize(DesignLib.get_design(design)).cells:
		z = [mini(z[0], int(e[3])), maxi(z[1], int(e[3]))]
	return z[1] - z[0]


## While the key stands: clear of my ship, the weapon bar and its head line, and
## INCOMING where it was before the line came (vision, 28 Dec).
func _way_out_bad(way: String, shot: Rect2) -> String:
	var now: Rect2 = Clarity.incoming_now
	if not shot.has_area() or absf(now.position.y - shot.position.y) > 0.5:
		return "%s: INCOMING stood at %s and stands at %s with the broken system's line" % [way, shot, now]
	if now.intersects(Clarity.top_plate):
		return "%s: INCOMING %s lies on the line %s" % [way, now, Clarity.top_plate]
	if not way.ends_with("locked"):
		return ""   # the travel row: places of its own
	var key: Rect2 = _ctl._pilot_hud.way_out_rect
	var own: Rect2 = Clarity.own_ship_rect
	var bar: Rect2 = _ctl._volley_bar.get_global_rect()
	if not key.has_area() or not own.has_area():
		return "%s: nothing to measure, key %s, ship %s" % [way, key, own]
	if key.intersects(own) or key.intersects(bar) or key.intersects(Rect2(bar.position.x, bar.position.y - 18.0, bar.size.x, 18.0)):
		return "%s: the key %s lies on my ship %s or the bar %s" % [way, key, own, bar]
	return "" if get_viewport().get_visible_rect().encloses(key) else "%s: the key %s is off the screen" % [way, key]


## Changing ships: where FLY IT stood the page says why not yet and counts, it does
## not close, and the line in flight has its key only when that helps (vision, 28 Dec).
## The line about a jump keeps the usual gap to my own ship, whatever I fly,
## flying free and locked on.
## An emergency jump against a tractor: the order that works with the metres, what
## stopped it, the key row's true reason, and no old line left (vision, 29 Dec).
func _tractor_jump() -> String:
	var was: int = await _board("Ranger")
	var s: Node = _me
	var jp: JumpPlate = _ctl.jump_plate
	var at: Vector3 = s.global_position + Vector3(0, 4000, 0)
	var foe: Node = await _foe("Vanguard", at + Vector3(0, 0, -340))
	foe.set_meta("tutorial_safe", true)
	s.set_meta("tutorial_safe", true)
	var beam: Array = range(foe.types.size()).filter(func(i): return foe.types[i] == "tractor")
	var st := {"dir": Vector3(0, 0, -1), "m": 340.0, "v": Vector3.ZERO, "charge": 0.3, "note": "EMERGENCY JUMP to Qutir", "hold": "", "hp": 250.0, "rest": 0.0}
	_hold = func() -> void:
		s.global_position = at
		s.global_basis = Basis.IDENTITY
		s.velocity = st.v
		s.jump_charge = st.charge
		s.boosting = st.get("boost", false)
		s.jump_kind = 2
		s.jump_note = st.note
		s.beam_held = 0.0
		s.beam_rest = st.rest
		s.beam_free = Defs.game_time() + st.rest
		arena.economy.jumps_left[s.ship_id] = 2
		if is_instance_valid(foe):
			foe.global_position = at + st.dir * st.m
			foe.velocity = Vector3.ZERO
			foe.tractor_on = st.hold
			foe.tractor_time = 9.0
			foe.tractor_mod = beam[0]
			for i in beam:
				foe.hp[i] = st.hp
	var out := ""
	var lost := JumpPlate.LOST + "a tractor beam holds the ship"
	var key := "ship:%d" % s.ship_id
	# name, what is so, key, words that must stand, small, octagon
	var cases := [
		["ahead", {}, "RIGHT CLICK", ["LOCK ON, THEN HOLD S", "in 40 m", "Vanguard's tractor stops your jump"], false, false],
		["ahead_locked", {"lock": true}, "HOLD S + SHIFT", ["BACK AWAY", "in 40 m"], false, false],
		["near", {"m": 270.0}, "HOLD S + SHIFT", ["BACK AWAY", "31 m too near the Vanguard's tractor"], false, false],
		["behind", {"lock": false, "m": 340.0, "dir": Vector3(0, 0, 1)}, "RIGHT CLICK", ["LOCK ON, THEN HOLD S", "in 40 m"], false, false],
		["beside", {"dir": Vector3(1, 0, 0)}, "RIGHT CLICK", ["LOCK ON, THEN HOLD S"], false, false],
		["clear", {"dir": Vector3(0, 0, -1), "boost": true, "v": Vector3(0, 0, 8)}, "", ["good: 40 m clear of its tractor"], true, false],
		["far", {"lock": true, "m": 900.0, "boost": false, "v": Vector3.ZERO}, "HOLD S + SHIFT", ["BACK AWAY", "nose to the Vanguard"], false, false],
		["beam_broken", {"m": 340.0, "hp": 0.0}, "HOLD S + SHIFT", ["BACK AWAY", "nose to the Vanguard · a drive hit stops the jump"], false, false],
		["no_beam_behind", {"lock": false, "dir": Vector3(0, 0, 1)}, "RIGHT CLICK", ["LOCK ON, THEN HOLD S"], false, false],
		["no_beam_going", {"lock": true, "dir": Vector3(0, 0, -1), "boost": true, "v": Vector3(0, 0, 8)}, "", ["keep holding S + SHIFT: a drive hit stops the jump"], true, false],
		["no_beam_far", {"lock": false, "m": 1500.0, "boost": false, "v": Vector3.ZERO}, "", [], false, false],
		["stopped", {"m": 290.0, "v": Vector3.ZERO, "hp": 250.0, "charge": 0.0, "note": lost, "hold": key}, "", ["JUMP STOPPED", "a tractor · free in ", "{RIGHT CLICK} lock on"], false, true],
		["still_held", {"lock": true}, "HOLD S", ["BACK AWAY", "the Vanguard's tractor · free in "], false, false],
		["let_go", {"hold": ""}, "", [], false, false],
		["free", {"rest": 29.0}, "HOLD SPACE", ["JUMP NOW", "keep S + SHIFT held · no tractor takes you for 29 s"], false, false],
		["rest_charging", {"rest": 27.0, "note": "EMERGENCY JUMP to Qutir", "charge": 0.3}, "HOLD S + SHIFT", ["BACK AWAY", "nose to the Vanguard · a drive hit stops the jump"], false, false],
		["rest_good", {"boost": true, "v": Vector3(0, 0, 8)}, "", ["keep holding S + SHIFT: no tractor takes you now"], true, false],
		["rest_short", {"rest": 14.0, "note": "", "charge": 0.0, "boost": false, "v": Vector3.ZERO}, "", ["no tractor takes you for 14 s"], true, false],
		["over", {"lock": false, "rest": 0.0}, "", [], false, false],
		["held_no_jump", {"hold": key}, "", ["HELD by the Vanguard's tractor · free in "], true, false],
		["held_locked", {"lock": true}, "", ["HELD by the Vanguard's tractor · free in "], true, false],
		["drive", {"hold": "", "note": "", "lock": false}, "", [], false, false],
		["drive_hit", {"note": JumpPlate.LOST + "the jump drive was hit"}, "", ["JUMP STOPPED", "your drive was hit"], false, true]]
	for c: Array in cases:
		for k: String in c[1]:
			st[k] = c[1][k]
		if st.get("lock", false) != _ctl.pilot_locked():
			await _right_click()
		await _wait(4.5 if c[0] == "still_held" else 0.7 if c[0] == "stopped" else 1.6)
		await _snap("tractor_" + c[0], true)
		var d: Array = jp.drawn
		var row: String = preload("res://scripts/combat/pilot_hud.gd").space_words
		var label: String = _ctl._volley_label.text
		print("[tractor] %s: %s | row '%s' | label '%s' | incoming '%s'" % [c[0], d, row, label, _ctl._incoming.text])
		if out != "":
			continue
		if c[3].is_empty() != d.is_empty():
			out = "%s: the plate says %s" % [c[0], d]
		elif not d.is_empty():
			var said := "%s %s" % [d[0], d[2]]
			var r: Rect2 = d[3]
			if d[1] != c[2] or not c[3].all(func(w): return w in said) or d[4] != c[4] or d[5] != c[5]:
				out = "%s: the plate says %s" % [c[0], d]
			elif r.intersects(Clarity.own_ship_now()) or not Rect2(0, 0, 1280, 720).encloses(r) or Clarity.card_windows.any(func(k: Rect2): return k.intersects(r)):
				out = "%s: the plate stands at %s, my ship at %s" % [c[0], r, Clarity.own_ship_now()]
		if out == "" and "mergency jump lost" in label:
			out = "%s: the old line is still there: %s" % [c[0], label]
		if out == "" and st.hold != "" and not "a tractor holds you" in row:
			out = "%s: the key row's reason: '%s'" % [c[0], row]
	_hold = Callable()
	s.jump_charge = 0.0
	s.jump_note = ""
	arena.ships.erase(foe.ship_id)
	foe.queue_free()
	arena._put_in_seat(1, was, "helm")
	return out


## Under fire and nothing done for SitsStill.WAITS s: one order. Lock on against one of
## our size, leave against more or a bigger one, none beside the last warning, none once
## something is done, and the lock is told once a match (critic, vision, 30 Dec).
func _sits_still() -> String:
	var was: int = await _board("Ranger")
	var s: Node = _me
	s.remove_meta("tutorial_safe")
	var at: Vector3 = s.global_position + Vector3(0, 4000, 0)
	var small: Node = await _foe("Ranger", at + Vector3(0, 0, -300))
	var big: Node = await _foe("Vanguard", at + Vector3(200, 0, -300))
	var brain: int = NearEnd.last_of(s, "brain")
	var st := {"fire": [], "low": false}
	for o: Node in [small, big]:
		o.set_meta("tutorial_safe", true)
	_hold = func() -> void:
		s.global_position = at
		s.global_basis = Basis.IDENTITY
		s.velocity = Vector3.ZERO
		arena.economy.jumps_left[s.ship_id] = 2
		for i in s.types.size():
			s.hp[i] = s.max_hp[i] * (0.3 if i == brain and st.low else 1.0)
		small.global_position = at + Vector3(0, 0, -300)
		big.global_position = at + Vector3(200, 0, -300)
		small.velocity = Vector3.ZERO
		big.velocity = Vector3.ZERO
		_ctl._fx.shooters.clear()
		_ctl._fx.firing.clear()
		for o: Node in st.fire:
			_ctl._fx.shooters[o.ship_id] = 5.0
			_ctl._fx.firing[o.ship_id] = [Defs.game_time(), 5.0]
	if _ctl.pilot_locked():
		await _right_click()
	_ctl.sits = SitsStill.new()
	var out := ""
	for c: Array in [["nobody fires", [], false, 5.0, ""], ["one Ranger, 2 s", [small], false, 2.0, ""], ["one Ranger, 5 s", [small], false, 3.0, "lock"], ["the last warning", [small], true, 1.0, ""],
			["mended", [small], false, 5.0, "lock"], ["two of them", [small, big], false, 1.0, "leave"], ["a frigate alone", [big], false, 1.0, "leave"], ["it stops", [], false, 0.5, ""],
			["a key each second", [small], false, -6.0, ""], ["locked", [small], false, 5.0, ""], ["the lock let go", [small], false, 5.0, ""], ["a frigate again", [big], false, 1.0, "leave"]]:
		st.fire = c[1]
		st.low = c[2]
		if c[0] in ["locked", "the lock let go"]:
			await _right_click()
			if _ctl.pilot_locked() != (c[0] == "locked"):
				out = out if out != "" else "the lock did not change at '%s'" % c[0]
		var t0 := Defs.game_time()
		var acted := t0
		while Defs.game_time() - t0 < absf(c[3]):
			if c[3] < 0.0 and Defs.game_time() - acted > 1.0:
				acted = Defs.game_time()
				_ctl._volley += 1
			await _wait(0.05)
		var o: Array = _ctl.sits.order
		print("[sits] %s: %s" % [c[0], o])
		if out == "" and (o[2] if not o.is_empty() else "") != c[4]:
			out = "%s: the order is %s" % [c[0], o]
		var ph: Control = _ctl._pilot_hud
		await get_tree().process_frame
		if not o.is_empty():
			await _snap("sits_" + str(c[0]).replace(" ", "_").replace(",", ""))
		if out == "" and ph.sits_drawn.slice(0, 2) != o.slice(0, 2):
			out = "%s: the order is %s, the screen says %s" % [c[0], o, ph.sits_drawn]
		if out == "" and not o.is_empty():
			var r: Rect2 = ph.sits_drawn[2]
			if r.end.x > 1272.0 or r.position.x < 8.0 or absf(r.position.y - float(st.get("top", r.position.y))) > 1.0:
				out = "%s: the plate stands at %s, before at %s" % [c[0], r, st.get("top")]
			st.top = r.position.y
		if out == "" and not o.is_empty() and not NearEnd.shown(s).is_empty():
			out = "%s: the order stands beside the last warning" % c[0]
	_hold = Callable()
	for o: Node in [small, big]:
		arena.ships.erase(o.ship_id)
		o.queue_free()
	arena._put_in_seat(1, was, "helm")
	return out


## Two whole Vanguards, one beam: a fact, small and white, no order to flee before the
## first shot. Losing by the last warning's measure: the order. Free again and whole: no
## JUMP NOW. Never on the enemy (critic, vision, 29 Dec).
func _even_duel() -> String:
	var was: int = await _board("Vanguard")
	var s: Node = _me
	var jp: JumpPlate = _ctl.jump_plate
	var at: Vector3 = s.global_position + Vector3(0, 4000, 0)
	var foe: Node = await _foe("Vanguard", at + Vector3(0, 0, -230))
	foe.set_meta("tutorial_safe", true)
	var beam: int = foe.types.find("tractor")
	var brain: int = NearEnd.last_of(s, "brain")
	s.remove_meta("tutorial_safe")   # NearEnd says nothing for a safe ship
	var st := {"hold": true, "low": false, "rest": 0.0, "to": Vector3(0, 0, -230)}
	_hold = func() -> void:
		s.global_position = at
		s.global_basis = Basis.IDENTITY
		s.velocity = Vector3.ZERO
		s.jump_charge = 0.0
		s.jump_note = ""
		s.beam_held = 0.0
		s.beam_rest = st.rest
		s.beam_free = Defs.game_time() + st.rest
		arena.economy.jumps_left[s.ship_id] = 2
		for i in s.types.size():
			s.hp[i] = s.max_hp[i] * (0.3 if i == brain and st.low else 1.0)
		if is_instance_valid(foe):
			foe.global_position = at + st.to
			foe.velocity = Vector3.ZERO
			foe.tractor_on = "ship:%d" % s.ship_id if st.hold else ""
			foe.tractor_time = 9.0
			foe.tractor_mod = beam
			foe.hp[beam] = foe.max_hp[beam]
	var out := ""
	for c: Array in [["whole", {}, false], ["whole_high", {"to": Vector3(20, 45, -225)}, false], ["whole_locked", {"lock": true, "to": Vector3(0, 0, -230)}, false], ["let_go", {"hold": false, "rest": 29.0}, false], ["again", {"hold": true, "rest": 0.0, "lock": false}, false], ["losing", {"low": true}, true], ["losing_high", {"to": Vector3(20, 45, -225)}, true]]:
		for k: String in c[1]:
			st[k] = c[1][k]
		if st.get("lock", false) != _ctl.pilot_locked():
			await _right_click()
		await _wait(1.6)
		await _snap("even_" + c[0], true)
		var d: Array = jp.drawn
		print("[even] %s: %s | near the end %s" % [c[0], d, NearEnd.shown(s)])
		if out != "":
			continue
		if d.is_empty() or (d[1] != "") != c[2] or d[4] == c[2] or not c[2] and d[5]:
			out = "two Vanguards, %s: the plate says %s" % [c[0], d]
		elif jp._foes().any(func(r: Rect2) -> bool: return r.intersects(d[3])) or (d[3] as Rect2).intersects(Clarity.own_ship_now()):
			out = "two Vanguards, %s: the plate at %s lies on a ship: %s, mine %s" % [c[0], d[3], jp._foes(), Clarity.own_ship_now()]
	_hold = Callable()
	arena.ships.erase(foe.ship_id)
	foe.queue_free()
	arena._put_in_seat(1, was, "helm")
	return out


func _line_gap() -> String:
	var out := ""
	for nm: String in ["Gleaner", "Ranger", "Vanguard"]:
		var was: int = await _board(nm)
		var s: Node = _me
		var at: Vector3 = s.global_position + Vector3(0, 4000, 0)
		var foe: Node = await _foe("Dart", at + Vector3(0, 0, -400))
		foe.set_meta("tutorial_safe", true)
		s.set_meta("tutorial_safe", true)
		_hold = func() -> void:
			s.velocity = Vector3.ZERO
			s.global_position = at
			s.jump_charge = 0.3
			s.jump_note = "EMERGENCY JUMP to Qutir, 16 s left"
			if is_instance_valid(foe):
				foe.global_position = at + Vector3(0, 0, -400)
		for lock: bool in [false, true]:
			if lock:
				_ctl._set_heading_from(s)
				await _wait(0.5)
				await _right_click()
			await _wait(1.5)
			await _snap("line_gap_%s_%s" % [nm.to_lower(), "locked" if lock else "free"])
			var l: Label = _ctl._volley_label
			var gap := INF
			if l.text.contains("EMERGENCY JUMP"):
				var r := l.get_global_rect()
				var own: Rect2 = Clarity.own_ship_now()
				gap = maxf(maxf(own.position.x - r.end.x, r.position.x - own.end.x), maxf(own.position.y - r.end.y, r.position.y - own.end.y))
			print("[hints] %s, locked on %s: '%s', %.0f px from my ship" % [nm, _ctl.pilot_locked(), l.text, gap])
			if out == "" and (gap == INF or gap < 11.0):
				out = "%s, locked %s: the line '%s' stands %.0f px from my ship" % [nm, lock, l.text, gap]
		_hold = Callable()
		s.jump_charge = 0.0
		s.jump_note = ""
		arena.ships.erase(foe.ship_id)
		foe.queue_free()
		arena._put_in_seat(1, was, "helm")
		arena._sync_crew.rpc(arena.crew)
		_me = arena.ships.get(was)
		await _wait(0.5)
	return out


## BLOCKED BY OUR HULL: the pilot does what it says, and the gun is free.
func _blocked() -> String:
	var turns := {"nose down": [Vector3.RIGHT, -1.0], "nose up": [Vector3.RIGHT, 1.0], "turn left": [Vector3.UP, 1.0], "turn right": [Vector3.UP, -1.0]}
	var out := ""
	var seen := {}
	for nm: String in ["Ranger", "Vanguard", "Citadel"]:
		var s: Node = arena.ships[arena.spawn_ship_at(int(_me.team), nm, DesignLib.get_design(nm), _me.global_position + Vector3(0, 3000, 0), 0.0, int(_me.system))]
		s.global_basis = Basis.from_euler(Vector3(0.3, 1.1, 0.2))
		var was: Basis = s.global_basis
		for i in s.types.size():
			if s.ghost[i] or not Defs.MODULES[s.types[i]].has("weapon") or Gunnery.arc_deg(s.types[i]) < 60.0:
				continue
			for k in 24:
				var dir := Vector3.FORWARD.rotated(Vector3.UP, TAU * (k % 8) / 8.0).rotated(Vector3.RIGHT, [-0.5, 0.0, 0.5][k / 8])
				if Gunnery.can_bear(s, i, dir) != "blocked":
					continue
				var order: String = preload("res://scripts/clarity/gun_sight.gd").clears(s, i, dir)
				seen[order] = int(seen.get(order, 0)) + 1
				if order == "":
					continue
				var free := false
				for deg in range(10, 61, 10):
					s.global_basis = was * Basis(turns[order][0], deg_to_rad(deg) * turns[order][1])
					free = free or Gunnery.can_bear(s, i, dir) == ""
				s.global_basis = was
				if not free:
					out = "%s, gun %d: '%s' does not free it" % [nm, i, order]
		arena.ships.erase(s.ship_id)
		s.queue_free()
	print("[hints] blocked guns and what frees them: %s" % [seen])
	return out if out != "" or seen.size() > 1 else "no gun is blocked: %s" % [seen]


## Who fires at us (vision, 29 Dec): one line at the ship that hurts us most, at its
## mark or at its arrow, on nothing one reads; gone when it stops.
func _fires_at_us() -> String:
	var was: int = await _board("Vanguard")
	var ship: Node = _me
	var from: Vector3 = ship.global_position + Vector3(0, 7000, 0)
	var foes: Array[Node] = []
	for n: String in ["Vanguard", "Ranger"]:
		var o: Node = arena.ships[arena.spawn_ship_at(1, n, DesignLib.get_design(n), from + Vector3(0, 0, -300), 0.0, int(ship.system))]
		o.set_meta("bots_gone", true)
		foes.append(o)
	var m: Control = _ctl._markers
	var st := {"way": Vector2.ZERO, "hurt": [100.0, 30.0], "at": Vector3(0, 40, -300), "turn": Basis.IDENTITY, "pull": "", "tall": false}
	_hold = func() -> void:
		if st.tall:
			Clarity.add_block(Rect2(15, 255, 320, 460))
		ship.global_position = from
		ship.velocity = Vector3.ZERO
		ship.global_basis = st.turn
		for k in 2:
			foes[k].velocity = Vector3.ZERO
			if st.hurt[k] > 0.0:
				_ctl._fx.firing[foes[k].ship_id] = [Defs.game_time(), st.hurt[k]]
		var see: Basis = get_viewport().get_camera_3d().global_basis
		foes[0].global_position = from + (st.at if st.way == Vector2.ZERO else see * Vector3(st.way.x, -st.way.y, st.get("deep", 0.1)) * 300.0)
		foes[1].global_position = from + Vector3(110, 60, -320)
		if foes[0].tractor_on != st.pull:
			foes[0].tractor_on = st.pull
	var out := ""
	var bad := func(name: String, where: String) -> String:
		var said: Array = m.fire_said
		print("[fires] %s: %s" % [where, said])
		if said.size() != 1 or not name in str(said[0][0]):
			return "%s: the %s fires at us, and the words are %s" % [where, name, said]
		var r: Rect2 = said[0][1]
		var plate: Rect2 = Clarity.danger_plate if Engine.get_process_frames() - Clarity.danger_plate_frame <= 2 else Rect2()
		if "INCOMING" in where and not Clarity.incoming_now.has_area() or "NOBODY FLIES" in where and not plate.has_area():
			return "%s: it does not stand, nothing was tested" % where
		if m._own.has_area() and (m._own.grow(7.9).intersects(r) or m.near_rings(r, m._own_rings) < 7.9):
			return "%s: the words at %s stand closer than 8 px to my own ship %s or its shields %s" % [where, r, m._own, m._own_rings]
		for b: Rect2 in Clarity.card_windows + [Clarity.incoming_now, plate, Clarity.own_ship_now()]:
			if b.has_area() and b.intersects(r):
				return "%s: the words at %s lie on %s" % [where, r, b]
		if st.pull != "":   # and who holds us, on none of them
			var held: Rect2 = _ctl.walk_hud.held_box
			if _ctl.walk_hud.held_said == "":
				return "%s: a tractor holds us and no chip says it" % where
			for b: Rect2 in [Clarity.incoming_now, plate, r, _ctl.ship_bar.get_global_rect(), _ctl._globe.get_global_rect()]:
				if b.has_area() and b.intersects(held):
					return "%s: '%s' at %s lies on %s" % [where, _ctl.walk_hud.held_said, held, b]
		return "" if get_viewport().get_visible_rect().encloses(r) else "%s: the words at %s leave the picture" % [where, r]
	arena.crew[950] = {"team": ship.team, "ship": ship.ship_id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	for seat: String in ["gun1", "control"]:
		arena._put_in_seat(1, ship.ship_id, seat)
		arena._sync_crew.rpc(arena.crew)
		st.way = Vector2.ZERO
		st.hurt = [100.0, 30.0]
		_ctl._aim_yaw = 0.0
		_ctl._aim_pitch = 0.1
		await _wait(2.5)
		_ctl.plates.now = {}   # who I am has been read
		_ctl.plates.waiting = []
		_ctl._notice.modulate.a = 0.0
		await _wait(0.2)
		await _snap("fires_%s" % seat, true)
		out = bad.call("Vanguard", seat) if out == "" else out
		if seat == "gun1":
			ship.target_id = foes[1].ship_id   # with the target window up
			for k in 16:
				st.way = Vector2.from_angle(TAU * k / 16.0)
				await _wait(0.3)
				if k == 0:
					await _snap("fires_edge", true)
				out = bad.call("Vanguard", "%s, off the picture to %s" % [seat, st.way]) if out == "" else out
			# My target fires, with a part marked, half over the edge: two lines there lay on each other (film, 29 Dec).
			ship.target_id = foes[0].ship_id
			ship.target_module = foes[0].types.size() - 1
			for k in 24:
				st.way = Vector2.RIGHT if k < 12 else Vector2.LEFT
				st.deep = -0.6 - 0.04 * (k % 12)   # from out of the picture into it
				await _wait(0.3)
				if k == 4:
					await _snap("fires_edge_part", true)
				if out == "" and m.part_rect.has_area() and (m.on_edge_words(m.part_rect) or m.fire_said.any(func(f): return f[1].intersects(m.part_rect))):
					out = "%s, way %s, %s: TARGET PART at %s lies on the words %s" % [seat, st.way, st.deep, m.part_rect, m.fire_said]
			st.deep = 0.1
			ship.target_module = -1
			ship.target_id = 0
			# A ship much hurt: its bar has grown up to the globe (QA, 29 Dec: only the arrow stood).
			st.tall = true
			for k in 7:
				st.way = Vector2.from_angle(PI * 0.75 + PI * 0.5 * k / 6.0)
				await _wait(0.4)
				if k == 2:
					await _snap("fires_tall", true)
				out = bad.call("Vanguard", "%s, a tall ship bar, off the picture to %s" % [seat, st.way]) if out == "" else out
			st.tall = false
			st.way = Vector2.ZERO
		# Every way he can stand to a turning ship, with the two plates of the middle.
		for also: String in ["", ", INCOMING", ", NOBODY FLIES"]:
			_ctl._shot_incoming = also == ", INCOMING"
			st.pull = "ship:%d" % ship.ship_id
			if also == ", NOBODY FLIES":
				arena.crew.erase(950)
				await _wait(8.0)   # it takes its time
			for c: Array in [["ahead", Basis.IDENTITY, Vector3(0, 0, -150)], ["behind", Basis.IDENTITY, Vector3(20, 30, 130)], ["climbs", Basis(Vector3.RIGHT, 1.0), Vector3(0, 0, -160)], ["far", Basis.IDENTITY, Vector3(0, 0, -420)],
					["far_banks", Basis(Vector3.UP, 1.4) * Basis(Vector3.BACK, 1.2), Vector3(0, -120, -400)], ["far_under", Basis.IDENTITY, Vector3(60, -330, -200)], ["near", Basis.IDENTITY, Vector3(0, 0, -105)]]:
				if seat == "gun1" and c[0] != "ahead" and c[0] != "behind":
					continue
				st.turn = c[1]
				st.at = c[2]
				await _wait(4.0 if seat == "control" else 1.5)
				if c[0] in ["ahead", "near"]:
					await _snap("fires_%s_%s%s" % [seat, c[0], also.replace(", ", "_").replace(" ", "_").to_lower()], true)
				out = bad.call("Vanguard", "%s, %s%s" % [seat, c[0], also]) if out == "" else out
		_ctl._shot_incoming = false
		st.pull = ""
		arena.crew[950] = {"team": ship.team, "ship": ship.ship_id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
		st.turn = Basis.IDENTITY
		st.at = Vector3(0, 40, -300)
		await _wait(3.0)
		st.hurt = [100.0, 400.0]
		await _wait(0.5)
		out = bad.call("Ranger", seat + ", the other one hurts more") if out == "" else out
		st.hurt = [0.0, 0.0]
		await _wait(_ctl._fx.FIRE_HELD + 0.6)
		if out == "" and not m.fire_said.is_empty():
			out = "%s: nobody fires any more, and it reads %s" % [seat, m.fire_said]
	arena.crew.erase(950)
	for o in foes:
		o.alive = false
		arena.ships.erase(o.ship_id)
		o.queue_free()
	foes.clear()
	await _leave(was)
	return out


## The pilot reads by the same rule as every other seat (vision, 29 Dec): one ship,
## the one that hurts most, the others counted; it stays between two volleys; a ship
## that burns us with a beam array fires at us too, and one that burns past us does not.
func _fires_at_helm() -> String:
	var was: int = await _board("Vanguard")
	var ship: Node = _me
	arena._put_in_seat(1, ship.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	var from: Vector3 = ship.global_position + Vector3(0, 7000, 0)
	var foes: Array[Node] = []
	for n: String in ["Vanguard", "Ranger"]:
		var o: Node = arena.ships[arena.spawn_ship_at(1, n, DesignLib.get_design(n), from + Vector3(0, 0, -300), 0.0, int(ship.system))]
		o.set_meta("bots_gone", true)
		foes.append(o)
	var fx: Node = _ctl._fx
	var split: Control = _ctl._split
	var st := {"hurt": [100.0, 0.0], "at": [Vector3(-60, 60, -250), Vector3(110, 40, -320)], "beam": null, "lock": 0}
	_hold = func() -> void:
		ship.global_position = from
		ship.velocity = Vector3.ZERO
		ship.global_basis = Basis.IDENTITY
		ship.target_id = st.lock
		for k in 2:
			foes[k].velocity = Vector3.ZERO
			foes[k].global_position = from + st.at[k]
			if st.hurt[k] > 0.0:
				fx.firing[foes[k].ship_id] = [Defs.game_time(), st.hurt[k]]
		if st.beam != null:   # as the host sends it
			foes[1].array_mod = 0
			foes[1].array_on = true
			foes[1].array_end = from + st.beam
	var out := ""
	var bad := func(name: String, more: String, where: String) -> String:
		var who: Node = arena.ships.get(fx.fires_most)
		var words: Array = split.fire_words_at
		print("[helm] %s: %s%s, %d words, marked %s, listed %s" % [where, who.mark_name() if who else "nobody", fx.fire_more(), words.size(), split.fire_marked.keys(), split.fire_listed])
		if name == "":
			return "" if who == null and words.is_empty() and split.fire_listed.is_empty() else "%s: nobody fires, and the helm reads otherwise" % where
		if who == null or not name in who.mark_name() or fx.fire_more() != more:
			return "%s: %s fires%s, and the helm has %s%s" % [where, name, more, who, fx.fire_more()]
		if split.fire_marked.size() + split.fire_listed.size() != 1 or not (split.fire_marked.has(who.ship_id) or who.ship_id in split.fire_listed):
			return "%s: the words stand at %s and on the side line for %s" % [where, split.fire_marked.keys(), split.fire_listed]
		return ""
	await _wait(1.5)
	_ctl.plates.now = {}
	_ctl.plates.waiting = []
	out = bad.call("Vanguard", "", "one fires")
	await _snap("helm_one", true)
	st.hurt = [100.0, 60.0]
	await _wait(0.4)
	await _snap("helm_two", true)
	out = bad.call("Vanguard", " · 1 MORE", "two fire") if out == "" else out
	st.lock = foes[0].ship_id
	await _wait(2.0)
	await _snap("helm_target", true)
	out = bad.call("Vanguard", " · 1 MORE", "the target fires") if out == "" else out
	st.at[0] = Vector3(-60, 60, 250)
	st.lock = 0
	await _wait(1.5)
	await _snap("helm_edge", true)
	out = bad.call("Vanguard", " · 1 MORE", "from behind") if out == "" else out
	st.hurt = [100.0, 400.0]
	await _wait(0.4)
	out = bad.call("Ranger", " · 1 MORE", "the other hurts more") if out == "" else out
	# Three alike in turn: a name can be read before the next one comes (QA, 29 Dec).
	var names := []
	for k in 24:
		st.hurt = [900.0, 100.0] if k % 4 < 2 else [100.0, 900.0]
		fx.firing.clear()
		await _wait(0.25)
		if names.is_empty() or names[-1][0] != fx.fires_most:
			names.append([fx.fires_most, Defs.game_time()])
	for k in range(1, names.size() - 1):
		if out == "" and names[k + 1][1] - names[k][1] < fx.NAME_HELD - 0.3:
			out = "a name stands only %.1f s" % (names[k + 1][1] - names[k][1])
	print("[helm] in turn: %d names in 6 s" % names.size())
	st.hurt = [100.0, 900.0]
	await _wait(2.5)
	st.hurt = [0.0, 0.0]
	await _wait(1.4)
	out = bad.call("Ranger", " · 1 MORE", "between two volleys") if out == "" else out
	await _wait(1.4)
	out = bad.call("", "", "they stopped") if out == "" else out
	st.beam = Vector3(0, 0, -ship.radius * 0.8)
	await _wait(0.4)
	await _snap("helm_beam", true)
	out = bad.call("Ranger", "", "a beam burns us") if out == "" else out
	st.beam = Vector3(0, 0, 900)
	await _wait(fx.FIRE_HELD + 0.6)
	out = bad.call("", "", "a beam that goes past us") if out == "" else out
	_hold = Callable()
	foes[1].array_on = false
	for o in foes:
		o.alive = false
		arena.ships.erase(o.ship_id)
		o.queue_free()
	foes.clear()
	await _leave(was)
	return out


## A ship so damaged that its bar reaches the globe, nobody at the helm and a tractor
## on it: who holds us stands beside the globe, never on the plate (QA, 29 Dec).
## Your station is lost and you sit on in it; the count of the air stands big for 3 s
## and for the last 10; SPACE AHEAD as you come near and at every step towards it
## (vision, 29 Dec).
func _seat_gone() -> String:
	var was: int = await _board("Vanguard")
	var ship: Node = _me
	ship.remove_meta("tutorial_safe")
	var out := ""
	var bar: Control = _ctl._volley_bar
	var up := Keybinds.fmt(": [{man}] stand up")
	var lose := func(i: int) -> void:
		ship.lost.resize(ship.types.size())
		ship.hp[i] = 0.0
		ship.ghost[i] = 1
		ship.lost[i] = 1
	arena.crew[950] = {"team": int(ship.team), "ship": ship.ship_id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	for c: Array in [["control", "CONTROL ROOM LOST" + up], ["gun1", "ALL GUNS HERE LOST" + up]]:
		arena._put_in_seat(1, ship.ship_id, c[0])
		arena._sync_crew.rpc(arena.crew)
		await _wait(1.0)
		var before: String = bar.head_now
		if c[0] == "gun1":   # broken first, then shot off: nobody is sent to a gun that is gone (film, 29 Dec)
			for i in ship.types.size():
				if ship.seat_of[i] == c[0]:
					ship.hp[i] = 0.0
			for k in 20:
				if "YOUR STATION IS BROKEN" in _ctl.notice_now():
					break
				await _wait(0.3)
			print("[seat] broken: '%s'" % _ctl.notice_now())
			if out == "" and not "YOUR STATION IS BROKEN" in _ctl.notice_now():
				out = "my gun breaks, and the line says '%s'" % _ctl.notice_now()
		for i in ship.types.size():
			if ship.seat_of[i] == c[0]:
				lose.call(i)
		await _wait(1.0)
		if out == "" and "YOUR STATION IS BROKEN" in _ctl.notice_now():
			out = "%s is gone, and the line still says '%s'" % [c[0], _ctl.notice_now()]
		if out == "" and bar.head_now == c[1] and "YOUR STATION IS LOST" in _ctl.notice_now():
			out = "%s: told at the top and over the key row at once" % c[0]
		for k in 40:
			if bar.head_now == c[1]:
				break
			await _wait(0.5)
		await _snap("seat_gone_" + c[0], true)
		print("[seat] %s: '%s', then '%s'" % [c[0], before, bar.head_now])
		if out == "" and (before == c[1] or bar.head_now != c[1]):
			out = "%s: '%s' stands before it is lost, and '%s' after" % [c[0], before, bar.head_now]
	# The air: a hole in the room of the one gun that is left.
	arena.crew.erase(950)
	var sit := ""
	for i in ship.types.size():   # with fresh air coming no room of hers runs out
		if ship.types[i] == "o2":
			ship.hp[i] = 0.0
	var holes := {}   # as many in the rooms about her as it takes
	var near: Array = ShipInterior.reachable(ship, ShipInterior.seat_tile(ship, "gun2")).keys()
	for n: Vector3i in near:
		holes[n] = 0.0
		ship.breaches = holes
		var ends := Hazards._look_ahead(ship, ShipInterior.seat_tile(ship, "gun2"))
		if ends > 0.0 and ends < 27.0:
			sit = "gun2"
			print("[air] %d holes end it in %.0f s" % [holes.size(), ends])
			break
	ship.breaches = {}
	if sit == "":
		out = "no hole ends the air here"
		sit = "gun2"
	arena._put_in_seat(1, ship.ship_id, sit)
	arena._sync_crew.rpc(arena.crew)
	await _wait(1.0)
	var seat: Vector3i = ShipInterior.seat_tile(ship, sit)
	_hold = func() -> void:
		ship.breaches = holes.duplicate()
	var hud: Control = _ctl.walk_hud
	var looks := []   # [s since the hole, seconds it counts, big]
	var t0 := Defs.game_time()
	while Defs.game_time() - t0 < (60.0 if not looks.is_empty() else 5.0):
		await _wait(0.25)
		if hud.air_drawn.is_empty() or not str(hud.air_drawn[0]).begins_with("NO AIR HERE IN "):
			if not looks.is_empty():
				break
			continue
		looks.append([Defs.game_time() - t0, int(str(hud.air_drawn[0]).get_slice(" IN ", 1)), (hud.air_drawn[2] as Rect2).size.y > 40.0])
		if looks.size() == 2 or looks.size() == 30:
			await _snap("air_%s" % ("big" if looks[-1][2] else "line"), true)
	print("[air] ", looks, " drawn ", hud.air_drawn, " seated ", hud._seated, " seat ", seat, " of ", arena.crew[1].get("seat"), " holes ", ship.breaches, " ends ", Hazards.air_ends(ship, seat, arena.crew[1]), " breath ", hud._breath, " dialog ", Clarity.dialog_open())
	if out == "" and (looks.size() < 20 or looks[0][1] < 16):
		out = "the air ends too soon here: nothing was tested, %s" % [looks]
	for l: Array in looks:
		var want: bool = l[0] - looks[0][0] < 2.7 or l[1] < 10
		if out == "" and l[2] != want and (l[0] - looks[0][0] < 2.7 or l[0] - looks[0][0] > 3.6) and absi(l[1] - 10) > 1:
			out = "%.1f s after the hole NO AIR HERE IN %d s stands %s" % [l[0], l[1], "big" if l[2] else "as a line"]
	_hold = Callable()
	ship.breaches = {}
	# On foot beside a corridor that is gone.
	for t in ship.air:
		ship.air[t] = 100.0
	var me: Dictionary = arena.crew[1]
	me["hp"] = Defs.CREW_HP
	var spot := []   # [my tile, the way]
	for i in ship.types.size():
		if spot.is_empty() and ship.hp[i] > 0.0 and ship.seat_of[i] == "" and not ship.types[i] in Defs.BRAINS and Defs.family(ship.types[i]) != "reactor":
			var there: Vector3i = ship.cells[i]
			for d: Vector3i in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]:
				var here: Vector3i = there + d
				if spot.is_empty() and ShipInterior.walkable(ship, there) and ShipInterior.walkable(ship, here) and ShipInterior.connected(ship, here, there) and not here in ship.cells_of(i):
					lose.call(i)
					spot = [here, ShipInterior.door_mid(ShipInterior.door_key(here, there))]
	_press_key(KEY_F, true)
	await _wait(0.1)
	_press_key(KEY_F, false)
	await _wait(0.6)
	var over: Control = _ctl._crew_overlay
	var tile: Vector3 = ShipInterior.tile_center(spot[0])
	var gap: Vector3 = (tile - spot[1]).normalized()
	var st := {"m": 1.2}
	_hold = func() -> void:
		me["hp"] = Defs.CREW_HP
		_ctl._walk_pos = Vector3(spot[1].x, tile.y, spot[1].z) + Vector3(gap.x, 0, gap.z) * st.m
	var seen := []
	for step: Array in [[1.2, 1.0, true], [1.2, 3.0, false], [1.0, 0.5, true], [1.0, 3.5, false], [0.8, 0.5, true], [1.3, 3.5, false]]:
		st.m = step[0]
		await _wait(step[1])
		var stands: bool = over.space_drawn.any(func(q: String) -> bool: return q.begins_with("SPACE AHEAD"))
		seen.append([step[0], stands])
		if step[1] == 1.0:
			await _snap("space_ahead", true)
		if out == "" and stands != step[2]:
			out = "SPACE AHEAD %s, %.1f m from the hole, after %.1f s; beside it: %s" % ["stands" if stands else "is not there", step[0], step[1], over.space_beside]
	print("[space] ", seen)
	if out == "" and arena.nearest_free_seat(_me, _ctl._walk_pos) == "gun1":
		out = "a gun station that is shot away still offers a seat"
	_hold = Callable()
	arena.crew.erase(950)
	await _leave(was)
	return out


## My gun room is shot off from the ship: no word of leaving while the gun fires; dry,
## the way round outside with its price, or that staying is right; without air at once
## (vision, 29 Dec, specs/shot-off-plan.md).
func _shot_off() -> String:
	var was: int = _me.ship_id
	var out := ""
	var seat := ""
	var tally := []
	for n: String in ["Vanguard", "Ranger", "Bomber", "Reclaimer", "Lancer"]:   # the first ship with a gun room that has a way round
		if not n in DesignLib.names():
			continue
		var id: int = arena.spawn_ship_at(int(_me.team), n, DesignLib.get_design(n), _me.global_position + Vector3(0, 3000, 0), 0.0, int(_me.system))
		await _wait(0.5)
		var s: Node = arena.ships[id]
		for q: String in s.seats():
			if not q.begins_with("gun") or seat != "":
				continue
			var kept := [s.hp.duplicate(), s.ghost.duplicate(), s.lost.duplicate()]
			_cut_loose(s, q)
			await _wait(0.6)
			var goal0 = WayRound._main(s)
			var w: Dictionary = {} if goal0 == null else WayRound.find(s, ShipInterior.seat_tile(s, q), goal0)
			tally.append([n, q, "whole" if w.has("inside") else "none" if w.is_empty() else WayRound.metres(w)])
			if w.has("metres"):
				seat = q
				break
			s.lost.resize(s.types.size())
			for i in s.types.size():
				s.hp[i] = kept[0][i]
				s.ghost[i] = kept[1][i]
				s.lost[i] = kept[2][i] if i < kept[2].size() else 0
			await _wait(0.4)
		if seat != "":
			_me = s
			break
		arena.ships.erase(id)
		s.queue_free()
	print("[cut] %s" % [tally])
	if seat == "":
		return "no gun room of these ships has a way round: %s" % [tally]
	var ship: Node = _me
	var from: Vector3 = ship.global_position + Vector3(0, 5000, 0)
	var foe: Node = arena.ships[arena.spawn_ship_at(1 - int(ship.team), "Vanguard", DesignLib.get_design("Vanguard"), from + Vector3(0, -40, -312), 0.0, int(ship.system))]
	foe.set_meta("bots_gone", true)
	arena.crew[950] = {"team": int(ship.team), "ship": ship.ship_id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	arena._put_in_seat(1, ship.ship_id, seat)
	arena._sync_crew.rpc(arena.crew)
	var tile: Vector3i = ShipInterior.seat_tile(ship, seat)
	var st := {"rounds": true, "way": true, "air": 100.0, "fight": true}
	var rooms: Dictionary = {}
	await _wait(1.0)
	rooms = ShipInterior.reachable(ship, tile)
	var goal = WayRound._main(ship)
	print("[cut] rooms %s, mouths %s, main %s, ways in %s" % [rooms.keys(), WayRound._mouths(ship, rooms), goal, WayRound._mouths(ship, ShipInterior.reachable(ship, goal))])
	_hold = func() -> void:
		ship.global_position = from
		ship.velocity = Vector3.ZERO
		ship.global_basis = Basis.IDENTITY
		foe.velocity = Vector3.ZERO
		foe.global_position = from + Vector3(0, -40, -312 if st.fight else -9000)
		arena.crew[1]["hp"] = Defs.CREW_HP
		for i in ship.types.size():
			if ship.seat_of[i] == seat and i < ship.store.size():
				ship.store[i] = ship.store_max[i] if st.rounds else 0.0
		for t: Vector3i in rooms:
			ship.air[t] = st.air
		for i in ship.types.size():
			if ship.types[i] == "o2":
				ship.hp[i] = 0.0 if st.air < 50.0 else ship.max_hp[i]
		if not st.way:
			WayRound._kept[[ship.ship_id, tile, goal]] = [Defs.game_time(), {}]
	var bar: Control = _ctl._volley_bar
	var hud: Control = _ctl.walk_hud
	var way: Dictionary = WayRound.find(ship, tile, goal)
	print("[cut] way %s" % way)
	if way.is_empty() or way.has("inside"):
		out = "gun 1 is not cut off, or there is no way round: %s" % way
	for c: Array in [["loaded", true, true, 100.0, true, "", ""], ["dry", false, true, 100.0, true, "CUT OFF: [%s] stand up, %s round outside · a shot near you kills", ""],
			["no_way", false, false, 100.0, true, WayRound.STAY, ""], ["no_air", true, true, 3.0, true, "", "stand up, %s round outside · a shot near you kills"],
			["no_air_no_way", true, false, 3.0, true, "", "cut off, no way out: you will respawn"], ["no_air_no_way_dry", false, false, 3.0, true, "CUT OFF: no way out", ""], ["calm", false, true, 100.0, false, "CUT OFF: [%s] stand up, %s round outside", ""]]:
		if out != "":
			break
		st.rounds = c[1]
		st.way = c[2]
		st.air = c[3]
		st.fight = c[4]
		if c[0] == "no_air_no_way":   # it stands big for 3 s only: look while it stands, a slow machine came too late
			for k in 20:
				await _wait(0.1)
				if hud.no_way == true and not hud.air_drawn.is_empty():
					break
		else:
			await _wait(2.0 if st.fight else 14.0)
		var m: String = WayRound.metres(way)
		var want: String = c[5] % [Keybinds.label("man").to_upper(), m] if "%s" in c[5] else c[5]
		var act: String = c[6] % m if "%s" in c[6] else c[6]
		await _snap("cut_" + c[0], true)
		print("[cut] %s: '%s', air %s" % [c[0], bar.head_now, hud.air_drawn])
		if want == "" and bar.head_now.contains("stand up") or want != "" and bar.head_now != want:
			out = "%s: the gun seat reads '%s', not '%s'" % [c[0], bar.head_now, want]
		elif act != "" and (hud.air_drawn.is_empty() or hud.air_drawn[1][1] != act):
			out = "%s: the plate reads %s, not '%s'" % [c[0], hud.air_drawn, act]
		elif "go there" in _ctl.notice_now():
			out = "%s: who cannot go anywhere is told '%s'" % [c[0], _ctl.notice_now()]
		elif c[0].begins_with("no_air_no_way") and hud.no_way != true:
			out = "%s: the air's plate does not know that there is no way" % c[0]
		if out == "" and c[0] == "no_air_no_way":   # then it is one line to the end, off the target
			await _wait(2.0)
			for k in 20:   # by the plate itself, not by the clock: the look before may have come early
				if hud.air_small and "you last" in str(hud.air_drawn):
					break
				await _wait(0.1)
			await _snap("cut_no_air_no_way_line", true)
			print("[cut] later: air %s, small %s" % [hud.air_drawn, hud.air_small])
			if not "you last" in str(hud.air_drawn[0]):
				out = "no air and no way: the line does not say how long you last: %s" % [hud.air_drawn]
			if not hud.air_small or hud.air_drawn[2].size.y > 30.0 or hud.air_drawn[2].end.y > 300.0:
				out = "no air and no way: after 3 s the plate still stands big: %s" % [hud.air_drawn]
	# A hole in this very room and no air: the way home is the one order (QA, 29 Dec).
	if out == "":
		st.fight = true
		st.rounds = true
		st.way = true
		st.air = 3.0
		var holes: Dictionary = ship.breaches
		ship.breaches = {tile: 0.0}
		await _wait(2.0)
		await _snap("cut_hole", true)
		print("[cut] a hole here: '%s', air %s" % [bar.head_now, hud.air_drawn])
		if hud.air_drawn.is_empty() or not "round outside" in str(hud.air_drawn[1][1]):
			out = "a hole in the room that is cut off: the plate says %s" % [hud.air_drawn]
		ship.breaches = holes
		st.air = 100.0
		await _wait(2.0)
	# My gun itself comes off in there: nobody to help, no order to.
	if out == "":
		var kept := [ship.hp.duplicate(), ship.ghost.duplicate(), ship.lost.duplicate()]
		for i in ship.types.size():
			if ship.seat_of[i] == seat and Defs.MODULES[ship.types[i]].has("weapon"):
				ship.hp[i] = 0.0
				ship.ghost[i] = 1
				ship.lost[i] = 1
		await _wait(1.5)
		await _snap("cut_gun_gone", true)
		print("[cut] the gun is gone: '%s', top '%s'" % [bar.head_now, _ctl.notice_now()])
		if "help aboard" in _ctl.notice_now() or not bar.head_now.begins_with("CUT OFF"):
			out = "cut off and my gun gone: '%s' at the top, '%s' at the bar" % [_ctl.notice_now(), bar.head_now]
		for i in ship.types.size():
			ship.hp[i] = kept[0][i]
			ship.ghost[i] = kept[1][i]
			ship.lost[i] = kept[2][i]
		await _wait(1.0)
	# Up: the arrow to the hole, then outside the way in, never back into the same room.
	st.fight = true
	st.rounds = false
	st.way = true
	st.air = 100.0
	await _wait(1.0)
	_press_key(KEY_F, true)
	await _wait(0.1)
	_press_key(KEY_F, false)
	await _wait(1.5)
	await _snap("cut_foot", true)
	var over: Control = _ctl._crew_overlay
	print("[cut] on foot: '%s'" % over.job_said)
	if out == "" and not (over.job_said.begins_with("TO THE H") and over.job_said.ends_with(" round outside" + WayRound.PRICE)):
		out = "on foot in the room that is cut off the arrow says '%s'" % over.job_said
	ship.fires[tile] = 1.0
	await _wait(0.6)
	print("[cut] it burns here: '%s'" % over.job_said)
	if out == "" and "round outside" in over.job_said:
		out = "my own room burns, and the arrow says '%s'" % over.job_said
	ship.fires.erase(tile)
	var cell: Vector3i = way.get("out", [tile, tile])[1]
	arena.eva_start(1, ship.global_transform * (ship.interior.transform * ShipInterior.tile_center(cell)), Vector3.ZERO, ship)
	await _wait(1.0)
	await _snap("cut_outside", true)
	print("[cut] outside: %s at %s, rows %s" % [_ctl.eva_home_word, _ctl.eva_home, _ctl.eva_acts])
	var by: Dictionary = _ctl._eva_entry()
	if out == "" and not (not by.is_empty() and WayRound.leads_home(by.ship, by.tile)) and (_ctl.eva_home == null or not _ctl.eva_home_word in ["IN HERE", "YOUR HATCH"] or _ctl.eva_home_d > WayRound.MOST or _ctl.eva_acts.any(func(a: Array) -> bool: return str(a[1]).begins_with("go in ("))):
		out = "outside the way in is '%s' at %s, and the rows are %s" % [_ctl.eva_home_word, _ctl.eva_home, _ctl.eva_acts]
	_hold = Callable()
	arena.evas.erase(1)
	arena.crew[1].erase("eva")
	arena.crew.erase(950)
	arena.ships.erase(foe.ship_id)
	foe.queue_free()
	await _leave(was)
	return out


## Every part beside this station's room, but no cockpit and no reactor, breaks off.
func _cut_loose(s: Node, seat: String) -> void:
	var mine: int = ShipInterior.seat_part(s, seat)
	s.lost.resize(s.types.size())
	for i in s.types.size():
		if i != mine and not s.types[i] in Defs.BRAINS and Defs.family(s.types[i]) != "reactor" and s.cells_of(i).any(func(c: Vector3i) -> bool: return ShipInterior.NEIGHBOURS.any(func(d: Vector3i) -> bool: return (c + d) in s.cells_of(mine))):
			s.hp[i] = 0.0
			s.ghost[i] = 1
			s.lost[i] = 1


## Dead while my ship flies on: she stands whole in the picture, nothing lies on her,
## every enemy she sees is named beside himself or at the edge, and one she does not
## see is nowhere (vision, 29 Dec).
func _dead_waits() -> String:
	var was: int = await _board("Vanguard")
	var ship: Node = _me
	var from: Vector3 = ship.global_position + Vector3(0, 1500, 0)
	var them: Array[Node] = []
	for k in 3:
		var id: int = arena.spawn_ship_at(1 - int(ship.team), "Vanguard" if k == 0 else "Ranger", DesignLib.get_design("Vanguard" if k == 0 else "Ranger"), from + Vector3(0, 0, -300 - 200 * k), 0.0, int(ship.system))
		arena.ships[id].set_meta("bots_gone", true)
		arena.ships[id].set_meta("tutorial_safe", true)
		them.append(arena.ships[id])
	var place := {"at": Vector3(0, 0, -160), "fires": true, "hidden": false}
	_hold = func() -> void:
		ship.velocity = Vector3.ZERO
		ship.global_position = from
		ship.global_basis = Basis.IDENTITY
		for k in 3:
			them[k].velocity = Vector3.ZERO
		them[0].global_position = from + place.at
		them[1].global_position = from + Vector3(120, 60, 420)
		them[2].global_position = from + (Vector3(-60, 20, -120) if place.hidden else Vector3(0, 9000, 0))
		them[2].cloak = Cloak.HIDDEN if place.hidden else Cloak.OFF
		if arena._respawn_lines.has(ship.ship_id):   # the medbay's clock stands still
			arena._respawn_lines[ship.ship_id].left = 25.0
		arena.crew[1]["pick"] = ship.ship_id
		arena.crew[1]["cool"] = 0.0
		if place.fires:
			_ctl._fx.firing[them[0].ship_id] = [Defs.game_time(), 30.0]
		if place.hidden:
			ship.hp[NearEnd.last_of(ship, "heart")] = ship.max_hp[NearEnd.last_of(ship, "heart")] * 0.24
	await _wait(3.0)
	var out := ""
	var dies := func() -> void:   # the medbay wakes me after 30 s
		arena._kill(1, "air")
		arena._sync_crew.rpc(arena.crew)
		for k in 60:
			if _ctl.waits_at() == ship:
				break
			_ctl._kc_skip = true
			await _wait(0.2)
	await dies.call()
	if _ctl.waits_at() != ship:
		out = "dead, and I look at %s" % [_ctl.dead_watch]
	var m: Control = _ctl._markers
	var heart: int = NearEnd.last_of(ship, "heart")
	print("[waits] heart %d, looks at %s" % [heart, _ctl.dead_watch])
	# The last warning: the fact, white, no order. And whom my ship does not see is nowhere.
	place.hidden = true
	ship.remove_meta("tutorial_safe")
	place.at = Vector3(160, 10, 0)
	ship.set_module_hp(heart, ship.max_hp[heart] * 0.24)
	await _wait(3.0)
	await _snap("waits_reactor", true)
	print("[waits] '%s', warning plate %s, brackets %s, stands '%s', fight %s, at %s, e %s" % [_ctl.notice_now(), _ctl._board_plate(), m._brackets, _ctl.plates.standing, ShipSystems.in_fight(ship, arena), _ctl.waits_at(), NearEnd.of(ship)])
	if out == "" and (not NearEnd.is_line(_ctl.notice_now()) or "\n" in _ctl.notice_now() or _ctl._board_plate()):
		out = "dead, my ship's reactor at 24 %%: '%s', on the %s plate" % [_ctl.notice_now(), "amber" if _ctl._board_plate() else "white"]
	var where := get_viewport().get_camera_3d().unproject_position(them[2].global_position)
	if out == "" and (_ctl.dead_room.foe_id == them[2].ship_id or m.edge_words.any(func(q: Array) -> bool: return "Ranger 3" in str(q[0])) or m._brackets.any(func(b: Rect2) -> bool: return b.get_center().distance_to(where) < 3.0)):
		out = "a cloaked enemy is shown to the dead: %s, %s" % [m._brackets, m.edge_words]
	place.hidden = false
	ship.set_meta("tutorial_safe", true)
	ship.hp[heart] = ship.max_hp[heart]
	for row: Array in [["ahead", Vector3(0, 0, -160)], ["right", Vector3(160, 10, 0)], ["behind", Vector3(0, 10, 160)], ["left_low", Vector3(-120, -90, -40)], ["over", Vector3(10, 150, -30)], ["far", Vector3(200, 40, -420)], ["near", Vector3(-30, 10, -95)]]:
		place.at = row[1]
		await _wait(2.6)
		var cam := get_viewport().get_camera_3d()
		var said: Array = m.fire_said.duplicate()
		print("[waits] %s: own ship %s, foe at %s, says %s, names %s, edge %s" % [row[0], m._own, cam.unproject_position(them[0].global_position), said, m.names_said, m.edge_words])
		await _snap("waits_" + row[0], true)
		if out != "":
			continue
		if not "nobody flies your " in _ctl._hud.text or "WATCHING" in _ctl._hud.text or "PILOT" in _ctl._hud.text:
			out = "%s: the head reads '%s'" % [row[0], _ctl._hud.text]
		elif arena.economy != null and arena.economy.view.hud._notices.any(func(q: Array) -> bool: return str(q[0]).begins_with("HOME:")):
			out = "%s: good news from home in the fight" % row[0]
		elif not Rect2(Vector2.ZERO, m.size).encloses(m._own):
			out = "%s: my ship is not whole in the picture: %s" % [row[0], m._own]
		elif said.is_empty() or not str(said[0][0]).begins_with("FIRING AT YOUR SHIP: Vanguard"):
			out = "%s: the one who fires is told as %s" % [row[0], said]
		for r: Rect2 in m.names_said + said.map(func(q: Array) -> Rect2: return q[1]) + m.edge_words.map(func(q: Array) -> Rect2: return q[1]):
			if out == "" and r.grow(8.0).intersects(m._own):
				out = "%s: words at %s lie on my ship %s" % [row[0], r, m._own]
		if out == "" and m.edge_words.size() + m.names_said.size() < 2:
			out = "%s: two enemies, words %s and at the edge %s" % [row[0], m.names_said, m.edge_words]
	place.fires = false
	_hold = Callable()
	arena.crew[1].dead = 0.0
	arena.crew[1].erase("pick")
	for o in them:
		arena.ships.erase(o.ship_id)
		o.queue_free()
	await _leave(was)
	return out


## The deep scanner shows people: the ship looked into is told as long as it lasts,
## and only the scanning ship's crew sees them (vision, 29 Dec).
func _deep_scan() -> String:
	var was: int = await _board("Vanguard")
	var ship: Node = _me
	var foe: Node = await _foe("Vanguard", ship.global_position + Vector3(0, 0, -300))
	var from: Vector3 = ship.global_position
	var eye: int = foe.types.find("hull")
	var st := {"m": 300.0, "on": true, "pull": ""}
	for s: Node in [ship, foe]:
		s.set_meta("tutorial_safe", true)
	_hold = func() -> void:
		ship.global_position = from
		ship.velocity = Vector3.ZERO
		foe.global_position = from + Vector3(0, 20, -st.m)
		foe.velocity = Vector3.ZERO
		foe.target_id = ship.ship_id if st.on else 0
		foe.tractor_on = st.pull
	var hud: Control = _ctl.walk_hud
	var out := ""
	var words := "DEEP SCAN: %s sees inside your ship" % Sides.word(int(foe.team))
	# [the part, metres, locked, what is said]
	for c: Array in [["scanner", 300.0, true, ""], ["deep_scanner", 300.0, true, words], ["deep_scanner", 800.0, true, ""], ["deep_scanner", 300.0, false, ""]]:
		foe.types[eye] = c[0]
		st.m = c[1]
		st.on = c[2]
		await _wait(1.0)
		print("[scan] %s, %d m, locked %s: '%s'" % [c[0], c[1], c[2], hud.scan_said])
		if out == "" and (hud.scan_said != c[3] or not hud.visible):
			out = "a %s at %d m, locked %s: '%s' stands, not '%s'" % [c[0], c[1], c[2], hud.scan_said, c[3]]
	foe.types[eye] = "deep_scanner"
	st.on = true
	st.m = 300.0
	for where: String in ["helm", "gun1", "control", "on foot"]:
		if where == "on foot":
			_press_key(KEY_F, true)
			await _wait(0.1)
			_press_key(KEY_F, false)
		else:
			arena._put_in_seat(1, ship.ship_id, where)
			arena._sync_crew.rpc(arena.crew)
		for pull: String in ["", "ship:%d" % ship.ship_id]:
			st.pull = pull
			await _wait(1.6)
			await _snap("scan_%s%s" % [where.replace(" ", "_"), "_held" if pull != "" else ""], true)
			var box: Rect2 = hud.scan_box
			print("[scan] %s%s: '%s' at %s, held '%s' at %s" % [where, ", held" if pull != "" else "", hud.scan_said, box, hud.held_said, hud.held_box])
			if out == "" and hud.scan_said != words:
				out = "%s: '%s' stands, not '%s'" % [where, hud.scan_said, words]
			for b: Rect2 in [_ctl.ship_bar.get_global_rect(), Clarity.incoming_now] + ([hud.held_box if hud.held_said != "" else Rect2(), _ctl._globe.get_global_rect()] if where != "on foot" else []) + Clarity.card_windows:
				if out == "" and b.has_area() and b.intersects(box):
					out = "%s: '%s' at %s lies on %s" % [where, words, box, b]
	# The other way round: mine looks in; without the lock nothing is left.
	st.on = false
	st.pull = ""
	var kept: String = ship.types[ship.types.find("hull")]
	var mine: int = ship.types.find("hull")
	ship.target_id = foe.ship_id
	await _wait(0.3)
	if out == "" and _ctl.scanned_target() != []:
		out = "no scanner aboard, and the inside of the target stands open"
	ship.types[mine] = "deep_scanner"
	await _wait(0.3)
	if out == "" and _ctl.scanned_target() != [foe.ship_id, 2]:
		out = "my deep scanner has it locked at 300 m, and sees %s" % [_ctl.scanned_target()]
	ship.target_id = 0
	await _wait(0.3)
	if out == "" and (_ctl.scanned_target() != [] or foe.interior != null and foe.interior.visible and foe._cutaway != -999):
		out = "the lock is gone, and it still stands open"
	ship.types[mine] = kept
	arena.ships.erase(foe.ship_id)
	foe.queue_free()
	await _leave(was)
	return out


func _who_holds() -> String:
	var was: int = await _board("Vanguard")
	var ship: Node = _me
	var foe: Node = await _foe("Vanguard", ship.global_position + Vector3(0, 0, -200))
	foe.set_meta("tutorial_safe", true)
	ship.set_meta("tutorial_safe", true)
	for i in ship.types.size():
		if not Defs.family(ship.types[i]) in ["hull", "armor", "reactor", "guns", "control"] and not ship.types[i] in Defs.BRAINS:
			ship.hp[i] = 0.0
	var from: Vector3 = ship.global_position
	var st := {"at": Vector3(-60, 20, -150)}
	_hold = func() -> void:
		ship.global_position = from
		ship.velocity = Vector3.ZERO
		foe.global_position = from + st.at
		foe.velocity = Vector3.ZERO
		foe.tractor_on = "ship:%d" % ship.ship_id
	var out := ""
	var beside := 0
	var names := 0   # frames in which his name stood too
	for seat: String in ["gun1", "control"]:
		arena._put_in_seat(1, ship.ship_id, seat)
		arena._sync_crew.rpc(arena.crew)
		await _wait(8.5)   # nobody flies: it takes its time
		await _snap("who_holds_" + seat, true)
		var hud: Control = _ctl.walk_hud
		var held: Rect2 = hud.held_box
		var globe: Rect2 = _ctl._globe.get_global_rect()
		var plate: Rect2 = Clarity.danger_plate if Engine.get_process_frames() - Clarity.danger_plate_frame <= 2 else Rect2()
		print("[holds] %s: '%s' at %s, plate %s, bar %s, globe %s" % [seat, hud.held_said, held, plate, _ctl.ship_bar.get_global_rect(), globe])
		beside += int(held.position.x >= globe.end.x)
		if out == "" and (hud.held_said == "" or not plate.has_area()):
			out = "%s: '%s' and the plate %s: nothing was tested" % [seat, hud.held_said, plate]
		for b: Rect2 in [plate, globe, _ctl.ship_bar.get_global_rect(), Clarity.incoming_now]:
			if out == "" and b.has_area() and b.intersects(held):
				out = "%s: '%s' at %s lies on %s" % [seat, hud.held_said, held, b]
		# His own name and the chip never lie on each other, wherever he stands (vision, 29 Dec).
		for at: Vector3 in [Vector3(-60, 20, -150), Vector3(-60, 45, -150), Vector3(-60, 70, -150), Vector3(-45, 90, -150), Vector3(-80, 60, -150), Vector3(-100, 100, -200), Vector3(-30, 60, -150)]:
			st.at = at
			await _wait(0.8)
			held = hud.held_box
			print("[holds] %s, he at %s: chip %s, names %s" % [seat, at, held, _ctl._markers.names_said])
			for q: Rect2 in _ctl._markers.names_said:
				names += 1
				if out == "" and q.intersects(held):
					out = "%s, he at %s: '%s' at %s lies on the name %s" % [seat, at, hud.held_said, held, q]
			if at.y == 70.0:
				await _snap("who_holds_high_" + seat, true)
		st.at = Vector3(-60, 20, -150)
	if out == "" and names < 8:
		out = "his name stood only %d times: the chip was not tested against it" % names
	if out == "" and beside == 0:
		out = "the ship bar never reached the globe: the narrow place was not tested"
	arena.ships.erase(foe.ship_id)
	foe.queue_free()
	await _leave(was)
	return out


## An arrow at the edge lies on no window and no bar, whichever
## side it comes from, and still point that way.
func _hit_marks() -> String:
	var foe: Node = await _foe("Vanguard", _me.global_position + Vector3(0, 0, -240))
	foe.set_meta("tutorial_safe", true)
	_me.set_meta("tutorial_safe", true)
	_me.target_id = foe.ship_id
	await _wait(1.5)
	var hud: Control = _ctl.find_children("*", "Control", true, false).filter(func(n: Node) -> bool: return n.get_script() != null and str(n.get_script().resource_path).ends_with("range_hud.gd"))[0]
	var out := "" if not Clarity.card_windows.is_empty() else "no target window"
	var cam: Camera3D = _ctl._range.main_cam()
	for k in 16:
		if out != "":
			break
		var way := Vector2.from_angle(TAU * k / 16.0)
		await get_tree().process_frame
		var r := Rect2(hud.edge_spot(cam.global_basis * Vector3(way.x, -way.y, 0.0))[0], Vector2.ZERO).grow(hud.HIT_R)
		var on: Array = Clarity.card_windows.filter(func(b: Rect2) -> bool: return b.intersects(r))
		var from: Vector2 = r.get_center() - get_viewport().get_visible_rect().size * 0.5
		if not on.is_empty():
			out = "way %d: the arrow at %s lie on the target window %s" % [k, r, on[0]]
		elif absf(from.angle_to(way)) > 0.35 and (absf(from.angle_to(way)) > 1.3 or from.length() < 300.0):   # (no room that way: round the edge)
			out = "way %d: they stand at %s, off that side" % [k, r]
		print("[hints] arrow to %s at %s" % [way, r.get_center()])
	arena.ships.erase(foe.ship_id)
	foe.queue_free()
	return out


## What is about to hurt you is read over every page that covers the view
## (vision, 29 Dec), and INCOMING before what only hurts.
func _every_page() -> String:
	var econ: Node = arena.economy
	if econ == null:
		return "no yard in this run" if "--economy" in OS.get_cmdline_user_args() else ""
	var hud: Control = econ.view.hud
	var gh: Control = arena.match_rules._hud
	var mb := MatchBuilder.of(arena)
	var foot: Array = []
	var pages := {
		"yard": [func() -> void: hud._yard.open(), func() -> void: hud._yard.visible = false],
		"system_map": [func() -> void: gh.map_mode = 1, func() -> void: gh.map_mode = 0],
		"galaxy_map": [func() -> void: gh.map_mode = 2, func() -> void: gh.map_mode = 0],
		"help": [func() -> void: _ctl._show_help = true, func() -> void: _ctl._show_help = false],
		"sheet": [func() -> void: foot.append(GlanceSheet.open_in_match(_ctl, "flying")), func() -> void: foot.pop_back()._close()],
		"builder": [func() -> void: mb.open(), func() -> void: mb.close()],
		"exchange": [func() -> void: hud._refresh_panel(); hud._panel.visible = true, func() -> void: hud._panel.visible = false]}
	var out := ""
	var s: Node = _me
	s.set_meta("tutorial_safe", true)
	var was: Transform3D = s.global_transform
	var up := maxf(9000.0, GalaxyGen.radius_of(arena.galaxy.system(int(s.system))) * arena.galaxy.PLANE_H * 1.15)   # above the plane, in a big system too
	var home: int = s.system
	var over := Vector3(was.origin.x, arena.galaxy.system(home).offset.y + up, was.origin.z)   # from the plane, wherever an earlier part left the ship
	var at := [over]
	print("[hints] every page from ", was.origin, ", over ", over)
	var seat: Vector3i = ShipInterior.seat_tile(s, "helm")
	var danger := [""]
	_hold = func() -> void:
		s.velocity = Vector3.ZERO
		s.global_position = at[0]
		arena.galaxy.phenomena._alerts.clear()   # (nor one told before this part began)
		for k in arena.galaxy.phenomena._events:   # the star's own flare says nothing in between: the Exchange may stand beside any star
			var ev: Dictionary = arena.galaxy.phenomena._events[k]
			if float(ev.get("next", INF)) < arena._time + 120.0:
				ev.next = arena._time + 400.0
				ev.warned = false
		_ctl._shot_incoming = "shot" in danger[0]
		if "fire" in danger[0]:
			s.fires[seat] = 1.0
		if "air" in danger[0]:
			s.breaches[seat] = 0.0
			s.air[seat] = 0.0
		if "boarder" in danger[0]:
			arena._shot_at_me = [961, s.ship_id, Defs.game_time()]
	# [page, what is staged, how the line begins, whether it counts more]
	var rows: Array = []
	for n: String in pages:
		if n != "exchange":   # you are docked there: nothing hurts by where you are
			rows.append([n, "", "LEAVING THE PLANE", false])
		rows.append([n, "shot", "INCOMING", n != "exchange"])
	rows.append_array([["exchange", "fire", "THIS ROOM: FIRE", false], ["yard", "air", "THIS ROOM: NO AIR", true], ["system_map", "boarder", "BOARDER SHOOTS YOU", true],
		["builder", "fire shot", "THIS ROOM: FIRE", true]])
	if econ.merchants.stations.is_empty():   # a galaxy without an Exchange
		rows = rows.filter(func(row: Array) -> bool: return row[0] != "exchange")
	var top := Vector2.ZERO
	for row: Array in rows:
		if row[0] == "exchange":
			var st: Dictionary = econ.merchants.stations[0]
			at[0] = st.pos + Vector3(120, 0, 0)
			var on: int = int(arena.galaxy.system(int(st.get("sys", 0))).get("station_planet", -1))
			if on >= 0:   # it stands on a world: over it, away from the ground
				var sy: Dictionary = arena.galaxy.system(int(st.sys))
				var under: Vector3 = sy.offset + arena.galaxy.Gen.planet_pos(sy.planets[on], arena.galaxy.phenomena.clock())
				at[0] = st.pos + (st.pos - under).normalized() * 150.0
			arena.galaxy.place(s, int(st.get("sys", 0)), at[0])
		elif s.system != home:
			at[0] = over
			arena.galaxy.place(s, home, at[0])
		danger[0] = row[1]
		if "boarder" in row[1]:   # (not before: with a boarder aboard the builder does not open)
			arena.crew[961] = {"team": 1 - int(s.team), "ship": 0, "seat": "", "walk": s.ship_id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
			arena.avatar_pos[961] = [s.ship_id, ShipInterior.tile_center(seat) + Vector3(0, 0, 9.0), 0.0]
		if row[0] != "builder":
			await _wait(0.6)
		else:   # (it does not open over a burning ship: that comes while it stands)
			danger[0] = ""
			await _wait(0.3)
		pages[row[0]][0].call()
		danger[0] = row[1]
		await _wait(1.0)
		await _snap("page_%s%s" % [row[0], "" if row[1] == "" else "_" + row[1].replace(" ", "_")])
		var said := PageWarn.said
		var r := PageWarn.said_rect
		var form := PageWarn.said_sign
		var burns: bool = mb.burns
		await RenderingServer.frame_post_draw
		var ink := _grey_light(get_viewport().get_texture().get_image(), Rect2(PageWarn.said_at, r.position.y + 4.0, r.end.x - PageWarn.said_at - 8.0, r.size.y - 8.0))
		var news := Clarity.notice_now()
		var cut: Array = _ctl.walk_hud.chips_at.filter(func(q: Rect2) -> bool: return q.intersects(PageWarn.page_now())) + (_ctl._markers.names_said + _ctl._markers.edge_words.map(func(e: Array) -> Rect2: return e[1])).filter(func(q: Rect2) -> bool: return q.intersects(r))
		var under: Array = [_ctl._incoming_back, _ctl._volley_label].filter(func(c: Control) -> bool: return c.is_visible_in_tree() and (not c is Label or c.text != ""))
		pages[row[0]][1].call()
		danger[0] = ""
		s.fires.erase(seat)
		s.breaches.erase(seat)
		s.air[seat] = 100.0
		arena._shot_at_me[2] = -INF
		arena.crew.erase(961)
		arena.avatar_pos.erase(961)
		await _wait(0.4)
		var what: String = "%s, %s" % [row[0], row[1] if row[1] != "" else "above the plane"]
		print("[hints] %s: '%s' at %s" % [what, said, r])
		if out != "":
			continue
		if not cut.is_empty():
			out = "%s: words stick out from under the page or its line at %s" % [what, cut]
		elif not said.begins_with(row[2]) or (" MORE" in said) != row[3]:
			out = "%s: I read '%s'" % [what, said]
		elif form != ("" if row[1] == "" else "triangle" if row[2].begins_with("THIS ROOM") else "octagon"):
			out = "%s: the sign before '%s' is '%s'" % [what, said, form]
		elif row[0] == "builder" and burns != ("fire" in row[1]):
			out = "%s: the builder's strip shows the %s" % [what, "triangle" if burns else "octagon"]
		elif row[1] != "" and ink < 0.9:   # letters in red were dim without colour (vision, 29 Dec)
			out = "%s: the letters of '%s' are only %.2f bright in grey" % [what, said, ink]
		elif not get_viewport().get_visible_rect().encloses(r) or not under.is_empty():
			out = "%s: the line stands at %s, and %s behind the page" % [what, r, under]
		elif news.intersects(r):
			out = "%s: the notice at %s lies on the line at %s" % [what, news, r]
		elif PageWarn.said != "":
			out = "%s: the page is closed, and its line still stands" % what
		elif row[0] in ["system_map", "galaxy_map", "help", "exchange"]:   # one place for these four
			var mid := Vector2(r.get_center().x, r.position.y)
			if top != Vector2.ZERO and absf(mid.y - top.y) > 1.5 or row[0] != "exchange" and top != Vector2.ZERO and mid.distance_to(top) > 1.5:
				out = "%s: the line stands at %s, on the page before at %s" % [what, mid, top]
			top = mid
	_hold = Callable()
	_ctl._shot_incoming = false
	arena.galaxy.place(s, home, was.origin)
	s.global_transform = was
	return out


## A cockpit that is only planned: nobody is sent to it (QA, 29 Dec). On foot and at
## a gun, in the yard and away from it; one that was shot keeps its own words.
func _no_cockpit() -> String:
	var econ: Node = arena.economy
	if econ == null:
		return ""
	var hud: Control = _ctl.walk_hud
	var me: int = multiplayer.get_unique_id()
	var yard: Node = econ.yard_of(int(_me.team))
	var was: int = await _board("Ranger")
	var id: int = _me.ship_id
	_me.global_position = yard.global_position + Vector3(0, yard.radius + 40.0, 0)
	_me.velocity = Vector3.ZERO
	econ.prints.clear()
	econ.set_materials(yard, {"ferrite": 3000.0, "volatiles": 900.0})
	var why: String = RefitYard.order(econ, me, id, DesignLib.get_design("Vanguard"))
	econ._step_prints(0.01)
	_me = arena.ships[id]
	_me.set_meta("tutorial_safe", true)
	if why != "" or not RefitYard.at_work(econ, id):
		return "the yard does not begin: %s, %s" % [why, econ.prints.map(func(j): return j.wait)]
	var helm := ShipInterior.seat_part(_me, "helm")
	for i in _me.types.size():   # all but the bridge stands
		if i != helm:
			_me.set_module_hp(i, _me.max_hp[i])
	var foe: Node = await _foe("Ranger", _me.global_position + Vector3(0, 0, -300))
	foe.set_meta("tutorial_safe", true)
	var out := ""
	var place: String = SeatSwap.place(_me, "helm").to_lower()
	var spot: Vector3 = ShipInterior.open_spot(_me, _me.cells[_me.seat_of.find("gun1")], ShipInterior.tile_center(_me.cells[_me.seat_of.find("gun1")]))
	for row: Array in [["yard", "the yard builds the %s when the shooting stops" % place], ["away", "no %s yet · a dock builds it" % place], ["shot", ""]]:
		if row[0] == "away":
			econ.prints.clear()
			_me.global_position += Vector3(0, 6000, 0)
			foe.global_position = _me.global_position + Vector3(0, 0, -300)
		elif row[0] == "shot":
			_me.set_module_hp(helm, _me.max_hp[helm])
			_me.set_module_hp(helm, 0.0)
		for seat: String in ["foot", "gun"]:
			if seat == "foot":
				arena._put_on_foot(me, id, spot)
			else:
				arena._put_in_seat(me, id, "gun1")
			arena._sync_crew.rpc(arena.crew)
			# Whoever sits down at a gun has it, whatever else is off (vision, 29 Dec).
			var mine := range(_me.types.size()).filter(func(i): return _me.seat_of[i] == "gun1" and _me.hp[i] > 0.0)
			var after := 0.0
			while seat == "gun" and after < 14.0 and not mine.all(func(i): return _me.is_online(i)):
				await _wait(0.1)
				after += 0.1
			if seat == "gun":
				print("[hints] %s: my guns run %.1f s after I sat down, %.1f s without a pilot" % [row[0], after, _me.helm_empty_for])
				if out == "" and after > 0.35:
					out = "%s: I sit at a gun, and it stays off for %.1f s" % [row[0], after]
			await _wait(2.4)
			await _snap("no_cockpit_%s_%s_big" % [row[0], seat])
			await _wait(3.0)
			await _snap("no_cockpit_%s_%s" % [row[0], seat])
			var act: String = hud.air_drawn[1][1] if hud.nobody else "?"
			print("[hints] %s, %s: '%s' (planned %d, in fight %s)" % [row[0], seat, act, _me.ghost[helm], ShipSystems.in_fight(_me, arena)])
			if out == "" and row[1] != "" and hud.nobody and hud.air_drawn[2].size.y > 30.0:
				out = "%s, %s: the plate stays big over the aim" % [row[0], seat]
			if out == "" and row[1] != "" and _me.offline_note("gun1") != "":
				out = "%s, %s: no bridge, and I read '%s'" % [row[0], seat, _me.offline_note("gun1")]
			if out == "" and row[1] != "" and act != row[1]:
				out = "%s, %s: nobody flies and I read '%s'" % [row[0], seat, act]
			if out == "" and row[1] == "" and ("yet" in act or "builds" in act):
				out = "shot, %s: it stood, and I read '%s'" % [seat, act]
	econ.prints.clear()
	arena.ships.erase(foe.ship_id)
	foe.queue_free()
	await _leave(was)
	return out


## A gun a person sits at always fires (SeatFirst): a Beacon whose command deck is
## broken. The price stands at the key, the news once, standing up gives it back.
func _seat_pays() -> String:
	var had := SeatFirst.on
	SeatFirst.on = true
	var was: int = await _board("Beacon")
	var out := await _seat_price()
	arena.crew.erase(961)
	Net.players.erase(961)
	SeatFirst.on = had
	await _leave(was)
	return out


func _seat_price() -> String:
	var s: Node = _me
	var brains := range(s.types.size()).filter(func(i): return s.types[i] in Defs.BRAINS)
	brains.sort_custom(func(a, b): return Defs.MODULES[s.types[a]].cp_supply > Defs.MODULES[s.types[b]].cp_supply)
	s.set_module_hp(brains[0], 0.0)
	s.cp_mode = 2
	Net.players[961] = "Dana"
	arena.crew[961] = {"team": s.team, "ship": s.ship_id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	var gun: int = Array(s.seat_of).find("gun1")
	var stand := func() -> void:
		arena._put_on_foot(1, s.ship_id, ShipInterior.open_spot(s, s.cells[gun], ShipInterior.tile_center(s.cells[gun])))
		arena._sync_crew.rpc(arena.crew)
	stand.call()
	await _wait(1.0)
	var lines := []
	_ctl.said.connect(func(t: String) -> void: lines.append(t))
	var on := func() -> Array: return range(s.types.size()).filter(func(i): return s.hp[i] > 0.0 and s.is_online(i) and CrewDrones.worked(s, i))
	var before: Array = on.call()
	var row := str(_ctl.walk_info.get("acts", []))
	var off := SeatFirst.price(s, "gun1")
	await _snap("seat_price")
	var want := "MAN GUN 1 · switches off " + HelmLines.parts(s, off, true)
	print("[hints] at the gun: %s" % row)
	if off.is_empty() or not want in row or "COMMAND DECK" in row or "TOO FEW" in row:
		return "gun 1 costs %s, and the row reads %s" % [off.map(func(i): return s.types[i]), row]
	Sfx._voices.erase("power_off")
	arena._put_in_seat(1, s.ship_id, "gun1")
	arena._sync_crew.rpc(arena.crew)
	await _wait(0.4)
	var after: Array = on.call()
	var gone := before.filter(func(i): return not i in after)
	var guns := range(s.types.size()).filter(func(i): return s.seat_of[i] == "gun1" and s.hp[i] > 0.0)
	await _wait(0.6)
	await _snap("seat_pays")
	print("[hints] sat down: %s, off %s" % [lines, gone.map(func(i): return s.types[i])])
	if not guns.all(func(i): return s.is_online(i)) or str(gone) != str(off):
		return "at gun 1 the guns run %s, off are %s, the row said %s" % [guns.map(func(i): return s.is_online(i)), gone, off]
	var heard: int = Sfx._voices.get("power_off", []).size()
	print("[hints] what pays for the seat winds down, heard %d times" % heard)
	if heard != 1 and DisplayServer.get_name() != "headless":
		return "sat down, %s went off, and the winding down rang %d times" % [HelmLines.parts(s, off, true), heard]
	if lines.count("GUN 1 ON · %s OFF to pay for it" % HelmLines.parts(s, off, true)) != 1:
		return "sat down, and the news was %s" % [lines]
	stand.call()
	await _wait(0.4)
	if str(on.call()) != str(before):
		return "stood up, and it is not as before: %s, %s" % [on.call(), before]
	# The dearest first, shields always named, only small things under MORE (vision).
	var kind := func(fams: Array, n: int) -> Array: return range(s.types.size()).filter(func(i): return s.types[i] in fams and (s.types[i] != "laser" or s.seat_of[i] == "helm")).slice(0, n)
	for c: Array in [[kind.call(["shield"], 1) + kind.call(["pd"], 4) + kind.call(["laser"], 1) + kind.call(["control"], 1), "1 PILOT GUN, 1 SHIELD AND 5 MORE"],
			[kind.call(["shield"], 4) + kind.call(["pd"], 3), "4 SHIELDS AND 3 POINT DEFENCE"], [kind.call(["shield"], 1), "SHIELD"]]:
		if HelmLines.parts(s, c[0], true) != c[1]:
			return "the price of %s reads '%s', not '%s'" % [c[0].map(func(i): return s.types[i]), HelmLines.parts(s, c[0], true), c[1]]
	# The shields leave nothing for all four seats: gun 3 stays dark, and says so in
	# amber with the way out, before anybody sits down. GUNS FIRST has it run.
	for k in 3:
		Net.players[962 + k] = ["Eli", "Fay", "Gus"][k]
		arena.crew[962 + k] = {"team": s.team, "ship": s.ship_id, "seat": ["gun1", "gun2", "gun4"][k], "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	var out := await _seat_dark(s, lines)
	for k in 3:
		arena.crew.erase(962 + k)
		Net.players.erase(962 + k)
	if out != "":
		return out
	s.cp_mode = 2
	# Dana takes the gun, I fly: P says what comes before its choice, only while it does.
	arena.crew[961].seat = "gun1"
	arena._put_in_seat(1, s.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	await _wait(1.0)
	lines.clear()
	var read := {}
	for k in 4:
		arena.cycle_cp_mode()
		await _wait(0.4)
		var name: String = Defs.CP_MODES[s.cp_mode].name
		var takes: bool = SeatFirst.choice(s) != ""   # only BOARDING gives up what it put first
		var guns_off := range(s.types.size()).filter(func(i): return s.seat_of[i] == "helm" and Defs.MODULES[s.types[i]].has("weapon") and s.hp[i] > 0.0 and not s.is_online(i))
		var why := "" if guns_off.is_empty() else "GUN 1 FIRST" if guns_off[0] in SeatFirst.toll(s).off else "NO COMMAND DECK"
		var head: String = _ctl._volley_bar.head_now
		print("[hints] my own guns off: %d, over the bar '%s'" % [guns_off.size(), head])
		if "GUNS OFF" in head and head != "GUNS OFF: " + why:
			return "my guns are off for %s, and the bar reads '%s'" % [why, head]
		var tile: Dictionary = _ctl.ship_bar._sys.filter(func(g): return str(g.name) == "PILOT GUNS")[0]
		if "GUNS OFF" in head and tile.word != why:
			return "over the gun bar '%s', on the ship bar '%s'" % [head, tile.word]
		read[why] = true
		if takes:
			await _snap("seat_choice")
		print("[hints] P: %s, takes %s, said %s" % [name, takes, lines])
		if lines.any(func(l): return l.begins_with(name + ", after the guns people sit at")) != takes:
			return "P chose %s, the gun takes from it: %s, and it says %s" % [name, takes, lines]
		lines.clear()
	if not read.has("GUN 1 FIRST"):
		return "nowhere did the gun at GUN 1 take my guns: %s" % [read.keys()]
	# Dana stands up: the reason behind it at once.
	arena.crew[961].seat = ""
	arena.crew[961].ship = 0
	arena._sync_crew.rpc(arena.crew)
	await _wait(0.4)
	if "FIRST" in _ctl._volley_bar.head_now:
		return "nobody sits at GUN 1 any more, and the bar reads '%s'" % _ctl._volley_bar.head_now
	return ""


func _seat_dark(s: Node, lines: Array) -> String:
	var gun: int = Array(s.seat_of).find("gun3")
	arena._put_on_foot(1, s.ship_id, ShipInterior.open_spot(s, s.cells[gun], ShipInterior.tile_center(s.cells[gun])))
	arena._sync_crew.rpc(arena.crew)
	# Nobody's gun pays for another person's, whoever sits down in what order.
	s.cp_mode = 2
	var guns := ["gun1", "gun2", "gun3", "gun4"]
	var was: PackedStringArray = s.manned_seats
	for first in 4:
		var sat := PackedStringArray(["helm"])
		var ran := []
		for k in 4:
			sat.append(guns[(first * 3 + k * (3 if first % 2 == 1 else 1)) % 4])
			s.manned_seats = sat
			var now: Array = SeatFirst.hands(s).filter(func(i): return not SeatFirst._plan(s).has(i))
			if not ran.all(func(i): return i in now):
				s.manned_seats = was
				return "they sat down as %s: %s fired, now %s" % [sat, ran, now]
			ran = now
	s.manned_seats = was
	s.cp_mode = 3
	arena._put_in_seat(1, s.ship_id, "gun3")
	arena._sync_crew.rpc(arena.crew)
	await _wait(0.5)
	if SeatFirst.choice(s) != "BOARDING, after the guns people sit at":   # pods pay, too
		return "BOARDING with four gunners: P says '%s', off are %s" % [SeatFirst.choice(s), SeatFirst.toll(s).off.map(func(i): return s.types[i])]
	arena._put_on_foot(1, s.ship_id, ShipInterior.open_spot(s, s.cells[gun], ShipInterior.tile_center(s.cells[gun])))
	arena._sync_crew.rpc(arena.crew)
	for m in [2, 1]:
		s.cp_mode = m
		await _wait(1.0)
		var shields := func() -> Array: return range(s.types.size()).filter(func(i): return Defs.family(s.types[i]) == "shield" and s.is_online(i))
		var up: Array = shields.call()
		var row: Array = _ctl.walk_info.get("acts", []).filter(func(a): return "MAN GUN 3" in str(a[1]))
		print("[hints] gun 3, %s: %s" % [StaysOn.name_of(s), row])
		await _snap("seat_dark" if m == 2 else "seat_guns_first")
		if row.size() != 1 or (m == 2) != (str(row[0][1]) == "MAN GUN 3 · stays off: SHIELDS FIRST, the pilot's P changes it"):
			return "%s: at gun 3 the row reads %s" % [StaysOn.name_of(s), row]
		if str(row[0][0]) == "" or preload("res://scripts/clarity/walk_hud.gd").is_warning_row(str(row[0][1])) != (m == 2):
			return "%s: the row's key or colour is wrong: %s" % [StaysOn.name_of(s), row]
		var tile: Dictionary = _ctl.ship_bar._sys.filter(func(g): return str(g.key) == "gun3")[0]
		if m == 2 and (tile.word != "SHIELDS FIRST" or _ctl.ship_bar._row_tag(tile) != ""):
			return "the ship bar's GUN 3 reads '%s' and '%s'" % [tile.word, _ctl.ship_bar._row_tag(tile)]
		lines.clear()
		arena._put_in_seat(1, s.ship_id, "gun3")
		arena._sync_crew.rpc(arena.crew)
		await _wait(1.0)
		await _snap("seat_dark_sat" if m == 2 else "seat_guns_first_sat")
		var runs := range(s.types.size()).filter(func(i): return s.seat_of[i] == "gun3" and s.hp[i] > 0.0).map(func(i): return s.is_online(i))
		print("[hints] at gun 3, %s: runs %s, bar '%s', said %s" % [StaysOn.name_of(s), runs, _ctl._volley_bar.head_now, lines])
		if runs.has(m == 2) or runs.is_empty():
			return "%s: the guns of gun 3 run: %s" % [StaysOn.name_of(s), runs]
		if m == 2 and (shields.call() != up or not "SHIELDS FIRST" in _ctl._volley_bar.head_now or lines.any(func(l): return l.begins_with("GUN 3 ON"))):
			return "SHIELDS FIRST: shields %s, then %s; the bar says '%s', the news %s" % [up, shields.call(), _ctl._volley_bar.head_now, lines]
		arena._put_on_foot(1, s.ship_id, ShipInterior.open_spot(s, s.cells[gun], ShipInterior.tile_center(s.cells[gun])))
		arena._sync_crew.rpc(arena.crew)
	return ""


func _change_page() -> String:
	var econ: Node = arena.economy
	if econ == null:
		return "nothing to print in this run" if "--economy" in OS.get_cmdline_user_args() else ""
	var me: int = multiplayer.get_unique_id()
	var team := int(_me.team)
	var yard = econ.yard_of(team)
	var page: Control = econ.view.hud._yard
	var was: int = await _board("Ranger")
	var mate: int = arena.spawn_ship_at(team, "Dart", DesignLib.get_design("Dart"), _me.global_position + Vector3(0, 4000, 0), 0.0, int(_me.system))
	econ.prints.clear()
	econ.set_materials(yard, {"ferrite": 3000.0, "volatiles": 900.0})
	econ.order_print(team, "Gleaner", me)
	for _i in 90:
		if not econ.ready_for.is_empty():
			break
		econ._step_prints(1.0)
	if econ.ready_for.is_empty():
		return "the Gleaner is never ready"
	var id: int = econ.ready_for.keys()[0]
	var out := ""
	var click := func(sid: int) -> void:   # where that ship is flown from the page, as a click does it
		page._fly(sid, "helm")
	var foe: Node = null
	_ctl.goal_read = 99.0   # how the match is won has been read: lines take turns, here only this one counts
	_ctl.alone_said[_me.ship_id] = true
	_ctl.plates.waiting.clear()
	_ctl.plates.drop(Objectives.WIN)
	for row: Array in [["cool", "IN "], ["you_fight", "YOU ARE IN A FIGHT"], ["it_fights", "IT IS IN A FIGHT"], ["ready", "FLY IT"]]:
		var st: String = row[0]
		if foe != null:
			arena.ships.erase(foe.ship_id)
			foe.queue_free()
			foe = null
		if st == "you_fight":
			foe = await _foe("Ranger", _me.global_position + Vector3(0, 0, -400))
			foe.set_meta("tutorial_safe", true)
			await _wait(1.5)
		if st == "it_fights":   # the new ship is under fire at the base, and I am far off in peace
			_me.global_position += Vector3(0, 9000, 0)
			foe = await _foe("Ranger", arena.ships[id].global_position + Vector3(0, 0, -250))
			foe.set_meta("tutorial_safe", true)
			arena.ships[id].set_meta("tutorial_safe", true)
			for _k in 90:
				if Respawn.change(arena, me, arena.ships[id]).st == "it_fights":
					break
				await _wait(0.5)
		_ctl.plates.now = {"text": "GLEANER" + Economy.READY_LINE, "rank": TopPlates.OWN, "since": _ctl._plate_t, "until": _ctl._plate_t + 60.0}
		_ctl._ready_told.clear()
		if not st.ends_with("fight") and not st.ends_with("fights"):
			arena.crew[me]["hold"] = 9.0 if st == "cool" else 0.0
			if st == "ready":
				await _wait(1.5)
				arena.crew[me]["hold"] = 0.0
				arena.crew[me]["fights"] = []
		await _wait(0.4)
		var line: String = _ctl.plates.now.get("text", "")
		var want: String = "GLEANER" + (Economy.READY_BARE if "fight" in st else Economy.READY_LINE)
		await _snap("change_line_" + st)
		if out == "" and line != want:
			out = "%s: in flight the line reads '%s'" % [st, line]
		page.fly_said.clear()
		page.open()
		await _wait(0.8)
		await _snap("change_page_" + st)
		var said: String = page.fly_said.get(id, "")
		var others: Array = page.fly_said.keys().filter(func(k: int) -> bool: return k != id)
		var row_said: String = "?" if others.is_empty() else page.fly_said[others[0]]
		print("[hints] %s: line '%s', button '%s', another ship's row '%s'" % [st, line, said, row_said])
		if out == "" and (page.take_said.is_empty() or page.take_said.values().any(func(w: String) -> bool: return "…" in w)):
			out = "%s: a ship's name is cut in TAKE A SHIP: %s" % [st, page.take_said]
		if out == "" and not said.begins_with(row[1]):
			out = "%s: where FLY IT stands the page says '%s'" % [st, said]
		if out == "" and (row_said == "") != (st == "ready") and st != "it_fights":   # (that row's ship may lie at the base, too)
			out = "%s: another ship's row says '%s'" % [st, row_said]
		if st == "cool":
			await _wait(2.0)
			if out == "" and page.fly_said.get(id, "") == said:
				out = "the seconds do not count: '%s'" % said
		click.call(id)
		await _wait(0.6)
		if out == "" and page.visible != (st != "ready"):
			out = "%s: pressed, and the page is %s" % [st, "open" if page.visible else "closed"]
		if out == "" and (int(arena.crew[me].ship) == id) != (st == "ready"):
			out = "%s: pressed, and I sit in ship %d" % [st, arena.crew[me].ship]
		page.visible = false
		await _wait(0.3)
	if foe != null:
		arena.ships.erase(foe.ship_id)
		foe.queue_free()
	if out == "":
		out = await _change_over(page, yard, id)
	econ.prints.clear()
	arena.crew[me]["hold"] = 0.0
	arena.crew[me]["fights"] = []
	arena.ships[mate].queue_free()
	arena.ships.erase(mate)
	arena._put_in_seat(1, was, "helm")
	arena._sync_crew.rpc(arena.crew)
	_me = arena.ships.get(was)
	return out


## In a fight at your own dock (vision, 29 Dec): the page says what the way costs,
## a row refused says why and what works, and on foot the seconds stand at the top.
func _change_over(page: Control, yard: Node, id: int) -> String:
	var me: int = multiplayer.get_unique_id()
	arena._put_in_seat(1, _me.ship_id, "helm")
	for o: Node in arena.ships.values():   # what earlier parts had printed: two alike share a row, and it offers the free one
		if o.team == _me.team and not o.design.get("base", false) and o != _me and o.ship_id != id:
			o.global_position += Vector3(0, -20000, 0)
	# With ships or foes about, the yard lays a finished ship further out than its dock reaches.
	var there: Vector3 = (arena.ships[id].global_position - yard.global_position).normalized() * (yard.radius + EconDefs.DOCK_RANGE * 0.7)
	arena.ships[id].global_position = yard.global_position + there
	arena.ships[id].velocity = Vector3.ZERO
	_me.global_position = yard.global_position + there.rotated(Vector3.UP, 0.6)
	_me.velocity = Vector3.ZERO
	var foe: Node = await _foe("Ranger", _me.global_position + Vector3(0, 0, -400))
	for o in [foe, _me, arena.ships[id]]:
		o.set_meta("tutorial_safe", true)
	arena.crew[960] = {"team": foe.team, "ship": 0, "seat": "", "walk": id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	await _wait(1.5)
	page.fly_said.clear()
	page.open()
	await _wait(0.8)
	var out := ""
	for k in 8:   # the wheel, down to its row
		if page.fly_said.has(id):
			break
		page._take_scroll += 1
		await _wait(0.3)
	if page.fly_said.get(id, "") != "A BOARDER IS ABOARD IT":
		out = "a boarder aboard the ship at the dock, and its row says '%s'" % page.fly_said.get(id, "")
	var hit: Array = page._hits.filter(func(h: Array) -> bool:
		return h[1] is Callable and h[1].get_method() == &"_press_no" and h[1].get_bound_arguments().back() == id)
	if out == "" and hit.is_empty():
		out = "in a fight the ship at your dock is not in the list one sees"
	if not hit.is_empty():
		hit[0][1].call()
	await _wait(0.4)
	await _snap("change_over_refused")
	if out == "" and not page._no_line.contains("Shoot them, then change"):
		out = "refused, and the page says '%s'" % page._no_line
	arena.crew[960].walk = _me.ship_id   # now in the ship I sit in
	await _wait(1.0)
	await _snap("change_over_here")
	if out == "" and (page.dock_head != "A BOARDER IS ABOARD YOUR SHIP: shoot them, then change" or page.take_said.get(id, "") != "Gleaner · take the helm"):
		out = "a boarder aboard my own ship: heading '%s', row '%s'" % [page.dock_head, page.take_said.get(id, "")]
	arena.crew.erase(960)
	await _wait(1.0)
	await _snap("change_over_page")
	if out == "" and not str(page.fly_said.get(id, "")).ends_with("10 s ON FOOT"):
		out = "at the dock in a fight the page says '%s'" % page.fly_said.get(id, "")
	if out == "" and page._no_words(page._no_sid) == page._no_line:
		out = "the boarder is gone, and the page still says '%s'" % page._no_line
	if out == "" and (not id in page._dock_ids or not page._hits.any(func(h: Array) -> bool: return h[0].position.y < 140.0 and h[1] is Callable and h[1].get_method() == &"_fly" and id in h[1].get_bound_arguments())):
		out = "in a fight the ship at your dock does not stand on top of the page"
	page._fly(id, "helm")
	await _wait(1.5)
	await _snap("change_over_on_foot")
	print("[hints] over: %s" % [_ctl.walk_info])
	if out == "" and (page.visible or int(arena.crew[me].walk) != yard.ship_id or not str(_ctl.walk_info).contains("TO YOUR GLEANER IN ")):
		out = "pressed at the dock, and on foot the screen says %s" % [_ctl.walk_info]
	if out == "" and _ctl._crew_overlay.job_said != "":
		out = "on the way, and an arrow says '%s'" % _ctl._crew_overlay.job_said
	await _wait(10.0)
	if out == "" and int(arena.crew[me].ship) != id:
		out = "after the way on foot I sit in %d" % arena.crew[me].ship
	arena.ships.erase(foe.ship_id)
	foe.queue_free()
	return out


## The seat of a mining laser worked by hand: the sight names the piece you look
## at, HOLD CLICK stands only beside ore, the tiles say TOO FAR, a full hold says so.
func _cut_words() -> String:
	var econ: Node = arena.economy
	if econ == null:
		return "nothing to cut in this run" if "--economy" in OS.get_cmdline_user_args() else ""
	var was: int = _me.ship_id
	var rk := -1
	for k in econ.rock_info.size():
		if econ.asteroids.minable(k) and econ.rock_sys(k) == int(_me.system) and econ.asteroids.model(k).ore_left > 3:
			rk = k
			break
	if rk < 0:
		return "no ore at home"
	var d := DesignLib.normalize({"name": "HandCut", "layers": {0: ["h h h h ", "h h h h ", "h h h h ", "h h h h ", "h h h h ", "h h h h ", "h h h h ", "h h h h ", "h H h h ", "T R + T ", "+ + + + "]}})
	d.cells.append(["control_l", 0, 1, 0, "control", "", 0])
	d.cells.append(["mining", -2, 1, -5, "", "", 0])
	d.cells.append(["mining", 1, 1, -5, "", "", 0])
	var c: Vector3 = arena.rocks[rk][0]
	var spot := [c + Vector3(0, 0, float(arena.rocks[rk][1]) + 45.0)]
	var s: Node = arena.ships[arena.spawn_design(int(_me.team), "HandCut", spot[0], 0.0, 0, d, int(_me.system))]
	arena.crew[DANA] = {"team": int(_me.team), "ship": s.ship_id, "seat": "", "walk": 0, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
	Net.players[DANA] = "Dana"
	arena._put_in_seat(DANA, s.ship_id, "helm")
	arena._put_in_seat(1, s.ship_id, "control")
	arena._sync_crew.rpc(arena.crew)
	_me = s
	s.set_meta("tutorial_safe", true)
	_hold = func() -> void:
		s.velocity = Vector3.ZERO
		s.ang_velocity = Vector3.ZERO
		s.global_position = spot[0]
		s.global_basis = Basis.IDENTITY
	await _wait(1.5)
	var sight: Control = _ctl.find_child("GunSight", true, false)
	var look := func(at: Vector3) -> void:
		var v: Vector3 = (at - get_viewport().get_camera_3d().global_position).normalized()
		_ctl._aim_yaw = atan2(-v.x, -v.z)
		_ctl._aim_pitch = asin(clampf(v.y, -1.0, 1.0))
	var out := ""
	var name_is: String = str(EconDefs.ore_info(str(econ.rock_info[rk].material)).name).to_upper()
	var m: Dictionary = econ.asteroids.model(rk)
	# A rock nobody has cut stands in one piece and has one word; held, it opens.
	look.call(c)
	await _wait(1.5)
	await _snap("cut_seat_whole")
	if sight.cut_now.get("word", "") != name_is:
		out = "a whole %s rock reads %s" % [name_is, sight.cut_now]
	var told := ["", ""]   # what stands over the tiles while the button is held, and after it
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		Input.parse_input_event(e)
		for _k in 24 if down else 2:   # (a bright piece takes longer, and a loaded machine too)
			await _wait(0.5)
			if down and _k == 1:
				await _snap("cut_seat_by_hand")
				told[0] = sight.cut_now.get("head", "")
			if econ.asteroids._views.has(rk) and _k > 1:
				break
	told[1] = sight.cut_now.get("head", "")
	print("[hints] over the tiles: %s" % [told])
	if out == "" and told != [sight.BY_HAND, ""]:
		out = "held and let go, over the tiles stands %s" % [told]
	if out == "" and not econ.asteroids._views.has(rk):
		out = "held for 12 s and the rock is still whole"
	for want in [1, 0]:   # a bright piece, then a grey one
		var got := -1
		var sees := func(j: int) -> bool:
			var eye: Vector3 = get_viewport().get_camera_3d().global_position
			var hit: Array = HandCut.under(arena, s, eye, (econ.asteroids.world_of(rk, j) - eye).normalized())
			return hit.size() == 2 and hit[0] is int and hit[0] == rk and m.ore[hit[1]] == want
		var tries := 0
		for j in m.ore.size():
			if m.alive[j] == 0 or m.ore[j] != want or not sees.call(j):
				continue
			got = j
			for _k in 12:   # the view swings there, and the eye with it: another piece can come before this one
				look.call(econ.asteroids.world_of(rk, got))
				await _wait(0.1)
			tries += 1
			if sees.call(j) or tries > 5:
				break
		if got < 0:
			out = out if out != "" else "no %s piece in sight" % ["grey", "bright"][want]
			break
		for _k in 12:   # the view swings there, and the eye with it
			look.call(econ.asteroids.world_of(rk, got))
			await _wait(0.1)
		await _wait(0.4)
		await _snap("cut_seat_" + ["grey", "bright"][want])
		print("[hints] %s piece: %s, keys %s" % [["grey", "bright"][want], sight.cut_now, sight.keys_now.map(func(k: Array) -> String: return "%s %s" % [k[0], k[1]])])
		if sight.cut_now.get("word", "") != [ "no ore", name_is][want] or sight.cut_now.ready != (want == 1):
			out = "a %s piece under the sight reads %s" % [["grey", "bright"][want], sight.cut_now]
		elif not sight.keys_now.any(func(k: Array) -> bool: return k[0] == "HOLD CLICK" and (k[2] == 1.0) == (want == 1)):
			out = "beside ore the key row has no HOLD CLICK: %s" % [sight.keys_now]
		if out != "":
			break
	var full_now := [false]
	var stay := _hold
	_hold = func() -> void:
		stay.call()
		var e: Array = econ.view.snap.get("ships", {}).get(s.ship_id, [])
		if full_now[0] and e.size() > 14:
			e[14] = true
	for row: Array in [["beside the rock", 45.0, 1.0, "", false], ["400 m away", 400.0, 0.0, "TOO FAR", false]]:
		if out != "":
			break
		# Far off: on the side where no other rock with ore is in the lasers' reach.
		for way: Vector3 in [Vector3.BACK, Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN, Vector3.FORWARD]:
			spot[0] = c + way * (float(arena.rocks[rk][1]) + row[1])
			if row[2] == 1.0 or not range(econ.rock_info.size()).any(func(k: int) -> bool: return GunCut._ore(econ, s, k) and spot[0].distance_to(arena.rocks[k][0]) - float(arena.rocks[k][1]) < EconDefs.MINING_RANGE + 40.0):
				break
		await _wait(0.6)
		look.call(c if row[2] == 0.0 else c + Vector3(0, 4000, 0))
		await _wait(0.8)
		await _snap("cut_seat_" + str(row[0]).replace(" ", "_"))
		var key: bool = sight.keys_now.any(func(k: Array) -> bool: return k[0] == "HOLD CLICK")
		print("[hints] %s: %s, HOLD CLICK %s" % [row[0], sight.cut_now, key])
		if sight.cut_now.word != "" or sight.cut_now.tile != row[3] or key != row[4]:
			out = "%s the seat reads %s, HOLD CLICK %s" % [row[0], sight.cut_now, key]
		# Pressed where no laser can answer: the dry click, and only there.
		for why: String in ["", "OFF", "HOLD FULL"] if row[2] == 1.0 else [""]:
			look.call(c)
			if why == "OFF":
				for i: int in HandCut.lasers(s):
					s.ion_t[i] = 4.0
			full_now[0] = why == "HOLD FULL"
			await _wait(0.8)
			var before: int = RefusedShot.refused
			for down in [true, false]:
				var e := InputEventMouseButton.new()
				e.button_index = MOUSE_BUTTON_LEFT
				e.pressed = down
				Input.parse_input_event(e)
				await _wait(0.3)
			var dry: int = RefusedShot.refused - before
			print("[hints] pressed %s, %s: %s, %d dry clicks" % [row[0], why, sight.cut_now, dry])
			if out == "" and dry != int(why != "" or row[2] == 0.0):
				out = "%s, %s, pressed: %d dry clicks" % [row[0], why, dry]
			full_now[0] = false
			for i: int in HandCut.lasers(s):
				s.ion_t[i] = 0.0
			if why == "" and row[2] == 1.0:   # the hold fills under a held button, twice in one hold
				look.call(c)
				await _wait(0.8)
				var rung: int = RefusedShot.hold_told
				before = RefusedShot.refused
				var counts := []
				for step: Array in [[true, false], [true, true], [true, false], [true, true], [false, true], [false, false]]:
					var e := InputEventMouseButton.new()
					e.button_index = MOUSE_BUTTON_LEFT
					e.pressed = step[0]
					if step[0] != Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
						Input.parse_input_event(e)
					full_now[0] = step[1]
					await _wait(0.5)
					counts.append(RefusedShot.hold_told - rung)
				print("[hints] the hold fills while held: told %s, dry clicks %d" % [counts, RefusedShot.refused - before])
				if out == "" and (counts != [0, 1, 1, 1, 1, 1] or RefusedShot.refused != before):
					out = "the hold fills while held: told %s" % [counts]
	var far_off: Vector3 = spot[0]
	# With a gun at the same seat: beside a rock it cuts, with an enemy near it shoots.
	var t: Node = arena.ships[arena.spawn_ship_at(int(_me.team), "Tandem", DesignLib.get_design("Tandem"), c + Vector3(0, 60, float(arena.rocks[rk][1]) + 60.0), 0.0, int(_me.system))]
	t.set_meta("tutorial_safe", true)
	s.global_position += Vector3(0, 2500, 0)
	spot[0] = s.global_position
	arena._put_in_seat(DANA, t.ship_id, "helm")
	arena._put_in_seat(1, t.ship_id, "control")
	arena._sync_crew.rpc(arena.crew)
	_me = t
	var at_rock: Vector3 = t.global_position
	_hold = func() -> void:
		t.velocity = Vector3.ZERO
		t.ang_velocity = Vector3.ZERO
		t.global_position = at_rock
		t.global_basis = Basis.IDENTITY
	# One switch for the button and its words (vision, 29 Dec): ore under the sight is
	# cut, an enemy there is shot at, also with the rock behind it.
	var press := func(secs: float) -> int:
		var before: int = _ctl._volley
		for down in [true, false]:
			var e := InputEventMouseButton.new()
			e.button_index = MOUSE_BUTTON_LEFT
			e.pressed = down
			Input.parse_input_event(e)
			await _wait(secs if down else 0.3)
		return int(_ctl._volley) - before
	var over := at_rock + Vector3(0, 60, -200)
	var under := at_rock + Vector3(0, -90, 180)
	var ore_at := func() -> Vector3:   # a piece the lasers still have before them
		var eye: Vector3 = get_viewport().get_camera_3d().global_position
		for j in m.ore.size():
			if m.alive[j] == 1 and m.ore[j] == 1 and HandCut.under(arena, t, eye, (econ.asteroids.world_of(rk, j) - eye).normalized()) == [rk, j]:
				return econ.asteroids.world_of(rk, j)
		return c
	for row: Array in [["nobody", null, c, true, true], ["enemy behind and below", under, c, true, true], ["looking at it", under, under, false, false],
			["enemy ahead and above", over, c, true, true], ["looking at it ahead", over, over, false, true], ["enemy before the rock", at_rock.lerp(c, 0.4), c, false, false]]:
		if out != "":
			break
		var foe: Node = null
		if row[1] != null:
			foe = await _foe("Ranger", row[1])
			foe.set_meta("tutorial_safe", true)
		await _wait(1.0)
		var spot_at: Vector3 = row[2]
		for _k in 14:
			if row[2] == c:
				spot_at = ore_at.call()
			look.call(spot_at)
			await _wait(0.1)
		await _snap("cut_seat_gun_" + str(row[0]).replace(" ", "_"))
		var bar: Control = _ctl._volley_bar
		var keys: Array = sight.keys_now.filter(func(k: Array) -> bool: return k[0].ends_with("CLICK") and not k[0].contains("RIGHT")).map(func(k: Array) -> Array: return [k[1], float(k[2])])
		var shown := [sight.cut_now.duplicate(), bar.tiles_now.duplicate(), bar.head_now]
		await _wait(5.0)   # a gun has loaded again
		look.call(spot_at)
		var shots: int = await press.call(2.0)
		print("[hints] Tandem, %s: %s, keys %s, held 2 s: %d volleys" % [row[0], shown, keys, shots])
		var says_cut: bool = keys.any(func(k: Array) -> bool: return k[0] == "cut")
		if row[3] != says_cut or row[3] != shown[1].is_empty() or row[3] == (shots > 0 if row[4] else not row[3]):
			out = "Tandem, %s: keys %s, gun tiles %s, %d volleys" % [row[0], keys, shown[1], shots]
		elif not row[3] and (shown[2].contains("READY - CLICK") != row[4] or keys.any(func(k: Array) -> bool: return (k[1] == 1.0) != row[4])):
			out = "Tandem, %s: the bar says '%s', keys %s" % [row[0], shown[2], keys]
		elif not row[4] and not row[3] and (shown[1].values().any(func(w: String) -> bool: return "BLOCKED" in w) or Clarity.gun_why == "blocked") != ("BLOCKED" in shown[2]):   # one reason (29 Dec: OUT OF ARC over BLOCKED BY OUR HULL)
			out = "Tandem, %s: the bar says '%s', the sight says '%s'" % [row[0], shown[2], Clarity.gun_why]
		if foe != null:
			arena.ships.erase(foe.ship_id)
			foe.queue_free()
	# Ore out of reach is ore all the same: a dry click, no volley. Beside it the gun fires.
	_hold = func() -> void:
		t.velocity = Vector3.ZERO
		t.ang_velocity = Vector3.ZERO
		t.global_position = far_off
		t.global_basis = Basis.IDENTITY
	var near_piece := func() -> Vector3:   # its middle may be cut away by now: the piece nearest to the eye
		var eye: Vector3 = get_viewport().get_camera_3d().global_position
		var best: Vector3 = c
		var d2 := INF
		for j in m.ore.size():
			var p: Vector3 = econ.asteroids.world_of(rk, j)
			if m.alive[j] == 1 and eye.distance_squared_to(p) < d2:
				d2 = eye.distance_squared_to(p)
				best = p
		return best
	for at_ore: bool in [true, false]:
		if out != "":
			break
		await _wait(5.0)
		for _k in 10:
			look.call(near_piece.call() if at_ore else far_off + Vector3(0, 4000, 0))
			await _wait(0.1)
		await _snap("cut_seat_gun_far_" + ("ore" if at_ore else "sky"))
		var dry: int = RefusedShot.refused
		var shots: int = await press.call(2.0)
		dry = RefusedShot.refused - dry
		print("[hints] Tandem 400 m off, at ore %s: %s, %d volleys, %d dry clicks" % [at_ore, sight.cut_now, shots, dry])
		if (shots == 0) != at_ore or dry != int(at_ore) or (sight.cut_now.get("tile", "") == "TOO FAR") != at_ore:
			out = "Tandem 400 m off, at ore %s: %s, %d volleys, %d dry clicks" % [at_ore, sight.cut_now, shots, dry]
		if out == "" and sight.cut_now.get("crowded", false):
			out = "TOO FAR runs into MINING LASER on its tile"
	_hold = Callable()
	arena.crew.erase(DANA)
	Net.players.erase(DANA)
	_me = arena.ships.get(was)
	arena._put_in_seat(1, was, "helm")
	arena._sync_crew.rpc(arena.crew)
	s.alive = false
	arena.ships.erase(s.ship_id)
	s.queue_free()
	return out


## The dock's pages in the goods one holds (vision, 29 Dec): a card's price in
## Ferrite and Volatiles, a free ship says that it is free, an empty hold says so
## once, and a contract that is done stays 10 s as "DONE: +99 Scrip".
func _dock_words() -> String:
	var econ: Node = arena.economy
	if econ == null:
		return "no yard in this run" if "--economy" in OS.get_cmdline_user_args() else ""
	var hud: Control = econ.view.hud
	var y: Control = hud._yard
	var was := Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await _wait(0.6)
	y.open()
	var out := ""
	y.category = "Offensive"
	y._user_picked = true
	y.selected = y._designs("Offensive")[0]
	for _k in 40:
		if y._facts.has("Dart"):
			break
		await _wait(0.1)
	var dart := float(y._quote_of(_me.team, "Dart").cost.ferrite)   # (its price is another on another home)
	for rich: bool in [false, true]:
		econ.set_materials(econ.team_bases(_me.team)[0], {"ferrite": 1100.0 if rich else dart + 10.0, "volatiles": 100.0})
		y.category = "Offensive"
		y._user_picked = true
		y.selected = y._designs("Offensive")[0]
		y.price_said.clear()
		await _wait(1.2)
		await _snap("dock_yard_%s" % ("rich" if rich else "poor"), true)
		var have: Dictionary = econ.team_refined(_me.team)
		if y.price_said.is_empty():
			return "no card says its price"
		for n: String in y.price_said:
			var said: Array = y.price_said[n]
			var cost: Dictionary = y._quote_of(_me.team, n).cost
			if not said[1] or said[0].is_empty():
				out = "the price on the card of %s does not fit (%s)" % [n, said]
			for m: String in cost:
				if float(cost[m]) > 0.0 and said[0].get(m, []) != [Items.num(cost[m]), float(have.get(m, 0.0)) + 0.5 < float(cost[m])]:
					out = "%s costs %s, its card says %s with %s in the store" % [n, cost, said[0], have]
			for m: String in said[0]:   # amber alone says nothing to somebody who does not see it
				if said[0][m][1] and not y.short_said.has(said[0][m][0]):
					out = "%s of %s short: %s, and on a plate: %s" % [said[0][m][0], m, said[0][m][1], y.short_said.keys()]
		if y.short_said.has(y.price_said["Dart"][0].ferrite[0]):
			out = "the Dart's Ferrite is there, and stands on the plate of what is short"
		print("[hints] the cards' prices: ", y.price_said)
	y.selected = "Ravager"
	await _wait(0.4)
	await _snap("dock_yard_short", true)
	var right: Array = y.short_said.values().filter(func(p: Rect2) -> bool: return p.position.x > y.W - 282.0)
	if out == "" and right.size() < 1:
		out = "the Ravager is short of goods, and the right side of the page marks none"
	# The Deep survey stands there only once it can be bought (an earlier part may have left the enemy with few ships).
	if out == "" and (y.cats_said.filter(func(c: String) -> bool: return c != y.SURVEY).back() != y.MARKET or y.cats_said[0] != "Farming" or (y.SURVEY in y.cats_said) != y._survey_open(int(_me.team))):
		out = "the left column is %s" % [y.cats_said]
	var least: String = y.cheapest()
	print("[hints] cheapest that fights and jumps: ", least)
	var worth := func(n: String) -> float: return econ.quote(_me.team, n).value
	for cat: String in y.CATEGORY_ORDER:
		for n: String in y._designs(cat):
			if least in y._designs(cat):
				y.category = cat
				y.selected = least
			if out == "" and not cat in ["Boarding", "Frame"] and y._fights_and_jumps(DesignLib.get_design(n)) and worth.call(n) < worth.call(least) - 0.5:
				out = "%s costs %.0f and %s %.0f, and that one is called the cheapest" % [n, worth.call(n), least, worth.call(least)]
	await _wait(0.4)
	await _snap("dock_yard_cheapest", true)
	var home: Node = arena.match_rules.home_base(int(_me.team))
	var start: Vector3 = _me.global_position
	var straight: Basis = _me.global_basis
	_hold = func() -> void:   # docked, for Your base
		_me.velocity = Vector3.ZERO
		_me.ang_velocity = Vector3.ZERO
		_me.global_transform = Transform3D(straight, home.global_position + Vector3(0, home.radius + 60.0, 0))
	await _wait(2.0)
	var near: Array = y.nearest_exchange(hud.view.snap.get("merchants", {}).get("stations", []), econ.team_bases(int(_me.team)), econ)
	if not near.is_empty():   # the board beside the ships, docked: LOAD, or why not
		var on = Net.settings.get("contract_board", true)
		Net.settings.contract_board = true
		for st: Dictionary in econ.merchants.stations:
			if st.name == near[0][0]:
				st.quests = [{"id": 900, "kind": "deliver", "item": "ferrite", "n": 90.0, "reward": 198.0, "until": econ.time + 300.0, "text": "Deliver 90 Ferrite here"}]
		y.category = "Allrounder"
		for full: bool in [false, true]:
			Storage.current.store(_me.ship_id).clear()
			if full:
				for m: String in ["volatiles", "shells", "rockets"]:
					Storage.current.put(_me, m, 9999.0)
			await _wait(1.5)
			await _snap("dock_yard_docked_%s" % ("full" if full else "empty"), true)
			var can: String = econ.load_why(_me, "ferrite", 90.0)
			print("[hints] the board, docked, hold %s: %s (%s)" % ["full" if full else "empty", y.load_said, can])
			if out == "" and y.load_said != ["LOAD" if can == "" else "no room aboard"]:
				out = "the board says %s where the rule says '%s'" % [y.load_said, can]
		Net.settings.contract_board = on
		Storage.current.store(_me.ship_id).clear()
	for page: String in [y.BASE_KIT, y.YOUR_BASE, y.MARKET]:
		if page in y.cats_said:
			y.category = page
			await _wait(0.4)
			await _snap("dock_%s" % page.to_lower().replace(" ", "_"), true)
	_hold = Callable()
	_me.global_position = start
	y.category = "Offensive"
	var rows: Array = y.take_rows(arena, _me.team, _me.ship_id, hud.view.snap.get("parked", []))
	if rows.any(func(q: Dictionary) -> bool: return not " · you " in q.text):
		out = "a ship to take has another form: %s" % [rows.map(func(q: Dictionary) -> String: return q.text)]
	print("[hints] to take: ", rows.map(func(q: Dictionary) -> String: return q.text))
	y.visible = false
	# The Exchange: nothing aboard, then the goods of a contract.
	var from: Transform3D = _me.global_transform
	var sys: int = _me.system
	var k := 0
	var st: Dictionary = econ.merchants.stations[k]
	arena.galaxy.place(_me, int(st.get("sys", 0)), st.pos + Vector3(120, 0, 0))
	_me.velocity = Vector3.ZERO
	Storage.current.store(_me.ship_id).clear()
	st.quests = [{"id": 901, "kind": "deliver", "item": "ferrite", "n": 45.0, "reward": 99.0, "until": econ.time + 300.0, "text": "Deliver 45 Ferrite here"}]
	hud.contracts_done.clear()
	await _wait(1.5)
	hud._panel.visible = true
	hud._refresh_panel()
	await _wait(1.0)
	var words := func() -> Array:
		return hud._list.find_children("*", "Label", true, false).filter(func(l: Label) -> bool: return not l.is_queued_for_deletion()).map(func(l: Label) -> String: return l.text)
	await _snap("dock_exchange_empty", true)
	var page: Array = words.call()
	if out == "" and (page.count(hud.HOLD_EMPTY) != 1 or "none aboard" in page):
		out = "an empty hold: %s" % [page]
	if out == "" and (not "0 of 45 aboard" in page or not hud.EXCHANGE_LINE in page):
		out = "the Exchange says %s" % [page]
	Storage.current.put(_me, "ferrite", 60.0)
	var t := Defs.game_time()
	var seen := -1.0
	var gone := -1.0
	var shot := false
	while Defs.game_time() - t < 18.0 and gone < 0.0:
		page = words.call()
		var here: bool = page.any(func(w: String) -> bool: return "DONE: +99 Scrip" in w)
		if here and seen < 0.0:
			seen = Defs.game_time()
		if seen >= 0.0 and not shot and Defs.game_time() - seen > 2.0:
			shot = true
			await _snap("dock_exchange_done", true)
			var brings: Array = hud._list.find_children("*", "Button", true, false).filter(func(b: Button) -> bool: return not b.is_queued_for_deletion()).map(func(b: Button) -> String: return b.text)
			if out == "" and (brings.is_empty() or brings.any(func(w: String) -> bool: return not w.ends_with(" Scrip"))):
				out = "a button at the Exchange does not say what it brings: %s" % [brings]
			if out == "" and hud.HOLD_EMPTY in page:
				out = "15 Ferrite aboard, and the page calls the hold empty"
		if seen >= 0.0 and not here and Defs.game_time() - seen > 0.5:
			gone = Defs.game_time()
		await _wait(0.2)
	print("[hints] DONE stood %.1f s" % (gone - seen))
	if out == "" and (seen < 0.0 or gone < 0.0 or absf(gone - seen - hud.DONE_STAYS) > 2.5):
		out = "a finished contract stood %.1f s on the page (first seen %.1f): %s" % [gone - seen, seen, page]
	hud._panel.visible = false
	Input.mouse_mode = was
	arena.galaxy.place(_me, sys, from.origin)
	_me.global_transform = from
	return out


## A line of the cruise keeps 8 px from your own ship, the clone tank on its
## cockpit too, in either state of the way out (vision, 29 Dec).
func _mast() -> String:
	var was: Vector3 = _me.global_position
	var up: Vector3 = was + Vector3(0, 9000, 0)
	var id: int = arena.spawn_design(int(_me.team), "Dart", up, 0.0, 0, {}, int(_me.system))
	var s: Node = arena.ships[id]
	var old: int = _me.ship_id
	var out := ""
	if s.get("_tank") == null:
		return "a Dart without its clone tank proves nothing"
	arena._put_in_seat(1, id, "helm")
	arena._sync_crew.rpc(arena.crew)
	_me = s
	_me.set_meta("tutorial_safe", true)
	_hold = func() -> void:
		s.velocity = Vector3.ZERO
		s.global_position = up
		s.cruise = true
		s.cruise_state = 2
		ClearWay.active = true
		ClearWay.crawl = true
		ClearWay.kind = "nebula"
		ClearWay._seen_in = Defs.game_time()
	await _wait(3.0)
	await _snap("mast", true)
	var l: Control = _ctl._volley_label
	var own := Clarity.own_ship_now()
	var cam: Camera3D = _ctl._split._cams[0]
	var top: Vector2 = _ctl._split._project(0, s._tank.global_transform * Vector3(0, CloneTank.TALL, 0))
	var line := Rect2(l.global_position, l.size)
	print("[hints] the line '%s' %s, own ship %s, top of its tank %s" % [l.text, line, own, top])
	if not "CRUISE SLOWED" in l.text:
		out = "the line about the slowed cruise is missing: '%s'" % l.text
	elif not own.grow(1.0).has_point(top):
		out = "the box of my own ship %s ends below its clone tank %s" % [own, top]
	elif own.grow(7.5).intersects(line):
		out = "'%s' %s touches my own ship %s" % [l.text, line, own]
	_hold = Callable()
	ClearWay.clear()
	s.cruise = false
	_me = arena.ships[old]
	arena._put_in_seat(1, old, "helm")
	arena._sync_crew.rpc(arena.crew)
	s.alive = false
	arena.ships.erase(id)
	s.queue_free()
	await _wait(0.5)
	return out


## A deck has the builder's name aboard too: CREW DECK, DECK +1, DECK -1, on
## the ladder's row, the list of decks, the card you peek at and the arrow.
func _deck_way() -> String:
	var out := ""
	var seen := {}
	var what := "Citadel"
	var was: int = await _board(what)
	var spot: Vector3 = _me.global_position
	_hold = func() -> void:
		_me.velocity = Vector3.ZERO
		_me.global_position = spot
	for t: Vector3i in ShipInterior.tiles(_me):
		var up: bool = ShipInterior.has_ladder(_me, t, 1)
		var down: bool = ShipInterior.has_ladder(_me, t, -1)
		if not ShipInterior.walkable(_me, t) or not (up or down) or seen.has([t.y, up, down]):
			continue
		seen[[t.y, up, down]] = true
		arena._put_on_foot(1, _me.ship_id, ShipInterior.tile_center(t))
		arena._sync_crew.rpc(arena.crew)
		await _wait(1.5)
		await _snap("deck_%s_%d_%d%d" % [what.to_lower(), t.y, int(up), int(down)])
		var rows := " ".join(_ctl.walk_hud.rows_drawn.map(func(r): return str(r[0])))
		print("[hints] deck names: %s at %s: %s | %s" % [what, t, rows, _ctl.own_panel.deck_words()])
		for way: Array in ([["up to ", 1]] if up else []) + ([["down to ", -1]] if down else []):
			if not (way[0] + DesignLib.deck_name(t.y + int(way[1]))) in rows:
				out = "%s: at the ladder of %s the rows read %s" % [what, DesignLib.deck_name(t.y), rows]
		if _ctl.own_panel.deck_words() != DesignLib.deck_name(t.y):
			out = "%s: on %s the ship's card says '%s'" % [what, DesignLib.deck_name(t.y), _ctl.own_panel.deck_words()]
		for key: Array in ([["peek_up", 1]] if up else []) + ([["peek_deck", -1]] if down else []):
			_press(key[0], true)
			await _wait(1.0)
			await _snap("deck_%s_%d_%s" % [what.to_lower(), t.y, key[0]])
			if _ctl.own_panel.deck_words() != "SHOWING %s (%s)" % [DesignLib.deck_name(t.y + int(key[1])), "above" if key[1] > 0 else "below"]:
				out = "%s: looking from %s with %s the card says '%s'" % [what, DesignLib.deck_name(t.y), key[0], _ctl.own_panel.deck_words()]
			_press(key[0], false)
			await _wait(0.5)
		# A fire one deck away: the arrow names that deck.
		var far: Array = ShipInterior.tiles(_me).keys().filter(func(o): return o.y != t.y and ShipInterior.walkable(_me, o))
		if not far.is_empty() and out == "":
			_me.fires[far[0]] = 1.0
			await _wait(1.0)
			if not (": %s, %s" % [DesignLib.deck_name(far[0].y), "up" if far[0].y > t.y else "down"]) in _ctl._crew_overlay.job_said:
				out = "%s: a fire on %s, the arrow says '%s'" % [what, DesignLib.deck_name(far[0].y), _ctl._crew_overlay.job_said]
			await _snap("deck_%s_%d_fire" % [what.to_lower(), t.y])
			_me.fires.clear()
	if out == "" and not seen.keys().any(func(k): return k[0] < 0):
		out = "no ladder on a deck below the crew deck was looked at: %s" % [seen.keys()]
	_leave(was)
	return out


## News near a star, with a line on the YOU plate: the plates take their places
## once and stay. They gave way to each other in turn, 40 times in 8 s, and
## what stood beside them hopped along (art's film, 29 Dec).
func _news_still() -> String:
	var g: Node = arena.galaxy
	var sys: Dictionary = g.system(g.ship_system(_me))
	var star: Array = g.phenomena.stars(sys)[0]
	var r: float = star[1].r
	_me.set_meta("tutorial_safe", true)
	var was: Transform3D = _me.global_transform
	var place := [was]
	var sway := [0.0]   # m: the ship drifts to the star and back, as a flown one does
	_hold = func() -> void:
		_me.velocity = Vector3.ZERO
		_me.global_transform = place[0].translated(Vector3(0, 0, sway[0] * (1.0 if Engine.get_physics_frames() / 6 % 2 == 0 else -1.0)))
	var wide := func() -> float: return g._star_discs(_ctl._split._cams[0] if _ctl._split_on() else get_viewport().get_camera_3d(), _ctl._split if _ctl._split_on() else null).map(func(d: Rect2) -> float: return d.size.x).reduce(func(a: float, b: float) -> float: return maxf(a, b), 0.0) / get_viewport().get_visible_rect().size.x
	var out := ""
	var bad := 0
	var all := 0
	var unread: Array = []
	var news := ["STRANGE MATTER: The star of %s has turned to strange matter: the whole system is converting (60 %%)" % sys.name, "Ranger printed: take it at the Outpost"]
	for far: float in [0.0, 4.0]:   # radii; 0 = where the star is just too wide to keep off
		for tilt: float in [0.0, -0.18]:
			var at := func(k: float) -> void:
				var from: Vector3 = star[0] + Vector3(0.0, r * 0.3, r * k)
				place[0] = Transform3D(Basis.looking_at(star[0] - from, Vector3.UP) * Basis(Vector3.RIGHT, tilt), from)
			sway[0] = 0.0
			at.call(maxf(far, 4.0))
			await _wait(0.6)
			if far == 0.0:
				var lo := 1.5
				var hi := 12.0
				for _k in 9:
					at.call((lo + hi) * 0.5)
					await _wait(0.4)
					if wide.call() > 0.35:
						lo = (lo + hi) * 0.5
					else:
						hi = (lo + hi) * 0.5
				at.call((lo + hi) * 0.5)
				sway[0] = r * (lo + hi) * 0.01
				await _wait(0.4)
				print("[still] the star is %.3f of the view wide at %.2f radii, split %s, %s" % [wide.call(), (lo + hi) * 0.5, _ctl._split_on(), _ctl._star_edges(get_viewport().get_visible_rect().size)])
			for you: String in ["", "ION NEBULA · shields recharge slower"]:
				_you_line = you
				for text: String in news:
					_ctl.plates = TopPlates.new()   # what stood or waits is gone
					_ctl._notice.text = ""
					await _wait(0.3)
					_ctl._show_notice(text)
					await _wait(0.8)
					var last: Array = []
					var hops := [0, 0, 0]
					var seen := {}
					var across := false
					for _k in 40:
						await get_tree().process_frame
						if not _ctl._notice.text.begins_with(text.left(12)):   # other news, or it is over
							last = []
							continue
						var now := [Clarity.notice_now(), Clarity.you_now(), Clarity.travel_row_rect]
						if (now[0] as Rect2).intersects(_ctl._globe.get_global_rect()):
							across = true
						for i in 3 if not last.is_empty() else 0:
							if now[i].has_area() and last[i].has_area() and (now[i] as Rect2).position.distance_to(last[i].position) > 6.0:
								hops[i] += 1
						last = now
						seen[now[0]] = true
					if seen.is_empty():
						unread.append([text.left(9), _ctl._notice.text.left(30)])
					all += 1
					if hops[0] + hops[1] + hops[2] > 2 or across:
						bad += 1
						print("[still] star at %.0f radii, tilt %.2f, YOU '%s', news '%s': hops news %d, YOU %d, keys %d, over the globe %s; news at %s" % [far, tilt, you.left(9), text.left(9), hops[0], hops[1], hops[2], across, seen.keys().slice(0, 3)])
						if bad < 4:
							await _snap("still_%d_a" % bad)
							await get_tree().process_frame
							await _snap("still_%d_b" % bad)
						out = "%d of %d places near a star: the plates hop %s or lie on the globe (%s)" % [bad, all, hops, across]
	print("[still] %d of %d places hop or lie on the globe, not shown: %s" % [bad, all, unread])
	if out == "" and unread.size() > all / 4:
		out = "%d of %d lines never came: %s" % [unread.size(), all, unread]
	_you_line = ""
	_ctl._show_notice("")
	place[0] = was
	await _wait(0.3)
	_hold = Callable()
	return out


## The same hurt ship from every seat: the helm's marks, no ring, and from far only a
## few crosses for what the ship bar names (vision, 29 Dec).
func _own_marks() -> String:
	var was: int = await _board("Vanguard")
	var s: Node = _me
	var foe: Node = await _foe("Ranger", s.global_position + Vector3(0, 40, -420))
	foe.set_meta("tutorial_safe", true)
	var at: Vector3 = s.global_position
	var over: Vector3 = foe.global_position
	var of := func(fam: String) -> Array: return range(s.types.size()).filter(func(i: int) -> bool: return Defs.family(s.types[i]) == fam)
	var hulls: Array = range(s.types.size()).filter(func(i: int) -> bool: return s.types[i] == "hull")
	var state := {}   # part -> its share of health
	state[hulls[0]] = 0.5                          # light damage: nothing
	state[hulls[hulls.size() / 2]] = 0.0           # a hole: X without a name
	for i: int in of.call("thruster").slice(0, 6):
		state[i] = 0.0
	state[of.call("shield")[0]] = 0.15             # cracks
	_hold = func() -> void:
		s.velocity = Vector3.ZERO
		s.ang_velocity = Vector3.ZERO
		s.global_transform = Transform3D(Basis.IDENTITY, at)
		foe.velocity = Vector3.ZERO
		foe.global_position = over
		s.hp = s.max_hp.duplicate()
		for i: int in state:
			s.hp[i] = s.max_hp[i] * state[i]
	s.target_id = foe.ship_id
	var out := ""
	var pov := Clarity.gun_pov
	for seat: Array in [["helm", "helm", true], ["gun", "gun1", true], ["outside", "gun1", false], ["control", "control", true]]:
		arena._put_in_seat(1, s.ship_id, seat[1])
		arena._sync_crew.rpc(arena.crew)
		Clarity.gun_pov = seat[2]
		await _wait(2.0)
		await _snap("own_marks_" + seat[0], true)
		var m: Control = _ctl._markers
		var split: bool = _ctl._split_on()
		var drawn: Array = [] if split else m.own_hurt.drawn.duplicate()
		var said: Array = (_ctl._split.own_labels if split else m.own_hurt.said).keys()
		print("[hints] own marks, %s: split %s, %s, words %s" % [seat[0], split, drawn, said])
		if split:
			if out == "" and _ctl._split.own_marks.is_empty():
				out = "%s: no mark on my own hurt ship" % seat[0]
			# A name far from its part belongs to nothing (LASER S · BROKEN alone in space, 29 Dec).
			# On a large window: at 1280 the parts are too small for names.
			if seat[0] == "helm":
				s.target_id = 0
				_ctl._zoom = 0.45   # the ship large in the picture
				get_window().size = Vector2i(1920, 1080)
				await _wait(1.0)
				await _snap("own_marks_helm_1920")
				print("[hints] on a large window the names are %s, %d marks" % [_ctl._split.own_labels, _ctl._split.own_marks.size()])
			for word: String in _ctl._split.own_labels:
				var hurt: Array = range(s.types.size()).filter(func(i: int) -> bool: return s.hp[i] < s.max_hp[i] and word.begins_with(Clarity.part_name(s.types[i]).to_upper()))
				if out == "" and not hurt.any(func(i: int) -> bool:
					var q = _ctl._split._project(0, s.global_transform * s.cell_pos(i))
					return q != null and OwnMarks.near((_ctl._split.own_labels[word] as Rect2).grow(20.0), q)):
					out = "%s: '%s' stands far from every such part" % [seat[0], word]
			if seat[0] == "helm":
				_ctl._zoom = 1.0
				s.target_id = foe.ship_id
				get_window().size = Vector2i(1280, 720)
				await _wait(0.6)
			if seat[0] == "helm":   # the ring of my nose stands right under the target: its name gives way
				var ring := Clarity.nose_now()
				var name: Rect2 = _ctl._split.target_name
				name.position += _ctl._split.global_position
				print("[hints] nose ring %s, the target's name %s" % [ring, name])
				if out == "" and (not ring.has_area() or not name.has_area() or ring.intersects(name)):
					out = "the ring of my nose %s lies on the target's name %s" % [ring, name]
			continue
		for d: Array in drawn:
			var f: float = s.hp[d[0]] / s.max_hp[d[0]]
			var type: String = s.types[d[0]]
			if out == "" and (d[1] == "cross") != (f <= 0.0) or d[1] == "crack" and f >= OwnMarks.NEAR_BREAK or d[1] == "diamond" and not (Defs.family(type) == "reactor" or type in Defs.BRAINS):
				out = "%s: %s at %d %% wears a %s" % [seat[0], type, roundi(f * 100.0), d[1]]
		if out == "" and m.own_hurt.said.values().any(func(r: Rect2) -> bool: return r.intersects(m.own_hurt._own)):
			out = "%s: names %s on my own ship %s" % [seat[0], m.own_hurt.said, m.own_hurt._own]
		if out == "" and s.types[hulls[0]] in said.map(func(w: String) -> String: return w.to_lower()):
			out = "%s: a hull plate has a name: %s" % [seat[0], said]
	# Far away the same ship keeps five crosses at most, the newest first.
	var far := OwnMarks.new()
	var c := Control.new()
	c.size = Vector2(1280, 720)
	var shown := []
	c.draw.connect(func() -> void:
		far.draw(c, s, func(i: int) -> Vector2: return Vector2(300 + i, 300), 6.0, _ctl.part_trouble)
		shown.assign(far.drawn))
	_ctl._markers.add_child(c)
	await _wait(0.3)
	var last: int = of.call("reactor")[0]   # broken after all the others
	state[last] = 0.0
	c.queue_redraw()
	await _wait(0.2)
	c.queue_redraw()
	await _wait(0.2)
	print("[hints] own marks, far: ", shown)
	if out == "" and (shown.size() != OwnMarks.FAR_MOST or shown[0] != [last, "cross"] or shown.any(func(d: Array) -> bool: return not OwnMarks.in_bar(s.types[d[0]]))):
		out = "far off the ship wears %s, the newest is %d" % [shown, last]
	c.queue_free()
	Clarity.gun_pov = pov
	s.hp = s.max_hp.duplicate()
	s.target_id = 0
	foe.queue_free()
	arena.ships.erase(foe.ship_id)
	await _leave(was)
	return out


## A friend between me and my target: its corners never lie in the target's bracket, its
## name stands beside it. In a fight its corners stand at every seat within 1200 m, its
## name only within 6 degrees of the aim, nearly lost, or with TAB (FriendMark).
func _friend_before() -> String:
	var was: int = await _board("Vanguard")
	var s: Node = _me
	var foe: Node = await _foe("Vanguard", s.global_position + Vector3(0, 30, -300))
	foe.set_meta("tutorial_safe", true)
	var id: int = arena.spawn_ship_at(int(s.team), "Dart", DesignLib.get_design("Dart"), s.global_position + Vector3(0, 60, 0), 0.0, int(s.system))
	await _wait(0.5)
	var mate: Node = arena.ships[id]
	mate.set_meta("tutorial_safe", true)
	var at: Vector3 = s.global_position
	var to: Vector3 = foe.global_position
	var where := [Vector3.ZERO]
	_hold = func() -> void:
		for q: Node in [s, foe, mate]:
			q.velocity = Vector3.ZERO
			q.ang_velocity = Vector3.ZERO
		s.global_transform = Transform3D(Basis.IDENTITY, at)
		foe.global_position = to
		mate.global_position = where[0]
	s.target_id = foe.ship_id
	var out := ""
	var pov := Clarity.gun_pov
	var clear := 0
	for seat: Array in [["gun", "gun1"], ["control", "control"]]:
		arena._put_in_seat(1, s.ship_id, seat[1])
		arena._sync_crew.rpc(arena.crew)
		Clarity.gun_pov = true
		for k: float in [0.4, 0.6, 0.8, 0.95, -1.0]:   # -1: well beside the target
			where[0] = at.lerp(to, k) if k > 0.0 else at.lerp(to, 0.8) + Vector3(110, 20, 0)
			await _wait(1.0)
			await RenderingServer.frame_post_draw
			var m: Control = _ctl._markers
			if _ctl._split_on():
				continue
			var b := Clarity.bracket_now()
			var said: Array = m.mates_said.filter(func(e: Array) -> bool: return "Dart" in e[0])
			print("[hints] friend before the target, %s %.2f: bracket %s, name %s, corners %s" % [seat[0], k, b, said, m.mate_corners])
			if k in [0.6, -1.0]:
				await _snap("friend_%s_%s" % [seat[0], "before" if k > 0.0 else "beside"], true)
			if out == "" and said.any(func(e: Array) -> bool: return not e[0].begins_with("OUR ")):
				out = "%s: a friend's name does not say whose it is: %s" % [seat[0], said]
			if out != "" or not b.has_area():
				continue
			if m.mate_corners.any(func(r: Rect2) -> bool: return r.intersects(b)):
				out = "%s: a friend's corners %s lie in the target's bracket %s" % [seat[0], m.mate_corners, b]
			elif said.any(func(e: Array) -> bool: return e[2].has_area() and e[1].intersects(b)):
				out = "%s: a friend's name %s lies in the target's bracket %s" % [seat[0], said, b]
			elif m.mate_corners.is_empty() and said.is_empty():
				out = "%s %.2f: the friend has neither corners nor a name" % [seat[0], k]
			elif k < 0.0 and not said.is_empty():
				out = "%s: far from the aim, and the friend is named: %s" % [seat[0], said]
			elif said.any(func(e: Array) -> bool: return " m" in e[0]):
				out = "%s: a friend's metres without TAB: %s" % [seat[0], said]
			clear += int(not said.is_empty())
	if out == "" and clear < 5:
		out = "the friend before the target had its name only %d times of 8" % clear
	# The same rule at the helm: beside the target corners alone, with TAB name and metres,
	# out of reach nothing, a wreck no corners.
	arena._put_in_seat(1, s.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	Clarity.gun_pov = pov
	for case: Array in [["beside", at + Vector3(-90, 20, -240), false, true, false], ["tab", at + Vector3(-90, 20, -240), true, true, true], ["far", at + Vector3(500, 0, -1300), false, false, false], ["ahead", at + Vector3(45, -35, -600), false, true, true]]:
		where[0] = case[1]
		_tab(case[2])
		await _wait(1.0)
		await _snap("friend_helm_" + case[0], true)
		var v: Control = _ctl._split
		var name_at: Array = v.names_said.get(mate.ship_id, ["", Rect2(), -10])
		var told: bool = Engine.get_process_frames() - int(name_at[2]) <= 4
		print("[hints] friend at the helm, %s: corners %s, name %s %s" % [case[0], v.mate_corners, told, name_at])
		if out == "" and (v.mate_corners.is_empty() == case[3] or told != case[4] or told and (" m" in name_at[0]) != case[2]):
			out = "the helm, friend %s: corners %s, name %s" % [case[0], v.mate_corners, name_at if told else "none"]
	_tab(false)
	# In front of an enemy that is not the target: the enemy's frame alone, the friend by
	# name, and by its pilot's name with a person at its helm.
	s.target_id = 0
	where[0] = at.lerp(to, 0.8)
	var ben: Dictionary = arena.crew[1].duplicate(true)
	ben.merge({"ship": id, "seat": "helm", "walk": 0, "dead": 0.0}, true)
	arena.crew[977] = ben
	Net.players[977] = "Ben"
	await _wait(1.0)
	await _snap("friend_helm_over", true)
	var sv: Control = _ctl._split
	var over: Array = sv.names_said.get(mate.ship_id, ["", Rect2(), -10])
	var on: Array = sv._foe_marks
	print("[hints] friend over an enemy not locked: corners %s, enemies %s, name %s" % [sv.mate_corners, on, over])
	if out == "" and (on.is_empty() or Engine.get_process_frames() - int(over[2]) > 4 or not over[0].begins_with("BEN'S Dart")):
		out = "a friend before an enemy that is not locked: enemies %s, name %s" % [on, over]
	arena.crew.erase(977)
	Net.players.erase(977)
	Clarity.gun_pov = pov
	for q: Node in [foe, mate]:
		q.queue_free()
		arena.ships.erase(q.ship_id)
	await _leave(was)
	return out


## A ship of my team is lost far away: one small white line with the name of who flew
## it, behind any danger plate, gone after 15 s; nothing for an enemy's.
func _mate_lost() -> String:
	var out := ""
	Net.players[977] = "Anna"
	_ctl.plates.losses.clear()
	for case: Array in [[int(_me.team), 977, "Anna's %s is lost"], [int(_me.team), 0, "%s is lost"], [1 - int(_me.team), 977, ""]]:
		var id: int = arena.spawn_ship_at(case[0], "Dart", DesignLib.get_design("Dart"), _me.global_position + Vector3(0, 4000, 0), 0.0, int(_me.system))
		await _wait(0.3)
		var q: Node = arena.ships[id]
		var say: String = case[2] % q.mark_name() if case[2] != "" else ""   # (the ship is gone by the time it is asked)
		q.set_meta("flew", case[1])
		_ctl.plates.aside = {}
		q.hp.fill(0.0)
		q.alive = false
		arena._on_ship_destroyed(q)
		var heard := []
		for _k in 20:
			await _wait(0.1)
			var t: String = _ctl.plates.aside.get("text", "")
			if t.ends_with(" is lost") and not _ctl.plates.aside.has("bare"):
				out = "the line of a lost ship has a frame, like something to click"
			if t.ends_with(" is lost") and not t in heard:
				heard.append(t)
				await _snap("mate_lost_%d" % case[1], true)
		print("[hints] a ship lost: ", heard)
		if out == "" and heard != ([say] if say != "" else []):
			out = "a lost ship of team %d is told as %s, not '%s'" % [case[0], heard, say]
		await _wait(TopPlates.LOST_STAY)
	Net.players.erase(977)
	# The queue by itself: it waits for the danger plate, and falls when old.
	var p := TopPlates.new()
	p.busy = true
	p.lost("Dart is lost", 0.0)
	p.step(1.0, true)
	if out == "" and not p.aside.is_empty():
		out = "a lost ship is told beside a danger plate"
	p.busy = false
	p.step(2.0, true)
	if out == "" and p.aside.get("text", "") != "Dart is lost":
		out = "the danger is over, and the lost ship is not told"
	p.aside = {}
	p.busy = true
	p.lost("Dart is lost", 3.0)
	p.step(4.0, true)
	p.busy = false
	p.step(3.0 + TopPlates.LOST_WAIT, true)
	if out == "" and not p.aside.is_empty():
		out = "a loss of 15 s ago is still told"
	return out


## A gunner with a shot is called away only for what ends the fight or the ship (vision,
## 29 Dec, crew's rule MendNow): each case, and what must not call.
func _called_away() -> String:
	var was: int = await _board("Vanguard")
	var s: Node = _me
	arena._put_in_seat(1, s.ship_id, "gun1")
	arena.crew[950] = {"team": s.team, "ship": s.ship_id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}   # a friend flies: no NOBODY FLIES
	arena._sync_crew.rpc(arena.crew)
	var foe: Node = await _foe("Ranger", s.global_position + Vector3(0, 0, -250))
	foe.set_meta("tutorial_safe", true)
	var at: Vector3 = s.global_position
	var to: Vector3 = foe.global_position
	var near := [true]
	var down := {}
	var air := [100.0]
	_hold = func() -> void:
		for q: Node in [s, foe]:
			q.velocity = Vector3.ZERO
			q.ang_velocity = Vector3.ZERO
		s.global_transform = Transform3D(Basis.IDENTITY, at)
		foe.global_position = to if near[0] else to + Vector3(0, 0, -6000)
		s.hp = s.max_hp.duplicate()
		for i: int in down:
			s.hp[i] = 0.0
		s.oxygen = air[0]
	s.target_id = foe.ship_id
	var of := func(fam: String) -> int: return range(s.types.size()).filter(func(i: int) -> bool: return Defs.family(s.types[i]) == fam)[0]
	var mine: int = range(s.types.size()).filter(func(i: int) -> bool: return s.seat_of[i] == "gun1" and Defs.MODULES[s.types[i]].has("weapon"))[0]
	var other: int = range(s.types.size()).filter(func(i: int) -> bool: return s.seat_of[i] == "gun2" and Defs.MODULES[s.types[i]].has("weapon"))[0]
	var tile: Vector3i = s.interior.floor_tiles()[0] if s.get("interior") != null and s.interior.has_method("floor_tiles") else Vector3i.ZERO
	var out := ""
	for case: Array in [["nothing", -1, "stand up"], ["a thruster", of.call("thruster"), "stand up"], ["another's gun", other, "stand up"], ["the medbay", of.call("medbay"), "stand up"],
			["my gun", mine, "stand up and fix"], ["a reactor", of.call("reactor"), "stand up and fix"], ["a thruster, no foe near", of.call("thruster"), "stand up and fix"], ["bad air", of.call("thruster"), "stand up and fix"], ["fire", -1, "stand up and fix"]]:
		down.clear()
		if case[1] >= 0:
			down[case[1]] = true
		near[0] = not "no foe" in case[0]
		air[0] = 10.0 if case[0] == "bad air" else 100.0
		s.fires.clear()
		if case[0] == "fire":
			s.fires[tile] = 1.0
		await _wait(1.0)
		if case[0] in ["a thruster", "my gun"]:
			await _snap("away_" + case[0].replace(" ", "_"), true)
		var bar: Control = _ctl.ship_bar
		var word: String = bar._keys[0][1]
		var hurt: int = bar._sys.reduce(func(n: int, g: Dictionary) -> int: return n + g.broken, 0)
		print("[hints] at gun 1, %s: '%s' (%s), broken in the bar %d" % [case[0], word, MendNow.why(arena, s, "gun1"), hurt])
		if out == "" and word != case[2]:
			out = "at a gun, %s is hurt: the row says '%s'" % [case[0], word]
		if out == "" and (bar._keys.back() != ["F1", "help"] or bar.keys_end > bar.size.x / bar._scale - bar.PAD + 0.5):
			out = "%s: the key row is %s and ends at %.0f of %.0f" % [case[0], bar._keys, bar.keys_end, bar.size.x / bar._scale]
		if out == "" and case[1] >= 0 and hurt < 1:
			out = "%s is broken, and the bar has no mark for it" % case[0]
	# The pilot, alone: in a fight only fire, bad air and the bridge call them away.
	arena.crew.erase(950)
	arena._put_in_seat(1, s.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	near[0] = true
	air[0] = 100.0
	s.fires.clear()
	for case: Array in [["a thruster", of.call("thruster"), "stand up", true], ["a gun", mine, "stand up", true], ["the reactor", of.call("reactor"), "stand up", true], ["bad air", of.call("thruster"), "stand up and fix", true], ["fire", -1, "stand up and fix", true], ["a thruster in peace", of.call("thruster"), "stand up and fix", false]]:
		down.clear()
		if case[1] >= 0:
			down[case[1]] = true
		air[0] = 10.0 if case[0] == "bad air" else 100.0
		s.fires.clear()
		if case[0] == "fire":
			s.fires[Vector3i(s.cells[of.call("medbay")])] = 1.0   # not in the pilot's own room: there the big plate gives the order
		s.target_id = foe.ship_id if case[3] else 0
		var t := 0.0
		while t < (1.2 if case[3] else 25.0) and (case[3] or ShipSystems.in_fight(s, arena) or t < 1.0):
			if case[3]:
				ShipSystems.mark_foe_hit(s, 1 - int(s.team))
			else:
				near[0] = false
			await _wait(0.2)
			t += 0.2
		await _wait(0.4)
		var word: String = _ctl.ship_bar._keys[0][1]
		var bar: Control = _ctl.ship_bar
		print("[hints] at the helm, %s: '%s' (%s), fight %s, plate %s, in the bar %s" % [case[0], word, MendNow.why(arena, s, "helm"), ShipSystems.in_fight(s, arena), _ctl.walk_hud.air_drawn, bar._sys.filter(func(q: Dictionary) -> bool: return q.fires > 0 or q.broken > 0).map(func(q: Dictionary) -> String: return q.key)])
		if case[0] in ["a thruster", "fire"]:
			await _snap("away_helm_" + case[0].replace(" ", "_"), true)
		if out == "" and word != case[2]:
			out = "at the helm, %s: the row says '%s'" % [case[0], word]
	arena.crew.erase(950)
	s.fires.clear()
	s.target_id = 0
	foe.queue_free()
	arena.ships.erase(foe.ship_id)
	await _leave(was)
	return out


## A fight begins while the line on how to win stands: it goes at once (vision, 29 Dec).
func _goal_fight() -> String:
	_ctl.goal_read = 0.0
	var told := func() -> bool: return _ctl._notice.modulate.a > 0.1 and _ctl._notice.text == Objectives.WIN
	var t := 0.0
	while not told.call() and t < 25.0:
		await _wait(0.2)
		t += 0.2
	if not told.call():
		return "the line on how to win never stood, so a fight proves nothing"
	await _wait(1.0)
	ShipSystems.mark_foe_hit(_me, 1 - int(_me.team))
	await _wait(0.5)
	var stands: bool = told.call()
	print("[hints] a fight begins (%s): the line on how to win stands %s, '%s' %.2f" % [Clarity.fight_now, stands, _ctl._notice.text, _ctl._notice.modulate.a])
	_ctl.goal_read = 99.0
	_ctl.plates.drop(Objectives.WIN)
	if not Clarity.fight_now:
		return "a hit makes no fight here"
	return "a fight began, and the line on how to win still stands after half a second" if stands else ""


## INCOMING without colour (vision, 29 Dec): its first line is as bright as the
## second, and a sign stands before it, clear of the words.
func _told_grey() -> String:
	_hold = Callable()
	_ctl._shot_incoming = true
	await _wait(0.6)
	await _snap("told_grey")
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var plate: Rect2 = _ctl._incoming_rect
	var mark: Rect2 = _ctl.incoming_sign
	_ctl._shot_incoming = false
	if not plate.has_area() or not mark.has_area():
		return "a shot comes and INCOMING has no plate %s or no sign %s" % [plate, mark]
	mark.position += plate.position
	if not plate.encloses(mark):
		return "the sign %s stands off INCOMING %s" % [mark, plate]
	var first: float = _grey_light(img, Rect2(mark.end.x + 4.0, plate.position.y + 6.0, plate.end.x - mark.end.x - 12.0, 26.0))
	var under: float = _grey_light(img, Rect2(plate.position.x + 8.0, plate.position.y + 38.0, plate.size.x - 16.0, 18.0))
	var signs: float = _grey_light(img, mark)
	print("[hints] INCOMING in grey: first line %.2f, second %.2f, sign %.2f" % [first, under, signs])
	if first < under - 0.05 or signs < 0.8:
		return "INCOMING in grey: first line %.2f, second %.2f, sign %.2f" % [first, under, signs]
	return ""


## How bright the writing in a place is without colour: its brightest fiftieth.
func _grey_light(img: Image, r: Rect2) -> float:
	var sc: float = img.get_width() / get_viewport().get_visible_rect().size.x
	var all: Array = []
	for y in range(int(r.position.y * sc), int(r.end.y * sc)):
		for x in range(int(r.position.x * sc), int(r.end.x * sc)):
			all.append(img.get_pixel(x, y).get_luminance())
	all.sort()
	return all[all.size() * 49 / 50] if not all.is_empty() else 0.0


## OUT OF ARC is a whole sentence whichever way the gun is aimed: "or the pilot
## turns right" stood there with nothing before it (vision, 29 Dec).
func _arc_words() -> String:
	var was: int = await _board("Vanguard")
	var from: Vector3 = _me.global_position + Vector3(0, 1500, 0)
	_hold = func() -> void:
		_me.velocity = Vector3.ZERO
		_me.global_position = from
		_me.global_basis = Basis.IDENTITY
	var aims := RegEx.create_from_string("^OUT OF ARC: AIM (LEFT|RIGHT|UP|DOWN)   or the pilot (turns|noses) (left|right|up|down)$")
	var none := RegEx.create_from_string("^OUT OF ARC · aim elsewhere, or the pilot (turns|noses) (left|right|up|down)$")
	var seen := {}
	var out := ""
	for k in 72:
		if k % 24 == 0:
			if not "gun%d" % (k / 24 + 1) in _me.seats():
				break
			arena._put_in_seat(1, _me.ship_id, "gun%d" % (k / 24 + 1))
			arena._sync_crew.rpc(arena.crew)
			await _wait(1.5)
		for _n in 3:
			_ctl._aim_yaw = TAU * k / 24.0
			_ctl._aim_pitch = 0.0
			_ctl._gun_turn_t = -1.0
			await _wait(0.1)
		var line: String = _ctl.gun_sight.arc_said
		if line == "":
			continue
		var kind := "aim" if aims.search(line) else "elsewhere" if none.search(line) else "?"
		if not seen.has(kind):
			await _snap("arc_" + kind, true)
		seen[kind] = line
		if out == "" and kind == "?":
			out = "the sight says '%s'" % line
	print("[hints] past the edge of the arc: %s" % [seen])
	if out == "" and not seen.has("elsewhere"):   # (wide guns, all of a Vanguard's: what they reach is behind you then)
		out = "only these lines came: %s" % [seen]
	var narrow: String = _ctl.gun_sight.arc_words("AIM RIGHT", "turns left")
	if out == "" and (not aims.search(narrow) or _ctl.gun_sight.arc_words("", "") != "OUT OF ARC · aim elsewhere"):
		out = "a narrow gun says '%s', a base's '%s'" % [narrow, _ctl.gun_sight.arc_words("", "")]
	_hold = Callable()
	arena._put_in_seat(1, was, "helm")
	arena._sync_crew.rpc(arena.crew)
	_me = arena.ships.get(was)
	await _wait(0.5)
	return out


## Dense shells on a gun's tile, resting and put on: the key, the dart, the words and
## the gun's name never print over each other (lessons, 29 Dec: CANNON read NNON).
func _dense_tile() -> String:
	var was: int = await _board("Vanguard")
	var s: Node = _me
	var guns: Array = range(s.types.size()).filter(func(i: int) -> bool: return FabGear.takes(s, i, "dense_shell") and s.seat_of[i] != "")
	if guns.is_empty():
		return "no gun of the Vanguard takes dense shells"
	var foe: Node = await _foe("Ranger", s.global_position + Vector3(0, 30, -300))
	foe.set_meta("tutorial_safe", true)
	s.target_id = foe.ship_id
	arena._put_in_seat(1, s.ship_id, s.seat_of[guns[0]])
	arena._sync_crew.rpc(arena.crew)
	var bar: Control = _ctl._volley_bar
	var out: String = await _low_names(s, foe, s.seat_of[guns[0]])
	for i: int in guns:
		FabGear.load_dense(s, i, 9)
	for on: bool in [false, true]:
		if on:
			arena.switch_shells()
		await _wait(1.5)
		await _snap("dense_tile_%s" % ["resting", "on"][int(on)])
		print("[hints] dense shells %s: words %s, names %s, too wide %s" % [["resting", "on"][int(on)], FabGear.tile_word(s, guns[0]), bar.tiles_now, bar.cut_now])
		if out == "" and FabGear.armed(s, guns[0]) != on:
			out = "the shells are not %s" % ["resting", "put on"][int(on)]
		elif out == "" and not bar.tiles_now.has(guns[0]):
			out = "the gun has no tile"
		elif out == "" and not on and bar.tiles_now[guns[0]] == "":
			out = "resting shells leave the gun without a name"
		elif out == "" and not bar.cut_now.is_empty():
			out = "names %s lie on the shells' words" % [bar.cut_now.values()]
	s.target_id = 0
	foe.queue_free()
	arena.ships.erase(foe.ship_id)
	arena._put_in_seat(1, was, "helm")
	arena._sync_crew.rpc(arena.crew)
	_me = arena.ships.get(was)
	await _wait(0.5)
	return out


## Two shots left in every gun of the seat: the sign stands and the gun keeps its
## whole name, ahead and out of its arc (clarity's film, 29 Dec: "CA", "LAS").
## In the fight no line tells the gunner what lacks crew elsewhere.
func _low_names(s: Node, foe: Node, seat: String) -> String:
	var bar: Control = _ctl._volley_bar
	var mine: Array = range(s.types.size()).filter(func(i: int) -> bool: return s.seat_of[i] == seat and Supply.kind(s.types[i]) != "")
	var out := ""
	var pods: Array = range(s.types.size()).filter(func(i: int) -> bool: return Defs.family(s.types[i]) == "pod")
	for where: Array in [["ahead", Vector3(0, 30, -300)], ["behind", Vector3(0, 0, 300)]]:
		foe.global_position = s.global_position + s.global_basis * where[1]
		foe.velocity = Vector3.ZERO
		s.last_hit = Defs.game_time()
		var till := Time.get_ticks_msec() + 1600
		while Time.get_ticks_msec() < till:
			for i: int in mine:
				s.store[i] = Supply.capacity(s.types[i]) if Supply.shots_left(s, i).y <= 3 else 2.0
			for i: int in pods:
				s.online[i] = 0   # its pod bay lacks crew
			await get_tree().process_frame
		await _snap("low_names_" + where[0])
		print("[hints] two shots left, the enemy %s: signs %s, names %s, too wide %s, line '%s', needs %d of %d, manned %s, off %s, a fight %s" % [where[0], bar.lows, bar.tiles_now, bar.cut_now, bar.note_now, s.cp_needed(), s.cp_supply(), s.helm_manned, s.offline_parts("control").size(), Clarity.fight_now])
		if out != "":
			continue
		if bar.lows.is_empty():
			out = "two shots left and no sign of it"
		elif not bar.cut_now.is_empty() or mine.any(func(i: int) -> bool: return bar.tiles_now.get(i, "") == ""):
			out = "two shots left, the enemy %s: names %s, no room for %s" % [where[0], bar.tiles_now, bar.cut_now]
		elif not Clarity.fight_now or s.offline_parts("control").is_empty():
			out = "no fight here, or nothing off: the case is not staged"
		elif bar.note_now.begins_with("OFF") or bar.tool_now.contains("OFF"):
			out = "a gunner in a fight reads '%s%s'" % [bar.note_now, bar.tool_now]
	foe.global_position = s.global_position + Vector3(0, 30, -300)
	return out


## One name for each deck, the builder's and the one aboard (vision, 29 Dec): CREW
## DECK, DECK +1, DECK -1; on the ship card, in the list beside it, at the ladders.
func _deck_names() -> String:
	var was: int = await _board("Beacon")
	var decks := ShipInterior.deck_range(_me)
	if decks.y <= decks.x:
		await _leave(was)
		return "the ship for this has one deck only"
	var s: Node = _me
	var at: Vector3 = s.global_position
	_hold = func() -> void:
		s.velocity = Vector3.ZERO
		s.ang_velocity = Vector3.ZERO
		s.global_position = at
	var out := ""
	var seen := []
	for d in range(decks.x, decks.y + 1):
		var rungs: Array = ShipInterior.tiles(s).keys().filter(func(t: Vector3i) -> bool: return t.y == d and (ShipInterior.has_ladder(s, t, 1) or ShipInterior.has_ladder(s, t, -1)))
		if rungs.is_empty():
			continue
		arena._put_on_foot(1, s.ship_id, ShipInterior.tile_center(rungs[0]))
		arena._sync_crew.rpc(arena.crew)
		await _wait(1.5)
		_tab(true)
		await _wait(0.4)
		await _snap("deck_names_%d" % d)
		var card: String = _ctl.own_panel.deck_words()
		var rows: String = str(_ctl.walk_info.get("acts", []))
		_tab(false)
		var want := "CREW DECK" if d == 0 else ("DECK +%d" % d if d > 0 else "DECK %d" % d)
		var next: Array = [1, -1].filter(func(k: int) -> bool: return ShipInterior.has_ladder(s, rungs[0], k)).map(func(k: int) -> String: return ("up to " if k > 0 else "down to ") + ("CREW DECK" if d + k == 0 else "DECK %+d" % (d + k)))
		print("[hints] deck %d: card '%s', ladder %s" % [d, card, next])
		seen.append(d)
		if out == "" and card != want:
			out = "on deck %d the card says '%s', not '%s'" % [d, card, want]
		for n: String in next:
			if out == "" and not n in rows:
				out = "at the ladder of deck %d no row says '%s': %s" % [d, n, rows]
	if out == "" and seen.size() < 2:
		out = "only the decks %s have a ladder" % [seen]
	await _leave(was)
	return out


## The rare finds (vision, 29 Dec): a ship nobody owns is no enemy, and one word stands
## for one thing in the news, in space and on the map; an empty cache has none.
func _finds() -> String:
	var econ: Node = arena.economy
	var was: int = await _board("Dart")
	var s: Node = _me
	var g: Node = arena.galaxy
	var at: Vector3 = s.global_position + Vector3(0, 900, 0)
	_hold = func() -> void:
		s.velocity = Vector3.ZERO
		s.ang_velocity = Vector3.ZERO
		s.global_transform = Transform3D(Basis.IDENTITY, at)
	await _wait(0.5)
	var sys: Dictionary = g.system(int(s.system)).duplicate()
	var zero: Vector3 = g.to_world(int(s.system), Vector3.ZERO)
	var had: Array = econ.finds.placed.duplicate()
	econ.finds.open({"kind": "half_ship", "pos": at + Vector3(20, 25, -300) - zero, "tier": 2, "seed": 7, "sys": int(s.system)}, sys, int(s.team))
	econ.finds.open({"kind": "derelict", "pos": at + Vector3(-150, -20, -300) - zero, "tier": 2, "seed": 8, "sys": int(s.system)}, sys, int(s.team))
	econ.finds.open({"kind": "cache", "pos": at + Vector3(115, -20, -300) - zero, "tier": 2, "seed": 9, "sys": int(s.system)}, sys, int(s.team))
	var cache: Dictionary = econ.finds.placed[-1]
	var free: Node = arena.ships[econ.finds.placed[-3].id]
	s.target_id = 0
	await _wait(12.0)   # the news of them stands over the places first
	await _snap("finds", true)
	var said := func() -> Array: return g._flat_labels.map(func(it: Array) -> String: return str(it[0]))
	var split: Control = _ctl._split
	var corners := func() -> int:
		var p = split._project(0, free.global_position)
		return split.corners_drawn.filter(func(r: Rect2) -> bool: return p != null and r.get_center().distance_to(p) < 60.0).size()
	print("[hints] finds: '%s', colour %s, %d corners, names %s" % [Sides.mark(free), Clarity.ship_glow(free), corners.call(), said.call()])
	var out := ""
	if not Sides.is_free(free) or Clarity.ship_glow(free) != Clarity.glow(-1) or split._project(0, free.global_position) == null or corners.call() > 0:
		out = "an abandoned ship wears %s and %d corners" % [Clarity.ship_glow(free), corners.call()]
	elif not Sides.mark(free).begins_with("ABANDONED %s" % free.design.name) or not Sides.mark(free).ends_with(" · free to take"):
		out = "its name is '%s'" % Sides.mark(free)
	for w: String in ["DERELICT", "CACHE"]:
		if out == "" and not w in said.call():
			out = "300 m off no %s is named: %s" % [w, said.call()]
	var near := at
	at += Vector3(0, 0, Clarity.SIGHT_RADIUS + 400.0)
	_hold = func() -> void:
		s.velocity = Vector3.ZERO
		s.global_transform = Transform3D(Basis.IDENTITY, at)
	await _wait(1.0)
	if out == "" and ("CACHE" in said.call() or "DERELICT" in said.call()):
		out = "from out of sight it is named: %s" % [said.call()]
	_hold = func() -> void:
		s.velocity = Vector3.ZERO
		s.ang_velocity = Vector3.ZERO
		s.global_transform = Transform3D(Basis.IDENTITY, near)
	at = near
	await _wait(1.0)
	if out == "" and "SCRAP" in said.call():
		out = "the derelict is SCRAP in space"
	# Chosen as the target it has its corners, and the window says what it is.
	s.target_id = free.ship_id
	await _wait(1.5)
	await _snap("finds_target", true)
	if out == "" and corners.call() < 3:
		out = "locked, it has %d corners" % corners.call()
	if out == "" and (Clarity.target_word(free) != "ABANDONED" or "ABANDONED" in Sides.titled(free).to_upper() or split.station_said != StationMark.FREE):
		out = "its window says %s %s, '%s'" % [Clarity.target_word(free), Sides.titled(free), split.station_said]
	if out == "" and CrewLine.state(arena, s)[0] == "fight":
		out = "nobody's ship is locked and the crew's line reads it as a fight"
	# An enemy farther off goes first.
	s.target_id = 0
	var foe: Node = await _foe("Ranger", at + Vector3(-20, 30, -420))
	foe.set_meta("tutorial_safe", true)
	if out == "" and _ctl.nearest_lockable() != foe.ship_id:
		out = "the nearest to lock is not the enemy behind it"
	foe.queue_free()
	arena.ships.erase(foe.ship_id)
	# Emptied: the name goes with the goods.
	for id: int in econ.drift.items.keys():
		if econ.drift.items[id].pos.distance_to(cache.pos) < Finds.CACHE_NEAR:
			econ.drift.items.erase(id)
	await _wait(3.0)
	if out == "" and "CACHE" in said.call():
		out = "the cache is empty and still has a name"
	econ.finds.ships.erase(free.ship_id)
	arena.ships.erase(free.ship_id)
	free.queue_free()
	econ.finds.placed = had
	await _leave(was)
	return out


## An enemy Outpost's vault shuts while a frigate is near (vision, 29 Dec): the aimed
## vault says SHUT and what that costs, the raider reads once whose frigate it is, a
## ship nobody sees is no reason, and 20 s after it has gone the vault is OPEN again.
func _vault_shuts() -> String:
	var base: Node = arena.match_rules.home_base(1 - int(_me.team))
	if base == null:
		return "there is no enemy Outpost"
	var was: int = await _board("Ranger")
	var s: Node = _me
	var home: int = int(s.system)
	s.system = base.system
	var out_way: Vector3 = (base.global_position - (arena.galaxy.system(base.system).offset as Vector3)).normalized()
	var at: Vector3 = base.global_position + out_way.cross(Vector3.UP).normalized() * (base.radius + s.radius + 220.0)
	var vault: int = base.types.find("vault")
	var big := [null, false]   # the frigate, is it near
	_hold = func() -> void:
		for sh: Node in [s, base]:
			for i in sh.types.size():
				sh.hp[i] = sh.max_hp[i]
		s.velocity = Vector3.ZERO
		s.global_position = at
		s.global_basis = Basis.looking_at((base.global_position - at).normalized(), Vector3.UP)
		s.target_id = base.ship_id
		s.target_module = vault
		if big[0] != null:
			big[0].velocity = Vector3.ZERO
			big[0].global_position = at + s.global_basis * (Vector3(150, 40, 60) if big[1] else Vector3(0, 0, 4000))
	await _wait(3.0)
	var plain := func(t: String) -> String: return RegEx.create_from_string("Vanguard \\d+").sub(t, "Vanguard")   # an earlier check may have left one
	var heard := []
	var hear := func(t: String) -> void:
		if "VAULT SHUT" in t:
			heard.append(plain.call(t))
	_ctl.said.connect(hear)
	var reads := func() -> Array:
		return [VaultWords.part_name(base, vault, arena), VaultWords.line(base, vault, arena, int(s.team))]
	var out := ""
	var r: Array = reads.call()
	await _snap("vault_open", true)
	if r != ["VAULT · OPEN", ""] or not heard.is_empty():
		out = "with corvettes alone the vault reads %s, news %s" % [r, heard]
	Net.players[977] = "Ben"
	var id: int = arena.spawn_ship_at(int(s.team), "Vanguard", DesignLib.get_design("Vanguard"), at + Vector3(0, 0, 4000), 0.0, int(s.system))
	arena.crew[900 + id] = {"team": int(s.team), "ship": id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0}
	big[0] = arena.ships.get(id)
	big[0].set_meta("flew", 977)
	big[1] = true
	Sfx._voices.erase("vault_shut")
	await _wait(1.6)
	r = reads.call()
	await _snap("vault_shut", true)
	print("[hints] the vault with a frigate near: %s, news %s" % [r, heard])
	if out == "" and r != ["VAULT · SHUT", "SHUT: a frigate is near, hits count about a third"]:
		out = "with a frigate near the vault reads %s" % [r]
	if out == "" and _ctl._split.vault_said != "VAULT " + str(r[1]):
		out = "the target window says '%s'" % _ctl._split.vault_said
	# (In the whole test it is "Vanguard 2": an earlier part has one of its own.)
	if out == "" and (heard.size() != 1 or not heard[0].begins_with("%s VAULT SHUT: Ben's Vanguard" % Clarity.TEAM_NAMES[int(base.team)]) or not heard[0].ends_with(" is near")):
		out = "the raider hears %s" % [heard]
	if out == "" and plain.call(VaultWords.whose(big[0], big[0])) != "your Vanguard":
		out = "aboard the frigate it is %s" % VaultWords.whose(big[0], big[0])
	if out == "" and not BattleStations.told(base):
		out = "a guest is not told that the vault is shut"
	# Who is inside the Outpost.
	var inside := VaultWords.new().news(arena, base)
	if out == "" and inside != "VAULT SHUT: a frigate is near, the big guns fire":
		out = "the defender reads '%s'" % inside
	# A ship they cannot see is never the reason.
	await _wait(1.5)
	var clanks := func() -> int: return Sfx._voices.get("vault_shut", []).size()
	if out == "" and clanks.call() != 1:
		out = "the shutters land with %d clanks, not 1 (guards with sound need xvfb)" % clanks.call()
	big[0].cloak = Cloak.HIDDEN
	if out == "" and (not Cloak.hides(big[0], int(base.team)) or VaultWords.new().news(arena, base) != "VAULT SHUT: the big guns fire"):
		out = "a cloaked frigate is given away: '%s'" % VaultWords.new().news(arena, base)
	big[0].cloak = Cloak.OFF
	big[1] = false
	await _wait(BattleStations.STAY - 4.0)
	if out == "" and reads.call()[0] != "VAULT · SHUT":
		out = "it opens before its 20 s"
	await _wait(6.0)
	if out == "" and reads.call() != ["VAULT · OPEN", ""]:
		out = "20 s after the frigate it still reads %s" % [reads.call()]
	if out == "" and BattleStations.told(base):
		out = "a guest still reads SHUT"
	# Opening is silent, and shut again in the same raid it has been heard.
	big[1] = true
	await _wait(3.5)
	if out == "" and clanks.call() != 1:
		out = "opened and shut again in one raid: %d clanks, not 1" % clanks.call()
	if out == "" and heard.size() != 1:
		out = "one raid, told %d times" % heard.size()
	_ctl.said.disconnect(hear)
	Net.players.erase(977)
	arena.crew.erase(900 + id)
	arena.ships.erase(id)
	big[0].queue_free()
	big[0] = null
	s.system = home
	await _leave(was)
	return out
