extends Node
## Space-scale look check (vision 2026-12-10): three stills per run so the
## Space.BODY candidates can be compared side by side.
##   xvfb-run ... godot --rendering-driver opengl3 --path . --resolution 1280x720 -- \
##     --offline --spectate --no-bot-teams --pirates=0 --seed=4 --system-types=,common \
##     --space-scale=10 --scale-shots=/tmp/scale/s10
## Writes PREFIX_gate.png (arrival at a gate, looking in), PREFIX_beside.png
## (a Corvette beside the star) and PREFIX_duel.png (two ships fighting with
## the star behind).

var arena: Node
var prefix := "/tmp/scale"
var _cam: Camera3D
var _sys: Dictionary


func _ready() -> void:
	_run()


func _spawn(design: String, pos: Vector3, team := 1) -> Node:
	var id: int = arena.spawn_ship_at(team, design, DesignLib.get_design(design), pos, 0.0, int(_sys.get("id", -1)))
	for k in 40:
		await get_tree().physics_frame
		if arena.ships.has(id):
			break
	return arena.ships.get(id)


func _hold(s, at: Vector3, look: Vector3) -> void:
	if s == null or not is_instance_valid(s):
		return
	s.global_position = at
	s.velocity = Vector3.ZERO
	s.look_at(look, Vector3.UP)


func _shot(name: String, from: Vector3, at: Vector3, keep: Array, frames := 30) -> void:
	if OS.has_environment("SHOT_FRAMES"):
		frames = int(OS.get_environment("SHOT_FRAMES"))   # hold longer (labels that fade in)
	for k in frames:
		for e in keep:
			_hold(e[0], e[1], e[2])
		_cam.global_position = from
		_cam.look_at(at, Vector3.UP)
		await get_tree().process_frame
	var img := get_viewport().get_texture().get_image()
	img.save_png("%s_%s.png" % [prefix, name])
	print("SCALE SHOT %s_%s.png" % [prefix, name])


func _map_overlay(galaxy, hs: Dictionary) -> void:
	var R: float = GalaxyGen.radius_of(hs)
	galaxy.set_meta("view_sys", int(hs.id))
	var turn := Basis(Vector3.UP, float(hs.get("_turn", 0.0)))
	var al: Dictionary = hs.duplicate()
	al.features = hs.features.map(func(f):
		var c: Dictionary = f.duplicate()
		if c.has("pos"):
			c.pos = turn.inverse() * (c.pos as Vector3)
		return c)
	var lof := float(hs.get("_home_lo", 0.0))   # this home's own real hazard
	var g0: Vector3 = turn.inverse() * (hs.jumps[hs.links[0]] as Vector3)
	var op: Vector3 = turn.inverse() * (hs.outposts[hs.homes[0]] as Vector3)
	var arr: Vector3 = g0 - g0.normalized() * 850.0
	var pw: Array = []
	var pwo: Array = []
	var w: float = GalaxyGen.route_len(al, arr, op, true, lof, 0.012 * R, pw)
	var wo: float = GalaxyGen.route_len(al, arr, op, false, lof, 0.012 * R, pwo)
	var cells: Array = []
	var lo: float = float(hs.get("_home_io", GalaxyGen.inner_orbit(hs) / R)) * R   # the ring the check measures
	var grid := 48
	for ix in grid:
		for iz in grid:
			var p := Vector3((ix + 0.5) / float(grid) * 2.0 - 1.0, 0.0, (iz + 0.5) / float(grid) * 2.0 - 1.0) * R
			var d := Vector2(p.x, p.z).length()
			if d > R or d < lo:
				continue
			for f in hs.features:
				if CloudShape.is_cloud(f) and f.has("pos") and not f.has("orbit") and not f.has("motion") and str(f.kind) != "radiation_belt":
					var q: Vector3 = p
					q.y = (f.pos as Vector3).y
					if CloudShape.inside(f, q - (f.pos as Vector3)):
						cells.append(p)
						break
	var to_world := func(v: Vector3) -> Vector3: return hs.offset + turn * v
	var layer := CanvasLayer.new()
	layer.layer = 100
	var ctl := Control.new()
	ctl.set_anchors_preset(Control.PRESET_FULL_RECT)
	ctl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(ctl)
	add_child(layer)
	var redraw := func(): ctl.queue_redraw()
	get_tree().process_frame.connect(redraw)
	var font := ThemeDB.fallback_font
	var cover: float = GalaxyGen.region_coverage(hs, 48, float(hs.get("_home_io", -1.0)))
	var det := (w - wo) / R
	ctl.draw.connect(func():
		if _cam == null:
			return
		for p in cells:
			var sp: Vector2 = _cam.unproject_position(hs.offset + p)
			ctl.draw_rect(Rect2(sp - Vector2(2, 2), Vector2(4, 4)), Color(1, 0, 1, 0.75))
		for pair in [[pwo, Color(1, 0.9, 0.2), 3.0], [pw, Color(0.2, 1, 1), 3.0]]:
			var pts := PackedVector2Array()
			for v in pair[0]:
				pts.append(_cam.unproject_position(to_world.call(v)))
			if pts.size() >= 2:
				ctl.draw_polyline(pts, pair[1], pair[2])
		if OS.has_environment("MAP_FEATS"):
			var fi := 0
			for f in hs.features:
				fi += 1
				if f.get("region", "") != "lane":
					continue
				var lp: Vector3 = turn.inverse() * (f.pos as Vector3)
				var cpt: Vector2 = _cam.unproject_position(to_world.call(Vector3(lp.x, 0, lp.z)))
				var ept: Vector2 = _cam.unproject_position(to_world.call(Vector3(lp.x + float(f.radius), 0, lp.z)))
				ctl.draw_arc(cpt, cpt.distance_to(ept), 0, TAU, 48, Color(0.3, 1, 0.3, 0.6), 1.5)
				ctl.draw_string(font, cpt, str(fi), HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(0.3, 1, 0.3))
		var a: Vector2 = _cam.unproject_position(to_world.call(Vector3(arr.x, 0, arr.z)))
		var o: Vector2 = _cam.unproject_position(to_world.call(op))
		ctl.draw_circle(a, 7, Color(0.2, 1, 0.3))
		ctl.draw_circle(o, 7, Color(1, 0.4, 0.2))
		var lines := ["%s (home, %s %s)" % [hs.name, str(hs.lane.kind), str(hs.lane.get("shape", ""))],
			"measured region cover %.0f%% of the play disc (magenta = measured cells)" % (cover * 100.0),
			"cyan: clear route gate arrival -> Outpost round the region  %.2f R (%.1f km)" % [w / R, w / 1000.0],
			"yellow: same route with no region  %.2f R (%.1f km)" % [wo / R, wo / 1000.0],
			"region detour %.2f R   (green dot = arrival, orange dot = Outpost)" % det]
		for i in lines.size():
			ctl.draw_string(font, Vector2(24, 40 + i * 30), lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color(1, 1, 1)))
	_cam = Camera3D.new()
	_cam.far = Space.FAR
	_cam.fov = 85.0
	arena.add_child(_cam)
	_cam.current = true
	Clarity.shot_cam = _cam
	for n in get_tree().root.find_children("*", "CanvasLayer", true, false):
		if n == layer:
			continue
		for c in n.get_children():
			if c is CanvasItem and not c is SubViewportContainer and c.find_children("*", "SubViewport", true, false).is_empty():
				c.visible = false
	for sh in arena.ships.values():
		if sh is Node3D:
			sh.visible = false
	print("SCALE MAP %s cover %.2f with %.3f R without %.3f R detour %.3f R" % [hs.name, cover, w / R, wo / R, det])
	await _shot("home_%s" % str(hs.name), hs.offset + Vector3(0, R * 1.3, R * 0.01), hs.offset, [], 40)
	get_tree().process_frame.disconnect(redraw)
	layer.queue_free()
	_cam.queue_free()
	_cam = null


func _run() -> void:
	for k in 60:
		await get_tree().process_frame
	var galaxy = arena.galaxy
	if "--scale-map" in OS.get_cmdline_user_args():
		# Only the dominant-region map still of the middle system.
		var sm: Dictionary = galaxy.data.systems[0]
		for s2 in galaxy.data.systems:
			if s2.has("lane"):
				sm = s2
				break
		if OS.has_environment("MAP_SYS"):
			sm = galaxy.data.systems[int(OS.get_environment("MAP_SYS"))]
		var Rm: float = GalaxyGen.radius_of(sm)
		print("SCALE SHOTS lane: %s %s, cover %.0f%% of the play disc" % [str(sm.lane.kind), str(sm.lane.get("shape", "")), 100.0 * float(sm.lane.cover)] if sm.has("lane") else "SCALE SHOTS no lane")
		galaxy.set_meta("view_sys", int(sm.id))
		_cam = Camera3D.new()
		_cam.far = Space.FAR
		_cam.fov = 70.0
		arena.add_child(_cam)
		_cam.current = true
		Clarity.shot_cam = _cam
		if OS.has_environment("MAP_OVERLAY"):
			# Vision (drawn = real = measured): every home from straight above,
			# the measured region cells in a debug colour, both clear routes
			# first gate -> Outpost and their lengths written on the still.
			for hs in galaxy.data.systems:
				if not hs.homes.is_empty() and hs.has("lane"):
					await _map_overlay(galaxy, hs)
			get_tree().quit(0)
			return
		await _shot("map", sm.offset + Vector3(0, Rm * 0.95, Rm * 0.75), sm.offset, [], 40)
		get_tree().quit(0)
		return
	if "--scale-prom-ride" in OS.get_cmdline_user_args():
		await _prom_ride(galaxy)
		get_tree().quit(0)
		return
	if "--scale-belt-label" in OS.get_cmdline_user_args():
		await _belt_label_shot(galaxy)
		get_tree().quit(0)
		return
	if "--scale-prom" in OS.get_cmdline_user_args():
		await _prom_shot(galaxy)
		get_tree().quit(0)
		return
	if "--scale-arrive" in OS.get_cmdline_user_args():
		await _arrive_shot(galaxy)
		get_tree().quit(0)
		return
	if "--scale-belt" in OS.get_cmdline_user_args():
		await _belt_shot(galaxy)
		get_tree().quit(0)
		return
	var sy: Dictionary = {}
	for s in galaxy.data.systems:
		if s.homes.is_empty() and s.type != "tangle":
			sy = s
			break
	if sy.is_empty():
		sy = galaxy.data.systems[0]
	var st: Dictionary = galaxy.phenomena.stars(sy)[0][1] if not galaxy.phenomena.stars(sy).is_empty() else {"r": 1000.0, "kill": 1200.0, "heat": 2400.0}
	var c: Vector3 = sy.offset
	_sys = sy
	galaxy.set_meta("view_sys", int(sy.id))   # stacked space: draw this system
	print("SCALE SHOTS scale %.1f system %s (%s) r %d m, kill %d m, heat %d m, radius %d km" % [Space.BODY, sy.name, sy.type, int(st.r), int(st.kill), int(st.heat), int(sy.radius / 1000.0)])
	_cam = Camera3D.new()
	_cam.far = Space.FAR
	_cam.near = 0.5
	_cam.fov = 70.0
	arena.add_child(_cam)
	_cam.current = true
	Clarity.shot_cam = _cam
	for n in get_tree().get_nodes_in_group("hud"):
		if n is CanvasItem:
			n.visible = false
	# 1. Arriving at a gate: ship 850 m in from the jump point, looking in.
	var to: int = sy.links[0]
	var jp: Vector3 = galaxy.jump_point(sy.id, to)
	var inward: Vector3 = (c - jp).normalized()
	var p1: Vector3 = jp + inward * 850.0
	var a := await _spawn("Lancer", p1)
	if "--lane-probe" in OS.get_cmdline_user_args():
		print("SCALE LANE %s" % (str(sy.lane.kind) if sy.has("lane") else "none"))
		get_tree().quit(0)
		return
	if "--lane-only" in OS.get_cmdline_user_args():
		var bl := await _spawn("Lancer", p1 + Vector3(400, 0, 0), 2)
		await _lane_shots(a, bl, sy, c, false)
		get_tree().quit(0)
		return
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--scale-clip="):
			var hs: Array = galaxy.phenomena.holes(sy)
			var axis: Vector3 = (hs[0].axis as Vector3) if not hs.is_empty() else Vector3.UP
			await _clip(a, p1, c, st, float(arg.trim_prefix("--scale-clip=")), axis)
			get_tree().quit(0)
			return
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--cruise-watch="):
			await _cruise_watch(a, p1, c, sy, float(arg.trim_prefix("--cruise-watch=")))
			get_tree().quit(0)
			return
		if arg.begins_with("--edge-clip="):
			# Fly out to the system edge in your own seat (HUD on): warning past
			# 1.3 radii, outward cruise stops past 1.6. Prints the cruise ramp.
			await _edge_clip(sy, float(arg.trim_prefix("--edge-clip=")))
			get_tree().quit(0)
			return
		if arg.begins_with("--belt-clip="):
			# --belt-clip=cross[:SECS] or crash[:SECS] (vision: solid belts).
			var parts: PackedStringArray = arg.trim_prefix("--belt-clip=").split(":")
			await _belt_clip(a, sy, parts[0], float(parts[1]) if parts.size() > 1 else 40.0)
			get_tree().quit(0)
			return
		if arg.begins_with("--prom-watch="):
			await _prom_watch(a, p1, inward, c, sy, st, float(arg.trim_prefix("--prom-watch=")))
			get_tree().quit(0)
			return
	if "--scale-near" in OS.get_cmdline_user_args():
		# Close-body look (QA rule 6): 1.3 / 1.6 / 2.5 / 5 kill radii out,
		# looking at the body and past it.
		var sd := Vector3(1, 0.25, 0.3).normalized()
		for k in [1.3, 1.6, 2.5, 5.0]:
			var at: Vector3 = c + sd * float(st.kill) * k
			_hold(a, at + sd * 200.0, c)
			await _shot("near%.1f" % k, at, c, [[a, at - sd * 30.0 + sd.cross(Vector3.UP) * 40.0, c]])
			await _shot("near%.1f_past" % k, at, c + sd.cross(Vector3.UP) * float(st.kill) * k * 0.8, [])
		get_tree().quit(0)
		return
	await _shot("gate", p1 - inward * 70.0 + Vector3(0, 18, 0), c, [[a, p1, c]])
	# 1b. From the arrival point toward the biggest cloud or meteor field in
	# view (vision: fields read as large regions from arrival).
	var best_at := Vector3.ZERO
	var best_k := 0.0
	var best_name := ""
	var best_f: Dictionary = {}
	for f in sy.features:
		if not (str(f.kind).begins_with("nebula_") or f.kind in ["dust", "radiation", "ion_storm"]):
			continue
		var only_kind := ""
		for ag in OS.get_cmdline_user_args():
			if ag.begins_with("--scale-cloud-kind="):
				only_kind = ag.trim_prefix("--scale-cloud-kind=")
		if only_kind != "" and str(f.kind) != only_kind:
			continue
		var fp: Vector3 = c + GalaxyGen.feature_pos(f, galaxy.phenomena.clock())
		var k := float(f.radius) / maxf(p1.distance_to(fp), 1.0)
		if k > best_k:
			best_k = k
			best_at = fp
			best_name = str(f.kind)
			best_f = f
	for stm in sy.get("storms", []):
		if Array(OS.get_cmdline_user_args()).any(func(x): return str(x).begins_with("--scale-cloud-kind=")):
			break
		var sp: Vector3 = c + (stm.pos as Vector3)
		var k2 := float(stm.radius) / maxf(p1.distance_to(sp), 1.0)
		if k2 > best_k:
			best_k = k2
			best_at = sp
			best_name = "meteor field"
	if best_k <= 0.0 and Array(OS.get_cmdline_user_args()).any(func(x): return str(x).begins_with("--scale-cloud-kind=")):
		print("SCALE SHOTS no such cloud here")
		get_tree().quit(0)
		return
	if best_k > 0.0:
		print("SCALE SHOTS clouds: %s at %d km, %.0f deg across" % [best_name, int(p1.distance_to(best_at) / 1000.0), rad_to_deg(2.0 * atan(best_k))])
		var args := OS.get_cmdline_user_args()
		if "--scale-cloud-debug" in args and not best_f.is_empty():
			# Vision: is the edge honest? The effect boundary as rims.
			var rn := PhenomenaArt.debug_effect_rims(best_f)
			arena.add_child(rn)
			rn.global_position = best_at
		var look2: Vector3 = best_at.lerp(c, 0.25)
		var aside: Vector3 = (look2 - p1).normalized().cross(Vector3.UP).normalized()
		await _shot("clouds", p1 - inward * 70.0 + Vector3(0, 18, 0), look2, [[a, p1 + aside * 60.0 - Vector3(0, 25, 0), look2]])
		# And from 2.5 cloud radii out, to see the region itself.
		var rr: float = best_k * p1.distance_to(best_at)
		var from2: Vector3 = best_at + (p1 - best_at).normalized() * rr * 2.5 + Vector3(0, rr * 0.3, 0)
		await _shot("cloud_near", from2, best_at, [[a, from2 + aside * 60.0 - Vector3(0, 25, 0), best_at]])
		for arg2 in args:
			if arg2.begins_with("--scale-cloud-cruise=") and not best_f.is_empty():
				await _cloud_cruise(a, best_at, rr, float(arg2.trim_prefix("--scale-cloud-cruise=")))
				get_tree().quit(0)
				return
		if "--scale-cloud-inside" in args and not best_f.is_empty():
			await _cloud_inside(a, best_f, best_at, p1)
			get_tree().quit(0)
			return
	# 1c. An asteroid belt, if the system has one: from above its near edge,
	# looking along the band.
	for f in sy.features:
		if f.kind != "belt":
			continue
		var dirb: Vector3 = Vector3(p1.x - c.x, 0, p1.z - c.z).normalized()
		var on: Vector3 = c + dirb * float(f.mid)
		var tang: Vector3 = dirb.cross(Vector3.UP).normalized()
		print("SCALE SHOTS belt: mid %d km, width %d km" % [int(float(f.mid) / 1000.0), int(float(f.width) / 1000.0)])
		await _shot("belt", on - tang * float(f.width) * 1.2 + Vector3(0, float(f.width) * 0.35, 0) + dirb * float(f.width) * 0.8, on + tang * float(f.width) * 2.0, [[a, on - tang * float(f.width) * 1.2 + Vector3(0, float(f.width) * 0.35 - 30.0, 0) + dirb * float(f.width) * 0.8 + tang * 120.0, on]])
		# Up close (vision r5): just outside the band, then inside it.
		var wb := float(f.width)
		var bs := on + dirb * wb * 0.25 + Vector3(0, 1100.0, 0)
		await _shot("belt_beside", bs, bs + tang * 3000.0 - dirb * 600.0 - Vector3(0, 1500, 0), [[a, bs + tang * 90.0 + Vector3(0, -25, 0), bs + tang * 3000.0]])
		var bi := on + Vector3(0, 60.0, 0)
		await _shot("belt_inside", bi, bi + tang * 3000.0, [[a, bi + tang * 110.0 + Vector3(0, -20, 0), bi + tang * 3000.0]])
		if "--scale-belt-perf" in OS.get_cmdline_user_args():
			await _belt_perf(a, bi, tang, dirb)
		break
	# 2. Parked beside the nearest world (vision: the star at most a quarter
	# of the screen from any place a player parks), the ship off the sight line.
	var side := Vector3(1, 0, 0.3).normalized()
	var near_pl: Array = []
	for pl in sy.planets:
		if near_pl.is_empty() or (pl[0] as Vector3).length() < (near_pl[0] as Vector3).length():
			near_pl = pl
	var p2: Vector3 = c + side * (float(st.heat) + 600.0)
	if not near_pl.is_empty():
		var pp: Vector3 = c + GalaxyGen.planet_pos(near_pl, galaxy.phenomena.clock())
		var out: Vector3 = (pp - c).normalized()
		var tang: Vector3 = out.cross(Vector3.UP).normalized()
		p2 = pp + tang * (float(near_pl[1]) * 1.5 + 600.0)
		print("SCALE SHOTS beside: world r %d m at %d km, star %.1f deg tall" % [int(near_pl[1]), int(pp.distance_to(c) / 1000.0), rad_to_deg(2.0 * atan(float(st.r) / p2.distance_to(c)))])
	var to_c: Vector3 = (c - p2).normalized()
	var off: Vector3 = to_c.cross(Vector3.UP).normalized()
	await _shot("beside", p2 - to_c * 90.0 + Vector3(0, 25, 0), c, [[a, p2 + off * 70.0 - Vector3(0, 20, 0), p2 + off * 70.0 + to_c * 100.0]])
	# 3. A duel with the star behind: two ships 400 m apart, camera behind one.
	var p3: Vector3 = c + side * (float(st.heat) * 1.8 + 2000.0)
	var b := await _spawn("Lancer", p3 - side * 400.0, 2)
	await _shot("duel", p3 + side * 110.0 + Vector3(0, 30, 0), c, [[a, p3, c], [b, p3 - side * 400.0, p3]])
	await _lane_shots(a, b, sy, c)
	get_tree().quit(0)


## A cruise into and out of a cloud (vision r3: the way in must not flash):
## camera and own ship fly a straight line through the cloud's centre at
## SPEED from 3 radii out to 3 radii past it. Record with --write-movie and
## run tools/flash_check.py on the result.
func _cloud_cruise(a: Node, at: Vector3, r: float, speed: float) -> void:
	for n in get_tree().get_nodes_in_group("hud"):
		if n is CanvasItem:
			n.visible = true
	var dir := Vector3(1, -0.12, 0.35).normalized()
	var start: Vector3 = at - dir * r * 3.0 + Vector3(0, r * 0.08, 0)
	var length: float = r * 6.0
	var secs: float = length / maxf(speed, 1.0)
	print("SCALE SHOTS cloud cruise: r %d m, %.1f s at %d m/s" % [int(r), secs, int(speed)])
	var fps: float = float(Engine.physics_ticks_per_second)
	var frames := int(secs * 30.0)
	for k in frames:
		var p: Vector3 = start + dir * speed * (float(k) / 30.0)
		_hold(a, p + dir * 90.0, p + dir * 1000.0)
		_cam.global_position = p - Vector3(0, -12.0, 0)
		_cam.look_at(p + dir * 1000.0, Vector3.UP)
		await get_tree().process_frame


## Inside a cloud (vision r2): at the edge looking in, and deep inside with
## two other ships at 400 m and 800 m ahead, HUD on.
func _cloud_inside(a: Node, f: Dictionary, at: Vector3, p1: Vector3) -> void:
	for n in get_tree().get_nodes_in_group("hud"):
		if n is CanvasItem:
			n.visible = true
	var l0: Dictionary = CloudShape.lobes(f)[0]
	var lc: Vector3 = at + (l0.c as Vector3)
	var dd: Vector3 = p1 - lc
	dd.y = 0.0
	dd = dd.normalized()
	var e: float = 1.0 / ((l0.inv as Basis) * dd).length()
	var edge: Vector3 = lc + dd * e * 0.95
	print("SCALE SHOTS inside: %s, main lobe reach %d m toward the gate" % [str(f.kind), int(e)])
	await _shot("inside_edge", edge + dd * 140.0 + Vector3(0, 30, 0), lc, [[a, edge, lc]])
	var fwd: Vector3 = -dd
	var side: Vector3 = fwd.cross(Vector3.UP).normalized()
	var q: Vector3 = lc + dd * e * 0.25
	var b1 := await _spawn("Lancer", q + fwd * 400.0, 2)
	var b2 := await _spawn("Lancer", q + fwd * 800.0 + side * 80.0, 2)
	# --inside-ally: the near Lancer flies for your team (vision: own-team marks
	# against the cloud's colour).
	var b0 := await _spawn("Lancer", q + fwd * 140.0 - side * 70.0, 0 if "--inside-ally" in OS.get_cmdline_user_args() else 2)
	var keep := [[a, q, q + fwd * 1000.0], [b0, q + fwd * 140.0 - side * 70.0, q], [b1, q + fwd * 400.0, q], [b2, q + fwd * 800.0 + side * 80.0, q]]
	await _shot("inside_deep", q - fwd * 60.0 + Vector3(0, 15, 0), q + fwd * 600.0, keep)
	# Deep inside: the game's own pilot camera and HUD (marks project from
	# it), so your own ship sits there instead of the spare Lancer.
	var ctl = arena.get_node_or_null("Controller")
	var own = arena.ships.get(int(ctl.my().get("ship", 0))) if ctl else null
	if own:
		keep[0] = [own, q, q + fwd * 1000.0]
		# Brought here from its spawn system: it lives in this system now
		# (else clarity's sight rule hides it as "another system").
		if "system" in own:
			own.system = int(_sys.get("id", -1))
		a.global_position = q - side * 300.0
		_cam.current = false
		Clarity.shot_cam = null
	await _shot("inside_hud", q - fwd * 110.0 + Vector3(0, 30, 0), q + fwd * 600.0, keep)
	if "--wind-guard" in OS.get_cmdline_user_args() and own:
		# Guard (variety's WR push): inside the shell's wind the pilot sees
		# chevrons + WIND on the ship, from the host's own in_shell_wind.
		var bw: Node = null
		for n in get_tree().root.find_children("*", "Control", true, false):
			var sc = n.get_script()
			if sc and str(sc.resource_path).ends_with("body_warn.gd"):
				bw = n
				break
		var lw: Vector3 = own.global_position - (_sys.get("offset", Vector3.ZERO) as Vector3)
		var host_in: bool = Phenomena.in_shell_wind(_sys, lw)
		var drawn: bool = bw != null and bool(bw.get("wind_push")) and (bw.get("wind_rect") as Rect2).size != Vector2.ZERO
		print("WIND GUARD %s: host in wind %s, cue drawn %s" % ["PASS" if host_in and drawn else "FAIL", str(host_in), str(drawn)])
	# --inside-hold=S: hold the play view S s more (record with --write-movie
	# --fixed-fps 30, keep the last S s): the gas moving past (vision clips).
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--inside-hold="):
			print("SCALE SHOTS inside hold start frame %d" % Engine.get_frames_drawn())
			await _shot("inside_hold", q - fwd * 110.0 + Vector3(0, 30, 0), q + fwd * 600.0, keep, int(float(arg.trim_prefix("--inside-hold=")) * 30.0))
	# The 400 m ship drifts out past the murk: its mark fades with a note.
	keep[2] = [b1, q + fwd * 720.0 - side * 60.0, q]
	Clarity.lost_fade = 6.0   # xvfb runs ~1 fps: hold the fade long enough to catch it
	await _shot("inside_lost", q - fwd * 110.0 + Vector3(0, 30, 0), q + fwd * 600.0, keep, 2)
	Clarity.lost_fade = 1.6


## Belt perf (variety's gate): 8 ships in the band, frame time with the
## boulders and gravel drawn vs hidden (llvmpipe: ratios only). Run with
## --quality=0 for Low.
func _belt_perf(a: Node, bi: Vector3, tang: Vector3, dirb: Vector3) -> void:
	var keep := [[a, bi + tang * 110.0 + Vector3(0, -20, 0), bi + tang * 3000.0]]
	for k in 7:
		var p := bi + tang * (250.0 + 180.0 * k) + dirb * (k % 3 - 1) * 120.0 + Vector3(0, (k % 2) * 40.0 - 20.0, 0)
		var sh := await _spawn("Lancer", p, 1 + k % 2)
		keep.append([sh, p, p + tang * 1000.0])
	var art: Array = get_tree().root.find_children("BeltBoulders", "", true, false) + get_tree().root.find_children("BeltRocks", "", true, false)
	for mode in ["on", "off", "on"]:
		for n in art:
			(n as Node3D).visible = mode == "on"
		var t0 := 0
		var frames := 0
		for f in 90:
			for e in keep:
				_hold(e[0], e[1], e[2])
			_cam.global_position = bi - tang * 60.0 + Vector3(0, 15, 0)
			_cam.look_at(bi + tang * 2000.0, Vector3.UP)
			await get_tree().process_frame
			if f == 30:
				t0 = Time.get_ticks_usec()
			if f >= 30:
				frames += 1
		var ms := float(Time.get_ticks_usec() - t0) / 1000.0 / frames
		var inst := 0
		for n in art:
			if n is BeltBoulders:
				for c in n.get_children():
					inst += (c as MultiMeshInstance3D).multimesh.instance_count
		print("SCALE BELT PERF quality %d, belt art %s: %.1f ms/frame (%d boulders drawn, BeltField.near %.2f ms avg)" % [Quality.level, mode, ms, inst, float(BeltField.prof_us) / 1000.0 / maxf(1.0, BeltField.prof_n)])


## Motion clip (vision: scale is felt in motion): the Lancer flies from the
## arrival gate toward the body and stops just outside its heat band (holes:
## 2.2 horizons), the chase camera behind it; a readout gives the distance to
## the surface. Record with --write-movie OUT.avi --fixed-fps 30.
func _clip(a: Node, from: Vector3, c: Vector3, st: Dictionary, secs: float, axis := Vector3.UP) -> void:
	var hole: bool = str(st.get("kind", "")) in ["hole", "white_hole"]
	var stop_r: float = float(st.kill) * 1.35 if hole else float(st.heat) + 500.0   # holes: the view changes most inside ~1.3 horizons
	var dir: Vector3 = (c - from).normalized()
	if hole:
		# Start at the system's edge (the hole is only drawn from inside its
		# system), where the whole shadow and the disc across it still fit.
		from = c - dir * maxf(from.distance_to(c), GalaxyGen.radius_of(_sys) * 0.97)
	var off: Vector3 = dir.cross(Vector3.UP).normalized() * float(st.r) * 0.35   # pass beside, not into the centre
	var to: Vector3 = c - dir * stop_r + off
	if hole:
		# End ~35 deg above the disc plane (along the spin axis) so the disc
		# is seen turning, not edge-on.
		var ax: Vector3 = axis.normalized()
		if ax.dot(-dir) < 0.0:
			ax = -ax
		var flat: Vector3 = (-dir - ax * ax.dot(-dir)).normalized()
		to = c + (flat * cos(deg_to_rad(35.0)) + ax * sin(deg_to_rad(35.0))) * stop_r
	var lbl := Label.new()
	lbl.add_theme_font_size_override("font_size", 22)
	lbl.position = Vector2(24, 660)
	var cl := CanvasLayer.new()
	cl.layer = 100
	cl.add_child(lbl)
	add_child(cl)
	var frames := int(secs * 30.0)
	for f in frames:
		var k: float = float(f) / float(frames - 1)
		var e: float = 1.0 - pow(1.0 - k, 2.2)   # fast cruise, easing in at the end
		var p: Vector3 = from.lerp(to, e)
		var fwd: Vector3 = (to - p).normalized() if k < 0.999 else dir
		_hold(a, p, p + fwd * 1000.0)
		var sway: Vector3 = Vector3(0, sin(k * 5.0) * 4.0, 0)
		_cam.global_position = p - fwd * 75.0 + Vector3(0, 20, 0) + sway
		# Last stretch (holes): tilt the view a third of the way toward the
		# hole, so the disc shows from above with the ship still in frame
		# (looking straight at it fills the screen with the shadow).
		var ldir: Vector3 = fwd
		if hole:
			# Keep the shadow's edge on screen: turn the view off the centre
			# by the shadow's apparent size (Schwarzschild: sin psi =
			# 2.6 Rs/d sqrt(1 - Rs/d), held at 90 deg inside the photon sphere)
			# minus 8 deg, so the rim and the squeezed sky stay in frame.
			var d: float = p.distance_to(c)
			var rs: float = float(st.kill)
			var sp: float = clampf(2.598 * rs / d * sqrt(maxf(0.0, 1.0 - rs / d)), 0.0, 1.0)
			var psi: float = asin(sp) if d > rs * 1.5 else deg_to_rad(90.0)   # the drawn shadow stops growing at the photon sphere
			var alpha: float = clampf(psi - deg_to_rad(8.0), 0.0, deg_to_rad(150.0))
			var toc: Vector3 = (c - p).normalized()
			var axn: Vector3 = axis.normalized()
			if axn.dot(-dir) < 0.0:
				axn = -axn
			var perp: Vector3 = axn - toc * toc.dot(axn)
			perp = perp.normalized() if perp.length() > 0.01 else Vector3.UP
			ldir = (toc * cos(alpha) + perp * sin(alpha)).normalized()
		if hole:
			_cam.global_position = p - (fwd.slerp(ldir, 0.5)).normalized() * 75.0 + Vector3(0, 20, 0) + sway
		_cam.look_at(_cam.global_position + ldir * 475.0, Vector3.UP if absf(ldir.y) < 0.95 else Vector3.FORWARD)
		var surf: float = p.distance_to(c) - (float(st.kill) if hole else float(st.r))
		lbl.text = "" if "--scale-clip-clean" in OS.get_cmdline_user_args() else "%s  %.1f km   ship 20 m" % ["Horizon" if hole else "Star surface", surf / 1000.0]
		for n in get_tree().root.find_children("*", "Label", true, false):
			if n != lbl and (n as Label).text.begins_with("YOUR SHIP"):
				n.visible = false
		await get_tree().process_frame


## Clarity still (vision v0.15): a radiation belt round its world, seen from
## outside, so the RADIATION BELT label can be judged at the belt's edge.
## The HUD stays on (Label3D declutter is part of what is judged).
func _belt_shot(galaxy) -> void:
	for sy in galaxy.data.systems:
		for f in sy.features:
			if f.kind != "radiation_belt":
				continue
			var at: Vector3 = sy.offset + (f.pos as Vector3)
			var r: float = float(f.radius)
			print("SCALE BELT system %s (%s) belt r %d m" % [sy.name, sy.type, int(r)])
			_cam = Camera3D.new()
			_cam.far = Space.FAR
			_cam.near = 0.5
			_cam.fov = 70.0
			arena.add_child(_cam)
			_cam.current = true
			var side := Vector3(0.3, 0.0, 1.0).normalized()
			await _shot("belt", at + side * r * 3.2 + Vector3(0, r * 0.9, 0), at, [])
			await _shot("belt_near", at + side * r * 1.8 + Vector3(0, r * 0.35, 0), at, [])
			return
	print("SCALE BELT none in this galaxy")


## Prominence pace check (vision 2026-12-16): SECS of the real match clock
## from the arrival point, then SECS from the orbit of the innermost world,
## both looking at the star. Use with --write-movie.
func _prom_watch(a: Node, p1: Vector3, inward: Vector3, c: Vector3, sy: Dictionary, st: Dictionary, secs: float) -> void:
	var ph = arena.galaxy.phenomena
	print("PROM WATCH star r %d m, pace %.2f, loop life now >= %.0f s (was %.0f-%.0f s with no pace)" % [int(st.r), Phenomena.prominence_pace(float(st.r)), Phenomena.PROM_MIN_LIFE, 8.0, 22.0])
	var cam1: Vector3 = p1 - inward * 70.0 + Vector3(0, 18, 0)
	var t0: float = ph.clock()
	while ph.clock() - t0 < secs:
		_hold(a, p1, c)
		_cam.global_position = cam1
		_cam.look_at(c, Vector3.UP)
		await get_tree().process_frame
	var best: Array = []
	var best_d := INF
	for pl in sy.planets:
		var d: float = (pl[0] as Vector3).length()
		if d < best_d:
			best_d = d
			best = pl
	if best.is_empty():
		return
	t0 = ph.clock()
	while ph.clock() - t0 < secs:
		var pp: Vector3 = c + GalaxyGen.planet_pos(best, ph.clock())
		var out: Vector3 = (pp - c).normalized()
		var side: Vector3 = out.cross(Vector3.UP).normalized()
		var at: Vector3 = pp + out * (float(best[1]) * 1.6) + side * float(best[1]) * 1.2 + Vector3(0, float(best[1]) * 0.4, 0)
		_hold(a, at - out * 60.0, c)
		_cam.global_position = at
		_cam.look_at(c, Vector3.UP)
		await get_tree().process_frame
	print("PROM WATCH done, planet orbit %d km from the star" % int(best_d / 1000.0))


## Space-big cruise clip (vision): a Lancer flown like a bot from the arrival
## point toward the farthest world, chase camera behind it, SECS of match time.
func _cruise_watch(a: Node, p1: Vector3, c: Vector3, sy: Dictionary, secs: float) -> void:
	var ph = arena.galaxy.phenomena
	var far: Array = []
	var far_d := -1.0
	for pl in sy.planets:
		var d: float = (pl[0] as Vector3).length()
		if d > far_d:
			far_d = d
			far = pl
	var goal: Vector3 = c + (GalaxyGen.planet_pos(far, ph.clock()) if not far.is_empty() else Vector3(0, 0, -20000))
	a.set_meta("steer_to", goal)
	var t0: float = ph.clock()
	var nt := 0.0
	while ph.clock() - t0 < secs and is_instance_valid(a):
		var back: Vector3 = a.global_basis.z
		_cam.global_position = a.global_position + back * 90.0 + Vector3(0, 22, 0)
		_cam.look_at(a.global_position - back * 400.0, Vector3.UP)
		if ph.clock() - t0 > nt:
			nt += 5.0
			print("CRUISE WATCH t %.0f speed %.0f m/s, %.1f km to go" % [ph.clock() - t0, a.velocity.length(), a.global_position.distance_to(goal) / 1000.0])
		await get_tree().process_frame


## Clarity still: a ship parked 250 m off a live prominence loop, HUD on, so
## the body warning's SOLAR PROMINENCE line can be judged (vision v0.15).
func _prom_shot(galaxy) -> void:
	for sy in galaxy.data.systems:
		var list: Array = galaxy.phenomena.stars(sy)
		if list.is_empty() or str(list[0][1].kind) != "star":
			continue
		var c: Vector3 = list[0][0]
		var rr: float = float(list[0][1].r)
		var now: float = galaxy.phenomena.clock()
		for lp in galaxy.phenomena.prominences(sy, now, 0):
			var ps: Dictionary = galaxy.phenomena.prominence_state(lp)
			if float(ps.life) < 0.6 or float(ps.form) < 0.9 or int(lp.fate) != 0 or float(lp.p) > 0.45 or float(lp.dur) < 14.0:
				continue
			var top: Vector3 = galaxy.phenomena.prominence_point(lp, ps, 0.5, now)
			var w: float = galaxy.phenomena.prominence_width(lp, ps, 0.5)
			var out: Vector3 = top.normalized()
			var at: Vector3 = c + top * rr + out * (w * rr + 250.0)
			print("SCALE PROM system %s star r %d m, ship %d m off the loop" % [sy.name, int(rr), 250])
			var a := await _spawn("Lancer", at)
			_cam = Camera3D.new()
			_cam.far = Space.FAR
			_cam.near = 0.5
			_cam.fov = 70.0
			arena.add_child(_cam)
			_cam.current = true
			var side: Vector3 = out.cross(Vector3.UP).normalized()
			await _shot("prom", at + out * 90.0 + side * 40.0 + Vector3(0, 25, 0), c + top * rr, [[a, at, c]])
			return
	print("SCALE PROM none live")


## Clip (vision v0.15, art's heat edge): the player's own ship, HUD on,
## flies into a live prominence loop and burns inside it for a few seconds.
## Not spectating: run with --write-movie and --scale-ride-secs=8.
##   -- --offline --pirates=0 --bots=0 --seed=4 --scale-shots=/tmp/p --scale-prom-ride
func _prom_ride(galaxy) -> void:
	var secs := 8.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--scale-ride-secs="):
			secs = float(a.trim_prefix("--scale-ride-secs="))
	var me: int = arena.multiplayer.get_unique_id()
	var ship = arena.ships.get(int(arena.crew.get(me, {}).get("ship", 0)))
	if ship == null:
		print("SCALE PROM RIDE no own ship (do not --spectate)")
		return
	for tries in 60:
		if await _prom_ride_try(galaxy, ship, secs):
			return
		await get_tree().create_timer(1.0).timeout
	print("SCALE PROM RIDE none live")


func _prom_ride_try(galaxy, ship, secs: float) -> bool:
	for sy in galaxy.data.systems:
		var list: Array = galaxy.phenomena.stars(sy)
		if list.is_empty() or str(list[0][1].kind) != "star":
			continue
		var c: Vector3 = list[0][0]
		var rr: float = float(list[0][1].r)
		var now: float = galaxy.phenomena.clock()
		for lp in galaxy.phenomena.prominences(sy, now, 0):
			var ps: Dictionary = galaxy.phenomena.prominence_state(lp)
			if float(ps.life) < 0.6 or float(ps.form) < 0.9 or int(lp.fate) != 0 or float(lp.p) > 0.5 or float(lp.dur) < 14.0:
				continue
			var top: Vector3 = galaxy.phenomena.prominence_point(lp, ps, 0.5, now)
			var w: float = galaxy.phenomena.prominence_width(lp, ps, 0.5)
			var out: Vector3 = top.normalized()
			var side: Vector3 = out.cross(Vector3.UP).normalized()
			var goal: Vector3 = c + top * rr
			# Come in from the side, level with the loop top, so the way out
			# is the way we came (and back up away from the star).
			var start: Vector3 = goal + side * (w * rr + 260.0)
			print("SCALE PROM RIDE system %s star r %d m, tube r %d m, start %d m off" % [sy.name, int(rr), int(w * rr), int(w * rr + 260.0)])
			ship.global_position = start
			ship.look_at(goal, out)
			var heading: Basis = ship.global_basis
			var t0 := 0.0
			var peak := 0.0
			while t0 < secs:
				await get_tree().physics_frame
				t0 += get_physics_process_delta_time()
				if not is_instance_valid(ship) or not ship.alive:
					break
				# Follow the live loop top (it moves): fly in at ~70 m/s, then
				# hang inside it, nose on the tube, the way out behind us.
				var n2: float = galaxy.phenomena.clock()
				var ps2: Dictionary = galaxy.phenomena.prominence_state(lp)
				var g2: Vector3 = c + galaxy.phenomena.prominence_point(lp, ps2, 0.5, n2) * rr
				var to: Vector3 = g2 - ship.global_position
				var want: Vector3 = to.normalized() * minf(90.0, to.length() * 3.0)
				ship.velocity = want
				ship.global_basis = heading   # steady nose: the clip judges the cue, not a tumble
				peak = maxf(peak, Clarity.prominence_in)
			print("SCALE PROM RIDE done, prominence_in peak %.2f" % peak)
			return true
	return false


## Clarity still (vision v0.15): arrival at a gate of the busiest system
## (most labelled features), looking in, HUD on: world labels must not
## sit on each other (declutter) or be cut at the screen edge.
func _arrive_shot(galaxy) -> void:
	var best: Dictionary = {}
	for sy in galaxy.data.systems:
		if sy.links.is_empty() or sy.type == "tangle":
			continue
		if best.is_empty() or sy.features.size() > best.features.size():
			best = sy
	var kinds := []
	for f in best.features:
		kinds.append(f.kind)
	print("SCALE ARRIVE system %s (%s) features %s" % [best.name, best.type, kinds])
	var c: Vector3 = best.offset
	_cam = Camera3D.new()
	_cam.far = Space.FAR
	_cam.near = 0.5
	_cam.fov = 70.0
	arena.add_child(_cam)
	_cam.current = true
	var k := 0
	for to in best.links:
		var jp: Vector3 = galaxy.jump_point(best.id, to)
		var inward: Vector3 = (c - jp).normalized()
		var p1: Vector3 = jp + inward * 850.0
		var a := await _spawn("Lancer", p1)
		await _shot("arrive%d" % k, p1 - inward * 70.0 + Vector3(0, 18, 0), c, [[a, p1, c]])
		if a:
			a.queue_free()
		k += 1


## Solid belt clips: "cross" = a cruise across the band (plain cruise inside,
## steering round boulders); "crash" = hand flight at 35 m/s into a boulder.
func _belt_clip(a: Node, sy: Dictionary, kind: String, secs: float) -> void:
	var g = arena.galaxy
	var bf: BeltField = g.belts
	var fl: Array = sy.features.filter(func(x): return x.kind == "belt")
	if bf == null or fl.is_empty():
		print("SCALE BELT no belt in %s" % sy.name)
		return
	var f: Dictionary = fl[0]
	var off: Vector3 = sy.offset
	var target: Array = []
	for k in 90:
		var ang := TAU * k / 90.0
		for b in bf.near(sy.id, Vector3(cos(ang), 0, sin(ang)) * float(f.mid), 1500.0):
			if float(b[1]) >= 18.0 and bf.near(sy.id, b[0], 350.0).size() == 1:
				target = b
				break
		if not target.is_empty():
			break
	var tp: Vector3 = target[0] if not target.is_empty() else Vector3(float(f.mid), 0, 0)
	var ph = g.phenomena
	var t0: float = ph.clock()
	if kind == "cross":
		var ang := atan2(tp.z, tp.x) + 0.4
		var rad := Vector3(cos(ang), 0, sin(ang))
		var start: Vector3 = off + rad * (float(f.inner) - 3000.0)
		var goal: Vector3 = off + rad * (float(f.radius) + 3000.0)
		_hold(a, start, goal)
		a.set_meta("steer_to", goal)
		var nt := 0.0
		while ph.clock() - t0 < secs and is_instance_valid(a):
			var back: Vector3 = a.global_basis.z
			_cam.global_position = a.global_position + back * 90.0 + Vector3(0, 22, 0)
			_cam.look_at(a.global_position - back * 400.0, Vector3.UP)
			if ph.clock() - t0 > nt:
				nt += 2.0
				print("SCALE BELT cross t %.0f speed %.0f m/s in band %s note '%s' parts %d" % [ph.clock() - t0, a.velocity.length(), str(bf.in_band(sy.id, a.global_position - off)), a.jump_note, a.modules_alive() if a.has_method("modules_alive") else -1])
			await get_tree().process_frame
	else:
		var bp: Vector3 = off + tp
		var br: float = target[1] if not target.is_empty() else 20.0
		var dir := Vector3(1, 0, 0.3).normalized()
		_hold(a, bp - dir * (br + 260.0), bp)
		a.set_meta("coast", true)
		var hit := false
		var side := dir.cross(Vector3.UP).normalized()
		while ph.clock() - t0 < secs and is_instance_valid(a):
			if not hit:
				a.velocity = dir * 35.0
				if a.global_position.distance_to(bp) < br + a.radius * 0.75:
					hit = true
					print("SCALE BELT crash at t %.1f into a %.0f m boulder" % [ph.clock() - t0, br])
			var mid: Vector3 = a.global_position.lerp(bp, 0.5)
			_cam.global_position = mid + side * 170.0 + Vector3(0, 45, 0)
			_cam.look_at(mid, Vector3.UP)
			await get_tree().process_frame


func _key(k: Key, on: bool) -> void:
	var e := InputEventKey.new()
	e.keycode = k
	e.physical_keycode = k
	e.pressed = on
	Input.parse_input_event(e)


func _edge_clip(sy: Dictionary, secs: float) -> void:
	var g = arena.galaxy
	var ctl = arena.get_node_or_null("Controller")
	var own = arena.ships.get(int(ctl.my().get("ship", 0))) if ctl else null
	if own == null:
		print("SCALE EDGE no own ship (run without --spectate)")
		return
	var R: float = GalaxyGen.radius_of(sy)
	var dir := Vector3(0.6, 0, -0.8).normalized()
	if "system" in own:
		own.system = int(sy.id)
	g.set_meta("view_sys", int(sy.id))
	var start: Vector3 = sy.offset + dir * R * float(OS.get_environment("EDGE_START") if OS.has_environment("EDGE_START") else "1.15")
	own.global_position = start
	own.velocity = Vector3.ZERO
	own.look_at(start + dir * 1000.0, Vector3.UP)
	_cam.current = false
	Clarity.shot_cam = null
	for n in get_tree().get_nodes_in_group("hud"):
		if n is CanvasItem:
			n.visible = true
	await get_tree().create_timer(1.0).timeout
	_key(KEY_W, true)
	await get_tree().create_timer(0.5).timeout
	_key(Keybinds.key("cruise"), true)
	var ph = g.phenomena
	var t0: float = ph.clock()
	var nt := 0.0
	# EDGE_SHOT=prefix saves stills as the ship passes these radii (clarity).
	var shot_pre := OS.get_environment("EDGE_SHOT")
	var shot_at := [1.25, 1.35, 1.6, 1.75]
	var shot_t := -1.0
	while ph.clock() - t0 < secs and is_instance_valid(own):
		if shot_pre != "" and not shot_at.is_empty():
			var kk: float = (own.global_position - sy.offset).length() / R
			if kk >= float(shot_at[0]) and shot_t < 0.0:
				shot_t = 0.0
			if shot_t >= 0.0:
				shot_t += 1.0
				if shot_t > 8.0:
					var img := get_viewport().get_texture().get_image()
					img.save_png("%s_edge%.2f.png" % [shot_pre, float(shot_at[0])])
					print("SCALE EDGE still %.2f at %.2f" % [float(shot_at[0]), kk])
					shot_at.pop_front()
					shot_t = -1.0
		if ph.clock() - t0 > nt:
			nt += 2.0
			var k: float = (own.global_position - sy.offset).length() / R
			print("SCALE EDGE t %.0f speed %.0f m/s mult %.0f at %.2f radii cruise %s note '%s'" % [ph.clock() - t0, own.velocity.length(), g.cruise_mult(own) if own.cruise else 0.0, k, str(own.cruise), own.jump_note])
		await get_tree().process_frame
	_key(Keybinds.key("cruise"), false)
	_key(KEY_W, false)


## The asteroid belt's own world label (clarity, belt words): looks at the
## spot the label hangs on (galaxy.gd: x = f.mid, y = width * 0.15) from
## outside the band, so the words can be checked in a still.
func _belt_label_shot(galaxy) -> void:
	for sy in galaxy.data.systems:
		for f in sy.features:
			if f.kind != "belt":
				continue
			galaxy.set_meta("view_sys", int(sy.id))
			var w: float = float(f.width)
			var spot: Vector3 = sy.offset + Vector3(float(f.mid), w * 0.15, 0.0)
			print("SCALE BELT LABEL system %s (%s) mid %d m width %d m shattered %s" % [sy.name, sy.type, int(f.mid), int(w), str(f.has("arcs") or f.has("shards"))])
			_cam = Camera3D.new()
			_cam.far = Space.FAR
			_cam.near = 0.5
			_cam.fov = 70.0
			arena.add_child(_cam)
			_cam.current = true
			Clarity.shot_cam = _cam
			for n in get_tree().get_nodes_in_group("hud"):
				if n is CanvasItem:
					n.visible = false
			await _shot("belt_label", spot + Vector3(w * 1.2, w * 0.5, w * 0.9), spot, [], 60)
			return
	print("SCALE BELT LABEL none in this galaxy")


## 4. Dominant region (G 2026-12-18): the system from above, a fight inside the
## lane (then with shots in the air), and leaving the region at its edge.
func _lane_shots(a: Node, b: Node, sy: Dictionary, c: Vector3, with_map := true) -> void:
	if not sy.has("lane"):
		return
	var R: float = GalaxyGen.radius_of(sy)
	print("SCALE SHOTS lane: %s %s, cover %.0f%% of the play disc" % [str(sy.lane.kind), str(sy.lane.get("shape", "")), 100.0 * float(sy.lane.cover)])
	_cam.far = maxf(_cam.far, R * 4.0)
	if with_map:
		await _shot("map", c + Vector3(0, R * 0.95, R * 0.75), c, [], 40)
	var lc: Array = sy.features.filter(func(f): return f.get("region", "") == "lane")
	var mid_c: Dictionary = lc[lc.size() / 2]
	var p4: Vector3 = sy.offset + (mid_c.pos as Vector3)
	var t4: Vector3 = (mid_c.pos as Vector3).normalized().cross(Vector3.UP)
	await _shot("lane_fight", p4 - t4 * 140.0 + Vector3(0, 35, 0), p4 + t4 * 400.0, [[a, p4, p4 + t4 * 400.0], [b, p4 + t4 * 400.0, p4]], 40)
	# The same fight with shots in the air and hits landing (vision: inside a
	# region shots, hits and target marks must stay the clearest things).
	var keep4 := [[a, p4, p4 + t4 * 400.0], [b, p4 + t4 * 400.0, p4]]
	# side on, both ships and the shots between them in view
	var side4: Vector3 = p4 + t4 * 200.0 + (mid_c.pos as Vector3).normalized() * -230.0 + Vector3(0, 90, 0)
	for k in 90:
		for e in keep4:
			_hold(e[0], e[1], e[2])
		_cam.global_position = side4
		_cam.look_at(p4 + t4 * 200.0, Vector3.UP)
		for pair in [[a, b], [b, a]]:
			var sh = pair[0]
			var tgt = pair[1]
			if sh == null or tgt == null or not is_instance_valid(sh) or not is_instance_valid(tgt):
				continue
			var dir: Vector3 = (tgt.global_position - sh.global_position).normalized()
			var wn: String = "laser" if k % 12 < 9 else "cannon"
			if k % 3 == 0:
				var wd: Dictionary = Defs.WEAPONS[wn]
				var jit := Vector3(randf_range(-6, 6), randf_range(-3, 3), randf_range(-6, 6))
				arena.fire(sh, wn, sh.global_position + dir * 14.0 + jit * 0.3, dir * Clarity.speed(wd) + jit * 0.2)
		await get_tree().process_frame
	await _shot("lane_fire", side4, p4 + t4 * 200.0, keep4, 2)
	# Leaving at the edge: walk out from the cloud's middle (away from the star)
	# until the region thins to its edge; camera behind a ship flying out.
	var dout: Vector3 = (mid_c.pos as Vector3).normalized()   # outward, star behind
	var pe: Vector3 = p4
	for i in 400:
		var q: Vector3 = pe + dout * 200.0
		var dep := 0.0
		for f in lc:
			dep = maxf(dep, CloudShape.depth(f, q - sy.offset - (f.pos as Vector3)))
		pe = q
		if dep < 0.12:
			break
	# camera just inside (the region thinning round it), ship heading out
	var cam_e: Vector3 = pe - dout * 120.0 + Vector3(0, 40, 0)
	await _shot("lane_edge", cam_e, pe + dout * 900.0, [[a, pe + dout * 120.0, pe + dout * 600.0], [b, pe + dout * 420.0, pe]], 70)
	# Just out, looking back: the region's edge as a wall behind the ship.
	var po: Vector3 = pe
	for i in 400:
		var dep2 := 0.0
		for f in lc:
			dep2 = maxf(dep2, CloudShape.depth(f, po - sy.offset - (f.pos as Vector3)))
		if dep2 <= 0.0:
			break
		po += dout * 100.0
	po += dout * 300.0   # really out: past the measured rim
	var back: Vector3 = (-dout + t4 * 0.7).normalized()
	await _shot("lane_edge_out", po - back * 200.0 + Vector3(0, 50, 0), po + back * 1500.0, [[a, po + back * 120.0, po + dout * 600.0], [b, po + back * 380.0, po]], 70)
