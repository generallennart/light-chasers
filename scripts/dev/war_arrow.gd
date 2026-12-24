extends Node
## Guard and stills of the antimatter warhead's plate, ring and arrow at its target
## (WarheadWarn, specs/warhead-arrow-plan.md). Needs a window:
##   -- --offline --bots=0 --scenario=1 --test-mode --no-loading
##      --my-ship=Vanguard --enemy-ship=Watchtower --war-arrow=DIR
## Four flights from 620 m: locked on to the shooter, turned away, straight over
## the bow, and in a fight with a shield down. Stills with the doors open and with
## the warhead 600, 200 and 60 m away.

const GAP := 620.0
const CASES := ["locked", "behind", "bow", "bare", "brace"]
const SLOW := "Running slow (12 FPS). Main menu > Graphics: Low makes the game smoother."

var arena: Node
var dir := ""
var _ctl: Node
var _hold: Callable
var _bad := ""
var _case := ""
var _said: Array = []   # [clock, s told] of this flight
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
	if m == null:
		_off = 0
		return
	_said.append([Defs.game_time(), WarheadWarn.secs])
	var why := ""
	if not WarheadWarn.active or WarheadWarn.doors:
		why = "it flies and nothing says so"
	elif WarheadWarn.point.distance_to(m.global_position) > 3.0:
		why = "the mark stands %.0f m from the warhead" % WarheadWarn.point.distance_to(m.global_position)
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
	var from := {"locked": Vector3(60, 0, -GAP), "behind": Vector3(-140, 60, GAP), "bow": Vector3(0, -60, -GAP), "bare": Vector3(60, 0, -GAP), "brace": Vector3(60, 0, -GAP)}
	await _wait(3.0)
	var cases: Array = CASES
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--war-cases="):   # for a clip
			cases = Array(a.trim_prefix("--war-cases=").split(","))
	for c: String in cases:
		_said = []
		var duel := c in ["locked", "bare", "brace"]
		_hold = func() -> void:
			for s in [me, foe]:
				if not is_instance_valid(s):
					return
				s.online.fill(1)
				if s == me and c == "brace":
					for i in s.types.size():
						if Defs.MODULES[s.types[i]].has("weapon") or Defs.family(s.types[i]) == "pd":
							s.online[i] = 0
				s.velocity = Vector3.ZERO
				s.ang_velocity = Vector3.ZERO
				s.cooldown.fill(9.0)
				for k in s.shield_arc_hp.size():
					s.shield_arc_hp[k] = 0.0 if s == me and c in ["bare", "brace"] else s.arc_max(k)
			arena.crew[1].hp = 100000.0   # the blast must not end the next flight
			me.global_position = home
			me.global_basis = Basis.IDENTITY
			foe.global_position = home + (from[c] as Vector3)
			foe.global_basis = Basis.looking_at(home - foe.global_position, Vector3.UP)
			foe.target_id = me.ship_id
			me.target_id = foe.ship_id if duel else 0
			_ctl._lock_on = duel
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
		var order: String = {"locked": "keep your shield to it", "behind": "turn your shield to it", "bow": "keep your shield to it", "bare": "shoot it down once it flies", "brace": "brace: no shield, no gun to stop it"}[c]
		# Which shield and which key: the hints guard asks for that.
		var reads := str(_ctl._incoming.text).get_slice("\n", 1)
		if reads != order and not (c == "behind" and "turn your " in reads and reads.ends_with(" shield to it")):
			_fail("the order reads '%s', not '%s'" % [str(_ctl._incoming.text).get_slice("\n", 1), order])
		if c == "behind":   # a slow machine, exactly now
			_ctl._show_notice(SLOW)
		await _snap(c + "_doors")
		var next := [600.0, 200.0, 60.0]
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
			while not next.is_empty() and m.global_position.distance_to(home) < next[0] + (30.0 if next[0] > 500.0 else 0.0):
				await _snap("%s_%d" % [c, int(next.pop_front())])
		var hit := Defs.game_time()
		if not flown:
			_fail("no warhead flew")
		await get_tree().process_frame
		await get_tree().process_frame
		if WarheadWarn.active or str(_ctl._incoming.text).contains("WARHEAD") or (_ctl._body_warn.warhead_rect as Rect2).has_area():
			_fail("it is gone and still told: '%s'" % _ctl._incoming.text)
		# What was told came true: a second off at most.
		var worst := 0.0
		for e: Array in _said:
			worst = maxf(worst, absf(e[0] + e[1] - hit))
		if worst > 1.2:
			_fail("the seconds were wrong by up to %.1f" % worst)
		print("WAR ARROW %s: %d frames, seconds true to %.1f, shown as %s" % [c, _said.size(), worst, _marks.keys().filter(func(k): return k.begins_with(c))])
		_case = ""
		if _bad != "":
			break
		if c == "behind":
			if not _ctl.plates.waiting.any(func(e): return e.text == SLOW):
				_fail("the slow hint is lost: it should wait for the fight's end")
		await _wait(3.0)
	if _bad == "" and cases == CASES and not (_marks.has("behind arrow") and _marks.has("locked ring")):
		_bad = "never both a ring and an arrow: %s" % [_marks.keys()]
	print("WAR ARROW GUARD %s" % ("PASS" if _bad == "" else "FAIL " + _bad))
	get_tree().quit(0 if _bad == "" else 1)
