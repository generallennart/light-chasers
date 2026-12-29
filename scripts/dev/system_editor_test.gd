extends "res://scripts/dev/galaxies_test.gd"
## Scripted first-timer inside one star system, by mouse and keys only
## (--system-editor-test[=FOLDER for stills]), then one guard per mark: a
## system broken on purpose shows the mark, Fix takes it away, Ctrl+Z brings
## it back. Prints SYSTEM EDITOR PASS/FAIL.

const HAND_WORLDS := [[0.5, 0.3, 1.0, "rock"], [-0.55, 0.3, 1.0, "rock"]]
var _e: SystemEditor


func _wait() -> void:
	await _frames(2)
	var t0 := Time.get_ticks_msec()
	while not _e.ready_now() and Time.get_ticks_msec() - t0 < 60000:
		await _tree.process_frame
	await _frames(2)


func _still(name: String) -> void:
	if _dir == "":
		return
	await RenderingServer.frame_post_draw
	_tree.root.get_texture().get_image().save_png("%s/%s.png" % [_dir, name])


func _at(p: Vector2) -> Vector2:
	return _e.map.get_global_rect().position + _e.on_map(p)


func _button(id: String) -> void:
	await _click(_e.buttons[id].get_global_rect().get_center())


func _hold(at: Vector2, button: MouseButton) -> void:
	await _mouse(at, null)
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = button
		e.pressed = down
		e.position = at
		e.global_position = at
		_tree.root.push_input(e)
		await _frames(1)


func _drag(from: Vector2, to: Vector2, shot := "") -> void:
	await _mouse(from, null)
	await _mouse(from, true)
	for k in 6:
		await _mouse(from.lerp(to, (k + 1) / 6.0), null)
	if shot != "":
		await _still(shot)
	await _mouse(to, false)


## A spot of region k that no small piece covers.
func _body(k: int) -> Vector2:
	var sh: Dictionary = _e.shapes[k]
	for u in SystemEdit.Gen.shape_runs(sh):
		for q in range(1, 40):
			for w in [0.0, 0.5, -0.5]:
				var p := Vector2.from_angle(lerpf(u[0], u[1], q / 40.0)) * minf(float(sh.r) + float(sh.w) * w, 0.95)
				if _e._hit(_e.on_map(p)) == [["region", k], ""]:
					return p
	return Vector2.ZERO


## The first galaxy from 20 on with a neutral protoplanetary system: what lies on
## a map number changes with the generator.
var _fresh_seed := 0
func _fresh() -> Dictionary:
	if _fresh_seed == 0:
		_fresh_seed = 20
		while not _has_disc(GalaxyLib.fresh(_fresh_seed, 4, 2)) and _fresh_seed < 200:
			_fresh_seed += 1
		print("GALAXIES fresh map ", _fresh_seed)
	return GalaxyLib.fresh(_fresh_seed, 4, 2)


func _has_disc(r: Dictionary) -> bool:
	return range(r.systems.size()).any(func(i): return not SystemEdit.is_home(r, i) and str(r.systems[i].type) == "protoplanetary")


func _open(i: int) -> void:
	_p.picked = i
	_p._refresh()
	await _pics()
	await _press("inside")
	await _frames(3)
	_e = _p.inside
	await _wait()


func run(menu: Control, dir: String) -> void:
	_dir = dir
	_tree = menu.get_tree()
	_tree.root.disable_3d = true
	if DisplayServer.get_name() == "headless":
		_tree.root.size = Vector2i(1280, 720)
	await _frames(3)
	seed(5)
	_p = menu._open_galaxies()
	_p.open(_fresh())
	await _frames(3)
	if "--part=sites" in OS.get_cmdline_user_args():
		await _sites()
		printerr("SYSTEM EDITOR %s" % ("PASS" if _fails == 0 else "FAIL (%d)" % _fails))
		_tree.quit(0 if _fails == 0 else 1)
		return
	var free := -1
	for i in _p.recipe.systems.size():
		if free < 0 and not SystemEdit.is_home(_p.recipe, i) and str(_p.recipe.systems[i].type) == "protoplanetary":
			free = i
	# --part=hands, tray, fly, marks1 or marks2: runs side by side are quicker.
	var part := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--part="):
			part = a.trim_prefix("--part=")
	if part in ["", "hands"]:
		await _open(free)
		await _still("1_open")
		await _hands()
		await _homes()
	_p.open(_fresh())   # each part starts from the same untouched galaxy
	await _frames(3)
	if part in ["", "tray"]:
		await _open(free)
		await _tray()
		await _key(KEY_ESCAPE)
		await _frames(3)
		_p.open(_fresh())
	if not part in ["hands", "tray", "fly", "load"]:
		await _guards(free, part)
	if part in ["", "load"]:
		await _under_load()
	if part in ["", "fly"]:
		_p.open(_fresh())   # (the parts before leave another one)
		await _frames(3)
		await _flight(free)
	printerr("SYSTEM EDITOR %s" % ("PASS" if _fails == 0 else "FAIL (%d)" % _fails))
	_tree.quit(0 if _fails == 0 else 1)


func _hands() -> void:
	var before := var_to_str(_p.recipe)
	var a := _body(0)
	await _mouse(_at(a), null)
	await _still("2_hover")
	await _click(_at(a))
	_ok("a click takes a region", _e.held == ["region", 0] and var_to_str(_p.recipe) == before)
	await _still("3_in_hand")
	var r: float = _e.shapes[0].r
	var t0 := Time.get_ticks_msec()
	await _drag(_at(a), _at(a * 0.85), "4_drag")
	_ok("a drag moves it", _e.shapes[0].r < r - 0.05)
	_ok("the map follows the mouse: drawn in %.1f ms" % _e.draw_ms, _e.draw_ms < 30.0)
	t0 = Time.get_ticks_msec()
	await _wait()
	_ok("real clouds after %d ms" % (Time.get_ticks_msec() - t0), _e.ready_now())
	_ok("the recipe has it", _p.recipe.systems[_e.index].has("regions") and absf(_e.shapes[0].r - _p.recipe.systems[_e.index].regions[0].r) < 0.002)
	var w: float = _e.shapes[0].w
	for k in 3:
		await _hold(_at(_body(0)), MOUSE_BUTTON_WHEEL_UP)
	var steps := _e._steps
	var t1 := Time.get_ticks_msec()
	while _e._wheel_left > 0.0 and Time.get_ticks_msec() - t1 < 5000:
		await _tree.process_frame
	await _wait()
	_ok("three wheel turns: thicker, one Undo step", absf(_e.shapes[0].w - w - 0.06) < 0.002 and _e._steps == steps + 1)
	# A click survives a check that gets ready between press and release.
	var fat: float = _e.shapes[0].w
	var btn: Button = _e.buttons.thin
	for down in [true, false]:
		var ev := InputEventMouseMotion.new()
		ev.position = btn.get_global_rect().get_center()
		Input.parse_input_event(ev)
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = down
		click.position = ev.position
		Input.parse_input_event(click)
		await _tree.process_frame
		await _tree.process_frame
		if down:
			_e._refresh()
			await _tree.process_frame
	_ok("a refresh between press and release loses no click", _e.shapes[0].w < fat - 0.01)
	while _e._wheel_left > 0.0:
		await _tree.process_frame
	await _wait()
	_e.undo()
	await _wait()
	# Gaps and ends.
	var gaps: int = _e.shapes[0].gaps.size()
	await _button("gap")
	await _wait()
	_ok("Open a gap", _e.shapes[0].gaps.size() == gaps + 1)
	var h := "gap%d" % gaps
	var g: Vector2 = _e.handles(0)[h]
	await _drag(_at(g), _at(g.rotated(0.4)), "5_gap")
	await _wait()
	_ok("a gap slides", absf(angle_difference(_e.shapes[0].gaps[gaps][0], g.angle() + 0.4)) < 0.05)
	await _hold(_at(_e.handles(0)[h]), MOUSE_BUTTON_RIGHT)
	await _wait()
	_ok("right-click closes a gap", _e.shapes[0].gaps.size() == gaps)
	await _button("half")
	await _wait()
	_ok("Half", absf(_e.shapes[0].to - _e.shapes[0].from - PI) < 0.01)
	var end: Vector2 = _e.handles(0)["to"]
	await _drag(_at(end), _at(end.rotated(0.5)))
	await _wait()
	_ok("an end pulls it longer", absf(_e.shapes[0].to - _e.shapes[0].from - PI - 0.5) < 0.05)
	await _still("6_half")
	await _button("kind_nebula_ion")
	await _wait()
	_ok("made of something else", str(_e.shapes[0].kind) == "nebula_ion" and _e.s.features.any(func(f): return str(f.kind) == "nebula_ion"))
	# The small things.
	var world: Array = _e.pieces().filter(func(p): return p[0] == "world")[0]
	var from := _e.spot(world)
	await _drag(_at(from), _at(from.rotated(0.5) * 0.9), "7_world")
	await _wait()
	_ok("a world moves", _e.spot(world).distance_to(from.rotated(0.5) * 0.9) < 0.02 and Vector2(_e.s.planets[world[1]][0].x, _e.s.planets[world[1]][0].z).distance_to(_e.spot(world) * SystemEdit.Gen.radius_of(_e.s)) < 200.0)
	var big: float = _e.s.planets[world[1]][1]
	await _hold(_at(_e.spot(world)), MOUSE_BUTTON_WHEEL_UP)
	while _e._wheel_left > 0.0:
		await _tree.process_frame
	await _wait()
	_ok("the wheel makes it larger", _e.s.planets[world[1]][1] > big * 1.05)
	var gate: Array = _e.pieces().filter(func(p): return p[0] == "gate")[0]
	from = _e.spot(gate)
	await _drag(_at(from), _at(from.rotated(0.3) * 0.7))
	await _wait()
	_ok("a gate slides on the rim", absf(_e.spot(gate).length() - from.length()) < 0.01 and absf(angle_difference(_e.spot(gate).angle(), from.angle() + 0.3)) < 0.05)
	var ore: Array = _e.pieces().filter(func(p): return p[0] == "ore" and _e._hit(_e.on_map(_e.spot(p)))[0] == p)[0]
	from = _e.spot(ore)
	await _drag(_at(from), _at(from * 0.8))
	await _wait()
	_ok("ore moves", _e.spot(ore).distance_to(from * 0.8) < 0.02)
	await _hold(_at(_e.spot(gate)), MOUSE_BUTTON_RIGHT)
	_ok("a gate stays, and it says so", _e.status.contains("not removed"))
	var nests := _e.pieces().filter(func(p): return p[0] == "nest")
	if not nests.is_empty():
		await _hold(_at(_e.spot(nests[0])), MOUSE_BUTTON_RIGHT)
		await _wait()
		_ok("right-click removes a nest", _e.s.nests.size() == nests.size() - 1)
	var regions: int = _e.shapes.size()
	await _hold(_at(_body(0)), MOUSE_BUTTON_RIGHT)
	await _wait()
	_ok("right-click removes a region", _e.shapes.size() == regions - 1)
	var after := var_to_str(_p.recipe)
	var n := _e._steps
	while _e._steps > 0:
		await _key(KEY_Z, true)
	_ok("Ctrl+Z %d times: as it was" % n, var_to_str(_p.recipe) == before)
	await _key(KEY_Z, true)
	_ok("and no further back from in here", var_to_str(_p.recipe) == before)
	for k in n:
		await _key(KEY_Y, true)
	_ok("Ctrl+Y: all again", var_to_str(_p.recipe) == after)
	await _wait()
	await _key(KEY_ESCAPE)
	await _frames(3)
	_ok("Esc goes back to the galaxy, which stays open", not is_instance_valid(_p.inside) and is_instance_valid(_p) and _p.is_inside_tree())
	var made := var_to_str(_p.recipe.systems[_p.picked])
	await _press("teams2")
	_ok("2 teams again: nothing happens", var_to_str(_p.recipe) == after)
	await _press("roll")
	_ok("ROLL SYSTEMS leaves a system changed inside alone", _p.kept.has(_p.picked) and var_to_str(_p.recipe.systems[_p.picked]) == made and var_to_str(_p.recipe) != after)
	_p.undo()
	var code := GalaxyLib.from_code(GalaxyLib.to_code(_p.recipe))
	_ok("the changes travel in the code", code[1] == "" and var_to_str(code[0].systems[_p.picked].regions) == var_to_str(_p.recipe.systems[_p.picked].regions))


## New pieces from the tray, and rolled ones taken away.
func _tray() -> void:
	var before := var_to_str(_p.recipe)
	for k in _e.shapes.size():   # the mouse rests where the last region was
		await _hold(_at(_body(0)), MOUSE_BUTTON_RIGHT)
		await _wait()
	_ok("all regions gone, nothing left under the mouse", _e.shapes.is_empty() and (_e._over.is_empty() or _e._over[0] != "region"))
	await _key(KEY_Z, true)
	await _wait()
	var world: Array = _e.pieces().filter(func(p): return p[0] == "world")[0]
	_e.held = []
	_e._refresh()
	await _frames(2)
	await _button("add_belt")
	await _mouse(_at(Vector2(0.0, -0.8)), null)
	await _still("8_carry")
	await _click(_at(Vector2(0.0, -0.8)))
	await _wait()
	_ok("a new rock ring", _e.shapes.size() == 2 and str(_e.shapes[1].kind) == "belt" and absf(_e.shapes[1].r - 0.8) < 0.02)
	# A nest on a nest lands beside it; a cloud held past the rim lies where it is drawn.
	var kept_now := var_to_str(_p.recipe)
	for k in 2:
		_e.held = []
		_e._refresh()
		await _frames(2)
		await _button("add_nest")
		await _click(_at(Vector2(-0.55, 0.0)))
		await _wait()
	_e.held = []
	_e._refresh()
	await _frames(2)
	var ns: Array = _e.places.nests.slice(-2)
	_ok("two nests at one click spot stand apart", Vector2(ns[0][0], ns[0][1]).distance_to(Vector2(ns[1][0], ns[1][1])) > 0.08)
	_ok("and the page counts them", _e.find_children("*", "Label", true, false).any(func(l): return l.text == "%d pirate nests" % _e.places.nests.size()))
	var had: int = _e.shapes.size()
	await _button("add_cloud")
	await _click(_at(Vector2(0.0, 1.03)))
	await _wait()
	_ok("a cloud just past the rim is laid inside", _e.shapes.size() == had + 1 and _e.shapes[-1].r + _e.shapes[-1].w <= 1.001)
	while var_to_str(_p.recipe) != kept_now and _e._steps > 0:
		_e.undo()
		await _wait()
	# (A system without a world to stand on gets a dwarf planet for the landing
	# site; it goes when a better world is there, so only these are counted.)
	var oceans := func() -> int: return _e.s.planets.filter(func(q): return str(q[3]) == "ocean").size()
	var worlds: int = oceans.call()
	_e.held = []
	await _key(KEY_3)
	await _click(_at(Vector2(0.4, 0.3)))
	await _wait()
	await _button("world_ocean")
	await _wait()
	_ok("a new ocean world", oceans.call() == worlds + 1 and _e.held == ["more_world", 0])
	await _still("8_world")
	await _drag(_at(Vector2(0.4, 0.3)), _at(Vector2(0.3, 0.45)))
	await _wait()
	_ok("it moves like the others", _e.spot(["more_world", 0]).distance_to(Vector2(0.3, 0.45)) < 0.02)
	await _hold(_at(_e.spot(world)), MOUSE_BUTTON_RIGHT)
	await _wait()
	_ok("a rolled world goes, the new one stays", not world in _e.pieces() and ["more_world", 0] in _e.pieces() and _e.spot(["more_world", 0]).distance_to(Vector2(0.3, 0.45)) < 0.02 and str(_e.s.planets[-1][3]) == "ocean")
	await _key(KEY_4)
	await _click(_at(Vector2(-0.3, 0.5)))
	await _wait()
	await _button("rich")
	await _wait()
	_ok("a new rich ore field", bool(_e.s.pockets[-1].rich) and _e.ore_kind(["more_ore", 0])[1])
	_e.held = []
	if _e.no_more("station") == "":
		await _key(KEY_5)
		await _click(_at(Vector2(-0.45, -0.2)))
		await _wait()
		_ok("a new exchange", _e.s.has("station") and _e.spot(["station", 0]).distance_to(Vector2(-0.45, -0.2)) < 0.02)
		await _hold(_at(Vector2(-0.45, -0.2)), MOUSE_BUTTON_RIGHT)
		await _wait()
		_ok("and gone again", not _e.s.has("station"))
	var nests: int = _e.s.nests.size()
	await _key(KEY_6)
	await _click(_at(Vector2(0.55, -0.3)))
	await _wait()
	_ok("a new nest", _e.s.nests.size() == nests + 1)
	await _key(KEY_1)
	await _key(KEY_ESCAPE)
	_ok("Esc puts a piece back first", is_instance_valid(_e) and _e._carry == "")
	# Another nest hard beside it: the names step apart (vision, 23 Dec).
	await _key(KEY_6)
	await _click(_at(Vector2(0.62, -0.36)))
	await _wait()
	var lie := 0
	for a in _e.name_boxes.size():
		for b in a:
			lie += int(_e.name_boxes[a].intersects(_e.name_boxes[b]))
	_ok("%d names, %d lie on another" % [_e.name_boxes.size(), lie], _e.name_boxes.size() > 4 and lie == 0)
	await _still("8_all")
	while _e._steps > 0:
		await _key(KEY_Z, true)
	_ok("Ctrl+Z: as it was", var_to_str(_p.recipe) == before)


## A rolled galaxy and which of its systems has a site on a world, one world
## that can't have it and another that could: the first such on the map, there,
## a little further round, and for worlds put in by hand (HAND_WORLDS). Looked
## for: every change to the maps moves them.
func _site_map() -> Array:
	for sd in range(65, 95):   # few maps have it all; on 65 it did on 25 Dec 2026, a look takes 0.5 s
		var r := GalaxyLib.fresh(sd, 4, 2)
		for i in 4:
			if SystemEdit.is_home(r, i):
				continue
			var seen := SystemEdit.look(r, i)
			var s: Dictionary = seen.s
			if s.sites.is_empty() or not seen.bases.values().any(func(b): return int(b[0]) < 0):
				continue
			var can: Array = seen.bases.keys().filter(func(w): return int(seen.bases[w][0]) >= 0 and int(seen.bases[w][0]) != int(s.sites[0].world))
			if can.is_empty() or int(seen.bases[can[0]][0]) != int(can[0]):
				continue
			var at: Vector3 = s.planets[can[0]][0] / GalaxyGen.radius_of(s)
			var on := SystemEdit.with_place(r, i, "site", "", str(s.world_ids[can[0]]))
			on = SystemEdit.with_world_at(on, i, s, can[0], Vector2(at.x, at.z).rotated(-0.12))
			if not _site_on(on, i, can[0]):
				continue
			var more := SystemEdit.with_place(r, i, "more_worlds", "", HAND_WORLDS)
			if _site_on(SystemEdit.with_place(more, i, "site", "", "+1"), i, s.world_ids.size() + 1):
				print("GALAXIES sites on seed %d, system %d" % [sd, i])
				return [r, i]
	return []


func _site_on(r: Dictionary, i: int, w: int) -> bool:
	var s: Dictionary = SystemEdit.look(r, i).s
	return s.sites.size() == 1 and int(s.sites[0].world) == w


## Landing sites: chosen, carried along, lost, taken away, given back.
func _sites() -> void:
	var map := _site_map()
	_ok("a galaxy with a system to choose in", not map.is_empty())
	if map.is_empty():
		return
	_p.open(map[0])
	await _frames(3)
	await _open(map[1])
	var before := var_to_str(_p.recipe)   # with what the pictures have written into it
	var on := func() -> Array: return _e.s.sites.map(func(si): return int(si.world))
	var fit: Array = _e.pieces().filter(func(p): return not _e.base_words(p).is_empty() and _e.base_words(p)[1])
	var not_fit: Array = _e.pieces().filter(func(p): return not _e.base_words(p).is_empty() and str(_e.base_words(p)[0]).begins_with("No base"))
	_ok("the map shows the site", ["site", 0] in _e.pieces() and _e._hit(_e._sign_at(0) + Vector2(0, -6))[0] == ["site", 0])
	_ok("a world that could have it, and one that says why not", not fit.is_empty() and not not_fit.is_empty())
	if fit.is_empty() or not_fit.is_empty():
		return
	await _mouse(_at(_e.spot(not_fit[0])), null)
	await _still("sites_1_why_not")
	await _click(_at(_e.spot(not_fit[0])))
	_ok("no button on a world without room", _e.held == not_fit[0] and not (is_instance_valid(_e.buttons.get("site_here")) and _e.buttons.site_here.is_inside_tree()))
	await _mouse(_at(_e.spot(fit[0])), null)
	await _still("sites_2_can")
	await _click(_at(_e.spot(fit[0])))
	await _still("sites_3_in_hand")
	var was: Array = on.call()
	await _button("site_here")
	await _wait()
	_ok("the button moves the site here", on.call() != was and on.call().size() == 1 and _e._site_world(0) == fit[0] and not _e.base_words(fit[0])[1])
	await _still("sites_4_moved")
	var code := GalaxyLib.from_code(GalaxyLib.to_code(_p.recipe))
	_ok("the choice travels in the code", code[1] == "" and code[0].systems[map[1]].places.site == str(fit[0][1]))
	var from := _e.spot(fit[0])
	await _drag(_at(from), _at(from.rotated(-0.12)))
	await _wait()
	_ok("the site goes along with its world", _e._site_world(0) == fit[0] and _e.spot(["site", 0]).distance_to(_e.spot(fit[0])) < 0.05)
	# Into the star with it: a mark, and Fix.
	await _drag(_at(_e.spot(fit[0])), _at(_e.spot(fit[0]).normalized() * 0.02))
	await _wait()
	var k := -1
	for q in _e.marks.size():
		if str(_e.marks[q].kind) == "site_lost":
			k = q
	_ok("a base can't stand there any more, and a mark says so", k >= 0)
	await _still("sites_5_mark")
	# Every world in there: many marks at one spot stand in a row, none on another (vision 24 Dec).
	var steps := _e._steps
	for w in _e.pieces_of_worlds():
		if _e.spot(w).length() > 0.1:
			_e.held = w
			_e._put("worlds", str(w[1]), [0.02, 0.01, 1.0])
			_e._commit("Moved")
	await _wait()
	await _mouse(_at(Vector2(0.0, 0.9)), null)
	await _still("sites_5b_crowd")
	var touch := 0
	for a in _e._mark_hits.size():
		for b in a:
			touch += int((_e._mark_hits[a][0] as Rect2).grow(-3.0).intersects((_e._mark_hits[b][0] as Rect2).grow(-3.0)))
	_ok("%d marks at the star, %d touch" % [_e._mark_hits.size(), touch], _e._mark_hits.size() >= 4 and touch == 0)
	while _e._steps > steps:
		_e.undo()
	await _wait()
	if k >= 0:
		await _button("fix%d" % k)
		await _wait()
		_ok("Fix: the game picks again", not _e.places.has("site") and _e.marks.all(func(m): return str(m.kind) != "site_lost"))
	await _hold(_e.map.get_global_rect().position + _e._sign_at(0) + Vector2(0, -6), MOUSE_BUTTON_RIGHT)
	await _wait()
	_ok("right-click takes the site away", _e.s.sites.is_empty() and not ["site", 0] in _e.pieces() and _e.places.get("site", "") == "none")
	await _still("sites_6_none")
	await _button("site_by_game")
	await _wait()
	_ok("the game picks one again", _e.s.sites.size() == 1)
	while _e._steps > 0:
		await _key(KEY_Z, true)
	_ok("Ctrl+Z: as it was", var_to_str(_p.recipe) == before)
	await _wait()
	await _key(KEY_ESCAPE)
	await _frames(3)
	# A choice goes with a world added by hand, also when another one before it goes.
	await _open(map[1])
	_e.places["more_worlds"] = HAND_WORLDS.duplicate(true)
	_e._change(_e._with_places(false), "")
	await _wait()
	_e.held = ["more_world", 1]
	_e.site_here()
	await _wait()
	_ok("on a world added by hand", _e._site_world(0) == ["more_world", 1])
	_e.remove(["more_world", 0])
	await _wait()
	_ok("the world before it goes, the site stays", _e.places.site == "+0" and _e._site_world(0) == ["more_world", 0])
	_e.remove(["more_world", 0])
	await _wait()
	_ok("its world goes, the game picks again", not _e.places.has("site") and _e.s.sites.size() == 1)
	await _key(KEY_ESCAPE)
	await _frames(3)
	await _open(int(_p.recipe.homes[0]))
	var home: Array = _e.pieces().filter(func(p): return p[0] == "site")
	_ok("a home shows its own site", home.size() == _e.s.homes.size())
	await _hold(_e.map.get_global_rect().position + _e._sign_at(0) + Vector2(0, -6), MOUSE_BUTTON_RIGHT)
	_ok("it stays, and says so", _e.status.contains("it stays") and _e.places.get("site", "") == "")
	await _still("sites_7_home")
	await _key(KEY_ESCAPE)
	await _frames(3)
	_p.open(GalaxyLib.fresh(58, 4, 2))   # a magnetar without worlds: a dwarf planet stands in
	await _frames(3)
	await _open(3)
	_ok("the dwarf planet is no piece of its own", str(_e.s.planets[-1][3]) == "dwarf" and _e.pieces_of_worlds().size() == _e._world_ids().size() and _e._site_world(0).is_empty())
	await _click(_e.map.get_global_rect().position + _e._sign_at(0) + Vector2(0, -6))
	await _still("sites_8_dwarf")
	await _button("remove")
	await _wait()
	_ok("taken away: no dwarf planet stands in", _e.s.sites.is_empty() and not _e.s.planets.any(func(p): return p[3] == "dwarf"))


func _homes() -> void:
	await _open(int(_p.recipe.homes[0]))
	await _click(_at(_body(0)))
	await _still("9_home")
	await _button("half")
	await _wait()
	var other := SystemEdit.look(_p.recipe, int(_p.recipe.homes[1]))
	var o: Dictionary = SystemEdit.shapes(_p.recipe, int(_p.recipe.homes[1]), other.s)[0]
	_ok("every home follows", _p.recipe.has("home_regions") and absf(o.to - o.from - PI) < 0.01 and str(o.kind) == str(_e.shapes[0].kind))
	await _key(KEY_Z, true)
	await _key(KEY_ESCAPE)
	await _frames(3)


## Each mark on a system broken on purpose.
func _guards(free: int, part: String) -> void:
	var whole := _p.recipe.duplicate(true)
	var home := int(whole.homes[0])
	for r in [whole.systems[free], whole.systems[home]]:
		r.erase("places")
	var look := SystemEdit.look(whole, free)
	var hs: Dictionary = SystemEdit.look(whole, home).s
	var burn: float = SystemEdit.Gen.star_reach(look.s) / SystemEdit.Gen.radius_of(look.s) * 0.6
	var post: Vector3 = hs.outposts.values()[0]
	var op := Vector2(post.x, post.z) / SystemEdit.Gen.radius_of(hs)
	var ring := func(r: float, w: float, gaps: Array) -> Dictionary: return {"kind": "belt", "r": r, "w": w, "from": 0.0, "to": TAU, "gaps": gaps}
	var hg := Vector2.ZERO   # where the home's gates lie
	for j: Vector3 in hs.jumps.values():
		hg += Vector2(j.x, j.z).normalized()
	var first_world := func(of: Dictionary) -> String:
		return str(range(of.planets.size()).filter(func(k): return str(of.planets[k][3]) != "moon")[0])
	var wk: String = first_world.call(look.s)
	var hw: String = first_world.call(hs)
	var cases := {
		"no_way_out": [home, SystemEdit.with_shapes(whole, home, hs, [ring.call(0.8, 0.06, [])])],
		"no_way_in": [free, SystemEdit.with_shapes(whole, free, look.s, [{"kind": "dust", "r": 0.7, "w": 0.4, "from": 0.0, "to": TAU, "gaps": []}])],
		"long_way": [home, SystemEdit.with_shapes(whole, home, hs, [ring.call(0.63, 0.05, [[hg.angle(), 0.15]]), ring.call(0.81, 0.05, [[hg.angle() + PI, 0.12]])])],
		"region_small": [home, SystemEdit.with_shapes(whole, home, hs, [{"kind": "dust", "r": 0.5, "w": 0.1, "from": 0.0, "to": 1.5, "gaps": []}])],
		"in_burn": [free, SystemEdit.with_place(whole, free, "worlds", wk, [burn, 0.0, 1.0])],
		"overlap": [home, SystemEdit.with_place(whole, home, "worlds", hw, [op.x, op.y, 1.0])],
	}
	# (The Outpost keeps away from the gates by itself, so moved gates stay
	# fair; a free system with its own clouds that becomes a home does not.)
	var uneven := whole.duplicate(true)
	uneven.systems[home]["regions"] = cases.long_way[1].home_regions.map(func(sh):
		var o: Dictionary = sh.duplicate(true)
		o.gaps = sh.gaps.map(func(g): return [g[0] - float(hs.get("_turn", 0.0)), g[1]])
		return o)
	cases["homes_way"] = [home, uneven]
	var ore := []
	for k in GalaxyLib.MORE_MAX:
		ore.append([cos(k) * 0.6, sin(k) * 0.6, "ferrite", true])
	cases["homes_ore"] = [home, SystemEdit.with_place(whole, home, "more_ore", "", ore)]
	for kind: String in cases:
		if part != "" and (cases.keys().find(kind) < 3) != (part == "marks1"):
			continue
		_p.change(cases[kind][1])
		await _open(cases[kind][0])
		var k := -1
		for q in _e.marks.size():
			if k < 0 and str(_e.marks[q].kind) == kind:
				k = q
		_ok("%s: the mark shows %s" % [kind, _e.marks.map(func(m): return m.kind)], k >= 0)
		if k >= 0:
			if kind == "no_way_out":
				_ok("no_way_out: STOP", _e.marks[k].stop)
			await _still("mark_" + kind)
			var count := func() -> int: return _e.marks.filter(func(m): return str(m.kind) == kind).size()
			var n: int = count.call()
			var was := var_to_str(_p.recipe)
			var t0 := Time.get_ticks_msec()
			await _button("fix%d" % k)
			await _wait()
			_ok("%s: Fix took it away in %d ms: %s" % [kind, Time.get_ticks_msec() - t0, _e.status], count.call() < n)
			await _still("fixed_" + kind)
			await _key(KEY_Z, true)
			_ok("%s: Ctrl+Z takes the Fix back" % kind, var_to_str(_p.recipe) == was)
		await _key(KEY_ESCAPE)
		await _frames(2)
		if kind == "no_way_out":
			await _pics()
			_ok("a home nobody can leave blocks PLAY", _p.buttons.play.disabled and _p.problem().contains("nobody can leave"))
			await _still("mark_no_play")


## FLY HERE and back: the spot pointed at, alone, and the editor as it was.
func _flight(free: int) -> void:
	_tree.root.set_meta("system_editor_test", self)   # the menu that held it goes away
	await _open(free)
	await _click(_at(_body(0)))
	await _button("half")
	await _wait()
	var recipe := var_to_str(_p.recipe)
	var spot := Vector2(0.1, 0.55)
	await _mouse(_at(spot), null)
	var mine: Variant = Net.settings.get("mode", "galaxy")
	await _key(KEY_T)
	var ar: Node = null
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 120000:
		await _frames(1)
		var now := _tree.current_scene
		if now and now.get("galaxy") and now.galaxy.built and now.get("ships") and not now.ships.is_empty() and Time.get_ticks_msec() - t0 > 3000:
			ar = now
			break
	_ok("T starts a flight after %.1f s" % ((Time.get_ticks_msec() - t0) / 1000.0), ar != null)
	if ar == null:
		return
	while is_instance_valid(LoadingScreen.active):
		await _frames(1)
	_tree.root.disable_3d = false
	t0 = Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 8000:
		await _frames(1)
	var ship: Node3D = null
	var others := 0
	for id in ar.ships:
		var q = ar.ships[id]
		if MatchRules.is_base(q) or ar.match_rules.spares.has(id):
			continue
		if q.team == 0 and ship == null:
			ship = q
		else:
			others += int(q.team != 9)   # (an exchange's unarmed haulers are part of the system)
			printerr("GALAXIES .. %s of team %d is here too" % [q.display_name(), q.team])
	var sys: Dictionary = ar.galaxy.data.systems[free]
	var here: Vector3 = ship.global_position - sys.offset
	var R := SystemEdit.Gen.radius_of(sys)
	_ok("your ship stands at the spot under the mouse", (Vector2(here.x, here.z) / R).distance_to(spot) < 0.03)
	_ok("alone", others == 0)
	_ok("it is the system as built", sys.has("regions"))
	if DisplayServer.get_name() == "headless":
		printerr("GALAXIES .. the way back needs a screen (no menu key in a headless match)")
		return
	await _still("fly")
	_tree.root.disable_3d = true
	await _key(KEY_ESCAPE)
	t0 = Time.get_ticks_msec()
	_p = null
	while Time.get_ticks_msec() - t0 < 60000 and _p == null:
		await _frames(1)
		if _tree.current_scene:
			for c in _tree.current_scene.get_children():
				if c is GalaxiesPanel:
					_p = c
	_ok("Esc: the editor again", _p != null and is_instance_valid(_p.inside))
	if _p == null or not is_instance_valid(_p.inside):
		return
	_e = _p.inside
	await _wait()
	_ok("with everything as it was", var_to_str(_p.recipe) == recipe and _e._steps == 1 and str(Net.settings.get("mode", "galaxy")) == str(mine) and not Net.settings.has("fly_here"))
	await _still("fly_back")
	await _key(KEY_Z, true)
	_ok("Ctrl+Z still works", not _p.recipe.systems[free].has("regions"))
	await _key(KEY_ESCAPE)
	await _frames(3)
	await _pics()
	_ok("the pictures come back too", _p.ready_pics())


## The main thread makes galaxies while a worker does: they once shared
## caches, and the game crashed.
func _under_load() -> void:
	for k in 6:
		_p.open(GalaxyLib.fresh(100 + k, 5, 4))   # pictures start in the worker
		for q in 3:
			var g: Dictionary = GalaxyGen.generate(0, {"recipe": GalaxyLib.fresh(200 + k * 3 + q, 3, 2)}, 2)
			for s in g.systems:
				SystemCheck.marks(s)
			await _frames(1)
	await _pics()
	var theirs: Array = []
	var job := WorkerThreadPool.add_task(func(): theirs.append(CloudShape._own(CloudShape._cache)); theirs.append(GalaxyGen._own(GalaxyGen._home_template)))
	WorkerThreadPool.wait_for_task_completion(job)
	_ok("a worker never shares the main thread's caches", not is_same(theirs[0], CloudShape._own(CloudShape._cache)) and not is_same(theirs[1], GalaxyGen._own(GalaxyGen._home_template)))
	_ok("both threads at work, nothing broke", _p.ready_pics())
