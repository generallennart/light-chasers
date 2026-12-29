class_name DustWay
extends RefCounted
## The way round dust for the last kilometres before a goal. The route grid of
## a system (GalaxyGen.clear_way) has cells of 3 to 6 km, too coarse there, so
## raiders whose cruise had stopped 8 km before an Outpost crawled on by hand
## at 4 to 23 m/s, came one by one and died one by one (map 6, 28 Dec).
## A search over cells of CELL m around the straight way, at its height: only
## to the side, a cloud is not hopped over (vision). Every ship of a raid gets
## the same cells, so ships that fly together take the same side.

const CELL := 500.0
const WIDE := 24         # cells it may stray from the box round start and goal
const MOST := 2500       # cells looked at, then there is no way
const TOUCH := 2.0       # a step beside dust costs this much more: the brake looks ahead
const STEP := 250.0      # m between the points looked at on a line
const ROOM := 200.0      # m free to both sides of a line: a wisp beside it stops a cruise
const GOAL_FREE := 1000.0   # m round the goal that count as free: a base may stand at a cloud's edge
const AROUND: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]


static func has_dust(sd: Dictionary) -> bool:
	return sd.features.any(func(f): return f.has("radius") and Phenomena.grit_cloud(sd, f))


## Dust on the straight line a to b (system-local)? Not asked close round b.
static func on_line(sd: Dictionary, a: Vector3, b: Vector3, t: float) -> bool:
	var n := ceili(a.distance_to(b) / STEP)
	var side := (b - a).cross(Vector3.UP).normalized() * ROOM
	for i in range(1, n):
		var p := a.lerp(b, float(i) / n)
		if p.distance_to(b) > GOAL_FREE and (Phenomena.grit_at(sd, p, t) or Phenomena.grit_at(sd, p + side, t) or Phenomena.grit_at(sd, p - side, t)):
			return true
	return false


## Corners from a to b, b last; [] when the search finds no way. `bodies`:
## [centre (system-local), radius] of stars, giants and holes to keep out of,
## or the way round one of those led straight into the dust beside it.
static func corners(sd: Dictionary, a: Vector3, b: Vector3, t: float, bodies := []) -> Array:
	bodies = bodies.filter(func(h): return a.distance_to(h[0]) > h[1] and b.distance_to(h[0]) > h[1])
	var from := Vector2i(roundi(a.x / CELL), roundi(a.z / CELL))
	var to := Vector2i(roundi(b.x / CELL), roundi(b.z / CELL))
	var box := Rect2i(from, Vector2i.ZERO).expand(to).grow(WIDE)
	var dust := {}
	var point := func(c: Vector2i) -> Vector3:
		var p := Vector3(c.x * CELL, a.y, c.y * CELL)
		p.y = lerpf(a.y, b.y, clampf(1.0 - Vector2(p.x - b.x, p.z - b.z).length() / maxf(1.0, Vector2(a.x - b.x, a.z - b.z).length()), 0.0, 1.0))
		return p
	var closed := func(c: Vector2i) -> bool:
		if not dust.has(c):
			var p: Vector3 = point.call(c)
			dust[c] = p.distance_to(b) > GOAL_FREE and (bodies.any(func(h): return p.distance_to(h[0]) < h[1]) or Phenomena.grit_at(sd, p, t))
		return dust[c]
	# Cells in order of way so far + way left (buckets of a tenth of a cell).
	var cost := {from: 0.0}
	var prev := {}
	var done := {}
	var left := func(c: Vector2i) -> float: return Vector2(c - to).length()
	var first := int(left.call(from) * 10.0)
	var ring := {first: [from]}
	var cur := first
	var last := first
	while cur <= last and done.size() < MOST:
		if not ring.has(cur) or ring[cur].is_empty():
			ring.erase(cur)
			cur += 1
			continue
		var c: Vector2i = ring[cur].pop_back()
		if done.has(c):
			continue
		done[c] = true
		if c == to:
			break
		for d in AROUND:
			var o: Vector2i = c + d
			# Out of the dust it starts in a ship may go, never into any.
			if done.has(o) or not box.has_point(o) or (closed.call(o) and not closed.call(c)):
				continue
			var way: float = cost[c] + d.length()
			if AROUND.any(func(n): return closed.call(o + n)):
				way += TOUCH
			if way < float(cost.get(o, INF)):
				cost[o] = way
				prev[o] = c
				var k := maxi(cur, int((way + left.call(o)) * 10.0))
				last = maxi(last, k)
				if not ring.has(k):
					ring[k] = []
				ring[k].append(o)
	if not done.has(to):
		return []
	var pts := [b]
	var at := to
	while prev.has(at):
		at = prev[at]
		if at != from:
			pts.push_front(point.call(at))
	# From each corner on to the farthest one in clear sight (by the cells
	# already looked at: every point between four free ones).
	var clear := func(p: Vector3, q: Vector3) -> bool:
		var n := ceili(p.distance_to(q) / STEP)
		for k in range(1, n):
			var m := p.lerp(q, float(k) / n) / CELL
			for c: Vector2i in [Vector2i(floori(m.x), floori(m.z)), Vector2i(ceili(m.x), floori(m.z)), Vector2i(floori(m.x), ceili(m.z)), Vector2i(ceili(m.x), ceili(m.z))]:
				if closed.call(c):
					return false
		return true
	var out := []
	var here := a
	var i := 0
	while i < pts.size():
		var j := pts.size() - 1
		while j > i and not clear.call(here, pts[j]):
			j -= 1
		out.append(pts[j])
		here = pts[j]
		i = j + 1
	return out
