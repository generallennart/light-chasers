class_name PureFields
extends RefCounted
## One ore field per team outside the homes holds pure metal: what is cut there comes
## aboard refined (specs/pure-metal-plan.md, economy's EconDefs.is_pure). Here only WHERE:
## equally far for every team by the clear way from its own gate, equally much in each, never
## where a crew cannot stay beside its rocks. The generator calls add() once a galaxy.
##
## The field carries s.pockets[n].pure and .team_gates (the systems whose gate it is nearest
## to); galaxy.gd hands pure on to its rocks as arena.rock_info[k].pure.

const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")
const LandingSites := preload("res://scripts/galaxy/landing_sites.gd")

const EVEN := 1.15               # the farthest team's way over the nearest one's, at most
const NEAR := [0.35, 30000.0]    # of the system's radius or m, the smaller: nearer a gate one needs no post
const MOST := 1.1                # of the radius: farther nobody comes
const WAY_BEST := 0.65
const FAR := 60000.0             # m: what lies farther than this counts against a field, for a hold full takes long home
const FROM_GATE := 5500.0        # a post beside the field keeps 3.5 km from a gate or an Exchange
const FROM_STAR := 1.35          # star_reach()es
const FROM_WAKE := 16000.0       # a sleeping star would light it up
const SKY := 900.0               # m round it without cloud, belt or storm: the ground a post stands on
const TRIES := 60                # spots tried when no field lies fairly, up to ROUNDS times
const ROUNDS := 5
const WORTH := 6000.0            # what one field holds, Ferrite is 1 (economy's to set)
const MATERIAL := ["ferrite", "volatiles"]
## Nobody settles there: space itself harms or tears, or the star does and leaves no shade.
const NEVER := ["strange", "tangle", "pulsar", "magnetar", "black_widow", "lbv", "microquasar", "devourer", "merging_bh",
	"binary_bh", "lone_bh", "white_hole", "tzo"]
## Every few minutes the star burns whoever is not behind something.
const SHADE := ["cataclysmic", "flare"]
const SHADE_R := 60.0            # m, radius of the rocks to hide a Prospector behind
const SHADE_ROCKS := 3


static func wanted(settings: Dictionary) -> bool:
	return bool(settings.get("pure_fields", true)) and not "--no-pure" in OS.get_cmdline_user_args()


## Returns {fields, uneven, moved} for the counting tool; {} when the galaxy has none.
static func add(g: Dictionary, seed_value: int) -> Dictionary:
	var homes: Array = g.systems.filter(func(x): return not x.homes.is_empty()).map(func(x): return int(x.id))
	if homes.size() < 2:
		return {}
	for w in g.get("wormholes", []):
		for end in [["a", "pos_a"], ["b", "pos_b"]]:
			g.systems[int(w[end[0]])].get_or_add("_mouths", []).append(w[end[1]])
	var best := _choose(g, homes, seed_value)
	for s in g.systems:
		s.erase("_mouths")
	if best.is_empty():
		return {}
	# One metal for all, or one team's field would be worth another's twice.
	var first: Dictionary = best.fields[0]
	var mat: String = first.s.pockets[first.n].material
	for f in best.fields:
		_make(f, mat)
	g["pure"] = best.fields.map(func(f): return [int(f.s.id), int(f.n)])
	return best


static func _choose(g: Dictionary, homes: Array, seed_value: int) -> Dictionary:
	var best := {}
	for s in g.systems:
		if s.homes.is_empty():
			var got := _in_system(s, homes, seed_value)
			if not got.is_empty() and (best.is_empty() or got.cost < best.cost):
				best = got
	return best if not best.is_empty() else _apart(g, homes, seed_value)


## All teams share one system: the fields of it that lie best, or {}.
static func _in_system(s: Dictionary, homes: Array, seed_value: int) -> Dictionary:
	var gates: Array = s.jumps.keys().filter(func(k): return int(k) in homes)
	if not may(s) or gates.size() < homes.size():
		return {}
	var free := Gen.clear_way_free(s)
	var spots := _fields(s, gates, free)
	var got := _pick(s, gates, spots)
	if got.is_empty() and not s.has("places"):
		# No field lies fairly: the nearest ones move to where they would.
		for round in ROUNDS:
			spots.append_array(_tried(s, gates, free, hash([seed_value, round])))
			got = _pick(s, gates, spots)
			if not got.is_empty():
				break
	return got


## No system touches every home: each team has a field in a neutral system beside its own.
static func _apart(g: Dictionary, homes: Array, seed_value: int) -> Dictionary:
	var all: Array = []   # {s, n, at, to: {home id: way}}
	for s in g.systems:
		if not s.homes.is_empty() or not may(s):
			continue
		var gates: Array = s.jumps.keys().filter(func(k): return int(k) in homes)
		if gates.is_empty():
			continue
		var free := Gen.clear_way_free(s)
		var spots := _fields(s, gates, free)
		if not s.has("places"):
			spots.append_array(_tried(s, gates, free, seed_value))
		for q in spots:
			var to := {}
			for i in gates.size():
				to[int(gates[i])] = q.ways[i]
			if q.ways.min() > least_way(s) and q.ways.min() < Gen.radius_of(s) * MOST:
				all.append({"s": s, "n": q.n, "at": q.at, "to": to})
	# Starting from every field of the first team, the others take the one most like it.
	var top := {}
	for want in all.filter(func(q): return q.to.has(homes[0])):
		var set_: Array = [want]
		var goal: float = want.to[homes[0]]
		for k in range(1, homes.size()):
			var h: int = homes[k]
			if set_.any(func(o): return absf(o.to.get(h, INF) - goal) < goal * 0.07):
				continue   # one of these lies as far for them too
			var near := {}
			var least := goal * 0.12
			for q in all:
				if not q.to.has(h) or set_.any(func(o): return o.s.id == q.s.id and ((o.at as Vector3).distance_to(q.at) < 3000.0 or q.n >= 0 and o.n == q.n)):
					continue
				var off: float = absf(q.to[h] - goal) + goal * 0.05 * float(q.n < 0)
				if off < least:
					least = off
					near = q
			if near.is_empty():
				break
			set_.append(near)
		var ways: Array = homes.map(func(h): return set_.map(func(q): return q.to.get(h, INF)).min())
		if ways.max() == INF or ways.max() / ways.min() > EVEN:
			continue
		var cost: float = _cost(want.s, ways.max() / ways.min(), ways.max(), set_.filter(func(q): return q.n < 0).size())
		if top.is_empty() or cost < top.cost:
			top = {"set": set_, "cost": cost, "uneven": ways.max() / ways.min(), "ways": ways}
	if top.is_empty():
		return {}
	var fields: Array = []
	for q in top.set:
		fields.append({"s": q.s, "n": q.n, "at": q.at, "gates": homes.filter(func(h): return q.to.has(h) and top.set.all(func(o): return o.to.get(h, INF) >= q.to[h]))})
	if not _settle(fields):
		return {}
	return {"fields": fields, "uneven": top.uneven, "ways": top.ways, "cost": top.cost, "apart": true}


static func may(s: Dictionary) -> bool:
	return not s.has("tangle") and not s.type in NEVER and not s.pockets.is_empty()


## Where a crew can stay ten minutes and a post may stand.
static func fits(s: Dictionary, at: Vector3) -> bool:
	if at.length() > Gen.radius_of(s) * 0.97 or at.length() < Gen.star_reach(s) * FROM_STAR or Gen.pocket_hurts(s, at):
		return false
	var off: Array = s.jumps.values() + s.get("_mouths", [])
	if s.has("station"):
		off.append(s.station)
	return off.all(func(p): return at.distance_to(p) > FROM_GATE) \
		and s.get("wake", []).all(func(w): return at.distance_to(w.at) > FROM_WAKE) \
		and not _comes_by(s, at) \
		and _sky(s, at)


## Does a world or a wanderer stand there, or come through in the first two hours?
static func _comes_by(s: Dictionary, at: Vector3) -> bool:
	for p in s.planets:
		for t in range(0, 7200 if p.size() >= 5 else 1, 240):
			if not Gen.planet_consumed(p, t) and at.distance_to(Gen.planet_pos(p, t)) < float(p[1]) * 1.3 + 2500.0:
				return true
	for f in s.features:
		var r := 0.0
		match str(f.kind):
			"wandering_bh", "primordial_bh":
				r = float(f.kill) * 2.0
			"rogue_planet":
				r = float(f.radius) * 1.3
			GiantAsteroid.KIND:
				r = GiantAsteroid.ROUND
		if r > 0.0:
			for t in range(0, 7200 if f.has("orbit") or f.has("motion") else 1, 120):
				if at.distance_to(Gen.feature_pos(f, t)) < r + 2500.0:
					return true
	return false


static func least_way(s: Dictionary) -> float:
	return minf(Gen.radius_of(s) * NEAR[0], NEAR[1])


## No cloud, belt or storm over the ground of a post. Between two suns the gas stands
## still, so there the opening counts as open.
static func _sky(s: Dictionary, at: Vector3) -> bool:
	if not s.has("twin"):
		return LandingSites.clear_sky(s, at, SKY)
	var gas: Array = s.features.filter(func(f): return f.has("arm"))
	var rest := {"features": s.features.filter(func(f): return not f.has("arm")), "storms": s.get("storms", [])}
	return LandingSites.clear_sky(rest, at, SKY) and range(9).all(func(k):
		var p: Vector3 = at + (Vector3.RIGHT.rotated(Vector3.UP, TAU * k / 8.0) * SKY if k < 8 else Vector3.ZERO)
		return gas.all(func(f): return [0.0, 900.0, 2700.0].all(func(t): return WindArm.at(f.arm, p, t) < 0.05)))


## The ore fields that fit, each with its way from every gate.
static func _fields(s: Dictionary, gates: Array, free: PackedByteArray) -> Array:
	var out: Array = []
	for n in s.pockets.size():
		var p: Dictionary = s.pockets[n]
		if str(p.material) in MATERIAL and fits(s, p.pos):
			out.append({"n": n, "at": p.pos, "ways": gates.map(func(k): return way(s, s.jumps[k], p.pos, free))})
	return out


static func _tried(s: Dictionary, gates: Array, free: PackedByteArray, seed_value: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([seed_value, int(s.id), "pure"])
	var R := Gen.radius_of(s)
	var out: Array = []
	for k in TRIES:
		var at: Vector3 = Vector3(sqrt(rng.randf_range(0.06, 0.85)) * R, 0, 0).rotated(Vector3.UP, rng.randf() * TAU) + Vector3(0, rng.randf_range(-250.0, 250.0), 0)
		if fits(s, at) and Gen.is_free(s, at, 700.0) and s.pockets.all(func(p): return at.distance_to(p.pos) > 2500.0):
			out.append({"n": -1, "at": at, "ways": gates.map(func(g): return way(s, s.jumps[g], at, free))})
	return out


## The clear way's length, as a pilot is led.
static func way(s: Dictionary, a: Vector3, b: Vector3, free: PackedByteArray) -> float:
	var sum := 0.0
	var at := a
	for p in Gen.clear_way(s, a, b, free) + [b]:
		sum += at.distance_to(p)
		at = p
	return sum


## Lower is better: uneven, too near or far, moved ore, a star one must hide from.
static func _cost(s: Dictionary, uneven: float, far: float, moved: int) -> float:
	return (uneven - 1.0) * 4.0 + absf(far / Gen.radius_of(s) - WAY_BEST) + maxf(0.0, far / FAR - 1.0) + 0.3 * moved + 0.6 * float(s.type in SHADE)


## One field per gate; four gates get two, each between two of them, where that is fair.
static func _pick(s: Dictionary, gates: Array, spots: Array) -> Dictionary:
	var sizes: Array = [2, 4] if gates.size() == 4 else [gates.size()]
	for many in sizes:
		var top := _best_set(s, gates, spots, many)
		if top.is_empty():
			continue
		var fields: Array = []
		for k in top.set.size():
			var q: Dictionary = top.set[k]
			fields.append({"s": s, "n": q.n, "at": q.at, "gates": top.near[k].map(func(i): return int(gates[i]))})
		if _settle(fields):
			return {"fields": fields, "uneven": top.uneven, "ways": top.ways, "cost": top.cost}
	return {}


static func _best_set(s: Dictionary, gates: Array, spots: Array, many: int) -> Dictionary:
	var R := Gen.radius_of(s)
	var each := gates.size() / many
	var good: Array = spots.filter(func(q): return q.ways.min() > least_way(s) and q.ways.min() < R * MOST)
	var top := {}
	for set_ in _sets(good, many):
		var near: Array = set_.map(func(_q): return [])
		var ways: Array = []
		for i in gates.size():
			var k := 0
			for j in set_.size():
				if set_[j].ways[i] < set_[k].ways[i]:
					k = j
			near[k].append(i)
			ways.append(set_[k].ways[i])
		var uneven: float = ways.max() / ways.min()
		if uneven > EVEN or ways.max() > R * MOST or near.any(func(l): return l.size() != each):
			continue
		var moved: int = set_.filter(func(q): return q.n < 0).size()
		var mats := {}
		for q in set_:
			if q.n >= 0:
				mats[s.pockets[q.n].material] = true
		var cost: float = _cost(s, uneven, ways.max(), moved) + 0.1 * float(mats.size() > 1)
		if top.is_empty() or cost < top.cost:
			top = {"set": set_, "near": near, "uneven": uneven, "ways": ways, "cost": cost}
	return top


## Every choice of `many` spots at least 3 km apart; three and four grow from the pairs that fit.
static func _sets(spots: Array, many: int) -> Array:
	var out: Array = [[]]
	for step in many:
		var next: Array = []
		for have in out:
			for i in range(have.back().i + 1 if not have.is_empty() else 0, spots.size()):
				spots[i]["i"] = i
				if have.all(func(o): return (o.at as Vector3).distance_to(spots[i].at) > 3000.0):
					next.append(have + [spots[i]])
			if next.size() > 20000:
				break
		out = next
	return out


## A spot without ore takes the nearest field that is not one of ours. False when none is left.
static func _settle(fields: Array) -> bool:
	for f in fields:
		if f.n >= 0:
			continue
		var s: Dictionary = f.s
		var left: Array = range(s.pockets.size()).filter(func(n): return str(s.pockets[n].material) in MATERIAL \
			and not fields.any(func(o): return o.s.id == s.id and o.n == n) and not s.pockets[n].has("trio"))
		if left.is_empty():
			return false
		left.sort_custom(func(a, b): return (s.pockets[a].pos as Vector3).distance_to(f.at) < (s.pockets[b].pos as Vector3).distance_to(f.at))
		f.n = left[0]
		f["moved"] = true
	return true


static func _make(f: Dictionary, mat: String) -> void:
	var s: Dictionary = f.s
	var p: Dictionary = s.pockets[f.n]
	if f.get("moved", false):
		Gen._move_pocket(s, f.n, f.at - (p.pos as Vector3))
	var kind: String = p.kind if p.material == mat else Gen.ST.KINDS_FOR[mat][0]
	p.material = mat
	p.kind = kind
	p["pure"] = true
	p["team_gates"] = f.gates
	var rocks: Array = s.rocks.filter(func(r): return int(r[5]) == f.n)
	if s.type in SHADE:
		_shade(s, f.n, rocks)
	var held := 0.0
	for r in rocks:
		if str(r[2]) != "":
			held += float(r[3])
	var k := WORTH / float(EconDefs.MATERIALS[mat].value) / maxf(held, 1.0)
	for r in rocks:
		if str(r[2]) != "":
			r[2] = mat
			r[6] = kind
			r[3] = roundf(float(r[3]) * k)
	f["worth"] = rocks.reduce(func(sum, r): return sum + (float(r[3]) * float(EconDefs.MATERIALS[mat].value) if str(r[2]) != "" else 0.0), 0.0)


## Rocks large enough to lie behind when the star flares, standing still, with room between.
static func _shade(s: Dictionary, n: int, rocks: Array) -> void:
	var p: Dictionary = s.pockets[n]
	while rocks.size() < SHADE_ROCKS:
		s.rocks.append([p.pos, SHADE_R, "", 0.0, "big", n, "plain", {}])
		rocks.append(s.rocks.back())
	rocks.sort_custom(func(a, b): return a[1] > b[1])
	var out := (p.pos as Vector3).normalized()
	for i in SHADE_ROCKS:
		var r: Array = rocks[i]
		r[1] = maxf(float(r[1]), SHADE_R)
		r[4] = "big"
		r[7] = {}
		r[0] = (p.pos as Vector3) + out.rotated(Vector3.UP, TAU * float(i) / SHADE_ROCKS) * 260.0
