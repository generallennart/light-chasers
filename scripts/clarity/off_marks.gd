class_name OffMarks
## The parts of a ship that an ion or EMP hit switched off, as marks on its
## picture: a hollow square with the off sign on each; with names, the first
## three say what and how long (vision, 23 Dec). Used by the pilot's and the
## gunners' target windows and by the big view (one place, no names).

## What you aim at first: the order in which switched-off parts get a name.
const ORDER := ["helm", "bridge", "command", "reactor", "thruster", "booster"]
const NAMES := 3
const SIZE := 13


## [[order, part, seconds], ...], what you aim at first in front.
static func list(ship: Node) -> Array:
	var out := []
	for m in ship.types.size():
		var secs := ShipSystems.off_secs(ship, m)
		if secs <= 0 or not ShipSystems.can_be_off(ship, m):
			continue
		var fam := Defs.family(ship.types[m])
		var k := ORDER.find(fam)
		out.append([0 if fam == "shield" else (1 if Defs.MODULES[ship.types[m]].has("weapon") else (k + 2 if k >= 0 else 20)), m, secs])
	out.sort()
	return out


## Draws signs, then names, on ci. at: part -> Vector2 or null (not in the
## picture). h = half a sign. Everything stays inside area and off taken.
## Returns what was drawn: [[rect, text ("" = a sign)], ...].
static func draw(ci: CanvasItem, font: Font, ship: Node, at: Callable, area: Rect2, h: float, taken: Array, named := true) -> Array:
	var drawn := []
	var used := taken.duplicate()
	var names := []
	for e in list(ship):
		var p = at.call(e[1])
		if p == null:
			continue
		var r := Rect2(p - Vector2(h, h), Vector2(h, h) * 2.0).grow(2.0)
		if not area.encloses(r) or used.any(func(q): return q.intersects(r)):
			continue
		used.append(r)
		sign_at(ci, p, h)
		drawn.append([r, ""])
		if named and names.size() < NAMES:
			names.append([p, "%s %d s" % [Clarity.part_name(ship.types[e[1]]).to_upper(), e[2]]])
	# Names after all signs, each on its own dark plate beside its sign.
	for n in names:
		var w := font.get_string_size(n[1], HORIZONTAL_ALIGNMENT_LEFT, -1, SIZE).x
		var spots := []
		for dy: float in [5.0, -16.0, 26.0, -37.0, 47.0]:
			spots.append(n[0] + Vector2(h + 8.0, dy))
			spots.append(n[0] + Vector2(-h - 8.0 - w, dy))
		for lp: Vector2 in spots:
			var pr := Rect2(lp + Vector2(-4, -SIZE - 1), Vector2(w + 8, SIZE + 6))
			if not area.encloses(pr) or used.any(func(q): return q.intersects(pr)):
				continue
			used.append(pr)
			ci.draw_rect(pr, Color(0.02, 0.03, 0.06, 0.86))
			ci.draw_string(font, lp, n[1], HORIZONTAL_ALIGNMENT_LEFT, -1, SIZE, Color.WHITE)
			drawn.append([pr, n[1]])
			break
	return drawn


## The target in the big view, no names (they are in its window): a sign on
## each part while the parts are as big as the signs; far away one sign beside
## its bracket, never over the ship. aim = the part you aim at: it has a mark
## of its own, a square too, so it stays free.
static func on_target(ci: CanvasItem, font: Font, ship: Node, at: Callable, bracket: Rect2, tile_px: float, area: Rect2, taken: Array, aim: int) -> Array:
	if list(ship).is_empty():
		return []
	var used := taken.duplicate()
	for c in [Clarity.gun_sight_at, bracket.get_center(), at.call(aim) if aim >= 0 and aim < ship.types.size() else null]:
		if c != null:
			used.append(Rect2(c - Vector2(15, 15), Vector2(30, 30)))
	var h := tile_px * 0.42
	if h >= 6.0 and bracket.size.x >= 120.0:
		var on := draw(ci, font, ship, at, area, minf(h, 12.0), used, false)
		if not on.is_empty():
			return on
	var mid := bracket.get_center()
	for dx: float in [-bracket.size.x * 0.5 - 16.0, bracket.size.x * 0.5 + 16.0]:
		for dy: float in [0.0, bracket.size.y * 0.5 - 10.0, 26.0 - bracket.size.y * 0.5]:
			var c := mid + Vector2(dx, dy)
			var r := Rect2(c - Vector2(11, 11), Vector2(22, 22))
			if area.encloses(r) and not used.any(func(q): return q.intersects(r)):
				sign_at(ci, c, 8.0)
				return [[r, ""]]
	return []


## The off sign: a hollow white square with the power symbol, on black. Told
## by shape, so it reads in grey.
static func sign_at(ci: CanvasItem, at: Vector2, h: float) -> void:
	var r := Rect2(at - Vector2(h, h), Vector2(h, h) * 2.0)
	ci.draw_rect(r.grow(2.0), Color.BLACK)
	ci.draw_rect(r, Color.WHITE, false, 2.0)
	var c := at + Vector2(0, h * 0.08)
	ci.draw_arc(c, h * 0.5, -PI * 0.5 + 0.7, PI * 1.5 - 0.7, 16, Color.WHITE, maxf(1.5, h * 0.18))
	ci.draw_line(c, c - Vector2(0, h * 0.68), Color.WHITE, maxf(1.5, h * 0.18))
