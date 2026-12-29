extends "res://scripts/dev/lock_shots.gd"
## A team that is out watches (specs/team-out-plan.md): three teams, the Core of
## mine breaks. First the last picture with the cause, then the view of a ship of
## a team still in, whose eyes are said at the top, Q and E over all teams.
## Needs a display (xvfb):
##   --offline --galaxy --teams=3 --seed=5 --pirates=0 --no-bot-teams --no-loading --system-pick=rogue --watch-guard[=DIR]

var ctl: Node
var rules: Node
var hud: Control
var _me: Node
var _at := {}      # ship -> [base it stands beside, offset]
var _bad: Array = []


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--watch-guard="):
			_dir = a.trim_prefix("--watch-guard=")
			DirAccess.make_dir_recursive_absolute(_dir)
	if "--watch-guard-lan" in OS.get_cmdline_user_args():
		(_lan_host if multiplayer.is_server() else _lan_client).call_deferred()
		return
	_run.call_deferred()


## Two games (tools/watch_lan.sh): the host puts the joined player's team out and
## hides its own Core aboard a ship; the joined one looks round with E. Only while
## it looks at the host's team may its own data hold that Core.
func _lan_host() -> void:
	rules = arena.match_rules
	while arena.crew.keys().filter(func(p: int) -> bool: return p > 1 and p in multiplayer.get_peers()).is_empty():
		await _wait(0.5)
	await _wait(8.0)
	var peer: int = arena.crew.keys().filter(func(p: int) -> bool: return p in multiplayer.get_peers())[0]
	var t := int(arena.crew[peer].team)
	var home: Node = rules.home_base(0)
	_me = home
	_me = _spawn(0, "Vanguard")
	_at = {_me: [home, Vector3(0, 0, 6000)]}   # far off, or it goes back into the vault
	await _wait(1.0)
	rules.cores[_me.team].state = "carried"
	rules.cores[_me.team].carrier = _me.ship_id
	rules._eliminate(t, "CORE broke in RED's vault")
	print("[watch lan] team %d is out, its player %d watches; the Core of %d is hidden" % [t, peer, _me.team])
	await _wait(60.0)
	get_tree().quit()


func _lan_client() -> void:
	await _until_real(func() -> bool: return arena.controller != null and arena.match_rules != null, 30.0)
	ctl = arena.controller
	rules = arena.match_rules
	await _until_real(func() -> bool: return ctl.watching.on(), 90.0)
	if not ctl.watching.reading():
		_no("it never came to watch")
	await _until_real(func() -> bool: return ctl.watched() != null, 20.0)
	var teams := {}
	for k in 12:
		var s: Node = ctl.watched()
		if s == null:
			break
		await _wait(0.8)
		var told: String = str(rules.cores[0].state)
		teams[int(s.team)] = told
		if arena.eyes(multiplayer.get_unique_id()) != s.team or not told in (["carried"] if s.team == 0 else ["hidden", "vault"]):
			_no("watching %d with the eyes of %d its data has the hidden Core as %s" % [s.team, arena.eyes(multiplayer.get_unique_id()), told])
		await _pic("lan_%d" % k)
		_tap(KEY_E)
		await _wait(0.1)
		await _until_real(func() -> bool: return ctl.watched() != null and ctl.watching._to == 0 and ctl.watching._dark <= 0.0, 8.0)
	if teams.size() != 2:
		_no("it saw the teams %s" % teams)
	print("[watch lan] saw ", teams)
	print("WATCH LAN ", "PASS" if _bad.is_empty() else "FAIL: %s" % "; ".join(_bad))
	get_tree().quit(0 if _bad.is_empty() else 1)


func _until_real(what: Callable, secs: float) -> void:
	while secs > 0.0 and not what.call():
		await _wait(0.2)
		secs -= 0.2


func _physics_process(_d: float) -> void:
	for s in _at.keys():
		if _at[s][0] == null:   # a place in space: [null, where, system]
			s.system = _at[s][2]
			s.global_position = _at[s][1]
			s.velocity = Vector3.ZERO
			continue
		var b: Node = _at[s][0]
		if is_instance_valid(s) and is_instance_valid(b):
			s.system = b.system
			s.global_position = b.global_position + _at[s][1]
			s.velocity = Vector3.ZERO


## Nothing on a watcher's screen says you or your, but YOUR TEAM IS OUT (vision).
var _you := {}
var _ships := false   # a label in space that would say it was there
var _read_t := 0.0

func _process(d: float) -> void:
	_read_t += d
	if _read_t < 0.2 or ctl == null or not ctl.watching.on() or ctl.watching.reading() or rules.winner >= 0:
		return
	_read_t = 0.0
	var words: Array = arena.galaxy._flat_labels.map(func(f: Array) -> String: return str(f[0]))
	_ships = _ships or words.any(func(t: String) -> bool: return " ships" in t)
	words += ctl._body_warn.fog_said + [ctl._body_warn.body_said, ctl.watching.said, ctl.watching.keys_said] + Array(hud.core_drawn)
	var stack: Array = [ctl]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is CanvasItem and not n.visible:
			continue
		if (n is Label or n is RichTextLabel) and n.is_visible_in_tree() and n.modulate.a > 0.05:
			words.append(n.text)
		stack.append_array(n.get_children())
	for t in words:
		for w: String in str(t).replace(":", " ").replace(",", " ").split(" "):
			if w.to_lower() in ["you", "your", "yours"] and not str(t).begins_with("YOUR TEAM IS OUT"):
				_you[str(t)] = true


func _no(what: String) -> void:
	print("[watch guard] ", what)
	_bad.append(what)


func _pic(n: String) -> void:
	if _dir != "":
		await _still(n)


func _spawn(team: int, design: String) -> Node:
	var s: Node = arena.ships[arena.spawn_ship_at(team, design, DesignLib.get_design(design), _me.global_position + Vector3(0, 900, 0), 0.0, int(_me.system))]
	s.set_meta("tutorial_safe", true)
	return s


## The next game second or more, by the game's own clock.
func _game(secs: float) -> void:
	var till: float = arena._time + secs
	while arena._time < till:
		await get_tree().process_frame


func _run() -> void:
	await _wait(4.0)
	ctl = arena.controller
	rules = arena.match_rules
	hud = rules._hud
	_me = arena.ships.get(arena.crew[1].ship)
	_me.set_meta("tutorial_safe", true)
	var home: Node = rules.home_base(0)
	var red: Node = rules.home_base(1)
	var yel: Node = rules.home_base(2)
	var r1 := _spawn(1, "Vanguard")
	var r2 := _spawn(1, "Ranger")
	var y1 := _spawn(2, "Vanguard")
	_at = {_me: [red, Vector3(0, 60, 1500)], r1: [red, Vector3(300, 60, 1100)], y1: [red, Vector3(120, 120, 850)], r2: [yel, Vector3(0, 100, 800)]}
	await _game(4.0)
	await _pic("0_before")
	rules.cores[0].state = "captured"
	rules.cores[0].holder = 1
	rules.cores[0].base = red.ship_id
	rules.cores[0].countdown = 0.1
	await _until(func() -> bool: return ctl.watching.on(), 3.0)
	# Six seconds to read why, over your own last picture.
	await _game(1.0)
	if not ctl.watching.reading() or ctl.watched() != null or ctl.watching.said != "" or not ctl._notice.text.begins_with("YOUR TEAM IS OUT: YOUR CORE broke in RED's vault"):
		_no("the first seconds: reading %s, watched %s, the plate says '%s'" % [ctl.watching.reading(), ctl.watched(), ctl._notice.text])
	await _pic("1_out")
	await _game(3.5)
	if ctl.watched() != null or not ctl._notice.text.begins_with("YOUR TEAM IS OUT") or ctl._notice.modulate.a < 0.9:
		_no("after 4.5 s the cause is gone: '%s'" % ctl._notice.text)
	_tap(KEY_E)   # does nothing yet
	await _until(func() -> bool: return ctl.watched() != null and ctl.watching._dark <= 0.0, 6.0)
	# It opens on the nearest ship; whose eyes stands at the top.
	_view("it opens", r1, "WATCHING RED: Vanguard 1")
	var line := "\n".join(hud.core_drawn)
	if not "YOUR TEAM IS OUT: you watch from here, RED or YELLOW will win" in line or "YOUR CORE" in line:
		_no("under the globe: '%s'" % line)
	await _pic("2_watch")
	# The news as the watched team has it, no order.
	for w: Array in [[2, r1, "VANGUARD 1 HAS THE YELLOW CORE"], [1, y1, "YELLOW STOLE THE RED CORE"]]:
		if CoreWords.stolen(arena, w[0], w[1], 1, true)[0] != w[2]:
			_no("a watcher reads %s, not %s" % [CoreWords.stolen(arena, w[0], w[1], 1, true), w[2]])
	# A person flies one: it leads its team, with their name.
	arena.crew[77] = {"team": 1, "ship": r2.ship_id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	Net.names[77] = "Dana"
	# Those in a fight come first: RED's and YELLOW's Vanguard beside RED's Outpost.
	if not ctl.watching.fights(r1) or not ctl.watching.fights(y1) or ctl.watching.fights(r2):
		_no("the stage: in a fight are %s" % [ctl.watching.around().filter(ctl.watching.fights).map(func(s: Node) -> String: return s.mark_name())])
	if ctl.watching.keys_said != "[E] next ship · in a fight":
		_no("the keys say '%s'" % ctl.watching.keys_said)
	var in_fight := []
	var seen := []
	for k in ctl.watching.around().size() - 1:
		_tap(KEY_E)
		await _until(func() -> bool: return ctl.watched() != null and ctl.watching._to == 0 and ctl.watching._dark <= 0.0, 3.0)
		await _game(0.5)
		var s: Node = ctl.watched()
		if s == null:
			_no("E number %d shows nothing" % (k + 1))
			continue
		seen.append([s.team, s.ship_id])
		in_fight.append(ctl.watching.fights(s))
		_view("E number %d" % (k + 1), s, "WATCHING %s: %s" % [Clarity.TEAM_NAMES[s.team], "Dana's Ranger 1" if s == r2 else s.mark_name()])
		if k < 5:
			await _pic("%d_E" % (3 + k))
	var ids := seen.map(func(w: Array) -> int: return w[1])
	var teams := seen.map(func(w: Array) -> int: return w[0])
	if seen.size() != ctl.watching.around().size() - 1 or r1.ship_id in ids or ids.any(func(i: int) -> bool: return ids.count(i) > 1) or 0 in teams or not 2 in teams:
		_no("round with E: %s" % [seen])
	if in_fight.rfind(true) > in_fight.count(true) - 1 or not in_fight[0]:
		_no("ships in a fight do not come first: %s" % [in_fight])
	# Q goes back to the one before.
	_tap(KEY_Q)
	await _until(func() -> bool: return ctl.watched() != null and ctl.watching._to == 0 and ctl.watching._dark <= 0.0, 3.0)
	await _game(0.3)
	if ctl.watched() == null or ctl.watched().ship_id != seen[-2][1]:
		_no("Q does not go back: %s after %s" % [ctl.watched(), seen])
	await _pic("7_Q")
	# What is said about its place is about that ship, without an order.
	for w: Array in [["TANGLED SPACE · you see only 600 m", "TANGLED SPACE · it sees only 600 m"], ["FLARE · here in 59 s · no shade near: jump out", "FLARE · here in 59 s · no shade near"],
			["BLACK HOLE · pulls you in, cruise past it to be slung", "BLACK HOLE · pulls it in"], ["COMET TAIL · others see you only within 400 m", "COMET TAIL · others see it only within 400 m"],
			["PLANET · Kera · surface 2 km   TURN AWAY", "PLANET · Kera · surface 2 km"], ["DARK MATTER LENS · you see every ship here no cloud hides, and every team sees you", "DARK MATTER LENS · it sees every ship here no cloud hides, and every team sees it"]]:
		if ctl._body_warn.told(w[0]) != w[1]:
			_no("a watcher reads '%s'" % ctl._body_warn.told(w[0]))
	arena.crew.erase(77)
	Net.names.erase(77)
	# The last seconds of a Core: one line under whose eyes, by its name.
	ctl.watching._go(r1, true)
	await _until(func() -> bool: return ctl.watched() == r1 and ctl.watching._dark <= 0.0, 3.0)
	rules.cores[1].state = "captured"
	rules.cores[1].holder = 2
	rules.cores[1].base = yel.ship_id
	rules.cores[1].countdown = 40.0
	await _until(func() -> bool: return ctl.plates.clock_stands(), 6.0)
	await _game(0.4)
	if not ctl._notice.text.begins_with("RED CORE BREAKS IN ") or Clarity.notice_now().intersects(ctl.watching.plate):
		_no("the countdown says '%s' at %s, whose eyes at %s" % [ctl._notice.text, Clarity.notice_now(), ctl.watching.plate])
	await _pic("8_clock")
	rules._core_home(1, red)
	# It is destroyed: its last place stays, then the next one of its team.
	r1.remove_meta("tutorial_safe")
	for m in r1.types.size():
		if Defs.family(r1.types[m]) == "reactor" or r1.types[m] in Defs.BRAINS:
			r1.hp[m] = 0.0
	r1._check_destroyed(arena)
	await _game(1.0)
	if ctl.watching.said != "WATCHING RED: Vanguard 1 is destroyed":
		_no("the ship is gone: '%s'" % ctl.watching.said)
	await _pic("9_gone")
	await _until(func() -> bool: return ctl.watched() != null and ctl.watched() != r1, 6.0)
	if ctl.watched() == null or ctl.watched() == r1 or ctl.watched().team != 1:
		_no("after it %s" % ctl.watched())
	# The ship you watch jumps: the view goes along.
	ctl.watching._go(r2, true)
	await _until(func() -> bool: return ctl.watched() == r2 and ctl.watching._dark <= 0.0, 4.0)
	_at[r2] = [red, Vector3(200, 100, 1200)]
	await _game(1.5)
	_view("after a jump", r2, "WATCHING RED: Ranger 1")
	if arena.galaxy.view_system != arena.galaxy.ship_system(r2):
		_no("after a jump the view shows system %d, the ship is in %d" % [arena.galaxy.view_system, arena.galaxy.ship_system(r2)])
	await _pic("a_jumped")
	# In a dark nebula: the line is about that ship.
	var ph: Node = arena.galaxy.phenomena
	var dark := {}
	for sy: Dictionary in arena.galaxy.data.systems:
		for f: Dictionary in sy.features:
			if dark.is_empty() and str(f.kind) == "nebula_dark":
				var p: Vector3 = arena.galaxy.to_world(int(sy.id), GalaxyGen.feature_pos(f, ph.clock()))
				if ph.nebula_at(p, int(sy.id)) == "nebula_dark":
					dark = {"sys": int(sy.id), "at": p}
	if dark.is_empty():
		_no("no dark nebula in this galaxy")
	else:
		_at[r2] = [null, dark.at, dark.sys]
		await _game(2.5)
		if ctl._body_warn.fog_said.filter(func(t: String) -> bool: return t.begins_with("DARK NEBULA · nobody sees past ")).is_empty():
			_no("in a dark nebula a watcher reads %s" % [ctl._body_warn.fog_said])
		await _pic("a_nebula")
		_at[r2] = [red, Vector3(200, 100, 1200)]
		await _game(1.5)
	# The map as that team has it.
	for m: int in [1, 2]:
		hud.map_mode = m
		await _game(1.0)
		await _pic("b_map%d" % m)
	hud.map_mode = 0
	await _game(0.5)
	# Your team has no yard any more: its key opens nothing (QA, 28 Dec).
	var eco: Node = arena.economy
	if eco != null and eco.view != null:
		_tap(KEY_Y)
		await _game(0.3)
		if eco.view.hud.panel_open():
			_no("Y opens the yard of a team that is out")
	else:
		_no("no economy here: Y is not tried")
	# It is taken: its last moment stays with the old team's eyes, then the next one.
	arena._ship_team(r2.ship_id, 2)
	await _game(0.6)
	if ctl.watching.said != "WATCHING RED: Ranger 1 was taken by YELLOW" or arena.eyes(1) != 1:
		_no("the ship is taken: '%s' with the eyes of %d" % [ctl.watching.said, arena.eyes(1)])
	await _pic("c_taken")
	await _until(func() -> bool: return ctl.watched() != r2, 6.0)
	if ctl.watched() == null or ctl.watched().team != 1:
		_no("after a ship that was taken comes %s" % ctl.watched())
	# Left behind: grey, and by whose it was.
	if _me.mark_name() != "Abandoned BLUE Dart 1" or Clarity.ship_glow(_me) != Clarity.glow(-1):
		_no("a ship left behind is '%s'" % _me.mark_name())
	# The end, told to somebody who was out long before.
	rules._eliminate(2, "CORE broke in RED's vault")
	await _until(func() -> bool: return rules.winner == 1, 3.0)
	await _game(2.0)
	if hud.end_said.is_empty() or hud.end_said[0] != "YOUR TEAM IS OUT" or not "RED WINS" in str(hud.end_said):
		_no("the end page says %s" % [hud.end_said])
	await _pic("d_end")
	if not _you.is_empty():
		_no("a watcher is spoken to: %s" % [_you.keys()])
	if not _ships:
		_no("no label in space was read")
	print("WATCH GUARD ", "PASS" if _bad.is_empty() else "FAIL: %s" % "; ".join(_bad))
	get_tree().quit(0 if _bad.is_empty() else 1)


func _until(what: Callable, secs: float) -> void:
	var till: float = arena._time + secs
	while arena._time < till and not what.call():
		await get_tree().process_frame


## This ship's view: the plate says it, and lies on nothing.
func _view(what: String, s: Node, words: String) -> void:
	var w: Watching = ctl.watching
	words += w.FIGHTS if w.said.ends_with(w.FIGHTS) else ""
	if w.said.ends_with(w.FIGHTS) != w.fights(s):
		_no("%s: '%s', in a fight: %s" % [what, w.said, w.fights(s)])
	if ctl.watched() != s or w.said != words or arena.eyes(1) != s.team or not w.keys_shown:
		_no("%s: %s with the eyes of %d, the plate '%s', not '%s'" % [what, ctl.watched(), arena.eyes(1), w.said, words])
	var others: Array = Clarity.card_windows + [ctl._globe.get_global_rect(), Clarity.own_ship_now()]
	for r: Rect2 in others:
		if r.has_area() and r.intersects(w.plate) or not get_viewport().get_visible_rect().encloses(w.plate):
			_no("%s: the plate at %s lies on %s" % [what, w.plate, r])
	if ctl._notice.text.begins_with("YOUR TEAM IS OUT") and ctl._notice.modulate.a > 0.0:
		_no("%s: the news stands beside the line that says the same" % what)
	if ctl._hud.text != "":
		_no("%s: top left still says '%s'" % [what, ctl._hud.text])
	# The pilot (a bot) may have changed its lock since the window was picked:
	# picked anew it must be right; hidden, it shows nothing.
	if ctl._split.visible:
		ctl._split._pick_cards()
	for c: Node in ctl._split.cards if not Clarity.card_windows.is_empty() else []:
		if c.ship_id != s.target_id:
			_no("%s: the window shows %s, which the pilot has not locked" % [what, c.display_name()])
	if TeamSign.drawn.size() < 2 and not Clarity.card_windows.is_empty():
		_no("%s: no team sign beside the names" % what)


func _tap(k: Key) -> void:
	for down in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = k
		ev.physical_keycode = k
		ev.pressed = down
		Input.parse_input_event(ev)
