extends "res://scripts/dev/playtest.gd"
## Tangled-space capture (art thread, G 2026-12-10 19:03: "09 has no tangled
## space in it"). Played in the real game with real input: your Dart sits in
## a hollow facing a lit throat, burns through it (the game's own wrap: you
## come out of its partner in another hollow, turned), then turns to look
## round the new hollow. Only the opening placement is staged.
## Run (xvfb, opengl3, --write-movie, --fixed-fps 30):
##   -- --offline --galaxy --pirates=0 --seed=5 --lab-start=tangle --playtest=tangle_tour [--tt-secs=24] [--tt-shots=t,t]

var g := 0.0


var dbg: Callable


func _physics_process(d: float) -> void:
	g += d
	if dbg.is_valid() and int(g) != int(g - d):
		dbg.call()


func until(t: float) -> void:
	while g < t:
		await get_tree().physics_frame


func _shot_at(t: float) -> void:
	await until(t)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("/tmp/hero/tt_%s.png" % str(t))


func _run() -> void:
	var secs := 24.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--tt-secs="):
			secs = float(a.trim_prefix("--tt-secs="))
		elif a.begins_with("--tt-shots="):
			for t in a.trim_prefix("--tt-shots=").split(","):
				_shot_at(float(t))
	_quit(secs)
	await until(0.3)
	while arena.match_rules == null or arena.match_rules.galaxy == null:
		await get_tree().physics_frame
	var gx = arena.match_rules.galaxy
	var me: Node = ship()
	var sys: int = gx.system_of(me.global_position)
	var st: Dictionary = gx.system(sys)
	if not st.has("tangle"):
		print("[tt] not tangled: ", st.type)
		return
	var local: Vector3 = me.global_position - st.offset
	var h: int = gx.hollow_at(sys, local)
	if h < 0:
		h = gx.nearest_hollow(sys, local)
	var hs: Array = st.tangle.hollows
	var ths: Array = st.tangle.throats
	var lit := {}
	for to in st.tangle.next:
		for ti in st.tangle.next[to]:
			lit[ti] = true
	var pick := -1
	for ti in ths.size():
		if int(ths[ti].h) == h and int(ths[ti].to) >= 0 and not ths[ti].get("exit_only", false):
			if pick < 0 or (lit.has(ti) and not lit.has(pick)):
				pick = ti
	if pick < 0:
		print("[tt] no throat in hollow ", h)
		return
	var th: Dictionary = ths[pick]
	var in_dir: Vector3 = ((hs[h].pos as Vector3) - (th.pos as Vector3)).normalized()
	var start: Vector3 = st.offset + th.pos + in_dir * 235.0 + Vector3.UP * 12.0
	me.global_position = start
	me.velocity = Vector3.ZERO
	me.look_at(st.offset + th.pos, Vector3.UP)
	_aim_heading(st.offset + th.pos - start)
	for id in arena.ships:
		var o = arena.ships[id]
		if o != me and o.global_position.distance_to(start) < 3000.0 and not o.design.get("base", false):
			o.global_position += Vector3(0, 40000.0, 0)
	print("[tt] hollow %d throat %d r %.0f lit %s" % [h, pick, float(th.r), lit.has(pick)])
	var tp: Vector3 = st.offset + th.pos
	dbg = func(): print("[tt] t %.0f d %.0f v %.0f fwd.dot %.2f" % [g, me.global_position.distance_to(tp), me.velocity.length(), (-me.global_basis.z).dot((tp - me.global_position).normalized())])
	await until(1.2)
	key(KEY_W, true)
	await until(11.0)
	key(KEY_W, false)
	# Out in the other hollow: look round it.
	key(KEY_A, true)
	await until(15.5)
	key(KEY_A, false)
	key(KEY_W, true)
	await until(18.0)
	key(KEY_W, false)
	key(KEY_D, true)
	await until(21.0)
	key(KEY_D, false)


## Point the pilot's free-flight heading (what the mouse would set) along dir.
func _aim_heading(dir: Vector3) -> void:
	var pc = arena.controller
	if pc == null:
		return
	var dn := dir.normalized()
	pc.set("_head_yaw", atan2(-dn.x, -dn.z))
	pc.set("_head_pitch", asin(clampf(dn.y, -1.0, 1.0)))


func _quit(t: float) -> void:
	await until(t)
	get_tree().quit()
