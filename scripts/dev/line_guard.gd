extends "res://scripts/dev/lock_shots.gd"
## The crew's line (CrewLine) in every state, seated and on foot, whole on the
## ship bar; the picture from outside names the fight; a gunner's laser cuts ore
## and nothing else does (specs/crew-line-plan.md). Needs a display (xvfb):
##   --offline --galaxy --seed=5 --pirates=0 --no-bot-teams --no-loading --line-guard[=DIR]
## [--line-size=1280|1920] [--line-part=states|cuts|ships|friend|map] [--line-ship=Lighthouse]

const SIZES := [Vector2i(1280, 720), Vector2i(1920, 1080)]

const PILOT := 90

var econ: Node
var base: Node
var ctl: Node
var _me: Node
var _foe: Node
var _hold := Callable()   # done every physics frame: a state the game would undo
var _size: Vector2i
var _shots := 0
var _only := 0
var _flown := true   # a person at the helm
var _part := ""
var _view: Node = preload("res://scripts/dev/guard_view.gd").new()


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--line-guard="):
			_dir = a.trim_prefix("--line-guard=")
		elif a.begins_with("--line-size="):
			_only = int(a.get_slice("=", 1))
		elif a.begins_with("--line-part="):
			_part = a.get_slice("=", 1)
	add_child(_view)
	_run.call_deferred()


func _physics_process(_d: float) -> void:
	if _me != null and _flown and not arena.crew.has(PILOT):   # a person flies: no bot's goal in the line
		arena.crew[PILOT] = {"team": _me.team, "ship": _me.ship_id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	if _hold.is_valid():
		_hold.call()


func _snap(what: String) -> void:
	await _view.still("" if _dir == "" else "%s/%s_%d.png" % [_dir, what, _size.x])


func _spawn(team: int, design: String, off: Vector3) -> Node:
	return arena.ships[arena.spawn_ship_at(team, design, DesignLib.get_design(design), base.global_position + off, 0.0, int(base.system))]


func _sit(seat: String) -> void:
	arena._put_in_seat(1, _me.ship_id, seat)
	arena._sync_crew.rpc(arena.crew)


func _stand(s: Node) -> void:
	arena._put_on_foot(1, s.ship_id, ShipInterior.tile_center(ShipInterior.seat_tile(s, "gun1")))
	arena._sync_crew.rpc(arena.crew)


func _run() -> void:
	await _wait(4.0)
	econ = arena.economy
	ctl = arena.controller
	var team: int = arena.crew[1].team
	base = econ.team_bases(team)[0]
	var design := "Vanguard"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--line-ship="):   # the bar of a ship with many rooms
			design = a.get_slice("=", 1)
	_me = _spawn(team, design, Vector3(0, 6000, 0))
	_foe = _spawn(1 - team, "Ranger", Vector3(0, 6000, -30000))
	econ.jumps_left[_me.ship_id] = EconDefs.START_JUMPS
	_foe.set_meta("tutorial_safe", true)   # our gunners shoot at it: it has to last
	var bad := ""
	for size: Vector2i in SIZES:
		if bad == "" and _part != "cuts" and _only in [0, size.x]:
			_size = size
			get_window().size = size
			await _wait(0.5)
			if _part in ["", "states"]:
				bad = await _states()
	if bad == "" and _part in ["", "cuts"]:
		bad = await _cuts()
	if bad == "" and _part in ["", "ships"]:
		bad = await _ships()
	if bad == "" and _part in ["", "friend"]:
		bad = await _friend()
	if bad == "" and _part in ["", "map"]:
		bad = await _map()
	print("LINE GUARD %s" % ("PASS" if bad == "" else "FAIL: " + bad))
	get_tree().quit(0 if bad == "" else 1)


## The line once it says what is asked, or what it said last.
func _said(want: String, secs := 5.0) -> String:
	var t := 0.0
	while t < secs:
		await _wait(0.1)
		t += 0.1
		if want != "" and str(ctl.crew_line().text).begins_with(want):
			break
	await _wait(0.1)
	return ctl.crew_line().text


## Seated and on foot: the words, amber or not, and all of them on the bar.
func _look(state: String, want: String, warn: bool, hold: Callable) -> String:
	_hold = hold
	for seat in ["gun1", ""]:
		if seat != "":
			_sit(seat)
		else:
			_stand(_me)
		var got := await _said(want)
		await _snap("%s_%s" % [state, "seat" if seat != "" else "foot"])
		if not got.begins_with(want) or want == "" and got != "":
			return "%s, %s: the line says '%s'" % [state, seat, got]
		if ctl.crew_line().warn != warn:
			return "%s: amber is %s" % [state, not warn]
		var drawn: Array = ctl.ship_bar.line_drawn
		for w in ctl._markers.edge_words:   # Mosquito 1 lay over its own arrow
			if ctl._markers.edge_arrows.any(func(r): return r.grow(-2.0).intersects(w[1])):
				return "%s, %s: '%s' lies over an arrow at the edge" % [state, seat, w[0]]
		if want != "" and (drawn.is_empty() or drawn[1] > drawn[2]):
			return "%s, %s: not whole on the bar: %s" % [state, seat, drawn]
	return ""


func _at(s: Node, off: Vector3) -> void:
	s.global_position = base.global_position + off
	s.velocity = Vector3.ZERO


func _tab(down: bool) -> void:
	var e := InputEventKey.new()
	e.keycode = KEY_TAB
	e.physical_keycode = KEY_TAB
	e.pressed = down
	Input.parse_input_event(e)


func _states() -> String:
	var dock := Vector3(0, 0, base.radius + _me.radius + 20.0)
	var here: String = str(arena.galaxy.system(arena.galaxy.ship_system(_me)).name).to_upper()
	var full: PackedFloat32Array = PackedFloat32Array(_me.max_hp)
	var bad := await _look("here", "IN " + here, false, func(): _at(_me, Vector3(0, 6000, 0)))
	if bad == "":
		bad = await _look("jump", "JUMP TO ", false, func():
			_at(_me, Vector3(0, 6000, 0))
			_me.jump_charge = 0.5)
		_me.jump_charge = 0.0
	if bad == "":
		bad = await _look("mine", "HOLD · ", false, func():
			_at(_me, Vector3(0, 6000, 0))
			_me.set_meta("mined_t", econ.time))
		if bad == "" and not RegEx.create_from_string("^HOLD · \\d+ of \\d+$").search(str(ctl.crew_line().text)):
			bad = "while mining the line says '%s', not how much is in the hold" % str(ctl.crew_line().text)
		# All in use, but not full: 95 of 100 is no "no room free" (critic, 29 Dec). Then full: one line, not both.
		if bad == "":
			econ.store().put(_me, "ferrite_ore", 99999.0)
			_me.set_meta("hold_full", true)
			bad = await _look("hold_full", CrewLine.HOLD_FULL_CREW, false, func():
				_at(_me, Vector3(0, 6000, 0))
				_me.set_meta("mined_t", econ.time))
			if bad == "":   # the order is the pilot's
				_sit("helm")
				var got := await _said(CrewLine.HOLD_FULL)
				await _snap("hold_full_helm")
				var big: Rect2 = ctl._pilot_hud.full_centre if ctl.get("_pilot_hud") != null else Rect2()
				if big.has_area() and Clarity.notice_now().intersects(big):
					bad = "HOLD FULL at %s lies on the news at %s" % [big, Clarity.notice_now()]
				if got != CrewLine.HOLD_FULL or not ctl.crew_line().warn:
					bad = "at the helm with a full hold the line says '%s', amber %s" % [got, ctl.crew_line().warn]
			if bad == "":   # pointed at, the line says where to empty it
				_tab(true)
				await _wait(0.6)
				get_viewport().warp_mouse(ctl.ship_bar.position + ctl.ship_bar._line_rect().get_center() * ctl.ship_bar._scale)
				await _wait(0.5)
				await _snap("hold_full_pointed")
				var tip: Array = ctl.ship_bar.tip_said.duplicate() if ctl.ship_bar._hover_kind == "line" else []
				_tab(false)
				await _wait(0.4)
				if " ".join(tip.map(func(l: String) -> String: return l.strip_edges())) != CrewLine.HOLD_FULL_NEXT or ctl.ship_bar._hover_kind != "":
					bad = "HOLD FULL pointed at says %s, and without TAB the bar still points at '%s'" % [tip, ctl.ship_bar._hover_kind]
			if bad == "":   # full to the brim, though no pickup was refused: never "320 of 320" (vision, 29 Dec)
				_me.remove_meta("hold_full")
				bad = await _look("brim", CrewLine.HOLD_FULL_CREW, false, func(): _at(_me, Vector3(0, 6000, 0)))
			if bad == "":   # some of it gone, nobody cuts
				econ.store().take(_me, "ferrite_ore", 30.0)
				_me.remove_meta("mined_t")
				bad = await _look("hold", "HOLD · ", false, func(): _at(_me, Vector3(0, 6000, 0)))
			econ.store().take(_me, "ferrite_ore", 99999.0)
			_me.remove_meta("hold_full")
		_me.remove_meta("mined_t")
	if bad == "":
		bad = await _look("mend", "DOCKED · repairing ", false, func():
			_at(_me, dock)
			for i in full.size():
				_me.hp[i] = minf(_me.hp[i], full[i] * 0.6))
	if bad == "":
		bad = await _look("done", "DOCKED · ready", false, func():
			_at(_me, dock)
			for i in full.size():
				_me.hp[i] = full[i]
			var did: Dictionary = _me.get_meta("dock_did", {})
			for k in ["mend", "unload", "arm", "short_t"]:
				did.erase(k)
			did["last"] = econ.time)
	if bad == "":   # nothing more to do there, and still docked: never "IN CORNIMOR"
		bad = await _look("stays", "DOCKED", false, func():
			_at(_me, dock)
			for i in full.size():
				_me.hp[i] = full[i]
			var did: Dictionary = _me.get_meta("dock_did", {})
			for k in ["mend", "unload", "arm", "short_t", "last", "came"]:
				did[k] = -100.0)
		if bad == "" and ctl.crew_line().text != "DOCKED":
			bad = "docked for long with nothing to do: the line says '%s'" % ctl.crew_line().text
	if bad == "":   # a store without Volatiles, as after a big print: everybody aboard reads it before the gate does
		econ.bank_owed.erase(int(_me.team))   # start money that waits would fill the store again
		var had: float = econ.store().take(base, "volatiles", econ.store().count(base, "volatiles"))
		econ.jumps_left[_me.ship_id] = 0
		bad = await _look("dry", "DOCKED · JUMP TANK EMPTY", true, _hold)
		econ.store().put(base, "volatiles", had)
		econ.jumps_left[_me.ship_id] = EconDefs.START_JUMPS
	if bad == "":
		bad = await _look("waits", "DOCKED · repair", true, func():
			_at(_me, dock)
			for k in ["unload", "arm"]:   # its guns may still load here
				_me.get_meta("dock_did", {})[k] = -100.0
			econ._dock_did(_me, "short", "ferrite")
			econ._dock_did(_me, "short_t"))
	if bad == "":   # a full store takes no ore, and the line says so
		var was: Dictionary = econ.store().store(base.ship_id).duplicate()
		bad = await _look("full", "DOCKED · store full", true, func():
			_at(_me, dock)
			for k in ["mend", "arm", "short_t", "unload"]:
				_me.get_meta("dock_did", {})[k] = -100.0
			for i in full.size():
				_me.hp[i] = full[i]
			econ.store().put(base, "ferrite", 99999.0)
			econ.store().put(base, "volatiles", 99999.0)
			econ.store().put(_me, "ferrite_ore", 99999.0))
		econ.clear_materials(_me)
		econ.set_materials(base, was)
	if bad == "":   # an enemy beside the dock who hits nothing: still a fight, and what the dock does for us
		var shot := func(at: float, arms: bool) -> void:
			_at(_me, dock)
			_at(_foe, dock + Vector3(0, 0, at))
			_foe.inputs = {}
			_me.last_hit = -100.0
			for i in full.size():
				_me.hp[i] = full[i]
			for k in ["mend", "unload", "arm", "short_t", "last", "came"]:
				_me.get_meta("dock_did", {})[k] = -100.0
			if arms:
				econ._dock_did(_me, "arm")
		bad = await _look("dock_fight", "FIGHT AT THE DOCK · arming", true, func(): shot.call(400.0, true))
		if bad == "":
			bad = await _look("dock_fight_only", "FIGHT AT THE DOCK", true, func(): shot.call(400.0, false))
			if bad == "" and ctl.crew_line().text != "FIGHT AT THE DOCK":
				bad = "nothing is served, and the line says '%s'" % ctl.crew_line().text
		if bad == "":   # 700 m off, it shoots and misses
			bad = await _look("dock_missed", "FIGHT AT THE DOCK", true, func():
				shot.call(700.0, false)
				_foe.set_meta("last_fire", Defs.game_time()))
		_foe.set_meta("last_fire", -100.0)
		if bad == "":   # ... or hits every 7 s
			bad = await _look("dock_hit", "FIGHT AT THE DOCK", true, func():
				shot.call(700.0, false)
				if Defs.game_time() - float(_me.get_meta("foe_hit_t", -100.0)) >= 7.0:
					_me.set_meta("foe_hit_t", Defs.game_time()))
			var hit_hold := _hold
			for k in 80 if bad == "" else 0:   # over a whole round of it, never a calm word between
				await _wait(0.1)
				if not str(ctl.crew_line().text).begins_with("FIGHT AT THE DOCK"):
					bad = "hit every 7 s, after %.1f s the line says '%s'" % [k * 0.1, ctl.crew_line().text]
					break
			_hold = hit_hold
		if bad == "":   # out of the dock's reach, the enemy with us: the line is gone
			_hold = func():
				_at(_me, Vector3(0, 6000, 0))
				_at(_foe, Vector3(0, 6000, 400))
				_me.last_hit = Defs.game_time()
			await _wait(1.0)
			if ctl.crew_line().text != "":
				bad = "left the dock, and the line says '%s'" % ctl.crew_line().text
		_me.set_meta("foe_hit_t", -100.0)
		if bad == "":   # the enemy left
			bad = await _look("dock_quiet", "DOCKED", false, func(): shot.call(5000.0, false))
	if bad == "":
		bad = await _fights()
	_hold = Callable()
	return bad


func _fights() -> String:
	var bad := await _look("fight", "", false, func():
		_at(_me, Vector3(0, 6000, 0))
		_at(_foe, Vector3(0, 6000, -540))
		_foe.inputs = {}
		_me.last_hit = Defs.game_time()
		_me.target_id = _foe.ship_id)
	if bad != "":
		return bad
	await _wait(2.5)
	for i in 50:   # a busy machine is slower to change the title
		if not ctl._window_title.text.ends_with("FIGHT"):
			break
		await _wait(0.1)
	await _snap("outside_target")
	var t: String = ctl._window_title.text
	if not t.begins_with("YOUR SHIP · target Ranger, ") or not t.ends_with(" m") or ctl._window_style.border_color != ctl.FIGHT_RED:
		return "locked on, the picture from outside is called '%s' (target %d of %d, %d m away, in sight %s, words %s, said %s, system %d %d)" % [t, _me.target_id, _foe.ship_id, int(_me.global_position.distance_to(_foe.global_position)), _foe.visible, CrewLine.outside_title(arena, _me), ctl._window_said, _me.system, _foe.system]
	_hold = func():
		_at(_me, Vector3(0, 6000, 0))
		_at(_foe, Vector3(0, 6000, -30000))
		_me.target_id = 0
		_me.last_hit = Defs.game_time()
	await _wait(3.0)
	await _snap("outside_fight")
	t = ctl._window_title.text
	if t != "YOUR SHIP · FIGHT" or ctl._window_style.border_color != ctl.FIGHT_RED:
		return "shot at without a lock, the picture is called '%s'" % t
	# Aboard their ship you read nothing of what it is about.
	_stand(_foe)
	_hold = func(): _at(_foe, Vector3(0, 6000, 0))
	await _wait(3.0)
	await _snap("aboard_theirs")
	var got: Array = [ctl.crew_line().text, ctl._window_title.text]
	_stand(_me)
	_me.last_hit = -100.0
	_me.last_fired = -100.0
	_me.remove_meta("last_fire")
	return "" if got == ["", "OUTSIDE"] else "aboard an enemy ship the line and the picture say %s" % [got]


## A person at a gunner's laser takes pieces off the rock; nobody at the gun, and
## a ship with mining switched off do not. It is no fight.
func _cuts() -> String:
	var pro := _spawn(_me.team, "Prospector", Vector3(0, 6000, 400))
	_me = pro
	_flown = false
	arena.crew.erase(PILOT)
	var k := -1
	for i in econ.rock_info.size():
		if econ.asteroids.minable(i) and econ.same_sys(econ.rock_sys(i), econ.sys_of(pro)) and econ.rock_info[i].amount > 5.0:
			k = i
			break
	if k < 0:
		return "no rock with ore in the home system"
	var spot: Vector3 = arena.rocks[k][0] + Vector3(0, 0, arena.rocks[k][1] + pro.radius + 40.0)
	var aim: Vector3 = (arena.rocks[k][0] - spot).normalized()
	var had := {}
	var foe: Node = null
	for who in ["person", "off", "bot", "foe"]:
		econ.mining_off.erase(pro.ship_id)
		if who == "off":
			econ.mining_off[pro.ship_id] = true
		if who == "bot":
			arena._put_on_foot(1, pro.ship_id, ShipInterior.tile_center(ShipInterior.seat_tile(pro, "helm")))
		else:
			_sit("gun1")
		if who == "foe":
			foe = _spawn(1 - _me.team, "Ranger", spot - base.global_position + Vector3(0, 0, 300))
			pro.target_id = foe.ship_id
		pro.remove_meta("last_fire")
		pro.last_fired = -100.0
		var m: Dictionary = econ.asteroids.model(k)
		_hold = func():
			pro.global_position = spot
			pro.velocity = Vector3.ZERO
			for i in pro.types.size():
				if pro.types[i] == "mining":
					pro.hp[i] = 0.0   # the ship's own tools rest
			pro.aim_gun1 = aim
			_shots += 1
			pro.inputs["gun1"] = {"aim": aim, "volley": _shots}
		await _wait(1.0)
		var before := _sum(m)
		var click := false   # at any moment: a word of the bar's under its tiles takes the row's place
		for z in 16:
			await _wait(0.5)
			click = click or ctl.find_child("GunSight", true, false).keys_now.any(func(q): return q[0] == "CLICK")
		if who == "person":   # nobody at the helm: nobody runs the mining lasers (no automation)
			if ControlLinks.mining_manned(pro, pro.types.find("mining"), arena):
				return "nobody flies and the mining lasers run"
			pro.set_meta("dev_people", ["helm"])
			if not ControlLinks.mining_manned(pro, pro.types.find("mining"), arena):
				return "somebody flies, a person is at the gun, and the mining lasers rest"
			pro.remove_meta("dev_people")
			# A long time alone at the gun: what went off meanwhile is no news any more.
			await _wait(6.0)
			if not "cut ore" in ctl._volley_bar.tool_now:
				return "15 s at the gun beside a rock, and under it stands '%s', not how to cut" % ctl._volley_bar.tool_now
		had[who] = [before - _sum(m), pro.last_fired > 0.0, ctl._volley_bar.tool_now, ctl.crew_line().text, click]
		await _snap("cut_" + who)
	_hold = Callable()
	# One bolt takes the piece it meets, and the words ask for the right aim.
	var j: int = econ.asteroids.struck(k, spot, aim)
	var left: float = econ.asteroids.model(k).hp[j]
	econ.asteroids.chip(pro, k, spot, aim, 0.5)
	if absf(left - econ.asteroids.model(k).hp[j] - 0.5 * (1.0 if econ.asteroids.model(k).ore[j] == 1 else GunCut.GREY)) > 0.01:
		return "a bolt does not work on the piece it hits"
	Clarity.gun_bears = true
	var cues := [GunCut.cue(arena, pro, spot, aim), GunCut.cue(arena, pro, spot, -aim)]
	Clarity.gun_bears = false
	Clarity.gun_bears_frame = Engine.get_process_frames()
	cues.append(GunCut.cue(arena, pro, spot, aim))
	if not cues[0].begins_with("[CLICK] cut ore: aim at the ") or not cues[1].begins_with("aim at a rock") or cues[2] != "":
		return "the words at a rock, beside it and with the gun blocked: %s" % [cues]
	if had.person[0] <= 0.0 or had.person[1] or not "cut ore" in had.person[2] or not str(had.person[3]).begins_with("HOLD"):
		return "a person at the gun beside a rock: [cut, counts as a fight, words] %s" % [had.person]
	if had.person[4]:
		return "beside a rock CLICK stands on the screen twice, as fire and as cut ore"
	if "cut ore" in had.foe[2] or not had.foe[4]:
		return "an enemy in reach, and the gunner's key row does not say fire: %s" % [had.foe]
	if had.off[0] > 0.0 or "cut ore" in had.off[2]:
		return "mining is off and the gunner still cuts: %s" % [had.off]
	if had.bot[0] > 0.0:
		return "a gun with nobody at it cuts ore: %s" % [had.bot]
	return ""


func _sum(m: Dictionary) -> float:
	var n := 0.0
	for j in m.hp.size():
		n += maxf(m.hp[j], 0.0) * m.alive[j]
	return n


## A shell from the enemy at ship t.
func _shell(t: Node) -> void:
	var from: Vector3 = t.global_position + Vector3(0, t.radius + 60.0, 0)
	arena.fire(_foe, "laser_lite", from, (t.global_position - from).normalized() * 200.0)


## The news lines of the next `secs`.
func _news(secs: float) -> Array:
	var got := []
	var hear := func(text: String) -> void: got.append(text)
	ctl.said.connect(hear)
	await _wait(secs)
	ctl.said.disconnect(hear)
	return got.filter(func(t): return "UNDER" in t)


## An empty ship of ours is shot at the dock: one word for it, by the Outpost's rule.
## The Outpost's own line waits for a hit on the Outpost, and comes at once then.
func _ships() -> String:
	var rules: Node = arena.match_rules
	var her: Node = _spawn(_me.team, "Ranger", Vector3(0, 0, base.radius + 60.0))
	her.set_meta("bots_gone", true)
	var name: String = her.mark_name().to_upper()
	_hold = func():
		_at(_me, Vector3(900, 0, 0))
		_at(her, Vector3(0, 0, base.radius + her.radius + 20.0))
		_at(_foe, Vector3(0, 6000, -30000))
	_sit("gun1")
	await _wait(8.0)   # what a new seat says stands first, news never cuts it
	if arena._crew_aboard(her) > 0 or econ.docked_base(her) != base:
		return "ships: she is not empty at the dock (%d aboard)" % arena._crew_aboard(her)
	_shell(her)
	var got := await _news(3.0)
	var want := "YOUR %s UNDER FIRE: at the dock, " % name
	if got.size() != 1 or not got[0].begins_with(want):
		return "ships: she is hit the first time, and we read %s" % [got]
	var far: float = _me.global_position.distance_to(her.global_position)
	if absf(float(got[0].trim_prefix(want)) - far) > 30.0 or ctl.notice_now() != got[0]:
		return "ships: %d m off, we read '%s', at the top stands '%s'" % [far, got[0], ctl.notice_now()]
	if Sfx.news_last != "base_blow" or not ctl._board_plate():
		return "ships: not the Outpost line's sound and plate"
	await _snap("ship_fire")
	_shell(her)
	got = await _news(3.0)
	if not got.is_empty():
		return "ships: hit again within a minute, and we read %s" % [got]
	# The Outpost was not hit so far, whatever happened at its dock; its own line comes with its first hit.
	if int(base.get_meta("foe_hit_n", 0)) != 0:
		return "ships: the Outpost counts a hit it never had"
	_shell(base)
	got = await _news(3.0)
	if got.size() != 1 or not got[0].begins_with("YOUR OUTPOST UNDER ATTACK: here, "):
		return "ships: the first shell on the Outpost, and we read %s" % [got]
	# A minute without a hit, and it is news again.
	var ago := func() -> void:
		rules._base_hits[her.ship_id][1] -= 60.0
		rules._ship_calls[her.team][0] -= 60.0
	ago.call()
	_shell(her)
	got = await _news(3.0)
	if got.size() != 1 or not got[0].begins_with(want):
		return "ships: hit after a minute, and we read %s" % [got]
	# Somebody of ours aboard: no line.
	ago.call()
	arena.crew[91] = {"team": her.team, "ship": 0, "seat": "", "walk": her.ship_id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	_shell(her)
	got = await _news(3.0)
	arena.crew.erase(91)
	if not got.is_empty():
		return "ships: somebody is aboard her, and we read %s" % [got]
	# Two at once: one line, about the bigger, and how many more.
	await _wait(5.0)
	var small: Node = _spawn(_me.team, "Dart", Vector3(0, 0, -base.radius - 40.0))
	small.set_meta("bots_gone", true)
	var stay := func() -> void:
		_at(_me, Vector3(900, 0, 0))
		_at(her, Vector3(0, 0, base.radius + her.radius + 20.0))
		_at(small, Vector3(0, 0, -base.radius - small.radius - 20.0))
	_hold = func():
		stay.call()
		_at(_foe, Vector3(0, 6000, -30000))
	await _wait(0.5)
	ago.call()
	_shell(small)
	_shell(her)
	got = await _news(3.0)
	if got.is_empty() or not got[-1].begins_with(want) or not got[-1].ends_with("  ·  1 MORE"):
		return "ships: two are hit at once, and we read %s" % [got]
	await _snap("ship_fire_two")
	await _wait(5.0)
	# In a fight of our own it never cuts the line that stands. That one stands for 40 s
	# and she is still shot at: ours comes when the place is free, with today's metres.
	var x := [900.0]
	_hold = func():
		stay.call()
		_at(_me, Vector3(x[0], 0, 0))
		_at(_foe, Vector3(x[0], 0, 400))
		_me.last_hit = Defs.game_time()
	await _wait(1.0)
	if not Clarity.fight_now:
		return "ships: a foe at 400 m and no fight"
	for again in 2:   # the second time the firing stops after 5 s
		ago.call()
		ctl._show_notice("GUN 1 BROKEN" if again == 0 else "GUN 2 BROKEN")
		var stands: String = ctl.notice_now()
		ctl.plates.now.until += 36.0
		x[0] = 900.0
		var seen := ""
		for k in 47:
			if k % 4 == 1 and (again == 0 or k < 5):
				_shell(her)
			await _wait(1.0)
			x[0] = 900.0 + 5.0 * k
			var top: String = ctl.notice_now()
			if k < 38 and top != stands:
				return "ships: in our own fight '%s' stands over '%s' after %d s" % [top, stands, k]
			if top.begins_with(want):
				seen = top
				break
		if not Clarity.fight_now or (seen != "") != (again == 0):
			return "ships: our own line stood for 40 s, %s, and then we read '%s'" % ["she is still shot at" if again == 0 else "the firing has stopped", seen]
		if again == 0 and float(seen.trim_prefix(want)) < 1040.0 and not seen.contains(" km"):
			return "ships: she is 1.1 km away by now, and we read '%s'" % seen
		await _wait(6.0)
	_hold = Callable()
	return ""


## The same ship with Ben aboard: who is far off reads it, by the same rule, unless
## Ben went looking for the fight; from another system a white line without the bell.
func _friend() -> String:
	var rules: Node = arena.match_rules
	var her: Node = _spawn(_me.team, "Ranger", Vector3(0, 3000, 0))
	her.set_meta("bots_gone", true)
	var ago := func() -> void:
		if rules._base_hits.has(her.ship_id):
			rules._base_hits[her.ship_id][1] -= 60.0
		if rules._ship_calls.has(her.team):
			rules._ship_calls[her.team][0] -= 60.0
	_sit("gun1")
	var x := [2500.0]
	_hold = func():
		_at(_me, Vector3(x[0], 0, 0))
		_at(her, Vector3(0, 3000, 0))
		_at(_foe, Vector3(0, 6000, -30000))
	Net.players[91] = "Ben"
	arena.crew[91] = {"team": her.team, "ship": her.ship_id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	arena._sync_crew.rpc(arena.crew)
	var name: String = "BEN'S %s UNDER FIRE: " % her.mark_name().to_upper()
	var plan := [   # what, metres of mine to the side, in the next system, Ben shot first, what we read, amber
		["caught, me in the same system", 2500.0, false, false, name + "3.9 km", true],
		["hit again inside a minute", 2500.0, false, false, "", true],
		["caught, me in the next system", 2500.0, true, false, name + "in ", false],
		["Ben shot at an enemy first", 2500.0, false, true, "", true],
		["and is hit again in that fight", 2500.0, false, false, "", true],
		["caught, me 900 m beside", 100.0, false, false, "", true]]
	for k in 200:   # what a match begins with has been read
		if ctl.notice_now() == "":
			break
		await _wait(0.1)
	var bad := ""
	var home: int = _me.system
	for row: Array in plan:
		x[0] = row[1]
		if row[1] < 1000.0:
			_hold = func():
				_at(her, Vector3(0, 3000, 0))
				_at(_me, Vector3(900, 3000, 0))
		her.hp = PackedFloat32Array(her.max_hp)   # my shells are real
		if row[2]:   # what the new place is called stands first
			_me.system = arena.galaxy.system(home).links[0]
		await _wait(14.0 if row[2] else 5.0)
		if row[3]:
			her.set_meta("last_fire", Defs.game_time())
			her.set_meta("did_hit_t", Defs.game_time())
			await _wait(1.2)
		if not "again" in row[0]:
			ago.call()
			rules._sought.clear()
		Sfx.news_last = ""
		_shell(her)
		var got := await _news(3.0)
		print("[friend] %s: %s, sound '%s', plate %s" % [row[0], got, Sfx.news_last, ctl._board_plate()])
		if row[4] == "" and not got.is_empty() or row[4] != "" and (got.size() != 1 or not got[0].begins_with(row[4])):
			bad = "%s: we read %s" % [row[0], got]
		elif row[4] != "" and (ctl.notice_now() != got[0] or ctl._board_plate() != row[5] or (Sfx.news_last == "base_blow") != row[5]):
			bad = "%s: at the top '%s', warning plate %s, sound '%s'" % [row[0], ctl.notice_now(), ctl._board_plate(), Sfx.news_last]
		if row[4] != "":
			await _snap("friend_" + ("near" if row[5] else "far"))
		_me.system = home
		if row[3]:   # that fight is long over for the rows after the next
			her.set_meta("last_fire", -100.0)
			her.set_meta("did_hit_t", -100.0)
		if bad != "":
			break
	if bad == "":   # an empty one beside: the one with Ben is named
		var big: Node = _spawn(_me.team, "Vanguard", Vector3(0, 3000, 600))
		big.set_meta("bots_gone", true)
		_hold = func():
			_at(_me, Vector3(2500, 0, 0))
			_at(her, Vector3(0, 3000, 0))
			_at(big, Vector3(0, 3000, 600))
		her.hp = PackedFloat32Array(her.max_hp)
		await _wait(5.0)
		ago.call()
		rules._sought.clear()
		_shell(big)
		_shell(her)
		var got := await _news(4.0)
		if got.is_empty() or not got[-1].begins_with(name) or not got[-1].ends_with("  ·  1 MORE"):
			bad = "Ben's and an empty Vanguard are hit at once: we read %s" % [got]
	arena.crew.erase(91)
	Net.players.erase(91)
	arena._sync_crew.rpc(arena.crew)
	rules._sought.clear()
	return "friend: " + bad if bad != "" else ""


## The map says it too: a ring round each ship of ours that is shot at and the
## line's own words, until 10 s after the last hit; on the galaxy map round its system.
func _map() -> String:
	var hud: Control = arena.match_rules._hud
	var rules: Node = arena.match_rules
	var home: int = _me.system
	var her: Node = _spawn(_me.team, "Gleaner", Vector3(0, 0, 60000))
	var big: Node = _spawn(_me.team, "Vanguard", Vector3(9000, 0, 60000))
	for s in [her, big]:
		s.set_meta("bots_gone", true)
	Net.players[91] = "Ben"
	arena.crew[91] = {"team": her.team, "ship": her.ship_id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	_sit("gun1")
	arena._sync_crew.rpc(arena.crew)
	var fire := [true]
	_hold = func():
		_at(_me, Vector3(2500, 0, 0))
		_at(her, Vector3(0, 0, 60000))
		_at(big, Vector3(9000, 0, 60000))
		_at(_foe, Vector3(0, 60000, -30000))
		for s in [her, big] if fire[0] else []:
			ShipSystems.mark_foe_hit(s, _foe.team)
	var bad := ""
	for what: String in ["near", "far", "quiet"]:
		if what == "far":
			_me.system = arena.galaxy.system(home).links[0]   # and the empty one in a third system
			big.system = arena.galaxy.system(_me.system).links.filter(func(l): return l != home)[0]
		if what == "quiet":
			_me.system = home
			big.system = home
			fire[0] = false
			await _wait(8.5)
			if not her.get_meta("ship_hit", false):
				bad = "map: 8 s without a hit and the ring is gone already"
				break
			await _wait(3.0)
		hud.map_mode = 2 if what == "far" else 1
		await _wait(2.0)
		var drawn: Array = hud.calls_said.duplicate()
		await _snap("map_" + what)
		hud.map_mode = 0
		print("[map] %s: %s in %d rings, Ben's is %d" % [what, drawn, hud.rings_drawn, her.ship_id])
		if what == "near" and hud.rings_drawn != 1:
			bad = "map: two ships 9 km apart have %d rings" % hud.rings_drawn
			break
		drawn.sort()
		if drawn != ([] if what == "quiet" else [her.ship_id, big.ship_id]) or what == "near" and hud._ship_call(her) != "BEN'S GLEANER UNDER FIRE":
			bad = "map, %s: it marks ships %s" % [what, drawn]
			break
	arena.crew.erase(91)
	Net.players.erase(91)
	arena._sync_crew.rpc(arena.crew)
	_me.system = home
	_hold = Callable()
	return bad
