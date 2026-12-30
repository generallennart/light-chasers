extends SceneTree
## How often one kind of system comes more than once in a galaxy, homes and neutral ones apart.
##   AC_SEEDS=60 AC_FROM=1 AC_TEAMS=2 AC_SYSTEMS=5 godot --headless --path . -s tools/alike_count.gd
const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")


func _env(what: String, plain: int) -> int:
	return int(OS.get_environment(what)) if OS.has_environment(what) else plain


func _init() -> void:
	var teams := _env("AC_TEAMS", 2)
	var n := _env("AC_SYSTEMS", 5)
	var half := 0
	var homes_same := 0
	var home_out := 0
	var out_same := 0
	var kinds := {}
	var broken := 0
	for seed_value in range(_env("AC_FROM", 1), _env("AC_FROM", 1) + _env("AC_SEEDS", 60)):
		var g: Dictionary = Gen.generate(seed_value, {"systems": n, "teams": teams}, 6)
		var all := {}
		var home := {}
		var out := {}
		for s in g.systems:
			all[s.type] = all.get(s.type, 0) + 1
			var into: Dictionary = out if s.homes.is_empty() else home
			into[s.type] = into.get(s.type, 0) + 1
		var top: int = all.values().max()
		if top * 2 >= n:
			half += 1
			for k in all:
				if all[k] == top:
					kinds[k] = kinds.get(k, 0) + 1
		homes_same += int(home.size() == 1)
		home_out += int(home.keys().any(func(k): return out.has(k)))
		var pairs: int = home.values().reduce(func(a, b): return a + b - 1, 0)
		# Three giant systems in a row, and a giant the list of giants does not know.
		if n == 3 and g.systems.all(func(s): return Gen.radius_of(s) >= 300000.0):
			broken += 1
		broken += int(g.systems.any(func(s): return (Gen.radius_of(s) >= 300000.0) != (s.type in Gen.ST.GIANTS)))
		broken += int(home.values().max() > (2 if teams >= 4 else 1) or pairs > (1 if teams >= 4 else 0) or home.keys().any(func(k): return out.has(k)))
		out_same += int(not out.is_empty() and out.values().max() > 1)
		print("ALIKE %d homes %s | others %s%s" % [seed_value, home, out, "   HALF" if top * 2 >= n else ""])
	print("ALIKE SUM %d teams %d systems, %d maps: one kind fills half or more %d %s; all homes one kind %d; a home's kind also outside %d; two alike outside %d" % [teams, n, _env("AC_SEEDS", 60), half, kinds, homes_same, home_out, out_same])
	# The rule (vision, 30 Dec 2026): homes alike never with two or three teams, at most
	# two with four, and a home's kind nowhere else. Ends with 1 when a map breaks it.
	print("ALIKE GUARD %s" % ("PASS" if broken == 0 else "FAIL: %d maps" % broken))
	quit(0 if broken == 0 else 1)
