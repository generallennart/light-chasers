extends SceneTree
## Counts how many maps give every team the same start, by vision's marks of
## 29 Dec 2026, in flight time: gate, first ore, ore near home, way to the enemy.
##   HOME_SEEDS=60 HOME_FROM=1 HOME_TEAMS=2 godot --headless --path . -s tools/home_marks.gd
const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")
const GATE := 1.15
const FIRST := 1.20
const WORTH := 1.15
const WAY := 1.15
const NEAR_SECS := 180.0
const JUMP_SECS := 60.0


## Seconds a Dart needs for `d` m in a system of radius `R`: cruise charge, the
## pulse's climb (galaxy.cruise_mult), fitted to 160 flown legs (spread 25 %).
static func fly(d: float, R: float) -> float:
	if d <= 1500.0:
		return d / 30.0
	var big := maxf(1.0, R / 130000.0)
	var t := 0.0
	var x := 0.0
	var v := 0.0
	while x < d - 1500.0 and t < 400.0:
		var pt := t - 4.0
		var m := 0.0
		if pt >= 0.0:
			var k := clampf((pt - 3.0) / 4.0, 0.0, 1.0)
			m = lerpf(8.0, 40.0, k * k)
			var k2 := clampf((pt - 11.0) / 6.0, 0.0, 1.0)
			m = lerpf(m, 110.0 * big, k2 * k2)
		v += (m * 30.0 - v) * (1.0 - exp(-0.8 * 0.25))
		x += v * 0.25
		t += 0.25
	return t + 15.0


static func _ratio(v: Array) -> float:
	return v.max() / maxf(v.min(), 0.001)


## Per team: {gate, first, worth, way}
static func measure(g: Dictionary, teams: int) -> Array:
	var out := []
	var home := {}
	for s in g.systems:
		for t in s.homes:
			home[int(t)] = s
	for t in teams:
		var s: Dictionary = home[t]
		var o: Vector3 = s.outposts[t]
		var R := Gen.radius_of(s)
		var gate := INF
		for j in s.links:
			gate = minf(gate, fly(o.distance_to(s.jumps[j]), R))
		var first := 0.0
		for what in [["ferrite", 1500.0], ["volatiles", 500.0]]:
			var rocks: Array = s.rocks.filter(func(r): return r[2] == what[0]).map(func(r): return [o.distance_to(r[0]), float(r[3])])
			rocks.sort_custom(func(a, b): return a[0] < b[0])
			var got := 0.0
			var sum := 0.0
			for r in rocks:
				if got >= what[1]:
					break
				var n := minf(r[1], what[1] - got)
				got += n
				sum += n * fly(r[0], R)
			sum += (what[1] - got) * 300.0   # not there at all
			first += sum / what[1] * (0.7 if what[0] == "ferrite" else 0.3)
		var worth := 0.0
		for r in s.rocks:
			if str(r[2]) != "strange_matter" and fly(o.distance_to(r[0]), R) <= NEAR_SECS:
				worth += float(r[3]) * (2.0 if str(r[2]) == "volatiles" else 1.0)
		# To the nearest enemy's Outpost from its own gate: every leg by the way of the lanes.
		var way := INF
		for e in teams:
			if e != t:
				way = minf(way, _way(g, s, home[e], e))
		out.append({"gate": gate, "first": first, "worth": worth, "way": way, "type": s.type, "R": R})
	return out


static func _way(g: Dictionary, a: Dictionary, b: Dictionary, e: int) -> float:
	var best := {}
	var todo := []
	for j in a.links:
		todo.append([JUMP_SECS, int(j), int(a.id)])
	var least := INF
	while not todo.is_empty():
		todo.sort_custom(func(x, y): return x[0] < y[0])
		var c: Array = todo.pop_front()
		if best.has([c[1], c[2]]):
			continue
		best[[c[1], c[2]]] = c[0]
		var s: Dictionary = g.systems[c[1]]
		if not s.jumps.has(c[2]):
			continue
		var at: Vector3 = s.jumps[c[2]]
		if int(s.id) == int(b.id):
			least = minf(least, c[0] + fly(at.distance_to(s.outposts[e]), Gen.radius_of(s)))
			continue
		for j in s.links:
			if int(j) != c[2]:
				todo.append([c[0] + fly(at.distance_to(s.jumps[j]), Gen.radius_of(s)) + JUMP_SECS, int(j), int(s.id)])
	return least


static func marks(m: Array) -> Dictionary:
	var r := {}
	for k in ["gate", "first", "worth", "way"]:
		r[k] = _ratio(m.map(func(x): return x[k]))
	r["no_best"] = not range(m.size()).any(func(i): return range(m.size()).all(func(j): return i == j or (m[i].gate < m[j].gate and m[i].first < m[j].first and m[i].way < m[j].way)))
	r["ok"] = r.gate <= GATE and r.first <= FIRST and r.worth <= WORTH and r.way <= WAY and r.no_best
	return r


func _init() -> void:
	var n := int(OS.get_environment("HOME_SEEDS")) if OS.has_environment("HOME_SEEDS") else 60
	var from := int(OS.get_environment("HOME_FROM")) if OS.has_environment("HOME_FROM") else 1
	var teams := int(OS.get_environment("HOME_TEAMS")) if OS.has_environment("HOME_TEAMS") else 2
	var ok := {"gate": 0, "first": 0, "worth": 0, "way": 0, "no_best": 0, "ok": 0}
	for sd in range(from, from + n):
		var g: Dictionary = Gen.generate(sd, {"teams": teams}, 2)
		var m := measure(g, teams)
		var r := marks(m)
		ok.gate += int(r.gate <= GATE)
		ok.first += int(r.first <= FIRST)
		ok.worth += int(r.worth <= WORTH)
		ok.way += int(r.way <= WAY)
		ok.no_best += int(r.no_best)
		ok.ok += int(r.ok)
		print("MARKS %d teams map %d %s gate %.2f first ore %.2f ore near %.2f way %.2f | %s" % [teams, sd, "ok  " if r.ok else "MISS", r.gate, r.first, r.worth, r.way,
			" / ".join(m.map(func(x): return "%s %d: %d s, %d s, %d, %d s" % [x.type, int(x.R / 1000.0), int(x.gate), int(x.first), int(x.worth), int(x.way)]))])
	print("MARKS SUM %d teams, %d maps: gate %d, first ore %d, ore near %d, way %d, nobody best in all %d, all marks %d" % [teams, n, ok.gate, ok.first, ok.worth, ok.way, ok.no_best, ok.ok])
	quit()
