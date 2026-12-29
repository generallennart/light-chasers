extends Node
## Dev: a scripted first-timer from the cold open to a flying ship, for a
## real-speed clip (vision 2026-12-19). It lives on the root, so it carries
## on into the test flight. Draws its own cursor (movie frames have none).
## Run: xvfb-run ... godot --write-movie X.avi --fixed-fps 30 --path . --
##   --builder --builder-coldrun   (fresh builder.cfg: "[builder] guided=true")
## Prints COLDRUN lines: game time + what the player does or reads.
## --coldrun-match: cold run 4, from Save to flying that ship in a match
## (Skirmish picker, then the Galaxy match shipyard).
## --coldrun-respawn: cold run 6, a ship without a medbay (Lancer), an old one
## with a clone bay (name it with --coldrun-old=NAME), a small one that grows,
## save and fly. Stills with --coldrun-snaps=DIR.
## --coldrun-big: cold run 3, a first-timer who wants a bigger ship (second
## deck, shield, gunner gun, medbay, Doors once, a target that fights back).

var b: Node   # the builder
var _cur: Node2D
var _pos := Vector2(640, 360)
var _t0 := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var cl := CanvasLayer.new()
	cl.layer = 128
	add_child(cl)
	_cur = Node2D.new()
	_cur.draw.connect(_draw_cursor)
	cl.add_child(_cur)
	_t0 = Time.get_ticks_msec() / 1000.0
	_run.call_deferred()


func _draw_cursor() -> void:
	var p := PackedVector2Array([Vector2(0, 0), Vector2(0, 19), Vector2(5, 14), Vector2(9, 22), Vector2(12, 21), Vector2(8, 13), Vector2(14, 13)])
	_cur.draw_colored_polygon(p, Color.WHITE)
	p.append(p[0])
	_cur.draw_polyline(p, Color.BLACK, 1.5)


var _game_t := 0.0


func _process(delta: float) -> void:
	_game_t += delta
	_cur.position = _pos
	_cur.queue_redraw()


func _log(what: String) -> void:
	print("COLDRUN %5.1f s  %s" % [_game_t, what])


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, false).timeout


## Glide the cursor like a hand: ~0.35-0.7 s per move.
func _move(to: Vector2) -> void:
	var from := _pos
	var d := from.distance_to(to)
	var dur := clampf(d / 1100.0 + 0.25, 0.3, 0.8)
	var t := 0.0
	while t < dur:
		await get_tree().process_frame
		t += get_process_delta_time()
		var k := clampf(t / dur, 0.0, 1.0)
		k = k * k * (3.0 - 2.0 * k)
		_pos = from.lerp(to, k)
		_motion(_pos)
	_pos = to
	_motion(to)


func _motion(p: Vector2) -> void:
	var m := InputEventMouseMotion.new()
	m.position = p
	m.global_position = p
	get_viewport().warp_mouse(p)
	get_viewport().push_input(m)


func _click(p: Vector2, button := MOUSE_BUTTON_LEFT) -> void:
	await _move(p)
	await _wait(0.12)
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = button
		e.pressed = pressed
		e.position = p
		e.global_position = p
		get_viewport().push_input(e)
		await _wait(0.08)


func _find(text: String, root: Node = null) -> Control:
	if root == null:
		root = get_tree().root
	for c in root.get_children():
		if c is BaseButton and c is Control and (c as Control).is_visible_in_tree():
			var t: String = c.text if "text" in c else ""
			if t.begins_with(text) or (t.contains(text) and text.length() > 4):
				return c
		var f := _find(text, c)
		if f:
			return f
	return null


func _press(text: String) -> bool:
	var c := _find(text)
	if c == null:
		_log("!! no button " + text)
		return false
	await _click(c.get_global_rect().get_center())
	return true


func _tile(t: String) -> void:
	var c: Control = b._part_buttons.get(t)
	if c == null:
		_log("!! no tile " + t)
		return
	await _click(c.get_global_rect().get_center())


func _cell(p: Vector3i) -> Vector2:
	return b._ed_screen(p)


func _key(code: Key, hold := 0.0) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = true
	Input.parse_input_event(e)
	await _wait(maxf(hold, 0.08))
	var e2 := InputEventKey.new()
	e2.keycode = code
	e2.physical_keycode = code
	e2.pressed = false
	Input.parse_input_event(e2)


func _status() -> String:
	return str(b._status.text) if b and is_instance_valid(b) else ""


func _run() -> void:
	b = get_meta("builder")
	if "--coldrun-big" in OS.get_cmdline_user_args():
		await _run_big()
		return
	if "--coldrun-respawn" in OS.get_cmdline_user_args():
		await _run_respawn()
		return
	if "--coldrun-school" in OS.get_cmdline_user_args():
		await _run_school()
		return
	if "--coldrun-tools" in OS.get_cmdline_user_args():
		await _run_tools()
		return
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--coldrun-lan="):
			_lan = a.trim_prefix("--coldrun-lan=")   # offer | own | galaxy
	if "--coldrun-match" in OS.get_cmdline_user_args() or _lan != "":
		await _run_match()
		return
	await _wait(1.0)
	_log("cold open: START HERE, Pod, %s" % DesignLib.class_of(b._design().cells))
	await _wait(2.5)   # reads START HERE
	_log("reads START HERE (3 lines) and CHECKS: %s" % _issue_tags())
	# A gun: Weapons, Laser S, beside the cockpit (mirror gives two).
	await _press("Weapons")
	await _wait(0.6)
	await _tile("laser")
	_log("picked Laser S; reads IN YOUR HAND")
	await _wait(1.6)
	await _move(_cell(Vector3i(1, 0, -2)))
	await _wait(1.2)
	_log("hovers beside the cockpit: card says '%s'" % _card_hint())
	await _click(_cell(Vector3i(1, 0, -2)))
	await _wait(0.8)
	_log("placed: status '%s'" % _status())
	# Side thrusters so it strafes (the tips said NO STRAFE).
	await _press("Power & drive")
	await _wait(0.6)
	await _tile("thruster_s")
	await _wait(1.2)
	var spot := Vector3i(-1, 0, 0)
	await _move(_cell(spot))
	await _wait(1.0)
	_log("hovers small thruster at the flank: '%s'" % _card_hint())
	await _click(_cell(spot))
	await _wait(0.8)
	_log("placed: status '%s'" % _status())
	if "--coldrun-doors" in OS.get_cmdline_user_args():
		_door_probe()
		get_tree().quit(0)
		return
	# The fault list: Fix the hatch.
	var ck: Control = b._checks
	await _move(ck.get_global_rect().position + Vector2(130, 12))
	await _wait(1.4)
	_log("reads CHECKS: %s" % _issue_tags())
	var fixed := false
	for i in b._issues.size():
		if b._issues[i].sev == DesignLib.STOP and not b._issues[i].fix.is_empty():
			b._fix_issue(i)
			fixed = true
			break
	await _wait(1.0)
	_log("pressed Fix (%s): CHECKS now %s, class %s" % [fixed, _issue_tags(), DesignLib.class_of(b._design().cells)])
	await _wait(1.5)
	# Test flight.
	await _press("TEST FLIGHT")
	_log("pressed TEST FLIGHT")
	await _wait(1.0)
	var dlg = b._fly_dlg if is_instance_valid(b) else null
	if dlg and dlg.visible:
		_log("!! 'This ship has problems' dialog: " + dlg.text.replace("\n", " / "))
		await _wait(3.0)   # reads the dialog
		var ok: Button = dlg.buttons["fly"]
		await _move(ok.get_global_rect().get_center())
		await _wait(0.3)
		_log("presses Fly anyway")
		ok.pressed.emit()
	# Loading, then the arena.
	var t := 0.0
	while t < 20.0 and get_tree().current_scene and get_tree().current_scene.scene_file_path.contains("builder"):
		await _wait(0.25)
		t += 0.25
	await _wait(3.0)
	_log("in the test flight (%s)" % (get_tree().current_scene.scene_file_path if get_tree().current_scene else "?"))
	await _fly()
	_log("end")
	get_tree().quit(0)


func _fly() -> void:
	await _wait(2.5)
	if "--coldrun-nan" in OS.get_cmdline_user_args():
		_nan_scan(get_tree().root)
	_log("reads the flight screen")
	var w := InputEventKey.new()
	w.physical_keycode = KEY_W
	w.keycode = KEY_W
	w.pressed = true
	Input.parse_input_event(w)
	_log("holds W")
	for i in 30:
		var m := InputEventMouseMotion.new()
		m.relative = Vector2(6, -1)
		m.position = Vector2(640, 360)
		Input.parse_input_event(m)
		await _wait(0.1)
	await _wait(3.0)
	var rmb := InputEventMouseButton.new()
	rmb.button_index = MOUSE_BUTTON_RIGHT
	rmb.pressed = true
	rmb.position = Vector2(640, 360)
	Input.parse_input_event(rmb)
	await _wait(0.1)
	rmb = rmb.duplicate()
	rmb.pressed = false
	Input.parse_input_event(rmb)
	_log("RMB lock on the target")
	await _wait(1.5)
	var lmb := InputEventMouseButton.new()
	lmb.button_index = MOUSE_BUTTON_LEFT
	lmb.pressed = true
	lmb.position = Vector2(640, 360)
	Input.parse_input_event(lmb)
	_log("holds LMB: fires")
	for i in 16:
		await _wait(1.0)
		var ar = get_tree().current_scene
		if ar and i == 3:
			w = w.duplicate()
			w.pressed = false
			Input.parse_input_event(w)
			_log("lets go of W")
	lmb = lmb.duplicate()
	lmb.pressed = false
	Input.parse_input_event(lmb)
	w = w.duplicate()
	w.pressed = false
	Input.parse_input_event(w)
	await _wait(4.0)


func _card_hint() -> String:
	var gone = b._swap_at(b._hover, DesignLib.footprint(b.tool, b.rot))
	var why: String = b._why_not(b._hover, DesignLib.footprint(b.tool, b.rot), b.facing if b._faces(b.tool) else "")
	return why if why != "" else ("swap" if gone != null else "CLICK: place")


func _issue_tags() -> String:
	return ", ".join(b._issues.map(func(it): return "%s(%s)" % [it.tag, "STOP" if it.sev == DesignLib.STOP else "tip"]))


## Why a part is boxed in: every edge around it, and what closes it.
func _door_probe() -> void:
	var cells: Array = b._design().cells
	var lay: Array = Doorways._layout(cells)
	var at: Dictionary = lay[0]
	var types: Array = lay[1]
	var plan: Dictionary = lay[2]
	for i in cells.size():
		var t: String = cells[i][0]
		if not (t in ["laser", "thruster_s"]):
			continue
		for c in DesignLib.covered(cells[i]):
			for dv in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]:
				var n: Vector3i = c + dv
				var j: int = at.get(n, -1)
				var nt: String = types[j] if j >= 0 else "space"
				if j == i:
					continue
				print("DOORPROBE %s %s -> %s %s: open here %s, open there %s, edge %s, can_hold %s" % [t, c, nt, n,
					Doorways.open_cell(at, types, c, plan), Doorways.open_cell(at, types, n, plan) if j >= 0 else false,
					FloorPlan.edge_open(plan, c, n) if j >= 0 else false, Doorways.can_hold(at, types, Doorways.key(c, n), plan) if j >= 0 else false])


## Hover where a first-timer would try first; if the card refuses, look for
## the nearest spot that works (as a player trying again) and place there.
func _place_try(what: String, naive: Vector3i) -> bool:
	await _move(_cell(naive))
	await _wait(1.2)
	var hint := _card_hint()
	_log("%s: hovers %s, card '%s'" % [what, naive, hint])
	var at := naive
	if hint != "CLICK: place" or b._boxed_after(naive, DesignLib.footprint(b.tool, b.rot), b.facing if b._faces(b.tool) else "") != "":
		if hint == "CLICK: place":
			_log("   card warns: BOXED IN after")
		await _wait(1.5)   # reads the refusal
		var best = null
		var bd := 1e9
		for dx in range(-5, 6):
			for dz in range(-6, 7):
				var q := naive + Vector3i(dx, 0, dz)
				var sz := DesignLib.footprint(b.tool, b.rot)
				if b._why_not(q, sz, b.facing if b._faces(b.tool) else "") != "" or not b._touches_ship(q, sz):
					continue
				if b._boxed_after(q, sz, b.facing if b._faces(b.tool) else "") != "":
					continue
				var d := float(dx * dx + dz * dz)
				if d < bd:
					bd = d
					best = q
		if best == null:
			_log("   !! found no spot for %s" % what)
			return false
		at = best
		await _move(_cell(at))
		await _wait(1.0)
		_log("   tries %s instead: card '%s'" % [at, _card_hint()])
	await _click(_cell(at))
	await _wait(0.9)
	_log("   placed: status '%s'" % _status())
	return true


func _run_big() -> void:
	await _wait(1.0)
	_log("cold open (big): class %s, CHECKS %s" % [DesignLib.class_of(b._design().cells), _issue_tags()])
	await _wait(2.5)
	# A shield beside the cockpit.
	await _press("Defence")
	await _wait(0.6)
	await _tile("shield")
	_log("picked Shield; reads IN YOUR HAND")
	await _wait(1.8)
	await _place_try("shield", Vector3i(2, 0, -1))
	# A medbay-sized room at the back.
	await _press("Crew & sensors")
	await _wait(0.6)
	await _tile("medbay")
	_log("picked Medbay")
	await _wait(1.5)
	await _place_try("medbay", Vector3i(0, 0, 2))
	# Second deck: a gunner gun on top.
	await _press("Deck up")
	await _wait(1.2)
	_log("deck up: layer %d, side view folded %s" % [b.layer, b._side_folded()])
	await _press("Weapons")
	await _wait(0.6)
	await _tile("laser")
	await _wait(1.0)
	var gb: Control = b._seat_buttons.get("gun1")
	if gb:
		await _click(gb.get_global_rect().get_center())
		_log("WHO FIRES IT: gunner 1; status '%s'" % _status())
	await _wait(1.2)
	await _place_try("gunner laser on deck 1", Vector3i(0, 1, 0))
	await _wait(1.0)
	_log("CHECKS after deck 1: %s" % _issue_tags())
	await _press("Deck down")
	await _wait(1.0)
	# Doors once: between the medbay and the corridor beside it.
	await _press("Doors")
	await _wait(1.5)
	_log("Doors on: status '%s'" % _status())
	var med := Vector3i(999, 0, 0)
	var cells: Array = b._design().cells
	for c in cells:
		if c[0] == "medbay":
			med = Vector3i(c[1], c[2], c[3])
	if med.x != 999:
		var a: Vector2 = _cell(med)
		var n: Vector2 = _cell(med + Vector3i(0, 0, -1))
		await _move(a.lerp(n, 0.5))
		await _wait(1.5)
		_log("hovers the medbay's front edge: door spot %s" % (b._hover_door != null))
		await _click(a.lerp(n, 0.5))
		await _wait(1.5)
		_log("clicked: status '%s'" % _status())
		# Tries another wall of the medbay, as a player would.
		var sz := DesignLib.footprint("medbay", 0)
		var found := false
		for dx in sz.x:
			for dz in sz.z:
				var c := med + Vector3i(dx, 0, dz)
				for fr: Vector2 in [Vector2(-0.4, 0), Vector2(0.4, 0), Vector2(0, -0.4), Vector2(0, 0.4)]:
					var v: Dictionary = b._door_verdict(c, fr)
					if found or not v.ok or v.has:
						continue
					found = true
					var pt: Vector2 = _cell(c) + fr * b._ed_cs
					await _move(pt)
					await _wait(1.5)
					_log("hovers another medbay wall: card '%s'" % v.head)
					await _click(pt)
					await _wait(1.0)
					_log("clicked: status '%s'" % _status())
		if not found:
			_log("no other medbay wall takes a door")
	await _press("Doors")
	await _wait(1.0)
	# CHECKS: Fix what offers a Fix (up to three).
	var ck: Control = b._checks
	await _move(ck.get_global_rect().position + Vector2(130, 12))
	await _wait(2.0)
	_log("reads CHECKS: %s" % _issue_tags())
	for k in 3:
		var hit := -1
		for i in b._issues.size():
			if b._issues[i].sev == DesignLib.STOP and not b._issues[i].fix.is_empty():
				hit = i
				break
		if hit < 0:
			break
		_log("Fix: %s" % b._issues[hit].text)
		b._fix_issue(hit)
		await _wait(1.2)
	_log("CHECKS now %s, class %s" % [_issue_tags(), DesignLib.class_of(b._design().cells)])
	# Target that fights back.
	var mp: OptionButton = b._mode_pick
	await _move(mp.get_global_rect().get_center())
	await _wait(0.8)
	mp.select(0)
	mp.item_selected.emit(0)
	_log("Test flight vs: fights back")
	await _wait(1.0)
	await _press("TEST FLIGHT")
	_log("pressed TEST FLIGHT")
	await _wait(1.0)
	var dlg = b._fly_dlg if is_instance_valid(b) else null
	if dlg and dlg.visible:
		_log("!! problems dialog: " + dlg.text.replace("\n", " / "))
		await _wait(3.0)
		var ok: Button = dlg.buttons["fly"]
		await _move(ok.get_global_rect().get_center())
		await _wait(0.3)
		_log("presses Fly anyway")
		ok.pressed.emit()
	var t := 0.0
	while t < 20.0 and get_tree().current_scene and get_tree().current_scene.scene_file_path.contains("builder"):
		await _wait(0.25)
		t += 0.25
	await _wait(3.0)
	_log("in the test flight (%s)" % (get_tree().current_scene.scene_file_path if get_tree().current_scene else "?"))
	await _fly()
	await _wait(6.0)
	_log("end")
	get_tree().quit(0)


## Dev: print every 3D node whose transform is not finite.
func _nan_scan(n: Node) -> void:
	if n is Node3D:
		var t: Transform3D = (n as Node3D).transform
		if not (t.origin.is_finite() and t.basis.x.is_finite() and t.basis.y.is_finite() and t.basis.z.is_finite()):
			var sh: Node = n
			while sh and not ("types" in sh):
				sh = sh.get_parent()
			print("NAN %s (%s) t=%s kids=%s ship=%s" % [n.get_path(), n.get_class(), t, n.get_children().map(func(k): return k.name), sh.display_name() if sh else "?"])
			if sh:
				print("NAN ship types ", sh.types)
	for c in n.get_children():
		_nan_scan(c)


func _type(text: String) -> void:
	for ch in text:
		var e := InputEventKey.new()
		e.unicode = ch.unicode_at(0)
		e.keycode = OS.find_keycode_from_string(ch.to_upper()) if ch != " " else KEY_SPACE
		e.pressed = true
		get_viewport().push_input(e)
		await _wait(0.09)
		var e2: InputEventKey = e.duplicate()
		e2.pressed = false
		get_viewport().push_input(e2)


func _scene() -> String:
	return get_tree().current_scene.scene_file_path if get_tree().current_scene else "?"


func _wait_scene(part: String, limit := 25.0) -> bool:
	var t := 0.0
	while t < limit and not _scene().contains(part):
		await _wait(0.25)
		t += 0.25
	return _scene().contains(part)


## The "Not saved yet" question, when it is up: logs it and answers.
func _answer_unsaved(a: String) -> void:
	if b._unsaved_dlg == null or not b._unsaved_dlg.visible:
		_log("no question about unsaved work")
		return
	_log("asked: '%s'" % b._unsaved_dlg.text.replace("\n", " / "))
	await _click(b._unsaved_dlg.buttons[a].get_global_rect().get_center())


func _find_type(root: Node, cls: String) -> Array:
	var out := []
	if root.get_script() and str(root.get_script().resource_path).contains(cls):
		out.append(root)
	for c in root.get_children():
		out.append_array(_find_type(c, cls))
	return out


## --coldrun-lan=offer|own|galaxy: cold run 4 on LAN, as the friend who
## joins another PC's game (vision 19 Dec). A host runs beside it
## (tools/coldrun_lan.sh); the run ends once the ship flies / is printed.
var _lan := ""


func _run_match() -> void:
	await _wait(1.0)
	_log("cold open (match): builds a quick ship, wants to fly it with friends")
	await _press("Weapons")
	await _wait(0.5)
	await _tile("laser")
	await _wait(0.8)
	await _click(_cell(Vector3i(1, 0, -2)))
	await _wait(0.8)
	_log("placed: status '%s'" % _status())
	# Names it.
	var ne: LineEdit = b._name_edit
	await _click(ne.get_global_rect().get_center())
	await _wait(0.4)
	ne.select_all()
	await _type("Hornet")
	await _wait(0.6)
	_log("typed a name: field '%s'" % ne.text)
	await _press("Save")
	await _wait(1.5)
	_log("pressed Save: status '%s'" % _status())
	await _wait(1.5)
	Net.settings["coldrun_menu"] = true
	await _press("Menu")
	_log("pressed Menu")
	await _wait_scene("menu")
	await _wait(2.5)
	_log("main menu (%s): looks for the ship" % _scene())
	var menu := get_tree().current_scene
	if _lan != "":
		menu._name_edit.text = "Dana"   # the friend's name, as the host sees it
		var gt := 0.0
		while Net.games().is_empty() and gt < 20.0:
			await _wait(0.5)
			gt += 0.5
		_log("network games: %s" % [Net.games().map(func(g): return "%s (%s)" % [g.name, g.get("mode", "?")])])
		await _wait(2.0)
	await _press("PLAY WITH FRIENDS" if _lan != "" else "PLAY ALONE")
	await _wait(0.6)
	var pick: OptionButton = menu._pickers["my_ship"].filter(func(o): return o.is_visible_in_tree())[0] if _lan != "galaxy" else menu._my_ship
	if _lan == "galaxy":
		# A galaxy host: the picker hides; the note says where own ships go.
		_log("galaxy game found: picker shown %s; note '%s'" % [pick.is_visible_in_tree(), menu._net_note.text])
		await _wait(4.0)
	else:
		_log("Skirmish picker shows '%s' (row %d of %d, separators included)" % [pick.get_item_text(pick.selected), pick.selected + 1, pick.item_count])
		await _click(pick.get_global_rect().get_center())
		if not pick.get_popup().visible:
			pick.show_popup()   # the scripted click does not open it; a real one does
		await _wait(2.0)
		var pop := pick.get_popup()
		_log("opened the picker: popup visible %s, %d items" % [pop.visible, pop.item_count])
		await _wait(1.5)
		pop.hide()
		# The picker has YOUR SHIPS / PRESETS separators: find Hornet by text.
		for i in pick.item_count:
			if pick.get_item_text(i) == "Hornet" and pick.selected != i:
				pick.select(i)
				pick.item_selected.emit(i)
		await _wait(1.0)
		_log("picked Hornet: picker '%s', fleet note '%s'" % [pick.get_item_text(pick.selected), (menu._net_note.text if menu._net_note.visible else str(menu._fleet_info.text).replace("\n", " / "))])
		await _wait(1.5)
	if _lan == "own":
		await _click(menu._bring_box.get_global_rect().get_center())
		if not menu._bring_box.button_pressed:
			menu._bring_box.button_pressed = true   # scripted click missed the menu (as with the picker)
		await _wait(1.5)
		_log("ticks Bring my own ship: %s; note '%s'" % [menu._bring_box.button_pressed, menu._net_note.text])
		await _wait(2.5)
	if _lan != "" and Net.games().is_empty():
		_log("!! no LAN discovery here: joins 127.0.0.1 directly")
		menu._start_join("127.0.0.1")
	else:
		var go := "JOIN" if _lan != "" else "QUICK FIGHT AGAINST BOTS"
		await _press(go)
		_log("pressed " + go)
	var ok := await _wait_scene("combat_arena", 30.0)
	await _wait(3.0)
	if _lan == "galaxy":
		await _wait(3.0)
		await _yard_part()
		return
	if _lan != "":
		var me := multiplayer.get_unique_id()
		var lt := 0.0
		var said := ""
		while lt < 60.0:
			var arl = get_tree().current_scene
			var c = arl.crew.get(me) if "crew" in arl else null
			var at: String = str(arl.ships[c.ship].design.get("name", "")) if c != null and arl.ships.has(c.ship) and arl.ships[c.ship] else ""
			if at != said:
				_log("aboard: %s, seat %s" % [at, c.seat if c != null else "-"])
				said = at
			if at.begins_with("Hornet") and c.seat == "helm":
				break
			await _wait(0.5)
			lt += 0.5
		await _wait(2.0)
		await _fly()
		_log("end")
		get_tree().quit(0)
		return
	var ar := get_tree().current_scene
	var mine := ""
	if ok and "ships" in ar:
		for id in ar.ships:
			var sh = ar.ships[id]
			if sh and sh.team == 0:
				mine = "%s (%s)" % [sh.display_name(), sh.design.get("name", "?")]
	_log("in the skirmish: my ship %s" % mine)
	await _fly()
	# Then the galaxy: Esc, back to the menu, GALAXY MATCH, the shipyard (Y).
	_log("leaves for the galaxy match")
	await _key(KEY_ESCAPE)
	await _wait(1.5)
	Net.settings["coldrun_menu"] = true
	await _press("Leave match")
	await _wait_scene("menu")
	await _wait(2.0)
	await _press("PLAY ALONE")
	await _wait(0.6)
	await _press("GALAXY MATCH AGAINST BOTS")
	_log("pressed GALAXY MATCH AGAINST BOTS")
	await _wait_scene("combat_arena", 40.0)
	await _wait(6.0)
	ar = get_tree().current_scene
	mine = ""
	if "ships" in ar:
		for id in ar.ships:
			var sh = ar.ships[id]
			if sh and sh.team == 0 and not sh.design.get("name", "") in ["Outpost"]:
				mine += "%s (%s) " % [sh.display_name(), sh.design.get("name", "?")]
	_log("in the galaxy: team ships %s" % mine)
	await _yard_part()


func _yard_part() -> void:
	var me := multiplayer.get_unique_id()
	var team := 0
	var arg = get_tree().current_scene
	if "crew" in arg and arg.crew.has(me):
		team = int(arg.crew[me].team)
	await _wait(2.0)
	await _key(KEY_Y)
	await _wait(2.0)
	var yards := _find_type(get_tree().root, "shipyard_panel")
	var yv := false
	for y in yards:
		if y.visible:
			yv = true
			_log("shipyard open on '%s' / '%s'" % [y.category, y.selected])
			await _wait(2.0)
			var l: Array = y._designs("Your designs")
			_log("Your designs: %s" % [l])
			if "Hornet" in l:
				if y.category != "Your designs" or y.selected != "Hornet":
					_log("!! yard did not open on Hornet: picks it")
					y.category = "Your designs"
					y.selected = "Hornet"
					y.queue_redraw()
				await _wait(3.0)
				_log("Hornet in the yard: lacks %s; jump note '%s'" % [y.lacks(DesignLib.get_design("Hornet")), y.jump_note(DesignLib.get_design("Hornet"))])
				await _wait(2.0)
				y.econ().ask_print("Hornet")
				_log("presses PRINT on Hornet")
				await _wait(3.0)
				await _key(KEY_Y)   # closes the yard to watch for the ship
				_log("closes the yard (Y)")
				for k in 14:
					await _wait(5.0)
					var ships := ""
					var arn := get_tree().current_scene
					for id in arn.ships:
						var sh = arn.ships[id]
						if sh and sh.team == team and str(sh.design.get("name", "")).begins_with("Hornet"):
							ships += "%s " % sh.display_name()
					_log("%2d s after PRINT: Hornet afloat: '%s'" % [(k + 1) * 5, ships])
					if ships != "":
						break
	if not yv:
		_log("!! Y opened no shipyard (%d panels)" % yards.size())
	await _wait(8.0)   # the print notice says where the ship is and how to board it
	_log("end")
	get_tree().quit(0)


## Cold run 5 (vision 19 Dec): what a first-timer meets in More tools, PAINT
## and Copy / Paste code. Logs what each click shows; changes nothing itself.
func _run_tools() -> void:
	await _wait(1.0)
	_log("cold open (tools): a first ship, then the extra tools")
	await _press("Weapons")
	await _wait(0.5)
	await _tile("laser")
	await _wait(0.6)
	await _click(_cell(Vector3i(1, 0, -2)))
	await _wait(0.8)
	var ne: LineEdit = b._name_edit
	await _click(ne.get_global_rect().get_center())
	await _wait(0.3)
	ne.select_all()
	await _type("Bumble")
	await _wait(0.6)
	# MORE TOOLS
	await _press("More tools")
	await _wait(2.0)
	var row: Array = []
	for c in b._more_row.find_children("*", "BaseButton", true, false):
		if c.is_visible_in_tree():
			row.append(c.text)
	_log("More tools opened: row %s; status '%s'" % [row, _status()])
	await _wait(2.5)
	for name in ["Mirror F|B", "Ghost", "3D build", "Front", "Skin", "Walk times"]:
		if name == "Walk times":
			await _click(b._rare_btn.get_global_rect().get_center())
			await _wait(0.8)
		var c := _find(name, b._more_row)
		if c == null:
			_log("!! no %s in More tools" % name)
			continue
		await _click(c.get_global_rect().get_center())
		await _wait(1.8)
		_log("clicked %s: pressed %s; status '%s'; view %d, build3d %s" % [name, (c as BaseButton).button_pressed, _status(), b.view_axis, b.build3d])
		if name in ["Ghost", "3D build", "Front", "Skin", "Walk times", "Mirror F|B"]:
			if name == "Ghost":
				await _tile("laser")
				await _click(_cell(Vector3i(2, 0, 1)))
				await _wait(1.2)
				_log("placed with Ghost on: status '%s'" % _status())
			await _wait(1.0)
			if name == "Front":
				var top := _find("Top", b._more_row)
				if top:
					await _click(top.get_global_rect().get_center())
			else:
				await _click(c.get_global_rect().get_center())
			await _wait(1.2)
			_log("  undone %s: status '%s'" % [name, _status()])
	await _press("More tools")
	await _wait(1.0)
	# PAINT (right column, under the stats)
	_log("looks for PAINT: right panel scroll %d of %d" % [b._rscroll.scroll_vertical, int(b._rscroll.get_v_scroll_bar().max_value)])
	if b._shade_buttons.size() > 2:
		var sh: Control = b._shade_buttons[2]
		var vis: bool = sh.is_visible_in_tree() and b.get_viewport().get_visible_rect().encloses(sh.get_global_rect())
		_log("PAINT shades on screen without scrolling: %s" % vis)
		if not vis:
			b._rscroll.ensure_control_visible(sh)
			await _wait(1.0)
			_log("scrolled the right panel to PAINT")
		await _click(sh.get_global_rect().get_center())
		await _wait(2.0)
		_log("clicked shade '%s': status '%s'" % [DesignLib.PAINT_SHADES[2][0], _status()])
		var pt: Control = b._pattern_buttons[1]
		await _click(pt.get_global_rect().get_center())
		await _wait(2.0)
		_log("clicked pattern '%s': status '%s'" % [DesignLib.PAINT_PATTERNS[1], _status()])
		b._rscroll.scroll_vertical = 0
	await _wait(1.0)
	# SHARE: Copy code, New, Paste code
	await _press("Ship ...")
	await _press("Copy code")
	await _wait(2.0)
	_log("Copy code: status '%s'; clipboard starts '%s'" % [_status(), DisplayServer.clipboard_get().left(12)])
	await _press("New")
	await _wait(2.0)
	await _answer_unsaved("save")
	await _wait(1.5)
	_log("New: status '%s'; name '%s'" % [_status(), b._name_edit.text])
	await _press("Ship ...")
	await _press("Paste code")
	await _wait(2.0)
	_log("Paste code: status '%s'; name '%s', %d parts" % [_status(), b._name_edit.text, b.cells.size()])
	DisplayServer.clipboard_set("hey check out my ship lol")
	await _press("Ship ...")
	await _press("Paste code")
	await _wait(2.0)
	_log("Paste code with chat text: status '%s'" % _status())
	await _wait(2.0)
	_log("end")
	get_tree().quit(0)


var _snaps := ""
var _snap_n := 0

func _snap(what: String) -> void:
	if _snaps == "":
		return
	_snap_n += 1
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%02d-%s.png" % [_snaps, _snap_n, what])


## Picks a ship in the design list, as a player does.
func _load_ship(n: String) -> void:
	var lp: OptionButton = b._load_pick
	await _click(lp.get_global_rect().get_center())
	await _wait(1.0)
	await _snap("list")
	lp.get_popup().hide()
	for i in lp.item_count:
		if lp.get_item_text(i) == n:
			lp.select(i)
			lp.item_selected.emit(i)
			await _wait(0.8)
			await _answer_unsaved_if("discard")
			await _wait(0.8)
			_log("loaded %s: status '%s'; class %s; CHECKS %s" % [n, _status(), DesignLib.class_of(b._design().cells), _issue_tags()])
			return
	_log("!! %s is not in the design list" % n)


func _answer_unsaved_if(a: String) -> void:
	if b._unsaved_dlg and b._unsaved_dlg.visible:
		await _answer_unsaved(a)


## The line of CHECKS that names a kind: is it on screen, is it folded away?
func _line_state(kind: String) -> String:
	for i in b._issues.size():
		if b._issues[i].kind == kind:
			var shown: bool = b._checks.get_parsed_text().contains(str(b._issues[i].tag))
			return "%s, spelled out in CHECKS: %s, text '%s'" % [b._issues[i].tag, shown, b._issues[i].text]
	return "none"


func _run_respawn() -> void:
	var old := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--coldrun-snaps="):
			_snaps = a.trim_prefix("--coldrun-snaps=")
		if a.begins_with("--coldrun-old="):
			old = a.trim_prefix("--coldrun-old=")
	await _wait(1.0)
	_log("cold open (respawn): class %s, CHECKS %s, NO MEDBAY: %s" % [DesignLib.class_of(b._design().cells), _issue_tags(), _line_state("no_medbay")])
	# 1. The small first ship grows: when does NO MEDBAY first speak?
	await _press("Weapons")
	await _wait(0.5)
	await _tile("laser")
	await _wait(0.8)
	var said := false
	for z in [-2, 1]:
		await _place_try("laser pair at row %d" % z, Vector3i(1, 0, z))
		await _wait(0.8)
	await _press("Defence")
	await _wait(0.5)
	await _tile("shield")
	await _wait(0.8)
	await _place_try("shield", Vector3i(2, 0, -1))
	await _wait(1.0)
	said = _line_state("no_medbay") != "none"
	_log("grown to %s: NO MEDBAY %s; CHECKS %s; status '%s'" % [DesignLib.class_of(b._design().cells), _line_state("no_medbay"), _issue_tags(), _status()])
	await _snap("grown")
	if said:
		await _fix_by_click("no_medbay")
	# 2. A preset without a medbay.
	await _load_ship("Lancer")
	await _wait(2.0)
	await _snap("lancer")
	_log("Lancer: %s" % _line_state("no_medbay"))
	for i in b._issues.size():
		if b._issues[i].kind == "no_medbay" and not b._issues[i].cells.is_empty():
			await _move(_cell(b._issues[i].cells[0]))
			await _wait(1.5)
			await _snap("hover-mark")
			_log("hovers the NO MEDBAY mark on the grid: card '%s'" % _card_hint())
			await _click(_cell(b._issues[i].cells[0]))
			await _wait(1.5)
			await _snap("click-mark")
			_log("clicks it: status '%s', %s" % [_status(), _line_state("no_medbay")])
			await _key(KEY_Z)
			await _wait(0.5)
			break
	await _fix_by_click("no_medbay")
	# What is this new room? Hover it.
	for c in b._design().cells:
		if c[0] == "medbay_s":
			await _move(_cell(Vector3i(c[1], c[2], c[3])))
			await _wait(1.5)
			await _snap("hover-medbay")
			_log("hovers the new Medbay S: card '%s'" % _card_hint())
	await _press("Save")
	await _wait(1.5)
	_log("Save: status '%s', name '%s'" % [_status(), b._name_edit.text])
	# 3. An old ship with a clone bay.
	if old != "":
		await _load_ship(old)
		await _wait(1.5)
		await _snap("old")
		_log("unsaved after loading an old ship: %s" % b._is_unsaved())
		await _press("Crew & sensors")
		await _wait(1.5)
		await _snap("crew-tiles")
		_log("looks for its clone bay under Crew & sensors: status now '%s'" % _status())
	# 4. Fly it.
	await _press("TEST FLIGHT")
	await _wait(1.0)
	var dlg = b._fly_dlg if is_instance_valid(b) else null
	if dlg and dlg.visible:
		_log("!! problems dialog: " + dlg.text.replace("\n", " / "))
		await _snap("problems")
		await _click(dlg.buttons["fly"].get_global_rect().get_center())
	var t := 0.0
	while t < 20.0 and get_tree().current_scene and get_tree().current_scene.scene_file_path.contains("builder"):
		await _wait(0.25)
		t += 0.25
	await _wait(5.0)
	_log("in the test flight (%s)" % (get_tree().current_scene.scene_file_path if get_tree().current_scene else "?"))
	await _snap("flight")
	_log("end")
	get_tree().quit(0)


## Clicks Fix on a CHECKS line the way a player must: open the tips if they are
## folded, find the word Fix, click it.
func _fix_by_click(kind: String) -> void:
	var clicks := 0
	if not b._checks.get_parsed_text().contains("NO MEDBAY"):
		_log("the line is folded under the tips: opens them")
		b._on_check_meta("tips:1")
		clicks += 1
		await _wait(1.5)
	await _snap("tips")
	for i in b._issues.size():
		if b._issues[i].kind == kind:
			if b._issues[i].fix.is_empty():
				_log("!! %s has no Fix here: '%s'" % [kind, b._issues[i].text])
				return
			b._on_check_meta("fix:%d" % i)
			break
	await _wait(1.5)
	await _snap("fixed")
	_log("pressed Fix after %d clicks: status '%s'; CHECKS %s; class %s" % [clicks, _status(), _issue_tags(), DesignLib.class_of(b._design().cells)])


## --coldrun-school: Build School as somebody who has never seen the builder, with
## --builder-guide. Reads every word once at READ words a second, looks for each
## thing it was told to press, then clicks it for real. Prints the time of each step.
const READ := 3.0      # words a second: a slow, careful reader
const LOOK := 1.5      # s to find a thing on the page


func _read(what: String) -> void:
	await _wait(what.split(" ", false).size() / READ + 0.5)


func _find_then(p: Vector2, button := MOUSE_BUTTON_LEFT) -> void:
	await _wait(LOOK)
	await _click(p, button)
	await _wait(0.3)


func _on(c: Control) -> Vector2:
	return c.get_global_rect().get_center()


func _part(tab: String, t: String) -> void:
	if not b._part_buttons.has(t):
		await _wait(LOOK)
		await _press(tab)
		await _wait(0.4)
	await _find_then(_on(b._part_buttons[t]))


func _run_school() -> void:
	var g = b._guide
	while g == null or not g.active() or not b._icons_done:
		await get_tree().process_frame
		g = b._guide
	_game_t = 0.0
	var clicks := 0
	while g.active():
		var i: int = g.index
		var began := _game_t
		var asks: String = g._plain(g.steps[i].text)
		var key: String = str(g.steps[i].get("does", ""))
		await _read(asks)
		match key:
			"reactor":
				await _part("Power & drive", "reactor")
				await _find_then(_cell(Vector3i(-2, 0, -1)))
			"thruster":
				await _part("Power & drive", "thruster")
				await _find_then(_cell(Vector3i(-2, 0, 2)))
			"hatch", "mend":
				await _wait(LOOK)
				for k in b._issues.size():
					if b._issues[k].kind == ("no_hatch" if key == "hatch" else "no_door"):
						b._on_check_meta("fix:%d" % k)   # the link sits inside the text
						break
				if key == "mend":
					await _find_then(_on(b._door_box))
			"doors":
				await _find_then(_on(b._door_box))
				await _find_then((_cell(Vector3i(-2, 0, 1)) + _cell(Vector3i(-2, 0, 2))) * 0.5, MOUSE_BUTTON_RIGHT)
			"gun":
				await _part("Weapons", "laser_lite")
				if g.steps[i].has("next"):
					await _read(g._plain(str(g.steps[i].next.call())))
				await _find_then(_cell(Vector3i(-1, 0, -2)))
			"deck":
				await _find_then(_on(b._deck_up_btn))
			"turret":
				await _part("Weapons", "laser")
				await _find_then(_on(b._seat_buttons.gun1))
				await _find_then(_cell(Vector3i(0, 1, 0)))
			"tips":
				await _find_then(b._checks.get_global_rect().position + Vector2(60, 12))
				await _wait(LOOK)
				for k in b._issues.size():
					if b._issues[k].sev == DesignLib.ADVICE:
						b._on_check_meta("go:%d" % k)
						break
			"fly", "fly2":
				await _find_then(_on(b._test_btn))
				_log("SCHOOL %-9s %5.1f s" % [key, _game_t - began])
				_log("SCHOOL FLIES after %.0f s" % _game_t)
				get_tree().quit(0)
				return
		var t := 0.0
		while g.active() and g.index == i and t < 6.0:
			await _wait(0.1)
			t += 0.1
		_log("SCHOOL %-9s %5.1f s  %s" % [key, _game_t - began, "" if g.index != i else "STUCK: " + _status()])
		if g.active() and g.index == i:
			get_tree().quit(1)
			return
