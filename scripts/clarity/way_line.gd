class_name WayLine
extends RefCounted
## The way to the one job, drawn on the floor from your feet: through the right door and
## to the right ladder. The arrow alone points through walls (on foot, 29 Dec).

const AHEAD := 8.0      # m of the way that are drawn
const STEP := 0.95      # m from one mark to the next
const FROM := 1.1       # m from your feet to the first
const LEAST := 3.0      # m: nearer than this the arrow says it all
const AGAIN := 0.25     # s

static var on := not "--no-way-line" in OS.get_cmdline_user_args()   # off: the picture before it
static var _asked := -10.0
static var _goal: Variant = null
static var _way := PackedVector3Array()


## The way on this deck, in the ship's own metres, [] = none or none needed. `part` >= 0:
## to where its key works; else to the tile `to`.
static func look(s: Node, from: Vector3, to: Vector3i, part: int, now: float, bars := {}) -> PackedVector3Array:
	var goal := [s.ship_id, to, part, bars.size()]
	if goal == _goal and now - _asked < AGAIN and now >= _asked:
		return _way
	_asked = now
	_goal = goal
	_way = PackedVector3Array()
	var good := func(p: Vector3, u: Vector3i) -> bool: return ShipInterior.in_reach(s, p, part) if part >= 0 else _at_fire(s, p, u, to) if s.fires.has(to) else u == to
	var spots = BayDrones.way(s, from, good, Vector3.INF, bars)
	if spots == null or (spots as Array).is_empty():
		return _way
	var pts := PackedVector3Array([from])
	for q: Vector3i in spots:
		var p: Vector3 = BayDrones._pos(q)
		if absf(p.y - from.y) > 1.0:
			break   # up or down the ladder: the rest is another deck's
		pts.append(p)
	# Pulled tight: straight on as long as nothing stands between.
	var out := PackedVector3Array([from])
	var i := 0
	while i < pts.size() - 1:
		var k := pts.size() - 1
		while k > i + 1 and not _free(s, pts[i], pts[k]):
			k -= 1
		out.append(pts[k])
		i = k
	_way = out
	return _way


## Where the key puts the fire at `to` out and it does not burn you: the next tile.
static func _at_fire(s: Node, p: Vector3, u: Vector3i, to: Vector3i) -> bool:
	if u == to:
		return true
	var c := ShipInterior.tile_center(to)
	return u - to in ShipInterior.FLAT and not s.fires.has(u) and ShipInterior.connected(s, u, to) and Vector2(p.x - c.x, p.z - c.z).length() <= ShipInterior.REACH - 0.1


static func _free(s: Node, a: Vector3, b: Vector3) -> bool:
	var n := ceili(a.distance_to(b) / 0.3)
	for k in range(1, n):
		if not ShipInterior.can_stand(s, a.lerp(b, float(k) / n)):
			return false
	return ShipInterior.line_of_sight(s, a, b)


static func metres(way: PackedVector3Array) -> float:
	var m := 0.0
	for i in range(1, way.size()):
		m += way[i - 1].distance_to(way[i])
	return m


## [place, direction] of each mark.
static func marks(way: PackedVector3Array) -> Array:
	var out := []
	var at := FROM
	var gone := 0.0
	var end := minf(metres(way) - 0.4, AHEAD)
	for i in range(1, way.size()):
		var l := way[i - 1].distance_to(way[i])
		while at <= gone + l and at <= end:
			out.append([way[i - 1].lerp(way[i], (at - gone) / l), (way[i] - way[i - 1]).normalized()])
			at += STEP
		gone += l
	return out
