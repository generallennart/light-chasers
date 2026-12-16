extends Node
## Frame-time probe: --perf=OUT.txt [--perf-warm=S] [--perf-win=S] [--perf-ablate]
## Records frame time, CPU process/physics time, draw calls and node counts.
## With --perf-ablate it then hides (render) and pauses (script) each big
## subtree of the scene in turn and reports what each one costs.

var arena: Node
var out_path := ""
var warm := 8.0
var win := 4.0
var ablate := false
var max_depth := 1

var _samples: Array = []   # [frame_ms, proc_ms, phys_ms, draws, prims]
var _last_us := 0
var _log: PackedStringArray = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = -1000
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--perf-warm="):
			warm = float(a.trim_prefix("--perf-warm="))
		elif a.begins_with("--perf-depth="):
			max_depth = int(a.trim_prefix("--perf-depth="))
		elif a.begins_with("--perf-win="):
			win = float(a.trim_prefix("--perf-win="))
	ablate = "--perf-ablate" in OS.get_cmdline_user_args()
	_run.call_deferred()


func _process(_d: float) -> void:
	var now := Time.get_ticks_usec()
	if _last_us > 0 and "--perf-hitches" in OS.get_cmdline_user_args() and now - _last_us > 600000:
		print("[perf] HITCH %d ms at t=%.1f" % [(now - _last_us) / 1000, Time.get_ticks_msec() / 1000.0])
	if _last_us > 0:
		_samples.append([(now - _last_us) / 1000.0,
			Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
			Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)])
	_last_us = now


func _wait(secs: float) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(secs * 1000.0):
		await get_tree().process_frame


func _measure(secs: float) -> Dictionary:
	await _wait(0.6)   # let a toggle settle
	_samples.clear()
	await _wait(secs)
	var n: int = max(1, _samples.size())
	var fr: Array = []
	var acc := [0.0, 0.0, 0.0, 0.0, 0.0]
	for s in _samples:
		fr.append(s[0])
		for k in 5:
			acc[k] += s[k]
	fr.sort()
	return {"n": _samples.size(), "frame": acc[0] / n, "p95": fr[int(fr.size() * 0.95)] if fr.size() > 0 else 0.0, "max": fr[-1] if fr.size() > 0 else 0.0,
		"proc": acc[1] / n, "phys": acc[2] / n, "draws": acc[3] / n, "prims": acc[4] / n}


func _fmt(tag: String, m: Dictionary) -> String:
	return "%-58s frame %7.2f ms (p95 %7.2f max %7.1f)  proc %6.2f  phys %6.2f  draws %6.0f  prims %8.0f  n=%d" % [
		tag, m.frame, m.p95, m.max, m.proc, m.phys, m.draws, m.prims, m.n]


func _say(s: String) -> void:
	print("[perf] ", s)
	_log.append(s)


func _count(n: Node) -> int:
	var c := 1
	for ch in n.get_children():
		c += _count(ch)
	return c


func _candidates() -> Array:
	# Every subtree of 3+ nodes down to depth 4, plus any node with a script
	# whose subtree is small (sound players, single shaders).
	var res: Array = []
	var root := get_tree().current_scene if get_tree().current_scene else arena
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--perf-root="):
			root = root.get_node(a.trim_prefix("--perf-root="))
	_collect(root, 0, res)
	return res


func _collect(n: Node, depth: int, res: Array) -> void:
	for ch in n.get_children():
		if ch == self:
			continue
		var c := _count(ch)
		if c >= 20 or ch.get_script() != null or ch is GeometryInstance3D:
			res.append(ch)
		if depth < max_depth and c > 1:
			_collect(ch, depth + 1, res)


func _classes(n: Node, cls: Dictionary, vis: Dictionary) -> void:
	var c := n.get_class()
	cls[c] = cls.get(c, 0) + 1
	if (n is Node3D and n.is_visible_in_tree()) or (n is CanvasItem and n.is_visible_in_tree()):
		vis[c] = vis.get(c, 0) + 1
	for ch in n.get_children():
		_classes(ch, cls, vis)


func _dump(n: Node, d: int) -> void:
	var extra := ""
	if n is GeometryInstance3D:
		var mat: Material = n.material_override
		if mat == null and n is MeshInstance3D and n.mesh and n.mesh.get_surface_count() > 0:
			mat = n.get_active_material(0)
		if mat is ShaderMaterial and mat.shader:
			extra = " shader=" + mat.shader.resource_path.get_file()
		elif mat:
			extra = " mat=" + mat.get_class()
		if n is MeshInstance3D and n.mesh:
			extra += " mesh=%s aabb=%s" % [n.mesh.get_class(), n.get_aabb().size.snapped(Vector3.ONE)]
	_say("%s%s [%s%s] vis=%s%s" % ["  ".repeat(d), n.name, n.get_class(), ("/" + n.get_script().resource_path.get_file()) if n.get_script() else "", n.visible if "visible" in n else "", extra])
	if d < 4:
		for c in n.get_children():
			_dump(c, d + 1)


## Triggers each kind of effect once near the other ship and reports the
## frame it costs (first-use shader compiles show up as long frames).
func _fxtest() -> void:
	var mine = null
	var other = null
	for id in arena.ships:
		if mine == null:
			mine = arena.ships[id]
		elif other == null:
			other = arena.ships[id]
	if other == null:
		return
	var steps := []
	for kind in [0, 1, 2, 3, 4]:
		steps.append(["impact %d" % kind, func(): arena._impact(other.global_position + Vector3(0, 2, 0), kind, mine.ship_id, mine.team, "gun1", other.ship_id, 0, 30.0, kind == 0)])
	steps.append(["shard", func(): other._shed_shard(3)])
	steps.append(["destroy part", func():
		other.hp[5] = 0.0
		other.ghost[5] = 1
		other._mark_lost(5)
		other.break_off_loose(arena, 5)])
	steps.append(["fire", func(): arena.fire(mine, "cannon_m", mine.global_position, -mine.global_basis.z * 200.0, "gun1")])
	steps.append(["rocket", func(): arena.fire(mine, "rocket_m", mine.global_position, -mine.global_basis.z * 200.0, "gun1")])
	for st in steps:
		await _wait(1.0)
		var t0 := Time.get_ticks_usec()
		st[1].call()
		await RenderingServer.frame_post_draw
		await get_tree().process_frame
		_say("FX %-14s next frames %6.1f ms" % [st[0], (Time.get_ticks_usec() - t0) / 1000.0])


func _find_env(n: Node) -> WorldEnvironment:
	if n is WorldEnvironment and n.environment and n.environment.background_mode == Environment.BG_SKY:
		return n
	for c in n.get_children():
		if c is SubViewport and c.own_world_3d:
			continue
		var r := _find_env(c)
		if r:
			return r
	return null


func _run() -> void:
	await _wait(warm)
	var vp := get_viewport()
	_say("scene %s  nodes %d  objects %d  resolution %s" % [get_tree().current_scene.name if get_tree().current_scene else "?",
		Performance.get_monitor(Performance.OBJECT_NODE_COUNT), Performance.get_monitor(Performance.OBJECT_COUNT),
		vp.get_visible_rect().size])
	if arena and "ships" in arena:
		var parts := 0
		for id in arena.ships:
			var sh = arena.ships[id]
			parts += sh.types.size()
			_say("ship %d %-22s team %d parts %4d alive %s nodes %d" % [id, sh.display_name(), sh.team, sh.types.size(), sh.alive, _count(sh)])
		_say("ships %d parts %d" % [arena.ships.size(), parts])
	if "--perf-pause" in OS.get_cmdline_user_args():
		get_tree().paused = true   # render-only numbers
	var me: Dictionary = arena.get_node("Controller").my() if arena and arena.has_node("Controller") else {}
	_say("root 3D off %s  seat '%s' walk %s  view %s split %s  msaa %d  scale %.2f" % [vp.disable_3d, me.get("seat", ""), me.get("walk", 0), Clarity.eff(), Clarity.split(), vp.msaa_3d, vp.scaling_3d_scale])
	if "--perf-shot" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		vp.get_texture().get_image().save_png(out_path.get_basename() + ".png")
	if "--perf-classes" in OS.get_cmdline_user_args():
		var cls := {}
		var vis := {}
		_classes(get_tree().root, cls, vis)
		var ks: Array = cls.keys()
		ks.sort_custom(func(a, b): return cls[a] > cls[b])
		for k in ks.slice(0, 25):
			_say("class %-28s %6d  visible-in-tree %6d" % [k, cls[k], vis.get(k, 0)])
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--perf-tree="):
			_dump(arena.get_node(a.trim_prefix("--perf-tree=")), 0)
	if "--perf-skytest" in OS.get_cmdline_user_args():
		get_tree().paused = true
		Quality.level = Quality.HIGH
		await _wait(1.0)
		await RenderingServer.frame_post_draw
		vp.get_texture().get_image().save_png(out_path.get_basename() + "_live.png")
		Quality.level = Quality.MEDIUM
		var t0 := Time.get_ticks_msec()
		var we := _find_env(get_tree().root)
		while Time.get_ticks_msec() - t0 < 60000:
			await get_tree().process_frame
			var m = we.environment.sky.sky_material if we and we.environment.sky else null
			if m is ShaderMaterial and m.shader.resource_path.ends_with("sky_baked.gdshader"):
				break
		_say("bake took %d ms" % (Time.get_ticks_msec() - t0))
		await _wait(1.0)
		await RenderingServer.frame_post_draw
		vp.get_texture().get_image().save_png(out_path.get_basename() + "_baked.png")
		var basem := await _measure(win)
		_say(_fmt("BAKED sky", basem))
		Quality.level = Quality.HIGH
		await _wait(1.0)
		var livem := await _measure(win)
		_say(_fmt("LIVE sky", livem))
	if "--perf-fxtest" in OS.get_cmdline_user_args():
		await _fxtest()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--perf-star="):
			await _startest(float(a.trim_prefix("--perf-star=")))
		if a == "--perf-edge":
			await _edgetest()
	var base := await _measure(win)
	_say(_fmt("BASELINE", base))
	if ablate:
		var rows: Array = []
		for c in _candidates():
			if not is_instance_valid(c):
				continue
			var path := str(arena.get_path_to(c)) if arena and arena.is_ancestor_of(c) else str(c.get_path())
			var label := "%s [%s%s] (%d)" % [path, c.get_class(), ("/" + c.get_script().resource_path.get_file()) if c.get_script() else "", _count(c)]
			# Render: hide.
			if c is Node3D or c is CanvasItem:
				var was: bool = c.visible
				if was:
					c.visible = false
					var m := await _measure(win * 0.5)
					if is_instance_valid(c):
						c.visible = was
					rows.append([base.frame - m.frame, "HIDE  " + label, m])
			# Script: pause.
			if c.get_script() != null or _count(c) > 3:
				var pm: int = c.process_mode
				c.process_mode = Node.PROCESS_MODE_DISABLED
				var m2 := await _measure(win * 0.5)
				if is_instance_valid(c):
					c.process_mode = pm
				rows.append([base.frame - m2.frame, "PAUSE " + label, m2])
		# Whole-screen passes: the sky (background) and all 3D.
		var we := _find_env(get_tree().root)
		if we:
			var bg: int = we.environment.background_mode
			we.environment.background_mode = Environment.BG_COLOR
			var m3 := await _measure(win * 0.5)
			we.environment.background_mode = bg
			rows.append([base.frame - m3.frame, "SKY -> plain colour", m3])
			var gl: bool = we.environment.glow_enabled
			if gl:
				we.environment.glow_enabled = false
				var m4 := await _measure(win * 0.5)
				we.environment.glow_enabled = true
				rows.append([base.frame - m4.frame, "GLOW off", m4])
		vp.disable_3d = true
		var m5 := await _measure(win * 0.5)
		vp.disable_3d = false
		rows.append([base.frame - m5.frame, "ALL 3D off (HUD only)", m5])
		rows.sort_custom(func(a, b): return a[0] > b[0])
		_say("--- savings (baseline - variant), biggest first ---")
		for r in rows.slice(0, 40):
			_say("%+7.2f ms  %s" % [r[0], _fmt(r[1], r[2])])
		var again := await _measure(win)
		_say(_fmt("BASELINE again", again))
	if out_path != "":
		var f := FileAccess.open(out_path, FileAccess.WRITE)
		if f:
			f.store_string("\n".join(_log) + "\n")
	_say("PERF DONE")
	get_tree().quit(0)


## --perf-star=K: park my ship K star radii from the local star, nose on it,
## then measure each graphics level (paused, render only) and shoot a png.
## Space-local stage B: frame time at the far edge of the system you are in
## (use --lab-start=TYPE for the biggest one, --stack for stacked space),
## next to the same view near the gate you arrived at. Each Graphics level,
## a png per spot ("_edge_<spot><level>.png"). Far planes sized to the
## viewed system must still draw the whole system from its edge.
func _edgetest() -> void:
	var g = arena.galaxy
	var me: Dictionary = arena.get_node("Controller").my()
	var sh = arena.ships.get(me.get("ship", 0))
	if g == null or sh == null:
		_say("edgetest: no galaxy/ship")
		return
	var sys: int = g.ship_system(sh)
	var s: Dictionary = g.data.systems[sys]
	var centre: Vector3 = g.to_world(sys, Vector3.ZERO)
	var rad: float = GalaxyGen.radius_of(s)
	var away: Vector3 = sh.global_position - centre
	away.y = 0.0
	away = away.normalized() if away.length() > 1.0 else Vector3.BACK
	var start: Vector3 = sh.global_position
	for spot in [["edge", centre + away * rad * 0.97], ["start", start]]:
		get_tree().paused = false
		for i in 30:
			sh.global_position = spot[1]
			sh.velocity = Vector3.ZERO
			sh.ang_velocity = Vector3.ZERO
			sh.look_at(centre, Vector3.UP)
			await get_tree().process_frame
		_say("edgetest %s %s: %.0f m from the centre (system radius %.0f m, far plane %.0f m)" % [
			spot[0], s.type, (spot[1] - centre).length(), rad, Clarity.far()])
		get_tree().paused = true
		for lv in [Quality.LOW, Quality.HIGH]:
			Quality.set_level(lv)
			await _wait(1.5)
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(out_path.get_basename() + "_edge_%s%d.png" % [spot[0], lv])
			_say(_fmt("EDGE %s %s" % [spot[0], Quality.NAMES[lv]], await _measure(win)))
	get_tree().paused = false


func _startest(k: float) -> void:
	var g = arena.galaxy
	var me: Dictionary = arena.get_node("Controller").my()
	var sh = arena.ships.get(me.get("ship", 0))
	if g == null or sh == null:
		_say("startest: no galaxy/ship")
		return
	var s: Dictionary = g.data.systems[g.ship_system(sh)]
	var st: Array = g.phenomena.stars(s)
	if st.is_empty():
		_say("startest: no star in " + str(s.type))
		return
	var c: Vector3 = st[0][0]
	var r: float = float(st[0][1].r)
	var away: Vector3 = sh.global_position - c
	away.y = 0.0
	away = away.normalized() if away.length() > 1.0 else Vector3.BACK
	for i in 30:
		sh.global_position = c + away * r * k + Vector3.UP * r * 0.15
		sh.velocity = Vector3.ZERO
		sh.ang_velocity = Vector3.ZERO
		sh.look_at(c, Vector3.UP)
		await get_tree().process_frame
	_say("startest %s kind %s r %.0f m at %.2f r (%.0f m)" % [s.type, st[0][1].kind, r, k, r * k])
	get_tree().paused = true
	var levels := [Quality.HIGH, Quality.MEDIUM, Quality.LOW]
	for lv in levels:
		Quality.set_level(lv)
		await _wait(1.5)
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(out_path.get_basename() + "_star%d.png" % lv)
		_say(_fmt("STAR %s" % Quality.NAMES[lv], await _measure(win)))
	# Which star pieces cost most (High).
	Quality.set_level(Quality.HIGH)
	var parts: Array = []
	_star_parts(arena, parts)
	await _wait(1.0)
	var all := await _measure(win)
	_say(_fmt("STAR all", all))
	for n in parts:
		if not n.visible:
			continue
		n.visible = false
		var m := await _measure(win * 0.6)
		n.visible = true
		_say("  hide %-60s frame %+6.1f ms" % [str(arena.get_path_to(n)), m.frame - all.frame])
	get_tree().paused = false


func _star_parts(n: Node, out: Array) -> void:
	for c in n.get_children():
		if c is Node3D and (c.name in ["HeatHaze", "LensWarp", "Glow", "Centre"] or str(c.name).begins_with("Star")):
			out.append(c)
		_star_parts(c, out)
