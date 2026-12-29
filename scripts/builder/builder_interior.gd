class_name BuilderInterior
## The builder's interior view (G 2026-12-09: "building should show the
## internal stuff too"): every part's floor plan (FloorPlan: floor, station,
## machine), built doors and walls, and the routes crew walk from the helm
## to every station, with the walk time. Stations nobody can reach are
## crossed out. Pure drawing on the 2D grid; ship_builder calls draw().

const FLOOR_COL := Color(0.30, 0.34, 0.40, 0.92)
const CORRIDOR_COL := Color(0.36, 0.42, 0.50, 0.95)
const MACHINE_COL := Color(0.11, 0.13, 0.17, 0.96)
const STATION_COL := Color(0.98, 0.86, 0.42)
const ROUTE_COL := Color(0.55, 0.85, 1.0, 0.85)
const BAD_COL := Color(1.0, 0.35, 0.3)
const LADDER_COL := Color(0.9, 0.9, 0.95, 0.9)
const FOUR := [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]


## entries: design entries [type, x, y, z, seat, facing, rot, ghost];
## doors: Doorways keys built (Dictionary or Array); cell_rect: Callable(
## Vector3i cell, Vector3i size) -> Rect2 on the editor.
## lay: a cached analyse() result (the builder keeps one per edit); times:
## walk seconds beside each station; real: the rooms themselves lie under it;
## walk: the ways too (true = all, a cell = only the way to that room).
static func draw(ed: Control, entries: Array, layer: int, cell_rect: Callable, doors = {}, lay := {}, times := true, real := false, walk = true) -> void:
	if lay.is_empty():
		lay = analyse(entries, doors)
	var plan: Dictionary = lay.plan
	var at: Dictionary = lay.at
	var types: Array = lay.types
	var one: Rect2 = cell_rect.call(Vector3i(0, layer, 0), Vector3i.ONE)
	var cs: float = one.size.x
	var sp: float = cs / FloorPlan.SPOTS
	var font := ThemeDB.fallback_font
	# 1) Floor plans.
	for s: Vector3i in plan:
		if s.y != layer or real:
			continue
		var r := _spot_rect(s, cell_rect, sp)
		var c := Vector3i(_div(s.x), s.y, _div(s.z))
		var ch: String = plan[s]
		var col := MACHINE_COL
		if ch != FloorPlan.MACHINE:
			col = CORRIDOR_COL if Defs.family(types[at.get(c, 0)]) == "hull" else FLOOR_COL
		ed.draw_rect(r, col)
		if ch == FloorPlan.MACHINE and sp >= 6.0:
			# Machinery reads as a raised block: a lit top edge.
			ed.draw_line(r.position, r.position + Vector2(r.size.x, 0), Color(0.3, 0.34, 0.42, 0.9), 1.0)
	# 2) Walls between parts that don't join, and the outer hull line.
	for c: Vector3i in at:
		if c.y != layer or not Doorways.open_cell(at, types, c, plan):
			continue
		var r: Rect2 = cell_rect.call(c, Vector3i.ONE)
		for d in FOUR:
			var n: Vector3i = c + d
			if lay.links.has(Doorways.key(c, n)) and Doorways.free_pass(at, types, c, n, plan):
				continue
			var ends := _edge(r, d)
			ed.draw_line(ends[0], ends[1], Color(0.01, 0.02, 0.04, 1.0), maxf(2.0, cs * 0.09))
	# Doors: a gap in the wall with a bright leaf.
	for k: Vector4i in lay.doors:
		if Doorways.is_deck_hatch(k):
			for t in Doorways.cells_of(k):
				if t.y == layer and not real:   # the plan draws its own ladder sign
					var rr := _spot_rect(FloorPlan.centre(t), cell_rect, sp).grow(-sp * 0.18)
					for q in 3:
						var y := rr.position.y + rr.size.y * (0.2 + 0.3 * q)
						ed.draw_line(Vector2(rr.position.x, y), Vector2(rr.end.x, y), LADDER_COL, 2.0)
					ed.draw_rect(rr, LADDER_COL, false, 1.5)
			continue
		var ab := Doorways.cells_of(k)
		if ab[0].y != layer:
			continue
		var es := FloorPlan.edge_spots(ab[0], ab[1])
		var ra := _spot_rect(es[0], cell_rect, sp)
		var rb := _spot_rect(es[1], cell_rect, sp)
		var mid := (ra.get_center() + rb.get_center()) * 0.5
		var across := (rb.get_center() - ra.get_center()).normalized()
		var along := Vector2(-across.y, across.x) * sp * 0.5
		ed.draw_line(mid - along, mid + along, Color(0.95, 0.72, 0.3), maxf(3.0, cs * 0.12))
	# 3) Routes from the helm, and walk times at every station.
	var prev: Dictionary = lay.prev
	for s: Vector3i in prev:
		var p: Vector3i = prev[s]
		if walk is not bool or not walk or p == s or (s.y != layer and p.y != layer):
			continue
		if s.y != p.y:
			continue   # ladders: drawn with the deck hatch
		var a := _spot_rect(s, cell_rect, sp).get_center()
		var b := _spot_rect(p, cell_rect, sp).get_center()
		ed.draw_line(a, b, Color(ROUTE_COL, 0.28), maxf(1.0, sp * 0.12))
	for st in lay.stations:
		var s: Vector3i = st.spot
		if s.y != layer:
			continue
		var r := _spot_rect(s, cell_rect, sp)
		if lay.time.has(s) and not _asked(walk, Vector3i(_div(s.x), s.y, _div(s.z))):
			continue
		if lay.time.has(s):
			# The route to this station, bright.
			var q: Vector3i = s
			var guard := 0
			while prev.has(q) and prev[q] != q and guard < 4000:
				var n: Vector3i = prev[q]
				if n.y == layer and q.y == layer:
					ed.draw_line(_spot_rect(q, cell_rect, sp).get_center(), _spot_rect(n, cell_rect, sp).get_center(), ROUTE_COL, maxf(1.5, sp * 0.2))
				q = n
				guard += 1
			ed.draw_circle(r.get_center(), maxf(2.5, sp * 0.3), STATION_COL)
			if times and cs >= 26.0:
				ed.draw_string(font, r.get_center() + Vector2(sp * 0.4, -sp * 0.25), "%.0f s" % lay.time[s], HORIZONTAL_ALIGNMENT_LEFT, -1, int(clampf(cs * 0.26, 9, 15)), Color(1, 1, 1, 0.85))
		else:
			var g := r.grow(-sp * 0.1)
			ed.draw_line(g.position, g.end, BAD_COL, 2.5)
			ed.draw_line(Vector2(g.end.x, g.position.y), Vector2(g.position.x, g.end.y), BAD_COL, 2.5)
	if lay.start_spot != null and lay.start_spot.y == layer:
		var r := _spot_rect(lay.start_spot, cell_rect, sp)
		ed.draw_arc(r.get_center(), sp * 0.55, 0, TAU, 20, Color(0.6, 1.0, 0.7, 0.95), 2.0)


## Floor plan, room links, the route tree from the helm and walk seconds
## per station: {plan, at, types, links, doors, stations, prev, time,
## start_spot}. Also used by tests.
static func analyse(entries: Array, doors = {}) -> Dictionary:
	var lay := Doorways._layout(entries)
	var at: Dictionary = lay[0]
	var types: Array = lay[1]
	var plan: Dictionary = lay[2]
	var built := {}
	for k in (doors.keys() if doors is Dictionary else doors):
		if Doorways.can_hold(at, types, k, plan):
			built[k] = true
	var links := {}
	for c: Vector3i in at:
		if not Doorways.open_cell(at, types, c, plan):
			continue
		for d in Doorways.STEPS:
			var n: Vector3i = c + d
			var k := Doorways.key(c, n)
			if Doorways.free_pass(at, types, c, n, plan) or built.has(k):
				links[k] = true
	# Stations: every "s" spot, one per part (the one nearest its anchor).
	var stations := []
	var seen_part := {}
	var spots: Array = plan.keys()
	spots.sort()
	for s: Vector3i in spots:
		if plan[s] != FloorPlan.STATION:
			continue
		var c := Vector3i(_div(s.x), s.y, _div(s.z))
		var i: int = at.get(c, -1)
		if i < 0 or seen_part.has(i):
			continue
		seen_part[i] = true
		stations.append({"spot": s, "part": i})
	var start := Doorways._start(at, types, entries, plan)
	var out := {"plan": plan, "at": at, "types": types, "links": links, "doors": built.keys(), "stations": stations,
		"prev": {}, "time": {}, "start_spot": null}
	if not Doorways.open_cell(at, types, start, plan):
		return out
	var src := FloorPlan.centre(start)
	for st in stations:
		if Vector3i(_div(st.spot.x), st.spot.y, _div(st.spot.z)) == start:
			src = st.spot
	out.start_spot = src
	# Dijkstra over spots; seconds per metre from the walk speed (corridors
	# faster), ladders cost 1.5 s.
	var dist := {src: 0.0}
	var prev := {src: src}
	var frontier := [[0.0, src]]
	while not frontier.is_empty():
		var bi := 0
		for q in frontier.size():
			if frontier[q][0] < frontier[bi][0]:
				bi = q
		var cur: Array = frontier[bi]
		frontier.remove_at(bi)
		var s: Vector3i = cur[1]
		if cur[0] > dist[s]:
			continue
		for n in _steps(s, plan, at, types, links):
			var w: float = 1.5 if n.y != s.y else FloorPlan.SPOT / _speed(n, at, types)
			var nd: float = dist[s] + w
			if not dist.has(n) or nd < dist[n] - 0.0001:
				dist[n] = nd
				prev[n] = s
				frontier.append([nd, n])
	out.prev = prev
	for st in stations:
		if dist.has(st.spot):
			out.time[st.spot] = dist[st.spot]
	return out


## Spots one step from s: same cell, across a joined edge (anywhere for open
## passage, only the middle for a door), or up/down a deck hatch.
static func _steps(s: Vector3i, plan: Dictionary, at: Dictionary, types: Array, links: Dictionary) -> Array:
	var out := []
	var c := Vector3i(_div(s.x), s.y, _div(s.z))
	for d in FOUR:
		var n: Vector3i = s + d
		if not FloorPlan.open(plan, n):
			continue
		var nc := Vector3i(_div(n.x), n.y, _div(n.z))
		if nc == c:
			out.append(n)
			continue
		var k := Doorways.key(c, nc)
		if not links.has(k):
			continue
		if Doorways.free_pass(at, types, c, nc, plan):
			out.append(n)
		elif FloorPlan.edge_spots(c, nc) == [s, n]:
			out.append(n)   # through the door in the middle of the wall
	if s == FloorPlan.centre(c):
		for dy in [1, -1]:
			var up := c + Vector3i(0, dy, 0)
			if links.has(Doorways.key(c, up)):
				out.append(FloorPlan.centre(up))
	return out


static func _speed(s: Vector3i, at: Dictionary, types: Array) -> float:
	var c := Vector3i(_div(s.x), s.y, _div(s.z))
	var i: int = at.get(c, -1)
	if i >= 0 and Defs.family(types[i]) == "hull":
		return Defs.WALK_SPEED * ShipInterior.CORRIDOR_SPEED
	return Defs.WALK_SPEED


## Cell index of a spot coordinate (spots -1..1 around 3 * cell).
## Is the way to this station asked for: all of them, or one room's cells.
static func _asked(walk, cell: Vector3i) -> bool:
	return walk if walk is bool else (walk as Array).has(cell)


static func _div(v: int) -> int:
	return int(floor((v + 1) / 3.0))


static func _spot_rect(s: Vector3i, cell_rect: Callable, sp: float) -> Rect2:
	var c := Vector3i(_div(s.x), s.y, _div(s.z))
	var r: Rect2 = cell_rect.call(c, Vector3i.ONE)
	var i := s.x - c.x * FloorPlan.SPOTS + 1
	var k := s.z - c.z * FloorPlan.SPOTS + 1
	return Rect2(r.position + Vector2(i, k) * sp, Vector2(sp, sp))


static func _edge(r: Rect2, d: Vector3i) -> Array:
	if d.x == 1:
		return [Vector2(r.end.x, r.position.y), r.end]
	if d.x == -1:
		return [r.position, Vector2(r.position.x, r.end.y)]
	if d.z == 1:
		return [Vector2(r.position.x, r.end.y), r.end]
	return [r.position, Vector2(r.end.x, r.position.y)]
