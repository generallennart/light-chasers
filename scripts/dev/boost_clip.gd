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
	if _mode() in ["take", "wreck"]:
		await _take_clip()
		return
	if _mode() == "hands":
		await _hands_clip()
		return
	if _mode() == "wake":
		await _wake_clip()
		return
	if _mode() == "wave1":
		await _wave1_clip()
		return
	if _mode() == "hits":
		await _hits_clip()
		return
	if _mode() == "parts":
		await _parts_clip()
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


## --boost-clip=chase (default) | enemy70 | enemy200 | flee | sound | grab | board | rocks | take | wreck | wake | hands | wave1 | breaks | ram | wave2 | parts | hits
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
		for w in ["ion", "emp", "stunner", "firebomb", "breachbomb", "ward"]:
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
		if part == "user":
			# A boarder in the charge's room hears the pilot's ticks, one tile further nobody does.
			var ch: int = _hooker.types.find("charge")
			arena.crew[990] = {"team": 0, "ship": _hooker.ship_id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
			arena.crew[me] = {"team": 1, "ship": 0, "seat": "", "walk": _hooker.ship_id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
			var tiles := {"in the room of a charge": _hooker.cells[ch]}
			for t in _hooker.cell_owner:
				if Interior.can_stand(_hooker, Interior.tile_center(t)) and _hooker.types[_hooker.cell_owner[t]] != "charge":
					tiles["in the room behind it"] = t
			for where in tiles:
				mark.call("boarder " + where)
				for k in 3:   # set again every time: the walking code moves an avatar it does not own
					arena.avatar_pos[me] = [_hooker.ship_id, Interior.tile_center(tiles[where]), 0.0]
					arena._charge_tick(990)
					await _frames(20)
			arena.crew.erase(990)
			arena.avatar_pos.erase(me)
			mark.call("pilot holds K, then the charges go off alongside")
			arena.crew[me] = {"team": 0, "ship": _hooker.ship_id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
			for k in 3:
				arena._charge_tick(me)
				await _frames(20)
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
	var want: Vector3 = _ship.global_position + b.z * 34.0 + b.x * 22.0 + b.y * 12.0
	_cam.global_position = want
	_cam.look_at(_ship.global_position - b.z * 10.0, Vector3.UP)
