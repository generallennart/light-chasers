extends Node
## Guard and stills of the antimatter warhead's plate, ring and arrow at its target
## (WarheadWarn, specs/warhead-arrow-plan.md). Needs a window:
##   -- --offline --bots=0 --scenario=1 --test-mode --no-loading
##      --my-ship=Vanguard --enemy-ship=Watchtower --war-arrow=DIR
## Staged flights in which the ship cannot turn, and "obey" flights in which a pilot does
## what the plate says and nothing else, and must lose no hull. --war-cases=a,b flies some. Stills with the doors open and with
## the warhead 600, 200 and 60 m away.

const GAP := 620.0
const CASES := ["locked", "behind", "bow", "bare", "moving", "switch", "obey_behind", "obey_side", "obey_fly", "obey_lock", "obey_key", "obey_round", "obey_weak", "air", "brace"]
const SLOW := "Running slow (12 FPS). Main menu > Graphics: Low makes the game smoother."

var arena: Node
var dir := ""
var _ctl: Node
var _hold: Callable
var _bad := ""
var _case := ""
var _said: Array = []   # [clock, s told] of this flight
var _order := ""
var _orders := []       # [clock, order] of this flight, doors and all
var _off := 0           # frames in a row that plate and arrow differ
var _marks := {}        # case -> how it was shown


func _ready() -> void:
	process_physics_priority = 1000
	RenderingServer.frame_post_draw.connect(_look)
	_go.call_deferred()


func _physics_process(_d: float) -> void:
	if _hold.is_valid():
		_hold.call()


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, true).timeout


func _fail(why: String) -> void:
	if _bad == "":
		_bad = "%s: %s" % [_case, why]


func _node() -> Node3D:
	for m: Node3D in arena._proj_nodes.values():
		if m.get_meta("weapon", "") == Warhead.WEAPON and not m.get_meta("ended", false) and not m.get_meta("stopped", false):
			return m
	return null


## Every frame: one warhead, one place, one count of seconds.
func _look() -> void:
	if _case == "" or _ctl == null:
		return
	var m := _node()
	var warn: Control = _ctl._body_warn
	var text: String = _ctl._incoming.text
	var o := text.get_slice("\n", 1)
	if o != _order and text.contains("WARHEAD"):
		_order = o
		_orders.append([Defs.game_time(), o])
		print("WAR ORDER %s %.1f s: %s (off %s)" % [_case, WarheadWarn.secs, o, _ctl.arena.ships[_ctl.arena._aboard()].offline_summary("control")])
	if m == null:
		_off = 0
		return
	_said.append([Defs.game_time(), WarheadWarn.secs])
	var why := ""
	if not WarheadWarn.active or WarheadWarn.doors:
		why = "it flies and nothing says so"
	elif WarheadWarn.plan.has("nose"):
		_marks[_case + " nose"] = true
		if not text.contains("[MOUSE]  turn your nose to the mark") and not text.contains("keep your nose on the mark"):
			why = "a mark for the nose and the plate says '%s'" % text.replace("\n", " / ")
	elif WarheadWarn.point.distance_to(m.global_position) > 3.0:
		why = "the mark stands %.0f m from the warhead" % WarheadWarn.point.distance_to(m.global_position)
	elif _case == "air" and not _ctl.walk_hud.air_drawn.is_empty():
		why = "NO AIR stands over it: %s" % [_ctl.walk_hud.air_drawn]
	elif not text.begins_with("ANTIMATTER WARHEAD   %s\n" % WarheadWarn.clock()):
		why = "the plate reads '%s', the mark %s" % [text.replace("\n", " / "), WarheadWarn.plate()]
	elif warn._way_txt != WarheadWarn.plate():
		why = "the mark reads '%s', the plate '%s'" % [warn._way_txt, WarheadWarn.plate()]
	elif not warn.warhead_rect.has_area():
		why = "no ring, arrow or words"
	else:
		_marks[_case + (" arrow" if warn.way_dir != Vector2.ZERO else " ring")] = true
		if Clarity.under_hud_but(warn._way_own, warn._way_own):
			why = "its words lie on the HUD at %s" % warn._way_own
		elif Clarity.target_label_on() and Clarity.target_label_rect.grow_individual(40, 0, 40, 0).intersects(warn._way_own):
			why = "its words read as one line with the target's name"
		elif _ctl._notice.modulate.a > 0.05 and str(_ctl._notice.text).begins_with("Running slow"):
			why = "the slow hint stands beside it"
		elif warn.way_dir != Vector2.ZERO:
			var cam: Camera3D = _ctl._split._cams[0] if _ctl._split_on() else get_viewport().get_camera_3d()
			var at: Vector2 = cam.unproject_position(m.global_position) - warn.size * 0.5
			if cam.is_position_behind(m.global_position):
				at = -at
			var angle := rad_to_deg(absf(at.angle_to(warn.way_dir)))
			if not cam.is_position_behind(m.global_position):   # from its own place just as good
				angle = minf(angle, rad_to_deg(absf((cam.unproject_position(m.global_position) - warn.way_at).angle_to(warn.way_dir))))
			if at.length() > 30.0 and angle > 5.0:
				why = "the arrow points %.0f degrees past it" % angle
	_off = _off + 1 if why != "" else 0
	if _off > 6:   # one look at its way is 0.1 s old
		_fail(why)


func _snap(what: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [dir, what])


## Its pilot's hands: the key on the plate, or the mouse to the mark, SLOW_HANDS s after
## the order changed.
const SLOW_HANDS := 0.7
var _read := ""
var _since := 0.0
func _obey(me: Node) -> void:
	var o := str(_ctl._incoming.text).get_slice("\n", 1)
	if o != _read:
		_read = o
		_since = Defs.game_time()
	var on := Defs.game_time() - _since > SLOW_HANDS
	if _case == "obey_fly" or _case == "obey_lock":
		Input.action_press("move_forward")   # QA round 50: flew at the enemy all the way
	var aims := o.contains("the mark")   # to it, or kept on it
	if not aims and not _ctl.pilot_locked():
		_ctl._stick_px = Vector2.ZERO   # lets the mouse go
	for k in [["move_left", KEY_A], ["move_right", KEY_D]]:
		if on and o.begins_with("[HOLD %s]" % Keybinds.key_name(k[1])):
			Input.action_press(k[0])
		else:
			Input.action_release(k[0])
	if on and aims and WarheadWarn.plan.has("nose"):
		var to: Vector3 = me.global_basis.inverse() * (WarheadWarn.plan.nose as Vector3)
		var pull := Vector2(atan2(to.x, -to.z), -asin(clampf(to.y, -1.0, 1.0))) * 2.5
		if _ctl.pilot_locked():
			_ctl.stance_face = -1
			var f: Vector3 = _ctl._face_raw
			var d := pull.limit_length(1.0) * 0.6 * get_physics_process_delta_time()
			_ctl._face_raw = Vector3(f.x - d.y, f.y - d.x, f.z)
		else:
			_ctl._stick_px = pull.limit_length(1.0) * _ctl.STICK_PX
			_ctl._stick_moved = _ctl.stick_clock


func _sum(s: Node) -> float:
	return Array(s.hp).reduce(func(a, b): return a + b, 0.0)


func _go() -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	var me: Node = null
	while me == null:
		await get_tree().process_frame
		me = arena.ships.get(arena._aboard())
	_ctl = arena.controller
	var foe: Node = arena.ships.values().filter(func(s): return s.team != me.team)[0]
	for s in [me, foe]:
		for i in s.types.size():
			s.max_hp[i] *= 50.0
			s.hp[i] = s.max_hp[i]
	var home: Vector3 = me.global_position
	var from := {"locked": Vector3(60, 0, -GAP), "behind": Vector3(-140, 60, GAP), "bow": Vector3(0, -60, -GAP), "bare": Vector3(60, 0, -GAP), "brace": Vector3(60, 0, -GAP), "moving": Vector3(60, 0, -GAP), "switch": Vector3(60, 0, -GAP),
		"obey_behind": Vector3(-140, 60, GAP), "obey_side": Vector3(GAP, 0, -100), "obey_fly": Vector3(60, 0, -900), "obey_lock": Vector3(60, 0, -900), "obey_key": Vector3(520, -260, -120), "obey_round": Vector3(500, 0, 360), "obey_weak": Vector3(60, 0, -GAP), "air": Vector3(60, 0, -GAP)}
	await _wait(3.0)
	var cases: Array = CASES
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--war-cases="):   # for a clip
			cases = Array(a.trim_prefix("--war-cases=").split(","))
	for c: String in cases:
		_said = []
		_orders = []
		_order = ""
		var hole := {preload("res://scripts/interior/interior.gd").seat_tile(me, "helm"): 0.0}
		me.breaches = hole if c == "air" else {}   # NO AIR gives the place to the warhead (QA round 55)
		var duel := c in ["air", "locked", "bare", "brace", "moving", "switch", "obey_lock", "obey_round"]
		var free := c.begins_with("obey")   # a pilot who does what the plate says and nothing else
		var fly := Vector3(0, 0, -20.0) if c == "moving" else Vector3.ZERO   # toward it: a fifth less time
		var place := {"at": home}
		_hold = func() -> void:
			for s in [me, foe]:
				if not is_instance_valid(s):
					return
				s.online.fill(1)
				if free and s == me:
					for k in s.shield_arc_hp.size():
						s.shield_arc_hp[k] = s.arc_max(k)
					if c == "obey_weak":   # nearly shot down, the other sides whole; it falls before the end
						s.shield_arc_hp[0] = 0.0 if WarheadWarn.secs < 1.5 else 0.15 * s.arc_max(0)
					for i in s.types.size():
						if Defs.family(s.types[i]) == "pd":
							s.online[i] = 0   # it would stop it, and nothing were proven
					if float(place.get("until", 3.0)) <= 0.0:
						continue
				if s == me and c in ["switch", "brace"]:   # only switched off, or gone
					for i in s.types.size():
						if Defs.MODULES[s.types[i]].has("weapon") or Defs.family(s.types[i]) == "pd":
							s.online[i] = 0
							if c == "brace":
								s.hp[i] = 0.0
				s.velocity = fly if s == me else Vector3.ZERO
				s.ang_velocity = Vector3.ZERO
				s.cooldown.fill(9.0)
				for k in s.shield_arc_hp.size():
					s.shield_arc_hp[k] = 0.0 if s == me and c in ["bare", "brace", "switch"] else s.arc_max(k)
			arena.crew[1].hp = 100000.0   # the blast must not end the next flight
			if free:
				if float(place.get("until", 3.0)) > 0.0:   # at the start only
					place["until"] = float(place.get("until", 3.0)) - get_physics_process_delta_time()
				else:
					_obey(me)
					foe.global_position = home + (from[c] as Vector3)
					foe.global_basis = Basis.looking_at(me.global_position - foe.global_position, Vector3.UP)
					foe.target_id = me.ship_id
					return
			place.at += fly * get_physics_process_delta_time()
			me.global_position = place.at
			me.global_basis = Basis.IDENTITY
			foe.global_position = home + (from[c] as Vector3)
			foe.global_basis = Basis.looking_at(home - foe.global_position, Vector3.UP)
			foe.target_id = me.ship_id
			me.target_id = foe.ship_id if duel else 0
			_ctl._lock_on = duel
			if c == "obey_round":   # locked on with its flank to it
				me.global_basis = Basis.looking_at(foe.global_position - me.global_position, Vector3.UP) * Basis(Vector3.UP, 1.9)
				_ctl.stance_face = -1
				_ctl._face_raw = Vector3(0, 1.9, 0)
			elif c == "obey_lock":
				_ctl.stance_face = 1
			if not duel:
				_ctl._set_heading_from(me)
		await _wait(1.5)
		_case = c
		var i: int = foe.types.find(Warhead.LAUNCHER)
		Warhead.load_one(foe, i)
		Warhead.open(foe, i, "helm", arena)
		await _wait(2.5)
		if not WarheadWarn.doors or not str(_ctl._incoming.text).begins_with("ANTIMATTER WARHEAD   doors open\n"):
			_fail("the doors stand open and the plate reads '%s'" % _ctl._incoming.text.replace("\n", " / "))
		var order: String = {"locked": "keep your front to it", "bow": "keep your front to it", "air": "keep your front to it", "behind": "[HOLD A]  turn your front to it", "bare": "shoot it down once it flies",
			"moving": "keep your front to it", "switch": "[P]  switch your point defence on", "brace": "brace: no shield, no gun to stop it"}.get(c, "")
		print("WAR ORDER %s doors: %s" % [c, str(_ctl._incoming.text).get_slice("\n", 1)])
		if not str(_ctl._incoming.text).ends_with(order):
			_fail("the order reads '%s', not '%s'" % [str(_ctl._incoming.text).get_slice("\n", 1), order])
		if c == "behind":   # a slow machine, exactly now
			_ctl._show_notice(SLOW)
		await _snap(c + "_doors")
		var next := [600.0, 200.0, 60.0]
		var hull := _sum(me)
		var t := 0.0
		var flown := false
		while t < 40.0 and _bad == "":
			await get_tree().process_frame
			t += get_process_delta_time()
			var m := _node()
			if m == null:
				if flown:
					break
				continue
			flown = true
			while not next.is_empty() and m.global_position.distance_to(me.global_position) < next[0] + (30.0 if next[0] > 500.0 else 0.0):
				await _snap("%s_%d" % [c, int(next.pop_front())])
		var hit := Defs.game_time()
		for k in ["move_forward", "move_left", "move_right"]:
			Input.action_release(k)
		var held: bool = WarheadWarn.covered
		await _wait(0.4)
		print("WAR END %s: said %s, hull lost %d" % [c, "the shield takes it" if held else "bare", roundi(hull - _sum(me))])
		if (held or c.begins_with("obey")) and hull - _sum(me) > 1.0:
			_fail("the shield did not take it, and the pilot read: %s" % _order)
		if not flown:
			_fail("no warhead flew")
		await get_tree().process_frame
		await get_tree().process_frame
		if WarheadWarn.active or str(_ctl._incoming.text).contains("WARHEAD") or (_ctl._body_warn.warhead_rect as Rect2).has_area():
			_fail("it is gone and still told: '%s'" % _ctl._incoming.text)
		# What was told came true: a second off at most.
		var worst := 0.0
		var early := 0.0
		for e: Array in _said:
			var off := absf(e[0] + e[1] - hit)
			if e[1] < 8.0:
				worst = maxf(worst, off)
			else:
				early = maxf(early, off)
		# An order stands until it is done: 11 in 16 s were read (QA round 55).
		if c.begins_with("obey"):
			var quick := 0
			for k in range(1, _orders.size()):
				if _orders[k][0] - _orders[k - 1][0] < 2.9 and not _orders[k][1].contains("keep"):
					quick += 1
			print("WAR CHANGES %s: %d orders, %d of them sooner than 3 s" % [c, _orders.size(), quick])
			if quick > 0 or _orders.size() > 6:   # 6: a ship that flies on sideways all the way
				_fail("%d orders in one flight, %d of them sooner than 3 s" % [_orders.size(), quick])
		var t0 := Time.get_ticks_usec()
		for k in 10:
			WarheadWarn.foresee(arena, me, foe.global_position, Vector3.UP * 18.0, 0.0, -1, Vector3.UP)
		print("WAR COST %.2f ms a look" % ((Time.get_ticks_usec() - t0) / 10000.0))
		if worst > 0.8 or early > 2.5:   # who turns or boosts meanwhile changes its end
			_fail("the seconds were wrong by up to %.1f, early on %.1f" % [worst, early])
		print("WAR ARROW %s: %d frames, seconds true to %.1f, shown as %s" % [c, _said.size(), worst, _marks.keys().filter(func(k): return k.begins_with(c))])
		_case = ""
		if _bad != "":
			break
		if c == "behind":
			if not _ctl.plates.waiting.any(func(e): return e.text == SLOW):
				_fail("the slow hint is lost: it should wait for the fight's end")
		await _wait(3.0)
	if _bad == "" and cases == CASES and not (_marks.has("bare arrow") and _marks.has("locked ring")):
		_bad = "never both a ring and an arrow: %s" % [_marks.keys()]
	print("WAR ARROW GUARD %s" % ("PASS" if _bad == "" else "FAIL " + _bad))
	get_tree().quit(0 if _bad == "" else 1)
