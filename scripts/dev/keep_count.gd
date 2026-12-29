extends SceneTree
## How many parts of one of our ships stand at the same place in another:
##   godot --headless --path . -s res://scripts/dev/keep_count.gd
func _init() -> void:
	_go.call_deferred()


func _go() -> void:
	var lib = load("res://scripts/builder/design_lib.gd")
	var econ = load("res://scripts/economy/econ_defs.gd")
	for pair in [["Dart", "Ranger"], ["Wayfarer", "Ranger"], ["Ranger", "Lancer"], ["Ranger", "Ward Ranger"], ["Ranger", "Vanguard"], ["Lancer", "Vanguard"], ["Vanguard", "Citadel"]]:
		var a: Dictionary = lib.flying(lib.get_design(pair[0]))
		var b: Dictionary = lib.flying(lib.get_design(pair[1]))
		var there := {}
		for c in b.cells:
			there["%s %d %d %d %d" % [c[0], c[1], c[2], c[3], int(c[6]) % 2]] = true
		var kept: Array = a.cells.filter(func(c): return there.has("%s %d %d %d %d" % [c[0], c[1], c[2], c[3], int(c[6]) % 2]))
		var plain: int = kept.filter(func(c): return c[0] in ["hull", "armor"]).size()
		var v := 0.0
		for c in kept:
			v += econ.value_of(econ.part_cost(c[0]))
		# Free moves (vision, 29 Dec): what goes and what comes of the same kind and size.
		var stays := {}
		for c in kept:
			stays["%s %d %d %d %d" % [c[0], c[1], c[2], c[3], int(c[6]) % 2]] = true
		var comes := {}
		for c in b.cells:
			if not stays.has("%s %d %d %d %d" % [c[0], c[1], c[2], c[3], int(c[6]) % 2]):
				comes[c[0]] = int(comes.get(c[0], 0)) + 1
		var moved := []
		for c in a.cells:
			if not stays.has("%s %d %d %d %d" % [c[0], c[1], c[2], c[3], int(c[6]) % 2]) and int(comes.get(c[0], 0)) > 0:
				comes[c[0]] -= 1
				moved.append(c[0])
		var mv := 0.0
		for t in moved:
			mv += econ.value_of(econ.part_cost(t))
		print("MOVES %s in %s: %d stay, %d move (value %d), %d are lost; to pay %d of %d; yard %d s" % [pair[0], pair[1], kept.size(), moved.size(), mv, a.cells.size() - kept.size() - moved.size(),
			econ.design_value(b) - v - mv, econ.design_value(b), econ.print_time(econ.design_value(b) - v)])
		print("KEEPS %s in %s: %d of %d parts (%d of them hull or armour, the rest %s), value %d of %d; the new parts cost %d of %d" % [pair[0], pair[1], kept.size(), a.cells.size(), plain,
			kept.filter(func(c): return not c[0] in ["hull", "armor"]).map(func(c): return c[0]), v, econ.design_value(a), econ.design_value(b) - v, econ.design_value(b)])
	quit()
