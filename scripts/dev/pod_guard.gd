extends "res://scripts/dev/hired_shots.gd"
## Guard and stills: what a boarder reads from the pod room to the enemy's hull
## (specs/pod-aim-plan.md, vision 28 Dec). In every state the pod is then really
## fired, and what the sight promised must happen.
##   -- --offline --bots=0 --scenario=1 --my-ship=Wasp --enemy-ship=Ranger --quality=0 --pod-guard=DIR/

var ctl: Node
var _s: Node
var _foe: Node
var _bay := -1
var _spot := Vector3.ZERO
var _off := Vector3(0, 0, -200)   # the foe from my ship
var _bad: Array = []
var _fly := Vector3.ZERO   # the foe flies on, m/s
var _empty := false    # nobody at my helm
var _guns := false     # the foe has its point defence
var _hidden := false   # the foe is cloaked


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--pod-guard="):
			_dir = a.trim_prefix("--pod-guard=")
	if _dir != "":
		DirAccess.make_dir_recursive_absolute(_dir)
	_go.call_deferred()


func _physics_process(_d: float) -> void:
	if _foe != null and is_instance_valid(_foe):
		_off += _fly * _d
		_foe.global_position = _s.global_position + _off
		_foe.helm_empty_for = 0.0   # somebody flies it
		_s.helm_empty_for = Defs.CP_HOLD_SECONDS + 1.0 if _empty else 0.0
		for i in _foe.types.size():
			if Defs.MODULES[_foe.types[i]].has("point_defense"):
				_foe.hp[i] = _foe.max_hp[i] if _guns else 0.0
		if _hidden:
			_foe.cloak = Cloak.HIDDEN
			_foe.cloak_t = 10.0
			_foe.cloak_seen = 0
		_foe.velocity = _fly
		_s.velocity = Vector3.ZERO


func _no(what: String) -> void:
	print("[pod] ", what)
	_bad.append(what)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_no(what)


## My look goes `off` radians to the side of the foe (and up).
func _look_at_foe(off := Vector2.ZERO) -> void:
	for k in 2:
		var from: Vector3 = PodFlight.start(arena, _s, _bay, PodSight.aim(ctl, _s)).pos
		var to: Vector3 = _s.global_basis.inverse() * (_foe.global_position - from).normalized()
		ctl._walk_yaw = atan2(-to.x, -to.z) + off.x
		ctl._look_pitch = asin(clampf(to.y, -1.0, 1.0)) + off.y


func _shields(up: bool) -> void:
	for i in _foe.types.size():
		if Defs.family(_foe.types[i]) == "shield":
			_foe.hp[i] = _foe.max_hp[i] if up else 0.0
	for a in _foe.shield_arc_hp.size():
		_foe.shield_arc_hp[a] = _foe.arc_max(a) if up else 0.0
	_foe.shield_hp = 400.0 if up else 0.0


func _shot(n: String) -> void:
	await _wait(0.4)
	if _dir != "":
		await _still(n)


func _at_pod(loaded := true) -> void:
	arena.crew[1].dead = 0.0
	arena.crew[1].hp = Defs.CREW_HP
	arena.crew[1].erase("pod")
	arena.crew[1].erase("cause")
	_look(_s, _spot, _spot + Vector3(0, 0, -5))
	_s.remove_meta("pod_back")
	if loaded:
		_s.load_pods()
	else:
		_s.pod_loaded = false
	await _wait(0.5)


func _row() -> String:
	return ctl._pod_hint(_s)


## One state: what the sight says, what the key does, what then happens.
func _case(n: String, dist: float, up: bool, off: Vector2, head: String, happens: String, scans := false) -> void:
	_off = Vector3(0, 0, -dist)
	await _at_pod()
	_shields(up)
	_foe.global_position = _s.global_position + _off
	for k in 8 if up else 0:   # its shield toward the pod
		if _foe.shield_arc_for(_s.global_position, Defs.POD_SHIELD_PASS) >= 0:
			break
		_foe.rotate_y(PI / 4.0)
	for k in 5:
		_shields(up)
		_look_at_foe(off)
		await _wait(0.1)
	var said: Array = PodSight.said.duplicate()
	print("[pod] %s: %s, row '%s'" % [n, said, _row()])
	_check(PodSight.on and str(said[0]).begins_with(head), "%s: the sight says %s" % [n, said])
	_check(_row().begins_with("Hold ") == (happens != ""), "%s: the key row says '%s'" % [n, _row()])
	_check(scans or not str(said[0]).begins_with("LANDS IN THE "), "%s: names a room without a scanner" % n)
	_check(ctl._window.visible and str(ctl._window_title.text).begins_with(head) and _fits(), "%s: the window reads '%s'" % [n, ctl._window_title.text])
	await _shot(n)
	var part: int = PodSight.course.get("part", -1)
	var room := ShipInterior.alarm_room(_foe, ShipInterior.nearest_walkable(_foe, Vector3i(PodSight.course.cell))) if part >= 0 else ""
	var arrow: String = ctl._crew_overlay.job_said
	_check(arrow == "", "%s: a second order beside it, '%s'" % [n, arrow])
	if scans:
		_check(str(said[0]) == "LANDS IN THE " + room, "%s: %s, but the way ends in the %s" % [n, said, room])
	_press("use", true)
	await _wait(0.25)
	_press("use", false)
	if happens != "":
		await _wait(0.2)
		_check(not arena.crew[1].has("pod"), "%s: a tap fired a pod that kills" % n)
		_press("use", true)
		await _wait(0.5)
		if n == "shield":
			await _still("hold")
		_press("use", false)   # let go early: nothing
		await _wait(0.8)
		_check(not arena.crew[1].has("pod"), "%s: let go early, and it fired" % n)
		# What the pilot and the gunners are asked for (BoarderNeeds, --needs-guard).
		var asks: String = {"pod_shield": "pod|shield|", "aboard": "pod|shield|", "pod_shot": "pod|shot|"}.get(happens, "pod|far|" if n == "far" else "")
		var told := str(arena.avatar_pos[1][3])
		_check(told.begins_with(asks) and (asks != "" or told == ""), "%s: it asks the crew for '%s'" % [n, told])
		_press("use", true)
		await _wait(1.3)
		_press("use", false)
	_check(arena.crew[1].has("pod"), "%s: the pod did not leave" % n)
	await _wait(0.7)
	if n == "round":
		await _round()
		return
	if arena.crew[1].has("pod"):
		for k in 15:   # the search for a way takes a moment, long at few pictures a second
			if happens == "" or PodSight.lost or PodSight.steer != null or not arena.crew[1].has("pod"):
				break
			await _wait(0.1)
		print("[pod] %s in flight: %s" % [n, PodSight.said])
		_check(n != "far" or PodSight.lost, "far: amber in flight, and nothing is left to do")
		if happens != "":
			_check(PodSight.lost or PodSight.steer != null, "%s: in flight a warning without an order, %s" % [n, PodSight.said])
		_check(str(PodSight.said[0]).left(5) == head.left(5) or n == "misses", "%s: in flight it says %s" % [n, PodSight.said])
		_check(not ctl._cross.visible, "%s: a second aim in flight" % n)
		await _shot(n + "_flight")
	var t := 0.0
	while arena.crew[1].has("pod") and t < 9.0:
		_shields(up)
		await _wait(0.1)
		t += 0.1
	var c: Dictionary = arena.crew[1]
	if happens == "":
		_check(int(c.get("walk", 0)) == _foe.ship_id, "%s: it promised to land and %s" % [n, c.get("cause", "did not")])
		if int(c.get("walk", 0)) == _foe.ship_id:
			var got: String = ShipInterior.alarm_room(_foe, ShipInterior.tile_of(arena.avatar_pos[1][1]))
			print("[pod] promised ", room, ", landed in ", got)
			_check(got == room, "%s: on the way to the %s, landed in the %s" % [n, room, got])
	else:
		_check(str(c.get("cause", "")) == happens, "%s: it said %s and the end was '%s'" % [n, said, c.get("cause", "")])


## No word goes before it could be read: only what breaks the pod comes at once.
var _word := ""
var _word_at := 0.0
var _hops := 0
func _process(_d: float) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	var w: String = PodSight.said[0]
	if w == "":
		_word = ""
	if w == _word:
		return
	if _word != "" and not w in PodSight.AT_ONCE and now - _word_at < PodSight.STEADY - 0.02:
		_hops += 1
		print("[pod] '%s' gave way to '%s' after %.2f s" % [_word, w, now - _word_at])
	_word = w
	_word_at = now


func _go() -> void:
	while not arena.crew.has(1) or arena.ships.size() < 2:
		await _wait(0.2)
	await _wait(3.0)
	ctl = arena.controller
	_s = arena.ships[arena.crew[1].ship]
	for id in arena.ships:
		if arena.ships[id].team != _s.team:
			_foe = arena.ships[id]
	_foe.set_meta("dev_hold_lock", true)
	_foe.set_meta("tutorial_safe", true)
	_s.set_meta("tutorial_safe", true)
	_s.target_id = _foe.ship_id
	_bay = _s.types.find("pod")
	for t: Vector3i in ShipInterior.tiles(_s):
		if _bay in ShipInterior.tiles(_s)[t] and ShipInterior.can_stand(_s, ShipInterior.tile_center(t)):
			_spot = ShipInterior.tile_center(t)
	await _at_pod(false)
	_check(not PodSight.on and _row().begins_with("POD EMPTY"), "empty, and it says '%s'" % _row())
	await _shot("empty")
	await _case("lands", 200.0, false, Vector2.ZERO, "LANDS ABOARD", "")
	# A hidden ship is not foreseen: the sight is no scanner.
	_off = Vector3(0, 0, -200)
	await _at_pod()
	_shields(false)
	_hidden = true
	for k in 12:   # (a new word stands after 0.3 s; a loaded machine draws few pictures in that time)
		_look_at_foe()
		await _wait(0.1)
	print("[pod] cloaked: ", PodSight.said)
	_check(str(PodSight.said[1]) == "no enemy in sight", "a cloaked ship in front, and the sight says %s" % [PodSight.said])
	_hidden = false
	_foe.cloak = Cloak.OFF
	# Nobody at the helm: said before anything about the way.
	_empty = true
	await _wait(0.6)
	for i in _s.types.size():   # the bay that went off
		if _s.types[i] == "pod" and not _s.is_online(i):
			for t: Vector3i in ShipInterior.tiles(_s):
				if i in ShipInterior.tiles(_s)[t] and ShipInterior.can_stand(_s, ShipInterior.tile_center(t)):
					_look(_s, ShipInterior.tile_center(t), ShipInterior.tile_center(t) + Vector3(0, 0, -5))
	await _wait(0.4)
	print("[pod] no pilot: ", _row())
	_check(not PodSight.on and _row() == "" and ctl._off_line(_s).ends_with("NO PILOT"), "no pilot, and the key row says '%s'" % _row())
	await _shot("no_pilot")
	_empty = false
	# With a scanner on the target the room has its name.
	var hull: int = _s.types.find("hull")
	_s.types[hull] = "scanner"
	await _case("scanned", 200.0, false, Vector2.ZERO, "LANDS IN THE ", "", true)
	_s.types[hull] = "hull"
	await _case("shield", 200.0, true, Vector2.ZERO, "SHIELD THERE", "pod_shield")
	await _case("round", 260.0, true, Vector2.ZERO, "SHIELD THERE", "aboard")
	await _moving("crossing", Vector3(-150, 0, -230), Vector3(40, 0, 0))
	await _moving("coming", Vector3(40, 0, -420), Vector3(0, 0, 30))
	await _flees()
	_guns = true
	await _case("guns", 200.0, false, Vector2.ZERO, "POINT DEFENCE THERE", "pod_shot")
	_guns = false
	await _case("rock", 200.0, false, Vector2(0.9, 0.1), "ROCK IN THE WAY", "pod_rock")
	await _case("misses", 200.0, false, Vector2(-0.9, 0.6), "MISSES", "pod_missed")
	await _case("far", 700.0, false, Vector2.ZERO, "TOO FAR", "pod_missed")
	_check(_hops == 0, "%d words went before they could be read" % _hops)
	print("POD GUARD ", "PASS" if _bad.is_empty() else "FAIL: %s" % "; ".join(_bad))
	get_tree().quit(0 if _bad.is_empty() else 1)


func _press(action: String, down: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = Keybinds.key(action)
	ev.keycode = Keybinds.key(action)
	ev.pressed = down
	Input.parse_input_event(ev)


## A shield ahead: whoever follows the arrow gets aboard.
func _round() -> void:
	print("[pod] round: ", PodSight.said)
	_check(PodSight.steer != null and str(PodSight.said[1]).begins_with("steer along"), "round: a shield ahead, and no way round it: %s" % [PodSight.said])
	await _shot("round_flight")
	var t := 0.0
	while arena.crew[1].has("pod") and t < 9.0:
		_shields(true)
		if PodSight.steer != null:
			var pod: Node3D = arena.pod_node(1)
			var d: Vector3 = (PodSight.steer - pod.global_position).normalized()
			ctl._aim_yaw = atan2(-d.x, -d.z)
			ctl._aim_pitch = asin(clampf(d.y, -1.0, 1.0))
		await get_tree().process_frame
		t += get_process_delta_time()
	_check(int(arena.crew[1].get("walk", 0)) == _foe.ship_id, "round: followed the arrow and ended '%s', last %s" % [arena.crew[1].get("cause", ""), PodSight.said])


## An enemy that flies on: first you look right at it, then where the arrow leads. When
## the sight says that you land there, you fire, and you do.
func _moving(n: String, from: Vector3, fly: Vector3) -> void:
	_off = from
	await _at_pod()
	_off = from
	_fly = fly
	for k in 4:
		_shields(false)
		_look_at_foe()
		await _wait(0.1)
	print("[pod] %s, right at it: %s" % [n, PodSight.said])
	if _dir != "":
		await _still(n)
	for k in 12:
		_shields(false)
		var p := PodFlight.start(arena, _s, _bay, PodSight.aim(ctl, _s))
		_look_to(PodFlight.meet(p, _foe))
		await _wait(0.12)
		if not PodSight.deadly():
			_press("use", true)
			await get_tree().process_frame
			_press("use", false)
			await _wait(0.1)
		if arena.crew[1].has("pod"):
			break
	print("[pod] %s, fired: %s" % [n, PodSight.said])
	_check(arena.crew[1].has("pod"), "%s: looked where the arrow leads and it never said that it lands: %s" % [n, PodSight.said])
	await _wait(0.5)
	if _dir != "":
		await _still(n + "_flight")
	var t := 0.0
	while arena.crew[1].has("pod") and t < 9.0:
		_shields(false)
		await _wait(0.1)
		t += 0.1
	_check(int(arena.crew[1].get("walk", 0)) == _foe.ship_id, "%s: it promised to land and '%s', last %s" % [n, arena.crew[1].get("cause", ""), PodSight.said])
	_fly = Vector3.ZERO


func _look_to(at: Vector3) -> void:
	for k in 2:
		var from: Vector3 = PodFlight.start(arena, _s, _bay, PodSight.aim(ctl, _s)).pos
		var to: Vector3 = _s.global_basis.inverse() * (at - from).normalized()
		ctl._walk_yaw = atan2(-to.x, -to.z)
		ctl._look_pitch = asin(clampf(to.y, -1.0, 1.0))


## It flies away faster than the pod can catch it up.
func _flees() -> void:
	_off = Vector3(0, 0, -200)
	await _at_pod()
	_fly = Vector3(0, 0, -50)
	for k in 5:
		_shields(false)
		_look_at_foe()
		await _wait(0.1)
	print("[pod] flees: ", PodSight.said)
	_check(str(PodSight.said[0]) == "TOO FAR" and str(PodSight.said[1]).ends_with("flies away"), "flees: the sight says %s" % [PodSight.said])
	_fly = Vector3.ZERO


## Both rows of the window's line stand there whole, the window inside the picture.
func _fits() -> bool:
	var l: Label = ctl._window_title
	for row in l.text.split("\n"):
		if l.get_theme_font("font").get_string_size(row, HORIZONTAL_ALIGNMENT_LEFT, -1, l.get_theme_font_size("font_size")).x > l.size.x:
			return false
	return get_viewport().get_visible_rect().encloses(ctl._window.get_global_rect())
