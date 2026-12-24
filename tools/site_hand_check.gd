extends SceneTree
## Landing sites chosen by hand (galaxy designer, landing_sites.gd): over many
## saved galaxies every world outside the homes takes the site or says why not,
## a choice comes back the same through a code, a choice that no longer fits is
## said, and "none" means none, without a dwarf planet standing in.
## godot --headless --path . -s tools/site_hand_check.gd   Env: SITE_SEEDS=n, SITE_FROM=first
const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")
const Lib := preload("res://scripts/galaxy/galaxy_lib.gd")
const Sites := preload("res://scripts/galaxy/landing_sites.gd")
const Edit := preload("res://scripts/galaxy/system_edit.gd")

var _fails := 0


func _say(t: String) -> void:
	_fails += 1
	printerr("SITE HAND FAIL " + t)


func _make(r: Dictionary) -> Dictionary:
	return Gen.generate(0, {"recipe": r.duplicate(true), "landing_sites": true}, 2)


func _init() -> void:
	var n := int(OS.get_environment("SITE_SEEDS")) if OS.has_environment("SITE_SEEDS") else 40
	var from := int(OS.get_environment("SITE_FROM"))
	var why := {}
	var took := 0
	var worst := 0
	for seed in range(from, from + n):
		var r := Lib.fresh(seed, 3 + seed % 3, 2 + seed % 3)
		var g := _make(r)
		var out: Array = g.systems.filter(func(s): return s.homes.is_empty())
		var pick: Array = []   # [system, world, where the base stands]
		for s in out:
			var t0 := Time.get_ticks_usec()
			var bases := Edit.bases(s)
			worst = maxi(worst, Time.get_ticks_usec() - t0)
			for k in bases:
				if bases[k][0] >= 0:
					took += 1
					pick.append([int(s.id), k, bases[k][0]])
				elif str(bases[k][1]) == "":
					_say("seed %d %s: world %d says nothing" % [seed, s.name, k])
				else:
					why[bases[k][1]] = int(why.get(bases[k][1], 0)) + 1
		if not pick.is_empty():
			var p: Array = pick[seed % pick.size()]
			var hand := Edit.with_place(r, p[0], "site", "", str(p[1]))
			var code := Lib.from_code(Lib.to_code(hand))
			if OS.has_environment("SITE_CODE"):   # for tools/galaxy_lan.sh
				print("CODE " + Lib.to_code(hand))
				quit()
				return
			if code[1] != "" or str(code[0].systems[p[0]].places.get("site", "")) != str(p[1]):
				_say("seed %d: the choice is lost in the code (%s)" % [seed, code[1]])
				continue
			var a := _make(hand)
			var b := _make(code[0])
			if var_to_str(a.systems.map(func(s): return s.sites)) != var_to_str(b.systems.map(func(s): return s.sites)):
				_say("seed %d: other sites after a code" % seed)
			var sites: Array = a.systems[p[0]].sites
			if sites.size() != 1 or int(sites[0].world) != p[2] or a.systems[p[0]].has("site_lost"):
				_say("seed %d %s: chose world %d, got %s" % [seed, a.systems[p[0]].name, p[1], sites])
			# The same world, dragged into the star: said, and another one or none.
			var burnt := Edit.with_place(hand, p[0], "worlds", str(p[1]), [0.01, 0.0, 1.0])
			var s: Dictionary = _make(burnt).systems[p[0]]
			var last: int = p[1]   # the chosen world and its moons
			while last + 1 < s.planets.size() and s.planets[last + 1][3] == "moon":
				last += 1
			var there: bool = s.sites.any(func(si): return int(si.world) >= p[1] and int(si.world) <= last)   # a moon may still be fit, or there is no star
			if there == s.has("site_lost") or s.has("site_lost") != SystemCheck.marks(s).any(func(m): return m.kind == "site_lost"):
				_say("seed %d %s (%s): a lost site is not said" % [seed, s.name, s.type])
			if s.sites.any(func(si): return (si.pos as Vector3).length() < Gen.star_reach(s)):
				_say("seed %d %s: a base in the star" % [seed, s.name])
		# None anywhere: no dwarf planet either; the homes keep theirs.
		var none := r
		for s in out:
			none = Edit.with_place(none, int(s.id), "site", "", "none")
		var e := _make(none)
		if not out.is_empty() and e.systems.any(func(s): return s.homes.is_empty() and (not s.sites.is_empty() or s.planets.any(func(p): return p[3] == "dwarf"))):
			_say("seed %d: sites taken away are still there" % seed)
		if e.systems.any(func(s): return s.sites.size() != s.homes.size()) != g.has("no_home_sites"):
			_say("seed %d: the homes lost their sites" % seed)
	for bad in ["cheese", "-1", "99999", 3, ["x"]]:
		if GalaxyLib.clean_places({"site": bad}, 3)[1] == "":
			_say("'%s' was taken" % str(bad))
	printerr("SITES by hand in %d galaxies: %d worlds can carry one; not: %s; slowest system %.0f ms" % [n, took, why, worst / 1000.0])
	printerr("SITE HAND CHECK %s" % ("PASS" if _fails == 0 else "FAIL (%d)" % _fails))
	quit(0 if _fails == 0 else 1)
