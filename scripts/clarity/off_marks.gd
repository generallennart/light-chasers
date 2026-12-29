class_name OffMarks
## The parts of a ship that an ion or EMP hit switched off, as marks on its
## picture: a hollow square with the off sign on each; with names, the first
## three say what and how long (vision, 23 Dec). Used by the pilot's and the
## gunners' target windows and by the big view (one place, no names).

## What you aim at first: the order in which switched-off parts get a name.
const ORDER := ["helm", "bridge", "command", "reactor", "thruster", "booster"]
const NAMES := 3
const SIZE := 13

## Clear space between a name and any sign, mark or other name.
const GAP := 6.0


## What is wrong with it now, for the target window, each thing once: "SHIELD
## OFF 3 s   5 SYSTEMS OFF 4 s   PILOT STUNNED 3 s". One system alone goes by
## its name. "" when all runs.
static func status(ship: Node) -> String:
	var out := []
	var sh := ShipSystems.shield_off_secs(ship)
	var mag := ShipSystems.shield_mag_dead(ship)
	if mag:
		out.append("SHIELD OFF")
	var dead := range(ship.types.size()).filter(func(i): return ShipSystems.mag_dead(ship, i) and Defs.MODULES[ship.types[i]].has("weapon"))
	if not dead.is_empty():
		out.append("%s OFF" % (Clarity.part_name(ship.types[dead[0]]).to_upper() if dead.size() == 1 else "%d GUNS" % dead.size()))
	if mag or not dead.is_empty():
		out[-1] += " · " + MagField.CAUSE
	if sh > 0 and not mag:
		out.append("SHIELD %s %d s" % ["HACKED" if Array(ship.shield_mods).all(func(i): return ship.hp[i] <= 0.0 or ShipSystems.off_cause(ship, i) == "HACK") else "OFF", sh])
	var rest := list(ship).filter(func(e): return sh == 0 or e[0] != 0)
	for word in ["HACKED", "OFF"]:
		var some := rest.filter(func(e): return e[3] == word)
		if some.size() == 1:
			out.append("%s %s %d s" % [Clarity.part_name(ship.types[some[0][1]]).to_upper(), word, some[0][2]])
		elif some.size() > 1:
			out.append("%d SYSTEMS %s %d s" % [some.size(), word, some.map(func(e): return e[2]).max()])
	var st := ShipSystems.stun_secs(ship)
	if st > 0:
		out.append("%s %d s" % [ShipSystems.stun_who(ship.stun.keys().filter(func(k): return ship.stun[k] > 0.0)) if crew_told(ship) else STUNNED, st])
	if ship.array_locked:
		out.append("BEAM ARRAY OVERHEATED")
	return "   ".join(out)


## An enemy ship never says who sits where, nor how many: one line for the whole
## ship, so that the shooter learns it worked (vision, 29 Dec).
const STUNNED := "CREW STUNNED"

static func crew_told(ship: Node) -> bool:
	return Clarity.me_ship == null or not is_instance_valid(Clarity.me_ship) or ship.team == Clarity.me_ship.team


## [[order, part, seconds, "OFF" or "HACKED"], ...], what you aim at first in front.
static func list(ship: Node) -> Array:
	var out := []
	for m in ship.types.size():
		var secs := ShipSystems.off_secs(ship, m)
		if secs <= 0 or not ShipSystems.can_be_off(ship, m):
			continue
		var fam := Defs.family(ship.types[m])
		var k := ORDER.find(fam)
		out.append([0 if fam == "shield" else (1 if Defs.MODULES[ship.types[m]].has("weapon") else (k + 2 if k >= 0 else 20)), m, secs, ShipSystems.off_word(ship, m)])
	out.sort()
	return out


## The parts a magnetar's field holds dead, as entries like list()'s: a sign
## each and no name, the window's line says it once.
static func dead(ship: Node) -> Array:
	return range(ship.types.size()).filter(func(i): return ShipSystems.mag_dead(ship, i) and ShipSystems.off_secs(ship, i) <= 0).map(func(i): return [99, i, 0, "DEAD"])


## Draws signs, then names, on ci. at: part -> Vector2 or null (not in the
## picture). h = half a sign. Everything stays inside area and off taken.
## aim = where you aim: no sign there, the name still stands beside it. What
## the window's line already names (the shield, a system alone) gets the sign
## only. Returns what was drawn: [[rect, text ("" = a sign)], ...].
static func draw(ci: CanvasItem, font: Font, ship: Node, at: Callable, area: Rect2, h: float, taken: Array, named := true, aim := Rect2()) -> Array:
	var drawn := []
	var used := taken.duplicate()
	var names := []
	if aim.has_area():
		used.append(aim)
	var all := list(ship)
	var sh := ShipSystems.shield_off_secs(ship) > 0
	var alone := all.filter(func(e): return not sh or e[0] != 0).size() == 1
	for e in all + dead(ship):
		var p = at.call(e[1])
		if p == null:
			continue
		var r := Rect2(p - Vector2(h, h), Vector2(h, h) * 2.0).grow(2.0)
		var aimed := aim.has_area() and aim.has_point(p)
		if not aimed:
			if not area.encloses(r) or used.any(func(q): return q.intersects(r)):
				continue
			used.append(r)
			sign_at(ci, p, h, e[3] == "HACKED")
			drawn.append([r, ""])
		if named and e[3] != "DEAD" and names.size() < NAMES and not alone and not (sh and e[0] == 0):
			names.append([p, "%s %d s" % [Clarity.part_name(ship.types[e[1]]).to_upper(), e[2]]])
	# Names after all signs, each on its own dark plate beside its sign.
	for n in names:
		var w := font.get_string_size(n[1], HORIZONTAL_ALIGNMENT_LEFT, -1, SIZE).x
		var spots := []
		for dy: float in [5.0, -16.0, 26.0, -37.0, 47.0]:
			spots.append(n[0] + Vector2(h + GAP + 6.0, dy))
			spots.append(n[0] + Vector2(-h - GAP - 6.0 - w, dy))
		for lp: Vector2 in spots:
			var pr := Rect2(lp + Vector2(-4, -SIZE - 1), Vector2(w + 8, SIZE + 6))
			if not area.encloses(pr) or used.any(func(q): return q.grow(GAP - 2.0).intersects(pr)):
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
	var all := list(ship) + dead(ship)
	if all.is_empty():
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
				sign_at(ci, c, 8.0, all.all(func(e): return e[3] == "HACKED"))
				return [[r, ""]]
	return []


## The off sign: a hollow white square with the power symbol, on black. Told
## by shape, so it reads in grey. Hacked: its frame is dashes, like the line on
## the part itself (art).
static func sign_at(ci: CanvasItem, at: Vector2, h: float, hacked := false) -> void:
	var r := Rect2(at - Vector2(h, h), Vector2(h, h) * 2.0)
	ci.draw_rect(r.grow(2.0), Color.BLACK)
	if hacked:
		var d := h * 2.0 / 5.0
		for c0 in [[r.position, Vector2.RIGHT], [Vector2(r.end.x, r.position.y), Vector2.DOWN], [r.end, Vector2.LEFT], [Vector2(r.position.x, r.end.y), Vector2.UP]]:
			for k in [0, 2, 4]:
				ci.draw_line(c0[0] + c0[1] * d * k, c0[0] + c0[1] * d * (k + 1), Color.WHITE, 2.0)
	else:
		ci.draw_rect(r, Color.WHITE, false, 2.0)
	var c := at + Vector2(0, h * 0.08)
	ci.draw_arc(c, h * 0.5, -PI * 0.5 + 0.7, PI * 1.5 - 0.7, 16, Color.WHITE, maxf(1.5, h * 0.18))
	ci.draw_line(c, c - Vector2(0, h * 0.68), Color.WHITE, maxf(1.5, h * 0.18))
