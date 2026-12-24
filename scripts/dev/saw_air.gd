extends "res://scripts/dev/saw_shots.gd"
## Guard: a saw in the hull and no air at the helm at once (QA r90, vision 24 Dec).
## One plate, one order, the ship's first, as long as you last Hazards.GET_OUT s;
## the air says how long, without an order. A pilot who does what the plate says
## keeps the ship and lives. Prints SAW AIR PASS.
##   -- --offline --bots=0 --scenario=1 --test-mode --no-loading
##      --my-ship=Ranger --enemy-ship=Sawfish --saw-air=DIR

var _me: Node
var _thin := false
var _last := -1.0   # keep my health where I last this long, -1 = as it comes


func _ready() -> void:
	super()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--saw-air="):
			_dir = a.trim_prefix("--saw-air=")
	DirAccess.make_dir_recursive_absolute(_dir)


func _key(code: int, down: bool) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = down
	Input.parse_input_event(e)


func _go() -> void:
	while _me == null:
		await get_tree().process_frame
		_me = arena.ships.get(arena._aboard())
	await _wait(3.0)
	var ctl: Node = arena.controller
	var foe: Node = arena.ships.values().filter(func(s): return s.team != _me.team)[0]
	var arm: int = Saws.arms(foe)[0]
	var tile: Vector3i = ShipInterior.seat_tile(_me, "helm")
	_hold = func(delta: float) -> void:
		if _thin:
			_me.breaches[tile] = 0.0
			for k in _me.air:
				if Hazards.same_room(_me, k, tile):
					_me.air[k] = 0.0
			Hazards.note_air(_me)
		var me: Dictionary = arena.crew[1]
		if _last > 0.0:
			me["hp"] = Skill.top_hp(me) * clampf(_last / Hazards.SUFFOCATE_TIME, 0.01, 1.0)
		if _me.has_meta("saw_free"):
			foe.inputs = {}
			foe.global_position = _me.global_position + _me.global_basis.x * 300.0
			return
		var k := -1   # a room of the outermost column, not the cockpit
		for i in _me.types.size():
			if _me.hp[i] > 0.0 and not Saws.vital(_me, i) and (k < 0 or _me.cells[i].x > _me.cells[k].x):
				k = i
		foe.online.fill(1)
		foe.velocity = Vector3.ZERO
		_me.velocity = Vector3.ZERO
		foe.global_basis = _me.global_basis * Basis(Vector3.UP, PI * 0.5)
		foe.global_position += _me.global_transform * _me.cell_pos(k) + _me.global_basis.x * _me.CELL * 0.6 - foe.global_transform * Saws.disc(foe, arm)
		foe.inputs = {"helm": {"saw": true}}
		Saws.step(foe, delta, arena)
	await _wait(0.5)
	_thin = true
	_last = 14.0
	await _wait(Hazards.SUFFOCATE_AFTER + 1.0)
	_check(_ship_word(ctl) and _air_word(ctl) in ["NO AIR HERE: you last 14 s", "NO AIR HERE: you last 13 s"], "I last 14 s")
	await _still("ship_first")
	_last = Hazards.GET_OUT - 1.0
	await _wait(0.4)
	_check(_out_word(ctl), "I last %d s" % int(_last))
	await _still("way_out")
	_last = 14.0
	await _wait(1.5)
	_check(_out_word(ctl), "the order flips back 1.5 s after the way out took it")
	await _wait(2.0)
	_check(_ship_word(ctl), "3 s later the ship's order is not back")
	# Now the pilot does what it says, keys read off the plate.
	_last = -1.0
	var words: String = ctl._incoming.text
	var keys: Array = [KEY_S if "[S]" in words else KEY_W if "[W]" in words else 0]
	if "[HOLD SHIFT]" in words:
		keys.append(Keybinds.key("cruise"))
	for c: int in keys:
		_key(c, true)
	var t := 0.0
	while not _me.has_meta("saw_free") and t < 8.0:
		await _wait(0.1)
		t += 0.1
	for c: int in keys:
		_key(c, false)
	print("[saw] free after %.1f s with %s" % [t, words.replace("\n", " / ")])
	_check(_me.has_meta("saw_free") and _me.alive, "%.1f s of the plate's keys, free %s, ship alive %s" % [t, _me.has_meta("saw_free"), _me.alive])
	await _wait(0.8)
	_check(_out_word(ctl), "free, and the way out is not back")
	await _still("free")
	_key(Keybinds.key("man"), true)
	await _wait(0.2)
	_key(Keybinds.key("man"), false)
	await _wait(0.5)
	var me: Dictionary = arena.crew[1]
	var way: float = 0.0
	if int(me.walk) != 0:
		var to = Hazards.refuge(_me, ctl._walk_pos)
		way = ctl._walk_pos.distance_to(to) if to != null else INF
	var left: float = float(me.hp) / Skill.top_hp(me) * Hazards.SUFFOCATE_TIME
	_check(int(me.walk) == _me.ship_id and way / 3.0 < left, "stood up %s, %.0f m to the air, %.1f s left" % [int(me.walk) != 0, way, left])
	print("SAW AIR %s" % ("PASS" if _bad == "" else "FAIL: " + _bad))
	get_tree().quit(0 if _bad == "" else 1)


func _ship_word(ctl: Node) -> bool:
	return ctl._incoming.text.begins_with("SAW IN YOUR ") and ctl.walk_hud.air_small


func _out_word(ctl: Node) -> bool:
	return ctl._incoming.text == "" and not ctl.walk_hud.air_small and not ctl.walk_hud.air_drawn.is_empty() and str(ctl.walk_hud.air_drawn[1][1]).begins_with("stand up")


func _air_word(ctl: Node) -> String:
	return "" if ctl.walk_hud.air_drawn.is_empty() else str(ctl.walk_hud.air_drawn[0])


func _check(ok: bool, what: String) -> void:
	if not ok and _bad == "":
		var ctl: Node = arena.controller
		_bad = "%s: '%s' and %s (last %.1f s, first %s)" % [what, ctl._incoming.text.replace("\n", " / "), ctl.walk_hud.air_drawn, ctl.life_left, ctl.ship_first]
