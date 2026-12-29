extends RefCounted
## Are the homes of a galaxy equal? Vision's marks (29 Dec 2026), in flight
## time and not kilometres, because homes differ in kind and size. The
## generator draws the homes again until they pass (galaxy_gen.gd), the guard
## counts them (tools/home_marks.gd). Never a rule in the match.

const GATE := 1.15    # Outpost to its nearest gate
const FIRST := 1.20   # Outpost to the first ore worth mining
const WORTH := 1.15   # what lies within NEAR_SECS of home
const EACH := 1.15    # Ferrite and Volatiles each on its own (economy: no Volatiles, no prints)
const WAY := 1.15     # own gate to the nearest enemy's Outpost
const NEAR_SECS := 180.0
const JUMP_SECS := 60.0
const FIRST_ORE := {"ferrite": 1500.0, "volatiles": 500.0}   # what a start needs (economy)
const VOLATILES_WORTH := 2.0   # against Ferrite

## The formula: seconds of a Dart for the clear way round clouds and star, fitted
## to bot flights (--home-times): 8 s to get going, then the more slowly the longer,
## and quicker in a big system, where a cruise climbs higher. Right by size class
## within 3 %, for one single flight within 13 %. Fit it again when cruise, dust
## or belts change.
const FORMULA := "29 Dec 2026, Dart, 216 legs on 18 maps, 8 + 3.15 * km^0.907 * R^-0.449"
const START := 8.0
const DETOUR := 1.6        # clear way against straight line, as long as only the layout is known


## Seconds for a clear way of `d` metres in a system of radius `R` (m).
static func fly(d: float, R: float) -> float:
	return START + 3.15 * pow(maxf(d, 1.0) / 1000.0, 0.907) * pow(R / 1000.0, -0.449)


## How long a clear way a Dart covers in `secs`.
static func reach(secs: float, R: float) -> float:
	return 1000.0 * pow(maxf(secs - START, 0.0) / 3.15 * pow(R / 1000.0, 0.449), 1.0 / 0.907)


static func straight(_s: Dictionary, a: Vector3, b: Vector3) -> float:
	return a.distance_to(b) * DETOUR


## Per team {gate, way} in seconds. `at` = team -> Outpost, `length` = how long
## the clear way is: (system, from, to) -> metres.
static func ways(g: Dictionary, at: Dictionary, length: Callable) -> Array:
	var home := {}
	for s in g.systems:
		for t in s.homes:
			home[int(t)] = s
	var out := []
	for t in home:
		var s: Dictionary = home[t]
		var gate := INF
		for j in s.links:
			gate = minf(gate, fly(length.call(s, at[t], s.jumps[j]), s.radius))
		var way := INF
		for e in home:
			if e != t and int(home[e].id) != int(s.id):
				way = minf(way, _way(g, s, home[e], at[e], length))
		out.append({"team": t, "gate": gate, "way": way, "type": str(s.type), "R": float(s.radius)})
	return out


static func _way(g: Dictionary, a: Dictionary, b: Dictionary, base: Vector3, length: Callable) -> float:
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
			least = minf(least, c[0] + fly(length.call(s, from, base), s.radius))
			continue
		for j in s.links:
			if int(j) != c[2]:
				todo.append([c[0] + fly(length.call(s, from, s.jumps[j]), s.radius) + JUMP_SECS, int(j), int(s.id)])
	return least


## What lies within three minutes of an Outpost: rocks and gas.
static func worth(s: Dictionary, base: Vector3) -> float:
	var far := reach(NEAR_SECS, s.radius)
	var sum := 0.0
	for r in s.rocks:
		if (r[0] as Vector3).distance_to(base) * DETOUR <= far:
			sum += ore_worth(str(r[2]), float(r[3]))
	for c in s.gas:
		if (c[0] as Vector3).distance_to(base) * DETOUR <= far:
			sum += ore_worth(str(c[2]), float(c[3]))
	return sum


## One material alone.
static func held(s: Dictionary, base: Vector3, what: String) -> float:
	var far := reach(NEAR_SECS, s.radius)
	var sum := 0.0
	for r in s.rocks + s.gas:
		if str(r[2]) == what and (r[0] as Vector3).distance_to(base) * DETOUR <= far:
			sum += float(r[3])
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
			out += n * fly(r[0] * DETOUR, s.radius)
		out += (need - got) * 300.0   # not there at all
	return out / all


static func ratio(m: Array, what: String) -> float:
	var v: Array = m.map(func(x): return float(x[what]))
	return float(v.max()) / maxf(float(v.min()), 0.001) if v.max() < INF else 1.0


## Too egregious (G, 29 Dec 2026: "Homes may begin [with] some advantages if they
## arent too egregious"; vision's numbers, provisional): one home better than
## another by more than a quarter in any one of the three, or by more than 15 % in
## all three at once. Below that homes may differ. `m` = per team {gate, first,
## worth}; "" = fine, else what is wrong.
const TOO_MUCH := 1.25
const TOO_MUCH_ALL := 1.15

static func egregious(m: Array) -> String:
	for a in m:
		for b in m:
			var by := {"gate": lead(b.gate, a.gate), "first ore": lead(b.first, a.first), "ore near": lead(a.worth, b.worth)}
			for k in by:
				if by[k] > TOO_MUCH:
					return "team %d is %d %% better than team %d in %s" % [a.team, roundi((by[k] - 1.0) * 100.0), b.team, k]
			if by.values().all(func(x): return x > TOO_MUCH_ALL):
				return "team %d is over 15 %% better than team %d in all three" % [a.team, b.team]
	return ""


static func lead(more: float, less: float) -> float:
	return 1.0 if more == less else more / maxf(less, 0.001)
