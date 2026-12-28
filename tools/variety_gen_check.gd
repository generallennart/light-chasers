extends SceneTree
## Generator sweep (thread "Fill the galaxy with varied systems"): many seeds,
## every type forced at least once; checks placement rules and prints notes.
## godot --headless --path . -s tools/variety_gen_check.gd
## (tools/gen_check.sh runs it in 4 shards). Env: GEN_SEEDS=n, GEN_FROM=first
## seed, GEN_PART=sweep|cool|tangle (one part), GEN_TYPE=T (quick, one type).
const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")
const Check := preload("res://scripts/galaxy/system_check.gd")
const ST := preload("res://scripts/galaxy/system_types.gd")

func _init() -> void:
	var fails := 0
	var gen_ms: Array = []
	var strange_n := 0
	var counts := {}
	var feats := {}
	var worm := 0
	var homes := {}
	var cloud_notes := {}
	var cover_stats := {}
	var cool_count := {}
	var home_ratio: Array = []
	var home_turns: Array = []
	var second: Array = []     # spread of the ways to the second gate between teams
	var marks_n := {}
	var disc_arr: Array = []   # disc systems: arrival distance outside the rock ring (m)
	var belts_n := [0, 0]   # standing belts, rock fields
	var n_seeds := int(OS.get_environment("GEN_SEEDS")) if OS.has_environment("GEN_SEEDS") else 200
	var from := int(OS.get_environment("GEN_FROM"))
	var part := OS.get_environment("GEN_PART")
	for seed in range(from, from + (n_seeds if part in ["", "sweep"] else 0)):
		var settings := {"teams": 2 + seed % 3, "systems": 3 + seed % 3}
		if OS.has_environment("GEN_TYPE"):
			# Quick check of one type (dev): every non-home system that type.
			var kt := OS.get_environment("GEN_TYPE")
			settings["system_types"] = [kt, kt, kt, kt, kt]
		elif seed < ST.T.size():
			var k: String = ST.T.keys()[seed]
			settings["system_types"] = [k, k, k, k, k]
		var _t0 := Time.get_ticks_msec()
		var g := Gen.generate(seed, settings, 6)
		gen_ms.append(Time.get_ticks_msec() - _t0)
		if seed % 20 == 0:
			print("PROGRESS seed %d fails %d" % [seed, fails])
		if g.systems.size() >= 3 and g.get("cool", []).is_empty():
			print("FAIL seed %d no cool thing in a %d-system galaxy" % [seed, g.systems.size()]); fails += 1
		if g.systems.size() >= 3 and Gen.rare_sources(g).is_empty():
			print("FAIL seed %d no really rare matter in a %d-system galaxy" % [seed, g.systems.size()]); fails += 1
		var pieces := 0
		for s in g.systems:
			for f in s.finds:
				pieces += int(f.get("strange", 0))
		strange_n += int(pieces > 0)
		if pieces != 0 and pieces != Gen.STRANGE_PIECES:
			print("FAIL seed %d finds hold %d pieces of strange matter, a warhead needs %d" % [seed, pieces, Gen.STRANGE_PIECES]); fails += 1
		# Fair ore: fields (rich ones double) and what the rocks hold.
		var own: Array = g.systems.filter(func(s): return not s.homes.is_empty())
		for what in [["fields", Gen.home_ore], ["ore", Gen.home_yield]]:
			var got: Array = own.map(what[1])
			if got.size() >= 2 and float(got.max()) > float(got.min()) * Gen.HOME_ORE * 1.01:
				print("FAIL seed %d homes differ in %s: %s" % [seed, what[0], got]); fails += 1
		# Vision (fair homes): same obstacle, equal clear route first gate -> Outpost.
		var hl: Array = []
		var to2: Array = []
		for hs in g.systems:
			if not hs.homes.is_empty() and hs.links.size() == 2 and not hs.get("outposts", {}).is_empty():
				var o2: Vector3 = hs.outposts.values()[0]
				to2.append(Check._length(o2, Gen.clear_way(hs, o2, hs.jumps[hs.links[1]])) / Gen.radius_of(hs))
		if to2.size() >= 2:
			second.append(to2.max() - to2.min())
		for hs in g.systems:
			if not hs.homes.is_empty() and hs.has("lane") and not hs.get("links", []).is_empty():
				var lof := float(hs.get("_home_lo", 0.0))   # each home's own real hazard (vision: no measure closes a gap the pilot sees open)
				var g0: Vector3 = hs.jumps[hs.links[0]]
				var op: Vector3 = hs.outposts[hs.homes[0]] if hs.has("outposts") and hs.outposts.has(hs.homes[0]) else Vector3.ZERO
				# Vision: the first trip home to gate is easy to follow (about 5 turns).
				var hw := Gen.clear_way(hs, op, hs.jumps[hs.links[0]])
				home_turns.append(hw.size() - 1)
				if hw.is_empty() or hw.size() - 1 > 7:
					print("FAIL seed %d %s the way to the home gate has %d turns (vision: about 5; -1 = no way)" % [seed, hs.name, hw.size() - 1]); fails += 1
				# Measure in the aligned frame (the grid walk is axis-aligned).
				var un := Basis(Vector3.UP, float(hs.get("_turn", 0.0))).inverse()
				var al: Dictionary = hs.duplicate()
				al.features = hs.features.map(func(f):
					var c: Dictionary = f.duplicate()
					if c.has("pos"):
						c.pos = un * (c.pos as Vector3)
					return c)
				g0 = un * g0
				op = un * op
				var arr: Vector3 = g0 - g0.normalized() * 850.0
				# The region's own cost: clear route with it minus without it (the
				# star's keep-out differs by home type, which G allows).
				hl.append([hs, (Gen.route_len(al, arr, op, true, lof, 0.012 * Gen.radius_of(hs)) - Gen.route_len(al, arr, op, false, lof, 0.012 * Gen.radius_of(hs))) / Gen.radius_of(hs)])
		if hl.size() >= 2:
			var mn := 1e9
			var mx := 0.0
			for h in hl:
				mn = minf(mn, h[1]); mx = maxf(mx, h[1])
			home_ratio.append(mx - mn)
			if mn < 0.15:
				print("FAIL seed %d home region costs the approach nothing (%.2f R)" % [seed, mn]); fails += 1
			if mx - mn > 0.10 or mx == INF:   # grid walk noise ~0.03 R
				print("FAIL seed %d home routes differ: %s" % [seed, str(hl.map(func(h): return "%s %s %.2f R" % [h[0].name, h[0].lane.shape, h[1]]))]); fails += 1
		if g.systems.size() >= 3 and not Gen.cool_fair(g):
			print("FAIL seed %d no usable thing evenly between the homes" % seed); fails += 1
		var cool_t: String = g.systems[g.cool[0]].cool if not g.get("cool", []).is_empty() else ""
		cool_count[cool_t] = int(cool_count.get(cool_t, 0)) + 1
		if not g.wormholes.is_empty():
			worm += 1
		for w in g.wormholes:
			for end in [["a", "pos_a"], ["b", "pos_b"]]:
				var ws: Dictionary = g.systems[int(w[end[0]])]
				if ws.has("tangle"):
					continue
				var wp: Vector3 = w[end[1]]
				if wp.length() < Gen.inner_orbit(ws) - 1.0:
					print("FAIL seed %d %s wormhole mouth at %d m, inside the nearest orbit %d" % [seed, ws.type, int(wp.length()), int(Gen.inner_orbit(ws))]); fails += 1
				for p in ws.planets:
					if wp.distance_to(p[0]) < float(p[1]) + 3000.0:
						print("FAIL seed %d %s wormhole mouth %d m from a world" % [seed, ws.type, int(wp.distance_to(p[0]) - float(p[1]))]); fails += 1
		for i in g.systems.size():
			for j in range(i + 1, g.systems.size()):
				var a: Dictionary = g.systems[i]
				var b: Dictionary = g.systems[j]
				if not Space.STACKED and (b.offset as Vector3).distance_to(a.offset) < a.radius + b.radius + Gen.GAP - 1.0:
					print("FAIL seed %d systems %d/%d overlap" % [seed, i, j]); fails += 1
		for s in g.systems:
			if not s.homes.is_empty() and not settings.has("system_types") and not ST.home_ok(s.type):
				print("FAIL seed %d home in %s (level %d)" % [seed, s.type, ST.hostility(s.type)]); fails += 1
			if s.radius < 5000.0 or s.radius > 1200000.0:
				print("FAIL seed %d %s radius %d" % [seed, s.type, s.radius]); fails += 1
			if not s.homes.is_empty():
				homes[s.type] = int(homes.get(s.type, 0)) + 1
		for s in g.systems:
			counts[s.type] = int(counts.get(s.type, 0)) + 1
			for f in s.features:
				feats[f.kind] = int(feats.get(f.kind, 0)) + 1
			var st := Gen.star_of(s)
			var reach := Gen.star_reach(s)
			# Vision (step 1e): no cloud covers an arrival spot or the straight
			# cruise line from a gate to the star, the exchange or an Outpost.
			# Vision (edge rule): arrivals never outside the system's edge.
			for to in s.jumps:
				if (s.jumps[to] as Vector3).length() > Gen.radius_of(s) * 1.0 and not s.has("tangle"):
					print("FAIL seed %d %s gate at %.2f system radii" % [seed, s.type, (s.jumps[to] as Vector3).length() / Gen.radius_of(s)]); fails += 1
			if not s.has("tangle") and s.type != "quiet_nebula":
				var arr := _arrival_block(s)
				if arr != "":
					print("FAIL seed %d %s %s" % [seed, s.type, arr]); fails += 1
			# Standing belts (vision 23 Dec): a fence with wide openings, every
			# gate reaches every other place by open space, and some ore lies
			# outside the rock (time only).
			for f in s.features:
				if not f.get("stand", false):
					continue
				if not Gen._belt_open(s):
					print("FAIL seed %d %s belt shuts a gate off" % [seed, s.type]); fails += 1
				if f.has("split"):
					continue   # tools/gorge_count.gd
				if f.arcs.size() < (1 if f.get("torn", false) else 3) or float(f.radius) > Gen.radius_of(s) * 0.86:
					print("FAIL seed %d %s belt openings %d, outer %.2f R" % [seed, s.type, f.arcs.size(), float(f.radius) / Gen.radius_of(s)]); fails += 1
				var out_ore := 0
				for r in s.rocks:
					var rr0 := Vector2(r[0].x, r[0].z).length()
					if rr0 < float(f.inner) - 500.0 or rr0 > float(f.radius) + 500.0:
						out_ore += 1
				if out_ore < 5:
					print("FAIL seed %d %s belt: only %d ore rocks outside it" % [seed, s.type, out_ore]); fails += 1
				belts_n[0] += 1
			for f in s.features:
				belts_n[1] += int(f.get("field", false))
			if s.type in Gen.DOMINANT_TYPES or (not s.homes.is_empty() and not s.has("tangle")):
				var cov := Gen.region_coverage(s, 48, float(s.get("_home_io", -1.0)) if not s.homes.is_empty() else -1.0)   # homes: the shared play ring
				var cv: Array = cover_stats.get(s.type if s.homes.is_empty() else "home", [0, 0.0, 1.0, 0, {}])
				cv[0] += 1; cv[1] += cov; cv[2] = minf(cv[2], cov); cv[3] += 1 if s.has("lane") else 0
				if s.has("lane"):
					cv[4][s.lane.shape] = int(cv[4].get(s.lane.shape, 0)) + 1
				if cov < 0.4:
					print("FAIL seed %d %s%s region covers only %.0f%% (%s; vision: >= 40)" % [seed, s.name, " (home)" if not s.homes.is_empty() else "", cov * 100.0, s.lane.get("shape", "") if s.has("lane") else "-"]); fails += 1
				cover_stats[s.type if s.homes.is_empty() else "home"] = cv
				if not s.has("lane"):
					print("FAIL seed %d %s no dominant region" % [seed, s.type]); fails += 1
				elif str(s.lane.get("shape", "")) == "shell":
					var sc: float = Gen.shell_score(s)
					if sc < 0.95:
						print("FAIL seed %d %s shell: score %.2f (gate to inside through a gap, detour >= 1.2x, cover)" % [seed, s.type, sc]); fails += 1
					var st_sh: Vector3 = s.get("station", Vector3.ZERO)
					if Gen.is_giant(s.type):
						if s.has("station") and Vector2(st_sh.x, st_sh.z).length() <= float(s.lane.band[1]) * Gen.radius_of(s):
							print("FAIL seed %d %s shell: giant's exchange not outside the shell" % [seed, s.type]); fails += 1
						# Vision: a giant's shell is shed DUST (its own word), never drawn as the Wolf-Rayet wind.
						for fs in s.features:
							if fs.get("shell", false) and not fs.get("shed", false):
								print("FAIL seed %d %s shell: giant shell cloud not marked shed (would wear the stellar wind look)" % [seed, s.type]); fails += 1
								break
					elif s.has("station") and Vector2(st_sh.x, st_sh.z).length() >= float(s.lane.band[0]) * Gen.radius_of(s):
						print("FAIL seed %d %s shell: exchange not inside the shell" % [seed, s.type]); fails += 1
				if s.has("lane") and s.homes.is_empty() and (Gen.DISC_TYPES.has(s.type) or Gen.is_giant(s.type)):
					# Vision: one time-only ore field at least; burn ore is rich.
					var n_safe := 0
					for pk in s.pockets.size():
						var pp: Dictionary = s.pockets[pk]
						if not Gen.pocket_hurts(s, pp.pos):
							n_safe += 1
						elif s.features.any(func(f): return f.get("burn", false)) and not pp.get("rich", false):
							print("FAIL seed %d %s ore in the burn is not the rich kind" % [seed, s.type]); fails += 1
					if n_safe == 0 and not s.pockets.is_empty():
						print("FAIL seed %d %s no ore field that costs time only" % [seed, s.type]); fails += 1
					# Disc group (vision): gates >= 100 deg apart round the star.
					var gb: Array = s.jumps.values().map(func(v): return atan2((v as Vector3).z, (v as Vector3).x))
					for i in gb.size():
						for j in range(i + 1, gb.size()):
							if absf(angle_difference(float(gb[i]), float(gb[j]))) < minf(deg_to_rad(99.0), TAU / gb.size() * 0.9):
								print("FAIL seed %d %s gates only %d deg apart" % [seed, s.type, roundi(rad_to_deg(absf(angle_difference(float(gb[i]), float(gb[j])))))]); fails += 1
				if not s.has("lane"):
					pass
				elif str(s.lane.get("shape", "")) == "disc":
					var scd: float = Gen.shell_score(s)
					if scd < 0.95:
						print("FAIL seed %d %s disc: score %.2f (gate to the ring lane through a gap, detour >= 1.2x, cover, no leak)" % [seed, s.type, scd]); fails += 1
					# Arrivals clear of the rock ring and meteor fields (vision).
					for to in s.jumps:
						var gp: Vector3 = s.jumps[to]
						var ar: Vector3 = gp - gp.normalized() * Gen.ARRIVE_IN
						var arho := Vector2(ar.x, ar.z).length()
						for f in s.features:
							if f.get("disc_ring", false):
								var dring := minf(absf(arho - float(f.radius)), absf(arho - float(f.inner)))
								if (arho > float(f.inner) - 1500.0 and arho < float(f.radius) + 1500.0):
									print("FAIL seed %d %s disc: arrival %.0f m from the rock ring" % [seed, s.type, dring]); fails += 1
								disc_arr.append(arho - float(f.radius))
						for stm in s.get("storms", []):
							var dst: float = ar.distance_to(stm.pos) - float(stm.radius)
							if dst < 1500.0:
								print("FAIL seed %d %s disc: arrival %.0f m from a meteor field" % [seed, s.type, dst]); fails += 1
					var st_d: Vector3 = s.get("station", Vector3.ZERO)
					if s.has("station") and absf(Vector2(st_d.x, st_d.z).length() / Gen.radius_of(s) - float(s.lane.ring)) > float(s.lane.ring_w):
						print("FAIL seed %d %s disc: exchange not in the ring lane" % [seed, s.type]); fails += 1
				elif str(s.lane.get("shape", "")) == "fill":
					var why := fill_why(s)
					if why != "":
						print("FAIL seed %d %s fill: %s" % [seed, s.type, why]); fails += 1
			# The galaxy designer's list (one source): nothing rolled may carry
			# a mark that says a place is shut, burning or on top of another.
			for m in Check.marks(s) + (Check.homes_equal(g) if int(s.id) == 0 else []):
				marks_n[m.kind] = int(marks_n.get(m.kind, 0)) + 1
				if m.stop or m.kind in ["no_way_in", "in_burn", "overlap", "homes_cover", "homes_way"]:
					print("FAIL seed %d %s %s: %s" % [seed, s.name, s.type, m.text]); fails += 1
			if not s.has("tangle"):
				var why := _cloud_block(s, reach)
				if why != "":
					if s.type in Gen.BELT_TYPES:
						print("FAIL seed %d %s %s" % [seed, s.type, why]); fails += 1
					else:
						cloud_notes[s.type] = int(cloud_notes.get(s.type, 0)) + 1
			for p in s.planets:
				if (p[0] as Vector3).length() - p[1] < reach:
					print("FAIL seed %d %s planet inside star reach" % [seed, s.type]); fails += 1
				for to in s.jumps:
					if (p[0] as Vector3).distance_to(s.jumps[to]) < p[1] + 800.0:
						print("FAIL seed %d %s planet on a jump gate" % [seed, s.type]); fails += 1
			for t in s.get("outposts", {}):
				var o: Vector3 = s.outposts[t]
				if o.length() < reach + 1000.0 and ST.home_ok(s.type):
					print("FAIL seed %d %s outpost in star reach" % [seed, s.type]); fails += 1
				for p in s.planets:
					if o.distance_to(p[0]) < p[1] + 800.0:
						print("FAIL seed %d %s outpost near planet" % [seed, s.type]); fails += 1
			# Places (vision 2026-12-16): no Exchange, Outpost, gate or world
			# within a prominence's reach or the star's glare: every place sits
			# at Gen.inner_orbit or farther, and a loop at full reach looks
			# smaller from there than a station seen while docking.
			if st.kind in ["star", "gas"] and s.type != "tangle":
				var inner := Gen.inner_orbit(s)
				var prom := float(st.r) * (1.0 + Space.PROM_REACH) + float(st.binary)
				var places: Array = []
				for t in s.get("outposts", {}):
					places.append(["Outpost", (s.outposts[t] as Vector3).length()])
				if s.has("station"):
					places.append(["Exchange", (s.station as Vector3).length()])
				for to in s.jumps:
					places.append(["gate", (s.jumps[to] as Vector3).length()])
				for k in s.planets.size():
					var p: Array = s.planets[k]
					# A small home's moon for its base may stand nearer (LandingSites.TIGHT), never near the loops.
					var home_moon: bool = s.get("sites", []).any(func(si): return int(si.world) == k and int(si.team) >= 0)
					places.append(["home moon" if home_moon else "world", (p[0] as Vector3).length() - float(p[1])])
				# Giants (vision 20 Dec: they must LOOK giant) are meant to fill the
				# sky from every place: only clear of loops and of the giant's zone.
				var big_body: bool = Gen.GIANT_BODY.has(str(s.type)) and s.homes.is_empty()
				for pl in places:
					var loop_angle := float(st.r) * (Space.PROM_REACH + 0.5) / maxf(float(pl[1]) - prom, 1.0)
					if big_body:
						if float(pl[1]) < maxf(prom, Gen.giant_zone(s)) + 2000.0:
							print("FAIL seed %d %s %s at %d m inside the giant's loops or zone (%d m)" % [seed, s.type, pl[0], int(pl[1]), int(maxf(prom, Gen.giant_zone(s)))]); fails += 1
						continue
					# (A wide binary's Exchange stands in the street between its two
					# discs, vision 28 Dec: there only the loops and the look count.)
					var least := inner * (LandingSites.TIGHT if pl[0] == "home moon" else 1.0) - 1.0 if not (s.has("twin") and pl[0] == "Exchange") else 0.0
					if float(pl[1]) < least or float(pl[1]) < prom + 2000.0 or loop_angle > 0.5:
						print("FAIL seed %d %s %s at %d m (inner orbit %d, prominence reach %d, loop %.2f rad)" % [seed, s.type, pl[0], int(pl[1]), int(inner), int(prom), loop_angle]); fails += 1
				if not big_body and inner < float(st.r) * Space.INNER_ORBIT + float(st.binary) - 1.0:
					print("FAIL seed %d %s inner orbit capped at %.1f star radii" % [seed, s.type, inner / float(st.r)]); fails += 1
			for r in s.rocks:
				if (r[0] as Vector3).length() < st.kill + 200.0:
					print("FAIL seed %d %s rock in corona" % [seed, s.type]); fails += 1
			if seed == 1 or seed < ST.T.size() and s.id == 0:
				var i: Dictionary = s.info
				print("%-12s %-20s | %s | common %s uncommon %s rare %s (%s) | traders %s | pirates %s | planets %s | hazards %d feats %d" % [s.type, i.type_name, i.tldr, i.common, i.uncommon, i.rare, i.amount, i.traders, i.pirates, i.planets, i.hazards.size(), i.features.size()])
	print("types rolled: ", counts)
	print("designer marks on rolled systems: ", marks_n)
	if not second.is_empty():
		second.sort()
		print("HOMES way to the second gate, spread between teams (system radii): median %.2f, 90%% %.2f, worst %.2f" % [second[second.size() / 2], second[int(second.size() * 0.9)], second[-1]])
	print("features: ", feats)
	print("home types: ", homes)
	print("belts: %d standing, %d rock fields" % belts_n)
	print("galaxies with a wormhole: %d / 200" % worm)
	if OS.has_environment("GEN_TYPE"):
		print("cover: ", cover_stats)
		if not disc_arr.is_empty():
			disc_arr.sort()
			print("disc arrivals outside the rock ring: least %.0f m, median %.0f m" % [disc_arr[0], disc_arr[disc_arr.size() / 2]])
		print("GEN CHECK %s: %d fails" % [OS.get_environment("GEN_TYPE"), fails])
		quit(1 if fails > 0 else 0)
		return
	# avoid_cool guard (integration): the next match never marks the last
	# match's standout again, and still has one.
	var avoid_bad := 0
	for seed in (30 if part in ["", "cool"] else 0):
		var st0 := {"teams": 2 + seed % 3, "systems": 3 + seed % 3}
		var g1 := Gen.generate(seed, st0, 6)
		if g1.get("cool", []).is_empty():
			continue
		var c1: String = str(g1.systems[g1.cool[0]].cool)
		var st1 := st0.duplicate()
		st1["avoid_cool"] = c1
		var g2 := Gen.generate(seed, st1, 6)
		for s2 in g2.systems:
			if str(s2.get("cool", "")) == c1:
				print("FAIL seed %d avoid_cool: '%s' marked again" % [seed, c1]); fails += 1; avoid_bad += 1
		if g2.systems.size() >= 3 and g2.get("cool", []).is_empty():
			print("FAIL seed %d avoid_cool: no standout left after avoiding '%s'" % [seed, c1]); fails += 1; avoid_bad += 1
	if part in ["", "cool"]:
		print("avoid_cool guard: %d faults in 30 seeds" % avoid_bad)
	# Tangled space: 300 galaxies with one forced in. Hollows apart, throats
	# inside their hollow and off the vines, every hollow reaches every gate,
	# the heart has exactly one (seed) way in, rocks inside hollows.
	var tangles := 0
	var hollow_n := 0
	var steps_max := 0
	for seed in (300 if part in ["", "tangle"] else 0):
		var settings := {"teams": 2 + seed % 3, "systems": 3 + seed % 3, "lab_start": "tangle"}
		var g := Gen.generate(seed + 1000, settings, 6)
		for s in g.systems:
			if not s.has("tangle"):
				continue
			tangles += 1
			var hs: Array = s.tangle.hollows
			var ths: Array = s.tangle.throats
			hollow_n += hs.size()
			for i in hs.size():
				for j in range(i + 1, hs.size()):
					if hs[i].pos.distance_to(hs[j].pos) < float(hs[i].r) + float(hs[j].r) + 1500.0:
						print("FAIL seed %d tangle hollows %d/%d too close (%d m)" % [seed, i, j, int(hs[i].pos.distance_to(hs[j].pos) - hs[i].r - hs[j].r)]); fails += 1
				if (hs[i].pos as Vector3).length() + float(hs[i].r) > s.radius * 1.05:
					print("FAIL seed %d tangle hollow %d outside the system" % [seed, i]); fails += 1
			for ti in ths.size():
				var th: Dictionary = ths[ti]
				var h: Dictionary = hs[int(th.h)]
				var paired := int(th.to) >= 0 and int(ths[int(th.to)].to) == ti
				if th.get("exit_only", false):
					paired = int(th.to) == ti
				elif th.get("funnel", false):
					paired = int(th.to) >= 0 and ths[int(th.to)].get("exit_only", false)
				if th.pos.distance_to(h.pos) + float(th.r) > float(h.r) or not paired:
					print("FAIL seed %d tangle throat %d bad (outside or unpaired)" % [seed, ti]); fails += 1
				for vn in h.vines:
					if Gen._seg_dist(vn[0], vn[1], th.pos - h.pos) < float(vn[2]) + float(th.r):
						print("FAIL seed %d tangle throat %d inside a vine" % [seed, ti]); fails += 1
			for th in ths:
				var gh: Dictionary = hs[int(th.h)]
				if int(gh.gate) >= 0:
					var arrive: Vector3 = gh.pos - (gh.pos as Vector3).normalized() * Gen.Gen_ARRIVE
					if th.pos.distance_to(arrive) < float(th.r) + 400.0:
						print("FAIL seed %d tangle throat next to the arrival point" % seed); fails += 1
			var heart_in := 0
			for th in ths:
				if hs[int(th.h)].heart and not hs[int(ths[int(th.to)].h)].heart:
					heart_in += 1
			if heart_in != 1:
				print("FAIL seed %d tangle heart has %d ways in" % [seed, heart_in]); fails += 1
			for to in s.tangle.next:
				var nx: Array = s.tangle.next[to]
				for hi in hs.size():
					var cur := hi
					var steps := 0
					while int(hs[cur].gate) != int(to) and steps < 20:
						if nx[cur] < 0:
							break
						cur = int(ths[int(ths[nx[cur]].to)].h)
						steps += 1
					steps_max = maxi(steps_max, steps)
					if int(hs[cur].gate) != int(to):
						print("FAIL seed %d tangle hollow %d cannot reach gate %d" % [seed, hi, int(to)]); fails += 1
			for rk in s.rocks:
				var inside := false
				for h in hs:
					if (rk[0] as Vector3).distance_to(h.pos) < float(h.r) - float(rk[1]):
						inside = true
				if not inside:
					print("FAIL seed %d tangle rock outside hollows" % seed); fails += 1
					break
	print("tangle: %d systems, %.1f hollows each, longest way to a gate %d throats" % [tangles, float(hollow_n) / maxi(tangles, 1), steps_max])
	var sizes := {}
	for k in ST.T.keys():
		var g1 := Gen.generate(7, {"teams": 2, "systems": 3, "system_types": [k, k, k]}, 6)
		var s1: Dictionary = g1.systems[0]
		for sx in g1.systems:
			if sx.type == k:
				s1 = sx
		var st1 := Gen.star_of(s1)
		sizes[k] = "R %d km, body %d km, inner %d km" % [int(s1.radius / 1000.0), int(float(st1.r) / 1000.0), int(Gen.inner_orbit(s1) / 1000.0)]
	for k in sizes:
		print("SIZE %-14s %s" % [k, sizes[k]])
	if not home_turns.is_empty():
		home_turns.sort()
		print("HOMES turns to the first gate: median %d, most %d, over 5: %d of %d" % [home_turns[home_turns.size() / 2], home_turns[-1], home_turns.filter(func(t): return t > 5).size(), home_turns.size()])
	if not home_ratio.is_empty():
		home_ratio.sort()
		print("HOMES %d galaxies, extra route the region costs, spread between homes (system radii): median %.3f, worst %.3f" % [home_ratio.size(), home_ratio[home_ratio.size() / 2], home_ratio[-1]])
	print("COOL first standouts over 200 galaxies: %s" % str(cool_count))
	print("STRANGE MATTER for one warhead in the finds of %d of %d galaxies" % [strange_n, gen_ms.size()])
	gen_ms.sort()
	if not gen_ms.is_empty():
		print("GEN TIME per galaxy (ms): median %d, 95%% %d, worst %d" % [gen_ms[gen_ms.size() / 2], gen_ms[int(gen_ms.size() * 0.95)], gen_ms[-1]])
	for t in cover_stats:
		var cv: Array = cover_stats[t]
		print("COVERAGE %s: %d systems, lane in %d, regions cover %.0f%% of the play disc on average (least %.0f%%), shapes %s" % [t, cv[0], cv[3], 100.0 * cv[1] / cv[0], 100.0 * cv[2], str(cv[4])])
	if not cloud_notes.is_empty():
		print("NOTE cloud over an arrival or cruise line (non-ordinary types): %s" % str(cloud_notes))
	print("VARIETY GEN %s (%d fails)" % ["PASSED" if fails == 0 else "FAILED", fails])
	quit(1 if fails > 0 else 0)


## Fill types (vision): the clear way is the tunnels; every gate reaches the
## hub through them, and gate to gate the clear way is clearly longer
## (>= 1.25x) than the straight line, which crosses cloud, for at least one pair.
static func fill_why(s: Dictionary) -> String:
	var R := Gen.radius_of(s)
	var lo := Gen.star_reach(s) / R
	var gs: Array = []
	for to in s.jumps:
		var gp: Vector3 = s.jumps[to]
		gs.append(gp - gp.normalized() * 850.0)
	var hub: Vector3 = s.get("fill_hub", Vector3.ZERO)
	for a in gs:
		if Gen.route_len(s, a, hub, true, lo, 0.012 * R) == INF:
			return "a gate has no clear way to the hub"
	# At least one gate pair (vision): its straight way crosses cloud and the
	# clear way round is clearly longer.
	var best := 0.0
	for i in gs.size():
		for j in range(i + 1, gs.size()):
			var w: float = Gen.route_len(s, gs[i], gs[j], true, lo, 0.012 * R)
			var wo: float = Gen.route_len(s, gs[i], gs[j], false, lo, 0.012 * R)
			if w != INF:
				best = maxf(best, w / wo)
	if best < 1.25:
		return "gate to gate the clear way is at best %.2fx the open one" % best
	if float(s.get("lane", {}).get("cover", 1.0)) < Gen.FILL_COVER_MIN:
		return "cover %.2f under %.2f" % [float(s.lane.cover), Gen.FILL_COVER_MIN]
	return ""


func _cloud_block(s: Dictionary, reach: float) -> String:
	var clouds: Array = s.features.filter(func(f): return CloudShape.is_cloud(f) and not f.has("orbit") and not f.has("motion") and not f.has("region"))
	if clouds.is_empty():
		return ""
	var targets: Array = [["star", Vector3.ZERO]]
	if s.has("station"):
		targets.append(["exchange", s.station])
	for t in s.get("outposts", {}):
		targets.append(["outpost", s.outposts[t]])
	for to in s.jumps:
		var gp: Vector3 = s.jumps[to]
		var arrive: Vector3 = gp - gp.normalized() * 850.0
		for tg in targets:
			var end: Vector3 = tg[1]
			if tg[0] == "star":
				end = gp.normalized() * (reach + 2000.0)
			for k in 41:
				var p: Vector3 = arrive.lerp(end, k / 40.0)
				for f in clouds:
					if CloudShape.inside(f, p - (f.pos as Vector3)):
						return "%s covers the line gate %s -> %s at %d%%" % [f.kind, str(to), tg[0], k * 100 / 40]
	return ""


## Vision: no arrival spot inside a cloud that harms or blinds (any type but quiet nebula).
func _arrival_block(s: Dictionary) -> String:
	for sp in Gen.arrival_spots(s):
		for f in s.features:
			if not CloudShape.is_cloud(f):
				continue
			if f.has("orbit"):
				for k in 24:
					var c := Gen.feature_pos(f, k * TAU / 24.0 / maxf(absf(float(f.w)), 1e-6))
					if CloudShape.inside(f, sp - c):
						return "%s storm cell drifts over an arrival spot" % f.kind
			elif not f.has("motion") and CloudShape.inside(f, sp - (f.pos as Vector3)):
				return "%s covers an arrival spot" % f.kind
		for m in s.get("storms", []):
			if sp.distance_to(m.pos) < float(m.radius):
				return "meteor field covers an arrival spot"
	return ""
