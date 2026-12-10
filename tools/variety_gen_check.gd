extends SceneTree
## Generator sweep (thread "Fill the galaxy with varied systems"): many seeds,
## every type forced at least once; checks placement rules and prints notes.
## godot --headless --path . -s tools/variety_gen_check.gd
const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")
const ST := preload("res://scripts/galaxy/system_types.gd")

func _init() -> void:
	var fails := 0
	var counts := {}
	var feats := {}
	var worm := 0
	var homes := {}
	for seed in 200:
		var settings := {"teams": 2 + seed % 3, "systems": 3 + seed % 3}
		if seed < ST.T.size():
			var k: String = ST.T.keys()[seed]
			settings["system_types"] = [k, k, k, k, k]
		var g := Gen.generate(seed, settings, 6)
		if not g.wormholes.is_empty():
			worm += 1
		for i in g.systems.size():
			for j in range(i + 1, g.systems.size()):
				var a: Dictionary = g.systems[i]
				var b: Dictionary = g.systems[j]
				if (b.offset as Vector3).distance_to(a.offset) < a.radius + b.radius + Gen.GAP - 1.0:
					print("FAIL seed %d systems %d/%d overlap" % [seed, i, j]); fails += 1
		for s in g.systems:
			if not s.homes.is_empty() and not settings.has("system_types") and not ST.home_ok(s.type):
				print("FAIL seed %d home in %s (level %d)" % [seed, s.type, ST.hostility(s.type)]); fails += 1
			if s.radius < 5000.0 or s.radius > 80000.0 * Space.WORLD:
				print("FAIL seed %d %s radius %d" % [seed, s.type, s.radius]); fails += 1
			if not s.homes.is_empty():
				homes[s.type] = int(homes.get(s.type, 0)) + 1
		for s in g.systems:
			counts[s.type] = int(counts.get(s.type, 0)) + 1
			for f in s.features:
				feats[f.kind] = int(feats.get(f.kind, 0)) + 1
			var st := Gen.star_of(s)
			var reach := Gen.star_reach(s)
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
			for r in s.rocks:
				if (r[0] as Vector3).length() < st.kill + 200.0:
					print("FAIL seed %d %s rock in corona" % [seed, s.type]); fails += 1
			if seed == 1 or seed < ST.T.size() and s.id == 0:
				var i: Dictionary = s.info
				print("%-12s %-20s | %s | common %s uncommon %s rare %s (%s) | traders %s | pirates %s | planets %s | hazards %d feats %d" % [s.type, i.type_name, i.tldr, i.common, i.uncommon, i.rare, i.amount, i.traders, i.pirates, i.planets, i.hazards.size(), i.features.size()])
	print("types rolled: ", counts)
	print("features: ", feats)
	print("home types: ", homes)
	print("galaxies with a wormhole: %d / 200" % worm)
	# Tangled space: 300 galaxies with one forced in. Hollows apart, throats
	# inside their hollow and off the vines, every hollow reaches every gate,
	# the heart has exactly one (seed) way in, rocks inside hollows.
	var tangles := 0
	var hollow_n := 0
	var steps_max := 0
	for seed in 300:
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
	print("VARIETY GEN %s (%d fails)" % ["PASSED" if fails == 0 else "FAILED", fails])
	quit(1 if fails > 0 else 0)
