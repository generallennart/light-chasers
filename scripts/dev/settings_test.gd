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
	get_tree().root.add_child(sp)
	await get_tree().process_frame
	_check(sp.find_child("Graphics", true, false) is OptionButton, "graphics choice on the page")
	var cb := sp.find_child("CameraShake", true, false) as CheckBox
	_check(cb != null, "camera shake switch on the page")
	_check(sp.find_child("Vol_master", true, false) is HSlider, "master volume slider")
	_check(sp.find_child("Keys", true, false) is Button, "keys button")
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--settings-shot="):
			await get_tree().create_timer(0.5).timeout
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(a.trim_prefix("--settings-shot="))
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
