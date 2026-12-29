extends Node
## Guard test for the Settings page, Esc menu and loading screen.
## godot --headless --path . -- --settings-test   (main menu starts it)

var fails: Array = []


func _check(ok: bool, what: String) -> void:
	print("[settings] %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		fails.append(what)


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var keep_shake := GameSettings.shake_on()
	var keep_db: float = Sfx.get_volume("master")
	# Settings page builds every section.
	var sp := SettingsPanel.new()
	get_tree().root.size = Vector2i(1280, 720)   # the smallest window; a headless one is 64 x 64
	get_tree().root.add_child(sp)
	await get_tree().process_frame
	_check(sp.find_child("Graphics", true, false) is OptionButton, "graphics choice on the page")
	var cb := sp.find_child("CameraShake", true, false) as CheckBox
	_check(cb != null, "camera shake switch on the page")
	var sharp := sp.find_child("SharpSpace", true, false) as CheckBox
	var was := Quality.sharp_space
	sharp.button_pressed = not was
	_check(Quality.sharp_space != was, "sharper space view switch works")
	sharp.button_pressed = was
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	var done := sp.find_child("Done", true, false) as Button
	_check(sp.get_viewport_rect().encloses(done.get_global_rect()) and sp.get_viewport_rect().encloses(sp.get_global_rect()), "the page and its Done button are on the screen")
	_check(sp.find_child("Vol_master", true, false) is HSlider, "master volume slider")
	_check(sp.find_child("Keys", true, false) is Button, "keys button")
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--settings-shot="):
			await get_tree().create_timer(0.5).timeout
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(a.trim_prefix("--settings-shot="))
	# A real click, not one pressed in code: the cover behind the page took them all (QA round 61).
	var shook := cb.button_pressed
	await _click(cb)
	_check(cb.button_pressed != shook, "a click on the page reaches its switch")
	cb.button_pressed = shook
	# The wheel moves the page, never the slider that happens to lie under it.
	var vol := sp.find_child("Vol_master", true, false) as HSlider
	var loud := vol.value
	for down in [true, false]:
		var wheel := InputEventMouseButton.new()
		wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
		wheel.pressed = down
		wheel.position = vol.get_viewport().get_final_transform() * vol.get_global_rect().get_center()
		wheel.global_position = wheel.position
		Input.parse_input_event(wheel)
		await get_tree().process_frame
		await get_tree().process_frame
	_check(vol.value == loud, "the wheel over a slider leaves it alone")
	vol.value = loud
	await _keys_page(sp)
	_keys()
	# Shake switch writes the setting and survives a reload.
	cb.button_pressed = false
	_check(GameSettings.camera_shake == false and CameraShake.enabled == false, "switch turns shake off (and the gate)")
	var cf := ConfigFile.new()
	cf.load(GameSettings.PATH)
	_check(cf.get_value("camera", "shake", true) == false, "shake off is saved")
	cb.button_pressed = true
	_check(GameSettings.shake_on(), "switch turns shake back on")
	# Every sound slider is there and writes Sfx's volume.
	for c in Sfx.CATEGORIES:
		_check(sp.find_child("Vol_" + str(c[0]), true, false) is HSlider, "slider for " + str(c[0]))
	var s := sp.find_child("Vol_master", true, false) as HSlider
	s.value = -12.0
	_check(is_equal_approx(Sfx.get_volume("master"), -12.0), "master slider sets the volume")
	sp.close()
	# Esc menu: Esc opens, Esc again closes; Settings from it returns to it.
	var gm := GameMenu.new()
	get_tree().root.add_child(gm)
	await get_tree().process_frame
	gm.open()
	_check(gm.is_open(), "menu opens")
	gm.open_settings()
	await get_tree().process_frame
	_check(gm.is_open() and gm._settings != null, "settings opens from the menu")
	gm._settings.close()
	_check(gm._panel.visible, "closing settings returns to the menu")
	gm.close()
	_check(not gm.is_open(), "menu closes")
	gm.queue_free()
	# Loading screen: fades out on its own even if the scene never has ships.
	var ls := LoadingScreen.new()
	ls.max_secs = 3.0
	get_tree().root.add_child(ls)
	var t0 := Time.get_ticks_msec()
	while is_instance_valid(ls) and Time.get_ticks_msec() - t0 < 30000:
		await get_tree().process_frame
	_check(not is_instance_valid(ls), "loading cover never traps the player")
	GameSettings.set_camera_shake(keep_shake)
	Sfx.set_volume("master", keep_db)
	print("SETTINGS TEST %s" % ("PASS" if fails.is_empty() else "FAIL " + str(fails)))
	get_tree().quit(0 if fails.is_empty() else 1)


func _click(on: Control) -> void:
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.position = on.get_viewport().get_final_transform() * on.get_global_rect().get_center()
		e.global_position = e.position
		Input.parse_input_event(e)
		for i in 2:
			await get_tree().process_frame


## The page of keys, opened from its button: it fits the smallest window, lies
## over Settings, says every key once, and Esc closes it alone.
func _keys_page(sp: SettingsPanel) -> void:
	(sp.find_child("Keys", true, false) as Button).pressed.emit()
	for i in 4:
		await get_tree().process_frame
	var page: KeybindPanel = null
	for c in sp.get_parent().get_children():
		if c is KeybindPanel:
			page = c
	if page == null:
		_check(false, "the keys button opens the page")
		return
	_check(Rect2(0, 0, 1280, 720).encloses(page.get_global_rect()), "the page of keys fits 1280x720, it is %s" % page.get_global_rect())
	_check(page.z_index > sp.z_index and page.top_level, "the page of keys lies over Settings")
	await _click(page._buttons["use"])
	_check(page._waiting == "use", "a click on a key reaches the page of keys")
	page._waiting = ""
	page._say("")
	page._refresh()
	_check(page._fixed.size() == Keybinds.FIXED.filter(Keybinds.fixed_shown).size(), "every fixed key has its row")
	_check(page._buttons.size() == Keybinds.ACTIONS.filter(func(a): return Keybinds.shown(a[0])).size(), "every key that can be changed has its button")
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--keys-shot="):
			if "--keys-wait" in OS.get_cmdline_user_args():
				page._wait_for("cruise")
			await get_tree().create_timer(0.5).timeout
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(a.trim_prefix("--keys-shot="))
			page._waiting = ""
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.physical_keycode = KEY_ESCAPE
	esc.pressed = true
	Input.parse_input_event(esc)
	for i in 3:
		await get_tree().process_frame
	_check(not is_instance_valid(page) and is_instance_valid(sp) and not sp.is_queued_for_deletion(), "Esc closes the page of keys and leaves Settings")


## Every key the match reads by itself stands in Keybinds.FIXED, so the page
## cannot fall behind the game. (Reads the scripts: not in an exported game.)
const READERS := ["res://scripts/combat/player_controller.gd", "res://scripts/economy/econ_hud.gd",
	"res://scripts/galaxy/galaxy_hud.gd", "res://scripts/combat/respawn_picker.gd"]
const NOT_KEYS := {"KEY_NONE": 1, "KEY_CTRL": 1, "KEY_1": 1}   # CTRL is named with the map, 1 to 9 stand in the picker itself

func _keys_read() -> void:
	var re := RegEx.create_from_string("\\bKEY_[A-Z0-9_]+\\b")
	var all := {}
	for r in Keybinds.FIXED:
		if r[1] != Keybinds.MOUSE:
			for k in r[2]:
				all[k] = true
	for path in READERS:
		var n := 0
		for m in re.search_all(FileAccess.get_file_as_string(path)):
			n += 1
			var word := m.get_string()
			var k := OS.find_keycode_from_string({"KEY_ESCAPE": "Escape", "KEY_KP_ENTER": "Kp Enter"}.get(word, word.trim_prefix("KEY_")))
			if NOT_KEYS.has(word) or k in [KEY_ENTER, KEY_KP_ENTER]:
				continue
			_check(all.has(k), "%s reads %s, the page of keys does not list it" % [path.get_file(), word])
		_check(n > 0, "keys found in " + path.get_file())
	# WASD and Q E come from the project's input map.
	for a in ["move_forward", "move_back", "move_left", "move_right", "move_up", "move_down"]:
		for e in InputMap.action_get_events(a):
			if e is InputEventKey:
				_check(not Keybinds.fixed_at("cruise", e.physical_keycode).is_empty(), "%s is kept at the helm" % a)
	# A German keyboard: its Y is on our Z spot. Trade goes with the letter, the slide with the spot.
	Keybinds.layout = {KEY_Z: KEY_Y, KEY_Y: KEY_Z}
	_check(Keybinds.why_not("use", KEY_Z).contains("Trade"), "German keyboard: the key with Y on it is trade")
	_check(Keybinds.why_not("use", KEY_Y) == "", "German keyboard: the key with Z on it is free on foot")
	_check(Keybinds.why_not("lockdown", KEY_Y).contains("Gun view"), "German keyboard: the key with Z on it is the gun view")
	for r in Keybinds.FIXED:
		if r[0] == "helm" and r[1] == Keybinds.SPOT and KEY_Z in r[2]:
			_check(Keybinds.fixed_label(r) == "Y X", "German keyboard: the slide says Y X")
	_check(Keybinds.yard_on_slide(), "German keyboard: one key slides and opens the yard")
	_check(Keybinds.FIXED.any(func(r): return Keybinds.fixed_words(r).contains("a short press")), "the page of keys says how that key opens the yard")
	Keybinds.layout = {}
	_check(not Keybinds.yard_on_slide(), "elsewhere Y only opens the yard")
	_check(Keybinds.why_not("cloak", KEY_Z) != "", "the cloak cannot go on Z, the slide")


## Changing a key never leaves two actions on one key in one place, and never
## moves what only shares the key somewhere else.
func _keys() -> void:
	Keybinds._ensure()
	var keep: Dictionary = Keybinds._map.duplicate()
	var clash := func() -> String:
		for a in Keybinds._map:
			for b in Keybinds._map:
				if a < b and Keybinds._map[a] == Keybinds._map[b] and Keybinds.meet(a, b):
					return "%s and %s on %s" % [a, b, Keybinds.label(a)]
		return ""
	Keybinds.reset()
	_check(clash.call() == "", "the keys as delivered do not meet " + clash.call())
	for a in Keybinds.ACTIONS:
		_check(Keybinds.why_not(a[0], a[2]) == "", "%s sits on a free key" % a[0])
	Keybinds.rebind("peek_deck", KEY_SPACE)
	_check(Keybinds.key("jump") == KEY_SPACE and Keybinds.key("ladder_up") == KEY_G, "deck peek on SPACE: the ladder swaps, the jump stays")
	for a in Keybinds.ACTIONS:
		for b in Keybinds.ACTIONS:
			Keybinds.reset()
			var was: Dictionary = Keybinds._map.duplicate()
			var why := Keybinds.rebind(a[0], b[2])
			if clash.call() != "" or (why != "" and Keybinds._map != was) or (why == "" and Keybinds.key(a[0]) != b[2]):
				_check(false, "%s on the key of %s: %s %s" % [a[0], b[0], clash.call(), why])
	Keybinds.reset()
	_check(Keybinds.rebind("jump", KEY_K) != "" and Keybinds.key("jump") == KEY_SPACE, "the jump cannot go on K, the charges")
	_check(Keybinds.rebind("fix", KEY_K) == "", "on foot K is free")
	_keys_read()
	# No row and no word for a part the game does not show yet.
	var page := KeybindPanel.new()
	add_child(page)
	for a in Keybinds.PARTS:
		var part: String = Keybinds.PARTS[a]
		_check(page._buttons.has(a) == (Keybinds.ACTIONS.any(func(x): return x[0] == a) and Defs.MODULES.has(part) and not DesignLib.is_later(part)), "the row for %s is there only when its part is" % a)
	for f in Keybinds.FIXED:
		if f.size() > 4:
			_check(page.find_children("*", "Label", true, false).any(func(l): return l.text == f[3]) != DesignLib.is_later(f[4]), "the grey row for %s is there only when its part is" % f[4])
	# The page never says the name of a part that is held back.
	var names := {"mines": "a mine ", "cloak": "loak", "saw": "saw", "charge": "the charges", "grinder": "grinder", "probe": "probe"}
	for l in page.find_children("*", "Label", true, false):
		for t in names:
			_check(not (l.text.contains(names[t]) and DesignLib.is_later(t)), "\"%s\" names %s, which is held back" % [l.text, t])
	print("[keys] shown: mines %s, cloak %s, charge %s, saw %s" % ["mines", "cloak", "charge", "saw"].map(func(t): return not DesignLib.is_later(t)))
	_check(page._buttons.has("shells") == (WarheadDock.on() or Fabricator.on()) and Keybinds.title("shells").contains("fabricator") == Fabricator.on(), "the row for the rounds is there with warheads, and names the fabricator only when there are some")
	_check(page._buttons.has("kit") == FieldPost.switched_on(), "the row for the base kit is there only when kits are")
	_check(Keybinds.why_not("jump", KEY_K).contains("the charges") != DesignLib.is_later("charge"), "K names the charges only when they are shown")
	page.free()
	# A file from before an action existed, with another action on its key.
	Keybinds.reset()
	Keybinds.rebind("jump", KEY_O)   # the kit takes SPACE
	var cf := ConfigFile.new()
	cf.load(Keybinds.PATH)
	cf.erase_section_key("keys", "kit")
	cf.save(Keybinds.PATH)
	Keybinds._loaded = false
	Keybinds._ensure()
	_check(clash.call() == "" and Keybinds.key("jump") == KEY_O, "an action new to old saved keys finds a free key")
	Keybinds._map = keep
	Keybinds.save()
