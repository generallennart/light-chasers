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


var _judder_ship: Node3D
var _jud: Array = []
var _jud_cam := Vector3.INF
var _jud_d := 0.0


## Late in each frame (after the cameras moved): where your ship sits in the
## camera's view. Frame-to-frame change of that = the ship shaking on screen.
var _ship_cam: Array = []
class _LateProbe extends Node:
	var probe
	func _process(_d: float) -> void:
		if probe._judder_ship and is_instance_valid(probe._judder_ship):
			var c: Camera3D = probe._active_cam()
			if c:
				probe._ship_cam.append(c.global_transform.affine_inverse() * probe._judder_ship.global_position)


func _active_cam() -> Camera3D:
	var best: Camera3D
	var bd := INF
	for c in get_tree().root.find_children("*", "Camera3D", true, false):
		if c.current and c.is_visible_in_tree() and not c.get_viewport().disable_3d:
			var d: float = c.global_position.distance_to(_judder_ship.global_position)
			if d < bd:
				bd = d
				best = c
	return best


func _process(_d: float) -> void:
	if _judder_ship and is_instance_valid(_judder_ship):
		var c := _active_cam()
		if c:
			if _jud_cam != Vector3.INF:
				_jud.append([c.global_position.distance_to(_jud_cam), _judder_ship.velocity.length() * _jud_d])
			_jud_cam = c.global_position
			_jud_d = _d
	var now := Time.get_ticks_usec()
	if _last_us > 0 and "--perf-hitches" in OS.get_cmdline_user_args() and now - _last_us > 600000:
		print("[perf] HITCH %d ms at t=%.1f" % [(now - _last_us) / 1000, Time.get_ticks_msec() / 1000.0])
	if _why:
		_hitch_why(now)
	if _last_us > 0:
		_samples.append([(now - _last_us) / 1000.0,
			Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
			Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)])
	_last_us = now


var _movie := Engine.get_write_movie_path() != ""

## --perf-hitch-why[=MS]: each frame, note the materials of drawn geometry
## (and particles) seen for the first time; on a frame longer than MS
## (default 1000), print the ones first seen in the two frames before it
## (GL Compatibility compiles a shader the first time it is drawn).
var _why := Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--perf-hitch-why")) or "--perf-firstdraw" in OS.get_cmdline_user_args()
## --perf-firstdraw (CI guard, vision 2026-12-17): after the warm-up time, a
## shader drawn for the first time (it compiles mid-game on GL Compatibility)
## fails the run. Built-in material variants are listed, not failed.
var _strict := false
var _firstdraw: Array = []
var _why_ms := 1000.0
var _seen_mats := {}
var _new_mats: Array = []   # [frame, text]
var _why_frame := 0


func _hitch_why(now: int) -> void:
	_why_frame += 1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--perf-hitch-why="):
			_why_ms = float(a.get_slice("=", 1))
	if _last_us > 0 and (now - _last_us) / 1000.0 > _why_ms:
		print("[why] FRAME %d ms at t=%.1f; first seen just before:" % [(now - _last_us) / 1000, Time.get_ticks_msec() / 1000.0])
		for e in _new_mats:
			if e[0] >= _why_frame - 3:
				print("[why]   ", e[1])
	for gi in get_tree().root.find_children("*", "GeometryInstance3D", true, false):
		if not gi.is_visible_in_tree():
			continue
		var mats: Array = []
		if gi.material_override:
			mats.append(gi.material_override)
		if gi is MeshInstance3D and gi.mesh:
			for k in gi.mesh.get_surface_count():
				var m: Material = gi.get_active_material(k)
				if m:
					mats.append(m)
		elif gi is MultiMeshInstance3D and gi.multimesh and gi.multimesh.mesh and gi.multimesh.mesh.get_surface_count() > 0:
			var m2: Material = gi.multimesh.mesh.surface_get_material(0)
			if m2:
				mats.append(m2)
		elif gi is GPUParticles3D and gi.process_material:
			mats.append(gi.process_material)
		for m in mats:
			var key: String = m.get_class()
			if m is ShaderMaterial and m.shader:
				key = m.shader.resource_path if m.shader.resource_path != "" else "inline:%d" % m.shader.code.hash()
			if m is BaseMaterial3D:
				key = "Std:%d:%d:%d:%d" % [int(m.transparency), int(m.shading_mode), int(m.billboard_mode), int(m.emission_enabled)]
			if not _seen_mats.has(key):
				_seen_mats[key] = true
				_new_mats.append([_why_frame, "%s  (on %s)" % [key, gi.get_path()]])
				if _why_frame > 5:
					print("[why] new at t=%.1f: %s  (on %s)" % [Time.get_ticks_msec() / 1000.0, key, gi.get_path()])
				if _strict:
					var bad: bool = m is ShaderMaterial
					print("[firstdraw] %s %s  (on %s)" % ["FAIL" if bad else "note", key, gi.get_path()])
					if bad:
						_firstdraw.append(key)
	while _new_mats.size() > 200:
		_new_mats.pop_front()


## Waits in wall time; under --write-movie (fixed frame time) in game time.
func _wait(secs: float) -> void:
	if _movie:
		var t := 0.0
		while t < secs:
			await get_tree().process_frame
			t += get_process_delta_time()
		return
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
	if "--perf-firstdraw" in OS.get_cmdline_user_args():
		# Strict only once the loading cover and its warm-up are gone.
		while (LoadingScreen.active != null and is_instance_valid(LoadingScreen.active)) or get_tree().root.find_children("FxWarm", "", true, false).size() > 0:
			await get_tree().process_frame
		for i in 5:
			await get_tree().process_frame
		_strict = true
		_say("firstdraw: strict from t=%.1f" % (Time.get_ticks_msec() / 1000.0))
		if "--perf-firstdraw-selftest" in OS.get_cmdline_user_args():
			# Proof the guard bites: a shader nobody warmed, drawn mid-game.
			var sh := Shader.new()
			sh.code = "shader_type spatial;\nrender_mode unshaded;\nvoid fragment() { ALBEDO = vec3(1.0, 0.0, %.3f); }\n" % randf()
			var sm := ShaderMaterial.new()
			sm.shader = sh
			var q := MeshInstance3D.new()
			q.mesh = QuadMesh.new()
			q.material_override = sm
			var cam := _active_cam() if _judder_ship else get_viewport().get_camera_3d()
			add_child(q)
			if cam:
				q.global_position = cam.global_position - cam.global_basis.z * 3.0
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
		if a.begins_with("--perf-skyjump="):   # park near the gate to system N, wait, teleport there
			await _skyjump(int(a.trim_prefix("--perf-skyjump=")))
		if a.begins_with("--perf-cruise="):
			await _cruisetest(float(a.trim_prefix("--perf-cruise=")))
		if a == "--perf-lane":
			await _lanetest()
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
	if "--perf-firstdraw" in OS.get_cmdline_user_args():
		_say("FIRSTDRAW %s (%d shaders first drawn after loading%s)" % ["PASS" if _firstdraw.is_empty() else "FAIL", _firstdraw.size(), (": " + ", ".join(_firstdraw)) if not _firstdraw.is_empty() else ""])
	if out_path != "":
		var f := FileAccess.open(out_path, FileAccess.WRITE)
		if f:
			f.store_string("\n".join(_log) + "\n")
	_say("PERF DONE")
	if "--perf-firstdraw" in OS.get_cmdline_user_args():
		get_tree().quit(0 if _firstdraw.is_empty() else 1)
		return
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


func _key(k: Key, on: bool) -> void:
	var e := InputEventKey.new()
	e.keycode = k
	e.physical_keycode = k
	e.pressed = on
	Input.parse_input_event(e)


## Guard (v0.15 cruise lag): --perf-cruise=20 --perf-ticks=3 --perf-judder-max=0.4
## at 320x180 --quality=0: with the tick slower than the frame rate, an
## unsmoothed camera steps (spread ~1.6), Smooth keeps it ~0.1.
## --perf-cruise=SECS: hold W + Space (cruise) for SECS and log every second:
## speed, cruise multiplier, frame (avg/max), script process / physics ms,
## draw calls, nodes. --perf-budget=MS fails the run (CRUISE FAIL) when the
## CPU time per frame (process + physics) averages above MS.
func _cruisetest(secs: float) -> void:
	var g = arena.galaxy
	var me: Dictionary = arena.get_node("Controller").my()
	var sh = arena.ships.get(me.get("ship", 0))
	if g == null or sh == null:
		_say("cruise: no galaxy/ship")
		return
	var budget := 0.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--perf-budget="):
			budget = float(a.trim_prefix("--perf-budget="))
	var ctl = arena.get_node("Controller")
	var headless := DisplayServer.get_name() == "headless"
	if headless:   # no key input without a window: hand the controller the helm input
		ctl.dev_input = {"pilot": 1, "lock": false, "heading": -sh.global_basis.z, "move": Vector3(0, 0, -1), "volley": 0}
	_key(KEY_W, true)
	await _wait(1.0)
	_key(Keybinds.key("cruise"), true)
	if headless:
		ctl.dev_input["cruise"] = true
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--perf-ticks="):   # judder test on slow machines: tick slower than the frame rate
			Engine.physics_ticks_per_second = int(a.trim_prefix("--perf-ticks="))
	_judder_ship = sh
	_jud.clear()
	_ship_cam.clear()
	var lp := _LateProbe.new()
	lp.probe = self
	lp.process_priority = 100000
	add_child(lp)
	var all := {"frame": 0.0, "proc": 0.0, "phys": 0.0, "n": 0, "max": 0.0}
	var frames: Array[float] = []   # every frame time, for worst / p99
	var cpus: Array[float] = []     # script process + physics per frame
	var t0 := Time.get_ticks_msec()
	var waited := 0.0
	while (waited < secs) if _movie else (Time.get_ticks_msec() - t0 < int(secs * 1000.0)):
		_samples.clear()
		await _wait(1.0)
		waited += 1.0
		var n: int = max(1, _samples.size())
		var acc := [0.0, 0.0, 0.0, 0.0]
		var mx := 0.0
		for x in _samples:
			acc[0] += x[0]; acc[1] += x[1]; acc[2] += x[2]; acc[3] += x[3]
			mx = maxf(mx, x[0])
		var sy: Dictionary = g.data.systems[g.system_of(sh.global_position)]
		_say("cruise t %4.0f  v %6.0f m/s  x%5.1f  local %s  frame %6.1f (max %6.1f)  proc %6.2f  phys %6.2f  draws %5.0f  nodes %d  fps %d" % [
			(Time.get_ticks_msec() - t0) / 1000.0, sh.velocity.length(), g.cruise_mult(sh) if sh.get("cruise") else 1.0,
			str((sh.global_position - sy.offset).round()), acc[0] / n, mx, acc[1] / n, acc[2] / n, acc[3] / n,
			Performance.get_monitor(Performance.OBJECT_NODE_COUNT), Engine.get_frames_per_second()])
		all.frame += acc[0]; all.proc += acc[1]; all.phys += acc[2]; all.n += _samples.size(); all.max = maxf(all.max, mx)
		for x in _samples:
			frames.append(x[0])
			cpus.append(x[1] + x[2])
		if not sh.get("cruise") and Time.get_ticks_msec() - t0 > 3000:
			_say("cruise: dropped out (%s)" % sh.jump_note)
			_key(Keybinds.key("cruise"), false)
			await _wait(0.3)
			_key(Keybinds.key("cruise"), true)
	_key(Keybinds.key("cruise"), false)
	_key(KEY_W, false)
	if headless:
		ctl.dev_input = {}
	var n2: int = max(1, all.n)
	var cpu: float = (all.proc + all.phys) / n2
	_say("CRUISE frame %.1f ms max %.1f  cpu (proc+phys) %.2f ms/frame" % [all.frame / n2, all.max, cpu])
	if not frames.is_empty():
		frames.sort()
		cpus.sort()
		var k := clampi(int(ceil(frames.size() * 0.99)) - 1, 0, frames.size() - 1)
		var over := 0
		for f in frames:
			over += int(f > 2.0 * frames[frames.size() / 2])
		_say("CRUISE frames n=%d  median %.1f  p99 %.1f  worst %.1f ms  (> 2x median: %d)  cpu median %.2f p99 %.2f worst %.2f ms" % [
			frames.size(), frames[frames.size() / 2], frames[k], frames[-1], over, cpus[cpus.size() / 2], cpus[k], cpus[-1]])
	_judder_ship = null
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--perf-judder-csv="):
			var f := FileAccess.open(a.trim_prefix("--perf-judder-csv="), FileAccess.WRITE)
			f.store_line("frame,camera_step_m,expected_step_m")
			for k in _jud.size():
				f.store_line("%d,%.3f,%.3f" % [k, _jud[k][0], _jud[k][1]])
			f.close()
	if _ship_cam.size() > 5:
		var dd := 0.0
		var mxd := 0.0
		for k in range(1, _ship_cam.size()):
			var d: float = (_ship_cam[k] - _ship_cam[k - 1]).length()
			dd += d
			mxd = maxf(mxd, d)
		_say("CRUISE ship in view: mean move %.2f m/frame, worst %.2f m (0 = your ship sits still on screen)" % [dd / (_ship_cam.size() - 1), mxd])
	# Judder: camera step per drawn frame vs ship speed x frame time (1 = smooth).
	var rs: Array = []
	for j in _jud:
		if j[1] > 1.0:
			rs.append(j[0] / j[1])
	if rs.size() > 5:
		var mean := 0.0
		for r in rs:
			mean += r
		mean /= rs.size()
		var v := 0.0
		for r in rs:
			v += (r - mean) * (r - mean)
		_say("CRUISE judder: camera step / expected step mean %.2f  spread %.2f  (n=%d; 0 spread = smooth)" % [mean, sqrt(v / rs.size()), rs.size()])
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--perf-judder-max="):
				var lim := float(a.trim_prefix("--perf-judder-max="))
				_say("CRUISE JUDDER %s (spread %.2f, limit %.2f)" % ["PASS" if sqrt(v / rs.size()) <= lim else "FAIL", sqrt(v / rs.size()), lim])
	if _movie:
		get_tree().quit()
	if budget > 0.0:
		_say("CRUISE %s (budget %.1f ms cpu)" % ["PASS" if cpu <= budget else "FAIL", budget])


func _skyjump(wait: int) -> void:
	var g = arena.galaxy
	var me: Dictionary = arena.get_node("Controller").my()
	var sh = arena.ships.get(me.get("ship", 0))
	var nj: Array = g.nearest_jump(sh.global_position)
	var sys: int = g.system_of(sh.global_position)
	var to: int = nj[0]
	sh.global_position = g.jump_point(sys, to) + Vector3(0, 0, 1500)
	sh.velocity = Vector3.ZERO
	_say("skyjump: view system %d" % g.view_system)
	_say("skyjump: parked 1.5 km from the gate %d -> %d, waiting %d s" % [sys, to, wait])
	await _wait(wait)
	var t0 := Time.get_ticks_msec()
	sh.global_position = g.jump_point(sys, to)
	g.on_jump(sh, to)
	_samples.clear()
	await _wait(4.0)
	var mx := 0.0
	for x in _samples:
		mx = maxf(mx, x[0])
	_say("skyjump: view system now %d" % g.view_system)
	_say("skyjump: arrived; worst frame in the next 4 s %.0f ms" % mx)


## --perf-lane (variety ask 18 Dec): jump into the neighbouring "common"
## system, then frame cost Low/High at: arrival looking in, inside a lane
## cloud looking along the lane, outside looking through it, cruising along
## it, and a fight inside it. LANE_AT="x,y,z" (system-local) names the cloud
## centre on a build without lanes (baseline).
func _lanetest() -> void:
	var g = arena.galaxy
	var ctl = arena.get_node("Controller")
	var me: Dictionary = ctl.my()
	var sh = arena.ships.get(me.get("ship", 0))
	var from: int = g.ship_system(sh)
	var to := -1
	for l in g.system(from).links:
		if str(g.system(l).type) == (OS.get_environment("LANE_TYPE") if OS.has_environment("LANE_TYPE") else "common"):
			to = l
	if to < 0:
		_say("lanetest: no common neighbour of %d" % from)
		return
	sh.global_position = g.jump_point(from, to)
	g.on_jump(sh, to)
	var sy: Dictionary = g.system(to)
	var c: Vector3 = sy.offset
	await _wait(3.0)
	var cc: Vector3
	var cr := 0.0
	if sy.has("lane"):
		var lc: Array = sy.features.filter(func(f): return f.get("region", "") == "lane")
		var mid: Dictionary = lc[lc.size() / 2]
		cc = mid.pos
		cr = float(mid.radius)
		_say("lanetest lane %s: %d clouds, cloud_r %.0f, rr %.0f, cover %.0f%%; mid cloud at %s r %.0f" % [str(sy.lane.kind), lc.size(), float(sy.lane.get("cloud_r", 0.0)), float(sy.lane.get("rr", 0.0)), 100.0 * float(sy.lane.get("cover", 0.0)), str(cc), cr])
	else:
		var p := OS.get_environment("LANE_AT").split(",")
		cc = Vector3(float(p[0]), float(p[1]), float(p[2]))
		cr = float(OS.get_environment("LANE_R"))
		_say("lanetest: no lane (baseline); same spots, cloud at %s r %.0f" % [str(cc), cr])
	var cw: Vector3 = c + cc
	var tan: Vector3 = cc.normalized().cross(Vector3.UP)
	var arrive: Vector3 = sh.global_position
	var spots := [
		["arrive", arrive, c],
		["inside", cw - tan * 0.3 * cr + Vector3(0, 30, 0), cw + tan * cr],
		["outside", cw + cc.normalized() * cr * 1.4 + Vector3(0, 200, 0), cw],
	]
	for spot in spots:
		get_tree().paused = false
		for i in 20:
			g.place(sh, to, spot[1])
			sh.velocity = Vector3.ZERO
			sh.ang_velocity = Vector3.ZERO
			sh.look_at(spot[2], Vector3.UP)
			await get_tree().process_frame
		get_tree().paused = true
		for lv in ([Quality.LOW] if OS.has_environment("LANE_LOW_ONLY") else [Quality.LOW, Quality.HIGH]):
			Quality.set_level(lv)
			await _wait(1.5)
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(out_path.get_basename() + "_lane_%s%d.png" % [spot[0], lv])
			_say(_fmt("LANE %s %s" % [spot[0], Quality.NAMES[lv]], await _measure(win)))
		if OS.get_environment("LANE_STOP") == spot[0]:
			# Stay at this spot (paused world) for the baseline + --perf-ablate.
			return
	get_tree().paused = false
	# Cruise along the lane (starts at the cloud's back edge, nose along it).
	for lv in ([Quality.LOW] if OS.has_environment("LANE_LOW_ONLY") else [Quality.LOW, Quality.HIGH]):
		Quality.set_level(lv)
		g.place(sh, to, cw - tan * cr * 0.9)
		sh.velocity = Vector3.ZERO
		sh.ang_velocity = Vector3.ZERO
		sh.look_at(cw + tan * cr, Vector3.UP)
		ctl.dev_input = {"pilot": 1, "lock": false, "heading": tan, "move": Vector3(0, 0, -1), "volley": 0, "cruise": true}
		await _wait(2.0)
		var m := await _measure(win)
		_say(_fmt("LANE cruise %s (%.0f m/s, %.0f m from cloud centre)" % [Quality.NAMES[lv], sh.velocity.length(), sh.global_position.distance_to(cw)], m))
		ctl.dev_input = {}
	# A fight inside the cloud: the enemy bots brought in 180 m off.
	var foes: Array = []
	for id in arena.ships:
		var o = arena.ships[id]
		if is_instance_valid(o) and o.alive and o.team != sh.team:
			foes.append(o)
	var k := 0
	for o in foes.slice(0, 3):
		g.place(o, to, cw + tan * (180.0 + 60.0 * k) + Vector3(0, 20 * k, 0))
		o.velocity = Vector3.ZERO
		k += 1
	g.place(sh, to, cw)
	sh.velocity = Vector3.ZERO
	sh.look_at(cw + tan * 200.0, Vector3.UP)
	_say("lanetest fight: %d foes brought in" % k)
	for lv in ([Quality.LOW] if OS.has_environment("LANE_LOW_ONLY") else [Quality.LOW, Quality.HIGH]):
		Quality.set_level(lv)
		await _wait(3.0)   # steady state: fog eased in (1.5 s)
		var m := await _measure(win)
		var near := 0
		for o in foes:
			if is_instance_valid(o) and o.alive and int(o.system) == to and o.global_position.distance_to(sh.global_position) < 1500.0:
				near += 1
		_say(_fmt("LANE fight %s (%d foes within 1.5 km, %.0f m from cloud centre)" % [Quality.NAMES[lv], near, sh.global_position.distance_to(cw)], m))
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out_path.get_basename() + "_lane_fight.png")
