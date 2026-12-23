extends SceneTree
## Saved galaxies (GalaxyGen.to_recipe): a recipe, written to JSON and read
## back, gives the same galaxy to the last rock; changing one system's type or
## seed leaves the others alone.
## Run: GEN_SEEDS=6 godot --headless --path . -s tools/recipe_check.gd
const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")
const Lib := preload("res://scripts/galaxy/galaxy_lib.gd")


## Everything a system holds, except what follows from its neighbours.
func _print_of(s: Dictionary) -> int:
	var c := s.duplicate()
	for k in ["info", "home_boost", "home_spares", "home_scout"]:
		c.erase(k)
	return hash(var_to_str(c))


## Damaged and hostile recipes are refused with a reason, never crash.
func _refuses() -> int:
	var good := Gen.to_recipe(Gen.generate(3, {"systems": 4}, 6))
	var bad := 0
	var cases := {
		"nothing": func(r): r.clear(),
		"no systems": func(r): r.systems = [],
		"nine systems": func(r): r.systems = r.systems + r.systems + r.systems,
		"unknown type": func(r): r.systems[0].type = "cheese",
		"system is text": func(r): r.systems[1] = "x",
		"lone hole": func(r): r.systems[1].type = "lone_bh",
		"place is text": func(r): r.systems[1].ly = ["a", {}],
		"same place": func(r): r.systems[1].ly = r.systems[0].ly,
		"lane out of range": func(r): r.lanes.append([0, 77]),
		"lane is text": func(r): r.lanes.append("x"),
		"cut off": func(r): r.lanes = [[0, 1]],
		"deadly home": func(r): r.systems[r.homes[0]].type = "blackhole",
		"home out of range": func(r): r.homes[0] = 9,
		"one team": func(r): r.homes = [0],
		"newer": func(r): r.v = 99}
	if Lib.clean(JSON.parse_string(JSON.stringify(good)))[1] != "":
		print("FAIL a good recipe was refused"); bad += 1
	for k in cases:
		var r: Dictionary = good.duplicate(true)
		cases[k].call(r)
		var said: String = Lib.clean(r)[1]
		if said == "":
			print("FAIL '%s' was taken" % k); bad += 1
		else:
			print("refused %s: %s" % [k, said])
	for t in ["", "LCG1:", "LCG1:50:AAAA", "LCG9:10:AAAA", Lib.to_code(good).left(120), "LCG1:999999999:AAAA"]:
		if Lib.from_code(t)[1] == "":
			print("FAIL code '%s' was taken" % t.left(20)); bad += 1
	for v in [null, 5, "x", [], {"systems": 3}]:
		if Lib.clean(v)[1] == "":
			print("FAIL %s was taken" % str(v)); bad += 1
	return bad


func _init() -> void:
	if OS.has_environment("RECIPE_CODE"):   # only a code (tools/galaxy_lan.sh)
		print("CODE ", Lib.to_code(Gen.to_recipe(Gen.generate(int(OS.get_environment("GEN_FROM")), {"systems": 4}, 6), "LAN test")))
		quit()
		return
	var fails := 0
	var from := int(OS.get_environment("GEN_FROM"))
	var n := maxi(1, int(OS.get_environment("GEN_SEEDS")))
	for seed in range(from, from + n):
		var g := Gen.generate(seed, {"systems": 3 + seed % 3}, 6)
		# Through a file and through a code, as players do.
		var said := Lib.save(Gen.to_recipe(g), "Check %d" % seed)
		var loaded := Lib.load_named("Check %d" % seed)
		var text := Lib.to_code(loaded[0])
		var coded := Lib.from_code("have a look: %s !" % text)
		if said != "" or loaded[1] != "" or coded[1] != "" or not "Check %d" % seed in Lib.names():
			print("FAIL seed %d save/load/code: %s | %s | %s" % [seed, said, loaded[1], coded[1]]); fails += 1
			continue
		Lib.remove("Check %d" % seed)
		var rec: Dictionary = coded[0]
		var g2 := Gen.generate(999, {"systems": 4, "recipe": rec, "avoid_cool": "x"}, 2)
		g.erase("pick_swaps")   # a note for testers, not part of the galaxy
		var same := var_to_str(g) == var_to_str(g2)
		if not same:
			fails += 1
			for s in g.systems:
				for k in s:
					if var_to_str(s[k]) != var_to_str(g2.systems[int(s.id)].get(k)):
						print("FAIL seed %d %s %s: %s differs: %s | %s" % [seed, s.name, s.type, k, var_to_str(s[k]).left(90).replace("\n", " "), var_to_str(g2.systems[int(s.id)].get(k)).left(90).replace("\n", " ")])
			for k in g:
				if k != "systems" and var_to_str(g[k]) != var_to_str(g2.get(k)):
					print("FAIL seed %d galaxy %s differs" % [seed, k])
		# Another type and seed for one neutral system.
		var pick := -1
		for s in g.systems:
			if s.homes.is_empty():
				pick = int(s.id)
		if pick >= 0:
			rec.systems[pick].type = "rich" if g.systems[pick].type != "rich" else "dwarf"
			rec.systems[pick].seed = 4242
			rec.systems[pick].name = "Edited"
			var g3 := Gen.generate(1, {"recipe": rec}, 2)
			if g3.systems[pick].type == g.systems[pick].type or g3.systems[pick].name != "Edited":
				print("FAIL seed %d the edited system did not change" % seed); fails += 1
			for s in g.systems:
				if int(s.id) != pick and g.wormholes.is_empty() and _print_of(s) != _print_of(g3.systems[int(s.id)]):
					fails += 1
					for k in s:
						if var_to_str(s[k]) != var_to_str(g3.systems[int(s.id)].get(k)) and not k in ["info"]:
							print("FAIL seed %d editing system %d changed %s of %s" % [seed, pick, k, s.name])
		print("RECIPE seed %d: %d systems, %d bytes, %s" % [seed, g.systems.size(), text.length(), "same" if same else "DIFFERS"])
	fails += _refuses()
	print("RECIPE CHECK %s (%d fails)" % ["PASS" if fails == 0 else "FAIL", fails])
	quit(0 if fails == 0 else 1)
