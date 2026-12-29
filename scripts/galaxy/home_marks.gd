extends RefCounted
## Are the homes of a galaxy equal? Vision's marks (29 Dec 2026), in flight
## time and not kilometres, because homes differ in kind and size. The
## generator draws the homes again until they pass (galaxy_gen.gd), the guard
## counts them (tools/home_marks.gd). Never a rule in the match.

const GATE := 1.15    # Outpost to its nearest gate
const FIRST := 1.20   # Outpost to the first ore worth mining
const WORTH := 1.15   # what lies within NEAR_SECS of home
const WAY := 1.15     # own gate to the nearest enemy's Outpost
const NEAR_SECS := 180.0
const JUMP_SECS := 60.0
const FIRST_ORE := {"ferrite": 1500.0, "volatiles": 500.0}   # what a start needs (economy)
const VOLATILES_WORTH := 2.0   # against Ferrite

## The formula: the climb of a Dart's cruise and pulse, and what charging,
## turning in and the last stretch by hand take. Fitted to bot flights
## (--home-times); fit it again when cruise, dust or belts change.
const FORMULA := "29 Dec 2026, Dart, 160 legs on 22 maps"
const PLAIN := 30.0        # m/s without cruise
const CHARGE := 4.0
const LAST := 1500.0       # m flown by hand
const LAST_SECS := 15.0
const STEP := 0.25


## Seconds a Dart needs for `d` metres in a system of radius `R`.
static func fly(d: float, R: float) -> float:
	if d <= LAST:
		return d / PLAIN
	return _climb(d - LAST, 400.0, R)[0] + LAST_SECS


## How far a Dart gets from home in `secs`.
static func reach(secs: float, R: float) -> float:
	return float(_climb(INF, secs - LAST_SECS, R)[1]) + LAST


## [seconds, metres] of a cruise until it covers `d` or `secs` are over.
static func _climb(d: float, secs: float, R: float) -> Array:
	var big := maxf(1.0, R / 130000.0)
	var ease := 1.0 - exp(-0.8 * STEP)
	var t := 0.0
	var x := 0.0
	var v := 0.0
	while x < d and t < secs:
		var pt := t - CHARGE
		var m := 0.0
		if pt >= 0.0:
			var k := clampf((pt - 3.0) / 4.0, 0.0, 1.0)
			m = lerpf(8.0, 40.0, k * k)
			k = clampf((pt - 11.0) / 6.0, 0.0, 1.0)
			m = lerpf(m, 110.0 * big, k * k)
		v += (m * PLAIN - v) * ease
		x += v * STEP
		t += STEP
	return [t, x]


## Per team {gate, way} in seconds, from the layout alone. `at` = team -> Outpost.
static func layout(g: Dictionary, at: Dictionary) -> Array:
	var home := {}
	for s in g.systems:
		for t in s.homes:
			home[int(t)] = s
	var out := []
	for t in home:
		var s: Dictionary = home[t]
		var gate := INF
		for j in s.links:
			gate = minf(gate, fly((at[t] as Vector3).distance_to(s.jumps[j]), s.radius))
		var way := INF
		for e in home:
			if e != t and int(home[e].id) != int(s.id):
				way = minf(way, _way(g, s, home[e], at[e]))
		out.append({"team": t, "gate": gate, "way": way, "type": str(s.type), "R": float(s.radius)})
	return out


static func _way(g: Dictionary, a: Dictionary, b: Dictionary, base: Vector3) -> float:
	var done := {}
	var todo := []
	for j in a.links:
		todo.append([JUMP_SECS, int(j), int(a.id)])
	var least := INF
	while not todo.is_empty():
		todo.sort_custom(func(x, y): return x[0] < y[0])
		var c: Array = todo.pop_front()
		if done.has([c[1], c[2]]) or c[0] >= least:
			continue
		done[[c[1], c[2]]] = true
		var s: Dictionary = g.systems[c[1]]
		var from: Vector3 = s.jumps[c[2]]
		if int(s.id) == int(b.id):
			least = minf(least, c[0] + fly(from.distance_to(base), s.radius))
			continue
		for j in s.links:
			if int(j) != c[2]:
				todo.append([c[0] + fly(from.distance_to(s.jumps[j]), s.radius) + JUMP_SECS, int(j), int(s.id)])
	return least


## What lies within three minutes of an Outpost: rocks and gas.
static func worth(s: Dictionary, base: Vector3) -> float:
	var far := reach(NEAR_SECS, s.radius)
	var sum := 0.0
	for r in s.rocks:
		if (r[0] as Vector3).distance_to(base) <= far:
			sum += ore_worth(str(r[2]), float(r[3]))
	for c in s.gas:
		if (c[0] as Vector3).distance_to(base) <= far:
			sum += ore_worth(str(c[2]), float(c[3]))
	return sum


static func ore_worth(what: String, n: float) -> float:
	return n if what == "ferrite" else n * VOLATILES_WORTH if what == "volatiles" else 0.0


## Mean seconds to the first ore a start needs.
static func first(s: Dictionary, base: Vector3) -> float:
	var out := 0.0
	var all := 0.0
	for what in FIRST_ORE:
		var need: float = FIRST_ORE[what]
		all += need
		var rocks: Array = s.rocks.filter(func(r): return str(r[2]) == what).map(func(r): return [base.distance_to(r[0]), float(r[3])])
		rocks.sort_custom(func(a, b): return a[0] < b[0])
		var got := 0.0
		for r in rocks:
			var n := minf(r[1], need - got)
			if n <= 0.0:
				break
			got += n
			out += n * fly(r[0], s.radius)
		out += (need - got) * 300.0   # not there at all
	return out / all


static func ratio(m: Array, what: String) -> float:
	var v: Array = m.map(func(x): return float(x[what]))
	return float(v.max()) / maxf(float(v.min()), 0.001) if v.max() < INF else 1.0
