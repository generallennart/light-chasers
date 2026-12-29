class_name PartDepth
## Does a part lie deep in its ship: behind other parts from nearly every side,
## so that moving round it does not help (vision 29 Dec: the word DEEP in the
## target window)? A defender marked a frigate's bridge and all the base's guns
## were wasted. Measured on eight ships: a Citadel's bridge is covered from
## 100 % of all sides, an Outpost's vault from 80, a Vanguard's bridge from 83;
## the cockpits of corvettes from 46 to 65, their guns and engines from none.
## Every machine works it out by itself.

const COVER := 200.0   # hit points in front that count as covered
const LEAVE := 160.0   # once deep, it stays so down to this many (no flicker as ships turn)
const SHARE := 0.7     # of all sides: DEEP
const ALL := 0.99      # covered from every side
const RINGS := [-60, -30, 0, 30, 60]
const ROUND := 12

static var _ways: PackedVector3Array = []


## All of it for part i of ship t, seen from `from` (world): here = hit points
## in front (counted up to COVER), share = of all sides, deep, every (side).
## was = it was deep when you asked last.
static func cover(t: Node, i: int, from: Vector3, was := false) -> Dictionary:
	if i < 0 or i >= t.types.size() or t.ghost[i]:
		return {"here": 0.0, "share": 0.0, "deep": false, "every": false}
	var here := in_front(t, i, (t.global_transform.affine_inverse() * from - t.cell_pos(i)).normalized())
	var part := share(t, i)
	return {"here": here, "share": part, "deep": here >= (LEAVE if was else COVER) and part >= SHARE, "every": part >= ALL}


static func deep(t: Node, i: int, from: Vector3, was := false) -> bool:
	return cover(t, i, from, was).deep


## The share of all sides from which part i is covered. Kept until the ship
## breaks or mends a part.
static func share(t: Node, i: int) -> float:
	var now := 0
	for k in t.hp.size():
		now = now * 31 + int(t.hp[k] > 0.0)
	var kept: Dictionary = t.get_meta("part_depth", {})
	if kept.get("at") != now:
		kept = {"at": now}
	if not kept.has(i):
		if _ways.is_empty():
			for el in RINGS:
				for az in ROUND:
					var a := TAU * az / ROUND
					var e := deg_to_rad(el)
					_ways.append(Vector3(sin(a) * cos(e), sin(e), -cos(a) * cos(e)))
		var n := 0
		for w in _ways:
			n += int(in_front(t, i, w) >= COVER)
		kept[i] = float(n) / _ways.size()
		t.set_meta("part_depth", kept)
	return kept[i]


## Hit points of the parts a shot meets on its way to part i, coming from the
## ship-local direction `way`; it stops counting at COVER.
static func in_front(t: Node, i: int, way: Vector3) -> float:
	var at: Vector3 = t.cell_pos(i)
	var sum := 0.0
	for k in t.cells.size():
		if k == i or t.hp[k] <= 0.0:
			continue
		var c: Vector3 = t.cell_pos(k) - at
		var along := c.dot(way)
		var half: Vector3 = Vector3(t.sizes[k]) * 0.5 * t.CELL
		var r := half.length()
		if along < -r or c.length_squared() - along * along > r * r:
			continue
		if _meets(way, c - half, c + half):
			sum += t.hp[k]
			if sum >= COVER:
				return sum
	return sum


## Does the ray from the origin along d meet the box?
static func _meets(d: Vector3, lo: Vector3, hi: Vector3) -> bool:
	var near := 0.0
	var far := INF
	for a in 3:
		if absf(d[a]) < 1e-6:
			if lo[a] > 0.0 or hi[a] < 0.0:
				return false
			continue
		var p := lo[a] / d[a]
		var q := hi[a] / d[a]
		near = maxf(near, minf(p, q))
		far = minf(far, maxf(p, q))
	return far > near + 0.01
