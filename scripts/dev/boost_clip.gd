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
	if _mode() == "pry":
		await _pry_clip()
		return
	if _mode() == "take":
		await _take_clip()
		return
	if _mode() == "wake":
		await _wake_clip()
	if _mode() == "looks":
		await _looks()
		return
	if _mode() == "wave1":
		await _wave1_clip()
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


## --boost-clip=chase (default) | enemy70 | enemy200 | flee | sound | grab | board | rocks | take | wake | pry | wave1 | looks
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


## Sound check: a ship being taken, broken off once and completed once, heard by
## a taker at its helm, by one at the far end, and by an owner fighting elsewhere.
func _take_clip() -> void:
	var peer := 990
	var mark := func(what: String) -> void:
		print("BOARDCLIP frame %d %s" % [Engine.get_frames_drawn(), what])
	for part in ["helm", "far", "owner"]:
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
				_ship.team = 0
			await _phase("%s: %s" % ["TAKEN" if done else "BROKEN OFF", words], {}, 3.0)
		arena.crew.erase(peer)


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


func _process(_delta: float) -> void:
	if _ship == null or not is_instance_valid(_ship):
		return
	_cam.current = true
	var b: Basis = _ship.global_basis
	var m := _mode()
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
	if m == "looks":
		_cam.fov = 45.0
		var to: Vector3 = _ship.to_global(_look_to) + _look_at
		_cam.global_position = to + _look_from
		_cam.look_at(to, Vector3.UP)
		return
	var want: Vector3 = _ship.global_position + b.z * 34.0 + b.x * 22.0 + b.y * 12.0
	_cam.global_position = want
	_cam.look_at(_ship.global_position - b.z * 10.0, Vector3.UP)
