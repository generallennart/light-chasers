extends Node
## What the HUD promises about the second weapon wave is what then happens
## (vision, 23 Dec: "tell the player before the click"). Needs a display (xvfb):
##   --offline --scenario=1 --test-mode --no-loading --my-ship=Prism|Halberdier|Hacker|Bomber --enemy-ship=Vanguard --wave2-guard[=DIR]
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
	arena.request_seat(me.ship_id, "helm" if "probe" in me.types or "charge" in me.types else "gun1")
	await get_tree().create_timer(0.4).timeout
	me.target_id = foe.ship_id
	var bad := ""
	if "--pilot-ring" in OS.get_cmdline_user_args():   # still: the pilot's ring over a ship 150 m off
		arena.request_seat(me.ship_id, "helm")
		get_window().size = Vector2i(1920, 1080)
		for d in [150.0, 75.0]:
			_far = d
			await get_tree().create_timer(2.0).timeout
			_snap("ring_%s_%d" % [me.design.name, d], Vector2i(1920, 1080))
			print("RING %s %d m: %.1f degrees, %d px" % [me.design.name, d, rad_to_deg(me.pilot_scatter()), ctl._split.pilot_ring])
		get_tree().quit()
		return
	for size: Vector2i in SIZES:
		get_window().size = size
		_hold()
		await _frames(4)
		if "ram" in foe.types:
			bad = await _rammed(size)
		elif "halberd" in foe.types:
			bad = await _aimed(size)
		elif "aperture" in me.types:
			bad = await _array(size)
			if bad == "":
				bad = await _drones_left(size)
		elif "charge" in me.types:
			bad = await _touch(size)
		elif "probe" in me.types:
			bad = await _hack(size)
		else:
			bad = await _halberd(size)
		if bad != "":
			break
	print("WAVE2 GUARD %s" % ("PASS (%s)" % me.display_name() if bad == "" else "FAIL: " + bad))
	get_tree().quit(0 if bad == "" else 1)


var _far := 0.0   # m, 0 = as the weapon needs it
var _run := {}   # ship -> its speed while flying
var _arm := 0.0   # someone else holds K this long at the empty helm
var _aboard := false   # you stand in the other ship, and its pilot holds K
var _flying := false   # a ram run: nobody holds the ships


func _physics_process(_d: float) -> void:
	if is_instance_valid(foe):
		foe.set_meta("bot_arming", 0.0)   # its bot must not hold K as we ram and board
		if ctl != null and int(arena.crew.get(multiplayer.get_unique_id(), {}).get("walk", 0)) == foe.ship_id:
			for i in me.cooldown.size():
				me.cooldown[i] = 9.0   # a round of our own guns set off the charge beside us


func _process(_d: float) -> void:
	if _flying:   # no autopilot in the way of the run
		for s in _run.keys():
			s.velocity = _run[s]
			s.ang_velocity = Vector3.ZERO
	if _arm > 0.0:
		(foe if _aboard else me).charge_hold = _arm   # an empty helm's inputs are the host's own
	if foe != null and not _flying:
		_hold()


## Both ships stand still, the foe in front of the gun.
func _hold() -> void:
	foe.global_position = me.global_position - me.global_basis.z * (_far if _far > 0.0 else 200.0 if "halberd" in foe.types else 90.0)
	if "halberd" in foe.types:
		foe.look_at(me.global_position)
		foe.target_id = me.ship_id
		for g in ["gun1", "gun2", "gun3", "gun4"]:
			foe.set("aim_" + g, (me.global_position - foe.global_position).normalized())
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
		s.inputs = {"helm": s.inputs.helm} if s == me and s.inputs.has("helm") else {}   # your hands stay on the keys
	for s in [me, foe]:
		s.fuel = maxf(s.fuel, 50.0)
		for i in s.store.size():
			s.store[i] = s.store_max[i]


func _head() -> String:
	return ctl._volley_bar.head_now


func _snap(what: String, size: Vector2i) -> void:
	if dir != "":
		get_viewport().get_texture().get_image().save_png("%s/%s_%d.png" % [dir, what, size.x])


## You aboard the enemy: how many of the crew are left, the way to the last one; and
## nothing on your screen tells whether a player is aboard, or where (vision, firm).
func _drones_left(size: Vector2i) -> String:
	var pid := multiplayer.get_unique_id()
	var over: Control = ctl._crew_overlay
	var hud: Control = ctl.walk_hud
	var said := func() -> String:
		for r in hud.rows_drawn:
			if " ABOARD: " in str(r[0]) or DronesLeft.LAST in str(r[0]):
				return str(r[0])
		return ""
	foe.drones_down = PackedStringArray()
	var seats: Array = arena.drone_seats(foe)
	if seats.size() < 3 or ShipInterior.deck_range(foe).x == ShipInterior.deck_range(foe).y:
		return "the enemy has no crew of drones on two decks to test with (%s)" % [seats]
	# Far from all of them on another deck, if there is such a place.
	var spots: Array = seats.map(func(q): return BotFix.spot(foe, q))
	var at := Vector3.INF
	var best := -1.0
	for t: Vector3i in ShipInterior.tiles(foe):
		var c := ShipInterior.tile_center(t)
		if not ShipInterior.walkable(foe, t) or spots.any(func(q): return ShipInterior.line_of_sight(foe, c, q) and c.distance_to(q) < Defs.PISTOL_RANGE * 1.3):
			continue
		var d: float = spots.map(func(q): return c.distance_to(q)).min()
		if d > best:
			best = d
			at = c
	if best < 0.0:
		return "no place aboard out of every drone's sight"
	arena._put_on_foot(pid, foe.ship_id, at)
	arena._sync_crew.rpc(arena.crew)
	await get_tree().create_timer(0.8).timeout
	_snap("drones_left", size)
	var row: String = said.call()
	if not "RED CREW ABOARD: %d. Shoot them, then take the " % DronesLeft.places(arena, foe).size() in row or over.drone_said != "" or over.arrows_drawn != 0:
		return "%d of the crew aboard: the row says '%s', and there is an arrow '%s' (%d drawn)" % [seats.size(), row, over.drone_said, over.arrows_drawn]
	var clicks: Array = ctl.walk_info.get("acts", []).filter(func(q): return q[0] == "CLICK")
	if clicks.size() != 1 or not str(clicks[0][1]).begins_with("shoot") or "crew" in str(clicks[0][1]):
		return "only bots aboard, and the key row reads %s" % [clicks]
	# A watch drone among them is counted, its place never told.
	var bay: int = range(foe.types.size()).filter(func(i): return Defs.family(foe.types[i]) in ["cargo", "o2", "scanner", "medbay"] and foe.hp[i] > 0.0).front()
	var was: String = foe.types[bay]
	foe.types[bay] = "drones_watch"
	foe.house_drones = {bay: {"kind": "watch", "hp": 90.0, "at": spots[0], "yaw": 0.0, "job": "", "foe": 0, "aim": 0.0}}
	if BayDrones.running(foe, bay):
		var both := DronesLeft.row(arena, foe, at)
		if not both.contains("RED CREW ABOARD: ") or not both.contains(", WATCH DRONE: 1. Shoot them, then take the "):
			return "bots and a watch drone: the row says '%s'" % both
	else:
		return "the watch bay does not run: %s" % BayDrones._off(foe, bay)
	foe.house_drones = {}
	foe.types[bay] = was
	foe.drones_down = PackedStringArray(seats.slice(1))
	await get_tree().create_timer(0.3).timeout
	_snap("last_of_the_crew", size)
	# Pointed at, a broken system of theirs gives you nothing to mend and names nobody.
	var hurt: int = range(foe.types.size()).filter(func(i): return Defs.family(foe.types[i]) == "medbay").front()
	var full: float = foe.hp[hurt]
	foe.hp[hurt] = 0.0
	await get_tree().create_timer(0.4).timeout
	var plates: Array = ctl.ship_bar._sys.map(func(g): return ctl.ship_bar._sys_lines(g).map(func(l): return str(l[0])))
	foe.hp[hurt] = full
	if not plates.any(func(q): return "BROKEN" in q) or plates.any(func(q): return q.any(func(w): return "go there" in w or "crew" in w.replace("CREW DECK", "").to_lower() or "nobody" in w)):
		return "pointed at, the enemy's systems say %s" % [plates]
	if not said.call().begins_with(DronesLeft.LAST + ": ") or not over.drone_said.begins_with(DronesLeft.LAST) or over.arrows_drawn != 1:
		return "one of the crew aboard: the row says '%s', the arrow '%s' (%d drawn)" % [said.call(), over.drone_said, over.arrows_drawn]
	# A player comes aboard, dies, is gone: with nobody else there, with the last of
	# the crew and with all of them the screen stays word for word the same.
	foe.set_meta("crew_rule", false)   # their crew stays when the player comes
	var bad := ""
	var all_words := func() -> Array:
		return [hud.rows_drawn.map(func(r): return r[0]), over.drone_said, over.arrows_drawn, ctl.walk_info.get("acts", []),
			ctl.ship_bar._sys.map(func(g): return [g.name, g.word, g.off, g.state]), ctl.ship_bar._crew.map(func(e): return e.name),
			range(foe.types.size()).filter(func(i): return foe.interior != null and foe.interior.room_off(i))]
	for down in [PackedStringArray(), PackedStringArray(seats.slice(1)), PackedStringArray(foe.seats())]:
		foe.drones_down = down
		foe.remove_meta("bots_gone")
		var words := []
		for who: String in ["nobody", "a player", "a player at a gun", "a dead player", "nobody again"]:
			arena.crew.erase(9901)
			arena.avatar_pos.erase(9901)
			if "player" in who:
				arena.crew[9901] = {"team": foe.team, "ship": 0, "seat": "", "walk": foe.ship_id, "hp": Defs.CREW_HP, "dead": 9.0 if "dead" in who else 0.0, "carry": 0, "item": {}}
				arena.avatar_pos[9901] = [foe.ship_id, spots[0], 0.0]
			if who == "a player at a gun":
				arena.crew[9901].merge({"ship": foe.ship_id, "seat": seats[-1], "walk": 0}, true)
				arena.avatar_pos.erase(9901)
			await get_tree().create_timer(0.6).timeout
			words.append(all_words.call())
			var left: int = 0 if down.size() == foe.seats().size() else seats.size() - down.size()
			if bad == "" and not said.call().begins_with(["", DronesLeft.LAST][left] if left < 2 else "RED CREW ABOARD: %d." % left) or left == 0 and said.call() != "":
				bad = "%s aboard, %d of the crew left: the row says '%s'" % [who, left, said.call()]
			if who == "a player":
				_snap("person_aboard_%d" % down.size(), size)
			if bad == "" and words[-1] != words[0]:
				bad = "%s aboard, %d of the crew dead: the screen says %s, with nobody %s" % [who, down.size(), words[-1], words[0]]
	foe.remove_meta("crew_rule")
	arena.crew.erase(9901)
	arena.avatar_pos.erase(9901)
	foe.drones_down = PackedStringArray(foe.seats())
	await get_tree().create_timer(0.2).timeout
	if bad == "" and (said.call() != "" or over.drone_said != ""):
		bad = "none of the crew left, and still '%s' / '%s'" % [said.call(), over.drone_said]
	foe.drones_down = PackedStringArray()
	foe.remove_meta("bots_gone")
	arena._put_in_seat(multiplayer.get_unique_id(), me.ship_id, "gun1")   # nobody changes ships by a click in a fight
	await get_tree().create_timer(0.4).timeout
	return bad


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
	# Without a pilot it is off, and nothing is promised.
	arena.crew[9001] = {"team": me.team, "ship": me.ship_id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	await _frames(12)
	for e in [[0.0, "", ""], [90.0, "SHIELD HALVES IT", "HALVED"], [250.0, "SHIELD STOPS IT", "STOPPED"]]:
		for i in foe.types.size():
			foe.hp[i] = foe.max_hp[i]
		foe.fires.clear()   # an older cut still burning is not this one
		for k in foe.shield_arc_hp.size():
			foe.shield_arc_hp[k] = e[0]
			foe._arc_delay[k] = 99.0
		me.cooldown[g] = 0.0
		await _frames(12)
		# The shield may cover only a part of the 12 m: then the line and the plate say that.
		var part: String = str(e[1]).trim_suffix("IT") + "A PART"
		var line: String = _head()
		var partly: bool = e[1] != "" and line.contains(part)
		if line.contains("SHIELD") != (e[1] != "") or (e[1] != "" and not partly and not line.contains(e[1])):
			return "%d shield in the way, the line reads '%s'" % [e[0], line]
		if ctl._cut_line.drawn.is_empty():
			return "no cut line over the target"
		var cl: Array = ctl._cut_line.drawn[0]
		if not Clarity.bracket_now().grow(30.0).has_point((cl[0] + cl[1]) * 0.5):
			return "the cut line at %s is not on the target %s" % [cl, Clarity.bracket_now()]
		_snap("halberd_%d" % e[0], size)
		var hp0: float = Array(foe.hp).reduce(func(a, b): return a + b, 0.0)
		ctl.hit_words._rows.clear()
		# With the aim help a click gets: the line reckons with it too.
		var dir: Vector3 = me._assist(Gunnery.fire_dir(me, g, ctl._aim_dir(me)), me.global_transform * me.cell_pos(g), Defs.WEAPONS.halberd, Defs.AIM_ASSIST, arena, "", true)
		ShipSystems.fire_special(me, g, dir, arena)
		await _frames(3)
		var lost: float = hp0 - Array(foe.hp).reduce(func(a, b): return a + b, 0.0)
		if (lost > 5.0) == (e[1] == "SHIELD STOPS IT" and not partly):
			return "promised '%s', the hull lost %d" % [e[1], lost]
		var said: String = str(ctl.hit_words._rows)
		if e[2] != "" and not said.contains(("PARTLY " if partly else "") + "%s BY THE SHIELD" % e[2]):
			return "after the shot the plate says %s" % said
		_snap("halberd_%d_after" % e[0], size)
		await get_tree().create_timer(1.0).timeout
	return ""


## The pilot a Halberd winds up at reads it 3 s ahead: the INCOMING line, and
## in the world a line from the gun and one where the cut will be.
func _aimed(size: Vector2i) -> String:
	var g: int = foe.types.find("halberd")
	var line: Node = arena.find_child("WindLine", false, false)
	foe._wind_t = {g: Defs.HALBERD_WIND}
	await _frames(6)
	for at in [2.4, 0.6]:
		var t0 := Defs.game_time()
		while float(foe.wind[0] if not foe.wind.is_empty() else 0.0) > at and Defs.game_time() - t0 < 4.0:
			await get_tree().process_frame
		await _frames(1)
		if not ctl._incoming.text.begins_with("INCOMING  1 halberd ") or not ctl._incoming.text.replace("\n", ": ").ends_with(" s: turn a shield to it"):
			return "%.1f s before the cut the pilot reads '%s' (wind %s, shields %s)" % [at, ctl._incoming.text, foe.wind, me.shield_arc_hp]
		if line == null or line.drawn != 2:
			return "no line from the Halberd to the spot it will cut"
		if line.cut_at.size() < 4:
			return "the cut is marked at %d points" % line.cut_at.size()
		for q: Vector3 in line.cut_at:   # on the ship or its shield, not in empty space
			if q.distance_to(me.global_position) > me.radius * 1.6 or (me.shield_blocks(foe.global_position, me.global_position).is_empty() and me.hull_entry(q - (foe.global_position - q).normalized() * -0.5, q - (foe.global_position - q).normalized() * 3.0) == null):
				return "the cut mark floats %.0f m from the ship's middle" % q.distance_to(me.global_position)
		_snap("aimed_%d" % roundi(at * 10.0), size)
	if size == SIZES[0]:
		await _outside()
	await get_tree().create_timer(1.6).timeout
	if ctl._incoming.text != "" or line.drawn != 0:
		return "the cut is done, and the warning stays: '%s'" % ctl._incoming.text
	return ""


## The same from outside: line, cut and ship in one picture; behind a shield and without.
func _outside() -> void:
	var g: int = foe.types.find("halberd")
	var cam := Camera3D.new()
	cam.far = 20000.0
	arena.add_child(cam)
	var layers := get_tree().root.find_children("*", "CanvasLayer", true, false).filter(func(n): return n.visible)
	var arcs: Array = Array(me.shield_arc_hp)
	for with in [false, true]:
		foe._wind_t = {g: 1.2}
		for i in arcs.size():
			me.shield_arc_hp[i] = me.shield_arc_max[i] if with and "shield_arc_max" in me else (arcs[i] if with else 0.0)
		for n in layers:
			n.visible = false
		ctl._split.set_process(false)
		ctl.set_process(false)
		get_viewport().disable_3d = false
		cam.make_current()
		var to: Vector3 = (foe.global_position - me.global_position).normalized()
		cam.global_position = me.global_position + to * 38.0 + to.cross(Vector3.UP) * 24.0 + Vector3(0, 17, 0)
		cam.look_at(me.global_position + to * 8.0)
		await _frames(5)
		_snap("aimed_outside_shield" if with else "aimed_outside", SIZES[0])
		get_viewport().disable_3d = true
		for n in layers:
			n.visible = true
		ctl._split.set_process(true)
		ctl.set_process(true)
		foe._wind_t = {}
		await _frames(4)
	cam.queue_free()


func _hack(size: Vector2i) -> String:
	var g: int = me.types.find("probe")
	for s in [me, foe]:
		s.hacks = {}
		s.set_meta("hack_rest", {})
	var th: int = foe.types.find("thruster")
	ShipSystems.hack(arena, foe, th, {"weapon": "probe", "owner": me.ship_id, "team": me.team, "seat": "helm"})
	th = foe.hacks.keys()[0]
	var part := Clarity.part_name(foe.types[th]).to_upper()
	await _frames(20)
	_snap("hack_on", size)
	if not OffMarks.status(foe).begins_with(part + " HACKED ") or not str(ctl._volley_bar.tiles_now.get(g, "")).contains("HACK"):
		return "part off: the window says '%s', the tile '%s'" % [OffMarks.status(foe), ctl._volley_bar.tiles_now.get(g)]
	foe.hacks[th][6] = 0.0
	foe.set_meta("hack_rest", {})
	me.cooldown[g] = 0.0
	await _frames(20)
	_snap("hack_ready", size)
	if OffMarks.status(foe) != "" or not str(ctl._volley_bar.tiles_now.get(g, "")).contains("CLICK: HACK"):
		return "between pulses: the window says '%s', the tile '%s'" % [OffMarks.status(foe), ctl._volley_bar.tiles_now.get(g)]
	if ShipSystems.hack_pulse(me, arena) != ShipSystems.PULSED or foe.is_online(th):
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

func _key(down: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = KEY_K
	e.keycode = KEY_K
	e.pressed = down
	Input.parse_input_event(e)


func _sum(s: Node) -> float:
	return Array(s.hp).reduce(func(a, b): return a + b, 0.0)


## Charges and the ram spike: both sides, the pilot and someone on foot.
func _touch(size: Vector2i) -> String:
	_flying = false
	# --- The hold, stopped in time.
	await _frames(10)
	var hp0 := _sum(me)
	_key(true)
	await get_tree().create_timer(1.0).timeout
	_snap("charge_hold", size)
	var tile := str(ctl._volley_bar.tiles_now.get(-1, ""))
	var n := ShipSystems.crew_in_blast(me, arena)
	if not _head().begins_with("[K] HOLD 7 s more") or not tile.begins_with("%d CHARGES" % me.count_alive("charge")) or tile.contains("IN THE BLAST") != (n > 0):
		return "holding K reads '%s' / '%s' with %d in reach" % [_head(), tile, n]
	if me.charge_hold < 0.5:
		return "the hold is not synced (%.1f)" % me.charge_hold
	_key(false)
	await _frames(6)
	if me.charge_hold > 0.0 or _head().begins_with("[K]") or _sum(me) < hp0 - 5.0:
		return "let go, and it does not stop"
	# --- On foot beside the charge (someone else holds K).
	var pid := multiplayer.get_unique_id()
	arena.request_stand()
	await get_tree().create_timer(1.6).timeout
	if arena.crew[pid].walk != me.ship_id:
		return "could not stand up"
	_arm = 1.0
	await _frames(20)
	_snap("charge_foot", size)
	var near := ShipSystems.charge_near(me, ctl._walk_pos)
	if not _danger_said():
		return "%.1f m from a held charge and no warning" % near
	var plate: Rect2 = ctl.walk_hud.run_drawn
	if absf(plate.get_center().x - ctl.walk_hud.get_viewport_rect().size.x / 2.0) > 2.0 or plate.end.y > ctl.walk_hud.get_viewport_rect().size.y * 0.4:
		return "RUN stands at %s, not where the eye is" % plate
	if ctl._crew_overlay.ring_drawn < 40:
		return "no ring on the floor (%d points)" % ctl._crew_overlay.ring_drawn
	_arm = 0.0
	await _frames(20)
	if _danger_said() or ctl._crew_overlay.ring_drawn > 0:
		return "the pilot let go, and it still says RUN"
	# Stunned: nothing offers a key, no arrow either (builder's find).
	ctl._walk_pos += Vector3(0, 0, me.CELL * 1.6)
	await _frames(20)
	var offered: String = ctl._crew_overlay.job_said
	arena.stun_person(pid, 1.5)
	await _frames(6)
	_snap("stunned_foot", size)
	if ctl._crew_overlay.job_said != "":
		return "stunned, and an arrow says '%s'" % ctl._crew_overlay.job_said
	if offered == "":
		return "no arrow to test the stun on"
	await get_tree().create_timer(1.8).timeout
	arena.request_seat(me.ship_id, "helm")
	await get_tree().create_timer(1.0).timeout
	# --- The ram run: too slow, a hit that is said, a miss that is said.
	for e in [[5.0, 0.0, "TOO SLOW", "ram_slow"], [16.0, 0.0, "HITS", "ram_hits"], [16.0, 8.0, "MISSES", "ram_miss"]]:
		_ram_at(me, foe, 50.0, e[0], e[1])
		await _frames(6)
		_snap(e[3], size)
		var w: String = ctl._volley_label.text
		if not w.contains("RAM  ") or not w.contains(e[2]):
			return "at %d m/s, %d m/s sideways, the pilot reads '%s'" % [e[0], e[1], w]
		if ctl._ram_bar.drawn.size.x <= 0.0 or ctl._ram_bar.drawn.intersects(Clarity.status_block):
			return "the ram bar lies on its words"
	_ram_at(me, foe, 12.0, 16.0, 0.0)
	var foe0 := _sum(foe)
	for k in 240:
		await get_tree().physics_frame
		if _sum(foe) <= foe0 - 20.0:
			break   # it has hit: a slow machine need not wait out the rest
	_flying = false
	if _sum(foe) > foe0 - 20.0:
		return "HITS, and the hull lost nothing"
	for s in [me, foe]:
		for i in s.hp.size():
			s.hp[i] = s.max_hp[i]
	if size != SIZES[-1]:   # the blast throws the pilot out: only at the end
		return ""
	_key(true)
	foe.global_position = me.global_position - me.global_basis.z * 90.0
	await get_tree().create_timer(Defs.DETONATE_HOLD + 0.6).timeout
	_snap("charge_armed", size)
	var ready := _head()
	if ctl._detonates != 0 or me.count_alive("charge") == 0 or ready != "[K] ARMED · let go: detonate" or not str(ctl._volley_bar.tiles_now.get(-1, "")).contains("AT THE TOUCH"):
		return "K held to the end reads '%s', %d charges left" % [ready, me.count_alive("charge")]
	_key(false)
	await _frames(6)
	if ctl._detonates == 0:
		return "K held to the end, and nothing blew"
	await get_tree().create_timer(1.0).timeout
	return ""


func _danger_said() -> bool:
	return ctl.walk_hud.run_drawn.size.x > 300.0


## a flies nose first at b, gap metres between the hulls.
func _ram_at(a: Node, b: Node, gap: float, speed: float, side: float) -> void:
	_flying = true
	var fwd: Vector3 = -a.global_basis.z
	var edge: float = a.radius + b.radius + gap
	b.global_position = a.global_position + fwd * edge
	b.velocity = Vector3.ZERO
	_run = {a: fwd * speed + a.global_basis.x * side, b: Vector3.ZERO}
	for s in [a, b]:
		s.ang_velocity = Vector3.ZERO


## The other side: a spike comes at your ship.
func _rammed(size: Vector2i) -> String:
	foe.look_at_from_position(foe.global_position, me.global_position)
	for e in [[5.0, 5.0, false], [16.0, 150.0, false], [16.0, 20.0, true]]:
		_flying = true
		var fwd: Vector3 = -foe.global_basis.z
		foe.global_position = me.global_position - fwd * (me.radius + foe.radius + e[1])
		_run = {foe: fwd * e[0], me: Vector3.ZERO}
		await _frames(4)
		_snap("rammed_%d_%d" % [e[0], e[1]], size)
		if ctl._incoming.text.contains("RAM") != e[2]:
			return "%d m/s from %d m off reads '%s' (%s)" % [e[0], e[1], ctl._incoming.text, ShipSystems.ram_ahead(foe, arena)]
	var pilot: bool = arena.crew[multiplayer.get_unique_id()].seat == "helm"
	var want: String = "pilot: break sideways" if not pilot else "[A] or [D]  " + ("break sideways" if me.helm_mode == "lock" else "turn away")
	if not ctl._incoming.text.ends_with(" s\n" + want):
		return "a ram comes and the pilot reads '%s'" % ctl._incoming.text
	var said: float = ShipSystems.ram_coming(me, arena)[0]
	var t0 := Defs.game_time()
	foe.set_meta("last_harm", "")
	while not str(foe.get_meta("last_harm", "")).begins_with("rammed") and Defs.game_time() - t0 < 6.0:
		await get_tree().physics_frame
	var took := Defs.game_time() - t0
	_flying = false
	if absf(took - said) > 0.7:
		return "said the ram comes in %.1f s, it took %.1f s" % [said, took]
	for s in [me, foe]:
		for i in s.hp.size():
			s.hp[i] = s.max_hp[i]
	if size != SIZES[-1]:
		return ""
	return await _boarder(size)


## You aboard a ship with charges, while its pilot holds K: how long, and what to do.
func _boarder(size: Vector2i) -> String:
	arena._projectiles.clear()   # nor one on its way already
	var c: int = foe.types.find("charge")
	var near: Vector3i = ShipInterior.nearest_walkable(foe, foe.cells[c])
	var at: Vector3 = ShipInterior.open_spot(foe, near, ShipInterior.tile_center(foe.cells[c]))
	arena._put_on_foot(multiplayer.get_unique_id(), foe.ship_id, at)
	arena._sync_crew.rpc(arena.crew)
	await get_tree().create_timer(1.0).timeout
	_snap("boarder_enters", size)
	# From another room an arrow leads to the nearest charge.
	var helm: Vector3 = ShipInterior.tile_center(ShipInterior.seat_tile(foe, "helm"))
	arena._put_on_foot(multiplayer.get_unique_id(), foe.ship_id, helm)
	arena._sync_crew.rpc(arena.crew)
	await get_tree().create_timer(0.6).timeout
	_snap("boarder_next_room", size)
	if not ctl._crew_overlay.job_said.begins_with("CHARGE: go to it") or ctl._crew_overlay.arrows_drawn != 1:
		return "aboard with charges (%s), the arrow says '%s' (%d drawn)" % [arena.crew[multiplayer.get_unique_id()], ctl._crew_overlay.job_said, ctl._crew_overlay.arrows_drawn]
	# The notice at the top never lies under it, from wherever it points.
	ctl._show_notice("A %s SHOOTS AT YOU: [CLICK] to shoot back, 2 hits" % CrewDrones.word(foe))
	for turn in 8:
		ctl._walk_yaw = turn * PI / 4.0
		await get_tree().create_timer(0.35).timeout
		if turn == 0:
			_snap("boarder_notice", size)
		var note := Clarity.notice_now()
		if note.size.x <= 0.0:
			return "the notice is not there to test the arrow against"
		for q: Array in Clarity._pointers:
			if (q[1] as Rect2).intersects(note):
				_snap("boarder_notice_bad", size)
				return "the arrow to the charge %s lies on the notice %s" % [q[1], note]
	ctl._walk_yaw = 0.0
	arena._put_on_foot(multiplayer.get_unique_id(), foe.ship_id, at)
	arena._sync_crew.rpc(arena.crew)
	await get_tree().create_timer(0.4).timeout
	_aboard = true
	_arm = 1.0
	await _frames(20)
	_snap("boarder_charge", size)
	var want := _charge_words()
	if ctl.walk_hud.run_said != ["HOLD " + Keybinds.label("fix"), "defuse it: calls the blast off"]:
		return "at a charge about to go off the plate offers %s" % [ctl.walk_hud.run_said]
	arena._put_on_foot(multiplayer.get_unique_id(), foe.ship_id, helm)
	arena._sync_crew.rpc(arena.crew)
	await _frames(20)
	_snap("boarder_charge_far", size)
	if ctl.walk_hud.run_said != ["", "go to a CHARGE"]:
		return "a room away from the charge the plate offers %s" % [ctl.walk_hud.run_said]
	var ok := _danger_said() and want.begins_with("CHARGES GO OFF IN %d s\nevery inner door is open" % roundi(Defs.DETONATE_HOLD - 1.0))
	_arm = 0.0
	return "" if ok else "a boarder in a ship about to blow up reads '%s' (plate %s)" % [want, ctl.walk_hud.run_drawn]


func _charge_words() -> String:
	return preload("res://scripts/clarity/walk_hud.gd").charge_words(foe, true)
