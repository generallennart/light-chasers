extends SceneTree
## Dev: what each team's home holds, on many maps, without a match.
##   godot --headless --path . -s scripts/dev/home_audit.gd -- [--teams=2] [--maps=40]
## Per home: way from the Outpost to the nearest gate, and to its ore: the mean
## way to the nearest rocks that together hold 2,000 worth of Ferrite (F) and 1,000 of Volatiles (V).

func _initialize() -> void:
	var gen = load("res://scripts/galaxy/galaxy_gen.gd")
	var teams := 2
	var maps := 40
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--teams="):
			teams = int(a.get_slice("=", 1))
		elif a.begins_with("--maps="):
			maps = int(a.get_slice("=", 1))
	for k in range(1, maps + 1):
		var g: Dictionary = gen.generate(k, {"teams": teams}, 2)
		var line := "map %d" % k
		for t in teams:
			for s in g.systems:
				if not t in s.homes:
					continue
				var o: Vector3 = s.outposts[t]
				var gates: Array = s.jumps.values().map(func(p): return o.distance_to(p if p is Vector3 else p[0]) / 1000.0)
				gates.sort()
				line += " | T%d %s +%d spares +%d%% money gate %.0f km" % [t, s.type, int(s.get("home_spares", 0)), roundi(100.0 * float(s.get("home_boost", 0.0))), gates[0]]
				for what in [["ferrite", 1500.0], ["volatiles", 500.0]]:
					var rocks: Array = s.rocks.filter(func(r): return r[2] == what[0]).map(func(r): return [o.distance_to(r[0]), r[3], r[1]])
					rocks.sort_custom(func(a, b): return a[0] < b[0])
					var got := 0.0
					var way := 0.0
					var n := 0
					for r in rocks:
						if got >= what[1]:
							break
						got += r[1]
						way += r[0] * r[1]
						n += 1
					line += "  %s %d rocks, %.1f km" % [what[0][0].to_upper(), n, way / maxf(1.0, got) / 1000.0]
		print("[home] ", line)
	quit()
