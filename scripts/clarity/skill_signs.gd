class_name SkillSigns
extends RefCounted
## Crew experience on screen (specs/hud-doors-shots-hold-xp-plan.md, 4, passed
## by vision 23 Dec). Every Human starts at level 1 in everything, so a chip
## shows only the person's BEST skill and only from level 2: "whom do I send?".
## All three on Tab. Told apart by shape.

const SHOW_FROM := 2
const SAID := 4.0      # s the level-up line stands
const WAITS := 60.0    # s it waits for a calm moment, then the chip alone tells
const DARK := Color(0.02, 0.03, 0.06)

static var _best := {}    # peer -> the skill shown, so equal levels never swap
static var _known := {}   # my skills' levels as last seen: what -> level
static var _news := []    # [what, waited, shown]


## [what, level] of the skill a chip shows, or [].
static func best(peer: int, c: Dictionary) -> Array:
	var top := 0
	for w: String in Skill.WHAT:
		top = maxi(top, Skill.level(c, w))
	if top < SHOW_FROM:
		_best.erase(peer)
		return []
	if not _best.has(peer) or Skill.level(c, _best[peer]) < top:
		for w: String in Skill.WHAT:
			if Skill.level(c, w) == top:
				_best[peer] = w
				break
	return [_best[peer], top]


const NUMBER_W := 23.0

## One skill as sign and number, from x on, middle at y. (Pips ran into each
## other at 1280x720, where the bar is drawn smaller; a number never does.)
static func draw_number(on: CanvasItem, x: float, y: float, what: String, level: int, framed := false) -> void:
	if framed:
		on.draw_rect(Rect2(x - 3.0, y - 8.5, NUMBER_W + 3.0, 17.0), Color("fffbe8"), false, 1.5)
	glyph(on, Vector2(x + 5.5, y), what)
	var f := ThemeDB.fallback_font
	on.draw_string_outline(f, Vector2(x + 13.0, y + 4.5), str(level), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 3, DARK)
	on.draw_string(f, Vector2(x + 13.0, y + 4.5), str(level), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.WHITE)


## Wrench = FIX, hand gun = FIGHT, crate = CARRY, 11 px across, middle at c.
static func glyph(on: CanvasItem, c: Vector2, what: String) -> void:
	match what:
		"fix":
			on.draw_line(c + Vector2(-4.0, 4.5), c + Vector2(1.5, -1.0), Color.WHITE, 2.8)
			on.draw_arc(c + Vector2(2.6, -2.4), 2.7, -0.25, TAU - 1.35, 14, Color.WHITE, 2.1)
		"fight":
			on.draw_rect(Rect2(c + Vector2(-5.5, -4.0), Vector2(11.0, 3.6)), Color.WHITE)
			on.draw_colored_polygon(PackedVector2Array([c + Vector2(-5.0, -0.5), c + Vector2(-1.2, -0.5), c + Vector2(-2.6, 5.0), c + Vector2(-6.0, 5.0)]), Color.WHITE)
			on.draw_arc(c + Vector2(0.0, 0.2), 2.0, -0.4, PI * 0.8, 8, Color.WHITE, 1.2)   # trigger guard
		"station":   # a control stick
			on.draw_rect(Rect2(c + Vector2(-4.5, 2.4), Vector2(9.0, 2.8)), Color.WHITE)
			on.draw_line(c + Vector2(0.0, 3.0), c + Vector2(1.8, -2.0), Color.WHITE, 2.0)
			on.draw_circle(c + Vector2(2.1, -3.2), 2.4, Color.WHITE)
		"carry":
			var r := Rect2(c + Vector2(-4.5, -4.5), Vector2(9.0, 9.0))
			on.draw_rect(r, Color.WHITE, false, 1.8)
			on.draw_line(r.position, r.end, Color.WHITE, 1.4)
			on.draw_line(Vector2(r.end.x, r.position.y), Vector2(r.position.x, r.end.y), Color.WHITE, 1.4)


## Once a frame: a level of mine went up?
static func watch(c: Dictionary, delta: float, urgent: bool) -> void:
	for w: String in Skill.WHAT:
		var l := Skill.level(c, w)
		if _known.has(w) and l > int(_known[w]) and l >= SHOW_FROM:
			_news = [w, 0.0, 0.0]
		_known[w] = l
	if _news.is_empty():
		return
	if _news[2] > 0.0 or not urgent:
		_news[2] += delta
	else:
		_news[1] += delta
	if _news[2] > SAID or _news[1] > WAITS:
		_news = []


## The line over your head now, "" without one; `rise` = 0..1 of its way.
static func line(c: Dictionary) -> String:
	return "" if _news.is_empty() or _news[2] <= 0.0 else Skill.words(c, _news[0])


static func rise() -> float:
	return 0.0 if _news.is_empty() else clampf(_news[2] / SAID, 0.0, 1.0)


## My chip's sign is framed while the line stands.
static func fresh(what: String) -> bool:
	return not _news.is_empty() and _news[2] > 0.0 and _news[0] == what


## Something aboard needs you more than praise does.
static func urgent(arena: Node, s: Node, c: Dictionary, air: float) -> bool:
	if float(c.get("hp", Defs.CREW_HP)) < Defs.CREW_HP * 0.4 or air <= Outside.LOW:
		return true
	if s == null:
		return false
	return not s.fires.is_empty() or not s.breaches.is_empty() or s.door_work.values().any(func(w): return w[1]) \
		or arena.crew.values().any(func(o): return o.get("walk", 0) == s.ship_id and o.team != c.team and o.get("dead", 0.0) <= 0.0)
