class_name Outside
extends RefCounted
## Your own crew on a spacewalk, as the ship they left sees them: the chip, the
## pilot's key rows, the sign on the hull (specs/hud-outside-repair-plan.md,
## vision 23 Dec). The pilot is told, never blocked.

const AMBER := Color("ff9a1f")   # urgent (yellow is a team)
const LOW := 20.0   # s of suit air left: urgent


## Everyone of the ship's team who went out from it: {peer, name, air, pos, far}.
## far = a jump would leave them behind (Eva.comes_along).
static func crew_of(arena: Node, s: Node) -> Array:
	var out := []
	if s == null:
		return out
	for peer in arena._eva_view:
		var c: Dictionary = arena.crew.get(peer, {})
		var v: Array = arena._eva_view[peer]
		if not c.get("eva", false) or int(c.get("out_of", 0)) != s.ship_id or c.get("team", -1) != s.team or c.get("dead", 0.0) > 0.0:
			continue
		if arena.galaxy != null and v.size() > 4 and int(v[4]) >= 0 and int(v[4]) != int(s.system):
			continue   # already left behind in another system
		out.append({"peer": peer, "name": str(Net.players.get(peer, "Crew")).to_upper(), "air": float(v[2]), "pos": v[0],
			"far": not Eva.comes_along(arena, s, s.global_transform, v[0], s.team, s.ship_id, int(v[4]) if v.size() > 4 else -1)})
	return out


static func names(who: Array) -> String:
	if who.size() > 2:
		return "%d PEOPLE" % who.size()
	return " AND ".join(who.map(func(e): return e.name))


## "ANNA IS OUTSIDE", "" with nobody out: said beside boost and cruise.
static func out_words(arena: Node, s: Node) -> String:
	var who := crew_of(arena, s)
	return "" if who.is_empty() else "%s %s OUTSIDE" % [names(who), "IS" if who.size() == 1 else "ARE"]


## "LEAVES ANNA BEHIND", "" while a jump takes everybody along.
static func left_words(arena: Node, s: Node) -> String:
	var who := crew_of(arena, s).filter(func(e): return e.far)
	return "" if who.is_empty() else "LEAVES %s BEHIND" % names(who)


## Head and shoulders in a suit: a round helmet with a wide dark visor.
static func helmet(on: CanvasItem, c: Vector2, r: float, col := Color.WHITE, edge := true) -> void:
	var body := PackedVector2Array()
	for k in 9:
		var a := PI + PI * k / 8.0
		body.append(c + Vector2(cos(a) * r * 1.7, r * 2.3 + sin(a) * r * 1.35))
	for grow: float in ([2.0, 0.0] if edge else [0.0]):
		var ink := Color(0, 0, 0, 0.85) if grow > 0.0 else col
		var pts := body.duplicate()
		if grow > 0.0:
			for k in pts.size():
				pts[k] += (pts[k] - (c + Vector2(0, r * 1.9))).normalized() * grow
		on.draw_colored_polygon(pts, ink)
		on.draw_circle(c, r + grow, ink)
	on.draw_circle(c + Vector2(0, r * 0.05), r * 0.68, Color(0.03, 0.05, 0.1) if edge else Color("fffbe8"))
	on.draw_circle(c + Vector2(-r * 0.25, -r * 0.2), r * 0.2, col)


## The sign at everyone outside, over the ship's own view; the name on Tab.
## `where` turns a world point into this view's pixels, or null behind it.
static var drawn := []   # guard: where the signs stand

static func signs(on: CanvasItem, where: Callable, view: Rect2, arena: Node, s: Node) -> void:
	var font := ThemeDB.fallback_font
	drawn.clear()
	for e in crew_of(arena, s):
		var p = where.call(e.pos)
		if p == null or not view.grow(-10.0).has_point(p):
			continue
		drawn.append(p)
		helmet(on, p - Vector2(0, 4), 5.5, AMBER if e.air <= LOW else Color.WHITE)
		Clarity.add_mark(Rect2(p - Vector2(11, 12), Vector2(22, 24)))
		if Clarity.informed:
			on.draw_string_outline(font, p + Vector2(14, 5), e.name, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 5, Color(0, 0, 0, 0.9))
			on.draw_string(font, p + Vector2(14, 5), e.name, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color.WHITE)
