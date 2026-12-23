extends Node
## What the HUD promises about the second weapon wave is what then happens
## (vision, 23 Dec: "tell the player before the click"). Needs a display (xvfb):
##   --offline --scenario=1 --test-mode --no-loading --my-ship=Prism|Halberdier|Hacker --enemy-ship=Vanguard --wave2-guard[=DIR]
## Three window sizes.

const SIZES := [Vector2i(1280, 720), Vector2i(1366, 768), Vector2i(1920, 1080)]

var arena: Node
var dir := ""
var ctl: Node
var me: Node
var foe: Node


func _ready() -> void:
	await get_tree().create_timer(2.0).timeout
	ctl = arena.controller
	var pid := multiplayer.get_unique_id()
	me = arena.ships.get(int(arena.crew[pid].ship))
	foe = arena.ships.get(arena._nearest_enemy(me.team, me.global_position))
	for s in [me, foe]:
		s.set_meta("tutorial_safe", true)
	arena.request_seat(me.ship_id, "helm" if "probe" in me.types else "gun1")
	await get_tree().create_timer(0.4).timeout
	me.target_id = foe.ship_id
	var bad := ""
	for size: Vector2i in SIZES:
		get_window().size = size
		_hold()
		await _frames(4)
		if "aperture" in me.types:
			bad = await _array(size)
		elif "probe" in me.types:
			bad = await _hack(size)
		else:
			bad = await _halberd(size)
		if bad != "":
			break
	print("WAVE2 GUARD %s" % ("PASS (%s)" % me.display_name() if bad == "" else "FAIL: " + bad))
	get_tree().quit(0 if bad == "" else 1)


func _process(_d: float) -> void:
	if foe != null:
		_hold()


## Both ships stand still, the foe in front of the gun.
func _hold() -> void:
	foe.global_position = me.global_position - me.global_basis.z * 90.0
	var to: Vector3 = (me.global_basis.inverse() * (foe.global_position - ctl._turret_pos(me, "gun1"))).normalized()
	ctl._aim_yaw = atan2(-to.x, -to.z)
	ctl._aim_pitch = asin(clampf(to.y, -1.0, 1.0))
	for i in me.types.size():
		me.hp[i] = me.max_hp[i]
	me.fires.clear()
	me.breaches.clear()
	for i in foe.cooldown.size():
		foe.cooldown[i] = 9.0   # it does not shoot: nothing but the gun under test
	for s in [me, foe]:
		s.velocity = Vector3.ZERO
		s.ang_velocity = Vector3.ZERO
		s.inputs = {}
		s.fuel = maxf(s.fuel, 50.0)
		for i in s.store.size():
			s.store[i] = s.store_max[i]


func _head() -> String:
	return ctl._volley_bar.head_now


func _snap(what: String, size: Vector2i) -> void:
	if dir != "":
		get_viewport().get_texture().get_image().save_png("%s/%s_%d.png" % [dir, what, size.x])


func _array(size: Vector2i) -> String:
	var g: int = me.types.find("aperture")
	me.array_heat = 0.0
	me.array_locked = false
	me.array_on = false
	me.cooldown[g] = 0.0
	await _frames(20)
	if _head() != "CLICK: BEAM ON":
		return "cold array reads '%s'" % _head()
	_snap("array_cold", size)
	ShipSystems.fire_special(me, g, -me.global_basis.z, arena)
	me.array_heat = 70.0
	await _frames(20)
	_snap("array_burns", size)
	var said := int(_head().get_slice(" IN ", 1))
	if not _head().begins_with("BEAM ON   SHUTS DOWN IN "):
		return "burning array reads '%s'" % _head()
	var t0 := Defs.game_time()
	while not me.array_locked and Defs.game_time() - t0 < 12.0:
		await get_tree().physics_frame
	var took := Defs.game_time() - t0
	if absf(took - said) > 1.1:
		return "said it shuts down in %d s, it took %.1f s" % [said, took]
	await _frames(20)
	_snap("array_locked", size)
	if not _head().begins_with("OVERHEATED: HOLD "):
		return "shut down array reads '%s'" % _head()
	if ctl._volley_bar._white.get(g, 0.0) > 0.0 or ctl._volley_bar._was_ready:
		return "a shut down array still looks ready"
	if not ctl.ship_bar._sys.any(func(r): return r.word == "OVERHEATED"):
		return "no row of the ship bar says OVERHEATED"
	await get_tree().create_timer(1.5).timeout
	if not me.array_locked:
		return "it cooled by itself, and the line says hold R"
	return ""


func _halberd(size: Vector2i) -> String:
	var g: int = me.types.find("halberd")
	for e in [[0.0, "", ""], [90.0, "SHIELD HALVES IT", "HALVED"], [250.0, "SHIELD STOPS IT", "STOPPED"]]:
		for i in foe.types.size():
			foe.hp[i] = foe.max_hp[i]
		foe.fires.clear()   # an older cut still burning is not this one
		for k in foe.shield_arc_hp.size():
			foe.shield_arc_hp[k] = e[0]
			foe._arc_delay[k] = 99.0
		me.cooldown[g] = 0.0
		await _frames(12)
		if _head().contains("SHIELD") != (e[1] != "") or (e[1] != "" and not _head().contains(e[1])):
			return "%d shield in the way, the line reads '%s'" % [e[0], _head()]
		if ctl._cut_line.drawn.is_empty():
			return "no cut line over the target"
		var cl: Array = ctl._cut_line.drawn[0]
		if not Clarity.bracket_now().grow(30.0).has_point((cl[0] + cl[1]) * 0.5):
			return "the cut line at %s is not on the target %s" % [cl, Clarity.bracket_now()]
		_snap("halberd_%d" % e[0], size)
		var hp0: float = Array(foe.hp).reduce(func(a, b): return a + b, 0.0)
		ctl.hit_words._rows.clear()
		ShipSystems.fire_special(me, g, ctl._aim_dir(me), arena)
		await _frames(3)
		var lost: float = hp0 - Array(foe.hp).reduce(func(a, b): return a + b, 0.0)
		if (lost > 5.0) == (e[1] == "SHIELD STOPS IT"):
			return "promised '%s', the hull lost %d" % [e[1], lost]
		var said: String = str(ctl.hit_words._rows)
		if e[2] != "" and not said.contains("%s BY THE SHIELD" % e[2]):
			return "after the shot the plate says %s" % said
		_snap("halberd_%d_after" % e[0], size)
		await get_tree().create_timer(1.0).timeout
	return ""


func _hack(size: Vector2i) -> String:
	var g: int = me.types.find("probe")
	for s in [me, foe]:
		s.hacks = {}
	var th: int = foe.types.find("thruster")
	ShipSystems.hack(arena, foe, th, {"weapon": "probe", "owner": me.ship_id, "team": me.team, "seat": "helm"})
	th = foe.hacks.keys()[0]
	var part := Clarity.part_name(foe.types[th]).to_upper()
	await _frames(20)
	_snap("hack_on", size)
	if not OffMarks.status(foe).begins_with(part + " HACKED ") or not str(ctl._volley_bar.tiles_now.get(g, "")).contains("HACK"):
		return "part off: the window says '%s', the tile '%s'" % [OffMarks.status(foe), ctl._volley_bar.tiles_now.get(g)]
	foe.hacks[th][6] = 0.0
	me.cooldown[g] = 0.0
	await _frames(20)
	_snap("hack_ready", size)
	if OffMarks.status(foe) != "" or not str(ctl._volley_bar.tiles_now.get(g, "")).contains("CLICK: HACK"):
		return "between pulses: the window says '%s', the tile '%s'" % [OffMarks.status(foe), ctl._volley_bar.tiles_now.get(g)]
	if not ShipSystems.hack_pulse(me, arena) or foe.is_online(th):
		return "the promised click does not switch it off"
	# The same done to you.
	ShipSystems.hack(arena, me, me.types.find("thruster"), {"weapon": "probe", "owner": foe.ship_id, "team": foe.team, "seat": "helm"})
	th = me.hacks.keys()[0]
	await _frames(20)
	_snap("hacked_me", size)
	var row: Array = ctl.ship_bar._sys.filter(func(r): return th in r.parts)
	if row.is_empty() or row[0].word != "HACKED" or row[0].off_s < 4:
		return "your row reads %s" % [row.map(func(r): return [r.name, r.word, r.off_s])]
	me.hacks[th][6] = 0.0
	await _frames(20)
	_snap("probe_on_me", size)
	row = ctl.ship_bar._sys.filter(func(r): return th in r.parts)
	if row.is_empty() or row[0].word != "PROBE":
		return "a probe between pulses, your row reads %s" % [row.map(func(r): return [r.name, r.word])]
	ctl.hit_words._rows.clear()
	for k in 200:
		ShipSystems.crew_work(me, ShipInterior.tile_center(me.hacks[th][0]) if me.hacks.has(th) else Vector3.ZERO, 1.0 / 60.0)
	await _frames(3)
	if not me.hacks.is_empty() or not str(ctl.hit_words._rows).contains("PROBE TORN OFF"):
		return "torn off, and the plate says %s" % ctl.hit_words._rows
	_snap("torn_off", size)
	return ""


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
