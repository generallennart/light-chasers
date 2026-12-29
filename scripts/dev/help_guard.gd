extends "res://scripts/dev/hints_guard.gd"
## Guard of the F1 help (vision, 28 Dec 2026: "a help page that is untrue at the gun
## is worse than none"). In every place a person can be it opens the help on three
## window sizes: nothing lies on what it explains or on another box. Then it presses
## every key the page names and looks at the very thing the line speaks of. A line
## it does not know how to try is a failure too.
## Needs a display (xvfb):
##   --offline --galaxy --economy --teams=3 --seed=5 --pirates=0 --no-bot-teams --no-loading --help-guard[=DIR] [--help-only=pilot,gunner]
## Prints HELP GUARD PASS / FAIL.

const SIZES := [Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080)]
const ALL := ["pilot", "pilot_lock", "gunner", "window", "control", "walk", "command", "board", "eva", "pod", "dead", "watch"]

var bad: Array[String] = []
var tried := 0
var foe: Node
var _at := Vector3.ZERO
const GAP := 300.0


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--help-guard="):
			_dir = a.trim_prefix("--help-guard=")
	super()


func _run() -> void:
	await _wait(4.0)
	_ctl = arena.controller
	_me = arena.ships.get(arena.crew[1].ship)
	await _board("Vanguard")
	_at = _me.global_position
	foe = await _foe("Ranger", _at + Vector3(0, 0, -GAP))
	foe.set_meta("tutorial_safe", true)
	_hold = func() -> void:
		if is_instance_valid(foe):
			foe.velocity = Vector3.ZERO
			foe.inputs = {}
			foe.global_position = _at + Vector3(0, 0, -GAP)
	var only := ALL
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--help-only="):
			only = Array(a.trim_prefix("--help-only=").split(","))
	for r: String in ALL:
		if r in only:
			await _place(r)
	print("HELP GUARD %s, %d keys tried" % ["PASS" if bad.is_empty() else "FAIL: %s" % "; ".join(bad), tried])
	get_tree().quit(0 if bad.is_empty() else 1)


func _no(what: String) -> void:
	bad.append(what)
	print("[help] WRONG %s" % what)


func _seat(seat: String) -> void:
	arena._put_in_seat(1, _me.ship_id, seat)
	arena._sync_crew.rpc(arena.crew)


func _stand(s: Node, t: Vector3i) -> void:
	arena._put_on_foot(1, s.ship_id, ShipInterior.tile_center(ShipInterior.nearest_walkable(s, t)))
	arena._sync_crew.rpc(arena.crew)


## Beside a part of that kind.
func _by(s: Node, kinds: Array) -> void:
	for i in s.types.size():
		if s.types[i] in kinds or Defs.family(s.types[i]) in kinds:
			_stand(s, s.cells_of(i)[0])
			return
	_no("no %s aboard to stand at" % [kinds])


var _ship: Node   # yours, while you sit at the command deck of the Outpost

## Everything as this place has it at rest.
func _setup(r: String) -> void:
	if r == "command" and _ship == null:
		_ship = _me
		_me = arena.match_rules.home_base(int(_ship.team))
		_at = _me.global_position
	elif r != "command" and _ship != null:
		_me = _ship
		_ship = null
		_at = _me.global_position
		foe.set_meta("tutorial_safe", true)
	for i in _me.types.size():
		if _me.hp[i] < _me.max_hp[i]:
			_me.set_module_hp(i, _me.max_hp[i])
	for i in foe.types.size():
		if foe.hp[i] < foe.max_hp[i]:
			foe.set_module_hp(i, foe.max_hp[i])
	if r != "pod":
		arena._pods.erase(1)
		arena.crew[1].erase("pod")
	arena.crew.erase(BOARDER)
	arena.avatar_pos.erase(BOARDER)
	_me.fires.clear()
	_me.breaches.clear()
	if r in ["pilot", "pilot_lock", "gunner", "window", "control"]:
		_me.global_position = _at
		_me.global_basis = Basis.IDENTITY
		_me.velocity = Vector3.ZERO
		_me.ang_velocity = Vector3.ZERO
		_me.jump_charge = 0.0
	# Somebody flies while you do not, or all of it switches off.
	if r in ["pilot", "pilot_lock"]:
		arena.crew.erase(PILOT)
	elif not arena.crew.has(PILOT):
		arena.crew[PILOT] = {"team": int(_me.team), "ship": _me.ship_id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
		_seat("gun1")
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if r != "window" else Input.MOUSE_MODE_VISIBLE
	match r:
		"command":
			arena.crew.erase(PILOT)
			if arena.crew[1].get("seat", "") != "helm" or int(arena.crew[1].get("ship", 0)) != _me.ship_id:
				_seat("helm")
			_me.target_id = 0
			_ctl._lock_on = false
		"pilot", "pilot_lock":
			if arena.crew[1].get("seat", "") != "helm":
				_seat("helm")
			_ctl._set_heading_from(_me)
			_me.target_id = 0
			_ctl._lock_on = false
			if r == "pilot_lock":
				_me.target_id = foe.ship_id
				_ctl._lock_on = true
		"gunner", "window":
			Clarity.gun_pov = r == "gunner"
			if arena.crew[1].get("seat", "") != "gun1":
				_seat("gun1")
			if r == "window":
				_me.target_id = foe.ship_id
		"control":
			Clarity.gun_pov = true
			if arena.crew[1].get("seat", "") != "control":
				_seat("control")
		"walk":
			arena.crew[1].carry = 0
			_by(_me, ["corridor", "reactor"])
		"board":
			_by(foe, ["corridor", "reactor"])
		"eva":
			if not arena.crew[1].get("eva", false):
				var hatch := Vector3.ZERO
				for t: Vector3i in ShipInterior.tiles(_me):
					if Eva.hatch_here(_me, ShipInterior.tile_center(t)) != null:
						hatch = ShipInterior.tile_center(t)
				arena._put_on_foot(1, _me.ship_id, hatch)
				arena._sync_crew.rpc(arena.crew)
				for k in 12:   # the hatch takes nobody back within a second of game time
					await _wait(0.5)
					arena.eva_exit()
					if arena.evas.has(1):
						break
				await _wait(0.6)
		"pod":
			var i: int = Array(_me.types).find("pod")
			if i < 0:
				await _board("Ranger" if "pod" in DesignLib.get_design("Ranger").get("types", []) else _with_pod())
				i = Array(_me.types).find("pod")
			arena._launch(1, arena.crew[1], _me, i, Vector3.UP)
		"dead":
			arena.crew[1].merge({"walk": 0, "seat": "", "ship": 0, "dead": 20.0, "hp": 0.0}, true)
			arena.crew[1].erase("pod")
			arena.crew[1].erase("eva")
			arena._sync_crew.rpc(arena.crew)
		"watch":
			if not _ctl.watching.on():
				var red: Node = arena.match_rules.home_base(1)
				arena.match_rules.cores[0].merge({"state": "captured", "holder": 1, "base": red.ship_id, "countdown": 0.1}, true)
				await _wait(9.0)


func _with_pod() -> String:
	for n: String in DesignLib.names():
		if DesignLib.get_design(n).get("parts", []).any(func(p) -> bool: return "pod" in str(p)):
			return n
	return "Vanguard"


func _place(r: String) -> void:
	await _setup(r)
	await _wait(1.2)
	await _snap("%s_under" % r)
	var now: String = KeyWords.role(_ctl)
	if now != r:
		_no("placed as %s, the help thinks %s" % [r, now])
		return
	_ctl._show_help = true
	for z: Vector2i in SIZES if r != "pod" else [SIZES[0]]:   # a pod is not in the air long
		get_window().size = z
		await _wait(0.5)
		await _snap(r if z == SIZES[0] else "%s_%d" % [r, z.x])
		_boxes(r, z)
	get_window().size = SIZES[0]
	var cols: Array = KeyWords.lines(r, _ctl)
	_ctl._show_help = false
	await _wait(0.3)
	for l: Array in cols[0] + cols[1]:
		print("[help] %s: [%s] %s" % [r, l[0], l[1]])
	for l: Array in cols[0] + cols[1]:
		if str(l[0]) != "":
			await _try(r, l[0], l[1])


## Nothing of the help on what it shows, on another box or out of the window.
func _boxes(r: String, z: Vector2i) -> void:
	var h: Control = _ctl._help_overlay
	var laid: Dictionary = h.laid
	var show := {}
	var spots: Dictionary = h._spots(r)
	for k: String in spots:
		show[k] = spots[k][0]
		if spots[k][2] != "" and not laid.has("call " + k):
			_no("%s at %s: no words for the %s" % [r, z, k])
	for side: String in h.rows:   # no row's words on the next one, or out of their box
		var said: Array = h.rows[side]
		for i in said.size():
			if not (laid[side] as Rect2).encloses(said[i]):
				_no("%s at %s: row %d on the %s hangs out of its box" % [r, z, i + 1, side])
			if i > 0 and said[i].position.y < said[i - 1].end.y - 0.5:
				_no("%s at %s: row %d on the %s lies on the one above it" % [r, z, i + 1, side])
	show.erase("low")
	for k in h._lows.size():   # the weapon bar and each key row
		show["row %d" % k] = h._lows[k]
	var names := laid.keys()
	for i in names.size():
		var a: Rect2 = laid[names[i]]
		if not Rect2(Vector2.ZERO, h.get_viewport_rect().size).encloses(a):
			_no("%s at %s: %s hangs out of the window" % [r, z, names[i]])
		for j in range(i + 1, names.size()):
			if a.intersects(laid[names[j]]):
				_no("%s at %s: %s lies on %s" % [r, z, names[i], names[j]])
		for k: String in show:
			if a.intersects((show[k] as Rect2).grow(-1.0)):
				_no("%s at %s: %s covers the %s" % [r, z, names[i], k])


# --- Every key does what its line says ------------------------------------------

func _turned() -> Variant: return _me.global_basis.z
func _speed() -> Variant: return _me.velocity.dot(-_me.global_basis.z)
func _look() -> Variant: return _ctl._camera.global_basis.z if _ctl._camera else Vector3.ZERO
func _moved() -> Variant: return _ctl._walk_pos
func _volleys() -> Variant: return int(_ctl._volley)
func _tapped() -> Variant: return [_me.jump_charge > 0.0, _ctl._notice.text, _ctl._jump_presses]
func _pages() -> Variant: return [Clarity.map_open, Clarity.modal_rect.has_area()]
func _eva_at() -> Variant: return _ctl._eva_pos()

## The start of a line -> [what must change, seconds the key is down, what is set up first].
## One entry per wording; the longest that fits counts.
func _tests() -> Dictionary:
	var door := func() -> void:
		var d: Array = _door(_me)
		_me.locked_doors.erase(d[0])
		arena._put_on_foot(1, _me.ship_id, d[1])
		arena._sync_crew.rpc(arena.crew)
		var ts: Array = ShipInterior.door_tiles(d[0])
		var to: Vector3 = ShipInterior.tile_center(ts[0]) + ShipInterior.tile_center(ts[1]) - d[1] * 2.0
		_ctl._walk_yaw = atan2(-to.x, -to.z)
	return {
		"move to turn": [_turned, 0.8], "W flies you": [_speed, 0.8], "turn": [_turned, 0.8],
		"up / down": [func() -> Variant: return _me.velocity.y, 0.9], "over / under": [func() -> Variant: return _me.velocity.y, 0.9],
		"closer / farther": [func() -> Variant: return _me.velocity.z, 0.9], "around it": [func() -> Variant: return _me.velocity.x, 0.9],
		"lock on": [func() -> Variant: return _ctl.pilot_locked(), 0.1], "let go": [func() -> Variant: return _ctl.pilot_locked(), 0.1],
		"all guns go for": [func() -> Variant: return [_me.target_id, _me.target_module], 0.1, func() -> void:
			var to: Vector3 = (foe.global_position - _ctl._split._cams[0].global_position).normalized()
			_ctl._head_yaw = atan2(-to.x, -to.z)
			_ctl._head_pitch = asin(to.y)],
		"look closer": [func() -> Variant: return _ctl.base_lens, 0.1], "look round": [func() -> Variant: return _ctl._split._cams[0].global_basis.z, 0.1], "all guns fire at": [func() -> Variant: return _me.target_id, 0.1, func() -> void:
			var to: Vector3 = (foe.global_position - _me.global_position).normalized()
			_ctl._head_yaw = atan2(-to.x, -to.z)
			_ctl._head_pitch = asin(to.y)],
		"cruise": [func() -> Variant: return [_me.boosting, _me.cruise_state, _me.cruise], 1.0], "jump, at": [_tapped, 0.1],
		"next enemy": [func() -> Variant: return _me.target_id, 0.1, func() -> void: _me.target_id = 0; _ctl._lock_on = false],
		"fire": [_volleys, 0.3], "which side": [func() -> Variant: return _ctl.stance_face, 0.1],
		"nose to it": [func() -> Variant: return _ctl.stance_face, 0.1, func() -> void: _ctl.stance_face = 3],
		"choose what": [func() -> Variant: return [_me.cp_mode, _ctl._notice.text], 0.1], "mining laser": [_tapped, 0.1],
		"stand up": [func() -> Variant: return arena.crew[1].get("walk", 0), 0.1],
		"aim": [_look, 0.1], "zoom": [func() -> Variant: return _ctl._camera.fov, 0.7],
		"point at a part": [func() -> Variant: return _ctl._split.hover_ship != null, 0.1, func() -> void: Input.warp_mouse(Vector2(640, 420))], "mark the enemy part": [func() -> Variant: return [_me.target_id, _me.target_module], 0.2, func() -> void:
			_me.target_id = 0
			_me.target_module = -1
			var d: Vector3 = _me.global_basis.inverse() * (foe.global_position - _me.global_position).normalized()
			_ctl._aim_yaw = atan2(-d.x, -d.z)
			_ctl._aim_pitch = asin(d.y)],
		"mark that part": [func() -> Variant: return [_me.target_id, _me.target_module, _ctl._notice.text], 0.1],
		"turn the target window": [func() -> Variant: return [_ctl._split._cyaw[1], _ctl._split._cpitch[1]], 0.3],
		"target window": [func() -> Variant: return Clarity.gun_pov, 0.1], "gun view": [func() -> Variant: return Clarity.gun_pov, 0.1],
		"lock all doors": [func() -> Variant: return _me.locked_doors.size(), 0.1], "open all doors": [func() -> Variant: return _me.locked_doors.size(), 0.1],
		"walk": [_moved, 0.6], "look": [_look, 0.1], "climb a ladder": [_moved, 0.1, func() -> void: _to_ladder(1 if _key == Keybinds.key("ladder_up") else -1)],
		"see the deck": [func() -> Variant: return _me.interior.peek_target(), 0.4],
		"man the station": [func() -> Variant: return arena.crew[1].get("seat", ""), 0.1, func() -> void: _stand(_me, ShipInterior.seat_tile(_me, "gun1"))],
		"mend: fire": [func() -> Variant: return _me.hp.duplicate(), 1.5, func() -> void:
			var i: int = _me.types.find("reactor") if _me.types.has("reactor") else 0
			_by(_me, ["reactor"]); _me.set_module_hp(i, _me.max_hp[i] * 0.4)],
		"take a battery": [func() -> Variant: return arena.crew[1].get("carry", 0), 1.4, func() -> void: _by(_me, ["reactor"])],
		"at a door": [func() -> Variant: return [_me.doors.duplicate(), _me.locked_doors.duplicate()], 0.1, door],
		"in the pod bay": [func() -> Variant: return arena.crew[1].has("pod"), 2.5, _at_pod],
		"shoot": [func() -> Variant: return arena.crew[BOARDER].hp if arena.crew.has(BOARDER) else -1.0, 0.2, _face_off],
		"break the part": [func() -> Variant: return foe.hp.duplicate(), 1.5, func() -> void: _by(foe, ["reactor"])],
		"fly": [_eva_at, 0.7],
		"at a wreck": [func() -> Variant: return str(arena.crew[1].get("item", {})), 3.0, _at_wreck], "at a hurt hull": [func() -> Variant: return _ctl.eva_working, 0.8, _at_hole],
		"up / down.eva": [_eva_at, 0.7], "at a hatch": [func() -> Variant: return arena.crew[1].get("eva", false), 0.1],
		"steer": [_look, 0.1], "map": [_pages, 0.1], "shipyard": [_pages, 0.1],
		"pick another": [func() -> Variant: return _ctl.respawn_picker.open, 0.1], "other ally": [func() -> Variant: return _ctl._watch_i, 0.1],
		"next ship": [func() -> Variant: return _ctl.watched(), 0.1], "back": [func() -> Variant: return _ctl.watched(), 0.1],
	}


## Somebody of the other team two steps ahead of you.
const BOARDER := 960
const PILOT := 961
func _face_off() -> void:
	var here: int = arena.crew[1].walk
	var ahead := Vector3.FORWARD
	for k in 8:   # where nothing stands between
		_ctl._walk_yaw = k * TAU / 8.0
		ahead = Basis(Vector3.UP, _ctl._walk_yaw) * Vector3.FORWARD
		var at: Vector3 = _ctl._walk_pos + ahead * 1.6
		if ShipInterior.can_stand(arena.ships[here], at) and ShipInterior.line_of_sight(arena.ships[here], _ctl._walk_pos, at):
			break
	_ctl._look_pitch = 0.0
	arena.crew[BOARDER] = {"team": 1 - int(arena.crew[1].team), "ship": 0, "seat": "", "walk": here, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	arena.avatar_pos[BOARDER] = [here, _ctl._walk_pos + ahead * 1.6, 0.0]
	arena._sync_crew.rpc(arena.crew)


var _key: Variant   # the one being tried
func _to_ladder(way: int) -> void:
	for t: Vector3i in ShipInterior.tiles(_me):
		var at := ShipInterior.tile_center(t)
		if ShipInterior.walkable(_me, t) and ShipInterior.can_stand(_me, at) and ShipInterior.climb(_me, at, way) != at:
			arena._put_on_foot(1, _me.ship_id, at)
			arena._sync_crew.rpc(arena.crew)
			return


func _at_pod() -> void:
	_me.load_pods()
	_me.remove_meta("pod_back")
	var on: Dictionary = ShipInterior.tiles(_me)
	for t: Vector3i in on:
		if on[t].any(func(i: int) -> bool: return _me.types[i] == "pod") and ShipInterior.can_stand(_me, ShipInterior.tile_center(t)):
			arena._put_on_foot(1, _me.ship_id, ShipInterior.tile_center(t))
			arena._sync_crew.rpc(arena.crew)
			# A shot past everybody would kill you and wants the key held: look at the enemy.
			var to: Vector3 = (_me.global_basis.orthonormalized().inverse() * (foe.global_position - _me.to_global(ShipInterior.tile_center(t)))).normalized()
			_ctl._walk_yaw = atan2(-to.x, -to.z)
			_ctl._look_pitch = asin(to.y)
			return


func _at_wreck() -> void:
	arena.crew[1].item = {}
	var at: Vector3 = _me.global_position + Vector3(0, _me.radius + 90.0, 0)
	arena.evas[1].pos = at
	arena.evas[1].erase("frame")   # its place beside the ship is reckoned anew
	arena.evas[1].vel = Vector3.ZERO
	arena.economy.wrecks[9901] = {"pos": at + Vector3(0, 7, 0), "radius": 3.0, "team": 1, "pool": {"ferrite": 60.0}, "born": arena.economy.time, "value0": 60.0, "sys": int(arena.evas[1].get("sys", -1))}


## Every plate of the hull is hurt, so the one in reach is too.
func _at_hole() -> void:
	arena.evas[1].pos = Eva.hatch_outside(_me, arena.crew[1].hatch_at[1])
	arena.evas[1].erase("frame")
	arena.evas[1].vel = Vector3.ZERO
	for i in _me.types.size():
		if Defs.family(_me.types[i]) in ShipInterior.STRUCTURE:
			_me.set_module_hp(i, _me.max_hp[i] * 0.5)


func _events_of(cap: String) -> Array:
	var c := cap.trim_prefix("HOLD ")
	if c in ["WHEEL", "MOUSE", "CLICK", "RIGHT CLICK", "MIDDLE CLICK"]:
		return [c]
	return Array(c.replace("/", " ").split(" ", false)).map(func(w: String) -> int: return OS.find_keycode_from_string(w.capitalize()))


func _put(e: Variant, down: bool) -> void:
	var mid := get_viewport().get_visible_rect().size / 2.0
	if _ctl._split_on() and KeyWords.role(_ctl) == "window":   # the pointer is on the ship in the target window
		mid = (_ctl._split._rects[1] as Rect2).get_center()
		Input.warp_mouse(mid + Vector2(0, 300) if str(e) == "MOUSE" and not down else mid)
		await _wait(0.2)
	if e is int:
		var k := InputEventKey.new()
		k.physical_keycode = e
		k.keycode = e
		k.pressed = down
		Input.parse_input_event(k)
	elif str(e) == "MOUSE":
		for n in 8 if down else 0:
			var mv := InputEventMouseMotion.new()
			mv.relative = Vector2(25, 10)
			mv.position = mid
			_ctl._unhandled_input(mv)   # a virtual screen has no captured mouse
			await get_tree().process_frame
	else:
		var b := InputEventMouseButton.new()
		b.button_index = {"WHEEL": MOUSE_BUTTON_WHEEL_UP, "CLICK": MOUSE_BUTTON_LEFT, "RIGHT CLICK": MOUSE_BUTTON_RIGHT, "MIDDLE CLICK": MOUSE_BUTTON_MIDDLE}[e]
		b.position = mid
		b.pressed = down
		Input.parse_input_event(b)
		if e == "MIDDLE CLICK" and down:
			var mv := InputEventMouseMotion.new()
			mv.relative = Vector2(60, 20)
			mv.position = mid
			Input.parse_input_event(mv)


static func _same(a: Variant, b: Variant) -> bool:
	if a is float and b is float:
		return absf(a - b) < 0.05
	if a is Vector3 and b is Vector3:
		return a.distance_to(b) < 0.01
	return a == b


func _try(r: String, cap: String, words: String) -> void:
	var t: Array = []
	var fits := ""
	var all := _tests()
	for w: String in all:
		if (words.begins_with(w) or words + "." + r == w) and w.length() > fits.length():
			fits = w
			t = all[w]
	if t.is_empty():
		_no("%s: nobody knows how to try [%s] %s" % [r, cap, words])
		return
	for e in _events_of(cap):
		tried += 1
		_key = e
		var did := false
		for go in 3:   # a slow machine can miss a tap
			await _setup(r)
			if t.size() > 2:
				await _wait(0.3)
				t[2].call()
			await _wait(0.5 + go * 0.5)
			var before: Variant = t[0].call()
			await _put(e, true)
			await _wait(t[1])
			did = not _same(before, t[0].call())
			await _put(e, false)
			await _wait(0.4)
			did = did or not _same(before, t[0].call())
			if t[0] == Callable(self, "_pages") and did:
				_put(e, true)   # leave the page as one came
				_put(e, false)
				await _wait(0.3)
				while Clarity.map_open:
					_put(e, true)
					_put(e, false)
					await _wait(0.3)
			if did:
				break
		if not did:
			print("[help] left as it was: %s, me %s, the suit %s" % [t[0].call(), arena.crew[1], arena.evas.get(1)])
			_no("%s: [%s] %s, pressed %s: nothing of it happened" % [r, cap, words, e])
