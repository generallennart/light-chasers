class_name BeltField
extends RefCounted
## Solid asteroid belts (vision 2026-12-17, provisional knobs): every big
## rock drawn in a belt has a body. Boulders are not stored: each 1 km cell
## of a belt makes its own from the seed, so host and clients get the same
## rocks with no sync. Plain rock, never mineable (mining clusters are the
## pockets GalaxyGen strings along the band). Physics reaches them through
## Phenomena.bodies_near -> arena.rocks_near (bounce, speed damage, shots,
## pods, lock-on avoidance); art draws boulders of 3 m and up from near().

const CELL := 1000.0             # m, cell edge
const R_MIN := 3.0              # m, smallest boulder (art draws gravel below)
const R_MAX := 60.0
static var density := 30.0      # candidate boulders per km^3 in a full clump (~12 per km^3 on the band on average; knob, --belt-density=)
const THICK_IN := 0.03          # of the band width: full thickness ...
const THICK_OUT := 0.07         # ... fading out by here (matches the drawn band)
## A standing asteroid belt's body (vision 23 Dec: a wall with a shape and
## lanes you can steer for): thick round the plane, thinning to EDGE_K of that
## at the plane limit; its ends at an opening are cut within ARC_SOFT radians.
const CORE_H := 0.2             # of half_h
const EDGE_K := 0.2
const ARC_SOFT := 0.02
const CACHE_MAX := 6000

var galaxy: Node
var _belts := {}                # sys id -> [belt feature dicts]
var _keep := {}                 # sys id -> [[local pos, clear radius]]
var _cells := {}                # sys*16+fi -> {Vector3i: [[local pos, r, seed, id, rock entry]]}
var _n_cells := 0
var _memo := {}                 # (250 m cell, sys) -> rock entries within reach + 250 m
const MEMO := 125.0           # m: memo cell; callers get boulders within reach + MEMO


func _init(g: Node) -> void:
	galaxy = g
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--belt-density="):
			density = float(a.trim_prefix("--belt-density="))
	for s in g.data.systems:
		var list: Array = []
		for f in s.features:
			if str(f.kind) == "belt":
				list.append(f)
		if list.is_empty():
			continue
		_belts[int(s.id)] = list
		_keep[int(s.id)] = _keepouts(s)
	if "--belt-dump" in OS.get_cmdline_user_args():
		_dump.call_deferred()


## LAN check (vision rule 4): host and client print the same boulders.
func _dump() -> void:
	for sid in _belts:
		var f: Dictionary = _belts[sid][0]
		var bs: Array = near(sid, Vector3(float(f.mid), 0, 0), 1500.0)
		bs.sort_custom(func(x, y): return str(x[3]) < str(y[3]))
		var txt := ""
		for b in bs:
			txt += "%s@%s r%.2f;" % [b[3], str((b[0] as Vector3).snapped(Vector3.ONE * 0.01)), float(b[1])]
		print("BELT DUMP sys %d: %d boulders, hash %d, first %s" % [sid, bs.size(), hash(txt), txt.substr(0, 140)])


func has_belt(sys: int) -> bool:
	return _belts.has(sys)


## Inside a belt's band (local point, with a margin in m)?
func in_band(sys: int, local: Vector3, margin := 0.0) -> bool:
	for f in _belts.get(sys, []):
		var w: float = float(f.radius) - float(f.inner)
		var rho := Vector2(local.x, local.z).length()
		var sh := arc_shift(f, local)
		if f.has("trio"):
			margin /= arc_wide(f, local)   # a thin band is measured as if it were as wide as a cluster
		if rho - sh > float(f.inner) - margin and rho - sh < float(f.radius) + margin and absf(local.y) < half_h(f) + margin and arc_k(f, local, margin) > 0.0:
			return true
	return false


## Inside a disc's rock ring (variety disc pattern)? Cruise there runs at
## crawl_at: crossing off the openings is possible and costly (vision:
## ~2-3x going round), never lethal by rule.
## The band is met twice on the way through and is 23 to 80 km wide, so the
## crawl goes by its width: one crossing costs about 50 s in every such system,
## a little more in a bigger one, whose way round is longer too (vision 24 Dec;
## at a fixed 0.18 straight took 7 times the clear way and more).
const RING_CRUISE_W := 40000.0     # m: a band this wide is crossed at plain cruise
const HOLES_CRUISE_W := 34000.0    # ... round a pair of holes, whose space is small and its plain cruise slow
const RING_CRAWL_REF := 110000.0   # m: a protoplanetary system; bigger systems crawl faster in proportion
## Standing asteroid belts (vision 23 Dec: a fence with gates) crawl the same
## way; BELT_CRUISE is measured so straight costs 2-3x an opening.
const BELT_CRUISE := 0.18           # in a band BELT_CRUISE_W wide; wider bands crawl less, so every belt costs about the same time
const BELT_CRUISE_W := 14000.0
const ROCK_SPEED := 750.0           # m/s: what a standing belt slows a faster ship down to ...
const ROCK_DRAG := 2.0              # ... in about 1 / this many s (as the dust arm does)
const TORN_CRUISE := 0.6            # a torn planet's debris is 27 km deep at its head: straight through still costs 2-3x (flown 24 Dec)


## Rock that stands past the plane limit and is crossed by its openings: a
## disc's rock ring, or a standing asteroid belt (GalaxyGen._stand_belts).
static func is_wall(f: Dictionary) -> bool:
	return f.get("disc_ring", false) or f.get("stand", false)


## Cruise factor of the standing rock at a local point (1 outside it).
func crawl_at(sys: int, local: Vector3) -> float:
	var ring := disc_ring_at(sys, local)
	if not ring.is_empty():
		# (Galaxy.cruise_mult multiplies it by the system's size again.)
		var big := maxf(1.0, GalaxyGen.radius_of(galaxy.system(sys)) / RING_CRAWL_REF)
		return clampf((float(ring.radius) - float(ring.inner)) / ((RING_CRUISE_W if str(galaxy.system(sys).type) != "binary_bh" else HOLES_CRUISE_W) * pow(big, 1.0 / 3.0)), 0.15, 3.0) / big * float(ring.get("pace", 1.0))   # GalaxyGen._pace_debris
	var f := stand_at(sys, local)
	if f.has("split"):
		return split_speed(f, local) / SPLIT_CRUISE
	if f.has("trio"):
		return trio_speed(f, local) / SPLIT_CRUISE
	if f.get("torn", false):
		return TORN_CRUISE * float(f.get("pace", 1.0))
	if not f.is_empty():
		return clampf(BELT_CRUISE * (float(f.radius) - float(f.inner)) / BELT_CRUISE_W, 0.07, 0.35) * float(f.get("pace", 1.0))   # GalaxyGen._pace_belts
	return 1.0


## How fast a broken planet's rock lets a ship fly at a local point: every
## straight way through it has its own (GalaxyGen._pace_bank), between two of
## them it goes over from one to the other.
static func split_speed(f: Dictionary, local: Vector3) -> float:
	return way_value(f.split.get("ways", []), local, float(f.split.speed))


## What the straight ways say at a local point: [[from, to, value], ...].
static func way_value(ways: Array, local: Vector3, none: float) -> float:
	var p := Vector2(local.x, local.z)
	var sum := 0.0
	var weight := 0.0
	for w in ways:
		var d := p.distance_to(Geometry2D.get_closest_point_to_segment(p, w[0], w[1]))
		var k := 1.0 / (d * d + 1000.0 * 1000.0)
		sum += float(w[2]) * k
		weight += k
	return sum / weight if weight > 0.0 else none


## The standing belt (asteroid or shattered) a local point lies in, or {}.
func stand_at(sys: int, local: Vector3) -> Dictionary:
	for f in _belts.get(sys, []):
		if f.get("stand", false):
			var rho := Vector2(local.x, local.z).length() - arc_shift(f, local)
			if rho > float(f.inner) and rho < float(f.radius) and absf(local.y) < half_h(f) and arc_k(f, local) > 0.0:
				return f
	return {}


func in_disc_ring(sys: int, local: Vector3) -> bool:
	return not disc_ring_at(sys, local).is_empty()


func disc_ring_at(sys: int, local: Vector3) -> Dictionary:
	for f in _belts.get(sys, []):
		if f.get("disc_ring", false):
			var rho := Vector2(local.x, local.z).length()
			if rho > float(f.inner) and rho < float(f.radius) and absf(local.y) < half_h(f) and arc_k(f, local) > 0.0:
				return f
	return {}


## Boulders within `reach` of a system-local point: [[local pos, r, seed, id, rock entry]].
static var prof_us := 0
static var prof_n := 0
static var prof_cells := 0
func near(sys: int, local: Vector3, reach: float) -> Array:
	var _t0 := Time.get_ticks_usec()
	prof_n += 1
	var out: Array = []
	var belts: Array = _belts.get(sys, [])
	for fi in belts.size():
		var f: Dictionary = belts[fi]
		var w: float = float(f.radius) - float(f.inner)
		var rho := Vector2(local.x, local.z).length()
		var shards: Array = f.get("shards", [])
		for k in shards.size():
			if (shards[k][0] as Vector3).distance_to(local) < reach + float(shards[k][1]):
				out.append([shards[k][0], shards[k][1], fi * 1000 + k, "shard:%d:%d:%d" % [sys, fi, k], [galaxy.system(sys).offset + shards[k][0], shards[k][1]]])
		# The two halves of a broken planet: solid only where you are beside them.
		var halves: Array = f.get("halves", [])
		if not halves.is_empty() and local.distance_to(f.split.at) < reach + float(f.split.open) + float(f.split.body) * 1.5:
			for k in halves.size():
				if (halves[k][0] as Vector3).distance_to(local) < reach + float(halves[k][1]):
					out.append([halves[k][0], halves[k][1], fi * 1000 + 500 + k, "half:%d:%d:%d" % [sys, fi, k], [galaxy.system(sys).offset + halves[k][0], halves[k][1]]])
		if f.has("split"):
			rho = float(f.mid) + split_across(f, local)
		var wide := w * 0.5   # a shattered arc may sit up to ~0.45 half-widths in or out
		if rho < float(f.inner) - wide - reach - CELL or rho > float(f.radius) + wide + reach + CELL or absf(local.y) > half_h(f) + reach + R_MAX:
			continue
		var lo := ((local - Vector3.ONE * (reach + R_MAX)) / CELL).floor()
		var hi := ((local + Vector3.ONE * (reach + R_MAX)) / CELL).floor()
		var slab := half_h(f) + R_MAX
		lo.y = maxf(lo.y, floorf(-slab / CELL))
		hi.y = minf(hi.y, floorf(slab / CELL))
		for cx in range(int(lo.x), int(hi.x) + 1):
			for cy in range(int(lo.y), int(hi.y) + 1):
				for cz in range(int(lo.z), int(hi.z) + 1):
					for b in _cell(sys, fi, f, cx, cy, cz):
						if (b[0] as Vector3).distance_to(local) < reach + float(b[1]):
							out.append(b)
	prof_us += Time.get_ticks_usec() - _t0
	return out


## Rock entries for arena.rocks_near ([world pos, radius]: plain asteroids).
## A superset per 250 m cell, kept (boulders never move) and shared by
## every caller (ships, shots, pods): callers test the distance themselves.
func rocks_near(pos: Vector3, sys: int, reach := 250.0) -> Array:
	if not _belts.has(sys):
		return []
	var off: Vector3 = galaxy.system(sys).offset
	var local := pos - off
	if not in_band(sys, local, reach + R_MAX + MEMO):
		return []
	if _memo.size() > 20000:
		_memo.clear()   # boulders never move: the memo only needs a size cap
	var mc := Vector3i((local / MEMO).floor())
	var key := Vector4i(mc.x, mc.y, mc.z, sys)
	if _memo.has(key):
		return _memo[key]
	var out: Array = []
	for b in near(sys, (Vector3(mc) + Vector3.ONE * 0.5) * MEMO, reach + MEMO):
		out.append(b[4])
	_memo[key] = out
	return out


## A shattered belt's arcs (GalaxyGen._shatter): 1 on an arc, 0 in a gap,
## soft over ~3 degrees at the broken ends; belts without arcs are 1.
## margin (m) widens the arcs (cruise band test).
static func arc_k(f: Dictionary, local: Vector3, margin := 0.0) -> float:
	if f.has("split"):
		return smoothstep(0.0, SPLIT_SOFT, split_past(f, local) + margin)
	var arcs: Array = f.get("arcs", [])
	if arcs.is_empty():
		return 1.0
	var ang := fposmod(atan2(local.z, local.x), TAU)
	var rho := maxf(Vector2(local.x, local.z).length(), 1.0)
	var m := margin / rho
	var best := 0.0
	var soft := ARC_SOFT if f.get("stand", false) else 0.05
	for arc in arcs:
		var ln: float = float(arc[1]) + 2.0 * m
		var into := fposmod(ang - float(arc[0]) + m, TAU)   # radians past the (widened) arc's start
		if into <= ln:
			best = maxf(best, minf(smoothstep(0.0, soft, into), smoothstep(0.0, soft, ln - into)))
	return best


## A planet broken in two (GalaxyGen._split_planet): its rock is no ring but a
## bank from rim to rim, bent round the star like the orbit it had, open only
## between the two halves. f.split = {dir: the way through, side: along the
## bank, off, bow, along: where the opening is, at: its middle, open: half the
## gap, body: a half's radius}. Everything that asks for a ring's shape works
## on it: arc_shift makes "how far across the bank" out of "how far out".
const SPLIT_CRUISE := 1150.0  # m/s: a Dart's cruise in rock that would hold nothing back
const SPLIT_SOFT := 500.0      # m: the bank's edge at the opening
const SPLIT_FUNNEL := 0.7     # beyond the halves the opening widens by this much per metre


## Metres across the bank from its middle line, along the way through it.
static func split_across(f: Dictionary, p: Vector3) -> float:
	var c: Dictionary = f.split
	var t := p.dot(c.side)
	return p.dot(c.dir) - (float(c.off) - float(c.bow) * t * t)


## Metres into the rock from the opening's edge (below 0 = in the opening).
static func split_past(f: Dictionary, p: Vector3) -> float:
	var c: Dictionary = f.split
	return absf(p.dot(c.side) - float(c.along)) - float(c.open) - maxf(0.0, absf((p - (c.at as Vector3)).dot(c.dir)) - float(c.body) * 0.85) * SPLIT_FUNNEL


## An orange dwarf's rock (GalaxyGen._make_trio): three clusters at the corners of a
## triangle that a giant planet herds, and thin bands from one to the next, bent
## outward. f.trio = {turn: the first corner's angle, at: how far out the clusters
## stand, r: a cluster's radius, dip: how far out the middle of each of the three
## bands runs, band: half their width}. Every way round reads it as a belt that swings in and out and is
## as wide as a cluster is there: arc_shift and arc_wide say how.
## [its middle line's distance from the star, half its width] at an angle.
static func trio_line(f: Dictionary, ang: float) -> Vector2:
	var c: Dictionary = f.trio
	var on := fposmod(ang - float(c.turn), TAU) / (TAU / 3.0)
	var off := minf(fmod(on, 1.0), 1.0 - fmod(on, 1.0)) * TAU / 3.0
	var across := float(c.at) * sin(off)
	return Vector2(lerpf(float(c.at), float(c.dip[int(on) % 3]), smoothstep(0.0, 1.0, off / (PI / 3.0))),
		maxf(sqrt(maxf(0.0, float(c.r) * float(c.r) - across * across)), float(c.band)))


## The three clusters' middles.
static func trio_spots(f: Dictionary) -> Array:
	return range(3).map(func(k): return Vector3.RIGHT.rotated(Vector3.UP, -(float(f.trio.turn) + TAU * k / 3.0)) * float(f.trio.at))


## Which cluster a local point lies in, or -1.
static func trio_in(f: Dictionary, local: Vector3) -> int:
	var at := trio_spots(f)
	for k in 3:
		if Vector2(local.x - at[k].x, local.z - at[k].z).length() < float(f.trio.r) and absf(local.y) < half_h(f):
			return k
	return -1


static func in_ore(s: Dictionary, local: Vector3) -> bool:
	for f in s.get("features", []):
		if f.has("trio"):
			return trio_in(f, local) >= 0
	return false


## As split_speed; off every straight way the rock's own pace.
const TRIO_SPEED := 450.0      # m/s, a Dart's cruise among the ore
const TRIO_WAY := 5000.0       # m beside a straight way where its speed still counts as much as this
static func trio_speed(f: Dictionary, local: Vector3) -> float:
	var p := Vector2(local.x, local.z)
	var sum := TRIO_SPEED / (TRIO_WAY * TRIO_WAY)
	var weight := 1.0 / (TRIO_WAY * TRIO_WAY)
	for w in f.trio.get("ways", []):
		var d := p.distance_to(Geometry2D.get_closest_point_to_segment(p, w[0], w[1]))
		var k := 1.0 / (d * d + 500.0 * 500.0)
		sum += float(w[2]) * k
		weight += k
	return sum / weight


## The arc a local angle falls on: its radial shift (m), 0 without arcs.
static func arc_shift(f: Dictionary, local: Vector3) -> float:
	if f.has("trio"):
		var out := Vector2(local.x, local.z).length()
		var ln := trio_line(f, atan2(local.z, local.x))
		return out - float(f.mid) - (out - ln.x) * float(f.width) * 0.5 / ln.y
	if f.has("split"):
		return Vector2(local.x, local.z).length() - float(f.mid) - split_across(f, local)
	var ang := fposmod(atan2(local.z, local.x), TAU)
	for arc in f.get("arcs", []):
		if fposmod(ang - float(arc[0]), TAU) <= float(arc[1]) + 0.1:
			if arc.size() < 4:
				return float(arc[2])
			# A tapering arc: measured as if it were as wide here as at its head.
			var off := Vector2(local.x, local.z).length() - float(arc[2]) - float(f.mid)
			return float(arc[2]) + off - off / arc_wide(f, local)
	return 0.0


## How wide a tapering arc (4th number: its end's share of the full width)
## is at this angle, 1 at its head and for every other belt.
static func arc_wide(f: Dictionary, local: Vector3) -> float:
	if f.has("trio"):
		return trio_line(f, atan2(local.z, local.x)).y / (float(f.width) * 0.5)
	var ang := fposmod(atan2(local.z, local.x), TAU)
	for arc in f.get("arcs", []):
		var into := fposmod(ang - float(arc[0]), TAU)
		if arc.size() > 3 and into <= float(arc[1]) + 0.1:
			return lerpf(1.0, float(arc[3]), minf(into / float(arc[1]), 1.0))
	return 1.0


## In the rock of this belt, height left aside?
static func at(f: Dictionary, local: Vector3) -> bool:
	var rho := Vector2(local.x, local.z).length() - arc_shift(f, local)
	return rho > float(f.inner) and rho < float(f.radius) and arc_k(f, local) > 0.5


## Half thickness of a belt (m): a thin band, or a disc's rock ring standing
## to the plane limit (f.half_h, vision: a ring you can't climb over).
static func half_h(f: Dictionary) -> float:
	if f.has("half_h"):
		return float(f.half_h)
	return (float(f.radius) - float(f.inner)) * THICK_OUT


## Density 0..1 at a local point (band profile x thickness x clumps x arcs).
static func keep_at(f: Dictionary, local: Vector3, salt: int, on_arc := false) -> float:
	var w: float = float(f.radius) - float(f.inner)
	var u := (Vector2(local.x, local.z).length() - (0.0 if not (f.has("arcs") or f.has("split")) else arc_shift(f, local)) - float(f.inner)) / w
	var prof := smoothstep(0.0, 0.25, u) * (1.0 - smoothstep(0.7, 1.0, u))
	if f.get("disc_ring", false):
		prof = smoothstep(0.0, 0.04, u) * (1.0 - smoothstep(0.96, 1.0, u))   # a wall with faces (disc ring)
	var thick := 1.0 - smoothstep(half_h(f) * THICK_IN / THICK_OUT if not f.has("half_h") else float(f.half_h) * (0.97 if f.get("stand", false) else 0.85), half_h(f), absf(local.y))
	if f.get("stand", false):
		var yk := local.y / (float(f.half_h) * CORE_H)
		thick *= lerpf(EDGE_K, 1.0, exp(-yk * yk))
	var q := Vector2(local.x, local.z) / w
	var cl := smoothstep(0.3, 0.75, _vnoise(q * 1.4, salt) * 0.7 + _vnoise(q * 5.0, salt + 1) * 0.3)
	var low := 0.25
	if f.get("stand", false):
		low = 0.35
		cl = maxf(cl, arc_post(f, local))
	return prof * thick * lerpf(low, 1.0, cl) * (1.0 if on_arc else arc_k(f, local)) * float(f.get("thin", 1.0))


## 1 at the ends of a standing belt's arcs, 0 from 0.12 rad in: the ends stand
## full like gateposts, never ragged by a thin clump, so an opening has edges.
static func arc_post(f: Dictionary, local: Vector3) -> float:
	if f.has("split"):
		return 1.0 - smoothstep(1500.0, 6000.0, split_past(f, local))
	var ang := fposmod(atan2(local.z, local.x), TAU)
	for arc in f.get("arcs", []):
		var into := fposmod(ang - float(arc[0]), TAU)
		if into <= float(arc[1]):
			return 1.0 - smoothstep(0.03, 0.12, minf(into, float(arc[1]) - into))
	return 0.0


func _cell(sys: int, fi: int, f: Dictionary, cx: int, cy: int, cz: int) -> Array:
	var sk := sys * 16 + fi
	var ck := Vector3i(cx, cy, cz)
	var per: Dictionary = _cells.get(sk, {})
	if per.has(ck):
		return per[ck]
	if _n_cells > CACHE_MAX:
		_cells.clear()
		_n_cells = 0
		per = {}
	if per.is_empty():
		_cells[sk] = per
	prof_cells += 1
	var key := "%d:%d:%d:%d:%d" % [sys, fi, cx, cy, cz]
	var off: Vector3 = galaxy.system(sys).offset
	var out: Array = []
	var w: float = float(f.radius) - float(f.inner)
	var c0 := Vector3(cx, cy, cz) * CELL
	var mid := c0 + Vector3.ONE * CELL * 0.5
	var rho := Vector2(mid.x, mid.z).length() if not f.has("split") else float(f.mid) + split_across(f, mid)
	if rho > float(f.inner) - w * 0.5 - CELL and rho < float(f.radius) + w * 0.5 + CELL and absf(mid.y) < half_h(f) + CELL and arc_k(f, mid, CELL) > 0.0:
		var salt := int(f.mid) + sys * 7919
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([salt, cx, cy, cz])
		# Candidates at the full-clump density, each kept by the local density.
		var n := int(density * pow(CELL / 1000.0, 3.0) + rng.randf())
		var keep: Array = _keep.get(sys, [])
		# Whole cell on one arc, clear of its ends: no per-rock arc test.
		var inside := (f.has("arcs") or f.has("split")) and arc_k(f, mid, -CELL) >= 1.0
		for i in n:
			var p := c0 + Vector3(rng.randf(), rng.randf(), rng.randf()) * CELL
			var r := lerpf(R_MIN, R_MAX, pow(rng.randf(), 3.0))
			var sd := rng.randi()
			if rng.randf() >= keep_at(f, p, salt, inside):
				continue
			var free := true
			for k in keep:
				if p.distance_to(k[0]) < float(k[1]) + r:
					free = false
					break
			if free:
				out.append([p, r, sd, "%s:%d" % [key, i], [off + p, r]])
	per[ck] = out
	_n_cells += 1
	return out


## Places no boulder may sit (vision rule 6): worlds and gates (s.keep),
## mining clusters, the exchange, Outposts, arrival spots, nests.
static func _keepouts(s: Dictionary) -> Array:
	var out: Array = []
	for k in s.get("keep", []):
		out.append([k[0], float(k[1]) + 100.0])
	for p in s.get("pockets", []):
		out.append([p.pos, 600.0])
	for r in s.get("rocks", []):
		out.append([r[0], float(r[1]) + 80.0])
	if s.has("station"):
		out.append([s.station, 1500.0])
	for t in s.get("outposts", {}):
		out.append([s.outposts[t], 2600.0])
	for sp in GalaxyGen.arrival_spots(s):
		out.append([sp, 1500.0])
	for to in s.get("jumps", {}):
		out.append([s.jumps[to], 1300.0])
	for n in s.get("nests", []):
		out.append([n, 500.0])
	return out


static func _hash01(ix: int, iy: int, salt: int) -> float:
	return float(hash([ix, iy, salt]) & 0xFFFFFF) / float(0xFFFFFF)


static func _vnoise(p: Vector2, salt: int) -> float:
	var i := p.floor()
	var fr := p - i
	fr = fr * fr * (Vector2(3, 3) - 2.0 * fr)
	var ix := int(i.x)
	var iy := int(i.y)
	return lerpf(lerpf(_hash01(ix, iy, salt), _hash01(ix + 1, iy, salt), fr.x),
		lerpf(_hash01(ix, iy + 1, salt), _hash01(ix + 1, iy + 1, salt), fr.x), fr.y)


## Dev stills: where to stand and look for a view of a standing belt, system
## local: gate, gateside, open (outside an opening), outside, face, inside.
static func view_spot(s: Dictionary, f: Dictionary, view: String) -> Array:
	var arcs: Array = f.get("arcs", [])
	var arc: Array = arcs[0] if not arcs.is_empty() else [0.0, TAU, 0.0]
	var last: Array = arcs[-1] if not arcs.is_empty() else arc
	# The narrowest opening: both its edges fit in a picture.
	var open_w := INF
	for k in arcs.size():
		var before: Array = arcs[k - 1]
		var g_w := fposmod(float(arcs[k][0]) - float(before[0]) - float(before[1]), TAU)
		if g_w < open_w:
			open_w = g_w
			arc = arcs[k]
			last = before
	var gap := float(arc[0]) - 0.5 * fposmod(float(arc[0]) - float(last[0]) - float(last[1]), TAU)
	var mid := float(arc[0]) + float(arc[1]) * 0.5
	var ob := Vector3(cos(mid), 0, sin(mid))
	var og := Vector3(cos(gap), 0, sin(gap))
	var out := float(f.radius) + float(arc[2])
	var back := 2500.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot-belt-back="):
			back = float(a.trim_prefix("--shot-belt-back="))
	match view:
		"gate":
			return [(s.jumps.values()[0] as Vector3) * 0.985, Vector3.ZERO]
		"gateside":   # from the same gate toward the nearest opening
			var g: Vector3 = (s.jumps.values()[0] as Vector3) * 0.985
			var best := og
			for k in arcs.size():
				var e := float(arcs[k][0]) + float(arcs[k][1])
				var c := e + 0.5 * fposmod(float(arcs[(k + 1) % arcs.size()][0]) - e, TAU)
				var u := Vector3(cos(c), 0, sin(c))
				if u.angle_to(g) < best.angle_to(g):
					best = u
			return [g, best * float(f.mid)]
		"open":
			# Far enough back that both edges are in the picture.
			var wide := fposmod(float(arc[0]) - float(last[0]) - float(last[1]), TAU) * out
			return [og * (out + maxf(back, wide * 0.75)) + Vector3(0, 150, 0), Vector3.ZERO]
		"above":   # past the plane limit, looking down on belt and opening
			var u := Vector3(cos(gap + 0.12), 0, sin(gap + 0.12))
			return [u * out * 1.3 + Vector3(0, half_h(f) * 1.2, 0), Vector3(cos(gap + 0.06), 0, sin(gap + 0.06)) * out * 1.06]
		"face":
			var at := ob * (out + 400.0) + Vector3(0, 60, 0)
			return [at, at + ob.cross(Vector3.UP) * 1000.0 - ob * 700.0]
		"high":   # in the belt just under the plane limit: thin, never empty
			var at3 := ob * (float(f.mid) + float(arc[2])) + Vector3(0, half_h(f) * 0.86, 0)
			return [at3, at3 + ob.cross(Vector3.UP) * 1000.0]
		"inside", "inside2", "inside3":   # 2 and 3: other spots, for fair timings
			ob = ob.rotated(Vector3.UP, 0.06 * (int(view.right(1)) - 1) if view != "inside" else 0.0)
			var at2 := ob * (float(f.mid) + float(arc[2]))
			return [at2, at2 + ob.cross(Vector3.UP) * 1000.0]
	return [ob * (out + back), Vector3.ZERO]
