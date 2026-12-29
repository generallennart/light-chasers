class_name Marks
extends RefCounted
## Numbered problem marks on a drawing, always triangles (something you can put
## right; the octagon is only for what is done to you, DangerSign): filled = it
## will not work, an outline = advice (vision, 29 Dec). Two words beside it say what it is. The ship builder and the
## galaxy designer draw the same ones, so a player learns them once.

const STOP_COLOR := Color(0.9, 0.42, 0.0)
const ADVICE_COLOR := Color("f0e442")
const HOLLOW := Color(0.05, 0.07, 0.11)   # inside an outline

static var last_tags := {}   # words -> where they stand, as drawn last (guard)


## Draws marks that belong at `homes` on `on` and returns [[Rect2, problem]]
## for the mouse. marks[k] = {i: problem, stop, br: badge radius, tag, col}.
## top = first free y under a card. ship = shapes the badges step off,
## hull = shapes the tags step off, keep_off = labels no tag may cover.
## Tags go away from mid_x (within mid_w of it: away from the next badge).
## Tags named in `first` get the best spots.
static func draw(on: CanvasItem, homes: Array[Vector2], marks: Array, top: float, ship: Array[Rect2], reach: float, hull: Array[Rect2], keep_off: Array[Rect2], mid_x: float, mid_w: float, first := "") -> Array:
	var hits := []
	last_tags = {}
	if marks.is_empty():
		return hits
	var font := ThemeDB.fallback_font
	var tags := []                    # drawn after every badge (below)
	var blocks: Array[Rect2] = []     # badges and tags already drawn
	# Marks never pile up: those that would touch line up side by side above
	# their spots, one per problem, each with its own line to its spot (vision 2026-12-23).
	var at := lay_marks(homes, marks.map(func(m): return m.i), marks[0].br, top, ship, reach)
	var drawn_at := {}   # one badge for a problem's spots in the same row
	# Every line under every badge. One line a badge, to the first of its spots
	# (the part it is about); the others keep a dot, or the lines of mirror
	# twins cross each other over the whole ship.
	var led := {}
	for k in marks.size():
		if at[k].distance_to(homes[k]) > 1.0:
			if not led.has([marks[k].i, at[k]]):
				led[[marks[k].i, at[k]]] = true
				on.draw_line(at[k], homes[k], Color(0, 0, 0, 0.9), 4.0)
				on.draw_line(at[k], homes[k], marks[k].col, 1.5)
			on.draw_circle(homes[k], 4.0, Color(0, 0, 0, 0.9))
			on.draw_circle(homes[k], 2.5, marks[k].col)
	for k in marks.size():
		var m: Dictionary = marks[k]
		var bc: Vector2 = at[k]
		if drawn_at.has([m.i, bc]):
			continue
		drawn_at[[m.i, bc]] = true
		var box := Rect2(bc - Vector2(m.br, m.br), Vector2(m.br, m.br) * 2.0)
		badge(on, bc, m.stop, m.i + 1, m.br)
		hits.append([box.grow(3.0), m.i])
		blocks.append(box)
		if m.tag != "":
			tags.append({"bc": bc, "br": m.br, "tag": m.tag, "col": m.col})
	# Tags last, so no badge covers one and none prints over another.
	# One tag per kind (mirror twins share it: the badge numbers say how many).
	# The tag a lesson step is about is placed first, so it gets the best spot.
	# Each tag tries its badge's side (from the midline) then the other side,
	# on the badge's line, then a line below or above; a spot is taken only if
	# it is clear and nearer its own badge than any other (vision 2026-12-19).
	var view := Rect2(Vector2.ZERO, (on as Control).size) if on is Control else Rect2(-1e6, -1e6, 2e6, 2e6)
	var fs := 12
	var drawn := {}
	var badges: Array[Vector2] = []
	for r: Rect2 in blocks:
		badges.append(r.get_center())
	blocks.append_array(keep_off)
	var order := tags.duplicate()
	order.sort_custom(func(x, y): return first.contains(x.tag) and not first.contains(y.tag))
	for tg in order:
		if drawn.has(tg.tag):
			continue
		var tw := font.get_string_size(tg.tag, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var own_side: float = -1.0 if tg.bc.x < mid_x - 1.0 else 1.0
		if absf(tg.bc.x - mid_x) < mid_w:
			# On the midline: away from the nearest other badge.
			var best := INF
			for c: Vector2 in badges:
				var d := c.distance_to(tg.bc)
				if d > 1.0 and d < best:
					best = d
					own_side = 1.0 if c.x < tg.bc.x else -1.0
		var spot = null
		var moved := false
		var ln := fs + 4.0
		# Strict first: the tag is nearer its own badge than any other.
		# Then, in a crowded spot: with a leader, kept 16 px clear of every
		# other badge, and the leader passing no other badge.
		for lvl in 4:
			var strict := lvl % 2 == 0
			var off_ship := lvl < 2   # 0 strict off the hull, 1 leader off the hull, then on it
			for dy in [0.0, -ln, ln, -2.0 * ln, 2.0 * ln, -3.0 * ln, 3.0 * ln]:
				for sx in [own_side, -own_side]:
					for slide in [0.0, 12.0, 24.0, 40.0, 60.0, 80.0, 100.0]:
						var x0: float = tg.bc.x + tg.br + 8.0 + slide if sx > 0.0 else tg.bc.x - tg.br - 8.0 - tw - slide
						var tr := Rect2(Vector2(x0, tg.bc.y + fs * 0.38 + dy - fs), Vector2(tw, fs + 3))
						if not view.encloses(tr) or blocks.any(func(o): return o.intersects(tr)):   # never cut off at the edge
							continue
						if off_ship and hull.any(func(o): return o.intersects(tr)):
							continue
						var near_own := _rect_dist(tr, tg.bc)
						var others := badges.filter(func(c): return c.distance_to(tg.bc) > 1.0)
						if strict:
							if others.any(func(c): return _rect_dist(tr, c) < near_own):
								continue
						else:
							if others.any(func(c): return _rect_dist(tr, c) < 16.0):
								continue
							var near := Vector2(clampf(tg.bc.x, tr.position.x, tr.end.x), clampf(tg.bc.y, tr.position.y, tr.end.y))
							if others.any(func(c): return Geometry2D.get_closest_point_to_segment(c, tg.bc, near).distance_to(c) < tg.br + 2.0):
								continue
						spot = tr
						moved = dy != 0.0 or slide > 0.0 or not strict
						break
					if spot != null:
						break
				if spot != null:
					break
			if spot != null:
				break
		if spot == null:
			continue
		blocks.append(spot)
		drawn[tg.tag] = true
		last_tags[tg.tag] = spot
		var tp: Vector2 = spot.position + Vector2(0, fs)
		if moved:
			# Off its badge's line: a short leader says whose it is.
			var sr: Rect2 = spot
			var near := Vector2(clampf(tg.bc.x, sr.position.x, sr.end.x), clampf(tg.bc.y, sr.position.y, sr.end.y))
			var from: Vector2 = tg.bc + (near - tg.bc).normalized() * (tg.br + 1.0)
			on.draw_line(from, near, Color(0, 0, 0, 0.9), 3.5)
			on.draw_line(from, near, tg.col, 1.5)
		on.draw_string_outline(font, tp, tg.tag, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(0, 0, 0, 0.9))
		on.draw_string(font, tp, tg.tag, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, tg.col)
	return hits


static func badge(on: CanvasItem, c: Vector2, stop: bool, num: int, r: float) -> void:
	var pts := shape_points(c, r)
	on.draw_colored_polygon(pts, STOP_COLOR if stop else HOLLOW)
	pts.append(pts[0])
	on.draw_polyline(pts, Color(0, 0, 0, 0.9), 2.0 if stop else 5.0, true)
	if not stop:
		on.draw_polyline(pts, ADVICE_COLOR, 2.0, true)
	var font := ThemeDB.fallback_font
	var fs := int(clampf(r * (1.15 if num < 10 else 0.95), 9, 18))   # two figures fit inside too
	var t := str(num)
	var w := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	on.draw_string(font, c + Vector2(-w * 0.5, fs * 0.36 + r * 0.16), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)


static func shape_points(c: Vector2, r: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 3:
		var a := -PI * 0.5 + TAU * i / 3.0
		pts.append(c + Vector2(cos(a), sin(a)) * r * 1.3 + Vector2(0, r * 0.2))
	return pts


## Where to draw badges that belong at homes: alone at home; touching ones in
## a row above the highest of them, on free grid when some is within `reach`
## (below the lowest when a card is in the way). One badge per problem (ids)
## in a row, left to right as their first spots are. Rows that meet become one row.
static func lay_marks(homes: Array[Vector2], ids: Array, br: float, top: float, ship: Array[Rect2], reach: float) -> Array[Vector2]:
	var gap := br * 2.0 + 8.0
	var groups := []
	for k in homes.size():
		groups.append([k])
	var out: Array[Vector2] = homes.duplicate()
	var again := true
	while again:
		again = false
		for g in groups:
			if g.size() == 1:
				out[g[0]] = homes[g[0]]
				continue
			var lo := INF
			var hi := -INF
			var mid := 0.0
			var xs := {}   # problem -> x of its first spot
			for k in g:
				lo = minf(lo, homes[k].y)
				hi = maxf(hi, homes[k].y)
				mid += homes[k].x / g.size()
				if not xs.has(ids[k]):
					xs[ids[k]] = homes[k].x
			var order := xs.keys()
			order.sort_custom(func(a, b):
				var xa: float = xs[a]
				var xb: float = xs[b]
				return xa < xb - 0.5 or (absf(xa - xb) <= 0.5 and a < b))
			var wide := (order.size() - 1) * gap + br * 2.0
			var y := lo - br - 12.0
			for up in range(0, int(reach), 4):
				var row := Rect2(mid - wide * 0.5, y - up - br, wide, br * 2.0).grow(3.0)
				if row.position.y < top:
					break
				if not ship.any(func(o): return o.intersects(row)):
					y -= up
					break
			if y - br < top:
				y = hi + br + 12.0
			for k in g:
				out[k] = Vector2(mid + (order.find(ids[k]) - (order.size() - 1) * 0.5) * gap, y)
		for a in groups.size():
			for b in range(a + 1, groups.size()):
				if groups[a].any(func(p): return groups[b].any(func(q): return absf(out[p].x - out[q].x) < gap - 1.0 and absf(out[p].y - out[q].y) < gap - 1.0)):
					groups[a].append_array(groups[b])
					groups.remove_at(b)
					again = true
					break
			if again:
				break
	return out


static func _rect_dist(r: Rect2, p: Vector2) -> float:
	return p.distance_to(Vector2(clampf(p.x, r.position.x, r.end.x), clampf(p.y, r.position.y, r.end.y)))
