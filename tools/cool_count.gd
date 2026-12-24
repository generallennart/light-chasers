extends SceneTree
# Can anyone miss the cool thing a galaxy was promised? For every galaxy: how
# near the ways people fly (gate to gate, Outpost to gate) it lies, or whether
# it is seen from a gate (its picture at least SEEN_DEG across).
#   godot --headless --path . -s tools/cool_count.gd -- FROM COUNT
const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")
const NEAR := 20000.0
const SEEN_DEG := 3.0


# [spots along it, how far across it looks]
func _shape(s: Dictionary, f: Dictionary, t := 0.0) -> Array:
	match str(f.kind):
		"cosmic_string":
			return [[f.a, f.b], 0.0]
		"dyson_plates":
			for pl in f.plates:
				if pl.get("live", false):
					return [[pl.pos, pl.pos], float(pl.size)]
		"comet":
			var p := Gen.feature_pos(f, t)
			return [[p, p + Gen.comet_back(f, p) * float(f.tail)], 0.0]
		"wandering_bh":
			return [[f.pos, f.pos], float(f.kill) * 2.0]
	return [[f.pos, f.pos], float(f.get("radius", 0.0)) * 2.0]


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var from := int(args[0])
	var n := {}
	var lost := 0
	var games := 0
	for seed in range(from, from + int(args[1])):
		var g := Gen.generate(seed, {"systems": 3 + seed % 4, "teams": 2 if seed % 5 else 4}, 6)
		var found := false
		var told := []
		for s in g.systems:
			var c := Gen._cool_of(g, s)
			if c == "":
				continue
			var ways := Gen.trips(s)
			var off := INF
			var seen := false
			var every := false
			var kind := ""
			for f in s.features:
				var name := ""
				for names in [Gen.COOL_EXTRAS, Gen.COOL_ALSO]:
					if names.has(str(f.kind)) and Gen._cool_usable(f):
						name = names[str(f.kind)]
				if name != c:
					continue
				kind = str(f.kind)
				var sh := _shape(s, f)
				for w in ways:
					for k in w.size() - 1:
						var q := Geometry3D.get_closest_points_between_segments(Gen._flat(sh[0][0]), Gen._flat(sh[0][1]), w[k], w[k + 1])   # (ways climb and sink with their gates: flat, as the generator measures)
						off = minf(off, q[0].distance_to(q[1]))
				# A faint glass does not show itself; a long thing by the angle between its ends.
				# It moves: whenever you come, some gate sees it.
				var sees := func(j: Vector3, sh: Array) -> bool: return rad_to_deg(maxf(sh[1] / maxf((j as Vector3).distance_to(sh[0][0]), 1.0), (sh[0][0] - j as Vector3).angle_to(sh[0][1] - j))) >= SEEN_DEG
				var moments := [0.0, 400.0, 900.0, 1500.0].map(func(t): return _shape(s, f, t))
				seen = kind != "dark_knot" and moments.all(func(m): return s.jumps.values().any(func(j): return sees.call(j, m)))
				every = kind != "dark_knot" and moments.all(func(m): return s.jumps.values().all(func(j): return sees.call(j, m)))
				break
			var whole := kind == ""   # a system that is the thing itself
			var ok: bool = whole or off <= NEAR or seen
			found = found or ok
			var row: Array = n.get_or_add(kind if kind != "" else str(s.type), [0, 0, 0, 0])
			row[0] += 1
			row[1] += int(whole or off <= NEAR)
			row[2] += int(seen)
			row[3] += int(every)
			told.append("%s in %s%s %d km%s" % [c, s.type, " (home)" if not s.homes.is_empty() else "", 0 if whole else int(minf(off, 1.0e9) / 1000.0), ", seen from a gate" if seen else ""])
		games += 1
		if not found:
			lost += 1
			printerr("COOL MISSED: seed %d: %s" % [seed, "; ".join(told) if not told.is_empty() else "nothing at all"])
	for k in n:
		printerr("COOL %-18s %3d laid, %3d within %d km of a trip, %3d always seen from a gate, %3d from every gate" % [k, n[k][0], n[k][1], int(NEAR / 1000.0), n[k][2], n[k][3]])
	printerr("COOL COUNT %s: %d galaxies, %d without one near a trip or in sight" % ["PASS" if lost == 0 else "FAILED", games, lost])
	quit(int(lost > 0))
