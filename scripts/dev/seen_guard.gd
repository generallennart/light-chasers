extends "res://scripts/dev/lock_shots.gd"
## Guard: what the pilot reads about being seen is true (specs/seen-plan.md,
## vision 28 Dec). In the starless void: nobody near, a pirate locked at 211 m, a
## shot fired; in a glowing nebula a foe that has me from afar, and one my team
## does not see. The rule without a picture: void_guard.gd. Needs a display:
##   --offline --galaxy --teams=2 --seed=5 --pirates=0 --no-bot-teams --no-loading --system-pick=rogue,quiet_nebula --seen-guard[=DIR]

var ctl: Node
var _me: Node
var _hidden: Node = null   # this one stays cloaked, though it has no generator
var _at := {}      # ship -> [where, system]
var _bad: Array = []
var _fires := false   # a gun of mine speaks all the time


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seen-guard="):
			_dir = a.trim_prefix("--seen-guard=")
			DirAccess.make_dir_recursive_absolute(_dir)
	_run.call_deferred()


func _physics_process(_d: float) -> void:
	for s in _at.keys():
		if is_instance_valid(s):
			s.system = _at[s][1]
			s.global_position = _at[s][0]
			s.velocity = Vector3.ZERO
	if _fires:
		_me.set_meta("last_fire", Defs.game_time())
	if _hidden != null:
		_hidden.cloak = Cloak.HIDDEN
		_hidden.cloak_t = 60.0
		_hidden.cloak_seen = 0


func _spawn(team: int, at: Vector3) -> Node:
	var s: Node = arena.ships[arena.spawn_ship_at(team, "Dart", DesignLib.get_design("Dart"), at, 0.0, int(_me.system))]
	s.set_meta("tutorial_safe", true)
	s.set_meta("lab_crew", "empty")
	return s


## The lines at the top centre this moment.
func _said() -> Array:
	return ctl._body_warn.fog_said.duplicate() if ctl._body_warn.fog_frame >= Engine.get_process_frames() - 2 else []


func _tab(down: bool) -> void:
	var e := InputEventKey.new()
	e.keycode = KEY_TAB
	e.physical_keycode = KEY_TAB
	e.pressed = down
	Input.parse_input_event(e)


func _no(what: String) -> void:
	print("[seen guard] ", what)
	_bad.append(what)


func _look(what: String, want: Callable) -> void:
	await _wait(2.0)
	var t := 0.0
	while not want.call(_said()) and t < 8.0:   # a notice may have the place for a moment
		await _wait(0.25)
		t += 0.25
	var said := _said()
	print("[seen guard] %s: %s" % [what, said])
	if not want.call(said):
		_no("%s: %s" % [what, said])
	if Clarity.fight_now and Clarity.incoming_keep.intersects(ctl._body_warn._fog_last) and not said.is_empty():
		_no("%s: the line stands on the place of INCOMING" % what)
	if _dir != "":
		await _still(what)


func _run() -> void:
	await _wait(4.0)
	ctl = arena.controller
	var g: Node = arena.galaxy
	_me = arena.ships.get(arena.crew[1].ship)
	_me.set_meta("tutorial_safe", true)
	var sys := -1
	var spot := Vector3.ZERO
	var cloud := Vector3.ZERO
	for v: Dictionary in g.data.systems.filter(func(s: Dictionary) -> bool: return VoidSight.here(s)):
		for k in 6000 if spot == Vector3.ZERO else 0:   # open space
			var q: Vector3 = v.offset + Vector3((k % 40 - 20) * 900, 600 * (k / 1600 - 1), (k / 40 % 40 - 20) * 900)
			if g.phenomena.sight_limit(q, int(v.id)) == INF and g.phenomena.sight_limit(q + Vector3(0, 0, -400), int(v.id)) == INF and q.distance_to(v.offset) > 3000.0:
				spot = q
				sys = int(v.id)
				break
	var sys2 := -1   # a glowing nebula outside the void, with 540 m of it ahead
	for s: Dictionary in g.data.systems.filter(func(v: Dictionary) -> bool: return g.phenomena.sensor_mult(v.offset, int(v.id)) > 0.3):
		for f: Dictionary in s.features if not VoidSight.here(s) else []:
			for k in 60 if str(f.kind) == "nebula_emission" and cloud == Vector3.ZERO else 0:
				var q: Vector3 = g.to_world(int(s.id), GalaxyGen.feature_pos(f, g.phenomena.clock())) + Vector3(200 * (k % 10 - 5), 0, 250 * (k / 10 - 1))
				if g.phenomena.nebula_at(q, int(s.id)) == "nebula_emission" and g.phenomena.nebula_at(q + Vector3(0, 0, -540), int(s.id)) == "nebula_emission":
					cloud = q
					sys2 = int(s.id)
					break
	if spot == Vector3.ZERO or cloud == Vector3.ZERO:
		_no("no stage: open space %s, nebula %s" % [spot, cloud])
	var foe := _spawn(Sides.PIRATE, spot + Vector3(0, 0, -9000))
	var off := func(d: float) -> void: _at[foe] = [_at[_me][0] + Vector3(0, 0, -d), _at[_me][1]]
	_at[_me] = [spot, sys]
	off.call(9000.0)
	await _look("alone", func(t: Array) -> bool: return "SLOW AND DARK · seen only within 300 m" in t)
	await _wait(SeenWords.NEWS)
	await _look("rests", func(t: Array) -> bool: return not t.any(SeenWords.is_dark) and str(ctl.crew_line().text).ends_with(" · slow and dark"))
	_tab(true)
	await _look("tab", func(t: Array) -> bool: return not t.any(SeenWords.is_dark) and SeenWords.is_dark(SeenWords.tab_row(_me)))
	_tab(false)
	if SeenWords.news(SeenWords.DARK, _me, true) != "" or SeenWords.rests(_me) != "":
		_no("docked at home it still says SLOW AND DARK")
	# The filmed fault: a pirate locked at 211 m, and the top said UNSEEN.
	off.call(211.0)
	await _wait(1.0)
	arena.lock_target(_me.ship_id, foe.ship_id)
	await _look("locked", func(t: Array) -> bool: return not t.any(func(l: String) -> bool: return "UNSEEN" in l or "DARK" in l and not "NEBULA" in l or l.begins_with("SEEN by")) and Clarity.fight_now)
	_fires = true
	await _look("fired", func(t: Array) -> bool: return t.any(func(l: String) -> bool: return l.begins_with("SEEN BY ALL · you fired, ")))
	_fires = false
	_me.set_meta("last_fire", -100.0)
	arena.lock_target(_me.ship_id, 0)
	# From afar in a glowing nebula: no fight yet, and it has me.
	_at[_me] = [cloud, sys2]
	off.call(540.0)
	await _wait(6.0)
	await _look("nebula", func(t: Array) -> bool: return "SEEN by pirate %s, 540 m" % foe.mark_name() in t and "GLOWING NEBULA · nobody sees past 600 m" in t)
	_hidden = foe
	await _look("hidden", func(t: Array) -> bool: return not t.any(func(l: String) -> bool: return l.begins_with("SEEN")))
	print("SEEN GUARD ", "PASS" if _bad.is_empty() else "FAIL: %s" % "; ".join(_bad))
	get_tree().quit(0 if _bad.is_empty() else 1)
