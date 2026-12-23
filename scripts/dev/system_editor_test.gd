extends "res://scripts/dev/galaxies_test.gd"
## Scripted first-timer inside one star system, by mouse and keys only
## (--system-editor-test[=FOLDER for stills]), then one guard per mark: a
## system broken on purpose shows the mark, Fix takes it away, Ctrl+Z brings
## it back. Prints SYSTEM EDITOR PASS/FAIL.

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
	_p.open(GalaxyLib.fresh(9, 4, 2))
	await _frames(3)
	var free := -1
	for i in _p.recipe.systems.size():
		if free < 0 and not SystemEdit.is_home(_p.recipe, i) and str(_p.recipe.systems[i].type) == "protoplanetary":
			free = i
	# --part=hands, marks1 or marks2: three runs side by side are quicker.
	var part := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--part="):
			part = a.trim_prefix("--part=")
	if part in ["", "hands"]:
		await _open(free)
		await _still("1_open")
		await _hands()
		await _homes()
	if part in ["", "fly"]:
		await _flight(free)
	if part != "hands" and part != "fly":
		await _guards(free, part)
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
	await _hold(_at(_e.spot(world)), MOUSE_BUTTON_RIGHT)
	_ok("a world stays, and it says so", _e.status.contains("not removed"))
	var nests := _e.pieces().filter(func(p): return p[0] == "nest")
	if not nests.is_empty():
		await _hold(_at(_e.spot(nests[0])), MOUSE_BUTTON_RIGHT)
		await _wait()
		_ok("right-click removes a nest", _e.s.nests.size() == nests.size() - 1)
	await _hold(_at(_body(0)), MOUSE_BUTTON_RIGHT)
	await _wait()
	_ok("right-click removes a region", _e.shapes.size() == 1)
	await _mouse(_at(Vector2(0.02, -0.12)), true)
	await _mouse(_at(Vector2(0.02, -0.12)), false)
	_e.held = []
	_e._refresh()
	await _frames(2)
	await _button("add_ring")
	await _wait()
	_ok("a new rock ring", _e.shapes.size() == 2 and str(_e.shapes[1].kind) == "belt")
	await _still("8_ring")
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
	var code := GalaxyLib.from_code(GalaxyLib.to_code(_p.recipe))
	_ok("the changes travel in the code", code[1] == "" and var_to_str(code[0].systems[_p.picked].regions) == var_to_str(_p.recipe.systems[_p.picked].regions))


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
	# One home's gates moved to its Outpost's side: the others have them farther.
	var uneven := whole
	for to in hs.jumps:
		uneven = SystemEdit.with_place(uneven, home, "gates", str(to), op.angle() + 0.1 * int(to))
	cases["homes_way"] = [home, uneven]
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
	var mine: Variant = Net.settings.get("mode", "")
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
			others += 1
	var sys: Dictionary = ar.galaxy.data.systems[free]
	var here: Vector3 = ship.global_position - sys.offset
	var R := SystemEdit.Gen.radius_of(sys)
	_ok("your ship stands at the spot under the mouse", (Vector2(here.x, here.z) / R).distance_to(spot) < 0.03)
	_ok("alone", others == 0)
	_ok("it is the system as built", sys.has("regions"))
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
	_ok("with everything as it was", var_to_str(_p.recipe) == recipe and _e._steps == 1 and str(Net.settings.get("mode", "")) == str(mine) and not Net.settings.has("fly_here"))
	await _still("fly_back")
	await _key(KEY_Z, true)
	_ok("Ctrl+Z still works", not _p.recipe.systems[free].has("regions"))
	await _key(KEY_ESCAPE)
	await _frames(3)
	await _pics()
	_ok("the pictures come back too", _p.ready_pics())
