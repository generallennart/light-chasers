extends SceneTree
# Where does the giant asteroid stand? For every galaxy: whether it has one, how
# unequal its jumps are from the homes, and how far from the ways people fly.
#   godot --headless --path . -s tools/giant_count.gd -- FROM COUNT
const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var from := int(args[0])
	var n := int(args[1])
	var types := {}
	var apart := {}
	var off: Array = []
	var bad := 0
	var none: Array = []
	for seed in range(from, from + n):
		var g := Gen.generate(seed, {"systems": 3 + seed % 4, "teams": 2 if seed % 5 else 4}, 6)
		var with: Array = g.systems.filter(func(s): return not GiantAsteroid.of(s).is_empty())
		if with.is_empty():
			none.append(seed)
			continue
		var s: Dictionary = with[0]
		var p: Vector3 = GiantAsteroid.of(s).pos
		var hops: Array = Gen._hops(g.systems.size(), g.lanes)
		var far: Array = g.systems.filter(func(h): return not h.homes.is_empty()).map(func(h): return int(hops[int(h.id)][int(s.id)]))
		var near := Gen.off_trip(Gen.trips(s), p)
		var wrong := ""
		if with.size() > 1:
			wrong = "more than one"
		elif not s.homes.is_empty():
			wrong = "in a home system"
		elif near < GiantAsteroid.REACH + 1500.0:
			wrong = "on a way people fly (%.1f km)" % (near / 1000.0)
		elif s.planets.any(func(pl): return p.distance_to(pl[0]) < float(pl[1]) + GiantAsteroid.REACH):
			wrong = "inside a world"
		if wrong != "":
			bad += 1
			print("GIANT WRONG  seed %d %s (%s): %s" % [seed, s.name, s.type, wrong])
		types[s.type] = int(types.get(s.type, 0)) + 1
		apart[far.max() - far.min()] = int(apart.get(far.max() - far.min(), 0)) + 1
		off.append(near / 1000.0)
	off.sort()
	print("GIANT  %d of %d galaxies have one; none: %s" % [off.size(), n, none])
	print("GIANT  by system type: %s" % types)
	print("GIANT  difference in jumps from the homes: %s" % apart)
	if not off.is_empty():
		print("GIANT  km to the nearest way: %.0f to %.0f, half within %.0f" % [off[0], off[-1], off[off.size() / 2]])
	print("GIANT %s" % ("PASS" if bad == 0 and not off.is_empty() else "FAILED"))
	quit(0 if bad == 0 else 1)
