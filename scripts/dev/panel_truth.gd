extends Node
## Guard: every button and every key the shipyard, the Exchange and the builder
## over a match show is used for real, and must change something. Started by
## row_truth.gd:
##   --offline --galaxy --economy --seed=3 --pirates=0 --no-bot-teams --no-loading --row-truth=panels [--row-quick] [--row-list] [--panel=yard|exchange|builder]
## Prints ROW TRUTH panels PASS / FAIL. Needs a window (xvfb).

var arena: Node
var hud: Control
var econ: Node
var bad := 0
var n := 0
var words := []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run()


func _run() -> void:
	econ = arena.economy
	hud = econ.view.hud
	arena.controller.said.connect(func(t): words.append(t))
	var only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--panel="):
			only = a.trim_prefix("--panel=")
	for part: Array in [["yard", _yard], ["exchange", _exchange], ["builder", _builder]]:
		if only in ["", part[0]]:
			await part[1].call()
	print("ROW TRUTH panels %s, %d buttons and keys" % ["PASS" if bad == 0 else "FAIL: %d" % bad, n])
	get_tree().quit(0 if bad == 0 else 1)


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _frames(k: int) -> void:
	for i in k:
		await get_tree().process_frame


func _click(at: Vector2) -> void:
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.position = at
		e.global_position = at
		e.pressed = down
		Input.parse_input_event(e)
		await _frames(1)


func _press(k: int, ctrl := false) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = k
		e.physical_keycode = k
		e.ctrl_pressed = ctrl
		e.pressed = down
		Input.parse_input_event(e)
		await _frames(1)


func _say(ok: bool, what: String) -> void:
	n += 1
	bad += int(not ok)
	if not ok or "--row-list" in OS.get_cmdline_user_args():
		print("ROW %s %s" % ["ok" if ok else "DEAD", what])


func _me() -> Dictionary:
	return arena.crew[1]


## What a click in the yard or the Exchange can change.
func _state() -> String:
	var y: Control = hud._yard
	var team: int = _me().team
	var hold := []
	for id in arena.ships:
		if arena.ships[id].team == team:
			hold.append([id, arena.ships[id].crew_drones, Storage.current.view(id) if Storage.current else {}])
	return str([y.visible, y.category, y.selected, hud._panel.visible, MatchBuilder.of(arena).is_open, _me().get("ship"), _me().get("seat"), _me().get("walk"),
		econ.jobs.size() if "jobs" in econ else 0, arena.ships.size(), econ.merchants.scrip.duplicate() if econ.merchants else 0, hold, hud._notices.map(func(q): return q[0]), words.size()])


## The click has done something: at once or within a second and a half.
func _answer(was: String) -> bool:
	for i in 15:
		await _wait(0.1)
		if _state() != was:
			return true
	return false


## Yard: rich and poor, each kind of ship, every button that takes a click.
func _yard() -> void:
	var y: Control = hud._yard
	var team: int = _me().team
	var seat: Dictionary = _me().duplicate()
	var base: Node = econ.yard_of(team)
	var kinds: Array = ["Farming", "Your designs", y.BASE_KIT] if "--row-quick" in OS.get_cmdline_user_args() else y.CATEGORY_ORDER + [y.SURVEY]
	for rich in [true, false]:
		for kind: String in kinds:
			var other := "Offensive" if kind != "Offensive" else "Defensive"
			var ready := func(cat: String, pick: int) -> void:
				if MatchBuilder.of(arena).is_open:
					MatchBuilder.of(arena).close()
				econ.set_materials(base, {"ferrite": 5000.0 if rich else 0.0, "volatiles": 3000.0 if rich else 0.0})
				if econ.merchants:
					econ.merchants.scrip[team] = 3000.0 if rich else 0.0
				for k in ["ship", "seat", "walk"]:
					arena.crew[1][k] = seat[k]
				arena._sync_crew.rpc(arena.crew)
				if not y.visible:
					y.open()
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
				y._user_picked = true
				y.category = cat
				var l: Array = y._designs(cat)
				y.selected = l[mini(pick, l.size() - 1)] if not l.is_empty() else ""
				await _wait(0.3)
			await ready.call(kind, 0)
			if y.category != kind:
				continue
			var rects: Array = y._hits.map(func(h): return h[0])
			for r: Rect2 in rects:
				var did := false
				var there := false
				for go in 3:   # what is already chosen changes nothing: choose something else first
					await ready.call(other if go == 1 else kind, 1 if go == 2 else 0)
					if not y._hits.any(func(h): return h[0] == r):
						continue
					there = true
					var was := _state()
					await _click(y.get_global_transform() * r.get_center())
					did = await _answer(was)
					if did:
						break
				if there:   # else it left before the first click: the store had just run empty
					_say(did, "yard, %s, %s: button at %s" % ["rich" if rich else "poor", kind, r])
	y.visible = false
	if MatchBuilder.of(arena).is_open:
		MatchBuilder.of(arena).close()
	for k in ["ship", "seat", "walk"]:
		arena.crew[1][k] = seat[k]
	arena._sync_crew.rpc(arena.crew)
	for i in 3:   # the kit's lesson sheet is the last button: Esc is its own while it is open
		if GlanceSheet.any_open(get_tree()):
			await _press(KEY_ESCAPE)
			await _wait(0.3)
	for k in [KEY_Y, KEY_Y, KEY_Y, KEY_ESCAPE]:   # "Y closes", Esc too
		var was: bool = y.visible
		await _press(k)
		await _wait(0.2)
		_say(y.visible != was, "yard: [%s]" % OS.get_keycode_string(k))


func _exchange() -> void:
	if econ.merchants == null or econ.merchants.stations.is_empty():
		_say(false, "exchange: none in this galaxy")
		return
	var s: Node = arena.ships[_me().ship]
	var st: Dictionary = econ.merchants.stations[0]
	s.set_meta("tutorial_safe", true)
	arena.galaxy.place(s, int(st.get("sys", 0)), st.pos + Vector3(120, 0, 0))
	await _wait(1.5)
	await _press(KEY_Y)
	await _wait(0.4)
	_say(hud._panel.visible, "exchange: [Y] opens it")
	for rich in [true, false]:
		var row := 0
		while true:
			econ.merchants.scrip[int(_me().team)] = 3000.0 if rich else 0.0
			econ.clear_materials(s)
			if rich:
				Storage.current.put(s, "ferrite_ore", 30)
				Storage.current.put(s, "ferrite", 30)
			s.velocity = Vector3.ZERO
			await _wait(0.5)
			hud._refresh_panel()
			await _frames(2)
			var all: Array = hud._panel.find_children("*", "Button", true, false).filter(func(b): return b.is_visible_in_tree() and not b.disabled)
			if row >= all.size():
				break
			var b: Button = all[row]
			var name := b.text
			var was := _state()
			for up in hud._panel.find_children("*", "ScrollContainer", true, false):
				up.ensure_control_visible(b)
			await _frames(2)
			if not is_instance_valid(b):
				continue   # the panel was drawn anew
			await _click(b.get_global_rect().get_center())
			_say(await _answer(was), "exchange, %s: button %d \"%s\"" % ["rich" if rich else "poor", row, name])
			row += 1
	for k in [KEY_ESCAPE, KEY_Y, KEY_Y]:
		var was: bool = hud._panel.visible
		await _press(k)
		await _wait(0.2)
		_say(hud._panel.visible != was, "exchange: [%s]" % OS.get_keycode_string(k))


func _vars(o: Object) -> Dictionary:
	var out := {}
	for p in o.get_property_list():
		if p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE and not p.type in [TYPE_OBJECT, TYPE_CALLABLE]:
			out[p.name] = str(o.get(p.name)).hash()
	out["glance"] = is_instance_valid(o.get("_glance"))
	return out


## Every key the builder's words name ("Mirror (M)", "[b]Doors (D)[/b]"),
## pressed with nothing chosen and again right after a click on a button.
func _builder() -> void:
	var mb := MatchBuilder.of(arena)
	var why := mb.open()
	_say(why == "", "builder opens over the match  " + why)
	if why != "":
		return
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await _wait(1.0)
	var b: Node = mb.builder
	var find := RegEx.create_from_string("\\((Ctrl\\+)?([A-Z]|F[0-9]+|Tab|Esc|Home)\\)")
	var keys := {}
	var look := func() -> void:
		for c in b.find_children("*", "Control", true, false):
			if not c.is_visible_in_tree():
				continue
			for text: String in [str(c.get("text")) if "text" in c else "", c.tooltip_text]:
				for m in find.search_all(text):
					if not keys.has(m.get_string()):
						keys[m.get_string()] = [m.get_string(1) != "", m.get_string(2), text.strip_edges().left(50)]
	look.call()
	for k: String in keys:
		if keys[k][1] in ["T", "F10", "Esc"]:
			continue   # they leave or print: the match builder's own test presses them
		for after in ["", "a click on a button"]:
			var code := OS.find_keycode_from_string(keys[k][1])
			if k == "(Ctrl+Z)" or k == "(Ctrl+Y)":
				b._snapshot()   # a change to take back, and one to do again
				b._snapshot()
				b._do_undo()
			if k == "(F)":
				b._set_tool("thruster")   # said of parts that face somewhere
			if after != "":
				await _click(b._mirror_box.get_global_rect().get_center())
			await _wait(0.3)
			var a := _vars(b)
			await _wait(0.3)
			var c := _vars(b)
			var noise := a.keys().filter(func(q): return a[q] != c[q])
			await _press(code, keys[k][0])
			await _wait(0.3)
			var d := _vars(b)
			var did := c.keys().filter(func(q): return c[q] != d.get(q) and not q in noise and not q in ["_ed_dirty"])
			_say(not did.is_empty(), "builder %s \"%s\"%s -> %s" % [k, keys[k][2], ", after " + after if after != "" else "", did.slice(0, 5)])
			if is_instance_valid(b._glance):
				await _press(KEY_ESCAPE)
				await _wait(0.2)
				_say(not is_instance_valid(b._glance), "builder: Esc shuts BUILDING AT A GLANCE")
	for k in [KEY_F10, KEY_ESCAPE]:   # "BACK TO ... (F10)"; Esc leaves too
		if not mb.is_open:
			mb.open()
			await _wait(0.5)
		await _press(k)
		await _wait(0.4)
		_say(not mb.is_open, "builder: [%s] goes back to the match" % OS.get_keycode_string(k))
