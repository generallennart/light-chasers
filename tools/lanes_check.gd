extends SceneTree
## Fair lanes (vision 28 Dec 2026): with three and four teams every home has as
## many gates as the others, the same jumps to the nearest Exchange and to the
## nearest enemy, the same way from its Outpost to each gate; lanes of one kind
## are equally long within a tenth. Two teams keep the maps they had.
## Run: LANE_SEEDS=30 godot --headless --path . -s tools/lanes_check.gd
const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")
const ST := preload("res://scripts/galaxy/system_types.gd")
## Two teams: lanes, homes and places on the galaxy map of seeds 0 to 19 with
## 3, 4 and 5 systems. Only a wanted change of those maps may change this.
const TWO_TEAMS := 3452214580

var fails := 0


func _fail(text: String) -> void:
	print("FAIL ", text)
	fails += 1


func _same(values: Array) -> bool:
	return values.all(func(v): return v == values[0])


func _within(values: Array, share: float) -> bool:
	return values.is_empty() or float(values.max()) <= float(values.min()) * (1.0 + share)


func _check(seed: int, teams: int, systems: int) -> Dictionary:
	var g := Gen.generate(seed, {"teams": teams, "systems": systems}, 6)
	var at := "seed %d, %d teams, %d systems" % [seed, teams, g.systems.size()]
	var hops := Gen._hops(g.systems.size(), g.lanes)
	var homes: Array = g.systems.filter(func(s): return not s.homes.is_empty())
	homes.sort_custom(func(a, b): return int(a.homes[0]) < int(b.homes[0]))
	if homes.size() != teams:
		_fail("%s: %d homes" % [at, homes.size()])
	if not _same(homes.map(func(s): return s.links.size())):
		_fail("%s: gates %s" % [at, homes.map(func(s): return s.links.size())])
	var to_enemy: Array = homes.map(func(s): return homes.filter(func(o): return o != s).map(func(o): return int(hops[s.id][o.id])).min())
	if not _same(to_enemy):
		_fail("%s: jumps to the nearest enemy %s" % [at, to_enemy])
	var shops: Array = g.systems.filter(func(s): return s.merchant)
	if not shops.is_empty():
		var to_shop: Array = homes.map(func(s): return shops.map(func(o): return int(hops[s.id][o.id])).min())
		if not _same(to_shop):
			_fail("%s: jumps to the nearest Exchange %s" % [at, to_shop])
	elif g.systems.size() > teams:
		_fail("%s: no Exchange" % at)
	for k in homes.map(func(s): return s.links.size()).min():
		var ways: Array = homes.map(func(s): return (s.outposts[s.homes[0]] as Vector3).distance_to(s.jumps[s.links[k]]) / Gen.radius_of(s))
		if float(ways.max()) - float(ways.min()) > 0.3:
			_fail("%s: way from the Outpost to gate %d, in system radii %s" % [at, k, ways])
		if g.systems.size() > teams and not _same(homes.map(func(s): return g.systems[s.links[k]].homes.is_empty())):
			_fail("%s: gate %d leads some to a free system and some to an enemy" % [at, k])
	if g.systems.size() > teams:
		var to_free: Array = []
		var between: Array = []
		for l in g.lanes:
			(between if not g.systems[l[0]].homes.is_empty() and not g.systems[l[1]].homes.is_empty() else to_free).append(l[2])
		if not _within(to_free, 0.11) or not _within(between, 0.11):   # lengths are rounded to 0.1
			_fail("%s: lanes to free systems %s, between homes %s" % [at, to_free, between])
		if not Gen.cool_fair(g):
			_fail("%s: no usable thing as near to every home" % at)
		var free: Array = g.systems.filter(func(s): return s.homes.is_empty())
		if g.systems.size() == 5 and free.all(func(s): return ST.hostility(s.type) >= 4):
			_fail("%s: everybody's way leads through %s" % [at, free.map(func(s): return s.type)])
		for s in free:
			var ang: Array = s.jumps.values().map(func(j): return atan2(j.z, j.x))
			for i in ang.size():
				for j in i:
					if absf(angle_difference(ang[i], ang[j])) < deg_to_rad(60.0):
						_fail("%s: two gates of %s lie %.0f degrees apart" % [at, s.name, rad_to_deg(absf(angle_difference(ang[i], ang[j])))])
	return g


func _init() -> void:
	var two: Array = []
	for seed in 20:
		for n in [3, 4, 5]:
			var g := Gen.generate(seed, {"teams": 2, "systems": n, "layout_only": true}, 4)
			two.append([g.lanes, g.systems.map(func(s): return [s.homes, s.links, s.ly])])
	var now := hash(var_to_str(two))
	print("two teams' maps: ", now)
	if now != TWO_TEAMS:
		_fail("the maps for two teams have changed (%d, were %d)" % [now, TWO_TEAMS])
	var seeds := int(OS.get_environment("LANE_SEEDS")) if OS.get_environment("LANE_SEEDS") != "" else 30
	var beside := {}   # four teams: who borders on team 0
	for seed in seeds:
		for c in [[3, 0], [3, 4], [4, 0], [3, 3], [4, 4]]:
			var g := _check(seed, c[0], c[1])
			if c[1] == 0 and g.systems.size() != 5:
				_fail("%d teams get %d systems" % [c[0], g.systems.size()])
			if c == [4, 0]:
				var home: Dictionary = g.systems.filter(func(s): return 0 in s.homes)[0]
				for to in home.links:
					for t in g.systems[to].homes:
						beside[t] = int(beside.get(t, 0)) + 1
	print("neighbour of team 1, how often: ", beside)
	if seeds >= 20 and beside.size() < 3:
		_fail("team 1 never borders on one of the others")
	print("LANES CHECK %s (%d seeds, %d faults)" % ["PASSED" if fails == 0 else "FAILED", seeds, fails])
	quit(1 if fails > 0 else 0)
