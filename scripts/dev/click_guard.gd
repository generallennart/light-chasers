extends Node
## Guard: the mouse reaches every button on every page (24 Dec: the Settings page
## had lain under its own dark cover since v0.16, no click got through, and every
## test pressed its buttons in code). It moves a real pointer over each control
## and asks the game what lies under it.
##
##   -- --click-guard=menu             the main menu and each page it opens
##   -- --builder --click-guard=here   the ship builder
##   -- --offline --galaxy --seed=3 --bots=3 --no-loading --click-guard=match
##                                     the Esc menu and its pages (the yard draws its own
##                                     buttons: --match-builder-test and qa_session click them)

var bad: Array[String] = []
var seen := 0


static func wanted() -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--click-guard="):
			return a.trim_prefix("--click-guard=")
	return ""


func _ready() -> void:
	_run.call_deferred(wanted())


func _run(what: String) -> void:
	await _wait(6.0)
	if what == "menu":
		await _look("main menu", {})
		# (TRAINING is a window of its own: nothing of the menu can lie over it.)
		for steps: Array in [["SETTINGS"], ["SETTINGS", "Change keys..."], ["SETTINGS", "TEST LAB"], ["PLAY ALONE", "RACE"],
				["PLAY WITH FRIENDS"], ["PLAY WITH FRIENDS", "CHANGE THE RULES"], ["PLAY WITH FRIENDS", "CHANGE THE RULES", "DESIGN A GALAXY..."], ["PLAY ALONE"]]:
			get_tree().reload_current_scene()
			await _wait(1.5)
			await _path(steps)
	elif what == "match":
		await _wait(6.0)
		for steps: Array in [[KEY_ESCAPE], [KEY_ESCAPE, "At a glance"], [KEY_ESCAPE, "All AT A GLANCE sheets"], [KEY_ESCAPE, "Settings"], [KEY_ESCAPE, "Settings", "Change keys..."], [KEY_ESCAPE, "Race"]]:
			await _path(steps)
			for k in 4:   # out again, page by page
				if _pages_open():
					await _key(KEY_ESCAPE)
	else:
		await _look("this page", {})
	print("CLICK GUARD %s" % ("PASS, %d controls" % seen if bad.is_empty() else "FAIL: " + "; ".join(bad)))
	get_tree().quit(0 if bad.is_empty() else 1)


func _pages_open() -> bool:
	return Input.mouse_mode == Input.MOUSE_MODE_VISIBLE


## Open a page step by step; what the last step brought must be in reach.
func _path(steps: Array) -> void:
	var before := {}
	for s in steps:
		before = _shown()
		if s is String:
			var b := _button(s)
			if b == null:
				bad.append("no button %s after %s" % [s, steps])
				return
			b.pressed.emit()
		else:
			await _key(s)
		await _wait(1.0)
	await _look(" > ".join(steps.map(func(s): return s if s is String else OS.get_keycode_string(s))), before)


func _wait(secs: float) -> void:
	await get_tree().create_timer(secs, true, false, true).timeout


func _key(k: int) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = k as Key
		e.physical_keycode = k as Key
		e.pressed = down
		Input.parse_input_event(e)
		await _wait(0.3)


func _button(text: String) -> BaseButton:
	for c: Control in _shown():
		if c is Button and c.text.strip_edges().to_upper().begins_with(text.to_upper()):
			return c
	return null


## Every control a hand would use and that is switched on, scrolled away or not.
func _shown() -> Dictionary:
	var out := {}
	var todo: Array[Node] = [get_tree().root]
	while not todo.is_empty():
		var n: Node = todo.pop_back()
		if n is Window and n != get_tree().root or n is CanvasLayer and not n.visible or n is SubViewport:
			continue
		todo.append_array(n.get_children())
		if not (n is BaseButton or n is Slider or n is LineEdit) or not n.is_visible_in_tree() or n.mouse_filter == Control.MOUSE_FILTER_IGNORE:
			continue
		if n is BaseButton and n.disabled or n.size.x < 4.0 or n.size.y < 4.0:
			continue
		out[n] = true
	return out


func _middle(c: Control) -> Vector2:
	return c.get_global_transform_with_canvas() * (c.size * 0.5)


func _look(page: String, before: Dictionary) -> void:
	var n := 0
	for c: Control in _shown():
		if before.has(c) or not is_instance_valid(c):
			continue
		var p: Node = c.get_parent()
		while p is Control:
			if p is ScrollContainer:
				p.ensure_control_visible(c)
				await get_tree().process_frame
			p = p.get_parent()
		if not is_instance_valid(c) or not get_viewport().get_visible_rect().has_point(_middle(c)):
			if is_instance_valid(c):
				bad.append("%s: %s is off the screen" % [page, _name_of(c)])
			continue
		n += 1
		var e := InputEventMouseMotion.new()
		e.position = get_viewport().get_final_transform() * _middle(c)
		e.global_position = e.position
		get_viewport().push_input(e)
		await get_tree().process_frame
		if not is_instance_valid(c):
			continue
		var under := get_viewport().gui_get_hovered_control()
		if under != c and (under == null or not c.is_ancestor_of(under)):
			bad.append("%s: %s lies under %s" % [page, _name_of(c), "nothing" if under == null else _name_of(under)])
	seen += n
	print("[click] %s: %d controls" % [page, n])
	if n == 0:
		bad.append("%s: nothing to click" % page)


func _name_of(c: Control) -> String:
	return "%s '%s'" % [c.name if not c is Button else c.get_class(), c.text if "text" in c else ""]
