extends Node
## Dev: does a cool thing change a trip? (--cool-bench, vision 23 Dec)
## Flies one preset gate to gate with the pilot's own controls, through the
## system that holds a cosmic string: once along the string, or with
## --cool-way by the clear way every pilot is shown.
## godot --headless --fixed-fps 60 --path . -- --offline --galaxy --spectate \
##   --pirates=0 --no-bot-teams --system-types=,rogue --cool-kind=cosmic_string \
##   --cool-bench [--cool-way] [--cool-ship=Dart] [--cool-no-sling]
## Prints "COOL DONE ..." with the time.

const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")
const BodyWarn := preload("res://scripts/clarity/body_warn.gd")

var rules: Node


func _ready() -> void:
	await get_tree().create_timer(6.0).timeout
	var args := OS.get_cmdline_user_args()
	var g: Node = rules.galaxy
	for s in g.data.systems:
		for f in s.features:
			if "--cool-kind=torn" in args and f.get("torn", false):
				var c: Vector3 = f.shards[0][0]
				await _views(g, s, func(): return [[c + c.normalized() * 26000.0 + Vector3.UP * 5000.0, c], [c * 0.6 + c.cross(Vector3.UP).normalized() * 18000.0, c]])
				get_tree().quit(0)
				return
			if "--cool-kind=ring" in args and f.has("arm") and f.arm.has("ring"):
				var gate: Vector3 = s.jumps.values()[0]
				var hole: Vector4 = f.arm.holes[0]
				var inward := -Vector3(hole.x, 0, hole.y).normalized()
				await _views(g, s, func(): return [[gate * 0.97, gate * 0.5], [Vector3(hole.x, 0, hole.y) - inward * float(f.arm.ring) * 0.25, Vector3.ZERO]])
				get_tree().quit(0)
				return
			if "--cool-kind=soot" in args and f.kind == "soot":
				# From outside, at its edge, deep in it, and the map.
				var sc: Vector3 = f.pos
				var so := (sc.cross(Vector3.UP)).normalized()
				await _views(g, s, func(): return [[sc + so * float(f.radius) * 1.7 + Vector3.UP * 3000.0, sc], [sc + so * float(f.radius) * 0.95, sc], [sc, sc + so * 5000.0]])
				return
			if "--cool-kind=mag_field" in args and f.kind == "mag_field":
				# From the gate, just before its edge, and inside.
				var mr := float(f.radius)
				var mg: Vector3 = s.jumps.values()[0]
				var md := (mg * Vector3(1, 0, 1)).normalized()
				await _views(g, s, func(): return [[mg - md * 4000.0 + Vector3.UP * 1500.0, Vector3.ZERO], [md * (mr + 3500.0), Vector3.ZERO], [md * mr * 0.7, md.cross(Vector3.UP) * mr]])
				return
			if "--cool-kind=boson" in args and f.kind == "boson_cloud":
				# From each gate, beside a lump, in it, and after a collapse.
				var bo := (f.pos as Vector3).cross(Vector3.UP).normalized()
				await _views(g, s, func(): return _from_gates(s, Vector3.ZERO) + [[(f.pos as Vector3) + bo * float(f.radius) * 1.8, f.pos], [f.pos, Vector3.ZERO],
					[(s.jumps.values()[0] as Vector3) * 0.985, Vector3.ZERO, 0.0, func(): g.phenomena._empty_halo(int(s.id), g.phenomena.clock() - 10.0)]])
				return
			if "--cool-kind=thrown" in args and f.get("thrown", false):
				# From each gate, then a ring on its way: far off, close, in its way
				# with the line, and from high above.
				var tg0: Vector3 = s.jumps.values()[0]
				var tR := Gen.radius_of(s)
				var throw := func(share: float, spot: Vector3):
					return func(): s["thrown"] = [_clear_throw(s, g.phenomena.clock() - RockRing.CROSS * share, spot)]
				var side := tg0.rotated(Vector3.UP, 0.5) * 0.45
				await _views(g, s, func(): return _from_gates(s, Vector3.ZERO) + [[tg0 * 0.985, Vector3.ZERO, 500.0, throw.call(0.3, tg0)], [side, Vector3.ZERO, 500.0, throw.call(0.33, side)],
					[tg0 * 0.8 + Vector3.UP * tR * 0.17, Vector3.ZERO, 500.0, throw.call(0.55, tg0)]])
				return
			if "--cool-kind=merger" in args and f.get("arm", {}).has("band"):
				# From each gate, in the lane between ring and streams at three
				# times, and the ring torn open after the burst.
				var mt := float(f.arm.burst_at)
				var mb := WindArm.rim(f.arm)
				var ml := Vector3(cos(2.0), 0, sin(2.0)) * (float(mb[0]) - float(mb[1]) * 1.25)
				var g0: Vector3 = s.jumps.values()[0]
				await _views(g, s, func(): return _from_gates(s, Vector3.ZERO) + [[ml, Vector3.ZERO], [g0 * 0.9 + Vector3.UP * Gen.radius_of(s) * 0.14, Vector3.ZERO],
					[g0 * 0.9 + Vector3.UP * Gen.radius_of(s) * 0.14, Vector3.ZERO, mt - 20.0], [g0 * 0.9 + Vector3.UP * Gen.radius_of(s) * 0.14, Vector3.ZERO, mt + 15.0], [g0 * 0.985, Vector3.ZERO, mt + 15.0]])
				return
			if "--cool-kind=tail" in args and f.get("arm", {}).has("gas"):
				# From the gate, from high above, and inside it.
				var tg: Vector3 = s.jumps.values()[0]
				var tr := float(f.radius)
				var ti := Vector3.ZERO
				for k in 400:
					ti = Vector3(cos(k * 0.1), 0, sin(k * 0.1)) * tr * (0.3 + 0.5 * k / 400.0)
					if WindArm.at(f.arm, ti, WindArm.clock) >= 1.0:
						break
				await _views(g, s, func(): return [[tg * 0.97, Vector3.ZERO], [tg * 0.8 + Vector3.UP * tr * 0.17, Vector3.ZERO], [ti, ti.cross(Vector3.UP)]])
				return
			if "--cool-kind=echo" in args and f.get("echo", false):
				await _echo(g, s)
				return
			if "--cool-kind=jet_lobes" in args and f.kind == "jet_lobe":
				var jg: Vector3 = s.jumps.values()[0]
				await _views(g, s, func(): return [[jg * 0.98, Vector3.ZERO], [jg * 0.5 + jg.cross(Vector3.UP).normalized() * jg.length() * 0.6 + Vector3.UP * jg.length() * 0.12, Vector3.ZERO], [jg * 0.5, Vector3.ZERO]])
				return
			if "--cool-kind=lobes" in args and f.get("lobe", false):
				var lg: Vector3 = s.jumps.values()[0]
				var lm := (lg + (s.jumps.values()[1] as Vector3)) * 0.5
				var lc := lm.lerp(lg, 0.5)
				await _views(g, s, func(): return [[lg * 0.98, Vector3.ZERO], [lm + (lg - lm).cross(Vector3.UP).normalized() * lg.length() * 0.75 + Vector3.UP * lg.length() * 0.12, lm], [lc, lg]])
				return
			if "--cool-kind=void" in args and VoidSight.here(s):
				await _void(g, s)
				return
			if "--cool-kind=dark_knot" in args and f.kind == "dark_knot":
				await _lens(g, s, f)
				return
			if "--cool-kind=charged_belt" in args and f.kind == "charged_belt":
				await _charged(g, s, f)
				return
	for s in g.data.systems:
		# Uncut clips for the flash check, with --write-movie X.avi --fixed-fps 30:
		# the pulsar's beam over you, the ring of light over you, and from the gate.
		var one: Vector3 = s.jumps.values()[0]
		if "--cool-kind=beam_clip" in args and s.type == "pulsar":
			var at := one.normalized() * Gen.radius_of(s) * 0.5
			await _clip(g, s, at, Vector3.ZERO, Phenomena.PULSAR_PERIOD * (10.0 + atan2(at.z, at.x) / TAU) - 8.0, 30.0)
			return
		if "--cool-kind=danger_clip" in args and s.homes.is_empty() and s.type in ["pulsar", "magnetar", "cepheid", "microquasar", "lbv"]:
			await _danger(g, s)
			return
		if "--cool-kind=dust_clip" in args and s.homes.is_empty():
			for f in s.features:
				if Phenomena.grit_cloud(s, f) and f.has("radius") and not f.has("orbit"):
					await _dust(g, s, f)
					return
		if "--cool-kind=throw_clip" in args and RockRing.here(s):
			# A ring is thrown 3 s in and passes me about 15 s later.
			var tc: Vector3 = (s.jumps.values()[0] as Vector3).rotated(Vector3.UP, 0.5) * 0.4
			s["thrown"] = [_clear_throw(s, 503.0, tc)]
			await _clip(g, s, tc, Vector3.ZERO, 500.0, 24.0)
			return
		if "--cool-kind=merge_clip" in args and s.has("merge_at"):
			# The last turns and the burst, from halfway in: 4 s before it to 8 s after.
			# From far out, where a Vanguard lives through it: no death, no cut in the film.
			var mc: Vector3 = (s.jumps.values()[0] as Vector3) * 0.8
			await _clip(g, s, mc, Vector3.ZERO, float(s.merge_at) - 4.0, 12.0)
			return
		if "--cool-kind=gates" in args and s.homes.is_empty():   # any type, as you arrive (with --cool-cost: what a picture of it costs)
			await _views(g, s, func(): return _from_gates(s, Vector3.ZERO))
			return
		if "--cool-kind=kept" in args and int(s.id) in g.data.get("cool", []) and s.homes.is_empty():
			await _kept(g, s)
			return
		if "--cool-kind=quake_clip" in args and s.type == "magnetar":
			for a in [16.0, 26.0]:   # seen from outside, twice
				get_tree().create_timer(a).timeout.connect(func(): g.phenomena._quake(s))
			await _clip(g, s, one.normalized() * Gen.radius_of(s) * (0.8 if not "--cool-in" in args else 0.4), Vector3.ZERO, 100.0, 24.0)
			return
		if "--cool-kind=site" in args and s.homes.is_empty() and not LandingSites.all(s).is_empty():   # with --landing-sites
			# From cruise height, on the way down, and an enemy post from a raider's seat.
			var si: Dictionary = LandingSites.all(s)[0]
			var up: Vector3 = si.up
			var side := up.cross(Vector3(0.3, 0.2, 1.0)).normalized()
			var post := func():
				var p: Node = rules.arena.economy.posts.raise(1, s.offset + si.pos + up * (PostGround.HALF + PostGround.PAD_H), 0.0, int(s.id), {"pos": s.offset + si.pos, "up": up})
				p.global_basis = PostGround.stand(Vector3.ZERO, up).basis
				rules.arena.economy.posts.finish(p)
			var t0: float = rules.arena._time
			await _views(g, s, func(): return [[si.pos + up * 9000.0 + side * 3000.0, si.pos], [si.pos + up * 1500.0 + side * 900.0, si.pos], [si.pos + up * 500.0 + side * 900.0, si.pos + up * 390.0, t0, post],
				[(s.jumps.values()[0] as Vector3) * 0.9, si.pos]])   # and the map from far off
			return
		if "--cool-kind=strange_wind" in args and Gen.strange_wind(s) > 0.0:
			g.phenomena.bench_no_wind = true   # my ship has no shields
			await _views(g, s, func(): return [[one * 0.98, Vector3.ZERO], [one.normalized() * Gen.strange_wind(s) * 1.08, Vector3.ZERO], [one.normalized() * Gen.strange_wind(s) * 0.7, Vector3.ZERO]])
			return
		if "--cool-kind=echo_clip" in args and LightEcho.here(s):
			var hid := one.normalized() * Gen.radius_of(s) * 0.62
			await _clip(g, s, hid, Vector3.ZERO, Phenomena.PULSE_PERIOD * 2.25 + hid.length() / Gen.radius_of(s) * LightEcho.CROSS - 10.0, 24.0)
			return
		if "--cool-kind=echo_far_clip" in args and LightEcho.here(s):
			await _clip(g, s, one * 0.98, Vector3.ZERO, Phenomena.PULSE_PERIOD * 2.25 + 12.0, 60.0)
			return
	for s in g.data.systems:
		if "--cool-kind=beam" in args and s.type == "pulsar":
			# The fan from the gate, ahead of you, behind you, from above.
			var bg: Vector3 = s.jumps.values()[0]
			var br: float = Gen.radius_of(s)
			var away := func(da: float, k: float) -> Vector3:
				var a := TAU * fmod(g.phenomena.clock() / Phenomena.PULSAR_PERIOD, 1.0) + da
				return Vector3(cos(a), 0, sin(a)) * br * k
			await _views(g, s, func(): return [[bg * 0.97, Vector3.ZERO], [away.call(0.5, 0.7), away.call(0.0, 0.7)], [away.call(1.2, 0.8) + Vector3.UP * br * 0.1, away.call(0.0, 0.5)]])
			return
	for s in g.data.systems:
		for f in s.features:
			if f.kind == "cosmic_string" and f.get("gates", []).size() == 2:
				await _string(g, s, f, args)
				return
			if f.kind == "wandering_bh" and f.has("between"):
				await _string(g, s, f, args)
				return
			if f.kind == "rogue_planet" and f.has("gates"):
				await _rogue(g, s, f)
				return
	for s in g.data.systems:
		for i in s.features.size():
			if s.homes.is_empty() and s.features[i].kind == "antimatter" and "--cool-kind=antimatter" in args:
				await _trap(g, s, i)
				return
	for s in g.data.systems:
		for f in s.features:
			if s.homes.is_empty() and f.kind == "dyson_plates" and Gen._cool_usable(f):
				await _plate(g, s, f)
				return
	for s in g.data.systems:
		for f in s.features:
			if s.homes.is_empty() and f.kind == "comet":
				await _comet(g, s, f)
				return
	for s in g.data.systems:
		print("COOL ", s.type, " homes ", s.homes.size(), " gates ", s.jumps.size(), " ", s.features.filter(func(f): return f.kind == "cosmic_string"))
	print("COOL no string from gate to gate")
	get_tree().quit(1)


## Pictures (--cool-shots=PREFIX): my own ship at each [place, what it looks at,
## and, if it matters, the clock].
## When a ring was thrown so that `spot` lies in no gap of it.
func _clear_throw(s: Dictionary, t0: float, spot: Vector3) -> float:
	while RockRing.misses(s, t0, spot * Vector3(1, 0, 1), t0):
		t0 -= 0.1
	return t0


## What a player sees who has just come through each gate, turned to `at`.
func _from_gates(sy: Dictionary, at: Vector3) -> Array:
	return sy.jumps.values().map(func(j): return [(j as Vector3) * 0.985 + Vector3.UP * 200.0, at])


func _views(g: Node, sy: Dictionary, spots: Callable) -> bool:
	var to := ""
	var settle := 700
	for x in OS.get_cmdline_user_args():
		if x.begins_with("--cool-shots="):
			to = x.trim_prefix("--cool-shots=")
		if x.begins_with("--cool-settle="):   # a quick look: fewer frames before the first picture
			settle = int(x.trim_prefix("--cool-settle="))
	if to == "":
		return false
	var s: Node = rules.arena.ships.get(rules.arena.crew.get(multiplayer.get_unique_id(), {}).get("ship", 0))
	var hidden: Array = []
	for k in (spots.call() as Array).size():
		var one: Array = spots.call()[k]
		if one.size() > 3:
			one[3].call()   # what changes before this picture
		g.place(s, sy.id, sy.offset + (one[0] as Vector3))
		for i in (settle if k == 0 else (400 if one.size() > 3 else 50)):   # the camera settles, the arrival's notices are gone
			one = spots.call()[k]
			if one.size() > 2:
				rules.arena._time = one[2]   # the moment to show, held
			s.look_at(sy.offset + (one[1] as Vector3), Vector3.UP)
			rules.arena.get_node("Controller").dev_input = {"pilot": 1, "lock": false, "heading": ((one[1] as Vector3) - (one[0] as Vector3)).normalized(), "move": Vector3.ZERO, "volley": 0, "cruise": false}
			await get_tree().physics_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_jpg("%s%d.jpg" % [to, k], 0.92)
		for c in get_tree().root.find_children("*", "CanvasLayer", true, false):   # and without the display
			if c.visible and not c.find_children("*", "SubViewportContainer", true, false).is_empty():
				continue
			if c.visible:
				c.visible = false
				hidden.append(c)
		var t0 := Time.get_ticks_usec()
		for i in 8:
			await RenderingServer.frame_post_draw
		print("COOL view %d: %.0f ms a frame on %s" % [k, (Time.get_ticks_usec() - t0) / 8000.0, RenderingServer.get_video_adapter_name()])
		get_viewport().get_texture().get_image().save_jpg("%s%d_bare.jpg" % [to, k], 0.92)
		if "--cool-cost" in OS.get_cmdline_user_args():
			await _cost(k)
		for c in hidden:
			c.visible = true
		hidden.clear()
	# And the system map, as if your team had been everywhere in it.
	g.known[0][int(sy.id)] = 1
	rules._hud.shot_sys = int(sy.id)
	rules._hud.map_mode = 1
	for i in 12:
		await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_jpg("%s_map.jpg" % to, 0.92)
	get_tree().quit(0)
	return true


## Does the promised thing keep its name in the view, from every gate it may be
## seen from, until one of the team has been there? And never a fourth name.
func _kept(g: Node, sy: Dictionary) -> void:
	var s: Node = rules.arena.ships.get(rules.arena.crew.get(multiplayer.get_unique_id(), {}).get("ship", 0))
	g.place(s, sy.id, sy.offset + (sy.jumps.values()[0] as Vector3) * 0.985)
	for i in 60:
		await get_tree().physics_frame
	var names: Array = get_tree().root.find_children("*", "Label3D", true, false).filter(func(l): return l.has_meta("cool") and int(l.get_meta("cool")[0]) == int(sy.id))
	if names.is_empty():
		print("COOL KEPT FAILED %s: the promised thing (%s) has no name" % [sy.type, sy.get("cool", "")])
		get_tree().quit(1)
		return
	var l: Label3D = names[0]
	var look := func(from: Vector3) -> bool:
		g.place(s, sy.id, from)
		for i in 90:
			var to: Vector3 = l.global_position
			s.velocity = Vector3.ZERO
			s.global_position = from
			s.look_at(to, Vector3.UP)
			rules.arena.get_node("Controller").dev_input = {"pilot": 1, "lock": false, "heading": (to - from).normalized(), "move": Vector3.ZERO, "volley": 0, "cruise": false}
			await get_tree().physics_frame
		await RenderingServer.frame_post_draw
		return g._flat_labels.any(func(q): return str(q[0]) == l.text)   # (what stands in the view is drawn flat)
	var seen: Array = []
	for j in sy.jumps.values():
		seen.append(await look.call(sy.offset + (j as Vector3) * 0.985 + Vector3.UP * 200.0))
	var most := 0
	for q in g._flat_labels:
		most += int(" · " in str(q[0]) and not str(q[0]).begins_with("JUMP"))
	var before: bool = g._cool_met(l)
	var mate: Node = rules.arena.ships[rules.arena.spawn_ship_at(s.team, "Dart", {}, l.global_position, 0.0, int(sy.id))]
	g.place(mate, sy.id, l.global_position + Vector3(0, 0, 3000))
	for i in 10:
		await get_tree().physics_frame
	var after: bool = g._cool_met(l)
	var ok: bool = seen.any(func(x): return x) and not before and after
	print("COOL KEPT %s %s seed %d: '%s' named from the gates %s; met before a visit %s, after a teammate came %s; %d names with a line in view" % ["PASS" if ok else "FAILED", sy.type, int(g.data.seed), l.text.get_slice(" · ", 0), seen, before, after, most])
	get_tree().quit(0 if ok else 1)


## What the gas, the halo and the thrown rock cost: turn by turn with and
## without them, so other work on the machine weighs on both alike.
func _cost(k: int) -> void:
	var art: Array = get_tree().root.find_children("*", "GeometryInstance3D", true, false).filter(func(m):
		var mat = m.material_override
		return m.visible and mat is ShaderMaterial and mat.shader and mat.shader.resource_path.get_file().get_basename() in ["wind_arm", "rock_ring_rock", "rock_ring_dust"] + (["cloud_volume"] if "--cool-kind=boson" in OS.get_cmdline_user_args() or "--cool-kind=gates" in OS.get_cmdline_user_args() else []))
	var lay: Array = art.map(func(m): return m.layers)
	var took := {true: [], false: []}
	for turn in 9:
		for on: bool in took:
			for i in art.size():   # (their own code sets visible anew every frame)
				art[i].layers = lay[i] if on else 0
			await RenderingServer.frame_post_draw
			var t := Time.get_ticks_usec()
			for i in 2:
				await RenderingServer.frame_post_draw
			took[on].append((Time.get_ticks_usec() - t) / 2000.0)
	for i in art.size():
		art[i].layers = lay[i]
	for on: bool in took:
		took[on].sort()
	print("COOL cost view %d: %d pieces, %.0f ms with, %.0f ms without" % [k, art.size(), took[true][4], took[false][4]])


## A ship with empty batteries 800 m off the plate: how fast does it fill?
func _plate(g: Node, sy: Dictionary, f: Dictionary) -> void:
	var arena: Node = rules.arena
	var pl: Dictionary = f.plates.filter(func(p): return p.get("live", false))[0]
	if await _views(g, sy, func():
		var n: Vector3 = (pl.pos as Vector3).normalized()
		var q := n.cross(Vector3.UP)
		return [[pl.pos + (n + q * 0.8) * float(pl.size) * 4.0, pl.pos], [pl.pos + (n + q * 0.7).normalized() * (float(pl.size) * 0.5 + 900.0), pl.pos]]):
		return
	var at: Vector3 = pl.pos + (pl.pos as Vector3).normalized() * (float(pl.size) * 0.5 + 800.0)
	var id: int = arena.spawn_ship_at(0, "Vanguard", {}, sy.offset + at, 0.0, int(sy.id))
	for k in 3:
		await get_tree().physics_frame
	var a: Node = arena.ships[id]
	g.place(a, sy.id, sy.offset + at)
	for i in a.store.size():
		a.store[i] = 0.0
	print("COOL plate %.1f km wide, %s, %s, %.0f km from the centre, gates %s km off" % [float(pl.size) / 1000.0, sy.name, sy.type, (pl.pos as Vector3).length() / 1000.0, sy.jumps.values().map(func(j): return roundi((pl.pos as Vector3).distance_to(j) / 1000.0))])
	for k in 6:
		print("COOL t %d  charged %.2f  %s" % [k * 5, Supply.charged(a), BodyWarn.plate_line(g, a, sy)])
		for i in 300:
			await get_tree().physics_frame
	var ok: bool = a.alive and Supply.charged(a) > 0.95
	print("COOL DONE plate %s" % ("ok" if ok else "FAILED"))
	get_tree().quit(0 if ok else 1)


## The cepheid's ring of light: from the gate as it passes the inner shell, from
## above as it passes the outer one, and inside the soot before and during it.
func _echo(g: Node, sy: Dictionary) -> void:
	var R := Gen.radius_of(sy)
	var gate: Vector3 = sy.jumps.values()[0]
	var hid: Vector3 = gate.normalized() * R * 0.62
	for k in 400:   # a place in the soot near the outer shell's middle
		var q := gate.normalized().rotated(Vector3.UP, 0.02 * (k % 20 - 10)) * R * (0.56 + 0.006 * (k / 20))
		if Phenomena.soot_in(sy, q, 0.0):
			hid = q
			break
	var due := hid.length() / R * LightEcho.CROSS
	var spots := [[gate * 0.98, Vector3.ZERO, 0.34 * LightEcho.CROSS], [gate * 0.7 + Vector3.UP * R * 0.35, Vector3.ZERO, 0.64 * LightEcho.CROSS], [hid, hid * 2.0, due - 14.0], [hid, hid * 2.0, due + 1.5]]
	for one in spots:
		one[2] += Phenomena.PULSE_PERIOD * 0.25   # the star is brightest a quarter into its beat
	await _views(g, sy, func(): return spots)


## My own ship stands at `at` and looks at `to` for `secs`, from this clock on.
func _clip(g: Node, sy: Dictionary, at: Vector3, to: Vector3, from: float, secs: float) -> void:
	var s: Node = rules.arena.ships.get(rules.arena.crew.get(multiplayer.get_unique_id(), {}).get("ship", 0))
	g.place(s, sy.id, sy.offset + at)
	for i in int((8.0 + secs) * 60.0):
		if i == 480:   # the arrival's notices are gone
			rules.arena._time = from
			print("COOL CLIP from movie frame %d" % Engine.get_frames_drawn())
		s.global_position = sy.offset + at
		s.velocity = Vector3.ZERO
		s.look_at(sy.offset + to, Vector3.UP)
		rules.arena.get_node("Controller").dev_input = {"pilot": 1, "lock": false, "heading": (to - at).normalized(), "move": Vector3.ZERO, "volley": 0, "cruise": false}
		await get_tree().physics_frame
	get_tree().quit(0)


## The starless void in pictures: two enemies cruise far off (24 and 60 km), one
## sits dark 900 m ahead; my own ship at rest, then the system map.
func _void(g: Node, sy: Dictionary) -> void:
	var R := Gen.radius_of(sy)
	var at := Vector3(R * 0.72, 0, 0)
	var foes: Array = []
	for one in [Vector3(R * 0.72 - 24000.0, 1500, -9000), Vector3(R * 0.72 - 60000.0, -2000, 14000), at + Vector3(-900, 60, 150)]:
		var id: int = rules.arena.spawn_ship_at(1, "Dart", {}, sy.offset + (one as Vector3), 0.0, int(sy.id))
		await get_tree().physics_frame
		g.place(rules.arena.ships[id], sy.id, sy.offset + (one as Vector3))
		foes.append([rules.arena.ships[id], one])
	get_tree().physics_frame.connect(func():
		for k in 2:   # they cross in front of you again and again
			var f: Node = foes[k][0]
			f.cruise_state = 2
			f.velocity = Vector3(60, 0, 900 if k == 0 else -1800)
			if absf((f.global_position - sy.offset - (foes[k][1] as Vector3)).z) > (2500.0 if k == 0 and (foes[k][1] as Vector3).distance_to(at) > 8000.0 and (foes[k][1] as Vector3).distance_to(at) < 20000.0 else 15000.0):
				f.global_position = sy.offset + (foes[k][1] as Vector3) - Vector3(0, 0, 9000 if k == 0 else -9000)
		foes[2][0].velocity = Vector3.ZERO)
	# The second view: at cruise yourself (the plate says so), one of them close by.
	var mine: Node = rules.arena.ships.get(rules.arena.crew.get(multiplayer.get_unique_id(), {}).get("ship", 0))
	var fast := [false]
	get_tree().process_frame.connect(func():
		if fast[0]:
			mine.cruise_state = 2
			mine.velocity = -mine.global_basis.z * 700.0
			foes[0][1] = mine.global_position - sy.offset + Vector3(-3500, 300, 0))
	await _views(g, sy, func():
		if mine.global_position.distance_to(sy.offset + at + Vector3(-9000, 0, 0)) < 1500.0:
			fast[0] = true
		return [[at, at + Vector3(-5000, 0, 0)], [at + Vector3(-9000, 0, 0), at + Vector3(-15000, 0, 0)]])


## The dark matter lens: a scout holds still in its middle, an enemy flies on the
## far side of the system. Who sees whom before, during and after.
func _lens(g: Node, sy: Dictionary, f: Dictionary) -> void:
	var at: Vector3 = f.pos
	var away := (-at).normalized()
	if await _views(g, sy, func(): return [[at + away.cross(Vector3.UP) * float(f.radius) * 3.5, at], [at - away * float(f.radius) * 2.2, at], [at, at + away * 9000.0]]):
		return
	var ids: Array = []
	for one in [[0, at + Vector3(400, 0, 300)], [1, away * Gen.radius_of(sy) * 0.75]]:
		var id: int = rules.arena.spawn_ship_at(one[0], "Dart", {}, sy.offset + (one[1] as Vector3), 0.0, int(sy.id))
		await get_tree().physics_frame
		g.place(rules.arena.ships[id], sy.id, sy.offset + (one[1] as Vector3))
		ids.append(id)
	var a: Node = rules.arena.ships[ids[0]]
	var b: Node = rules.arena.ships[ids[1]]
	print("COOL lens in %s (%s), %.0f km from the centre, enemy %.0f km off, gates %s km off" % [sy.name, sy.type, at.length() / 1000.0, a.global_position.distance_to(b.global_position) / 1000.0, sy.jumps.values().map(func(j): return roundi(at.distance_to(j) / 1000.0))])
	var saw: Array = []
	for k in 12:
		for i in 60:
			await get_tree().physics_frame
		if k == 8:
			g.place(a, sy.id, sy.offset + at + away * float(f.radius) * 1.5)
		saw.append([ids[1] in g.contacts.get(0, []), ids[0] in g.contacts.get(1, [])])
		print("COOL t %d  I see it %s, it sees me %s, %.0f m from the middle at %.0f m/s  %s" % [k + 1, saw[k][0], saw[k][1], a.global_position.distance_to(sy.offset + at), a.velocity.length(), BodyWarn.plate_line(g, a, sy)])
	var ok: bool = not saw[1][0] and saw[1][1] and saw[7] == [true, true] and saw[11] == [false, false]
	print("COOL DONE lens %s" % ("ok" if ok else "FAILED"))
	get_tree().quit(0 if ok else 1)


## Two ships with empty batteries and full shields, one in the charged belt and
## one outside it: 45 s of quiet, then a shot, which stops the belt's filling
## for ten seconds. What the belt gives is the difference.
func _charged(g: Node, sy: Dictionary, f: Dictionary) -> void:
	var mid := (float(f.inner) + float(f.radius)) * 0.5
	var half := (float(f.radius) - float(f.inner)) * 0.5
	if await _views(g, sy, func(): return [[Vector3(mid * 1.7, half * 0.25, mid * 0.4), Vector3(mid * 0.2, 0, 0)], [Vector3(mid, 0, 0), Vector3(mid * 0.7, 0, mid * 0.7)], [Vector3(mid + half * 1.3, 0, 0), Vector3(mid, 0, mid * 0.5)]]):
		return
	var who := "Vanguard"
	for x in OS.get_cmdline_user_args():
		if x.begins_with("--cool-ship="):
			who = x.trim_prefix("--cool-ship=")
	var two: Array = []
	for at in [Vector3(mid, 0, 0), Vector3(mid + half * 1.2, 0, 0)]:
		var a: Node = rules.arena.ships[rules.arena.spawn_ship_at(8, who, {}, sy.offset + at, 0.0, int(sy.id))]
		for k in 3:
			await get_tree().physics_frame
		g.place(a, sy.id, sy.offset + at)
		two.append(a)
	for i in 120:   # generators up (pirates have a crew without a player)
		await get_tree().physics_frame
	for a in two:
		for i in a.store.size():
			a.store[i] = 0.0
	print("COOL charged belt %.0f to %.0f km of %.0f, %.1f km high at most, star %.1f km" % [float(f.inner) / 1000.0, float(f.radius) / 1000.0, Gen.radius_of(sy) / 1000.0, half * CloudShape.BELT_FLAT / 500.0, float(Gen.star_of(sy).r) / 1000.0])
	var more: Array = []
	for k in 13:
		var c0 := Supply.charged(two[0])
		more.append(c0 - Supply.charged(two[1]))
		print("COOL t %d  %s charged %.2f, outside %.2f  shields %.0f of %.0f, outside %.0f  %s" % [k * 5, who, c0, c0 - more[k], two[0].shield_hp, two[0].shield_max, two[1].shield_hp, BodyWarn.charged_line(two[0])])
		if k == 5:
			for a in two:
				a.set_meta("last_fire", Defs.game_time())
		for i in 300:
			await get_tree().physics_frame
	var ok: bool = two[0].alive and more[5] > 0.1 and more[7] - more[5] < 0.03 and two[0].shield_max > 0.0 and two[0].shield_hp < two[1].shield_hp * 0.5
	print("COOL DONE charged %s" % ("ok" if ok else "FAILED"))
	get_tree().quit(0 if ok else 1)


## The antimatter trap: grabbed, towed at cruise, let go, emptied by hand
## (then a shot does nothing), and shot while full.
func _trap(g: Node, sy: Dictionary, i: int) -> void:
	var arena: Node = rules.arena
	var tr: Traps = g.phenomena.traps
	var k := Traps.key(sy.id, i)
	var at: Vector3 = tr.feature(k).pos
	if "--cool-beams" in OS.get_cmdline_user_args():
		await _beam_views(g, sy)
		return
	if "--cool-tow" in OS.get_cmdline_user_args():
		await _tow_views(g, sy, k)
		return
	if await _views(g, sy, func(): return [[at + Vector3(500, 120, 500), at], [at + Vector3(130, 20, 130), at]]):
		return
	var bad: Array = []
	var id: int = arena.spawn_ship_at(0, "Vanguard", {}, sy.offset + at + Vector3(0, 0, 250), 0.0, int(sy.id))
	for n in 3:
		await get_tree().physics_frame
	var a: Node = arena.ships[id]
	g.place(a, sy.id, sy.offset + at + Vector3(0, 0, 250))
	var part: int = a.types.find("tractor")
	var muzzle: Vector3 = a.global_transform * a.cell_pos(part)
	ShipSystems._tractor_grab(a, part, (tr.world(k) - muzzle).normalized(), Defs.WEAPONS.tractor, arena)
	if a.tractor_on != "trap:" + k:
		bad.append("not grabbed (%s)" % a.tractor_on)
	var top := 0.0
	for n in 1500:
		a.set_meta("dev_helm", {"pilot": 1, "lock": false, "heading": Vector3(0, 0, 1), "move": Vector3(0, 0, -1), "volley": 0, "cruise": n > 300})
		await get_tree().physics_frame
		top = maxf(top, a.velocity.length())
		if n % 150 == 0:
			print("COOL  %4.1f s  %.0f m/s  gap %.0f  mult %.0f  %s" % [n / 60.0, a.velocity.length(), tr.world(k).distance_to(a.global_position), g.cruise_mult(a), a.jump_note])
	var gone: float = tr.feature(k).pos.distance_to(at)
	print("COOL trap towed %.1f km in 25 s, top speed %.0f m/s, %.0f m from the ship, holding '%s'" % [gone / 1000.0, top, tr.world(k).distance_to(a.global_position), a.tractor_on])
	if a.tractor_on == "" or gone < 1000.0:
		bad.append("not towed")
	a.tractor_on = ""
	for n in 900:
		a.set_meta("dev_helm", {"pilot": 1, "lock": false, "heading": Vector3(0, 0, 1), "move": Vector3.ZERO, "volley": 0, "cruise": false})
		await get_tree().physics_frame
	print("COOL trap let go: %.1f m/s after 15 s" % (tr.state[k].vel as Vector3).length())
	if (tr.state[k].vel as Vector3).length() > 1.0:
		bad.append("still drifts")
	g.place(a, sy.id, tr.world(k) + Vector3(0, 0, 250))
	var hp: float = rules._hp_sum(a)
	var c := {"item": {}}
	var secs := 0
	while tr.left(k) > 0 and secs < 60:
		tr.take(77, k, c, 1.0)
		if int(c.item.get("n", 0)) >= Items.per_hand("antimatter") * Defs.CARRY_LOADS:
			c.item = {}   # put away
		secs += 1
	print("COOL trap emptied by hand in %d s, body still there %s" % [secs, tr.there(k)])
	var body: Array = [tr.world(k), tr.feature(k).radius, "body", "antimatter", sy.id, {"feature": i}]
	g.phenomena.body_shot(body, body[0])
	if rules._hp_sum(a) < hp or secs != 20:
		bad.append("empty trap blew up, or %d s" % secs)
	tr.state[k].left = 1
	g.phenomena.body_shot(body, body[0])
	await get_tree().physics_frame
	print("COOL full trap shot: hull %.0f%%, there %s" % [100.0 * rules._hp_sum(a) / hp, tr.there(k)])
	if rules._hp_sum(a) >= hp or tr.there(k):
		bad.append("full trap did not blow up")
	print("COOL DONE trap %s" % ("ok" if bad.is_empty() else "FAILED " + ", ".join(bad)))
	get_tree().quit(0 if bad.is_empty() else 1)


## The Halberd's blade and the beam array in a system far from the galaxy's
## middle, on an enemy ship (--cool-beams --cool-shots=PREFIX): they were not drawn there.
func _beam_views(g: Node, sy: Dictionary) -> void:
	var arena: Node = rules.arena
	var to := ""
	for x in OS.get_cmdline_user_args():
		if x.begins_with("--cool-shots="):
			to = x.trim_prefix("--cool-shots=")
	var at: Vector3 = sy.offset + (sy.jumps.values()[0] as Vector3) * 0.9
	var n_ship := 0
	for w in [["Halberdier", "halberd"], ["Prism", "aperture"]]:
		var here := at + Vector3(0, 900.0 * n_ship, 0)
		n_ship += 1
		var id: int = arena.spawn_ship_at(0, w[0], {}, here, 0.0, int(sy.id))
		var foe_id: int = arena.spawn_ship_at(1, "Vanguard", {}, here + Vector3(0, 0, -160), PI * 0.5, int(sy.id))
		for n in 3:
			await get_tree().physics_frame
		var s: Node = arena.ships[id]
		var foe: Node = arena.ships[foe_id]
		arena.crew[multiplayer.get_unique_id()].ship = id
		foe.set_meta("bots_gone", true)
		var gun: int = s.types.find(w[1])
		for n in 90:
			g.place(s, sy.id, here)
			g.place(foe, sy.id, here + Vector3(0, 0, -160))
			s.look_at(foe.global_position, Vector3.UP)
			arena.get_node("Controller").dev_input = {"pilot": 1, "lock": false, "heading": Vector3(0, 0, -1), "move": Vector3.ZERO, "volley": 0, "cruise": false}
			await get_tree().physics_frame
		for k in foe.shield_arc_hp.size():
			foe.shield_arc_hp[k] = 0.0
			foe._arc_delay[k] = 99.0
		s.cooldown[gun] = 0.0
		ShipSystems.fire_special(s, gun, (foe.global_position - s.global_transform * s.cell_pos(gun)).normalized(), arena)
		for k in 5:
			for n in 3:
				await get_tree().physics_frame
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_jpg("%s%s%d.jpg" % [to, w[1], k], 0.92)
		print("COOL beam view %s, %.0f km from the galaxy's middle" % [w[0], s.global_position.length() / 1000.0])
		arena.ships[foe_id].global_position += Vector3(0, 9000, 0)
	get_tree().quit(0)


## Pictures of my own ship towing a trap (--cool-tow --cool-shots=PREFIX, needs a ship with a tractor beam).
func _tow_views(g: Node, sy: Dictionary, k: String) -> void:
	var arena: Node = rules.arena
	var tr: Traps = g.phenomena.traps
	var to := ""
	for x in OS.get_cmdline_user_args():
		if x.begins_with("--cool-shots="):
			to = x.trim_prefix("--cool-shots=")
	# the starter ship has no tractor beam: over into a bigger one
	var id: int = arena.spawn_ship_at(0, "Vanguard", {}, tr.world(k) + Vector3(0, 0, 250), 0.0, int(sy.id))
	for n in 3:
		await get_tree().physics_frame
	var s: Node = arena.ships[id]
	arena.crew[multiplayer.get_unique_id()].ship = id
	var part: int = s.types.find("tractor")
	g.place(s, sy.id, tr.world(k) + Vector3(0, 0, 250))
	s.look_at(tr.world(k), Vector3.UP)
	for n in 60:
		arena.get_node("Controller").dev_input = {"pilot": 1, "lock": false, "heading": Vector3(0, 0, -1), "move": Vector3.ZERO, "volley": 0, "cruise": false}
		if n == 30:
			var muzzle: Vector3 = s.global_transform * s.cell_pos(part)
			ShipSystems._tractor_grab(s, part, (tr.world(k) - muzzle).normalized(), Defs.WEAPONS.tractor, arena)
		await get_tree().physics_frame
	for n in 7:
		for i in 120:
			arena.get_node("Controller").dev_input = {"pilot": 1, "lock": false, "heading": Vector3(1, 0, 0), "move": Vector3(0, 0, -1) if n > 0 else Vector3.ZERO, "volley": 0, "cruise": false}
			await get_tree().physics_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_jpg("%s%d.jpg" % [to, n], 0.92)
		print("COOL tow view %d: holding '%s', %.0f m/s, trap %.0f m off" % [n, s.tractor_on, s.velocity.length(), tr.world(k).distance_to(s.global_position)])
	get_tree().quit(0)


## In the tail others lose you, beside it they see you.
func _comet(g: Node, sy: Dictionary, f: Dictionary) -> void:
	var arena: Node = rules.arena
	var c0 := Gen.feature_pos(f, g.phenomena.clock())
	print("COOL comet in %s: at %s km, tail %.0f km along %s, gates %s" % [sy.type, c0 / 1000.0, float(f.tail) / 1000.0, Gen.comet_back(f, c0), sy.jumps.values().map(func(j): return j / 1000.0)])
	if await _views(g, sy, func():
		var c := Gen.feature_pos(f, g.phenomena.clock())
		var b: Vector3 = Gen.comet_back(f, c)
		return _from_gates(sy, c + b * float(f.tail) * 0.4) + [[c + b * float(f.tail) * 0.3 + b.cross(Vector3.UP) * float(f.tail) * 0.7, c + b * float(f.tail) * 0.3], [c + b * float(f.tail) * 0.35, c]]):
		return
	var id: int = arena.spawn_ship_at(0, "Dart", {}, sy.offset, 0.0, int(sy.id))
	for k in 3:
		await get_tree().physics_frame
	var a: Node = arena.ships[id]
	var res: Array = []
	for side in [0.0, float(f.tail_w) * 3.0]:
		var fp := Gen.feature_pos(f, g.phenomena.clock())
		var back: Vector3 = Gen.comet_back(f, fp)
		g.place(a, sy.id, sy.offset + fp + back * float(f.tail) * 0.5 + back.cross(Vector3.UP).normalized() * side)
		res.append(g.phenomena.sight_limit(a.global_position, sy.id))
		print("COOL comet tail %.0f m long, %.0f m aside: seen within %.0f m  %s" % [float(f.tail), side, res[-1], BodyWarn.rogue_line(g, a, sy)])
	var ok: bool = res[0] == Phenomena.COMET_SIGHT and res[1] > res[0]
	print("COOL DONE comet %s" % ("ok" if ok else "FAILED"))
	get_tree().quit(0 if ok else 1)


## Two ships, hands off, for 60 s: one beside the rogue planet, one 9 km further
## out. Is the first carried, unhurt, and can the other see it?
func _rogue(g: Node, sy: Dictionary, f: Dictionary) -> void:
	var arena: Node = rules.arena
	var out: Vector3 = (f.motion.dir as Vector3).cross(Vector3.UP).normalized()
	if await _views(g, sy, func():
		var c := Gen.feature_pos(f, g.phenomena.clock())
		var r := float(f.radius)
		return [[c + out * r * 5.0, c], [c + out * r * 1.45 - (f.motion.dir as Vector3) * r * 0.6, c + out * r * 0.9 + (f.motion.dir as Vector3) * r * 2.0],
			[c + out * r * 1.4, c + Vector3.UP * r * 0.2], [c - out * r * 1.6 + Vector3.UP * r * 0.5, c]]):
		return
	var ships: Array = []
	for team in 2:
		var at: Vector3 = Gen.feature_pos(f, g.phenomena.clock()) + out * (float(f.radius) * 1.5 + 9000.0 * team)
		var id: int = arena.spawn_ship_at(team, "Dart", {}, sy.offset + at, 0.0, int(sy.id))
		for k in 3:
			await get_tree().physics_frame
		ships.append(arena.ships[id])
		g.place(ships[team], sy.id, sy.offset + at)
	var a: Node = ships[0]
	var hp: float = rules._hp_sum(a)
	var from: Vector3 = a.global_position
	var open := (a.global_position as Vector3).distance_to(ships[1].global_position)
	print("COOL rogue planet, radius %.1f km, %s, %s, %.0f m/s, gates %s, others see from %.0f m, base range %.0f" % [float(f.radius) / 1000.0, sy.name, sy.type, float(f.motion.speed), f.gates, open, g.sensor_range(ships[1])])
	for k in 6:
		for i in 600:
			await get_tree().physics_frame
		var rel: Vector3 = a.global_position - sy.offset - Gen.feature_pos(f, g.phenomena.clock())
		print("COOL t %d  %.2f radii off  carried %.0f m  seen %s (limit %.0f)  %s" % [(k + 1) * 10, rel.length() / float(f.radius), a.global_position.distance_to(from), a.ship_id in g.contacts.get(1, []), g.phenomena.sight_limit(a.global_position, sy.id), BodyWarn.rogue_line(g, a, sy)])
	var ok: bool = a.alive and a.global_position.distance_to(from) > float(f.motion.speed) * 50.0 and not a.ship_id in g.contacts.get(1, [])
	print("COOL DONE rogue %s, hull lost %.0f%%" % ["ok" if ok else "FAILED", 100.0 * (1.0 - rules._hp_sum(a) / hp)])
	get_tree().quit(0 if ok else 1)


func _string(g: Node, sy: Dictionary, f: Dictionary, args: PackedStringArray) -> void:
	var by_way := "--cool-way" in args
	var name := "Dart"
	for x in args:
		if x.begins_with("--cool-ship="):
			name = x.trim_prefix("--cool-ship=")
	var hole: bool = f.kind == "wandering_bh"
	var a := Vector3.ZERO
	var b := Vector3.ZERO
	var along := Vector3.ZERO
	var wps: Array = []
	if hole:
		for j in sy.jumps.values():
			if Vector2(j.x, j.z).distance_to(Vector2(f.between[0].x, f.between[0].z)) < 10.0:
				a = j
			if Vector2(j.x, j.z).distance_to(Vector2(f.between[1].x, f.between[1].z)) < 10.0:
				b = j
		# By the way, but close round the hole on the way's side.
		var near := INF
		var turn := Vector3.ZERO
		var pos: Vector3 = f.pos
		var from := a
		for w in GalaxyGen.clear_way(sy, a, b):
			var q := Geometry3D.get_closest_point_to_segment(pos, from, w)
			if q.distance_to(pos) < near:
				near = q.distance_to(pos)
				turn = q
			from = w
		var side: Vector3 = (turn - pos)
		side.y = 0.0
		var p: Vector3 = pos + side.normalized() * float(f.kill) * 2.6
		wps = GalaxyGen.clear_way(sy, a, p) + GalaxyGen.clear_way(sy, p, b)
		for i in wps.size():
			if (wps[i] as Vector3).distance_to(p) < 3000.0:
				wps[i] = p
	else:
		a = sy.jumps[f.gates[0]]
		b = sy.jumps[f.gates[1]]
		along = (f.b - f.a).normalized()
		wps = [f.a + along * 500.0 - Vector3(0, 400, 0), f.b - along * 100.0 - Vector3(0, 400, 0), b]
	if by_way:
		wps = GalaxyGen.clear_way(sy, a, b)
	var arena: Node = rules.arena
	var start: Vector3 = a + ((wps[0] as Vector3) - a).normalized() * 800.0
	# --cool-shots=PREFIX: my own ship, with a picture every 2 s (needs a screen, no --spectate).
	var shots := ""
	for x in args:
		if x.begins_with("--cool-shots="):
			shots = x.trim_prefix("--cool-shots=")
	var s: Node = null
	if shots == "":
		var id: int = arena.spawn_ship_at(0, name, {}, sy.offset + start, 0.0, int(sy.id))
		for k in 3:
			await get_tree().physics_frame
		s = arena.ships[id]
	else:
		s = arena.ships.get(arena.crew.get(multiplayer.get_unique_id(), {}).get("ship", 0))
	var next_shot := 0.0
	var n_shot := 0
	g.place(s, sy.id, sy.offset + start)
	s.look_at(sy.offset + (wps[0] as Vector3), Vector3.UP)
	var hp: float = rules._hp_sum(s)
	print("COOL %s %.0f km, %s %s, %s, gates %.0f km apart" % ["hole, horizon" if hole else "string", (float(f.kill) if hole else f.a.distance_to(f.b)) / 1000.0, sy.name, sy.type, "clear way" if by_way else "by it", a.distance_to(b) / 1000.0])
	var t := 0.0
	var on := 0.0
	var close := INF
	var slung := 1.0
	var log_at := 0.0
	var wi := 0
	while t < 900.0 and is_instance_valid(s) and s.alive:
		var loc: Vector3 = s.global_position - sy.offset
		var v: float = s.velocity.length()
		if hole and g.phenomena.sling(s)[1] > 0.0 and not "--cool-no-sling" in args:
			wi = wps.size() - 1   # slung, no cloud holds it: straight for the gate
		var to: Vector3 = (wps[wi] as Vector3) - loc
		if wi < wps.size() - 1 and (to.length() < clampf(v * 1.5, 1200.0, 5000.0) or (not by_way and not hole and wi == 1 and to.dot(along) < 0.0)):
			wi += 1
			continue
		if hole:
			close = minf(close, loc.distance_to(Gen.feature_pos(f, g.phenomena.clock())) / float(f.kill))
		if "--cool-no-sling" in args:   # the same trip without its gift, to compare
			s.remove_meta("sling")
		var riding: Dictionary = g.phenomena.riding(s)
		var head: Vector3 = riding.dir if not riding.is_empty() else to.normalized()
		var inp := {"pilot": 1, "lock": false, "heading": head, "move": Vector3(0, 0, -1), "volley": 0, "cruise": (-s.global_basis.z).dot(head) > 0.6 and not (wi == wps.size() - 1 and to.length() < v * 1.2)}   # lets go before the gate, as a pilot does
		if shots == "":
			s.set_meta("dev_helm", inp)
		else:
			arena.get_node("Controller").dev_input = inp
			if t >= next_shot:
				next_shot += 2.0
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_jpg("%s%02d.jpg" % [shots, n_shot], 0.9)
				n_shot += 1
		await get_tree().physics_frame
		var dt: float = get_physics_process_delta_time()
		t += dt
		on += dt if not riding.is_empty() else 0.0
		slung = maxf(slung, float(g.phenomena.sling(s)[0]))
		if t >= log_at:
			log_at += 10.0
			print("COOL t %4.0f  left %6.1f km  speed %6.0f  wp %d/%d  %s  y %.0f  %s" % [t, to.length() / 1000.0, v, wi + 1, wps.size(), "RIDING" if not riding.is_empty() else ("SLING %.1f" % g.phenomena.sling(s)[0] if g.phenomena.sling(s)[1] > 0.0 else ""), loc.y, s.jump_note])
		if wi == wps.size() - 1 and to.length() < maxf(1500.0, v * 0.5):
			print("COOL DONE %s %s %s in %.0f s (%.0f s riding, nearest %.1f horizons), hull lost %.0f%%" % [sy.type, name, "clear way" if by_way else "by it", t, on, close if hole else 0.0, 100.0 * (1.0 - rules._hp_sum(s) / hp)])
			var used: bool = by_way or "--cool-no-sling" in args or (slung > 1.5 if hole else on > 3.0)
			if not used:
				print("COOL FAILED it gave nothing")
			get_tree().quit(0 if used else 1)
			return
	print("COOL FAILED after %.0f s, %s" % [t, str(s.get_meta("last_harm", "still flying")) if is_instance_valid(s) else "ship gone"])
	get_tree().quit(1)


## Sound check: what DangerSound says before and as a danger takes you, twice: in
## quiet, then while cannon shells land on your ship. With --system-types=,TYPE.
## Into a dust cloud and out again at 60 to 400 m/s: the grit along the pilot's own hull.
func _dust(g: Node, sy: Dictionary, f: Dictionary) -> void:
	var arena: Node = rules.arena
	var me := multiplayer.get_unique_id()
	while arena.ships.get(arena.crew.get(me, {}).get("ship", 0)) == null:
		await get_tree().physics_frame
	var team: int = arena.ships[arena.crew[me].ship].team
	var s: Node = arena.ships[arena.spawn_ship_at(team, "Vanguard", {}, sy.offset + (f.pos as Vector3), 0.0, int(sy.id))]
	arena.crew[me].ship = s.ship_id
	for m in s.types.size():
		s.max_hp[m] *= 50.0
		s.hp[m] = s.max_hp[m]
	var way := Vector3(1, 0, 0)
	var at: Vector3 = f.pos - way * 4000.0
	g.place(s, sy.id, sy.offset + at)
	s.look_at(s.global_position + way, Vector3.UP)
	get_viewport().disable_3d = "--blind" in OS.get_cmdline_user_args()
	print("DUST CLIP %s from movie frame %d, cloud %.0f m" % [sy.type, Engine.get_frames_drawn(), f.radius])
	for i in 1200:   # 20 s: rest, slow, fast, rest
		var v := 60.0 * smoothstep(3.0, 4.0, i / 60.0) + 340.0 * smoothstep(8.0, 11.0, i / 60.0) - 400.0 * smoothstep(16.0, 18.0, i / 60.0)
		at = f.pos if i == 0 else at + way * v / 60.0
		s.global_position = sy.offset + at
		s.velocity = way * v
		if i % 60 == 0:
			print("DUST %.0f s  %.0f m/s  in dust %s" % [i / 60.0, v, Phenomena.grit_at(sy, at, g.phenomena.clock())])
		arena.get_node("Controller").dev_input = {"pilot": 1, "lock": false, "heading": way, "move": Vector3.ZERO, "volley": 0, "cruise": false}
		await get_tree().physics_frame
	get_tree().quit(0)


func _danger(g: Node, sy: Dictionary) -> void:
	var arena: Node = rules.arena
	var me := multiplayer.get_unique_id()
	while arena.ships.get(arena.crew.get(me, {}).get("ship", 0)) == null:
		await get_tree().physics_frame
	var s: Node = arena.ships[arena.crew[me].ship]
	var R := Gen.radius_of(sy)
	var gate: Vector3 = sy.jumps.values()[0]
	var out := (gate * Vector3(1, 0, 1)).normalized()
	var a := out * R * 0.5   # from here to b in each round
	var b := a
	var from := -1.0         # the match clock at the start of a round, -1 = let it run
	match str(sy.type):
		"pulsar":
			from = Phenomena.PULSAR_PERIOD * (10.0 + atan2(a.z, a.x) / TAU) - 8.0
		"cepheid":
			for f in sy.features:
				if f.kind == "soot":
					a = f.pos
					b = a
			from = Phenomena.PULSE_PERIOD * 2.25 + a.length() / R * LightEcho.CROSS - 12.0
		"magnetar":
			a = out * R * (MagField.REACH + 0.03)
			b = out * R * (MagField.REACH - 0.03)
		"microquasar":
			for f in sy.features:
				if f.kind == "jet_lobe":
					b = f.pos
					a = b + Vector3.UP * float(f.radius) * 1.3
	# A ship with a shield to lose, and parts that outlast the shelling of round two.
	s = arena.ships[arena.spawn_ship_at(s.team, "Vanguard", {}, sy.offset + a, 0.0, int(sy.id))]
	arena.crew[me].ship = s.ship_id
	for m in s.types.size():
		s.max_hp[m] *= 50.0
		s.hp[m] = s.max_hp[m]
	var foe: Node = arena.ships[arena.spawn_ship_at(1 - s.team, "Dart", {}, sy.offset + a + Vector3(0, 30000, 0), 0.0, int(sy.id))]
	g.place(s, sy.id, sy.offset + a)
	get_viewport().disable_3d = true   # nobody looks at the wait
	for i in 480:   # the arrival's notices are gone
		s.global_position = sy.offset + a
		s.velocity = Vector3.ZERO
		await get_tree().physics_frame
	get_viewport().disable_3d = "--blind" in OS.get_cmdline_user_args()   # sound only, many times faster
	for round in 2:
		if from >= 0.0:
			arena._time = from + 760.0 * round   # both periods fit into it: the beam and the light do come again
		if str(sy.type) == "lbv":   # its giant eruption 8 s from now
			g.phenomena._events["%d:lbv" % int(sy.id)] = {"next": rules.clock + 8.0, "warned": true}
			g.phenomena._alert.rpc(int(sy.id), "lbv", 8.0)
		print("DANGER CLIP %s round %d from movie frame %d" % [sy.type, round, Engine.get_frames_drawn()])
		for i in 960:   # 16 s: there by the middle, back at the end
			var k := smoothstep(0.2, 0.45, i / 960.0) - smoothstep(0.65, 0.9, i / 960.0)
			s.global_position = sy.offset + a.lerp(b, k)
			s.velocity = Vector3.ZERO
			if i % 6 == 0 and not s.mag_dead:
				for q in s.shield_arc_hp.size():
					s.shield_arc_hp[q] = maxf(s.shield_arc_hp[q], s.arc_max(q) * 0.8)
			if round == 1 and i % 8 == 0:
				var at: Vector3 = s.to_global(s.cell_pos((i / 8 * 7) % s.cells.size()))
				arena.fire(foe, "cannon", at + s.global_basis.y * 60.0, -s.global_basis.y * float(Defs.WEAPONS.cannon.speed), "")
				for m in s.types.size():
					s.hp[m] = s.max_hp[m]
			arena.get_node("Controller").dev_input = {"pilot": 1, "lock": false, "heading": -out, "move": Vector3.ZERO, "volley": 0, "cruise": false}
			await get_tree().physics_frame
	get_tree().quit(0)
