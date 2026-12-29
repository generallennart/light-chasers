extends RefCounted
## Scripted first-timer on the Galaxies screen, by mouse and keys only
## (--galaxies-test[=FOLDER for stills], with --galaxies-dir=TEMP). Prints
## GALAXIES TEST PASS/FAIL and quits; the last step presses PLAY and leaves
## the match to the run's own checks (--map-hash).

const Gen = preload("res://scripts/galaxy/galaxy_gen.gd")

var _p: GalaxiesPanel
var _dir := ""
var _fails := 0
var _tree: SceneTree


func _ok(what: String, good: bool) -> void:
	printerr("GALAXIES %s %s" % ["ok  " if good else "FAIL", what])
	if not good:
		_fails += 1


func _frames(n := 3) -> void:
	for i in n:
		await _tree.process_frame


func _mouse(at: Vector2, down: Variant) -> void:
	var e: InputEventMouse = InputEventMouseMotion.new() if down == null else InputEventMouseButton.new()
	if down != null:
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
	e.position = at
	e.global_position = at
	_tree.root.push_input(e)
	await _frames(2)


func _click(at: Vector2) -> void:
	await _mouse(at, null)
	await _mouse(at, true)
	await _mouse(at, false)


func _press(id: String) -> void:
	var b: Button = _p.buttons[id]
	await _click(b.get_global_rect().get_center())


func _on_map(at: Vector2) -> Vector2:
	return _p.map.get_global_rect().position + at


func _key(code: Key, ctrl := false) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.ctrl_pressed = ctrl
		e.pressed = down
		_tree.root.push_input(e)
		await _frames(1)


func _pics() -> void:
	await _frames(2)
	var t0 := Time.get_ticks_msec()
	while not _p.ready_pics() and Time.get_ticks_msec() - t0 < 60000:
		await _tree.process_frame
	await _frames(3)
	for i in _p.recipe.systems.size():
		if _p._pic(i).is_empty():
			_ok("picture %d is there: '%s' for '%s'" % [i, _p.pic_keys[i], _p._key(i)], false)
	printerr("GALAXIES pictures after %.1f s" % ((Time.get_ticks_msec() - t0) / 1000.0))


func _shot(name: String) -> void:
	if _dir == "":
		return
	if is_instance_valid(_p):   # not in the match
		await _pics()
	await RenderingServer.frame_post_draw
	_tree.root.get_texture().get_image().save_png("%s/%s.png" % [_dir, name])


func _types() -> Array:
	return _p.recipe.systems.map(func(s): return [s.type, s.name, s.seed])


## A piece laid by hand adds one and takes nothing away, whatever the clouds are
## made of; a system that was a home for a moment has its Exchange again
## (played cold, 29 Dec: a new cloud wiped the soot of a red giant).
static func nothing_lost() -> Array:
	var out: Array = []
	var kinds := func(l: Array) -> Array:
		var k: Array = l.map(func(sh): return str(sh.kind))
		k.sort()
		return k
	var r0 := GalaxyLib.fresh(4711, 4, 2)
	var free: int = range(4).filter(func(i): return not SystemEdit.is_home(r0, i))[0]
	for type in ["red_giant", "cepheid", "carbon_star", "microquasar", "yellow_star" if Gen.TYPES.has("yellow_star") else "common"]:
		var r := GalaxyLib.set_type(r0, free, type)
		var s: Dictionary = SystemEdit.look(r, free).s
		var was: Array = SystemEdit.shapes(r, free, s)
		var clouds: int = s.features.filter(func(f): return str(f.kind) in ["soot", "jet_lobe"]).size()
		var more := {"kind": "nebula_emission", "r": 0.7, "w": 0.12, "from": 0.2, "to": 1.4, "gaps": []}
		var r2 := SystemEdit.with_shapes(r, free, s, was + [more])
		var s2: Dictionary = SystemEdit.look(r2, free).s
		if kinds.call(SystemEdit.shapes(r2, free, s2)) != kinds.call(was + [more]):
			out.append("%s: %s and a new cloud are %s" % [type, kinds.call(was), kinds.call(SystemEdit.shapes(r2, free, s2))])
		if clouds > 0 and not s2.features.any(func(f): return str(f.kind) in ["soot", "jet_lobe"]):
			out.append("%s: its own clouds are gone" % type)
	var four: Array = range(4).map(func(k): return {"kind": "belt" if k < 2 else "dust", "r": 0.3 + 0.18 * k, "w": 0.06, "from": 0.0, "to": 5.0, "gaps": []})
	if GalaxyLib.clean_shapes(four)[0].size() != 4:
		out.append("a rolled system with four regions loses them all")
	var t := r0.duplicate(true)
	t.systems[free]["trader"] = true
	var back := GalaxyLib.resize(GalaxyLib.resize(t, 4, 4, 5), 4, 2, 6)
	if not SystemEdit.is_home(back, free) and not back.systems[free].trader:
		out.append("two teams, four, two again: the Exchange is gone")
	var old: int = t.homes[0]
	t.systems[old].type = "red_dwarf" if Gen.TYPES.has("red_dwarf") else t.systems[old].type
	var moved := GalaxyLib.set_home(GalaxyLib.set_home(t, 0, free), 0, old)
	if not moved.systems[free].trader:
		out.append("the home moved there and back: the Exchange is gone")
	return out


func run(menu: Control, dir: String) -> void:
	var lost := nothing_lost()
	_ok("a piece by hand takes nothing away: %s" % [lost], lost.is_empty())
	_dir = dir
	_tree = menu.get_tree()
	_tree.root.disable_3d = true   # slow machines: only the screen itself
	if DisplayServer.get_name() == "headless":
		_tree.root.size = Vector2i(1280, 720)
	await _frames(3)
	seed(5)
	_p = menu._open_galaxies()
	await _frames(5)
	await _shot("1_open")
	var was := _types()
	await _press("roll")
	_ok("ROLL SYSTEMS changes every system", range(was.size()).all(func(i): return _types()[i] != was[i]))
	was = _types()
	await _click(_on_map(_p.lock_at(1).get_center()))
	await _press("roll")
	_ok("a kept system stays", _types()[1] == was[1] and _types()[0] != was[0] and _types()[2] != was[2])
	was = _types()
	await _click(_on_map(_p.dice_at(2).get_center()))
	_ok("the dice rolls one system", _types()[2] != was[2] and _types()[0] == was[0] and _types()[3] == was[3])
	await _key(KEY_Z, true)
	_ok("Ctrl+Z", _types() == was)
	await _key(KEY_Y, true)
	_ok("Ctrl+Y", _types() != was)
	# Another type, by the list.
	var free := -1
	for i in _p.recipe.systems.size():
		if not _p.recipe.homes.any(func(h): return int(h) == i):
			free = i
	await _click(_on_map(_p.at(free)))
	_ok("a click picks a system", _p.picked == free)
	var row: Button = _p.type_rows[_p.type_rows.keys()[4]]
	await _click(row.get_global_rect().get_center())
	_ok("a type from the list", _p.recipe.systems[free].type == _p.type_rows.keys()[4])
	# Lanes: click one away, get told, fix it.
	var lanes: int = _p.recipe.lanes.size()
	var l: Array = _p.recipe.lanes[0]
	await _click(_on_map((_p.at(int(l[0])) + _p.at(int(l[1]))) * 0.5))
	_ok("a click removes a lane", _p.recipe.lanes.size() == lanes - 1)
	await _mouse(_on_map(_p.at(int(l[0]))), true)
	await _mouse(_on_map(_p.at(int(l[1]))), null)
	await _shot("2_drag_lane")
	await _mouse(_on_map(_p.at(int(l[1]))), false)
	_ok("a drag adds it again", _p.recipe.lanes.size() == lanes and _p._has_lane(int(l[0]), int(l[1])))
	for k in 12:
		if _p.problem() != "":
			break
		l = _p.recipe.lanes[0]
		await _click(_on_map(_p.at(int(l[0])).lerp(_p.at(int(l[1])), 0.5)))
	_ok("cut in two: STOP and no PLAY", _p.problem() != "" and _p.buttons.play.disabled and _p._fix.visible)
	await _shot("3_stop")
	for k in 4:
		if _p.problem() != "":
			await _press("fix")
	_ok("Fix joins it", _p.problem() == "" and not _p.buttons.play.disabled)
	# Homes.
	await _click(_on_map(_p.at(free)))
	await _press("home0")
	if int(_p.recipe.homes[0]) != free:
		printerr("GALAXIES .. home stays: picked %d, wanted %d, '%s'" % [_p.picked, free, _p.status])
	_ok("a team's home moves (or says why not)", int(_p.recipe.homes[0]) == free or _p.status.begins_with("Too deadly"))
	await _press("teams4")
	_ok("4 teams, 4 homes", _p.recipe.homes.size() == 4 and _p.recipe.systems.size() == 4)
	await _press("systems5")
	_ok("5 systems", _p.recipe.systems.size() == 5)
	await _shot("4_five")
	# Save, change, leave: asked once; open the saved one again.
	await _press("save")
	_ok("no name: says so", _p.status.contains("name"))
	_p.name_edit.text = "Test galaxy"
	await _press("save")
	_ok("saved", "Test galaxy" in GalaxyLib.names() and not _p._worked)
	await _pics()   # the standout joins the galaxy with the pictures
	var saved := _types()
	await _press("roll")
	await _press("open Test galaxy")
	_ok("unsaved work: asks", _p.ask.visible)
	await _shot("5_ask")
	await _click(_p.ask.buttons.drop.get_global_rect().get_center())
	await _frames(5)
	_ok("the saved one is back", _types() == saved and _p.recipe.homes.size() == 4)
	await _press("copy")
	await _press("new")
	await _press("paste")
	await _frames(5)
	if DisplayServer.clipboard_get() != "":   # headless has none
		_ok("copy and paste a code", _types() == saved)
	else:
		await _press("open Test galaxy")
	await _shot("6_saved")
	_tree.root.set_meta("galaxies_test", self)   # the menu that held it goes away
	await _press("play")
	await _kept(saved)
	printerr("GALAXIES TEST %s" % ("PASS" if _fails == 0 else "FAIL (%d)" % _fails))
	_tree.quit(0 if _fails == 0 else 1)


## In the match: it is that galaxy, and the end board keeps the map (needs a
## screen: headless matches build no HUD).
func _kept(types: Array) -> void:
	var rules: Node = null
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 120000:   # by the clock: headless frames fly past
		await _frames(1)
		var ar := _tree.current_scene
		if ar and ar.get("match_rules") and ar.get("galaxy") and ar.galaxy.built and Time.get_ticks_msec() - t0 > 3000:
			rules = ar.match_rules
			break
	_ok("PLAY starts a match", rules != null)
	if rules == null:
		return
	var galaxy: Node = _tree.current_scene.galaxy
	var now: Array = galaxy.data.systems.map(func(s): return [str(s.type), str(s.name), int(s.seed)])
	_ok("in the galaxy picked", str(now) == str(types))
	if str(now) != str(types):
		printerr("GALAXIES .. %s instead of %s" % [now, types])
	if rules._hud == null:
		return
	GalaxyLib.remove("Test galaxy")
	rules.winner = 0
	rules._show_end()
	await _frames(30)
	var row: Node = rules._hud._end.find_child("Keep", true, false)
	await _shot("7_end")
	row.get_node("Name").text = "Played"
	await _click(row.get_node("Save").get_global_rect().get_center())
	await _frames(10)
	await _shot("8_kept")
	var got := GalaxyLib.load_named("Played")
	_ok("the end board keeps the map", got[1] == "")
	if got[1] == "":
		_ok("the same map", GalaxyGen.generate(0, {"recipe": got[0]}, 2).systems.map(func(s): return hash(var_to_str(s.rocks.size())) + int(s.seed)) == galaxy.data.systems.map(func(s): return hash(var_to_str(s.rocks.size())) + int(s.seed)))
