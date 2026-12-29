extends SceneTree
## Guard: has every team of a generated map an equal start? Marks and formula
## are in scripts/galaxy/home_marks.gd. Ends with 1 when a map misses.
##   HOME_SEEDS=60 HOME_FROM=1 HOME_TEAMS=2 godot --headless --path . -s tools/home_marks.gd
const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")
const HomeMarks := preload("res://scripts/galaxy/home_marks.gd")


func _env(what: String, plain: int) -> int:
	return int(OS.get_environment(what)) if OS.has_environment(what) else plain


var _free := {}


## The clear way's length, as a pilot is led.
func _clear(s: Dictionary, a: Vector3, b: Vector3) -> float:
	if not _free.has(s.id):
		_free[s.id] = Gen.clear_way_free(s)
	var sum := 0.0
	var at := a
	for p in Gen.clear_way(s, a, b, _free[s.id]) + [b]:
		sum += at.distance_to(p)
		at = p
	return sum


func _init() -> void:
	var n := _env("HOME_SEEDS", 60)
	var from := _env("HOME_FROM", 1)
	var teams := _env("HOME_TEAMS", 2)
	var sum := {"gate": 0, "first": 0, "worth": 0, "way": 0, "ferrite": 0, "volatiles": 0, "level": 0, "ok": 0}
	var marks := {"gate": HomeMarks.GATE, "first": HomeMarks.FIRST, "worth": HomeMarks.WORTH, "way": HomeMarks.WAY, "ferrite": HomeMarks.EACH, "volatiles": HomeMarks.EACH}
	print("MARKS formula: ", HomeMarks.FORMULA)
	for sd in range(from, from + n):
		_free.clear()
		var t0 := Time.get_ticks_msec()
		var g: Dictionary = Gen.generate(sd, {"teams": teams}, 2)
		var ms := Time.get_ticks_msec() - t0
		var at := {}
		for s in g.systems:
			at.merge(s.get("outposts", {}))
		var m := HomeMarks.ways(g, at, _clear)
		for x in m:
			for s in g.systems:
				if x.team in s.homes:
					x["first"] = HomeMarks.first(s, at[x.team])
					x["worth"] = HomeMarks.worth(s, at[x.team])
					for what in HomeMarks.FIRST_ORE:
						x[what] = HomeMarks.held(s, at[x.team], what)
		var ok := true
		var said := ""
		for k in marks:
			var r := HomeMarks.ratio(m, k)
			ok = ok and r <= marks[k]
			sum[k] += int(r <= marks[k])
			said += " %s %.2f" % [k, r]
		# Nobody is better placed in all three ways.
		var level: bool = not m.any(func(a): return m.all(func(b): return a == b or (a.gate < b.gate * 0.98 and a.first < b.first * 0.98 and a.way < b.way * 0.98)))
		sum.level += int(level)
		ok = ok and level
		sum.ok += int(ok)
		print("MARKS %d teams map %d %s%s%s | %s | %d ms" % [teams, sd, "ok  " if ok else "MISS", said, "" if level else " ONE BEST IN ALL",
			" / ".join(m.map(func(x): return "%s %d: %d s, %d s, %d, %d s" % [x.type, int(x.R / 1000.0), int(x.gate), int(x.first), int(x.worth), int(x.way)])), ms])
	print("MARKS SUM %d teams, %d maps: gate %d, first ore %d, ore near %d (Ferrite %d, Volatiles %d), way %d, nobody best in all %d, all marks %d" % [teams, n, sum.gate, sum.first, sum.worth, sum.ferrite, sum.volatiles, sum.way, sum.level, sum.ok])
	quit(0 if sum.ok == n else 1)
