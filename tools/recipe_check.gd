extends SceneTree
## Saved galaxies (GalaxyGen.to_recipe): a recipe, written to JSON and read
## back, gives the same galaxy to the last rock; changing one system's type or
## seed leaves the others alone.
## Run: GEN_SEEDS=6 godot --headless --path . -s tools/recipe_check.gd
const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")


## Everything a system holds, except what follows from its neighbours.
func _print_of(s: Dictionary) -> int:
	var c := s.duplicate()
	for k in ["info", "home_boost", "home_spares", "home_scout"]:
		c.erase(k)
	return hash(var_to_str(c))


func _init() -> void:
	var fails := 0
	var from := int(OS.get_environment("GEN_FROM"))
	var n := maxi(1, int(OS.get_environment("GEN_SEEDS")))
	for seed in range(from, from + n):
		var g := Gen.generate(seed, {"systems": 3 + seed % 3}, 6)
		var text := JSON.stringify(Gen.to_recipe(g, "test"))
		var rec: Dictionary = JSON.parse_string(text)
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
	print("RECIPE CHECK %s (%d fails)" % ["PASS" if fails == 0 else "FAIL", fails])
	quit(0 if fails == 0 else 1)
