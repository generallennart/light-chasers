extends RefCounted
## Dev: the trip a person alone makes in a fight, by the real keys: stand up,
## walk to the reactor, take a battery, carry it to the cockpit, sit down. What
## the ship did meanwhile, and whether everything is as it was left.
##   FPS=30 RES=1280x720 EXTRA="--my-ship=Dart --enemy-ship=Ranger --alone
##     --start-gap=350 [--trip-free]" tools/playtest.sh godot trip 1 PREFIX
## --trip-free: no lock, the ship flies on straight (the autopilot holds the
## movement). --trip-unset: the pilot chose no distance (then the lock lets a
## closing enemy come). --trip-away=S: stays S seconds on foot before sitting
## down again. --trip-side: shows a whole side, not a slanted nose. --trip-gone=dead|cloak|dry: meanwhile the target dies, cloaks
## (fly against a Shade), or the cockpit's battery runs out (then none is plugged in). BOTS=4: the enemy never shoots, to time the walk.

const Interior := preload("res://scripts/interior/interior.gd")
const Walker := preload("res://scripts/dev/crew_playtest.gd")
const ArmourFace := preload("res://scripts/dev/armour_face.gd")
const TURN := 5.0      # rad/s a hand turns the view while walking

var pt: Node
var wf: RefCounted
var _walker: Node      # only for its routes
var _off_at := {}      # part -> s after standing up at which it went off
var _gaps: Array = []
var _sides: Array = []   # which side the enemy saw, once a second
var _t0 := 0.0
var _n := 0
var _foe: Node
var _s: Node           # your ship: on foot pt.ship() is none
var _last_use := ""
var _said := ""


func run() -> void:
	var s = pt.ship()
	_s = s
	s.set_meta("crew_rule", true)   # also against dummies: people only aboard yours
	await pt.frames(3)
	s._ctl_key = []   # the rule came after the first plan
	_walker = Walker.new()
	var free: bool = "--trip-free" in OS.get_cmdline_user_args()
	await pt.wait(1.0)
	await pt.click(MOUSE_BUTTON_RIGHT)
	await pt.frames(3)
	_foe = pt.target()
	if free:
		await pt.click(MOUSE_BUTTON_RIGHT)
		pt.key(KEY_W, true)
		await pt.wait(4.0)
		pt.key(KEY_W, false)
	else:
		pt.key(KEY_W, true)
		var t1: float = wf.now()
		while pt.dist() > s.weapon_reach() * 0.75 and wf.now() - t1 < 30.0:
			await pt.get_tree().physics_frame
		pt.key(KEY_W, false)
		if not "--trip-unset" in OS.get_cmdline_user_args():
			pt.key(KEY_S, true)      # sets a distance, also when W had nothing to do
			await pt.wait(0.6)
			pt.key(KEY_S, false)
		pt.key(KEY_D, true)      # some circling, then a side shown on purpose
		await pt.wait(3.0)
		pt.key(KEY_D, false)
		await pt.mouse(Vector2(520 if "--trip-side" in OS.get_cmdline_user_args() else 180, 0), 0.4)
		await pt.wait(2.5)
	var helm: int = _brain(s)
	var home: Vector3i = Interior.tile_of(s.seat_pos("helm")) if s.has_method("seat_pos") else _walker._stand_tile(s, helm)
	var out := {"ship": s.display_name(), "free": free}
	s.store[helm] = minf(s.store[helm], 1.0)
	var before := _state(s)
	var hp0: float = pt.hp_sum(s)
	var on0 := {}
	for i in s.types.size():
		on0[i] = s.hp[i] > 0.0 and s.is_online(i)
	out["crew_rule"] = CrewDrones.on(s)
	await wf.still("before")
	_t0 = wf.now()
	pt.ctl().said.connect(func(w: String): print("[playtest] %5.1f s notice: %s" % [_at(), w]))
	var steps := {}
	await pt.tap(Keybinds.key("man"))
	await _until(func(): return pt.me().get("walk", 0) == s.ship_id, 4.0, on0)
	steps["up"] = _at()
	await wf.still("up")
	var src := -1
	var best := INF
	for r in s.types.size():
		if Defs.MODULES[s.types[r]].has("power_out") and s.hp[r] > 0.0 and Supply.battery_ready(s, r):
			var way: int = _walker._route(s, Interior.tile_of(pt.ctl()._walk_pos), _walker._stand_tile(s, r)).size()
			if way < best:
				best = way
				src = r
	out["tiles"] = best
	if src < 0 or not await _walk(s, _walker._stand_tile(s, src), func(): return _use(s) == ["take_cell", src], on0):
		return _end(out, steps, "never at the reactor")
	steps["at_reactor"] = _at()
	pt.key(Keybinds.key("use"), true)
	await _until(func(): return int(pt.me().get("carry", 0)) > 0, 6.0, on0)
	pt.key(Keybinds.key("use"), false)
	steps["battery"] = _at()
	await wf.still("battery")
	var gone := _flag("--trip-gone=")
	match gone:
		"dead":
			for i in _foe.types.size():
				if _foe.types[i] in Defs.BRAINS:
					_foe._hurt(i, 99999.0, pt.arena)
			_foe._check_destroyed(pt.arena)
		"cloak":
			_foe.set_meta("bots_gone", true)   # it only drifts, and may cloak
			await _until(func(): return Cloak.why_not(pt.arena, _foe) == "", 15.0, on0)
			out["cloaks"] = Cloak.why_not(pt.arena, _foe)
			Cloak.start(_foe, pt.arena)
		"dry":
			s.store[helm] = 0.0
	if not await _walk(s, _walker._stand_tile(s, helm), func(): return _use(s) == ["plug", helm], on0):
		return _end(out, steps, "the cockpit takes no battery")
	steps["back"] = _at()
	var had: float = s.store[helm]
	if gone != "dry":
		pt.key(Keybinds.key("use"), true)
		await _until(func(): return int(pt.me().get("carry", 0)) == 0, 6.0, on0)
		pt.key(Keybinds.key("use"), false)
		steps["plugged"] = _at()
	await _until(func(): return _at() >= float(_flag("--trip-away=")), 60.0, on0)
	await wf.still("leaving")
	out["cockpit"] = [snappedf(had, 0.1), snappedf(s.store[helm], 0.1)]
	await pt.tap(Keybinds.key("man"))
	await _until(func(): return pt.me().get("seat", "") == "helm", 4.0, on0)
	steps["seated"] = _at()
	out["on_sitting"] = HelmLines.back(s)
	await pt.frames(3)
	var after := _state(s)
	await wf.still("seated")
	out["off_at_once"] = _off(s, on0)
	await pt.wait(1.5)
	out["off_after_sitting"] = _off(s, on0)
	print("[playtest] plate now: %s, aside %s, waiting %s" % [pt.ctl().plates.now, pt.ctl().plates.aside, pt.ctl().plates.waiting])
	await wf.still("later")
	out.merge({"before": before, "after": after, "later": _state(s), "took": roundi(hp0 - pt.hp_sum(s))})
	_end(out, steps, "")


func _end(out: Dictionary, steps: Dictionary, bad: String) -> void:
	if not _s.alive:
		bad = "ship lost"
	out["steps"] = steps
	out["went_off"] = _off_at
	out["metres"] = _gaps
	out["sides"] = _sides
	if bad != "":
		out["bad"] = bad
	_walker.free()
	pt.report("trip", out)


func _brain(s: Node) -> int:
	for fam in ["command", "bridge", "helm"]:
		for i in s.types.size():
			if s.types[i] == fam and s.hp[i] > 0.0:
				return i
	return 0


func _at() -> float:
	return snappedf(wf.now() - _t0, 0.1)


## What must be the same afterwards.
func _state(s: Node) -> Dictionary:
	var t = pt.target()
	var c: Node = pt.ctl()
	return {"locked": c.pilot_locked(), "target": t.display_name() if t != null else "", "gap": roundi(pt.dist()) if t != null else -1, "keeps": roundi(s.hold_range), "set": s.hold_set,
		"face": (s.helm_face as Vector3).snappedf(0.01), "speed": snappedf(s.velocity.length(), 0.1),
		"foe": roundi(_foe.global_position.distance_to(s.global_position)) if is_instance_valid(_foe) else -1}


func _use(s: Node) -> Array:
	var ua: Dictionary = Interior.use_action(s, pt.ctl()._walk_pos, pt.me(), pt.arena.crew, pt.multiplayer.get_unique_id())
	var now := "%s %s, hands %s" % [ua.get("do", "-"), s.types[ua.module] if int(ua.get("module", -1)) >= 0 else "", pt.me().get("carry", 0)]
	if now != _last_use:
		_last_use = now
		print("[playtest] %5.1f s [%s] would: %s" % [_at(), Keybinds.label("use"), now])
	return [ua.get("do", ""), ua.get("module", -1)]


func _flag(name: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(name):
			return a.trim_prefix(name)
	return ""


## Parts that worked before and are off now, though whole.
func _off(s: Node, on0: Dictionary) -> Array:
	return range(s.types.size()).filter(func(i): return on0[i] and s.hp[i] > 0.0 and not s.is_online(i)).map(func(i): return s.types[i])


func _look(s: Node, on0: Dictionary) -> void:
	_n += 1
	var said := " | ".join(HelmLines.lines(pt.arena, s, false).map(func(l): return str(l[0])))
	if RegEx.create_from_string("\\d+").sub(said, "#", true) != _said:
		_said = RegEx.create_from_string("\\d+").sub(said, "#", true)
		print("[playtest] %5.1f s says: %s" % [_at(), said])
	if s == null or not s.alive:
		return
	if _n % 30 == 0 and is_instance_valid(_foe):
		_gaps.append(roundi(_foe.global_position.distance_to(s.global_position)))
		_sides.append(ArmourFace.face_word(ArmourFace.face_to(s, _foe.global_position)))
	for i in on0:
		if on0[i] and s.hp[i] > 0.0 and not s.is_online(i) and not _off_at.has(s.types[i]):
			_off_at[s.types[i]] = _at()


func _until(done: Callable, limit: float, on0: Dictionary) -> bool:
	var t1: float = wf.now()
	while wf.now() - t1 < limit and _s.alive:
		if done.call():
			return true
		await pt.get_tree().physics_frame
		_look(_s, on0)
	return false


## Along the route with W held and the view turned as a hand turns it, until
## the key at the end does what we came for.
func _walk(s: Node, to: Vector3i, done: Callable, on0: Dictionary) -> bool:
	var c: Node = pt.ctl()
	var path: Array = _walker._route(s, Interior.tile_of(c._walk_pos), to)
	var t1: float = wf.now()
	var ok := false
	while wf.now() - t1 < 60.0 and s.alive:
		if done.call():
			ok = true
			break
		if pt.me().get("walk", 0) != s.ship_id:
			break
		var pos: Vector3 = c._walk_pos
		var here := Interior.tile_of(pos)
		while not path.is_empty() and here == path[0]:
			path.pop_front()
		var goal := Interior.tile_center(path[0] if not path.is_empty() else to)
		if not path.is_empty() and path[0].y != here.y:
			pt.key(KEY_W, false)
			await pt.tap(Keybinds.key("ladder_up" if path[0].y > here.y else "ladder_down"))
			await pt.wait(0.3)
			_look(s, on0)
			continue
		var d := goal - pos
		d.y = 0.0
		var want := atan2(-d.x, -d.z)
		var dt: float = pt.get_physics_process_delta_time()
		c._walk_yaw = rotate_toward(c._walk_yaw, want, TURN * dt)
		pt.key(KEY_W, d.length() > 0.15 and absf(angle_difference(c._walk_yaw, want)) < 0.6)
		await pt.get_tree().physics_frame
		_look(s, on0)
	pt.key(KEY_W, false)
	return ok
