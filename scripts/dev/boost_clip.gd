extends "res://scripts/dev/systems_test.gd"
## Dev clip (-- --offline --spectate --boost-clip, with --write-movie): a
## Lancer flies, boosts (plumes stretch, boosters light), lets go, then a
## Wasp hooks it and the boost is refused with the reason on screen.

var _cam: Camera3D
var _label: Label
var _ship: Node
var _hooker: Node


func _ready() -> void:
	Net.settings.bots = Net.BOTS_DUMMIES
	if "--boost-report" in OS.get_cmdline_user_args():
		await _frames(3)
		await _clear()
		for n in DesignLib.names():
			var d := DesignLib.get_design(n)
			if d.get("category", "") == "Test":
				continue
			var sh := _spawn(0, n, Vector3(0, 400, 0), 0.0)
			await _frames(2)
			var f0: float = sh.thrust_by_dir().get(Vector3i(0, 0, -1), 0.0)
			sh.boosting = true
			var f1: float = sh.thrust_by_dir().get(Vector3i(0, 0, -1), 0.0)
			print("BOOSTREP %-12s cells %4d  fwd %6.0f  boosted %6.0f  per-cell %.2f" % [n, sh.total_cells, f0, f1, f1 / maxf(1.0, sh.total_cells)])
			await _clear()
		get_tree().quit(0)
		return
	_cam = Camera3D.new()
	_cam.far = 20000.0
	get_tree().root.add_child(_cam)
	var layer := CanvasLayer.new()
	layer.layer = 100
	_label = Label.new()
	_label.position = Vector2(40, 130)
	_label.add_theme_font_size_override("font_size", 30)
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.add_theme_constant_override("outline_size", 8)
	layer.add_child(_label)
	get_tree().root.add_child(layer)
	await _frames(3)
	await _clear()
	if _mode() == "flee":
		await _flee_clip()
		return
	_ship = _spawn(0, "Lancer", Vector3(0, 400, 0), 0.0)
	_spawn(1, "Ranger", Vector3(60, 400, -900), PI)
	_occupy(_ship, "helm")
	arena.set_meta("snd_mine", _ship.ship_id)   # sounds as if it were your own ship (spectating)
	await _frames(3)
	if _mode() == "sound":
		# Sound check: burst, boosters resting (cooling ticks fade), ready relight, burst again.
		# Level references (vision): one volley of this ship's own guns, as the
		# arena plays them (Sfx.weapon, +2 dB for your own), and one part loss.
		await _phase("plain thrust", {"move": Vector3(0, 0, -1)}, 1.0)
		for i in _ship.types.size():
			if Defs.MODULES[_ship.types[i]].has("weapon"):
				Sfx.weapon(_ship.types[i], _ship.to_global(_ship.cell_pos(i)), 2.0)
		print("SOUNDMARK volley %.2f" % (Time.get_ticks_msec() / 1000.0))
		await _phase("own volley (level reference)", {"move": Vector3(0, 0, -1)}, 2.5)
		await _phase("SHIFT: BOOST", {"move": Vector3(0, 0, -1), "boost": true}, 4.0)
		await _phase("boosters resting", {"move": Vector3(0, 0, -1)}, 11.5)
		await _phase("SHIFT: BOOST again", {"move": Vector3(0, 0, -1), "boost": true}, 3.5)
		Sfx.part_break("armor", _ship.to_global(_ship.cell_pos(0)))
		await _phase("part loss (level reference)", {"move": Vector3(0, 0, -1)}, 2.5)
		print("BOOST CLIP DONE")
		get_tree().quit(0)
		return
	if _mode() == "looks":
		await _looks()
		return
	if _mode() == "today":
		await _today()
		return
	if _mode() == "far-hits":
		await _far_hits_guard()
		return
	if _mode() == "wave1":
		await _wave1_clip()
		return
	if _mode() in ["strange_beside", "strange_end"]:
		await _strange_beside(_mode() == "strange_end")
		return
	if _mode() == "strange_look":
		await _strange_look()
		return
	if _mode() == "strange":
		await _strange_clip()
		return
	if _mode() == "hits":
		await _hits_clip()
		return
	if _mode() == "parts":
		await _parts_clip()
		return
	if _mode() == "wind":
		await _wind_clip()
		return
	if _mode() == "wave2":
		await _wave2_clip()
		return
	if _mode() == "ram":
		await _ram_clip()
		return
	if _mode() == "breaks":
		await _breaks_clip()
		return
	if _mode() == "pry":
		await _pry_clip()
		return
	if _mode() == "hands":
		await _hands_clip()
		return
	if _mode() in ["take", "wreck"]:
		await _take_clip()
		return
	if _mode() == "wake":
		await _wake_clip()
		return
	if _mode() == "rocks":
		await _rocks_clip()
		return
	if _mode() == "board":
		await _board_clip()
		return
	if _mode() == "grab":
		await _grab_clip()
		return
	await _phase("Lancer: plain thrust", {"move": Vector3(0, 0, -1)}, 3.0)
	await _phase("SHIFT held: BOOST", {"move": Vector3(0, 0, -1), "boost": true}, 4.0)
	await _phase("Shift let go: boosters rest", {"move": Vector3(0, 0, -1)}, 2.0)
	_hooker = _spawn(1, "Wasp", _ship.global_position + _ship.global_basis.z * 70.0 + Vector3(8, 0, 0), 0.0)
	await _frames(3)
	# Bite the hull part nearest the hooker, as a harpoon shot would.
	var bite := 0
	var best := INF
	for i in _ship.types.size():
		if Defs.family(_ship.types[i]) == "hull":
			var dd: float = (_ship.global_transform * _ship.cell_pos(i)).distance_to(_hooker.global_position)
			if dd < best:
				best = dd
				bite = i
	ShipSystems.hook_latch(_hooker, "", _ship, bite, arena)
	await _phase("", {"move": Vector3(0, 0, -1), "boost": true}, 12.0)
	print("BOOST CLIP DONE")
	get_tree().quit(0)


func _phase(text: String, helm: Dictionary, secs: float) -> void:
	var n := int(secs * Engine.physics_ticks_per_second)
	for k in n:
		_ship.inputs["helm"] = helm
		var held := ShipSystems.held_by(_ship, arena)
		var strain: float = _hooker.hook_strain if _hooker and is_instance_valid(_hooker) else 0.0
		if text != "":
			_label.text = text + "   (%d m/s)" % int(_ship.velocity.length())
		elif held != "":
			_label.text = "SHIFT held against the hook: straining %d%%" % int(strain * 100.0)
		else:
			_label.text = "Boost tore the hook out (bitten part and launcher hurt)   (%d m/s)" % int(_ship.velocity.length())
		_label.text += "\n" + ShipSystems.shift_line(_ship, arena)
		if _mode().begins_with("enemy"):
			_label.text = ""   # the enemy's view must read without text
		await _frames(1)


## --boost-clip=chase (default) | enemy70 | enemy200 | flee | sound | grab | board | rocks | wave1 | breaks | ram | wave2 | wind | parts | far-hits | take | wreck | hands | wake | pry
static func _mode() -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--boost-clip="):
			return a.trim_prefix("--boost-clip=")
	return "chase"


## Sound check: a boarding, through the real boarding code. You are at the helm
## of the boarded Lancer, (on foot where the boarders come in, at the far end of
## the longest preset, or aboard the attackers). Volleys in between are the level reference.
func _board_clip() -> void:
	await _clear()
	var mark := func(what: String) -> void:
		print("BOARDCLIP frame %d %s" % [Engine.get_frames_drawn(), what])
	var bd := DesignLib.normalize(load("res://scripts/dev/weapons_test.gd").W_DESIGNS["Wall"])
	var front := []
	for c in bd.cells:
		if c[0] == "hull" and c[3] == 0:
			front.append(c)
	front[0][0] = "teleporter"
	front[1][0] = "dock_spike"
	front[1][5] = "front"
	for part in ["beside", "helm", "far", "attacker"]:
		await _clear()
		_ship = _spawn(1, "Lighthouse" if part == "far" else "Lancer", Vector3(0, 400, -45 if part != "far" else -85), 0.0)
		var bid: int = arena._next_ship_id
		arena._next_ship_id += 1
		arena._spawner.spawn({"id": bid, "team": 0, "design": "BoardTest", "design_data": bd, "slot": 0, "pos": Vector3(0, 400, 0), "yaw": 0.0})
		_hooker = arena.ships[bid]
		await _frames(5)
		_hooker.target_id = _ship.ship_id
		var peer := 990
		var ready := func(tile: Vector3i) -> void:
			arena.crew[peer] = {"team": 0, "ship": 0, "seat": "", "walk": bid, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0}
			arena.avatar_pos[peer] = [bid, Interior.tile_center(tile), 0.0]
			_ship.shield_hp = 0.0
		var tp: int = _hooker.types.find("teleporter")
		var spk: int = _hooker.types.find("dock_spike")
		var helm: int = maxi(0, _ship.seat_of.find("helm"))
		arena.set_meta("snd_mine", bid if part == "attacker" else _ship.ship_id)
		var far_cell := func(spot: Vector3) -> Vector3:   # the tile furthest from where they come in
			var best := spot
			for i in _ship.types.size():
				if _ship.cell_pos(i).distance_to(spot) > best.distance_to(spot):
					best = _ship.cell_pos(i)
			print("BOARDCLIP far listener %.0f m away" % best.distance_to(spot))
			return best
		var ear := func(spot: Vector3) -> void:
			arena.set_meta("snd_ear", _ship.cell_pos(helm) if part == "helm" else (spot if part == "beside" else (far_cell.call(spot) if part == "far" else _hooker.cell_pos(tp))))
		var volley := func() -> void:
			mark.call("%s: volley" % part)
			for i in _ship.types.size():
				if Defs.MODULES[_ship.types[i]].has("weapon"):
					Sfx.weapon(_ship.types[i], _ship.to_global(_ship.cell_pos(i)), 2.0)
		var words := {"helm": "you are at the helm", "beside": "you stand where they come in", "far": "you are at the far end of the longest ship (Lighthouse)", "attacker": "you are aboard the attacker"}
		await _phase(words[part], {}, 1.0)
		volley.call()
		await _phase(words[part], {}, 1.5)
		ready.call(_hooker.cells[tp])
		_hooker.store[tp] = _hooker.store_max[tp]
		ear.call(Interior.tile_center(Boarding._target_tile(_ship, _hooker.target_module)))
		mark.call("%s: teleporter" % part)
		arena.use_boarding_as(peer)
		await _phase("TELEPORTER: %s" % words[part], {}, 2.5)
		ready.call(_hooker.cells[tp])
		var p := {"pos": _ship.global_position + _ship.global_basis.z * _ship.radius, "team": 0, "sys": -1}
		ear.call(Interior.tile_center(Interior.edge_tile(_ship, Vector3(0, 0, 1))))
		mark.call("%s: pod off" % part)
		arena._pod_visual.rpc(peer, _hooker.global_position, 0, true, -1)
		arena.board_heard.rpc("pod_launch", bid, _hooker.cell_pos(tp), 0, 0.0)
		await _phase("POD: %s" % words[part], {}, 1.5)
		mark.call("%s: pod lands" % part)
		arena._land_pod(peer, p, _ship)
		await _phase("POD LANDS: %s" % words[part], {}, 2.5)
		volley.call()
		await _phase(words[part], {}, 1.0)
		ready.call(_hooker.cells[spk])
		ear.call(_ship.cell_pos(0) if part != "beside" and part != "far" else _ship.cell_pos(0))
		mark.call("%s: spike" % part)
		arena.use_boarding_as(peer)
		await _phase("DOCKING SPIKE: %s" % words[part], {}, 2.5)
		arena.docks.clear()
		# A hatch forced for 4 s, then given up: the sound must stop at once.
		arena.crew[peer].walk = 0
		var at: Vector3 = _ship.global_position + _ship.global_basis.x * (_ship.radius * 0.6)
		ear.call(_ship.global_transform.affine_inverse() * at)
		mark.call("%s: forcing a hatch" % part)
		for k in 240:
			arena._eva_view = {peer: [at, 0, 60.0, k / 600.0, -1]}
			await _phase("FORCING A HATCH: %s" % words[part], {}, 1.0 / 60.0)
		arena._eva_view = {}
		mark.call("%s: forcing stopped" % part)
		await _phase("stopped: %s" % words[part], {}, 1.0)
		arena.board_heard("eva_out", bid if part == "attacker" else _ship.ship_id, arena.get_meta("snd_ear"), 0, 0.0)
		mark.call("%s: spacewalk out, in" % part)
		await _phase("SPACEWALK OUT: %s" % words[part], {}, 1.8)
		arena.board_heard("eva_in", bid if part == "attacker" else _ship.ship_id, arena.get_meta("snd_ear"), 0, 0.0)
		await _phase("AND BACK IN: %s" % words[part], {}, 1.8)
	print("BOOST CLIP DONE")
	get_tree().quit(0)


## Stills (art): each weapon of the first wave in flight, at the hit and while
## it works, on a real ship through the real hit rules. --looks-out=DIR
## [--looks-dist=70,300] [--looks-weapons=ion,emp,...] [--looks-shield] [--looks-sheet]
func _looks() -> void:
	var out := "/tmp/looks"
	var dists := [70.0]
	var weapons := ["ion", "emp", "stunner", "firebomb", "breachbomb", "ward"]
	var shield := "--looks-shield" in OS.get_cmdline_user_args()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--looks-out="):
			out = a.trim_prefix("--looks-out=")
		elif a.begins_with("--looks-dist="):
			dists = Array(a.trim_prefix("--looks-dist=").split(",")).map(func(d): return float(d))
		elif a.begins_with("--looks-weapons="):
			weapons = Array(a.trim_prefix("--looks-weapons=").split(","))
	DirAccess.make_dir_recursive_absolute(out)
	while LoadingScreen.active != null:
		await get_tree().process_frame
	await _clear()
	var bd := DesignLib.normalize(DesignLib.get_design("Redoubt" if shield else "Ranger"))
	for c in bd.cells:
		if c[0] == "hull":
			c[0] = "ward"
			break
	var tid: int = arena._next_ship_id
	arena._next_ship_id += 1
	arena._spawner.spawn({"id": tid, "team": 0 if "--looks-blue" in OS.get_cmdline_user_args() else 1, "design": "LookTest", "design_data": bd, "slot": 0, "pos": Vector3(0, 400, 0), "yaw": 0.0})
	_ship = arena.ships[tid]
	var blue := "--looks-blue" in OS.get_cmdline_user_args()
	_hooker = _spawn(1 if blue else 0, "Lancer", Vector3(0, 400, 400), 0.0)
	var ward: int = _ship.types.find("ward")
	for i in _ship.types.size():   # its point defence would stop them all
		if Defs.family(_ship.types[i]) == "pd":
			_ship.hp[i] = 0.0
	_ship.team = 0 if blue else 1
	await _frames(5)
	_label.text = ""
	var aim := maxi(0, _ship.seat_of.find("helm"))
	for i in _ship.types.size():
		if Defs.family(_ship.types[i]) in ["laser", "cannon"]:
			aim = i
	for d: float in dists:
		_look_from = Vector3(0.75, 0.45, 0.75).normalized() * d
		if "--looks-sheet" in OS.get_cmdline_user_args():   # for a learn sheet: no HUD, close on the hit
			_look_to = _ship.cell_pos(aim) * 0.85
			for n in get_tree().root.find_children("*", "CanvasLayer", true, false):
				n.visible = false
			Clarity.trails = false   # no hit pins
		for w: String in weapons:
			for i in _ship.ion_t.size():
				_ship.ion_t[i] = 0.0
			for a in _ship.shield_arc_hp.size():
				_ship.shield_arc_hp[a] = _ship.shield_arc_hp[a] if shield else 0.0
				_ship._arc_delay[a] = 0.0 if shield else 60.0
			_ship.fires = {}
			_ship.breaches = {}
			for i in _ship.types.size():
				if Defs.family(_ship.types[i]) != "pd":
					_ship.hp[i] = _ship.max_hp[i]
			_ship._repaint_all()
			if w == "burning":
				await _look_burning("%s/burning_%03d" % [out, int(d)])
				continue
			if w == "states":
				await _look_states("%s/states_%03d" % [out, int(d)])
				continue
			if w == "touch":
				await _look_touch("%s/touch_%03d" % [out, int(d)], d)
				continue
			if w == "tractor":
				await _look_tractor("%s/tractor_%03d" % [out, int(d)])
				continue
			if w == "beams":
				await _look_beams(d)
				continue
			if w in ["halberd", "halberd2", "array"]:
				await _look_cut(w, "%s/%s_%03d" % [out, w, int(d)], blue)
				continue
			_ship.cooldown[ward] = 0.0 if w == "ward" else 99.0
			var weapon: String = "firebomb" if w == "ward" else w
			var to: Vector3 = _ship.to_global(_ship.cell_pos(aim))
			var from: Vector3 = to + Vector3(0.9, 0.5, 0.35).normalized() * 45.0
			var speed := float(Defs.WEAPONS[weapon].speed)
			if w.begins_with("probe"):   # seen from higher up, told to take the reactor, deep inside
				_hooker.target_id = _ship.ship_id
				_hooker.target_module = _ship.types.find("reactor")
				_look_from = Vector3(0.45, 0.85, 0.5).normalized() * d
			arena.fire(_hooker, weapon, from, (to - from).normalized() * speed, "")
			await _secs(22.0 / speed)
			await _snap("%s/%s_%03d_1flight" % [out, w, int(d)])
			for f in 600:   # until it lands (rockets start slowly)
				if arena._projectiles.is_empty():
					break
				await _frames(1)
			for k in 4:
				await _frames(3)
				await _snap("%s/%s_%03d_2hit%d" % [out, w, int(d), k])
			await _secs(1.5)
			await _snap("%s/%s_%03d_3works" % [out, w, int(d)])
			if not _ship.hacks.is_empty():   # a probe sits there: waiting, being pulled at, torn off
				await _secs(Defs.HACK_ON_TIME)
				await _snap("%s/%s_%03d_4waits" % [out, w, int(d)])
				for step in [0.5, 0.9]:
					for h in _ship.hacks:
						_ship.hacks[h][1] = step
					await _secs(0.5)
				await _snap("%s/%s_%03d_5pulled" % [out, w, int(d)])
				_ship.hacks = {}
				await _secs(0.6)
				await _snap("%s/%s_%03d_6torn" % [out, w, int(d)])
	print("BOOST CLIP DONE")
	get_tree().quit(0)


## A suicide bomber: its stripes, the spike's hot edges on the way in, the ram,
## the armed lamps, three charges going off.
func _look_touch(path: String, d: float) -> void:
	_look_from = Vector3(0.75, 0.6, 0.35).normalized() * d
	_look_at = Vector3(0, 0, 14)
	var s: Node = _spawn(0, "Bomber", _ship.global_position + Vector3(0, 0, 60), 0.0)
	_look_at = Vector3(0, 0, 60)
	await _frames(5)
	await _snap(path + "_0still")
	_look_at = Vector3(0, 0, 26)
	for id in arena.ships:
		arena.ships[id].inputs = {}
	s.velocity = Vector3(0, 0, -28)
	await _secs(0.7)
	await _snap(path + "_1fast")
	var hp0: float = Array(_ship.hp).reduce(func(a, b): return a + b, 0.0)
	for f in 240:
		s.velocity.z = minf(s.velocity.z, -26.0)
		await _frames(1)
		if Array(_ship.hp).reduce(func(a, b): return a + b, 0.0) < hp0:
			break
	var touching: Vector3 = s.global_position - _ship.global_position
	for k in 3:
		await _secs(0.08)
		await _snap("%s_2ram%d" % [path, k])
	s.velocity = Vector3.ZERO
	await _secs(1.5)
	# Back against the enemy: that is where a bomber blows itself up.
	# The seat's own (empty) keys are written every step: hold K just before the picture is drawn.
	var held := [0.1]
	var arm := func() -> void:
		s.global_position = _ship.global_position + touching + Vector3(0, 0, 0.6)
		s.velocity = Vector3.ZERO
		s.arming = held[0]
		TouchFx.tend(s, arena)
	RenderingServer.frame_pre_draw.connect(arm)
	await _frames(4)
	for h: float in [0.1, 0.5, 1.0]:
		held[0] = h
		await _frames(4)
		await _snap("%s_3armed_%03d" % [path, int(h * 100)])
	RenderingServer.frame_pre_draw.disconnect(arm)
	s.inputs["helm"] = {"arming": 0.0, "detonate": s._det_seen + 1}
	for k in 6:
		await _secs([0.03, 0.08, 0.15, 0.25, 0.3, 1.5][k])
		await _snap("%s_4blast%d" % [path, k])
	_look_at = Vector3.ZERO


## A blade that sweeps beside a column that stays, on two ships at that distance:
## record it with --write-movie. The Halberd fires every 3 s, the array for 8 s.
func _look_beams(d: float) -> void:
	_look_from = Vector3(0.0, 0.7, 0.7).normalized() * d
	_look_at = Vector3(20, 0, 0)
	var two: Node = _spawn(1, "Ranger", _ship.global_position + Vector3(95, 0, 0), 0.0)
	var guns := []
	for k in 2:
		var on: Node = [_ship, two][k]
		for a in on.shield_arc_hp.size():
			on.shield_arc_hp[a] = 0.0
			on._arc_delay[a] = 60.0
		var s: Node = _spawn(0, ["Halberdier", "Prism"][k], on.global_position + Vector3(-55, 8, 0), 0.0)
		s.look_at(on.global_position)
		var i: int = s.types.find(["halberd", "aperture"][k])
		s.seat_of[i] = "helm"
		guns.append([s, i])
	await _secs(1.0)
	guns[1][0].array_mod = guns[1][1]
	guns[1][0].array_on = true
	for k in 3:
		var h: Node = guns[0][0]
		ShipSystems._fire_halberd(h, guns[0][1], -h.global_basis.z, Defs.WEAPONS.halberd, arena)
		await _secs(3.0)
	guns[1][0].array_on = false
	await _secs(2.0)


## Our beam array burns the ship whose tractor holds us: from the side and as
## the gunner sees it, pulling, then pushing.
func _look_tractor(path: String) -> void:
	var s: Node = _spawn(0, "Prism", _ship.global_position + Vector3(-20, 6, 80), 0.0)
	s.look_at(_ship.global_position)
	await _secs(0.5)
	var i: int = s.types.find("aperture")
	s.seat_of[i] = "helm"
	var from: int = _ship.types.find("reactor")
	var hold := func() -> void:
		_ship.tractor_on = "ship:%d" % s.ship_id
		_ship.tractor_mod = from
		_ship.tractor_time = 5.0
	get_tree().physics_frame.connect(hold)
	var d := _look_from.length()
	var gap: Vector3 = s.global_position - _ship.global_position
	for step in ["0alone", "1both", "2push", "3pushalone"]:
		_ship.inputs[_ship.seat_of[from]] = {"tractor": 1.0 if step.contains("push") else -1.0}
		s.array_mod = i
		s.array_on = step in ["1both", "2push"]
		for view in ["side", "seat"]:
			var eye: Vector3 = s.to_global(s.cell_pos(i) + Vector3(1.5, 3.5, 4.0))
			_look_at = gap * 0.5 if view == "side" else Vector3.ZERO
			_look_from = Vector3(0.8, 0.5, 0.2).normalized() * d if view == "side" else eye - _ship.global_position
			await _secs(0.5)
			await _snap("%s_%s_%s" % [path, step, view])
	get_tree().physics_frame.disconnect(hold)
	_ship.tractor_on = ""


## The hidden weapons that cut: a Halberd or a beam array on a real ship at that
## distance fires at ours. --looks-weapons=halberd,array
func _look_cut(w: String, path: String, blue: bool) -> void:
	var s: Node = _spawn(1 if blue else 0, "Halberdier" if w.begins_with("halberd") else "Prism", Vector3(0, 400, 0), 0.0)
	var dir := Vector3(0.9, 0.5, 0.35).normalized()
	if "--looks-shield" in OS.get_cmdline_user_args():
		dir = _ship.global_basis * _ship.arc_dir(0)   # into the shield: one layer, or two for halberd2
		dir = (dir + Vector3.UP * 0.35).normalized()
		for k in _ship.shield_arc_hp.size():
			_ship.shield_arc_hp[k] = Defs.SHIELD_LAYER * (1.9 if w != "halberd" else 0.8)
	w = w.trim_suffix("2")
	s.global_position = _ship.global_position + dir * 45.0
	s.look_at(_ship.global_position)
	await _frames(5)
	var i: int = s.types.find("halberd" if w == "halberd" else "aperture")
	s.seat_of[i] = "helm"   # aims where the ship points
	s.cooldown[i] = Defs.WEAPONS[w].charge * 0.5
	_look_at = dir * 20.0
	_look_from = (dir.cross(Vector3.UP).normalized() * -0.8 + Vector3.UP * 0.6 + dir * 0.1).normalized() * _look_from.length()
	await _frames(3)
	await _snap(path + "_0charging")
	if w == "halberd":
		ShipSystems._fire_halberd(s, i, -dir, Defs.WEAPONS.halberd, arena)
		for k in 4:
			await _secs(0.14)
			await _snap("%s_1sweep%d" % [path, k])
		for k in 3:
			await _secs([0.3, 0.8, 2.6][k])
			await _snap("%s_2cut%d" % [path, k])
	else:
		s.array_mod = i
		s.array_on = true
		for k in 5:
			await _secs([0.1, 0.5, 1.5, 3.0, 3.5][k])
			await _snap("%s_1burn%d" % [path, k])
		if "--looks-sheet" in OS.get_cmdline_user_args():   # close on the array: glowing, then blown up
			_look_at = s.global_position - _ship.to_global(_look_to) - s.global_basis.z * 5.0
			_look_from = (s.global_basis.x * 0.8 + s.global_basis.y * 0.7 - s.global_basis.z * 0.5).normalized() * 17.0
			s.array_heat = 90.0
			await _secs(0.4)
			await _snap(path + "_3hot")
			ShipSystems.array_explode(s, i, arena)
			for k in 4:
				await _secs(0.12)
				await _snap("%s_4blown%d" % [path, k])
		s.array_on = false
		await _secs(2.0)
		await _snap(path + "_2after")
		for h in [2.0, 17.0, 42.0, 57.0, 77.0, 97.0]:   # the glow beside the number the gunner reads
			s.array_heat = h
			_label.text = "heat %d%%" % h
			await _secs(0.05)
			await _snap("%s_3heat%02d" % [path, h])
		_label.text = ""
	arena.ships.erase(s.ship_id)
	s.queue_free()
	await _frames(2)
	_look_at = Vector3.ZERO


## Fires and breaches from any cause, seen from outside: a few of each in rooms
## all over the ship, then the same ship a while later with the air gone.
func _look_burning(path: String) -> void:
	var rooms: Array = Interior.tiles(_ship).keys()
	rooms = rooms.filter(func(t): return Interior.walkable(_ship, t))
	await _snap(path + "_0before")
	Hazards._set_fire(_ship, rooms[0], 1.0)
	await _secs(1.5)
	await _snap(path + "_1one_fire")
	for k in 3:
		Hazards._set_fire(_ship, rooms[(k + 1) * rooms.size() / 4], 1.0)
	_ship.breaches = {rooms[rooms.size() / 2 + 1]: 0.0, rooms[rooms.size() - 1]: 0.0}
	await _secs(1.5)
	await _snap(path + "_2many")
	_ship.fires = {}
	for t in _ship.breaches:
		_ship.air[t] = 0.0
	await _secs(1.5)
	await _snap(path + "_3air_gone")


## The three dark parts side by side, nearest first: no control (or power),
## switched off by an EMP, broken. They must never be mixed up.
func _look_states(path: String) -> void:
	var row := []
	for i in _ship.types.size():
		if Defs.family(_ship.types[i]) == "thruster":
			row.append(i)
	row.sort_custom(func(a, b): return _ship.cells[a].x + _ship.cells[a].z > _ship.cells[b].x + _ship.cells[b].z)
	print("states: parts ", row.map(func(i): return _ship.cells[i]))
	ShipSystems.ion(_ship, row[1], 6.0)
	_ship.set_module_hp(row[2], 0.0)
	for shot in ["_0now", "_1later"]:
		await _secs(2.0)
		await get_tree().process_frame
		_ship.online[row[0]] = 0
		_ship._paint(row[0])
		await _snap(path + shot)


var _look_from := Vector3.ZERO
var _look_at := Vector3.ZERO   # off its middle, in the world
var _look_to := Vector3.ZERO   # a spot of the ship, in its own frame


func _secs(t: float) -> void:
	await _frames(maxi(1, int(t * Engine.physics_ticks_per_second)))


func _snap(path: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path + ".png")
	print("LOOK %s: %d draw calls" % [path.get_file(), RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)])


var _eye := [Vector3(0, 500, 0), Vector3.ZERO, 45.0]   # camera, looks at, opening (mode today)

## What a person sees of each weapon in a fight, for judging: it leaves the gun
## (40 m beside it), flies and hits at the distance people fight at (from behind the
## shooter's helm, the target 200 m away), hits a sound part and breaks one (60 m).
## --boost-clip=today --today-out=DIR [--today-weapons=laser,cannon,...] [--today-gap=200]
func _today() -> void:
	var out := "/tmp/today"
	var gap := 200.0
	var weapons := ["laser_lite", "laser", "laser_m", "laser_l", "cannon_lite", "cannon", "cannon_m", "cannon_l", "rocket_lite", "rocket", "rocket_m", "rocket_l", "ion", "emp", "firebomb", "breachbomb"]
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--today-out="):
			out = a.trim_prefix("--today-out=")
		elif a.begins_with("--today-gap="):
			gap = float(a.trim_prefix("--today-gap="))
		elif a.begins_with("--today-weapons="):
			weapons = Array(a.trim_prefix("--today-weapons=").split(","))
	var kinds := []   # --today-parts=shells,engine,...: what each kind of part does when it breaks
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--today-parts="):
			kinds = Array(a.trim_prefix("--today-parts=").split(","))
			weapons = []
	DirAccess.make_dir_recursive_absolute(out)
	while LoadingScreen.active != null:
		await get_tree().process_frame
	_label.text = ""
	for n in get_tree().root.find_children("*", "CanvasLayer", true, false):
		n.visible = false
	for w: String in weapons:
		if w == "death":   # the measure: the death of a ship G praised
			for look: String in ["helm", "near"]:
				await _clear()
				_ship = _spawn(1, "Ranger", Vector3(0, 400, 0), 0.6)
				_hooker = _spawn(0, "Ranger", Vector3(0, 400, gap), 0.0)
				_eye = [_hooker.global_position + Vector3(3, 11, 30), _ship.global_position, 60.0] if look == "helm" else [_ship.global_position + Vector3(44, 30, 60), _ship.global_position, 50.0]
				await _frames(8)
				arena._ship_death_fx(_ship.ship_id, _ship.global_position, _ship.radius)
				var on: float = Defs.game_time()
				for k in 6:
					while Defs.game_time() - on < [0.6, 1.6, 2.6, 3.4, 4.2, 6.0][k]:
						await _frames(1)
					await _snap("%s/death_%s_%d" % [out, look, k])
			continue
		for look: String in ["gun", "helm", "near", "break"]:
			await _clear()
			_ship = _spawn(1, "Vanguard", Vector3(0, 400, 0), 0.6)
			_hooker = _spawn(0, "Ranger", Vector3(0, 400, gap), 0.0)
			for s: Node in [_ship, _hooker]:
				for i in s.types.size():
					if Defs.family(s.types[i]) == "pd":
						s.hp[i] = 0.0
			for a in _ship.shield_arc_hp.size():
				_ship.shield_arc_hp[a] = 0.0
				_ship._arc_delay[a] = 90.0
			await _frames(5)
			var aim := -1   # the part nearest to the shooter
			for i in _ship.types.size():
				if _ship.hp[i] > 0.0 and _ship.types[i] != "hull" and (aim < 0 or _ship.to_global(_ship.cell_pos(i)).z > _ship.to_global(_ship.cell_pos(aim)).z):
					aim = i
			if look == "break":
				_ship.hp[aim] = 1.0
			var to: Vector3 = _ship.to_global(_ship.cell_pos(aim))
			var from: Vector3 = _hooker.global_position + (to - _hooker.global_position).normalized() * (_hooker.radius + 1.0)
			var dir := (to - from).normalized()
			if look == "gun":
				_eye = [from + Vector3(30, 14, 16), from + dir * 12.0, 50.0]
			elif look == "helm":
				_eye = [_hooker.global_position + Vector3(3, 11, 30), to, 60.0]
			else:
				_eye = [to + Vector3(22, 15, 30), to, 50.0]
			await _frames(3)
			var d: Dictionary = Defs.WEAPONS[w]
			var n := int(d.get("burst", 1))
			var t0 := Engine.get_physics_frames()
			var shot := 0
			var hit := -1
			var snaps := {"gun": [1, 4, 9, 18], "helm": [6], "near": [], "break": []}[look] as Array
			var after := [1, 6, 14, 30, 90]
			if look == "gun":
				after = []
			var k := 0
			for f in 900:
				var now := Engine.get_physics_frames() - t0
				while shot < n and now >= shot * float(d.get("burst_gap", 0.0)) * 60.0:
					arena.fire(_hooker, w, from, dir * float(d.speed), "")
					shot += 1
				if hit < 0 and shot > 0 and arena._projectiles.size() < shot:
					hit = now
				if not snaps.is_empty() and now >= snaps[0]:
					await _snap("%s/%s_%s_%d" % [out, w, look, k])
					snaps.pop_front()
					k += 1
				elif hit >= 0 and not after.is_empty() and now - hit >= after[0]:
					await _snap("%s/%s_%s_%d" % [out, w, look, k])
					after.pop_front()
					k += 1
				elif snaps.is_empty() and after.is_empty():
					break
				await _frames(1)
	for fam: String in kinds:   # one part of each kind, broken by a light laser
		for far: bool in [false, true]:
			await _clear()
			_ship = _spawn(1, "Vanguard", Vector3(0, 400, 0), 0.6)
			for a in _ship.shield_arc_hp.size():
				_ship.shield_arc_hp[a] = 0.0
				_ship._arc_delay[a] = 90.0
			await _frames(5)
			var from := Vector3(-0.5, 0.55, 0.67).normalized()
			var i := -1
			for q in _ship.types.size():
				if PartBurst.kind(_ship.types[q]) == fam and _ship.hp[q] > 0.0 and (i < 0 or (_ship.global_basis * _ship.cell_pos(q)).dot(from) > (_ship.global_basis * _ship.cell_pos(i)).dot(from)):
					i = q
			if i < 0:
				print("TODAY no %s on it" % fam)
				break
			var to: Vector3 = _ship.to_global(_ship.cell_pos(i))
			_eye = [to + from * (200.0 if far else 34.0), to, 60.0 if far else 50.0]
			await _frames(4)
			_ship.set_module_hp(i, 0.0)
			var t0 := Engine.get_physics_frames()
			for k in 6:
				while Engine.get_physics_frames() - t0 < [2, 9, 17, 28, 50, 100][k]:
					await _frames(1)
				await _snap("%s/part-%s_%s_%d" % [out, fam, "helm" if far else "near", k])
	print("BOOST CLIP DONE")
	get_tree().quit(0)


## Sound check: ion, EMP, stun EMP, fire and breach bombs and the bomb ward. Real
## shots from a real ship through the game's own hit rules, heard first from the
## far end of the ship they hit, then from the ship that fired.
func _wave1_clip() -> void:
	var mark := func(what: String) -> void:
		print("BOARDCLIP frame %d %s" % [Engine.get_frames_drawn(), what])
	for part in ["hit", "shooter"]:
		await _clear()
		var bd := DesignLib.normalize(DesignLib.get_design("Siege Barge"))
		for c in bd.cells:
			if c[0] == "hull":
				c[0] = "ward"
				break
		var tid: int = arena._next_ship_id
		arena._next_ship_id += 1
		arena._spawner.spawn({"id": tid, "team": 1, "design": "WardTest", "design_data": bd, "slot": 0, "pos": Vector3(0, 400, -80), "yaw": 0.0})
		_ship = arena.ships[tid]
		var ward: int = _ship.types.find("ward")
		for i in _ship.types.size():   # its point defence would stop them all
			if Defs.family(_ship.types[i]) == "pd":
				_ship.hp[i] = 0.0
		_hooker = _spawn(0, "Lancer", Vector3(0, 400, 80), 0.0)
		await _frames(5)
		arena.set_meta("snd_mine", _ship.ship_id if part == "hit" else _hooker.ship_id)
		var ear := Vector3.ZERO
		for i in _ship.types.size():   # the shots come from +z: listen from the tile furthest from there
			if _ship.cell_pos(i).z < ear.z:
				ear = _ship.cell_pos(i)
		arena.set_meta("snd_ear", ear)
		var words := "you are in the ship that is hit, far end" if part == "hit" else "you fired it"
		mark.call("%s: volley" % part)
		var own: Node = _ship if part == "hit" else _hooker
		for i in own.types.size():
			if Defs.MODULES[own.types[i]].has("weapon"):
				Sfx.weapon(own.types[i], own.to_global(own.cell_pos(i)), 2.0)
		await _phase("volley (level reference)", {}, 1.5)
		var only := Array(OS.get_cmdline_user_args()).filter(func(a): return a.begins_with("--wave1-only="))
		for w in ["ion", "emp", "stunner", "firebomb", "breachbomb", "ward"]:
			if only and not w in only[0].get_slice("=", 1).split(","):
				continue
			_ship.shield_hp = 0.0
			for a in _ship.shield_arc_hp.size():
				_ship.shield_arc_hp[a] = 0.0
				_ship._arc_delay[a] = 30.0
			var aim: int = maxi(0, _ship.seat_of.find("helm"))
			_ship.cooldown[ward] = 0.0 if w == "ward" else 99.0   # only the last shot meets a charged ward
			var weapon: String = "firebomb" if w == "ward" else w
			mark.call("%s: %s fired" % [part, w])
			var from: Vector3 = _hooker.global_position - _hooker.global_basis.z * (_hooker.radius + 4.0)
			var to: Vector3 = _ship.to_global(_ship.cell_pos(aim))
			for k in int(Defs.WEAPONS[weapon].get("burst", 1)):
				arena.fire(_hooker, weapon, from, (to - from).normalized() * float(Defs.WEAPONS[weapon].speed), "")
				await _phase("%s: %s" % [w.to_upper(), words], {}, 0.2)
			await _phase("%s: %s" % [w.to_upper(), words], {}, 5.0)
			_ship.fires = {}
			_ship.breaches = {}
	print("BOOST CLIP DONE")
	get_tree().quit(0)


## Sound check: oxygen, jump drive and booster blowing up, from the seat (the ship
## bar must say it too), then from outside; last, four big losses at the same moment.
func _parts_clip() -> void:
	var me := multiplayer.get_unique_id()
	var mark := func(what: String) -> void:
		print("BOARDCLIP frame %d %s" % [Engine.get_frames_drawn(), what])
		_label.text = what
	for part in ["seat", "outside"]:
		for fam in ["volley", "o2", "jump", "booster", "thruster", "medbay", "all"]:
			if part == "outside" and fam == "all":
				continue
			if fam != "medbay":
				await _clear()
				_ship = null
				for design in ["Vanguard", "Citadel", "Needle", "Lancer", "Dart", "Mosquito"]:
					_ship = _spawn(1, design, Vector3(0, 400, 0), 0.0)
					await _frames(5)
					if fam in ["volley", "all"] or Array(_ship.types).any(func(t): return Defs.family(t).trim_suffix("_l") == fam):
						break
					await _clear()
				_hooker = _spawn(0, "Lancer", Vector3(0, 400, 90), 0.0)
				await _frames(5)
			if part == "seat":
				arena.crew[me] = {"team": 1, "ship": _ship.ship_id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
			else:
				arena.crew.erase(me)
				arena.set_meta("snd_mine", _hooker.ship_id)
			await _frames(60)
			mark.call("%s: %s" % [part, fam])
			if fam == "volley":
				for i in _ship.types.size():
					if Defs.MODULES[_ship.types[i]].has("weapon"):
						Sfx.weapon(_ship.types[i], _ship.to_global(_ship.cell_pos(i)), 2.0)
				await _frames(120)
				continue
			var hit := []
			for want in (["jump", "medbay", "o2", "helm"] if fam == "all" else [fam]):
				for i in _ship.types.size():
					if Defs.family(_ship.types[i]).trim_suffix("_l") == want or (want == "helm" and Defs.family(_ship.types[i]) in Defs.BRAINS):
						hit.append(i)
						break
			if hit.is_empty():
				print("PARTS CLIP: no ship with a %s" % fam)
			for i in hit:
				_ship._hurt(i, _ship.hp[i] + 1.0, arena)
				arena._impact(_ship.to_global(_ship.cell_pos(i)), arena.IMPACT_HULL, 0, 0, "", _ship.ship_id, i, 40.0, true, "laser")   # what a shot tells every peer
			await _frames(330 if fam == "all" else 180)
	print("BOOST CLIP DONE")
	get_tree().quit(0)


## Sound check: a Halberd winding up and called off, heard by the ship it points at
## and by the one that fires; charges held to the end and defused at 3 s, heard by a
## boarder beside one, at the far end, and by the pilot.
func _wind_clip() -> void:
	var me := multiplayer.get_unique_id()
	var mark := func(what: String) -> void:
		print("BOARDCLIP frame %d %s" % [Engine.get_frames_drawn(), what])
		_label.text = what
	for part in ["target", "shooter"]:
		await _clear()
		_ship = _spawn(1, "Vanguard", Vector3(0, 400, 0), 0.0)
		_hooker = _spawn(0, "Halberdier", Vector3(0, 400, 80), 0.0)
		await _frames(5)
		_hooker.target_id = _ship.ship_id
		var own: Node = _ship if part == "target" else _hooker
		arena.set_meta("snd_mine", own.ship_id)
		arena.set_meta("snd_ear", Vector3.ZERO)
		await _frames(60)
		mark.call(part + ": your own volley (level reference)")
		for i in own.types.size():
			if Defs.MODULES[own.types[i]].has("weapon"):
				Sfx.weapon("laser", own.to_global(own.cell_pos(i)), 2.0)
		await _frames(60)
		var y: int = _hooker.types.find("halberd")
		for take in ["winds up, then the cut", "winds up, called off after 1.8 s"]:
			for i in _ship.types.size():
				_ship.hp[i] = maxf(_ship.hp[i], 900.0)
			mark.call("%s: Halberd %s" % [part, take])
			_hooker._wind_t = {y: Defs.HALBERD_WIND}
			for k in (200 if "cut" in take else 108):
				_hooker.fuel = 100.0
				for g in ["gun1", "gun2", "gun3", "gun4"]:
					_hooker.set("aim_" + g, (_ship.global_position - _hooker.to_global(_hooker.cell_pos(y))).normalized())
				await _frames(1)
				if "cut" in take and _hooker._wind_t.is_empty() and k > 90:
					break
			_hooker._wind_t.clear()
			await _frames(50)
	for part in ["boarder beside a charge", "boarder at the far end", "own crew beside a charge", "pilot"]:
		for take in ["defused after 3 s", "held to the end"]:
			await _clear()
			_hooker = _spawn(0, "Bomber", Vector3(0, 400, 60), 0.0)
			_ship = _hooker
			await _frames(5)
			arena.remove_meta("snd_ear")
			var ch: int = _hooker.types.find("charge")
			var stand: Vector3 = _hooker.cell_pos(ch)
			for t in _hooker.cell_owner:
				var c := Interior.tile_center(t)
				if "far" in part and Interior.can_stand(_hooker, c) and c.distance_to(_hooker.cell_pos(ch)) > stand.distance_to(_hooker.cell_pos(ch)):
					stand = c
			var walk: bool = part != "pilot"
			var was: Dictionary = arena.crew.get(me, {}).duplicate()
			arena.crew[me] = {"team": 1 if "boarder" in part else 0, "ship": 0 if walk else _hooker.ship_id, "seat": "" if walk else "helm", "walk": _hooker.ship_id if walk else 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
			mark.call("%s: %s (%.0f m)" % [part, take, stand.distance_to(_hooker.cell_pos(ch))])
			if walk:
				arena.crew[990] = {"team": 0, "ship": _hooker.ship_id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}   # somebody holds K
			var off: bool = "defused" in take
			for k in 60 * (4 if off else int(Defs.DETONATE_HOLD)):
				var t := k / 60.0
				arena.avatar_pos[me] = [_hooker.ship_id, stand, 0.0]
				_hooker.inputs["helm"] = {"arming": t, "detonate": _hooker._det_seen}
				if off and k == 180:
					ShipSystems.defuse(_hooker, ch, Defs.DEFUSE_TIME, arena)
				await _frames(1)
			_hooker.inputs["helm"] = {"arming": 0.0 if off else Defs.DETONATE_HOLD, "detonate": _hooker._det_seen + int(not off)}
			await _frames(50 if off else 150)   # the ship may blow up with them
			arena.crew.erase(990)
			arena.avatar_pos.erase(me)
			if was.is_empty():
				arena.crew.erase(me)
			else:
				arena.crew[me] = was
	print("BOOST CLIP DONE")
	get_tree().quit(0)


## Sound check: the second wave of hidden weapons through the game's own rules.
## Heard at the far end of the Vanguard they are used on, then by whoever uses them.
func _wave2_clip() -> void:
	var me := multiplayer.get_unique_id()
	for part in ["hit", "user"]:
		var mark := func(what: String) -> void:
			print("BOARDCLIP frame %d %s: %s" % [Engine.get_frames_drawn(), part, what])
			_label.text = "%s\n%s" % [what, "you are in the ship it is used on, far end" if part == "hit" else "you are in the ship that uses it"]
		var pair := func(design: String, gap: float) -> void:
			await _clear()
			_ship = _spawn(1, "Vanguard", Vector3(0, 400, 0), 0.0)
			_hooker = _spawn(0, design, Vector3(0, 400, gap), 0.0)
			await _frames(5)
			_hooker.target_id = _ship.ship_id
			arena.set_meta("snd_mine", _ship.ship_id if part == "hit" else _hooker.ship_id)
			var ear := Vector3.ZERO
			if part == "hit":
				for i in _ship.types.size():
					if _ship.cell_pos(i).z < ear.z:
						ear = _ship.cell_pos(i)
			arena.set_meta("snd_ear", ear)
			for i in _ship.types.size():   # its point defence would stop the probe
				if Defs.family(_ship.types[i]) == "pd":
					_ship.hp[i] = 0.0
		var bare := func() -> void:
			_ship.shield_hp = 0.0
			for a in _ship.shield_arc_hp.size():
				_ship.shield_arc_hp[a] = 0.0
				_ship._arc_delay[a] = 60.0
		await pair.call("Halberdier", 80.0)
		await _frames(90)   # the camera has to get there
		mark.call("own volley (level reference)")
		var own: Node = _ship if part == "hit" else _hooker
		for i in own.types.size():
			if Defs.MODULES[own.types[i]].has("weapon"):
				Sfx.weapon("laser", own.to_global(own.cell_pos(i)), 2.0)
		await _frames(90)
		var y: int = _hooker.types.find("halberd")
		var dir: Vector3 = (_ship.global_position - _hooker.to_global(_hooker.cell_pos(y))).normalized()
		mark.call("halberd stopped by a shield")
		for a in _ship.shield_arc_hp.size():
			_ship.shield_arc_hp[a] = maxf(_ship.shield_arc_hp[a], Defs.SHIELD_LAYER * 3.0)
		_ship.global_rotation.y = PI   # its shield faces the gun
		await _frames(3)
		ShipSystems._fire_halberd(_hooker, y, dir, Defs.WEAPONS.halberd, arena)
		await _frames(120)
		bare.call()
		for i in _ship.types.size():
			if Defs.family(_ship.types[i]) in ["hull", "armor"]:
				_ship.hp[i] = 5.0
		mark.call("halberd cuts, parts break")
		ShipSystems._fire_halberd(_hooker, y, dir, Defs.WEAPONS.halberd, arena)
		await _frames(150)
		await pair.call("Prism", 70.0)
		bare.call()
		for i in _ship.types.size():
			_ship.hp[i] = 9000.0
		mark.call("beam array burns until it overheats")
		var ap: int = _hooker.types.find("aperture")
		_hooker.aim_gun1 = (_ship.global_position - _hooker.to_global(_hooker.cell_pos(ap))).normalized()
		ShipSystems.fire_special(_hooker, ap, _hooker.aim_gun1, arena)
		for k in 1500:
			_hooker.fuel = 100.0
			await _frames(1)
			if not _hooker.array_on:
				break
		await _frames(60)
		mark.call("beam array bursts")
		_hooker._hurt(_hooker.types.find("emitter"), 999.0, arena)
		await _frames(150)
		await pair.call("Hacker", 80.0)
		bare.call()
		mark.call("probe launched, lands, bites")
		var to: Vector3 = _ship.to_global(_ship.cell_pos(_ship.types.find("medbay")))
		var from: Vector3 = _hooker.global_position - _hooker.global_basis.z * (_hooker.radius + 2.0)
		arena.fire(_hooker, "probe", from, (to - from).normalized() * float(Defs.WEAPONS.probe.speed), "")
		for k in 300:
			await _frames(1)
			if not _ship.hacks.is_empty():
				break
		await _frames(240)
		mark.call("probe pulsed again")
		ShipSystems.hack_pulse(_hooker, arena)
		await _frames(150)
		mark.call("crew tear the probe off")
		if _ship.hacks.is_empty():
			print("WAVE2 CLIP: the probe did not stick")
		else:
			var h: Array = _ship.hacks.values()[0]
			if part == "hit":
				arena.set_meta("snd_ear", _ship.cell_pos(h[3]))
			for k in 200:
				ShipSystems.crew_work(_ship, Interior.tile_center(h[0]), 1.0 / 60.0)
				if _ship.hacks.is_empty():
					break
		await _frames(90)
		await pair.call("Bomber", 0.0)
		_ship.global_position = _hooker.global_position + Vector3(0, 0, -(_hooker.radius + _ship.radius) * 0.5 - 6.0)
		if part == "hit":
			mark.call("charges go off alongside")
		var was: Dictionary = arena.crew.get(me, {}).duplicate()
		_hooker.inputs["helm"] = {"detonate": 0}
		await _frames(2)
		_hooker.inputs["helm"] = {"detonate": 1}
		await _frames(120)
		if was.is_empty():
			arena.crew.erase(me)
		else:
			arena.crew[me] = was
		await pair.call("Bomber", 60.0)
		bare.call()
		mark.call("ram spike at 25 m/s")
		for k in 260:
			if is_instance_valid(_hooker) and is_instance_valid(_ship) and _hooker.velocity.z > -24.0 and k < 100:
				_hooker.velocity = Vector3(0, 0, -25.0)
			await _frames(1)
	print("BOOST CLIP DONE")
	get_tree().quit(0)


## Sound check: a Siege Barge runs into a Lancer, slowly, then hard. Heard in the
## Lancer, at the far end of the barge, then from outside.
func _ram_clip() -> void:
	var mark := func(what: String) -> void:
		print("BOARDCLIP frame %d %s" % [Engine.get_frames_drawn(), what])
	for part in ["rammed", "rammer", "outside"]:
		for speed in [12.0, 30.0]:
			await _clear()
			_ship = _spawn(1, "Lancer", Vector3(0, 400, 0), 0.0)
			_hooker = _spawn(0, "Siege Barge", Vector3(0, 400, 60), 0.0)
			await _frames(5)
			arena.set_meta("snd_mine", {"rammed": _ship.ship_id, "rammer": _hooker.ship_id, "outside": 0}[part])
			var ear := Vector3.ZERO
			if part == "rammer":   # the barge hits with its nose (-z): listen at its stern
				for i in _hooker.types.size():
					if _hooker.cell_pos(i).z > ear.z:
						ear = _hooker.cell_pos(i)
			arena.set_meta("snd_ear", ear)
			var words: String = {"rammed": "you are in the ship that is rammed", "rammer": "you are at the stern of the ship that rams", "outside": "you watch from outside"}[part]
			mark.call("%s: volley" % part)
			for i in _ship.types.size():
				if Defs.MODULES[_ship.types[i]].has("weapon"):
					Sfx.weapon(_ship.types[i], _ship.to_global(_ship.cell_pos(i)), 2.0)
			_label.text = "own volley (level reference)"
			await _frames(90)
			mark.call("%s: ram at %d m/s" % [part, int(speed)])
			_label.text = "ships collide at %d m/s: %s" % [int(speed), words]
			for k in 420:
				if k < 240 and _hooker.global_position.distance_to(_ship.global_position) > _hooker.radius + _ship.radius:
					_hooker.velocity = Vector3(0, 0, -speed)
				await _frames(1)
	print("BOOST CLIP DONE")
	get_tree().quit(0)


## Sound check: a Vanguard loses one part after the other to real shots from
## above, the bridge last, which ends it. Heard from its far end, then from outside, 45 m away.
## The look of it from a fixed camera: --looks-out=DIR --looks-dist=70,300.
func _strange_look() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--looks-"):
			args[a.get_slice("=", 0)] = a.get_slice("=", 1)
	var out: String = args.get("--looks-out", "/tmp/strange")
	DirAccess.make_dir_recursive_absolute(out)
	for ds: String in String(args.get("--looks-dist", "70,300")).split(","):
		var d := float(ds)
		await _clear()
		_ship = _spawn(1, "Vanguard", Vector3(0, 400, 0), 0.0)
		_hooker = _spawn(0, "Lancer", Vector3(0, 400, 1500), 0.0)
		var cam := Camera3D.new()
		cam.far = 20000.0
		cam.fov = 60.0
		get_tree().root.add_child(cam)
		var aim := func() -> void:
			cam.look_at_from_position(Vector3(0, 400, 0) + Vector3(0.75, 0.6, 0.35).normalized() * d, Vector3(0, 400, 0))
			cam.make_current()
		RenderingServer.frame_pre_draw.connect(aim)
		await _frames(240)
		var hit: Vector3 = _ship.to_global(_ship.cell_pos(0))
		ShipSystems.strange_erase(arena, _ship, hit, _hooker.ship_id)
		_ship = _hooker
		var t0 := Engine.get_physics_frames()
		for ms: int in [0, 200, 400, 600, 800, 1000, 1100, 1300, 1800, 3000, 5000, 9000]:
			while Engine.get_physics_frames() - t0 < ms * Engine.physics_ticks_per_second / 1000:
				await get_tree().physics_frame
			if not args.has("--looks-quiet"):
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png("%s/strange_%03d_%04d.png" % [out, int(d), ms])
		arena.strange_clouds.clear()
		if ds != args.get("--looks-dist", "70,300").split(",")[-1]:   # the last one holds: no cut at a film's end
			RenderingServer.frame_pre_draw.disconnect(aim)
			cam.queue_free()
			for n in get_tree().root.find_children("StrangeHaze*", "", true, false):
				n.queue_free()
	print("BOOST CLIP DONE")
	get_tree().quit(0)


## The zone a strange warhead leaves beside a shield under fire at 300 m
## (both at 300 m, then the zone at 900 m and the ship at 80 m, where
## they are the same size on screen), or
## (`end`) its last ten seconds. --looks-out=DIR
func _strange_beside(end: bool) -> void:
	var out := "/tmp/strange"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--looks-out="):
			out = a.get_slice("=", 1)
	DirAccess.make_dir_recursive_absolute(out)
	var eye := Vector3(0, 400, 300)
	var cam := Camera3D.new()
	cam.far = 20000.0
	cam.fov = 60.0
	get_tree().root.add_child(cam)
	var aim := func() -> void:
		cam.look_at_from_position(eye, Vector3(0, 400, 0))
		cam.make_current()
	var snap := func(name: String) -> void:
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, name])
	for far: float in ([300.0] if end else [300.0, 900.0]):
		await _clear()
		var near := 80.0 if far > 300.0 else 300.0
		_ship = _spawn(1, "Redoubt", eye + Vector3(0.3, 0, -1) * near, 0.6)
		var to_eye: Vector3 = (eye - _ship.global_position).normalized()
		_ship.global_basis = Basis(Quaternion((_ship.global_basis * _ship.arc_dir(0)).normalized(), to_eye.rotated(Vector3.UP, 0.5))) * _ship.global_basis
		_hooker = _spawn(0, "Lancer", Vector3(0, 400, 2500), 0.0)
		if not RenderingServer.frame_pre_draw.is_connected(aim):
			RenderingServer.frame_pre_draw.connect(aim)
		await _frames(120)
		var side := Vector3(-0.42, 0.0, -1.0).normalized() if not end else Vector3.FORWARD
		var life := 14.0 if end else 60.0
		ArtFx.strange_haze(arena._fx_root, eye + side * far, Defs.STRANGE_CLOUD_RADIUS, life, 0.1)
		var t0 := Engine.get_physics_frames()
		var stamps: Array = [4.0, 7.9, 9.0, 10.0, 11.0, 12.0, 13.0, 13.7, 14.3] if end else [4.0, 4.3, 4.6, 4.9]
		for t: float in stamps:
			while Engine.get_physics_frames() - t0 < t * Engine.physics_ticks_per_second:
				if not end and Engine.get_physics_frames() % 4 == 0:   # a volley that never stops, from your side
					for k in _ship.shield_arc_hp.size():
						_ship.shield_arc_hp[k] = Defs.SHIELD_LAYER * 1.9
					# Into the arc that faces you.
					var face: Vector3 = (_ship.global_basis * _ship.arc_dir(0)).normalized()
					var from: Vector3 = _ship.global_position + face * 70.0 + face.cross(Vector3.UP).normalized() * randf_range(-6, 6) + Vector3.UP * randf_range(-4, 4)
					arena.fire_hazard("laser_m", from, -face * 400.0)
				await get_tree().physics_frame
			await snap.call("end_%04.1f" % (life - t) if end else "beside_%d_%d" % [int(far), int(t * 10)])
		for n in get_tree().root.find_children("StrangeHaze*", "", true, false):
			n.queue_free()
	print("BOOST CLIP DONE")
	get_tree().quit(0)


func _strange_clip() -> void:
	var mark := func(what: String) -> void:
		print("BOARDCLIP frame %d %s" % [Engine.get_frames_drawn(), what])
	for part in ["from the third ship, 400 m", "from the shooter, 700 m", "aboard the ship it hits", "two warheads, 0.8 s apart"]:
		await _clear()
		_ship = _spawn(1, "Vanguard", Vector3(0, 400, 0), 0.0)
		var second: Node = _spawn(1, "Lancer", Vector3(60, 400, 0), 0.0) if part.begins_with("two") else null
		var gap := 700.0 if "shooter" in part else (400.0 if "third" in part else 80.0)
		_hooker = _spawn(0, "Lancer", Vector3(0, 400, gap), 0.0)
		await _frames(5)
		arena.set_meta("snd_mine", _ship.ship_id if "aboard" in part else _hooker.ship_id)
		var fight := func(secs: float, own: bool) -> void:   # guns around you all the while
			for k in int(secs / 0.3):
				var ear: Vector3 = get_viewport().get_camera_3d().global_position
				Sfx.play(["laser_fire_m", "cannon_fire_m", "laser_fire_m"][k % 3], ear + Vector3(30.0 * (-1) ** k, 0, -40))
				if own and k % 3 == 1:
					Sfx.hit(ear + Vector3(0, 0, -20), 0.4, "cannon", 4.0)
				await _phase("STRANGE WARHEAD: " + part, {}, 0.3)
		mark.call(part + ": fight before")
		await fight.call(2.0, false)
		mark.call(part + ": it hits")
		ShipSystems.strange_erase(arena, _ship, _ship.to_global(_ship.cell_pos(0)), _hooker.ship_id)
		_ship = _hooker
		if second:
			await fight.call(0.8, false)
			ShipSystems.strange_erase(arena, second, second.global_position, _hooker.ship_id)
		elif "third" in part:
			await fight.call(2.0, true)   # your own ship is being hit meanwhile
		elif "shooter" in part:
			await _phase("STRANGE WARHEAD: " + part, {}, 1.25)
			for k in 4:   # and yours, in the silence: hull, shield, an alert, a part lost
				var at: Vector3 = _hooker.global_position
				if k == 2:
					Sfx.alert("alert_fire")
				else:
					var m: int = _hooker.types.size() - 1
					arena._impact(at, arena.IMPACT_SHIELD if k == 1 else arena.IMPACT_HULL, 0, 0, "gun1", _hooker.ship_id, m, 60.0, k == 3, "cannon")
				await _phase("STRANGE WARHEAD: " + part, {}, 0.18)
		else:
			await _phase("STRANGE WARHEAD: " + part, {}, 2.0)
		mark.call(part + ": after")
		await fight.call(2.5, false)
		arena.strange_clouds.clear()
	print("BOOST CLIP DONE")
	get_tree().quit(0)


func _hits_clip() -> void:
	var mark := func(what: String) -> void:
		print("BOARDCLIP frame %d %s" % [Engine.get_frames_drawn(), what])
	var show := {"laser": "LASER", "cannon": "CANNON", "rocket_m": "MISSILE", "rocket_l": "HEAVY MISSILE"}
	for part in ["outside", "aboard"]:
		await _clear()
		_ship = _spawn(1, "Vanguard", Vector3(0, 400, 0), 0.0)
		_hooker = _spawn(0, "Lancer", Vector3(0, 400, 90), 0.0)
		await _frames(5)
		arena.set_meta("snd_mine", _ship.ship_id if part == "aboard" else _hooker.ship_id)
		var words := "it hits the ship you are aboard" if part == "aboard" else "it hits another ship, 90 m away"
		var land := func(w: String, broke := false) -> void:
			var m: int = randi() % _ship.types.size()
			var dmg: float = Defs.WEAPONS[w].damage
			arena._impact(_ship.to_global(_ship.cell_pos(m)), arena.IMPACT_HULL, _hooker.ship_id, 0, "gun1", _ship.ship_id, m, _ship.max_hp[m] * 0.25 if w != "rocket_l" else dmg, broke, w)
		await _phase("...", {}, 1.0)
		for w in show:
			mark.call("%s: %s x3" % [part, show[w]])
			for k in 3:
				land.call(w)
				await _phase("%s: %s" % [show[w], words], {}, 1.0 if w != "rocket_l" else 1.8)
			await _phase("%s: %s" % [show[w], words], {}, 0.6)
		mark.call("%s: volley of eight lasers" % part)
		for k in 8:
			land.call("laser")
			await _phase("A VOLLEY OF EIGHT LASERS: " + words, {}, 0.08)
		await _phase("A VOLLEY OF EIGHT LASERS: " + words, {}, 1.5)
		mark.call("%s: a missile breaks a gun" % part)
		var gun := -1
		for i in _ship.types.size():
			if Defs.family(_ship.types[i]) == "laser":
				gun = i
		arena._impact(_ship.to_global(_ship.cell_pos(gun)), arena.IMPACT_HULL, _hooker.ship_id, 0, "gun1", _ship.ship_id, gun, 100.0, true, "rocket_m")
		await _phase("A MISSILE BREAKS A GUN: " + words, {}, 2.0)
		mark.call("%s: heavy missile on a shield" % part)
		arena._impact(_ship.to_global(Vector3(0, 0, 12)), arena.IMPACT_SHIELD, _hooker.ship_id, 0, "gun1", _ship.ship_id, -1, 1000.0, false, "rocket_l")
		await _phase("HEAVY MISSILE ON A SHIELD: " + words, {}, 2.5)
		mark.call("%s: mixed fight" % part)
		for k in 24:
			for i in _ship.types.size():
				if k % 6 == 0 and Defs.MODULES[_ship.types[i]].has("weapon"):
					Sfx.weapon(_ship.types[i], _ship.to_global(_ship.cell_pos(i)), 2.0 if part == "aboard" else 0.0)
			land.call(["laser", "laser", "cannon", "laser", "rocket_m", "laser", "cannon", "rocket_m"][k % 8])
			if k == 14:
				mark.call("%s: heavy missile in the fight" % part)
				land.call("rocket_l")
			await _phase("MIXED FIGHT%s: %s" % [", HEAVY MISSILE" if k in range(14, 19) else "", words], {}, 0.3)
	mark.call("the smallest ship dies")
	_ship = _spawn(1, "Dart", Vector3(0, 400, 30), 0.0)
	await _frames(5)
	for i in _ship.types.size():
		if Defs.family(_ship.types[i]) == "reactor":
			_ship._hurt(i, 9999.0, arena)
	_ship._check_destroyed(arena)
	for k in 80:
		_label.text = "THE SMALLEST SHIP DIES (level reference)"
		await _frames(1)
	print("BOOST CLIP DONE")
	get_tree().quit(0)


func _breaks_clip() -> void:
	var mark := func(what: String) -> void:
		print("BOARDCLIP frame %d %s" % [Engine.get_frames_drawn(), what])
	for part in ["aboard", "outside"]:
		await _clear()
		_ship = _spawn(1, "Vanguard", Vector3(0, 400, 0), 0.0)
		_hooker = _spawn(0, "Lancer", Vector3(0, 400, 90), 0.0)
		await _frames(5)
		arena.set_meta("snd_mine", _ship.ship_id if part == "aboard" else _hooker.ship_id)
		var words := "you are aboard" if part == "aboard" else "you watch from outside, 45 m away"
		mark.call("%s: volley" % part)
		var own: Node = _ship if part == "aboard" else _hooker
		for i in own.types.size():
			if Defs.MODULES[own.types[i]].has("weapon"):
				Sfx.weapon(own.types[i], own.to_global(own.cell_pos(i)), 2.0)
		await _phase("volley (level reference)", {}, 2.0)
		for fam in ["laser", "cannon", "rocket", "hull", "medbay", "bridge"]:
			var aim := -1
			for i in _ship.types.size():
				if Defs.family(_ship.types[i]) == fam and _ship.hp[i] > 0.0:
					aim = i
			_ship.shield_hp = 0.0
			for a in _ship.shield_arc_hp.size():
				_ship.shield_arc_hp[a] = 0.0
				_ship._arc_delay[a] = 30.0
			_ship.hp[aim] = 1.0
			mark.call("%s: %s" % [part, fam])
			_label.text = "%s breaks: %s" % [fam.to_upper(), words]
			# Another part may cover it from above: try its cells, then from below.
			var tries := []
			for up in [1.0, -1.0]:
				tries.append([_ship.cell_pos(aim), up])
				for c in _ship.cells_of(aim):
					tries.append([Vector3(c) * Unit.CELL, up])
			for t in tries:
				var up: Vector3 = _ship.global_basis.y * t[1]
				arena.fire(_hooker, "laser", _ship.to_global(t[0]) + up * 25.0, -up * float(Defs.WEAPONS.laser.speed), "")
				await _frames(20)
				if not is_instance_valid(_ship) or _ship.hp[aim] <= 0.0:
					break
			await _frames(int((2.5 if fam != "bridge" else 8.0) * Engine.physics_ticks_per_second))
			if is_instance_valid(_ship) and _ship.hp[aim] > 0.0:
				print("BREAKS CLIP: the %s did not break" % fam)
	print("BOOST CLIP DONE")
	get_tree().quit(0)


## Sound check: a ship being taken, broken off once and completed once, heard by
## a taker at its helm, by one at the far end, and by an owner fighting elsewhere.
func _take_clip() -> void:
	var peer := 990
	var mark := func(what: String) -> void:
		print("BOARDCLIP frame %d %s" % [Engine.get_frames_drawn(), what])
	var hulk := _mode() == "wreck"   # the same with your team's wreck, as its owners hear it
	for part in ["owner"] if hulk else ["helm", "far", "owner"]:
		await _clear()
		_ship = _spawn(1, "Siege Barge", Vector3(0, 400, -60), 0.0)
		_hooker = _spawn(1, "Lancer", Vector3(30, 400, 40), 0.0)
		await _frames(5)
		var helm: Vector3 = _ship.cell_pos(maxi(0, _ship.seat_of.find("helm")))
		var ear := helm
		if part == "far":
			for i in _ship.types.size():
				if _ship.cell_pos(i).distance_to(helm) > ear.distance_to(helm):
					ear = _ship.cell_pos(i)
			print("BOARDCLIP far listener %.0f m away" % ear.distance_to(helm))
		arena.set_meta("snd_ear", ear)
		arena.set_meta("snd_mine", _hooker.ship_id if part == "owner" else _ship.ship_id)
		arena.set_meta("snd_team", 1 if part == "owner" else 0)
		var words: String = {"helm": "you are taking it, at its helm", "far": "you are with the takers, at the far end", "owner": "it is yours, you fight in another ship"}[part]
		if hulk:
			_ship.alive = false
			_ship.wreck = 0.0
		for done in [false, true]:
			for i in _hooker.types.size():
				if Defs.MODULES[_hooker.types[i]].has("weapon"):
					Sfx.weapon(_hooker.types[i], _hooker.to_global(_hooker.cell_pos(i)), 2.0)
			mark.call("%s: volley" % part)
			await _phase(words, {}, 1.5)
			mark.call("%s: take starts" % part)
			arena.crew[peer] = {"team": 0, "ship": 0, "seat": "", "walk": _ship.ship_id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}, "capture": {"ship": _ship.ship_id, "need": 20.0}}
			for sec in (20 if done else 8):
				if sec == 15:
					mark.call("%s: last five seconds" % part)
				if part == "owner" and sec % 3 == 2:
					for i in _hooker.types.size():
						if Defs.MODULES[_hooker.types[i]].has("weapon"):
							Sfx.weapon(_hooker.types[i], _hooker.to_global(_hooker.cell_pos(i)), 2.0)
				await _phase("TAKING A SHIP %d s: %s" % [sec + 1, words], {}, 1.0)
			mark.call("%s: %s" % [part, "taken" if done else "broken off"])
			arena.crew[peer].erase("capture")
			if done:
				if hulk:
					_ship.wreck = -1.0
					_ship.alive = true
				_ship.team = 0
			await _phase("%s: %s" % ["TAKEN" if done else "BROKEN OFF", words], {}, 3.0)
		arena.crew.erase(peer)
	print("BOOST CLIP DONE")
	get_tree().quit(0)


## Sound check: hand guns aboard (yours, a drone's, near and at the far end),
## being hit, a teammate's ping and a printed ship, alone and in a fight.
func _hands_clip() -> void:
	var mark := func(what: String) -> void:
		print("BOARDCLIP frame %d %s" % [Engine.get_frames_drawn(), what])
	var me := multiplayer.get_unique_id()
	await _clear()
	_ship = _spawn(0, "Siege Barge", Vector3(0, 400, -60), 0.0)
	_hooker = _ship
	await _frames(5)
	arena.set_meta("snd_mine", _ship.ship_id)
	arena.crew[me] = arena.crew.get(me, {"team": 0, "ship": _ship.ship_id, "seat": "", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}})
	var helm: Vector3 = _ship.cell_pos(maxi(0, _ship.seat_of.find("helm")))
	var far := helm
	for i in _ship.types.size():
		if _ship.cell_pos(i).distance_to(helm) > far.distance_to(helm):
			far = _ship.cell_pos(i)
	print("BOARDCLIP far listener %.0f m away" % far.distance_to(helm))
	var volley := func() -> void:
		for i in _ship.types.size():
			if Defs.MODULES[_ship.types[i]].has("weapon"):
				Sfx.weapon(_ship.types[i], _ship.to_global(_ship.cell_pos(i)), 2.0)
	mark.call("volley")
	volley.call()
	await _phase("volley (level reference)", {}, 2.0)
	for ear in [helm, far]:
		arena.set_meta("snd_ear", ear)
		var at := "next to you" if ear == helm else "at the far end of a big ship"
		for who in ["hand gun", "drone gun"]:
			mark.call("%s %s" % [who, at])
			for k in 5:
				arena._hand_shot_fx(_ship.ship_id, helm, helm + Vector3(0, 0, 6), 1, 0, 0 if who == "drone gun" else 990)
				await _phase("%s, %s" % [who, at], {}, 0.4)
			await _phase("%s, %s" % [who, at], {}, 0.6)
	arena.set_meta("snd_ear", helm + Vector3(0, 0, 6))
	mark.call("you are hit")
	for k in 3:
		arena._hand_shot_fx(_ship.ship_id, helm, helm + Vector3(0, 0, 6), 1, me, 990)
		await _phase("YOU ARE HIT", {}, 0.7)
	for loud in [false, true]:
		var when := "in a fight" if loud else "in quiet"
		for what in ["a teammate pings", "your own ping", "your ship is ready"]:
			mark.call("%s, %s" % [what, when])
			if loud:
				volley.call()
				await _phase("%s, %s" % [what, when], {}, 0.4)
			if what == "your ship is ready":
				arena.ship_ready(_ship.ship_id, me)
			else:
				Sfx.ping(what == "your own ping")
			await _phase("%s, %s" % [what, when], {}, 2.0)
	print("BOOST CLIP DONE")
	get_tree().quit(0)


## Sound check: boarders break a locked door, heard from the seat beside it and
## from the far end of a big ship; once they give up, once they get through.
func _pry_clip() -> void:
	var mark := func(what: String) -> void:
		print("BOARDCLIP frame %d %s" % [Engine.get_frames_drawn(), what])
	_ship = _spawn(0, "Siege Barge", Vector3(0, 400, -60), 0.0)
	_hooker = _spawn(1, "Lancer", Vector3(30, 400, 40), 0.0)
	await _frames(10)
	var door: Vector4i = _ship.doors.keys().filter(func(k): return not ShipInterior.is_hatch(k))[0]
	var at := ShipInterior.tile_center(ShipInterior.door_tiles(door)[0])
	var far := at
	for i in _ship.types.size():
		if _ship.cell_pos(i).distance_to(at) > far.distance_to(at):
			far = _ship.cell_pos(i)
	arena.set_meta("snd_mine", _ship.ship_id)
	for part in ["near", "far"]:
		arena.set_meta("snd_ear", at + Vector3(3, 0, 0) if part == "near" else far)
		var words := "you are 3 m from it" if part == "near" else "you are %.0f m from it" % far.distance_to(at)
		mark.call("%s: volley" % part)
		for i in _hooker.types.size():
			if Defs.MODULES[_hooker.types[i]].has("weapon"):
				Sfx.weapon(_hooker.types[i], _hooker.to_global(_hooker.cell_pos(i)), 2.0)
		await _phase("volley (level reference)", {}, 2.0)
		for through in [false, true]:
			_ship.doors[door] = ShipInterior.DOOR_CLOSED
			mark.call("%s: breaking a locked door" % part)
			for pc in 20:
				_ship.door_work = {door: [pc * 5, true]}
				await _phase("A LOCKED DOOR IS BEING BROKEN %d%%: %s" % [pc * 5, words], {}, 0.25)
			if through:
				_ship.doors[door] = ShipInterior.DOOR_BROKEN
			_ship.door_work = {}
			mark.call("%s: %s" % [part, "through" if through else "gave up"])
			await _phase(("THROUGH: " if through else "GAVE UP: ") + words, {}, 1.5)
	print("BOOST CLIP DONE")
	get_tree().quit(0)


## Sound check: the last seconds of a wait, then waking at a medbay and at a
## clone cockpit, yourself and a crewmate 8 m away.
func _wake_clip() -> void:
	var mark := func(what: String) -> void:
		print("BOARDCLIP frame %d %s" % [Engine.get_frames_drawn(), what])
	var me := multiplayer.get_unique_id()
	for design in ["Vanguard", "Mosquito"]:
		await _clear()
		_ship = _spawn(0, design, Vector3(0, 400, -45), 0.0)
		await _frames(5)
		var at := "CLONE COCKPIT" if Respawn.clone_cockpit(_ship) else "MEDBAY"
		arena.set_meta("snd_mine", _ship.ship_id)
		mark.call("%s: volley" % at)
		for i in _ship.types.size():
			if Defs.MODULES[_ship.types[i]].has("weapon"):
				Sfx.weapon(_ship.types[i], _ship.to_global(_ship.cell_pos(i)), 2.0)
		await _phase("volley (level reference)", {}, 1.5)
		for who in [me, 990]:
			var c := {"team": 0, "ship": _ship.ship_id if who == 990 else 0, "seat": "", "walk": 0, "hp": Defs.CREW_HP, "dead": 4.0, "carry": 0, "item": {}}
			arena.crew[who] = c
			mark.call("%s: %s waits" % [at, "you" if who == me else "crewmate"])
			for h in 8:
				if who == me:
					c["rs"] = {"to": _ship.ship_id, "st": "cool", "n": 0, "eta": 4.0 - h * 0.5}
				await _phase("%s: %s" % [at, "your last seconds of waiting" if who == me else "a crewmate waits"], {}, 0.5)
			c.erase("rs")
			c.dead = 0.0
			c.ship = 0
			c.walk = _ship.ship_id
			if who == 990:
				var st: int = Respawn.station(_ship).part
				arena.set_meta("snd_ear", _ship.cell_pos(st) + Vector3(8, 0, 0))
			mark.call("%s: %s wakes" % [at, "you" if who == me else "crewmate"])
			await _phase("%s: %s" % [at, "you wake" if who == me else "a crewmate wakes 8 m away"], {}, 3.0)
		arena.crew.erase(990)
		arena.crew.erase(me)
	print("BOOST CLIP DONE")
	get_tree().quit(0)


## Sound check: shots cracking on an asteroid (near and further off), your ship
## running into one, a wormhole transit and a tangle's throat. Volleys = level reference.
func _rocks_clip() -> void:
	arena.set_meta("snd_mine", _ship.ship_id)
	var mark := func(what: String) -> void:
		print("BOARDCLIP frame %d %s" % [Engine.get_frames_drawn(), what])
	var volley := func() -> void:
		mark.call("volley")
		for i in _ship.types.size():
			if Defs.MODULES[_ship.types[i]].has("weapon"):
				Sfx.weapon(_ship.types[i], _ship.to_global(_ship.cell_pos(i)), 2.0)
	await _phase("start", {}, 1.0)
	volley.call()
	await _phase("own volley (level reference)", {}, 2.0)
	for d in [40.0, 100.0]:
		mark.call("shots on a rock %d m off" % d)
		for k in 4:
			arena._impact(_ship.global_position - _ship.global_basis.z * d + _ship.global_basis.x * (k * 3.0 - 4.5), arena.IMPACT_ROCK, 1, 0, "", 0, -1, 0.0, false)
			await _phase("shots hit an asteroid %d m away" % d, {}, 0.5)
		await _phase("", {}, 0.7)
	for k in 2:
		mark.call("ship runs into a rock")
		arena.board_heard("rock_crash", _ship.ship_id, Vector3(0, 0, -_ship.radius * 0.7), 0, 0.0)
		await _phase("your ship runs into an asteroid", {}, 2.0)
	volley.call()
	await _phase("own volley (level reference)", {}, 1.5)
	mark.call("wormhole")
	var me := multiplayer.get_unique_id()
	var was: Dictionary = arena.crew.get(me, {}).duplicate()
	arena.crew[me] = {"team": 0, "ship": _ship.ship_id, "seat": "", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}   # the ride is only for those aboard
	WormTransitFx.play(arena, 6.5, _ship)
	await _phase("through a wormhole", {}, 7.2)
	if was.is_empty():
		arena.crew.erase(me)
	else:
		arena.crew[me] = was
	for k in 2:
		mark.call("throat")
		arena.board_heard("sp_throat", _ship.ship_id, Vector3.ZERO, 0, 0.0)
		await _phase("through a tangle's throat", {}, 2.6)
	print("BOOST CLIP DONE")
	get_tree().quit(0)


## Sound check: own volley (level reference), a hook biting your hull, a tractor
## taking hold of you, and a ship door giving way with its interior in view.
func _grab_clip() -> void:
	_hooker = _spawn(1, "Wasp", _ship.global_position + _ship.global_basis.z * 70.0, 0.0)
	await _phase("start", {}, 1.0)
	for i in _ship.types.size():
		if Defs.MODULES[_ship.types[i]].has("weapon"):
			Sfx.weapon(_ship.types[i], _ship.to_global(_ship.cell_pos(i)), 2.0)
	await _phase("own volley (level reference)", {}, 2.5)
	for n in 2:
		ShipSystems.hook_latch(_hooker, "", _ship, 0, arena)
		await _phase("a hook bites your hull", {}, 1.5)
		ShipSystems.hook_release(_hooker, arena, "clip")
		await _phase("let go", {}, 1.0)
	for n in 2:
		_hooker.tractor_time = 5.0
		_hooker.tractor_on = "ship:%d" % _ship.ship_id
		await _phase("a tractor takes hold of you", {}, 1.5)
		_hooker.tractor_on = ""
		await _phase("let go", {}, 1.0)
	if _ship.interior != null:
		_ship.interior.visible = true
		await _phase("inside", {}, 0.5)
		for k in _ship.doors.keys().slice(0, 2):
			arena._set_door(_ship, k, Interior.DOOR_CLOSED)
			await _phase("inside: door shut", {}, 1.5)
			arena._set_door(_ship, k, Interior.DOOR_BROKEN)
			await _phase("inside: door broken by boarders", {}, 2.0)
	print("BOOST CLIP DONE")
	get_tree().quit(0)


## A damaged, gunless Ranger runs (boosting); a bot Wasp chases and hooks it.
func _flee_clip() -> void:
	Net.settings.bots = 1
	_ship = _spawn(0, "Ranger", Vector3(0, 400, 0), PI)
	_hooker = _spawn(1, "Wasp", Vector3(20, 400, -120), PI)
	await _frames(3)
	for i in _ship.types.size():
		if Defs.MODULES[_ship.types[i]].has("weapon"):
			_ship._hurt(i, _ship.hp[i] + 1.0, arena)
	var t := 0
	while t < 60 * 40:
		var held := ShipSystems.held_by(_ship, arena)
		var flee: bool = _ship.get_meta("bot_flee", false)
		_label.text = ("RANGER (no guns): RUNNING, BOOST %s" % ("ON" if _ship.boosting else "off")) if flee else "Ranger hurt, deciding"
		if held != "":
			_label.text = "CAUGHT: %s   (runner straining, boost %s)" % [held, "ON" if _ship.boosting else "off"]
		_label.text += "   gap %d m, %d m/s" % [int(_ship.global_position.distance_to(_hooker.global_position)), int(_ship.velocity.length())]
		t += 1
		await _frames(1)
		if not _ship.alive:
			break
	print("BOOST CLIP DONE")
	get_tree().quit(0)


## Guard (vision 23 Dec): a hit 900 m away can be seen, but its light never
## covers more than a third of the ship. Measured on the picture: pixels that
## got clearly brighter, against the ship's own pixels before the hit.
const FAR := 900.0
const FAR_SHARE := 0.34

func _far_hits_guard() -> void:
	while LoadingScreen.active != null:
		await get_tree().process_frame
	_label.text = ""
	var bad := 0
	for w: String in ["laser", "laser_l", "cannon", "rocket"]:
		_ship = null
		await _clear()
		_ship = _spawn(1, "Ranger", Vector3(0, 400, 0), 0.0)
		_hooker = _spawn(0, "Lancer", Vector3(0, 400, 2500), 0.0)
		await _frames(10)
		var aim := 0
		for i in _ship.types.size():
			match Defs.family(_ship.types[i]):
				"pd":
					_ship.hp[i] = 0.0   # it would stop the shot
				"laser", "cannon":
					aim = i
		for i in _ship.shield_arc_hp.size():
			_ship.shield_arc_hp[i] = 0.0
			_ship._arc_delay[i] = 60.0
		await _frames(40)
		var before := await _far_look()
		var hull := 0
		for v in before:
			hull += int(v > 0.12)
		var to: Vector3 = _ship.to_global(_ship.cell_pos(aim))
		var from: Vector3 = to + Vector3(0.9, 0.5, 0.35).normalized() * 45.0
		arena.fire(_hooker, w, from, (to - from).normalized() * float(Defs.WEAPONS[w].speed), "")
		for f in 600:
			await _frames(1)
			if arena._projectiles.is_empty():
				break
		var most := 0
		for k in 10:
			var now := await _far_look()
			var lit := 0
			for i in now.size():
				lit += int(now[i] - before[i] > 0.35)
			most = maxi(most, lit)
		var share := float(most) / maxf(hull, 1.0)
		var ok := most >= 2 and share <= FAR_SHARE and hull > 40
		bad += int(not ok)
		print("FAR HIT %-8s ship %4d px, light %3d px = %3d %%  %s" % [w, hull, most, roundi(share * 100.0), "ok" if ok else "BAD"])
	print("FAR HITS GUARD PASS" if bad == 0 else "FAR HITS GUARD FAIL")
	get_tree().quit(0 if bad == 0 else 1)


## Brightness of every pixel round the far ship (64 x 48, middle of the view).
func _far_look() -> PackedFloat32Array:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var out := PackedFloat32Array()
	for y in 48:
		for x in 64:
			out.append(img.get_pixel(img.get_width() / 2 - 32 + x, img.get_height() / 2 - 24 + y).get_luminance())
	return out


func _process(_delta: float) -> void:
	if _ship == null or not is_instance_valid(_ship):
		return
	_cam.current = true
	var b: Basis = _ship.global_basis
	var m := _mode()
	if m == "far-hits":
		_cam.global_position = _ship.global_position + Vector3(0.75, 0.45, 0.75).normalized() * FAR
		_cam.look_at(_ship.global_position, Vector3.UP)
		return
	if m.begins_with("enemy"):
		# The chasing crew's view: from behind-side at fight distance.
		var dist := float(m.trim_prefix("enemy"))
		var want2: Vector3 = _ship.global_position + (b.z * 0.85 + b.x * 0.35 + b.y * 0.25).normalized() * dist
		_cam.global_position = _cam.global_position.lerp(want2, 0.2) if _cam.global_position.length() > 1.0 else want2
		_cam.fov = 40.0
		_cam.look_at(_ship.global_position, Vector3.UP)
		return
	if m == "flee" and _hooker and is_instance_valid(_hooker):
		var mid: Vector3 = (_ship.global_position + _hooker.global_position) * 0.5
		var gap: float = _ship.global_position.distance_to(_hooker.global_position)
		var side: Vector3 = (_ship.global_position - _hooker.global_position).cross(Vector3.UP).normalized()
		_cam.global_position = mid + side * (gap * 0.9 + 40.0) + Vector3.UP * (gap * 0.3 + 15.0)
		_cam.look_at(mid, Vector3.UP)
		return
	if m == "today":
		_cam.fov = _eye[2]
		_cam.look_at_from_position(_eye[0], _eye[1], Vector3.UP)
		return
	if m == "looks":
		_cam.fov = 45.0
		var to: Vector3 = _ship.to_global(_look_to) + _look_at
		_cam.global_position = to + _look_from
		_cam.look_at(to, Vector3.UP)
		return
	var want: Vector3 = _ship.global_position + b.z * 34.0 + b.x * 22.0 + b.y * 12.0
	_cam.global_position = want
	_cam.look_at(_ship.global_position - b.z * 10.0, Vector3.UP)
