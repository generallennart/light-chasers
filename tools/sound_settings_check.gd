extends SceneTree
## Guard test for the sound settings (category volumes):
##   - every category has a child bus under each main bus, sending into it;
##   - sounds route to their category (combat, space, alerts, crew);
##   - muting one category silences only that category (live peak meters);
##   - the inside muffle (low-pass + volume on SfxOutside) still works;
##   - volumes save and load; preload_combat loads combat + alert takes only.
## Live audio needs a display: xvfb-run -a godot --path . -s tools/sound_settings_check.gd
## (headless runs the routing checks only).

var fails := 0


func check(ok: bool, what: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ", what)
	else:
		print("ok   ", what)


func _init() -> void:
	# Keep the player's real settings out of it.
	var cfg := ProjectSettings.globalize_path(Sfx.SETTINGS_PATH)
	var had := FileAccess.file_exists(Sfx.SETTINGS_PATH)
	var backup := FileAccess.get_file_as_bytes(Sfx.SETTINGS_PATH) if had else PackedByteArray()
	Sfx._buses()
	for parent in [Sfx.BUS_OUT, Sfx.BUS_IN, Sfx.BUS_BIG, Sfx.BUS_NEWS]:
		for c in Sfx.CATEGORIES:
			var b := AudioServer.get_bus_index(Sfx.cat_bus(c[0], parent))
			check(b > AudioServer.get_bus_index(parent) and AudioServer.get_bus_send(b) == parent, "bus %s sends into %s" % [Sfx.cat_bus(c[0], parent), parent])
	for pair in [["cannon_fire_m", "combat"], ["hit_hull", "combat"], ["death_bam_l", "combat"], ["sp_thunder", "space"], ["sp_star_loop", "space"],
			["alert_fire", "alerts"], ["low_energy", "alerts"], ["core_taken_good", "alerts"], ["team_out_bad", "alerts"], ["door", "crew"], ["fire_loop", "crew"], ["ui_hover", "crew"]]:
		check(Sfx.category(pair[0]) == pair[1], "%s is %s" % pair)
	# Save / load.
	Sfx.set_volume("space", -12.0)
	Sfx._vol_loaded = false
	Sfx._vol = {}
	check(is_equal_approx(Sfx.get_volume("space"), -12.0), "volume saved and loaded")
	check(is_equal_approx(Sfx.get_volume("combat"), 0.0), "unset category is 0 dB")
	Sfx.set_volume("combat", -80.0)
	check(AudioServer.is_bus_mute(AudioServer.get_bus_index(Sfx.cat_bus("combat", Sfx.BUS_OUT))), "combat at the bottom is muted")
	check(not AudioServer.is_bus_mute(AudioServer.get_bus_index(Sfx.cat_bus("space", Sfx.BUS_OUT))), "space not muted")
	# The muffle is untouched by the sliders.
	Sfx._apply_inside(true)
	var out := AudioServer.get_bus_index(Sfx.BUS_OUT)
	var lp := AudioServer.get_bus_effect(out, 0) as AudioEffectLowPassFilter
	check(lp.cutoff_hz < 1000.0 and AudioServer.get_bus_volume_db(out) < -5.0, "inside muffle closes SfxOutside")
	check(is_equal_approx(AudioServer.get_bus_volume_db(AudioServer.get_bus_index(Sfx.cat_bus("space", Sfx.BUS_OUT))), -12.0), "slider kept while inside")
	Sfx._apply_inside(false)
	check(lp.cutoff_hz > 19000.0 and is_equal_approx(AudioServer.get_bus_volume_db(out), 0.0), "muffle opens again")
	var n := Sfx.preload_combat()
	var cats := {}
	for k in Sfx._streams:
		cats[Sfx.category(k)] = true
	check(n > 40 and cats.keys().all(func(c): return c in ["combat", "alerts"]), "preload_combat: %d takes, combat + alerts only %s" % [n, cats.keys()])
	if DisplayServer.get_name() != "headless":
		await _live()
	else:
		print("(headless: live audio checks skipped)")
	# Restore the player's file.
	if had:
		var f := FileAccess.open(Sfx.SETTINGS_PATH, FileAccess.WRITE)
		f.store_buffer(backup)
		f.close()
	else:
		DirAccess.remove_absolute(cfg)
	print("FAILS: %d" % fails)
	quit(1 if fails > 0 else 0)


## Real sound through the mixer: with combat muted, a cannon is silent and
## a space sound still plays; inside, the outside sound is quieter.
func _live() -> void:
	await process_frame
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.make_current()
	# Capture what actually leaves SfxOutside (peak meters keep stale values
	# when a bus goes quiet, so they can't prove silence).
	var out := AudioServer.get_bus_index(Sfx.BUS_OUT)
	var cap := AudioEffectCapture.new()
	cap.buffer_length = 2.0
	AudioServer.add_bus_effect(out, cap)
	var measure := func(sound: String) -> float:
		cap.clear_buffer()
		var p := Sfx.play(sound, Vector3(0, 0, -5), 0.0, 0.0, root)
		var top := 0.0
		for i in 45:
			await process_frame
			var fr := cap.get_buffer(cap.get_frames_available())
			for v in fr:
				top = maxf(top, maxf(absf(v.x), absf(v.y)))
		if is_instance_valid(p):
			p.queue_free()
		for i in 10:
			await process_frame
		return linear_to_db(maxf(top, 1e-10))
	Sfx.set_volume("combat", 0.0)
	var c_on: float = await measure.call("cannon_fire_m")
	Sfx.set_volume("combat", -80.0)
	var c_off: float = await measure.call("cannon_fire_m")
	var s_on: float = await measure.call("sp_thunder")
	print("     cannon %.1f dB, muted %.1f dB, thunder with combat muted %.1f dB" % [c_on, c_off, s_on])
	check(c_on > -40.0, "cannon is heard")
	check(c_off < -90.0, "muted combat is silent")
	check(s_on > -40.0, "space still heard with combat muted")
	Sfx.set_volume("combat", 0.0)
	Sfx._apply_inside(true)
	var c_in: float = await measure.call("cannon_fire_m")
	Sfx._apply_inside(false)
	print("     cannon from inside %.1f dB" % c_in)
	check(c_in < c_on - 3.0, "inside muffle still works")
